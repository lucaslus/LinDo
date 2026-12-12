import argparse
import collections
import http.server
import json
import os
from pathlib import Path
import shutil
import socket
import ssl
import subprocess
import threading
import time
import urllib.parse


ROOT = Path(__file__).resolve().parents[3]
FIXTURE = Path(__file__).resolve().parent
WINDOWS = os.name == 'nt'
HOST = 'linux.do'
# The synthetic destination exists only on the disposable runner's loopback.
FAKE = '198.18.0.43'


def stage():
    dist = ROOT / 'desktop-tauri/dist'
    index = dist / 'index.html'
    document = index.read_text(encoding='utf-8')
    marker = '<script type="module" src="/issue9-hosted-webview.mjs"></script>'
    if document.count('</body>') != 1:
        raise RuntimeError('Could not find the frontend body for the hosted smoke test')
    index.write_text(document.replace('</body>', f'{marker}\n</body>'), encoding='utf-8')
    shutil.copyfile(FIXTURE / 'hosted-webview.js', dist / 'issue9-hosted-webview.mjs')


def configure_runner(work):
    if (os.environ.get('GITHUB_ACTIONS') != 'true'
            or os.environ.get('LINDO_RUNNER_ENV') != 'github-hosted'):
        raise RuntimeError('The TLS and hosts fixture must run on the disposable GitHub runner')
    openssl = shutil.which('openssl')
    if openssl is None and WINDOWS:
        openssl = str(Path(os.environ['ProgramFiles']) / 'Git/mingw64/bin/openssl.exe')
    if openssl is None or not Path(openssl).is_file():
        raise RuntimeError('OpenSSL is required to build the test CA and leaf')
    (work / 'extensions.cnf').write_text('basicConstraints=critical,CA:FALSE\n'
                                        'keyUsage=critical,digitalSignature,keyEncipherment\n'
                                        'extendedKeyUsage=serverAuth\n'
                                        f'subjectAltName=DNS:{HOST}\n', encoding='ascii')
    commands = [
        ['req', '-x509', '-newkey', 'rsa:2048', '-sha256', '-nodes', '-days', '2',
         '-subj', '/CN=LinDo Issue 9 CI Root', '-addext', 'basicConstraints=critical,CA:TRUE',
         '-addext', 'keyUsage=critical,keyCertSign,cRLSign', '-keyout', 'ca.key', '-out', 'ca.crt'],
        ['req', '-new', '-newkey', 'rsa:2048', '-sha256', '-nodes', '-subj', f'/CN={HOST}',
         '-keyout', 'leaf.key', '-out', 'leaf.csr'],
        ['x509', '-req', '-sha256', '-days', '2', '-in', 'leaf.csr', '-CA', 'ca.crt', '-CAkey', 'ca.key',
         '-CAcreateserial', '-extfile', 'extensions.cnf', '-out', 'leaf.crt'],
    ]
    for args in commands:
        result = subprocess.run([openssl, *args], cwd=work, capture_output=True, text=True, timeout=20)
        if result.returncode:
            raise RuntimeError(result.stderr)
    subprocess.run([openssl, 'verify', '-CAfile', 'ca.crt', '-verify_hostname', HOST, 'leaf.crt'],
                   cwd=work, check=True, timeout=10)
    hosts_entry = f'\n{FAKE} {HOST}\n'
    if WINDOWS:
        print('Trusting the generated fixture CA on the disposable Windows runner', flush=True)
        subprocess.run(['certutil.exe', '-f', '-addstore', 'Root', str(work / 'ca.crt')],
                       check=True, timeout=25)
        # Derive the loopback interface from its address; never touch the default NIC.
        subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command',
                        "$ErrorActionPreference='Stop'; "
                        "$lo = Get-NetIPAddress -IPAddress 127.0.0.1 -AddressFamily IPv4; "
                        "if (@($lo).Count -ne 1) { throw 'loopback not unique' }; "
                        f"New-NetIPAddress -InterfaceIndex $lo.InterfaceIndex -IPAddress {FAKE} "
                        "-PrefixLength 32 -SkipAsSource $true -PolicyStore ActiveStore | Out-Null"],
                       check=True, timeout=30)
        hosts = Path(os.environ['SystemRoot']) / 'System32/drivers/etc/hosts'
        with hosts.open('a', encoding='ascii') as stream:
            stream.write(hosts_entry)
        subprocess.run(['ipconfig.exe', '/flushdns'], check=True, timeout=15)
    else:
        subprocess.run(['sudo', 'install', '-m', '0644', str(work / 'ca.crt'),
                        '/usr/local/share/ca-certificates/lindo-issue9-ci.crt'], check=True)
        subprocess.run(['sudo', 'update-ca-certificates'], check=True)
        subprocess.run(['sudo', 'ip', 'addr', 'add', f'{FAKE}/32', 'dev', 'lo'], check=True)
        subprocess.run(['sudo', 'tee', '-a', '/etc/hosts'], input=hosts_entry, text=True, check=True)
        subprocess.run(['sudo', 'sysctl', '-w', 'net.ipv4.ip_unprivileged_port_start=443'], check=True)
    resolved = {answer[4][0] for answer in socket.getaddrinfo(HOST, 443, type=socket.SOCK_STREAM)}
    if resolved != {FAKE}:
        raise RuntimeError(f'Fixture is not using an isolated origin: {resolved}')
    print(f'Fixture hostname {HOST} is confined to {resolved}', flush=True)


