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
import urllib.parse


ROOT = Path(__file__).resolve().parents[3]
FIXTURE = Path(__file__).resolve().parent
WINDOWS = os.name == 'nt'
HOST = 'linux.do'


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
    if os.environ.get('GITHUB_ACTIONS') != 'true':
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
    hosts_entry = f'\n127.0.0.1 {HOST}\n'
    if WINDOWS:
        print('Trusting the generated fixture CA on the disposable Windows runner', flush=True)
        subprocess.run(['certutil.exe', '-f', '-addstore', 'Root', str(work / 'ca.crt')],
                       check=True, timeout=25)
        hosts = Path(os.environ['SystemRoot']) / 'System32/drivers/etc/hosts'
        with hosts.open('a', encoding='ascii') as stream:
            stream.write(hosts_entry)
    else:
        subprocess.run(['sudo', 'install', '-m', '0644', str(work / 'ca.crt'),
                        '/usr/local/share/ca-certificates/lindo-issue9-ci.crt'], check=True)
        subprocess.run(['sudo', 'update-ca-certificates'], check=True)
        subprocess.run(['sudo', 'tee', '-a', '/etc/hosts'], input=hosts_entry, text=True, check=True)
        subprocess.run(['sudo', 'sysctl', '-w', 'net.ipv4.ip_unprivileged_port_start=443'], check=True)
    resolved = {answer[4][0] for answer in socket.getaddrinfo(HOST, 443, type=socket.SOCK_STREAM)}
    if resolved != {'127.0.0.1'}:
        raise RuntimeError(f'Fixture is not using an isolated origin: {resolved}')
    print(f'Fixture hostname {HOST} is confined to {resolved}', flush=True)


def smoke(work, binary):
    requests = collections.Counter()
    finished = threading.Event()
    report = {}

    class Origin(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            url = urllib.parse.urlsplit(self.path)
            requests[url.path] += 1
            if url.path == '/issue9-ci-result':
                report.update(json.loads(urllib.parse.parse_qs(url.query)['report'][0]))
                self.send_response(204)
                self.end_headers()
                finished.set()
            elif url.path == '/about':
                self.send_body(200, 'text/html', b'<!doctype html><title>About</title><div data-discourse-setup></div>')
            elif url.path == '/issue9-bg.json':
                self.send_body(429, 'text/html', b'<!doctype html><title>Just a moment...</title>',
                               {'cf-mitigated': 'challenge', 'Retry-After': '75'})
            elif url.path == '/issue9-ci-challenge.json':
                self.send_body(429, 'text/html', b'<!doctype html><title>Just a moment...</title><div id="challenge-running"></div>',
                               {'cf-mitigated': 'challenge'})
            else:
                self.send_body(200, 'application/json', b'{"about":{"title":"LinDo Issue 9 fixture"}}')

        def send_body(self, status, mime, data, headers=None):
            self.send_response(status)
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
    state_file = state_dir / 'tauri_state.json'
    if state_file.exists():
        raise RuntimeError('Expected a clean runner application profile')
    state_file.write_text(json.dumps({'preferences': {'echRoutingMode': 'system_default'}}), encoding='utf-8')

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

    with TlsOrigin(('127.0.0.1', 443), Origin) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            with (work / 'application.log').open('w', encoding='utf-8') as log:
                process = subprocess.Popen([str(binary)], stdout=log, stderr=subprocess.STDOUT)
                print(f'Started installed application, PID {process.pid}', flush=True)
                try:
                    if not finished.wait(65):
                        raise RuntimeError(f'No WebView result; app exit status: {process.poll()}, requests: {dict(requests)}')
                    print(f'WebView result: {json.dumps(report)}', flush=True)
                    if report.get('ok') is not True or requests['/about.json'] != 1 or requests['/issue9-ci-challenge.json'] != 1 or requests['/issue9-bg.json'] != 1:
                        raise RuntimeError(f'Issue 9 smoke failed: {report}; requests: {dict(requests)}')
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
    print('PASS native WebView, system routing, 200, 429, and actual cooldown dispatch count')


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
