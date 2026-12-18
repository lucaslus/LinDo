#!/usr/bin/env node
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const require = createRequire(import.meta.url);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const fs = require('node:fs');
const os = require('node:os');
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');

const ROOT_DIR = path.resolve(__dirname, '..');
const DEVECO_HOME = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents';
const WS_PATH = process.env.WS_MODULE || path.join(DEVECO_HOME, 'tools/hvigor/hvigor/node_modules/ws');
const TS_PATH = process.env.TS_MODULE || path.join(DEVECO_HOME, 'tools/hvigor/hvigor/node_modules/typescript');
const CHROME_BIN = process.env.CHROME_BIN || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const REPORT_DIR = path.join(ROOT_DIR, 'harmony-app/build/device-free-report');
const FAULT_INJECT = process.env.LINDO_FAULT_INJECT || '';

const WebSocket = require(WS_PATH);
const ts = require(TS_PATH);

const PNG_16X16_B64 =
  'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAWElEQVR4nGNgoBAwMjAw/GfAAf7//8/AyMiI' +
  'X5ORkREuTpwYbjUgw6gBowYMPQOQ5R8zMvK4wP//fyQ3MDJCMYgP0iZ6GgB2A8hG4jQAGz2DAwAAAABJRU5ErkJggg==';
const PNG_BYTES = Buffer.from(PNG_16X16_B64, 'base64');

function loadArkTsModule(relPath, libCache) {
  const fullPath = path.join(ROOT_DIR, 'harmony-app/entry/src/main/ets', relPath + '.ets');
  const src = fs.readFileSync(fullPath, 'utf8');
  const transpiled = ts.transpileModule(src, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2021
    }
  }).outputText;
  const exports = {};
  const noop = () => {};
  const defaultProxy = new Proxy({}, { get: () => noop });
  const req = (modName) => {
    if (modName.endsWith('LinuxDoModels')) return libCache.models;
    if (modName.endsWith('LinuxDoEmojiCatalog')) return libCache.emoji;
    if (modName.endsWith('DiscourseRichParser')) return libCache.parser;
    if (modName.endsWith('WebBridgeContract')) return libCache.bridgeContract;
    return defaultProxy;
  };
  new Function('exports', 'require', 'AppStorage', transpiled)(exports, req, { get: () => true });
  return exports;
}

function loadProductionModules() {
  const libCache = {};
  libCache.emoji = loadArkTsModule('core/site/LinuxDoEmojiCatalog', libCache);
  libCache.models = loadArkTsModule('core/model/LinuxDoModels', libCache);
  libCache.parser = loadArkTsModule('core/render/DiscourseRichParser', libCache);
  libCache.bridgeContract = loadArkTsModule('core/network/WebBridgeContract', libCache);
  const sig = loadArkTsModule('core/render/PostSignatureClassifier', libCache);
  const exp = loadArkTsModule('core/export/TopicExportEngine', libCache);
  return { libCache, sig, exp };
}

function extractBinaryFetchScriptFromArkWebApiBridge() {
  const src = fs.readFileSync(
    path.join(ROOT_DIR, 'harmony-app/entry/src/main/ets/core/network/ArkWebApiBridge.ets'),
    'utf8'
  );
  const start = src.indexOf('const script: string =\n          \'(async function(){var id=\'');
  assert.ok(start >= 0, 'Could not locate fetchBinaryOnce script template in ArkWebApiBridge.ets');
  const end = src.indexOf('rawOutcome = await new Promise', start);
  assert.ok(end > start, 'Could not locate end of fetchBinaryOnce script template');
  const block = src.slice(src.indexOf('\'(async function()', start), end).replace(/;\s*$/, '');
  return { block };
}

function instantiateBinaryScript(blockSrc, reqId, url, credMode) {
  return new Function('reqId', 'url', 'credMode', 'return ' + blockSrc)(reqId, url, credMode);
}