def smoke(work, binary):
    requests = collections.Counter()
    finished = threading.Event()
    report = {}
    history = []
    user = dict(id=11, username='fixture', name='Fixture', unread_notifications=2,
                unread_high_priority_notifications=3)
    topic = dict(id=900001, title='Issue nine topic', fancy_title='Issue nine topic', slug='fixture',
                 posts_count=1, highest_post_number=1, reply_count=0, category_id=1,
                 posters=[dict(user_id=11)], created_at='2026-12-11T10:00:00Z', last_posted_at='2026-12-11T10:00:00Z')
    post = dict(id=77, topic_id=900001, post_number=1, post_type=1, username='fixture', name='Fixture',
                cooked='<p>Recovered issue nine body</p>', created_at='2026-12-11T10:00:00Z')
    forum = ('<html><head><meta name="csrf-token" content="local"></head><body data-discourse-setup>'
             '<script id="data-preloaded" type="application/json">' + json.dumps(dict(currentUser=user)) +
             '</script><div id="main-outlet">Fixture</div></body></html>').encode()
    auth_checks = 0

    class Origin(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            url = urllib.parse.urlsplit(self.path)
            nonlocal auth_checks
            requests[url.path] += 1
            path = url.path
            history.append((path, self.headers.get('Discourse-Background')))
            if self.headers.get('X-LinDo-Force-Retry'):
                raise RuntimeError('Internal retry flag leaked to the server')
            if url.path == '/issue9-ci-result':
                report.update(json.loads(urllib.parse.parse_qs(url.query)['report'][0]))
                self.send_response(204)
                self.end_headers()
                finished.set()
            elif url.path == '/about':
                self.send_body(200, 'text/html', b'<!doctype html><title>About</title><div data-discourse-setup></div>')
            elif path.startswith('/issue9-ci-stage/'):
                self.send_body(204, 'text/plain', b'')
            elif path == '/login':
                self.send_body(200, 'text/html', b"<html><script>location.replace('/local-login')</script></html>")
            elif path == '/local-login':
                self.send_body(200, 'text/html', forum, {'Set-Cookie': '_t=fixture; Path=/; Secure; HttpOnly'})
            elif path == '/latest.json':
                if requests[path] == 1:
                    self.challenge()
                else:
                    self.send_json(dict(users=[user], topic_list=dict(topics=[topic], per_page=30)))
            elif path == '/t/900001.json':
                if requests[path] < 3:
                    self.challenge()
                else:
                    self.send_json(dict(**topic, post_stream=dict(posts=[post], stream=[77])))
            elif path == '/t/900001':
                # The previous forum document must not finish this still-pending navigation.
                time.sleep(0.2)
                self.send_body(403, 'text/html', b"<html><title>Just a moment...</title><body id='challenge-running'>"
                               b"<script>setTimeout(()=>location.replace('/confirmed'),500)</script></body></html>",
                               {'cf-mitigated': 'challenge'})
            elif path in ('/confirmed', '/'):
                self.send_body(200, 'text/html', forum)
            elif path == '/notifications.json' and 'issue9=1' in url.query:
                auth_checks += 1
                if auth_checks == 1:
                    self.send_json(dict(notifications=[]))
                else:
                    self.send_body(403, 'application/json', b'{"error_type":"not_logged_in","errors":["Login required"]}',
                                   {'discourse-logged-out': '1'})
            elif path == '/session/current.json' and auth_checks >= 2:
                self.send_body(404, 'application/json', b'')
            elif path == '/session/current.json':
                self.send_json(dict(current_user=user))
            elif path == '/chat/api/me/channels':
                self.send_json(dict(channels=[]))
            elif path == '/site.json':
                self.send_json(dict(categories=[dict(id=1, name='General', slug='general', color='729AC7')]))
            elif path == '/issue9-limit.json':
                self.send_body(429, 'application/json', b'{"errors":["Slow down"]}', {'Retry-After': '75'})
            elif url.path == '/issue9-bg.json':
                self.send_body(429, 'text/html', b'<!doctype html><title>Just a moment...</title>',
                               {'cf-mitigated': 'challenge', 'Retry-After': '75'})
            elif path == '/issue9-ci-challenge.json' and requests[path] < 3:
                self.challenge()
            else:
                self.send_json(dict(about=dict(title='LinDo Issue 9 fixture')))

        def do_POST(self):
            path = urllib.parse.urlsplit(self.path).path
            requests[path] += 1
            if path != '/topics/timings':
                self.send_error(405)
            else:
                self.send_json({})

        def send_json(self, data):
            self.send_body(200, 'application/json', json.dumps(data).encode())

        def challenge(self):
            self.send_body(429, 'text/html', b'<!doctype html><title>Just a moment...</title><div id="challenge-running"></div>',
                           {'cf-mitigated': 'challenge'})

        def send_body(self, status, mime, data, headers=None):
            self.send_response(status)
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Content-Type', mime)
            self.send_header('Content-Length', str(len(data)))
            for name, value in (headers or {}).items():
                self.send_header(name, value)
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, fmt, *args):
            line = {'path': urllib.parse.urlsplit(self.path).path, 'status': args[1]}
            print(json.dumps(line), flush=True)

    configure_runner(work)
    state_dir = Path.home() / '.lindo'
    state_dir.mkdir(exist_ok=True)
    # Start with default preferences. The in-app control must persist the mode.
    state_file = state_dir / 'tauri_state.json'
    if state_file.exists():
        raise RuntimeError('Expected a clean runner application profile')

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(work / 'leaf.crt', work / 'leaf.key')

    class TlsOrigin(http.server.ThreadingHTTPServer):
        def get_request(self):
            connection, address = super().get_request()
            connection.settimeout(5)
            try:
                return context.wrap_socket(connection, server_side=True), address
            except OSError:
                connection.close()
                raise

    with TlsOrigin((FAKE, 443), Origin) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with (work / 'application.log').open('w', encoding='utf-8') as log:
                process = subprocess.Popen([str(binary)], stdout=log, stderr=subprocess.STDOUT)
                print(f'Started installed application, PID {process.pid}', flush=True)
                try:
                    if not finished.wait(110):
                        raise RuntimeError(f'No WebView result; app exit status: {process.poll()}, requests: {dict(requests)}')
                    print(f'WebView result: {json.dumps(report, ensure_ascii=True)}', flush=True)
                    if (report.get('ok') and
                            json.loads(state_file.read_text(encoding='utf-8'))['preferences']['echRoutingMode'] != 'system_default'):
                        raise RuntimeError('Mode was not persisted')
                    expected = {'/about.json': 2, '/login': 1, '/local-login': 1, '/latest.json': 2,
                                '/t/900001.json': 3, '/t/900001': 1, '/confirmed': 1,
                                '/challenge': 0, '/issue9-ci-challenge.json': 3, '/issue9-bg.json': 1,
                                '/issue9-other.json': 0, '/issue9-limit.json': 1, '/posts.json': 0}
                    if report.get('ok') is not True or any(requests[k] != n for k, n in expected.items()):
                        raise RuntimeError(f'Issue 9 smoke failed: {report}; requests: {dict(requests)}')
                    paths = [path for path, _ in history]
                    critical = ['/latest.json', '/issue9-ci-stage/retry-feed', '/latest.json',
                                '/issue9-ci-stage/open-topic', '/t/900001.json', '/issue9-ci-stage/retry-topic',
                                '/t/900001.json', '/issue9-ci-stage/open-verification', '/t/900001', '/confirmed',
                                '/t/900001.json', '/issue9-ci-stage/check-auth', '/issue9-ci-stage/check-waits']
                    if [path for path in paths if path in critical] != critical:
                        raise RuntimeError(f'Unexpected dispatch order: {paths}')
                    login = paths[:paths.index('/issue9-ci-stage/open-topic')]
                    blocked = login[login.index('/latest.json') + 1:login.index('/issue9-ci-stage/retry-feed')]
                    if any(p.endswith('.json') or p.startswith('/chat/') for p in blocked):
                        raise RuntimeError(f'Background reads before home: {blocked}')
                    if '/session/current.json' in login or login.count('/site.json') != 1:
                        raise RuntimeError(f'Unexpected fresh login reads: {login}')
                    auth = history[paths.index('/issue9-ci-stage/check-auth'):paths.index('/issue9-ci-stage/check-waits')]
                    checks = [(p, bg) for p, bg in auth if p in ('/session/current.json', '/')]
                    if auth_checks != 2 or checks != [('/session/current.json', 'true'), ('/', 'true')]:
                        raise RuntimeError(f'Unexpected background identity checks: {checks}')
                    print(f'PASS fresh login and blocked home, manual retry, explicit site return, background auth {checks}')
                finally:
                    if process.poll() is None:
                        process.terminate()
                        try:
                            process.wait(timeout=10)
                        except subprocess.TimeoutExpired:
                            process.kill()
                            process.wait(timeout=5)
        finally:
            server.shutdown()
            thread.join(timeout=5)
            startup = state_dir / 'startup.log'
            if startup.exists():
                shutil.copyfile(startup, work / 'startup.log')
    print('PASS installed WebView, Fake-IP smart route, system switch saved, HTTP 200, 429 and dispatch counts')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('phase', choices=['stage', 'run'])
    parser.add_argument('--work', type=Path)
    parser.add_argument('--binary', type=Path)
    args = parser.parse_args()
    if args.phase == 'stage':
        stage()
    elif args.work and args.binary:
        args.work.mkdir(parents=True, exist_ok=True)
        smoke(args.work.resolve(), args.binary.resolve())
    else:
        parser.error('run requires --work and --binary')


if __name__ == '__main__':
    main()
