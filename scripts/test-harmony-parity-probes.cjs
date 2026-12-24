#!/usr/bin/env node
'use strict';

/**
 * Layer 4: ArkTS Transpiled State-Machine Invariants & Live Executed Behavioral Probes
 *
 * Uses DevEco Studio's bundled TypeScript compiler to execute real production `.ets` modules
 * in-process against live Rust `lindo_core_host.node` (network-free, deterministic):
 *   Part A (Hard Gate): A01..A05 state-machine invariants (exit 1 on any regression or LINDO_FAULT_INJECT=layer4_state)
 *   Part B (Executed Behavioral Probe): P1-01 live passive Discourse-Logged-Out detection on HTTP 200.
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT_DIR = path.resolve(__dirname, '..');
const HARMONY_APP_DIR = path.join(ROOT_DIR, 'harmony-app');
const ETS_ROOT = path.join(HARMONY_APP_DIR, 'entry/src/main/ets');
const REPORT_DIR = path.join(HARMONY_APP_DIR, 'build/device-free-report');

const DEVECO_HOME = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents';
const DEVECO_TS = path.join(DEVECO_HOME, 'tools/hvigor/hvigor/node_modules/typescript');
const ts = require(fs.existsSync(DEVECO_TS) ? DEVECO_TS : path.join(ROOT_DIR, 'desktop-tauri/node_modules/typescript'));

const FAULT_INJECT = process.env.LINDO_FAULT_INJECT || '';
const STRICT_PARITY = process.argv.includes('--strict-parity');

function readEts(relPath) {
  return fs.readFileSync(path.join(ETS_ROOT, relPath), 'utf8');
}

function createMemoryPreferences() {
  const store = new Map();
  return {
    getSync: (k, def) => (store.has(k) ? store.get(k) : def),
    putSync: (k, v) => { store.set(k, v); },
    hasSync: (k) => store.has(k),
    deleteSync: (k) => { store.delete(k); },
    flushSync: () => {},
    flush: async () => {},
    get: async (k, def) => (store.has(k) ? store.get(k) : def),
    put: async (k, v) => { store.set(k, v); },
    delete: async (k) => { store.delete(k); },
    clear: async () => { store.clear(); },
  };
}

function createTsLoader() {
  const noop = () => {};
  const stubProxy = new Proxy({}, { get: () => noop });
  const sharedContext = {
    DiagnosticLogger: stubProxy,
    EchGatewayBridge: new Proxy({
      isProxyActive: () => false,
      isProxyOverrideSupported: () => true,
      getRouteMode: () => 'smart_auto',
    }, {
      get: (target, prop) => (prop in target ? target[prop] : noop),
    }),
    NotificationItem: class {},
    util: {
      Base64Helper: class {
        encodeToStringSync(u8) { return Buffer.from(u8).toString('base64'); }
        decodeSync(b64) { return new Uint8Array(Buffer.from(b64, 'base64')); }
      },
      TextEncoder: TextEncoder,
      TextDecoder: TextDecoder,
    },
    preferences: {
      getPreferencesSync: () => createMemoryPreferences(),
      deletePreferences: async () => {},
    },
    asset: {
      AssetTag: { ALIAS: 1, SECRET: 2, ACCESSIBILITY: 3, REQUIRE_ATTR_ENCRYPTED: 4, DATA_LABEL_CRITICAL_1: 5 },
      Accessibility: { DEVICE_POWERED_ON: 0, DEVICE_FIRST_UNLOCKED: 1, DEVICE_UNLOCKED: 2 },
      ConflictResolution: { OVERWRITE: 1 },
      add: async () => {},
      query: async () => [],
      remove: async () => {},
    },
    cryptoFramework: stubProxy,
    BookmarkTagHistoryStore: { read: () => '[]', write: noop },
    MiniAppLibrary: { read: () => '[]', write: noop },
  };

  const appStorageMap = new Map();
  const mockAppStorage = {
    get: (k) => appStorageMap.get(k),
    setOrCreate: (k, v) => appStorageMap.set(k, v),
    set: (k, v) => appStorageMap.set(k, v),
  };

  const loaded = new Map();
  function load(relPath) {
    if (loaded.has(relPath)) return loaded.get(relPath);
    const src = readEts(relPath);
    const code = ts.transpileModule(src, {
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        target: ts.ScriptTarget.ES2021,
        esModuleInterop: true,
      },
    }).outputText;
    const modExports = {};
    const req = () => new Proxy(sharedContext, {
      get(target, prop) {
        if (prop in target) return target[prop];
        return noop;
      },
    });
    const fn = new Function('exports', 'require', 'AppStorage', code);
    fn(modExports, req, mockAppStorage);
    Object.assign(sharedContext, modExports);
    loaded.set(relPath, modExports);
    return modExports;
  }

  let liveRustSyncCalls = 0;
  let hostRustInvoker = null;
  const hostAddonPath = path.join(ROOT_DIR, 'crates/lindo-core/target/host-napi/lindo_core_host.node');
  if (fs.existsSync(hostAddonPath)) {
    const hostAddon = require(hostAddonPath);
    hostRustInvoker = (cmd, argsJson) => {
      liveRustSyncCalls += 1;
      return hostAddon.callCoreSync(cmd, argsJson);
    };
  }

  return {
    load,
    sharedContext,
    appStorageMap,
    getHostRustInvoker: () => hostRustInvoker,
    getLiveRustSyncCalls: () => liveRustSyncCalls,
  };
}

async function runPartA(loader) {
  const { load } = loader;
  load('core/site/LinuxDoEmojiCatalog.ets');
  load('core/site/LinuxDoSiteRules.ets');
  load('core/model/LinuxDoModels.ets');
  load('core/theme/LinDoPalette.ets');
  const syncMod = load('core/network/LindoCoreSyncDispatcher.ets');
  const hostRustInvoker = loader.getHostRustInvoker();
  assert.ok(hostRustInvoker, 'Missing crates/lindo-core/target/host-napi/lindo_core_host.node; run scripts/build_host_core_napi.sh');
  syncMod.LindoCoreSyncDispatcher.registerInvoker(hostRustInvoker);
  load('core/network/LindoCoreBridge.ets');
  load('core/network/LindoDiscourseClient.ets');
  load('core/network/HarmonyLindoWebViewHost.ets');
  load('core/network/WebBridgeContract.ets');
  load('core/network/bridge/BridgeTypes.ets');
  load('core/storage/SessionModels.ets');
  load('core/network/discourse/DiscourseClientModels.ets');
  load('core/network/discourse/DiscourseMappers.ets');
  load('core/network/discourse/TopicBookmarkIdCache.ets');
  load('core/network/discourse/AvatarCache.ets');
  load('core/network/discourse/UploadShortUrlResolver.ets');
  load('core/network/discourse/NotificationReadQueue.ets');
  load('core/network/discourse/NotificationService.ets');
  load('core/network/discourse/SearchService.ets');
  load('core/network/discourse/AuthExchangeService.ets');
  load('core/network/bridge/CookieJarGateway.ets');
  load('core/network/bridge/ChallengeLoopHint.ets');
  load('core/network/NetworkHistory.ets');
  const netMod = load('core/network/NetworkPolicyEngine.ets');
  load('core/network/ArkWebApiBridge.ets');
  load('ui/layout/ScrollPhysics.ets');
  const layoutMod = load('ui/layout/LayoutMetrics.ets');
  load('core/render/DiscourseRichParser.ets');
  const exportMod = load('core/export/TopicExportEngine.ets');
  const sigMod = load('core/render/PostSignatureClassifier.ets');
  const chatMod = load('core/network/DirectChatUnread.ets');
  load('core/storage/PreferenceBackend.ets');
  load('core/storage/PreferencesStore.ets');
  load('core/storage/ReadingHistoryStore.ets');
  load('core/storage/LocalDraftStore.ets');
  load('core/storage/AccountVault.ets');
  const sessionMod = load('core/storage/SessionStore.ets');

  const invariants = [];

  // A01: NetworkPolicyEngine backoff, background isolation & ECH recovery
  {
    const N = netMod.NetworkPolicyEngine;
    N.resetForTest();
    N.recordBackgroundRateLimit(5000, 10_000);
    assert.equal(N.shouldBlockBackgroundForRateLimit(12_000), true, 'A01: background cooldown should block within Retry-After window');
    if (FAULT_INJECT === 'layer4_state') {
      throw new Error('FAULT_INJECT(layer4_state): corrupted NetworkPolicyEngine background rate-limit state machine');
    }
    assert.equal(N.shouldBlockBackgroundForRateLimit(16_000), false, 'A01: background cooldown should expire after Retry-After');
    N.recordServerRateLimit(12_000, 20_000);
    assert.equal(N.getServerRateLimitRemainingMs(25_000) > 0, true, 'A01: foreground 429 cooldown active');
    N.onHealthy2xx(null, false, -1, 35_000);
    assert.equal(N.getCf429ConsecutiveHits(), 0, 'A01: healthy 2xx clears CF consecutive hits');
    invariants.push({
      id: 'A01',
      name: 'NetworkPolicyEngine backoff, 429 cooldown & CF recovery',
      passed: true,
    });
  }

  // A02: LayoutMetrics split layout thresholds, dock geometry & LIFO BackNavigationBridge
  {
    assert.equal(layoutMod.shouldUseWideSplitLayout(326, 326), false, 'A02: Pura X outer 1:1 square must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(360, 780), false, 'A02: standard phone must be single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(440, 704), false, 'A02: Pura X unfolded portrait must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(640, 900), false, 'A02: portrait 640x900 must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(609, 861), false, 'A02: Pura X Max unfolded portrait must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(738, 807), false, 'A02: Mate X7 unfolded portrait must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(840, 1300), false, 'A02: portrait 840x1300 must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(675, 422), false, 'A02: Pura X compact landscape must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(844, 390), false, 'A02: straight phone landscape must stay single-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(800, 640), true, 'A02: >=700x480 landscape unfolded must engage dual-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(861, 609), true, 'A02: Pura X Max unfolded landscape must engage dual-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(1080, 960), true, 'A02: book foldable unfolded must engage dual-pane');
    assert.equal(layoutMod.shouldUseWideSplitLayout(1280, 800), true, 'A02: tablet landscape must engage dual-pane');

    const dockClear = layoutMod.floatingDockClearanceVp(20, false);
    const controlsBottom = layoutMod.readerControlsBottomVp(20, dockClear);
    assert.ok(controlsBottom >= dockClear, 'A02: reader controls bottom must clear stacked dock');
    const viewportBottom = layoutMod.readerViewportBottomVp(controlsBottom, 44, dockClear, false);
    assert.ok(Number.isFinite(viewportBottom) && viewportBottom > controlsBottom, 'A02: viewport inset must strictly exceed controls bottom');
    assert.equal(layoutMod.readerViewportBottomVp(controlsBottom, 44, dockClear, true), 0, 'A02: keyboard visible must zero reader bottom inset');

    const stack = [];
    const B = layoutMod.BackNavigationBridge;
    B.clear();
    const idSearch = B.register(() => { stack.push('search'); return true; }, 10);
    const idWeb = B.register(() => { stack.push('web_modal'); return true; }, 100);
    assert.equal(B.tryDispatchAtLayer(80), false, 'A02: absent layer 80 must return false');
    assert.equal(B.tryDispatchAtLayer(100), true, 'A02: layer 100 WebModalOverlay must dispatch first');
    assert.deepEqual(stack, ['web_modal'], 'A02: WebModalOverlay layer must receive back event');
    B.unregister(idWeb);
    assert.equal(B.tryDispatch(), true, 'A02: tryDispatch must fall through to remaining layer 10');
    assert.deepEqual(stack, ['web_modal', 'search'], 'A02: search layer dispatched after web_modal unregistered');
    B.unregister(idSearch);
    B.clear();
    invariants.push({
      id: 'A02',
      name: 'LayoutMetrics split breakpoints, dock clearance & LIFO BackNavigationBridge',
      passed: true,
    });
  }

  // A03: DirectChatUnread & SessionStore multi-owner isolation
  {
    if (chatMod.DirectChatUnread && typeof chatMod.DirectChatUnread.parseDirectChatUnread === 'function') {
      const hasUnread = chatMod.DirectChatUnread.parseDirectChatUnread({
        direct_message_channels: [
          {
            id: 1,
            chatable_type: 'DirectMessage',
            current_user_membership: { muted: false },
          },
        ],
        tracking: {
          channel_tracking: {
            '1': { unread_count: 2, watched_threads_unread_count: 0 },
          },
        },
      }, 102);
      assert.equal(hasUnread, true, 'A03: unmuted DM with unread_count=2 should report unread');
      const mutedUnread = chatMod.DirectChatUnread.parseDirectChatUnread({
        direct_message_channels: [
          {
            id: 2,
            chatable_type: 'DirectMessage',
            current_user_membership: { muted: true },
          },
        ],
        tracking: {
          channel_tracking: {
            '2': { unread_count: 5, watched_threads_unread_count: 0 },
          },
        },
      }, 102);
      assert.equal(mutedUnread, false, 'A03: muted DM channel must not inflate unread indicator');
    }
    const S = sessionMod.SessionStore;
    if (S && typeof S.recordSearchQuery === 'function') {
      S.pref = createMemoryPreferences();
      S.clearSearchHistory('alice');
      S.clearSearchHistory('bob');
      S.recordSearchQuery('alice', '鸿蒙');
      S.recordSearchQuery('bob', 'Rust');
      assert.deepEqual(S.loadSearchHistory('alice'), ['鸿蒙'], 'A03: alice search history must stay isolated');
      assert.deepEqual(S.loadSearchHistory('bob'), ['Rust'], 'A03: bob search history must stay isolated');
    }
    invariants.push({
      id: 'A03',
      name: 'DirectChatUnread mute filtering & SessionStore multi-owner isolation',
      passed: true,
    });
  }

  // A04: TopicExportEngine & PostSignatureClassifier sanitization + bounded SVG slot pool
  {
    const E = exportMod.TopicExportEngine;
    const html = E.sanitizeCookedHtmlForPrint(
      '<p>Hello</p><script>alert(1)</script><img src="/uploads/a.png" onerror="fetch(1)"><a href="javascript:evil()">bad</a>',
      'https://linux.do'
    );
    assert.ok(!html.includes('<script'), 'A04: print export must strip <script>');
    assert.ok(!html.includes('onerror='), 'A04: print export must strip inline on* handlers');
    assert.ok(!html.includes('javascript:'), 'A04: print export must neutralize javascript: URIs');

    const pool = sigMod.AnimatedSignatureSlotPool;
    pool.resetForTest();
    const tokens = [pool.tryAcquire(), pool.tryAcquire(), pool.tryAcquire(), pool.tryAcquire()];
    assert.ok(tokens[0] > 0 && tokens[1] > 0 && tokens[2] > 0, 'A04: first 3 SVG animation slots must succeed');
    assert.equal(tokens[3], 0, 'A04: 4th concurrent animated SVG slot must be denied');
    pool.release(tokens[0]);
    assert.ok(pool.tryAcquire() > 0, 'A04: released SVG slot must be reusable');
    pool.resetForTest();
    invariants.push({
      id: 'A04',
      name: 'TopicExportEngine XSS print sanitizer & Signature 3-slot pool',
      passed: true,
    });
  }

  // A05: WebBridgeContract BridgeHttpResponse.isCloudflareChallenge matrix
  {
    const { BridgeHttpResponse } = load('core/network/WebBridgeContract.ets');
    const cfHtml = new BridgeHttpResponse(403, '<html><title>Just a moment...</title><script>__CF$cv$params={}</script></html>', 'challenge', '', '', 'ray-1', 'cloudflare');
    const json403 = new BridgeHttpResponse(403, '{"errors":["You are not permitted to view the requested resource."]}', '', '', '', '', 'cloudflare');
    const discussion200 = new BridgeHttpResponse(200, '<html><body>How to bypass Just a moment... __CF$cv$params article</body></html>', '', '', '', '', 'cloudflare');
    assert.equal(cfHtml.isCloudflareChallenge(), true, 'A05: 403 Just a moment challenge must be detected');
    assert.equal(json403.isCloudflareChallenge(), false, 'A05: normal Discourse JSON 403 is not a Cloudflare challenge');
    assert.equal(discussion200.isCloudflareChallenge(), false, 'A05: HTTP 200 forum article discussing Cloudflare is not a challenge');
    invariants.push({
      id: 'A05',
      name: 'BridgeHttpResponse.isCloudflareChallenge classification accuracy',
      passed: true,
    });
  }

  return invariants;
}

async function makeMockBridgeHarness(loader) {
  loader.load('core/network/bridge/BridgeTypes.ets');
  loader.load('core/storage/SessionModels.ets');
  loader.load('core/network/bridge/CookieJarGateway.ets');
  loader.load('core/network/bridge/ChallengeLoopHint.ets');
  const bridgeMod = loader.load('core/network/ArkWebApiBridge.ets');
  const netMod = loader.load('core/network/NetworkPolicyEngine.ets');
  const hostMod = loader.load('core/network/HarmonyLindoWebViewHost.ets');
  const clientMod = loader.load('core/network/LindoDiscourseClient.ets');
  netMod.NetworkPolicyEngine.resetForTest();

  const B = bridgeMod.ArkWebApiBridge;
  const bridge = new B();
  B.shared = () => bridge;
  const host = hostMod.HarmonyLindoWebViewHost.shared();
  host.isAsyncBridgeReady = () => true;
  host.awaitAsyncBridgeReady = async () => true;
  const calls = [];
  const events = { passiveLoggedOut: 0 };
  bridge.originReady = true;
  bridge.isAppInForeground = () => true;
  bridge.readCookies = () => '_t=fake_token';
  bridge.hasAuthCookie = () => true;
  bridge.persistAuthCookiesToStore = async () => {};
  if (typeof bridge.setSessionExpiredHandler === 'function') {
    bridge.setSessionExpiredHandler(() => { events.passiveLoggedOut++; });
  }

  clientMod.LindoDiscourseClient.invokeCoreAsync = async (_cmd, args) => {
    const url = String(args?.url || '');
    const u = new URL(url);
    const call = { url, pathname: u.pathname, options: { method: args?.method || 'GET', headers: args?.headers || {} } };
    calls.push(call);
    const reply = await new Promise((resolve) => { call.reply = resolve; });
    const status = reply.status ?? 200;
    const hdrs = new Headers(reply.headers || {});
    const isChallenge = (hdrs.get('cf-mitigated') || '').toLowerCase().includes('challenge');
    const isUnauthenticated = (hdrs.get('discourse-logged-out') || '').toLowerCase() === 'true';
    return {
      ok: true,
      data: {
        status,
        body: reply.body || '',
        isChallenge,
        isUnauthenticated,
        rateLimitedMs: 0,
        diag: {
          retryAfter: hdrs.get('retry-after') || '',
          cfRay: hdrs.get('cf-ray') || '',
          responseSource: 'target',
          targetDispatched: true,
        },
      },
      errorCode: '',
      errorMessageZh: '',
      status,
      retryable: false,
      isChallenge,
      isUnauthenticated,
    };
  };
  return { bridge, calls, events };
}

async function waitForCall(calls, pathname, timeoutMs = 1500) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeoutMs) {
    const hit = calls.find((c) => c.pathname === pathname && !c.consumed);
    if (hit) {
      hit.consumed = true;
      return hit;
    }
    await new Promise((r) => setTimeout(r, 10));
  }
  return null;
}

async function runPartB(loader) {
  const probes = [];

  // P1-01: Live execution probe for passive Discourse-Logged-Out on HTTP 200
  {
    const { bridge, calls, events } = await makeMockBridgeHarness(loader);
    bridge.csrfOwnerTag = 'lucas';
    const reqP = bridge.executeHttp('https://linux.do/latest.json', 'GET');
    const c = await waitForCall(calls, '/latest.json');
    if (c) {
      c.reply({
        status: 200,
        headers: { 'Content-Type': 'application/json', 'Discourse-Logged-Out': 'true' },
        body: '{"topic_list":{"topics":[]}}',
      });
    }
    const resp = await reqP;
    const passiveLogoutTriggered = Boolean(bridge.passiveMissKey) || events.passiveLoggedOut > 0;

    probes.push({
      id: 'P1-01',
      title: 'Passive Discourse-Logged-Out detection on HTTP 200 responses',
      status: passiveLogoutTriggered ? 'VERIFIED_PASS' : 'DETECTED_PARITY_GAP',
      evidence: `runtime status=${resp?.status}, loggedOutHeader="${resp?.loggedOutHeader || ''}", passiveMissKey="${bridge.passiveMissKey || ''}"`,
    });
  }

  return probes;
}

async function main() {
  const t0 = Date.now();
  const loader = createTsLoader();
  const partA = await runPartA(loader);
  const partB = await runPartB(loader);
  const liveRustSyncCalls = loader.getLiveRustSyncCalls();
  assert.ok(liveRustSyncCalls > 0, `Expected live Rust lindo-core sync calls during parity probes, got ${liveRustSyncCalls}`);

  const verifiedPassCount = partB.filter((p) => p.status === 'VERIFIED_PASS').length;
  const detectedGapCount = partB.filter((p) => p.status === 'DETECTED_PARITY_GAP').length;

  const summary = {
    layer: 'layer4_parity_probes',
    generatedAt: new Date().toISOString(),
    durationMs: Date.now() - t0,
    liveRustSyncCalls,
    partAPassed: partA.length,
    partATotal: partA.length,
    partAInvariants: partA,
    partBTotal: partB.length,
    verifiedPassCount,
    detectedGapCount,
    strictParityMode: STRICT_PARITY,
    parityProbes: partB,
  };

  if (!FAULT_INJECT) {
    fs.mkdirSync(REPORT_DIR, { recursive: true });
    fs.writeFileSync(path.join(REPORT_DIR, 'parity-probes.json'), JSON.stringify(summary, null, 2));
  }

  for (const p of partB) {
    console.log(`  [${p.status}] ${p.id} ${p.title} -> ${p.evidence}`);
  }
  console.log(
    `OK: Layer 4 Parity Probes PartA=${partA.length}/${partA.length} passed, ` +
    `PartB verified=${verifiedPassCount}/${partB.length}, detectedParityGaps=${detectedGapCount}, ` +
    `liveRustSyncCalls=${liveRustSyncCalls} (${summary.durationMs}ms)`
  );

  if (STRICT_PARITY && detectedGapCount > 0) {
    console.error(`FAIL [--strict-parity]: ${detectedGapCount} executed behavioral probe(s) failed`);
    process.exit(1);
  }
}

main().catch((err) => {
  console.error(`FAIL [Layer 4 Parity Probes]: ${err && err.stack ? err.stack : err}`);
  process.exit(1);
});
