#!/usr/bin/env node
'use strict';

/**
 * Offline HarmonyOS Hypium unit-test runner (runs `harmony-app/entry/src/test/List.test.ets`
 * directly in Node.js via TypeScript transpilation + live Rust `lindo_core_host.node`,
 * plus verifies `ohosTest/ets/test/List.test.ets` spec registration cleanly).
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { ts, preprocessArkTsToTs, createArkUiGlobals, createKitStubs, loadFreshHostLindoCoreAddon } = require('./harmony-ets-loader.cjs');

const ROOT_DIR = path.resolve(__dirname, '..');
const HARMONY_ENTRY_SRC = path.join(ROOT_DIR, 'harmony-app/entry/src');
const MAIN_ETS_DIR = path.join(HARMONY_ENTRY_SRC, 'main/ets');
const LOCAL_TEST_LIST = path.join(HARMONY_ENTRY_SRC, 'test/List.test.ets');
const OHOS_TEST_LIST = path.join(HARMONY_ENTRY_SRC, 'ohosTest/ets/test/List.test.ets');
const HOST_ADDON_PATH = path.join(ROOT_DIR, 'crates/lindo-core/target/host-napi/lindo_core_host.node');

function createHypiumRuntime() {
  const suites = [];
  let currentSuite = null;

  function describe(name, fn) {
    const suite = { name, beforeAll: [], afterAll: [], beforeEach: [], afterEach: [], tests: [] };
    suites.push(suite);
    const prev = currentSuite;
    currentSuite = suite;
    try {
      fn();
    } finally {
      currentSuite = prev;
    }
  }

  function beforeAll(fn) { if (currentSuite) currentSuite.beforeAll.push(fn); }
  function afterAll(fn) { if (currentSuite) currentSuite.afterAll.push(fn); }
  function beforeEach(fn) { if (currentSuite) currentSuite.beforeEach.push(fn); }
  function afterEach(fn) { if (currentSuite) currentSuite.afterEach.push(fn); }

  function it(name, filterOrFn, maybeFn) {
    const fn = typeof filterOrFn === 'function' ? filterOrFn : maybeFn;
    assert.ok(currentSuite, `it("${name}") called outside describe()`);
    currentSuite.tests.push({ name, fn });
  }

  function expect(actual) {
    return {
      assertEqual(expected) {
        assert.strictEqual(actual, expected);
      },
      assertDeepEquals(expected) {
        assert.deepStrictEqual(actual, expected);
      },
      assertTrue() {
        assert.strictEqual(actual, true, `Expected true, got ${String(actual)}`);
      },
      assertFalse() {
        assert.strictEqual(actual, false, `Expected false, got ${String(actual)}`);
      },
      assertNull() {
        assert.strictEqual(actual, null, `Expected null, got ${String(actual)}`);
      },
      assertUndefined() {
        assert.strictEqual(actual, undefined, `Expected undefined, got ${String(actual)}`);
      },
      assertContain(needle) {
        if (typeof actual === 'string' || Array.isArray(actual)) {
          assert.ok(actual.includes(needle), `Expected ${JSON.stringify(actual)} to contain ${JSON.stringify(needle)}`);
          return;
        }
        assert.fail(`assertContain unsupported on ${typeof actual}`);
      },
      assertLarger(expected) {
        assert.ok(actual > expected, `Expected ${actual} > ${expected}`);
      },
      assertLess(expected) {
        assert.ok(actual < expected, `Expected ${actual} < ${expected}`);
      },
      assertFail() {
        assert.fail('assertFail() invoked');
      },
    };
  }

  return {
    suites,
    exports: { describe, beforeAll, afterAll, beforeEach, afterEach, it, expect },
  };
}

function createModuleLoader(hypiumExports) {
  const cache = new Map();
  const kitStubs = createKitStubs();
  const globals = createArkUiGlobals(null, {});
  const globalNames = Object.keys(globals);
  const globalValues = globalNames.map((k) => globals[k]);
  const fallbackCallable = new Proxy(function () {}, {
    construct() { return new Proxy({}, { get: (_t, p) => (p === 'then' ? undefined : fallbackCallable) }); },
    apply() { return undefined; },
    get(_t, p) {
      if (p === 'prototype') return {};
      if (p === 'then' || typeof p === 'symbol') return undefined;
      return fallbackCallable;
    },
  });

  const hostAddon = loadFreshHostLindoCoreAddon(ROOT_DIR);
  let liveRustSyncCalls = 0;

  function resolveEtsPath(fromFile, spec) {
    const base = path.resolve(path.dirname(fromFile), spec);
    for (const candidate of [base, base + '.ets', base + '.ts', path.join(base, 'index.ets')]) {
      if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
        return candidate;
      }
    }
    throw new Error(`Cannot resolve relative module "${spec}" from ${fromFile}`);
  }

  function loadFile(absPath) {
    const real = path.resolve(absPath);
    if (cache.has(real)) {
      return cache.get(real);
    }
    const raw = fs.readFileSync(real, 'utf8');
    const tsSrc = preprocessArkTsToTs(raw);
    const js = ts.transpileModule(tsSrc, {
      fileName: real,
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        target: ts.ScriptTarget.ES2021,
        esModuleInterop: true,
      },
    }).outputText;

    const mod = { exports: {} };
    cache.set(real, mod.exports);

    const localReq = (spec) => {
      if (spec === '@ohos/hypium') {
        return hypiumExports;
      }
      if (spec === 'liblindo_ech_napi.so') {
        return {
          __esModule: true,
          default: {
            callCoreSync: (cmd, argsJson) => {
              liveRustSyncCalls += 1;
              return hostAddon.callCoreSync(cmd, argsJson);
            },
          },
        };
      }
      if (spec.startsWith('./') || spec.startsWith('../')) {
        return loadFile(resolveEtsPath(real, spec));
      }
      return new Proxy(kitStubs, {
        get(target, prop) {
          if (prop === '__esModule') return true;
          if (prop in target) return target[prop];
          if (prop in globals) return globals[prop];
          return fallbackCallable;
        },
      });
    };

    const fn = new Function('exports', 'require', 'module', ...globalNames, js);
    fn(mod.exports, localReq, mod, ...globalValues);
    cache.set(real, mod.exports);
    return mod.exports;
  }

  // Register live Rust lindo-core sync invoker on the real Harmony dispatcher singleton.
  const syncMod = loadFile(path.join(MAIN_ETS_DIR, 'core/network/LindoCoreSyncDispatcher.ets'));
  syncMod.LindoCoreSyncDispatcher.registerInvoker((cmd, argsJson) => {
    liveRustSyncCalls += 1;
    return hostAddon.callCoreSync(cmd, argsJson);
  });

  return {
    loadFile,
    getLiveRustSyncCalls: () => liveRustSyncCalls,
  };
}

async function main() {
  const t0 = Date.now();
  const hypium = createHypiumRuntime();
  const loader = createModuleLoader(hypium.exports);

  // 1. Execute all LocalTest offline Hypium suites (`entry/src/test/List.test.ets`)
  const localListMod = loader.loadFile(LOCAL_TEST_LIST);
  localListMod.default();

  let passed = 0;
  let failed = 0;
  const failures = [];

  for (const suite of hypium.suites) {
    for (const hook of suite.beforeAll) await hook();
    for (const testCase of suite.tests) {
      for (const hook of suite.beforeEach) await hook();
      try {
        await testCase.fn();
        passed += 1;
      } catch (err) {
        failed += 1;
        failures.push(`${suite.name} :: ${testCase.name} -> ${err && err.stack ? err.stack : err}`);
      }
      for (const hook of suite.afterEach) await hook();
    }
    for (const hook of suite.afterAll) await hook();
  }

  // 2. Verify `ohosTest/ets/test/List.test.ets` parses, loads, and registers all UiTest cases cleanly
  const ohosHypium = createHypiumRuntime();
  const ohosLoader = createModuleLoader(ohosHypium.exports);
  const ohosListMod = ohosLoader.loadFile(OHOS_TEST_LIST);
  ohosListMod.default();
  const ohosRegistered = ohosHypium.suites.reduce((acc, s) => acc + s.tests.length, 0);
  assert.ok(ohosRegistered >= 1, 'Expected ohosTest List.test.ets to register at least 1 UiTest case');

  const durationMs = Date.now() - t0;
  if (failed > 0) {
    for (const f of failures) {
      console.error(`FAIL [Hypium Offline]: ${f}`);
    }
    process.exit(1);
  }

  console.log(
    `OK: Offline Hypium LocalTest ${passed}/${passed} passed ` +
    `(suites=${hypium.suites.length}, liveRustSyncCalls=${loader.getLiveRustSyncCalls()}, ` +
    `ohosTestRegistered=${ohosRegistered}) (${durationMs}ms)`
  );
}

main().catch((err) => {
  console.error(`FAIL [Hypium Offline]: ${err && err.stack ? err.stack : err}`);
  process.exit(1);
});