async function launchChrome() {
  if (!fs.existsSync(CHROME_BIN)) {
    throw new Error('Google Chrome binary not found at ' + CHROME_BIN);
  }
  const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lindo-cdp-chrome-'));
  const args = [
    '--headless=new',
    '--disable-gpu',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-background-networking',
    '--disable-sync',
    '--metrics-recording-only',
    '--remote-debugging-port=0',
    '--user-data-dir=' + userDataDir,
    'about:blank'
  ];
  const proc = spawn(CHROME_BIN, args, { stdio: ['ignore', 'ignore', 'pipe'] });
  let exited = false;
  proc.on('exit', () => {
    exited = true;
  });

  const wsUrl = await new Promise((resolve, reject) => {
    let stderrBuf = '';
    const timer = setTimeout(() => {
      reject(new Error('Timed out waiting for Chrome DevTools WS URL; stderr=' + stderrBuf.slice(-400)));
    }, 15000);
    proc.stderr.on('data', (chunk) => {
      stderrBuf += chunk.toString('utf8');
      const m = /DevTools listening on (ws:\/\/[^\s]+)/.exec(stderrBuf);
      if (m) {
        clearTimeout(timer);
        resolve(m[1]);
      }
    });
    proc.on('exit', (code) => {
      clearTimeout(timer);
      reject(new Error('Chrome exited prematurely code=' + code + ' stderr=' + stderrBuf.slice(-400)));
    });
  });

  const cleanup = async () => {
    if (!exited) {
      try {
        proc.kill('SIGTERM');
      } catch (_) {}
      await new Promise((r) => setTimeout(r, 250));
      if (!exited) {
        try {
          proc.kill('SIGKILL');
        } catch (_) {}
      }
    }
    try {
      fs.rmSync(userDataDir, { recursive: true, force: true });
    } catch (_) {}
  };

  return { proc, wsUrl, cleanup };
}

async function createCdpClient(browserWsUrl) {
  const browserWs = await new Promise((resolve, reject) => {
    const ws = new WebSocket(browserWsUrl);
    ws.once('open', () => resolve(ws));
    ws.once('error', reject);
  });

  let nextId = 1;
  const pending = new Map();
  const listeners = new Map();

  browserWs.on('message', (data) => {
    const msg = JSON.parse(data.toString('utf8'));
    if (msg.id && pending.has(msg.id)) {
      const p = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) p.reject(new Error(`${msg.error.code}: ${msg.error.message}`));
      else p.resolve(msg.result);
    } else if (msg.method) {
      const key = (msg.sessionId || '') + '|' + msg.method;
      const arr = listeners.get(key) || [];
      for (const fn of arr) fn(msg.params);
    }
  });

  const send = (method, params = {}, sessionId = undefined) =>
    new Promise((resolve, reject) => {
      const id = nextId++;
      const payload = { id, method, params };
      if (sessionId) payload.sessionId = sessionId;
      pending.set(id, { resolve, reject });
      browserWs.send(JSON.stringify(payload));
    });

  const on = (method, sessionId, handler) => {
    const key = (sessionId || '') + '|' + method;
    if (!listeners.has(key)) listeners.set(key, []);
    listeners.get(key).push(handler);
  };

  const { targetInfos } = await send('Target.getTargets');
  let pageTarget = targetInfos.find((t) => t.type === 'page');
  if (!pageTarget) {
    const created = await send('Target.createTarget', { url: 'about:blank' });
    pageTarget = { targetId: created.targetId };
  }
  const { sessionId } = await send('Target.attachToTarget', {
    targetId: pageTarget.targetId,
    flatten: true
  });

  await send('Page.enable', {}, sessionId);
  await send('Runtime.enable', {}, sessionId);
  await send('Network.enable', {}, sessionId);
  await send('Fetch.enable', {
    patterns: [
      { urlPattern: 'https://*', requestStage: 'Request' },
      { urlPattern: 'http://*', requestStage: 'Request' }
    ]
  }, sessionId);

  return {
    sessionId,
    send: (m, p = {}) => send(m, p, sessionId),
    on: (m, h) => on(m, sessionId, h),
    close: () => {
      try { browserWs.close(); } catch (_) {}
    }
  };
}

function encodeHeaders(obj) {
  return Object.entries(obj).map(([name, value]) => ({ name, value: String(value) }));
}

async function main() {
  const startedAt = Date.now();
  fs.mkdirSync(REPORT_DIR, { recursive: true });
  const { libCache, sig, exp } = loadProductionModules();
  const { WebBridgeContract, BridgeHttpRequestConfig, BridgeTimeoutBudget } = libCache.bridgeContract;
  const { PostItem, TopicDetail } = libCache.models;
  const binScriptInfo = extractBinaryFetchScriptFromArkWebApiBridge();

  const { wsUrl, cleanup } = await launchChrome();
  let cdp = null;

  const sigHandler = () => {
    if (cdp) cdp.close();
    cleanup().finally(() => process.exit(1));
  };
  process.once('SIGINT', sigHandler);
  process.once('SIGTERM', sigHandler);

  const results = [];
  const recordCase = (name, ok, detail = '') => {
    results.push({ name, ok, detail });
    console.log(`[Layer 2 Chromium] ${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ' — ' + detail : ''}`);
    if (!ok) throw new Error(`Chromium E2E failed: ${name}: ${detail}`);
  };

  try {
    cdp = await createCdpClient(wsUrl);

    let activeRouter = (req) => ({
      responseCode: 404,
      responseHeaders: encodeHeaders({ 'Content-Type': 'text/plain' }),
      body: Buffer.from('not mocked').toString('base64')
    });

    const recordedRequests = [];
    const bridgeCallbacks = [];
    const binaryCallbacks = [];

    cdp.on('Fetch.requestPaused', async (ev) => {
      const url = ev.request.url;
      recordedRequests.push({
        url,
        method: ev.request.method,
        headers: ev.request.headers || {},
        postData: ev.request.postData || ''
      });
      try {
        const res = await activeRouter(ev);
        if (res && res.delayMs) {
          setTimeout(() => {
            cdp.send('Fetch.fulfillRequest', {
              requestId: ev.requestId,
              responseCode: res.responseCode,
              responseHeaders: res.responseHeaders || [],
              body: res.body || ''
            }).catch(() => {});
          }, res.delayMs);
          return;
        }
        await cdp.send('Fetch.fulfillRequest', {
          requestId: ev.requestId,
          responseCode: res.responseCode,
          responseHeaders: res.responseHeaders || [],
          body: res.body || ''
        });
      } catch (_) {
        await cdp.send('Fetch.failRequest', { requestId: ev.requestId, errorReason: 'Failed' }).catch(() => {});
      }
    });

    await cdp.send('Runtime.addBinding', { name: '__lindoCdpBridgeEmit' });
    cdp.on('Runtime.bindingCalled', (ev) => {
      if (ev.name !== '__lindoCdpBridgeEmit') return;
      const msg = JSON.parse(ev.payload);
      if (msg.kind === 'http') bridgeCallbacks.push(msg);
      else if (msg.kind === 'bin') binaryCallbacks.push(msg);
    });

    const installBridgeStubs = async () => {
      await cdp.send('Runtime.evaluate', {
        expression: `
          window.__lindoLastCsrfUpdate = undefined;
          window.LinDoJsBridge = {
            onHttpResultDiag: function(reqId, status, body, cfMitigated, retryAfter, loggedOutHeader, cfRay, serverHdr, csrfSrc, responseSource, targetDispatched, rateLimitReset) {
              window.__lindoCdpBridgeEmit(JSON.stringify({
                kind: 'http', reqId, status, body, cfMitigated, retryAfter, loggedOutHeader, cfRay, serverHdr, csrfSrc, responseSource, targetDispatched, rateLimitReset
              }));
            },
            onCsrfTokenUpdated: function(tok) { window.__lindoLastCsrfUpdate = tok; },
            onBinaryResult: function(reqId, ok, payload) {
              window.__lindoCdpBridgeEmit(JSON.stringify({ kind: 'bin', reqId, ok, payload }));
            }
          };
        `
      });
    };

    const navigateAndWait = async (url, htmlBody, extraHeaders = {}) => {
      activeRouter = () => ({
        responseCode: 200,
        responseHeaders: encodeHeaders({ 'Content-Type': 'text/html; charset=utf-8', ...extraHeaders }),
        body: Buffer.from(htmlBody, 'utf8').toString('base64')
      });
      await new Promise((resolve) => {
        cdp.on('Page.loadEventFired', resolve);
        cdp.send('Page.navigate', { url });
      });
    };

    const waitCallback = async (arr, reqId, timeoutMs = 4000) => {
      const deadline = Date.now() + timeoutMs;
      while (Date.now() < deadline) {
        const hit = arr.find((x) => x.reqId === reqId);
        if (hit) return hit;
        await new Promise((r) => setTimeout(r, 20));
      }
      throw new Error('Timed out waiting for callback reqId=' + reqId);
    };

    // --- TEST 1: Origin bootstrap + executeHttp JSON + lazy CSRF + POST + 403/422 reset ---
    const bootstrapHtml = '<!DOCTYPE html><html><head><title>LinDo Bridge</title></head><body>bridge</body></html>';
    await navigateAndWait('https://linux.do/__lindo_bridge__', bootstrapHtml);
    await installBridgeStubs();

    activeRouter = (ev) => {
      if (ev.request.url === 'https://linux.do/session/csrf.json') {
        return {
          responseCode: 200,
          responseHeaders: encodeHeaders({ 'Content-Type': 'application/json' }),
          body: Buffer.from(JSON.stringify({ csrf: 'csrf_tok_live_9876' })).toString('base64')
        };
      }
      if (ev.request.url === 'https://linux.do/posts.json' && ev.request.method === 'POST') {
        const sentCsrf = ev.request.headers['X-CSRF-Token'] || ev.request.headers['x-csrf-token'] || '';
        if (sentCsrf === 'csrf_tok_live_9876') {
          return {
            responseCode: 200,
            responseHeaders: encodeHeaders({ 'Content-Type': 'application/json', 'Discourse-Logged-Out': 'true' }),
            body: Buffer.from(JSON.stringify({ id: 5566, post_number: 2 })).toString('base64')
          };
        }
        return {
          responseCode: 403,
          responseHeaders: encodeHeaders({ 'Content-Type': 'application/json' }),
          body: Buffer.from('{"errors":["invalid authenticity token"]}').toString('base64')
        };
      }
      return {
        responseCode: 200,
        responseHeaders: encodeHeaders({
          'Content-Type': 'application/json',
          'cf-mitigated': '',
          'server': 'cloudflare'
        }),
        body: Buffer.from(JSON.stringify({ topic_list: { topics: [{ id: 101 }] } })).toString('base64')
      };
    };

    const budget = new BridgeTimeoutBudget(2000, 2000, 1, 2500, 2500, 5000, 8000);
    const getCfg = new BridgeHttpRequestConfig(
      'req_get_1',
      'https://linux.do/latest.json',
      'GET',
      { 'Discourse-Present': 'true' },
      '',
      'https://linux.do/',
      'user:neo',
      '',
      false,
      false,
      budget
    );
    await cdp.send('Runtime.evaluate', { expression: WebBridgeContract.buildHttpBridgeScript(getCfg) });
    const getRes = await waitCallback(bridgeCallbacks, 'req_get_1');
    assert.equal(getRes.status, 200);
    assert.equal(JSON.parse(getRes.body).topic_list.topics[0].id, 101);
    recordCase('bridge_origin_and_get_json', true, '200 JSON from https://linux.do/__lindo_bridge__');

    // Lazy CSRF fetch + X-CSRF-Token injection + Discourse-Logged-Out propagation
    const postCfg = new BridgeHttpRequestConfig(
      'req_post_1',
      'https://linux.do/posts.json',
      'POST',
      {},
      'topic_id=101&raw=hello',
      'https://linux.do/t/topic/101',
      'user:neo',
      '',
      false,
      false,
      budget
    );
    await cdp.send('Runtime.evaluate', { expression: WebBridgeContract.buildHttpBridgeScript(postCfg) });
    const postRes = await waitCallback(bridgeCallbacks, 'req_post_1');
    assert.equal(postRes.status, 200);
    assert.equal(postRes.csrfSrc, 'fetched');
    assert.equal(postRes.loggedOutHeader, 'true');
    const lastCsrf = await cdp.send('Runtime.evaluate', { expression: 'window.__lindoLastCsrfUpdate', returnByValue: true });
    assert.equal(lastCsrf.result.value, 'csrf_tok_live_9876');
    recordCase('bridge_post_csrf_and_logged_out_header', true, 'X-CSRF-Token fetched + Discourse-Logged-Out=true forwarded');

    // --- TEST 2: AbortController cancellation via __lindoCancelHttp ---
    activeRouter = () => ({
      delayMs: 3000,
      responseCode: 200,
      responseHeaders: encodeHeaders({ 'Content-Type': 'application/json' }),
      body: Buffer.from('{}').toString('base64')
    });
    const cancelCfg = new BridgeHttpRequestConfig(
      'req_cancel_1',
      'https://linux.do/t/999.json',
      'GET',
      {},
      '',
      'https://linux.do/',
      'guest',
      '',
      false,
      false,
      budget
    );
    await cdp.send('Runtime.evaluate', { expression: WebBridgeContract.buildHttpBridgeScript(cancelCfg) });
    await new Promise((r) => setTimeout(r, 80));
    await cdp.send('Runtime.evaluate', { expression: 'window.__lindoCancelHttp("req_cancel_1")' });
    await new Promise((r) => setTimeout(r, 120));
    assert.equal(bridgeCallbacks.find((x) => x.reqId === 'req_cancel_1'), undefined);
    recordCase('bridge_abort_controller_cancel', true, '__lindoCancelHttp suppressed cancelled callback');

    // --- TEST 3: Challenge 403/429 header propagation ---
    activeRouter = () => ({
      responseCode: 429,
      responseHeaders: encodeHeaders({
        'Content-Type': 'text/html',
        'cf-mitigated': 'challenge',
        'Retry-After': '17',
        'cf-ray': '8a1b2c3d4e5f6a7b-LAX',
        'server': 'cloudflare'
      }),
      body: Buffer.from('<title>Just a moment...</title>').toString('base64')
    });
    const chlCfg = new BridgeHttpRequestConfig(
      'req_chl_1',
      'https://linux.do/hot.json',
      'GET',
      {},
      '',
      'https://linux.do/',
      'guest',
      '',
      false,
      false,
      budget
    );
    await cdp.send('Runtime.evaluate', { expression: WebBridgeContract.buildHttpBridgeScript(chlCfg) });
    const chlRes = await waitCallback(bridgeCallbacks, 'req_chl_1');
    assert.equal(chlRes.status, 429);
    assert.equal(chlRes.cfMitigated, 'challenge');
    assert.equal(chlRes.retryAfter, '17');
    assert.equal(chlRes.cfRay, '8a1b2c3d4e5f6a7b-LAX');
    recordCase('bridge_cf_429_headers_propagated', true, 'cf-mitigated=challenge, Retry-After=17, cf-ray forwarded');

    // --- TEST 4: Binary fetch FileReader round-trip, HTML disguise, >25MB, and CORS redirect reality check ---
    activeRouter = (ev) => {
      const u = ev.request.url;
      if (u.includes('/valid.png')) {
        return {
          responseCode: 200,
          responseHeaders: encodeHeaders({ 'Content-Type': 'image/png', 'Content-Length': String(PNG_BYTES.length) }),
          body: PNG_16X16_B64
        };
      }
      if (u.includes('/disguised.png')) {
        return {
          responseCode: 200,
          responseHeaders: encodeHeaders({ 'Content-Type': 'text/html; charset=utf-8' }),
          body: Buffer.from('<html>Just a moment</html>').toString('base64')
        };
      }
      if (u.includes('/huge.png')) {
        return {
          responseCode: 200,
          responseHeaders: encodeHeaders({ 'Content-Type': 'image/png', 'Content-Length': String(30 * 1024 * 1024) }),
          body: PNG_16X16_B64
        };
      }
      if (u.includes('/uploads/short-url/abc.png')) {
        return {
          responseCode: 302,
          responseHeaders: encodeHeaders({ 'Location': 'https://cdn.ldstatic.com/original/1X/abc.png' }),
          body: ''
        };
      }
      if (u === 'https://cdn.ldstatic.com/original/1X/abc.png') {
        // Real CDN response without Access-Control-Allow-Origin triggers Chromium CORS error on redirect unless resolved
        return {
          responseCode: 200,
          responseHeaders: encodeHeaders({ 'Content-Type': 'image/png' }),
          body: PNG_16X16_B64
        };
      }
      return { responseCode: 404, responseHeaders: [], body: '' };
    };

    const sValid = instantiateBinaryScript(binScriptInfo.block, 'bin_ok', 'https://linux.do/uploads/default/valid.png', 'same-origin');
    await cdp.send('Runtime.evaluate', { expression: sValid });
    const binOk = await waitCallback(binaryCallbacks, 'bin_ok');
    assert.equal(binOk.ok, true);
    assert.equal(binOk.payload, PNG_16X16_B64);

    const sHtml = instantiateBinaryScript(binScriptInfo.block, 'bin_html', 'https://linux.do/uploads/default/disguised.png', 'same-origin');
    await cdp.send('Runtime.evaluate', { expression: sHtml });
    const binHtml = await waitCallback(binaryCallbacks, 'bin_html');
    assert.equal(binHtml.ok, false);
    assert.ok(binHtml.payload.startsWith('html_response:200'));

    const sHuge = instantiateBinaryScript(binScriptInfo.block, 'bin_huge', 'https://linux.do/uploads/default/huge.png', 'same-origin');
    await cdp.send('Runtime.evaluate', { expression: sHuge });
    const binHuge = await waitCallback(binaryCallbacks, 'bin_huge');
    assert.equal(binHuge.ok, false);
    assert.equal(binHuge.payload, 'too_large:413');

    const sRedirect = instantiateBinaryScript(binScriptInfo.block, 'bin_cors_redirect', 'https://linux.do/uploads/short-url/abc.png', 'same-origin');
    await cdp.send('Runtime.evaluate', { expression: sRedirect });
    const binRedirect = await waitCallback(binaryCallbacks, 'bin_cors_redirect');
    if (FAULT_INJECT === 'layer2_cors') {
      assert.equal(binRedirect.ok, true, 'Fault injection expected fail when asserting CORS block');
    }
    assert.equal(binRedirect.ok, false);
    assert.ok(binRedirect.payload.startsWith('net_err:'), 'Expected Chromium CORS net_err on cross-origin 302 without ACAO, got ' + binRedirect.payload);
    recordCase('binary_fetch_png_html_25mb_and_cors_redirect', true, 'PNG byte match + HTML reject + 25MB cap + cross-origin 302 CORS check');

    // --- TEST 5: Rawfile login scripts (`visible-forum-page.js`, `visible-login-session.js`, `login-frame-layout.js`) ---
    const inspectSrc = fs.readFileSync(path.join(ROOT_DIR, 'harmony-app/entry/src/main/resources/rawfile/visible-forum-page.js'), 'utf8');
    const sessionSrc = fs.readFileSync(path.join(ROOT_DIR, 'harmony-app/entry/src/main/resources/rawfile/visible-login-session.js'), 'utf8');
    const layoutSrc = fs.readFileSync(path.join(ROOT_DIR, 'harmony-app/entry/src/main/resources/rawfile/login-frame-layout.js'), 'utf8');

    // 5a: Cloudflare Turnstile interstitial on /challenge must report challenge and NEVER forum ready
    const cfPageHtml = `<!DOCTYPE html><html><head><title>Just a moment...</title></head><body>
      <div id="challenge-running"><div class="cf-turnstile" style="width:300px;height:65px;"></div></div>
    </body></html>`;
    await navigateAndWait('https://linux.do/challenge', cfPageHtml);
    const cfCheck = await cdp.send('Runtime.evaluate', {
      expression: `JSON.parse((${sessionSrc})('owner', (${inspectSrc}), true, true))`,
      returnByValue: true
    });
    assert.equal(cfCheck.result.value.state, 'challenge');

    // 5b: Authenticated Discourse page with #d-splash settles first, then returns ready once splash hides
    const loggedInHtml = `<!DOCTYPE html><html><head>
      <title>LINUX DO</title>
      <meta name="csrf-token" content="meta_csrf_55">
    </head><body>
      <div id="d-splash" style="display:block;width:100px;height:100px;opacity:1"></div>
      <div id="data-preloaded" data-preloaded='{"currentUser":"{\\"id\\":88,\\"username\\":\\"lucas\\",\\"name\\":\\"Lucas\\",\\"trust_level\\":4}"}'></div>
    </body></html>`;
    await navigateAndWait('https://linux.do/', loggedInHtml);
    const settle1 = await cdp.send('Runtime.evaluate', {
      expression: `JSON.parse((${sessionSrc})('owner', (${inspectSrc}), false, true))`,
      returnByValue: true
    });
    assert.equal(settle1.result.value.state, 'settling');
    await cdp.send('Runtime.evaluate', {
      expression: 'document.getElementById("d-splash").style.display = "none";'
    });
    const settle2 = await cdp.send('Runtime.evaluate', {
      expression: `JSON.parse((${sessionSrc})('owner', (${inspectSrc}), false, true))`,
      returnByValue: true
    });
    assert.equal(settle2.result.value.state, 'ready');
    assert.equal(settle2.result.value.user.username, 'lucas');
    assert.equal(settle2.result.value.csrf, 'meta_csrf_55');

    // 5c: hCaptcha floating frame clipped above top edge gets shifted into viewport by login-frame-layout.js
    const hcapHtml = `<!DOCTYPE html><html><head><title>Login</title></head><body style="margin:0;height:900px;">
      <div id="hcap-panel" style="position:fixed;left:20px;top:-40px;width:320px;height:400px;">
        <iframe src="https://newassets.hcaptcha.com/captcha/v1/abc/static/hcaptcha.html#frame=challenge" style="width:320px;height:400px;border:0;"></iframe>
      </div>
    </body></html>`;
    await navigateAndWait('https://linux.do/login', hcapHtml);
    await cdp.send('Runtime.evaluate', { expression: layoutSrc });
    await new Promise((r) => setTimeout(r, 80));
    const shifted = await cdp.send('Runtime.evaluate', {
      expression: 'document.getElementById("hcap-panel").style.translate',
      returnByValue: true
    });
    assert.ok(String(shifted.result.value || '').includes('px'), 'Expected vertical translate shift, got ' + shifted.result.value);
    recordCase('rawfile_login_and_challenge_dom_scripts', true, 'Turnstile detection + #d-splash settle + hCaptcha frame shift');

    // --- TEST 6: PostSignatureClassifier HTML sandbox (light/dark <picture>, <=58px height, linux.do block) ---
    assert.equal(sig.isAllowedSignatureSubresourceUrl('https://linux.do/uploads/sig.png'), false);
    assert.equal(sig.isAllowedSignatureSubresourceUrl('https://sub.linux.do/sig.png'), false);
    assert.equal(sig.isAllowedSignatureSubresourceUrl('https://cdn.ldstatic.com/original/1X/sig.png'), true);
    const normSig = sig.normalizeAndClassifySignature(
      '<picture><source media="(prefers-color-scheme: dark)" srcset="https://cdn.ldstatic.com/original/1X/dark.png"><img src="https://cdn.ldstatic.com/original/1X/light.png" style="height:240px;"></picture><script>window.__sigXss=1;</script>'
    );
    assert.ok(!normSig.sanitizedHtml.includes('<script'));
    const sigHtmlDark = sig.buildSignatureWebViewDocument(normSig.sanitizedHtml, true);
    activeRouter = (ev) => {
      if (ev.request.url.includes('cdn.ldstatic.com')) {
        return { responseCode: 200, responseHeaders: encodeHeaders({ 'Content-Type': 'image/png' }), body: PNG_16X16_B64 };
      }
      return { responseCode: 200, responseHeaders: encodeHeaders({ 'Content-Type': 'text/html; charset=utf-8' }), body: Buffer.from(sigHtmlDark).toString('base64') };
    };
    await new Promise((resolve) => {
      cdp.on('Page.loadEventFired', resolve);
      cdp.send('Page.navigate', { url: 'https://appassets.androidplatform.net/lindo/signature.html' });
    });
    const sigRect = await cdp.send('Runtime.evaluate', {
      expression: '({h: document.querySelector("img").getBoundingClientRect().height, scheme: document.querySelector("meta[name=color-scheme]").content, xss: window.__sigXss})',
      returnByValue: true
    });
    assert.equal(sigRect.result.value.scheme, 'dark');
    assert.equal(sigRect.result.value.xss, undefined);
    assert.ok(sigRect.result.value.h <= 58.1);
    recordCase('signature_sandbox_csp_theme_and_height', true, `dark scheme img height=${sigRect.result.value.h}px <= 58px`);

    // --- TEST 7: TopicExportEngine Print HTML & XSS Sandbox ---
    const detail = new TopicDetail();
    detail.id = 9001;
    detail.title = '导出安全与排版验证 <script>window.__lindoXssHit=1</script>';
    detail.postsCount = 1;
    const p1 = new PostItem();
    p1.postNumber = 1;
    p1.username = 'neo';
    p1.displayName = 'Neo';
    p1.cookedHtml =
      '<p>正常文本</p><table><thead><tr><th>列A</th><th>列B</th></tr></thead><tbody><tr><td>1</td><td>2</td></tr></tbody></table>' +
      '<script>window.__lindoXssHit=2;</script><img src=x onerror="window.__lindoXssHit=3"><a href="javascript:window.__lindoXssHit=4">xss</a>';
    detail.posts = [p1];
    let printHtml = exp.TopicExportEngine.buildStandalonePrintHtml(detail, 'first_post_only', [p1]);
    if (FAULT_INJECT === 'layer2_csp') {
      // Simulate a broken sanitizer letting raw <script> survive into print HTML
      printHtml = printHtml.replace('</body>', '<script>window.__lindoXssHit=99;</script></body>');
    }
    activeRouter = () => ({
      responseCode: 200,
      responseHeaders: encodeHeaders({ 'Content-Type': 'text/html; charset=utf-8' }),
      body: Buffer.from(printHtml, 'utf8').toString('base64')
    });
    await new Promise((resolve) => {
      cdp.on('Page.loadEventFired', resolve);
      cdp.send('Page.navigate', { url: 'https://appassets.androidplatform.net/lindo/export.html' });
    });
    const exportMetrics = await cdp.send('Runtime.evaluate', {
      expression: '({ xss: window.__lindoXssHit, tableWidth: document.querySelector("table").getBoundingClientRect().width, tableRows: document.querySelectorAll("tr").length })',
      returnByValue: true
    });
    assert.equal(exportMetrics.result.value.xss, undefined, 'XSS payload must NOT execute in print HTML');
    assert.ok(exportMetrics.result.value.tableWidth > 0 && exportMetrics.result.value.tableRows === 2);
    recordCase('export_print_html_xss_and_layout', true, `XSS blocked, tableWidth=${exportMetrics.result.value.tableWidth}px`);

    const summary = {
      layer: 'layer2_arkweb_chromium',
      passed: results.every((r) => r.ok),
      total: results.length,
      durationMs: Date.now() - startedAt,
      results
    };
    fs.writeFileSync(path.join(REPORT_DIR, 'chromium-e2e.json'), JSON.stringify(summary, null, 2));
    console.log(`OK: Layer 2 Headless Chromium E2E ${results.length}/${results.length} passed (${summary.durationMs}ms)`);
  } finally {
    process.removeListener('SIGINT', sigHandler);
    process.removeListener('SIGTERM', sigHandler);
    if (cdp) cdp.close();
    await cleanup();
  }
}

main().catch((err) => {
  console.error('ERROR [Layer 2 Chromium]:', err && err.stack ? err.stack : err);
  process.exit(1);
});
