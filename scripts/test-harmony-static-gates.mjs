#!/usr/bin/env node
'use strict';

/**
 * Layer 5: Huawei CodeLinter, SDK @since / Permission ACL Audit, & Native ELF / Rawfile Static Gates (AppTest)
 *
 * Offline checks covering:
 *   1. Huawei DevEco CodeLinter static analysis across harmony-app
 *   2. compatibleSdkVersion (5.0.0 / API 12) runtime guard audit for API 20+ features (certChainData, systemMaterial)
 *      plus module.json5 permission/ACL consistency
 *   3. AppScope/app.json5, entry/src/main/module.json5, and required ArkWeb rawfile integrity (zero HAP build; distribution uses Huawei AppTest .app)
 *   4. Native 64-bit ELF header verification (`arm64-v8a` e_machine=183 mandatory; `x86_64` e_machine=62 when present)
 *   5. Fault injection hook: `LINDO_FAULT_INJECT=layer5_elf`
 */

import { createRequire } from 'module';
import { fileURLToPath } from 'url';

const require = createRequire(import.meta.url);
const __filename = fileURLToPath(import.meta.url);

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { spawnSync } = require('child_process');

const __dirname = path.dirname(__filename);
const ROOT_DIR = path.resolve(__dirname, '..');
const HARMONY_APP_DIR = path.join(ROOT_DIR, 'harmony-app');
const REPORT_DIR = path.join(HARMONY_APP_DIR, 'build/device-free-report');

const DEVECO_CONTENTS_DIR = process.env.DEVECO_HOME
  ? (fs.existsSync(path.join(process.env.DEVECO_HOME, 'Contents'))
    ? path.join(process.env.DEVECO_HOME, 'Contents')
    : process.env.DEVECO_HOME)
  : '/Applications/DevEco-Studio.app/Contents';
const NODE_BIN = fs.existsSync(path.join(DEVECO_CONTENTS_DIR, 'tools/node/bin/node'))
  ? path.join(DEVECO_CONTENTS_DIR, 'tools/node/bin/node')
  : process.execPath;
const HVIGORW_BIN = path.join(DEVECO_CONTENTS_DIR, 'tools/hvigor/bin/hvigorw');
const CODELINTER_CLI = path.join(DEVECO_CONTENTS_DIR, 'plugins/codelinter/run/index.js');
const DEVECO_SDK_HOME = process.env.DEVECO_SDK_HOME || path.join(DEVECO_CONTENTS_DIR, 'sdk');
const SKIP_ARKTS_COMPILE = process.argv.includes('--skip-arkts-compile');

const FAULT_INJECT = process.env.LINDO_FAULT_INJECT || '';

function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

function listEtsFiles(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      listEtsFiles(p, out);
    } else if (entry.name.endsWith('.ets')) {
      out.push(p);
    }
  }
  return out;
}

function stripJson5Comments(raw) {
  return raw
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .replace(/^\s*\/\/.*$/gm, '')
    .replace(/,\s*([}\]])/g, '$1');
}

function runCodeLinter() {
  fs.mkdirSync(REPORT_DIR, { recursive: true });
  const rawReportPath = path.join(REPORT_DIR, 'codelinter-raw.json');
  try { fs.unlinkSync(rawReportPath); } catch {}

  const t0 = Date.now();
  const proc = spawnSync(
    NODE_BIN,
    [
      CODELINTER_CLI,
      '-f', 'json',
      '-o', rawReportPath,
      HARMONY_APP_DIR,
    ],
    {
      cwd: HARMONY_APP_DIR,
      env: { ...process.env, DEVECO_SDK_HOME },
      encoding: 'utf8',
      maxBuffer: 16 * 1024 * 1024,
      timeout: 120_000,
    }
  );
  const durationMs = Date.now() - t0;

  let parsed = null;
  if (fs.existsSync(rawReportPath)) {
    try {
      parsed = JSON.parse(fs.readFileSync(rawReportPath, 'utf8'));
    } catch {
      parsed = null;
    }
  }

  let errors = 0;
  let warnings = 0;
  let suggestions = 0;
  let filesWithFindings = 0;
  const securityOrSyntaxErrors = [];

  const fileEntries = Array.isArray(parsed)
    ? parsed
    : (parsed && Array.isArray(parsed.results) ? parsed.results : (parsed && Array.isArray(parsed.files) ? parsed.files : []));

  for (const item of fileEntries) {
    const filePath = String(item.filePath || item.path || '');
    const isProdEts = filePath.includes(`${path.sep}entry${path.sep}src${path.sep}main${path.sep}ets${path.sep}`);
    const defects = item.defects || item.messages || item.issues || [];
    if (isProdEts && defects.length > 0) {
      filesWithFindings++;
    }
    for (const d of defects) {
      if (!isProdEts) continue;
      const sev = String(d.severity || d.level || '').toLowerCase();
      if (sev === 'error' || sev === '2' || d.severity === 2) {
        errors++;
        const rule = String(d.rule || d.ruleId || '');
        if (rule.includes('security') || rule.includes('arkts-no-any') === false && /syntax|parse|fatal/i.test(String(d.description || d.message || ''))) {
          securityOrSyntaxErrors.push(`${path.relative(ROOT_DIR, filePath)}:${d.line || 0} [${rule}] ${d.description || d.message || ''}`);
        }
      } else if (sev === 'warn' || sev === 'warning' || sev === '1' || d.severity === 1) {
        warnings++;
      } else {
        suggestions++;
      }
    }
  }

  assert(proc.status !== null, `CodeLinter process timed out or signaled: ${proc.error || ''}`);
  assert(
    securityOrSyntaxErrors.length === 0,
    `CodeLinter fatal syntax/security errors: ${securityOrSyntaxErrors.slice(0, 5).join(' ; ')}`
  );

  return {
    executed: true,
    exitCode: proc.status,
    durationMs,
    reportGenerated: fs.existsSync(rawReportPath),
    prodFilesWithFindings: filesWithFindings,
    prodErrors: errors,
    prodWarnings: warnings,
    prodSuggestions: suggestions,
    fatalSecurityOrSyntaxErrors: securityOrSyntaxErrors,
  };
}

function runApiAndPermissionAudit() {
  const buildProfile = JSON.parse(stripJson5Comments(fs.readFileSync(path.join(HARMONY_APP_DIR, 'build-profile.json5'), 'utf8')));
  const moduleJson = JSON.parse(stripJson5Comments(fs.readFileSync(path.join(HARMONY_APP_DIR, 'entry/src/main/module.json5'), 'utf8')));
  const products = buildProfile?.app?.products || [];
  const defaultProduct = products[0] || {};
  const compatibleSdkVersion = String(defaultProduct.compatibleSdkVersion || '');
  const targetSdkVersion = String(defaultProduct.targetSdkVersion || '');

  const mainEtsRoot = path.join(HARMONY_APP_DIR, 'entry/src/main/ets');
  const etsFiles = listEtsFiles(mainEtsRoot);

  const highApiChecks = [];
  const aclFindings = [];
  const declaredPerms = (moduleJson?.module?.requestPermissions || []).map((p) => p.name);

  for (const file of etsFiles) {
    const content = fs.readFileSync(file, 'utf8');
    const rel = path.relative(ROOT_DIR, file);

    if (content.includes('certChainData')) {
      const hasGuard = /sdkApiVersion\s*>=\s*20|try\s*\{[\s\S]{0,200}certChainData/.test(content);
      assert(hasGuard, `Unguarded API>=20 certChainData access in ${rel}`);
      highApiChecks.push({ symbol: 'certChainData', file: rel, guarded: true });
    }
    if (content.includes('systemMaterial') || content.includes('@kit.ArkUI.uiMaterial') || content.includes('UiMaterial')) {
      const hasGuard = /sdkApiVersion\s*>=\s*2[0-9]|canIUse|typeof.*Material|try\s*\{/.test(content);
      assert(hasGuard, `Unguarded high-API systemMaterial usage in ${rel}`);
      highApiChecks.push({ symbol: 'systemMaterial', file: rel, guarded: true });
    }
    if (/getSystemPasteboard\(\)\.getData\b/.test(content)) {
      const hasPasteButton = /PasteButton/.test(content);
      const hasAcl = declaredPerms.includes('ohos.permission.READ_PASTEBOARD');
      if (!hasPasteButton && !hasAcl) {
        aclFindings.push({
          file: rel,
          issue: 'getSystemPasteboard().getData() used without PasteButton or ohos.permission.READ_PASTEBOARD (matches P1-04)',
        });
      }
    }
  }

  assert(highApiChecks.length >= 1, 'Expected at least 1 API>=20 guarded usage in production code');
  assert(declaredPerms.includes('ohos.permission.INTERNET'), 'module.json5 missing INTERNET permission');

  return {
    compatibleSdkVersion,
    targetSdkVersion,
    etsFilesScanned: etsFiles.length,
    declaredPermissions: declaredPerms,
    highApiChecks,
    aclFindings,
  };
}

function verifySourceAndElfBinaries() {
  const appJsonPath = path.join(HARMONY_APP_DIR, 'AppScope/app.json5');
  const moduleJsonPath = path.join(HARMONY_APP_DIR, 'entry/src/main/module.json5');
  assert(fs.existsSync(appJsonPath), `Missing AppScope/app.json5: ${appJsonPath}`);
  assert(fs.existsSync(moduleJsonPath), `Missing entry/src/main/module.json5: ${moduleJsonPath}`);
  const appJson = JSON.parse(stripJson5Comments(fs.readFileSync(appJsonPath, 'utf8')));
  const moduleJson = JSON.parse(stripJson5Comments(fs.readFileSync(moduleJsonPath, 'utf8')));
  assert(Boolean(appJson?.app?.bundleName), 'AppScope/app.json5 missing app.bundleName');
  assert(Boolean(moduleJson?.module?.name), 'entry/src/main/module.json5 missing module.name');

  const hvigorConfigPath = path.join(HARMONY_APP_DIR, 'hvigor/hvigor-config.json5');
  assert(fs.existsSync(hvigorConfigPath), 'Missing harmony-app/hvigor/hvigor-config.json5');

  const requiredRawfiles = [
    'entry/src/main/resources/rawfile/login-frame-layout.js',
    'entry/src/main/resources/rawfile/visible-forum-page.js',
    'entry/src/main/resources/rawfile/visible-login-session.js',
  ];
  const coreAssetsDir = path.join(ROOT_DIR, 'crates/lindo-core/assets');
  const androidAssetsDir = path.join(ROOT_DIR, 'composeApp/src/androidMain/assets');
  for (const rel of requiredRawfiles) {
    const abs = path.join(HARMONY_APP_DIR, rel);
    assert(fs.existsSync(abs) && fs.statSync(abs).size > 0, `Missing or empty Harmony rawfile: ${rel}`);
    const base = path.basename(rel);
    const coreSrc = path.join(coreAssetsDir, base);
    const canonicalSrc = fs.existsSync(coreSrc) ? coreSrc : path.join(androidAssetsDir, base);
    assert(fs.existsSync(canonicalSrc), `Missing canonical asset for Harmony rawfile: ${base}`);
    assert(
      Buffer.compare(fs.readFileSync(canonicalSrc), fs.readFileSync(abs)) === 0,
      `Stale Harmony rawfile ${rel}: out of sync with ${path.relative(ROOT_DIR, canonicalSrc)} (run scripts/sync-harmony-assets.py)`
    );
    if (fs.existsSync(coreSrc)) {
      const androidCopy = path.join(androidAssetsDir, base);
      assert(
        fs.existsSync(androidCopy) && Buffer.compare(fs.readFileSync(coreSrc), fs.readFileSync(androidCopy)) === 0,
        `Stale Android asset composeApp/src/androidMain/assets/${base}: out of sync with crates/lindo-core/assets/${base}`
      );
    }
  }

  const elfTargets = [
    { entry: 'libs/arm64-v8a/liblindo_ech.so', file: path.join(HARMONY_APP_DIR, 'entry/libs/arm64-v8a/liblindo_ech.so'), expectedMachine: 183, arch: 'aarch64', required: true },
    { entry: 'libs/x86_64/liblindo_ech.so', file: path.join(HARMONY_APP_DIR, 'entry/libs/x86_64/liblindo_ech.so'), expectedMachine: 62, arch: 'x86_64', required: false },
  ];

  const elfResults = [];
  for (const target of elfTargets) {
    if (!fs.existsSync(target.file)) {
      if (target.required) {
        throw new Error(`Missing required native ELF: ${target.entry}`);
      }
      continue;
    }
    const raw = fs.readFileSync(target.file);
    assert(raw.length >= 64, `Native SO too small: ${target.entry}`);
    assert(raw[0] === 0x7f && raw[1] === 0x45 && raw[2] === 0x4c && raw[3] === 0x46, `Invalid ELF magic in ${target.entry}`);
    assert(raw[4] === 2, `${target.entry}: expected 64-bit ELF (EI_CLASS=2), got ${raw[4]}`);
    assert(raw[5] === 1, `${target.entry}: expected little-endian ELF (EI_DATA=1), got ${raw[5]}`);

    let actualMachine = raw.readUInt16LE(18);
    if (FAULT_INJECT === 'layer5_elf' && target.entry === 'libs/arm64-v8a/liblindo_ech.so') {
      actualMachine = 62; // Corrupt arm64 SO as x86_64!
    }
    if (actualMachine !== target.expectedMachine) {
      throw new Error(
        `ELF architecture mismatch in ${target.entry}: expected e_machine=${target.expectedMachine} (${target.arch}), got ${actualMachine}`
      );
    }
    const requiredCoreSymbols = [
      'lindo_core_call_sync',
      'lindo_core_start',
      'lindo_core_invoke',
      'lindo_core_register_webview_executor',
      'lindo_core_complete_webview_command',
      'missing discourse_call op',
      'ug_screentrack_verification_block_delay_ms',
    ];
    for (const sym of requiredCoreSymbols) {
      if (!raw.includes(Buffer.from(sym, 'utf8'))) {
        throw new Error(
          `Stale Harmony native SO ${target.entry}: missing required lindo-core ABI symbol "${sym}". Rebuild with ./scripts/build_harmony_ech.sh`
        );
      }
    }
    elfResults.push({
      entry: target.entry,
      arch: target.arch,
      eMachine: actualMachine,
      sizeBytes: raw.length,
      sha256: crypto.createHash('sha256').update(raw).digest('hex').slice(0, 16),
    });
  }

  const requiredMediaAssets = [
    'background.png',
    'foreground.png',
    'layered_image.json',
    'lindo_lin_amber.png',
    'lindo_lin_ceramic.png',
    'lindo_lin_champagne.png',
    'lindo_lin_sunset.png',
    'lindo_mark.png',
    'linuxdo_mark.svg',
    'mascot_expr_happy.svg',
    'mascot_expr_sleepy.svg',
    'mascot_expr_surprised.svg',
    'mascot_expr_wink.svg',
    'startIcon.png',
  ];
  const retiredMediaAssets = [
    'lindo_mascot_greeting.png',
    'lindo_mascot_reading.png',
    'lindo_mascot_rest.png',
    'lindo_mascot_retry.png',
    'lindo_mascot_success.png',
    'lindo_mascot_waiting.png',
  ];
  const mediaDir = path.join(HARMONY_APP_DIR, 'entry/src/main/resources/base/media');
  for (const asset of requiredMediaAssets) {
    const assetPath = path.join(mediaDir, asset);
    if (!fs.existsSync(assetPath) || fs.statSync(assetPath).size <= 0) {
      throw new Error(
        `Missing generated Harmony media resource: entry/src/main/resources/base/media/${asset} (run python3 scripts/sync-harmony-assets.py)`
      );
    }
  }
  for (const retired of retiredMediaAssets) {
    const retiredPath = path.join(mediaDir, retired);
    if (fs.existsSync(retiredPath)) {
      throw new Error(
        `Retired full-body mascot PNG must not exist in Harmony media resources: entry/src/main/resources/base/media/${retired}`
      );
    }
  }

  const requiredAppScopeMediaAssets = [
    'app_layered_image.json',
    'background.png',
    'foreground.png',
    'icon_bg_lin_amber.png',
    'icon_fg_lin_amber.png',
    'icon_bg_lin_ceramic.png',
    'icon_fg_lin_ceramic.png',
    'icon_bg_lin_sunset.png',
    'icon_fg_lin_sunset.png',
    'icon_bg_lin_champagne.png',
    'icon_fg_lin_champagne.png',
    'icon_bg_system.png',
    'icon_fg_happy.png',
    'icon_fg_classic.png',
    'icon_fg_official.png',
    'launcher_lin_amber.json',
    'launcher_lin_ceramic.json',
    'launcher_lin_sunset.json',
    'launcher_lin_champagne.json',
    'launcher_happy_system.json',
    'launcher_classic_system.json',
  ];
  const appScopeMediaDir = path.join(HARMONY_APP_DIR, 'AppScope/resources/base/media');
  for (const asset of requiredAppScopeMediaAssets) {
    const assetPath = path.join(appScopeMediaDir, asset);
    if (!fs.existsSync(assetPath) || fs.statSync(assetPath).size <= 0) {
      throw new Error(
        `Missing generated Harmony AppScope media resource: AppScope/resources/base/media/${asset} (run python3 scripts/sync-harmony-assets.py)`
      );
    }
  }

  const requiredDarkAppScopeMediaAssets = [
    'background.png',
    'foreground.png',
    'icon_bg_system.png',
  ];
  const darkAppScopeMediaDir = path.join(HARMONY_APP_DIR, 'AppScope/resources/dark/media');
  for (const asset of requiredDarkAppScopeMediaAssets) {
    const assetPath = path.join(darkAppScopeMediaDir, asset);
    if (!fs.existsSync(assetPath) || fs.statSync(assetPath).size <= 0) {
      throw new Error(
        `Missing generated Harmony dark AppScope media resource: AppScope/resources/dark/media/${asset} (run python3 scripts/sync-harmony-assets.py)`
      );
    }
  }

  // Verify LinDoIconCatalog includes split-pane sidebar icons required by HomeTabView/Index
  const catalogSrc = fs.readFileSync(
    path.join(HARMONY_APP_DIR, 'entry/src/main/ets/core/icons/LinDoIconCatalog.ets'),
    'utf8'
  );
  for (const requiredIcon of ['PanelRightClose', 'PanelRightOpen', 'Archive', 'Inbox']) {
    assert(
      catalogSrc.includes(`map.set('${requiredIcon}'`),
      `LinDoIconCatalog.ets missing required icon "${requiredIcon}" (run python3 scripts/sync-harmony-assets.py)`
    );
  }

  return {
    mode: 'apptest_source_and_elf',
    rawfilesVerified: requiredRawfiles.length,
    mediaAssetsVerified:
      requiredMediaAssets.length + requiredAppScopeMediaAssets.length + requiredDarkAppScopeMediaAssets.length,
    elfBinaries: elfResults,
  };
}

function runDevEcoArkTsCompile() {
  if (SKIP_ARKTS_COMPILE || FAULT_INJECT === 'layer5_elf') {
    return { executed: false, skipped: true };
  }
  if (!fs.existsSync(HVIGORW_BIN)) {
    throw new Error(`DevEco hvigorw not found at ${HVIGORW_BIN}; real ArkTS compile gate requires DevEco Studio`);
  }
  const t0 = Date.now();
  const proc = spawnSync(
    HVIGORW_BIN,
    ['--mode', 'module', '-p', 'module=entry@default', '-p', 'product=default', 'default@CompileArkTS', '--no-daemon'],
    {
      cwd: HARMONY_APP_DIR,
      env: {
        ...process.env,
        DEVECO_SDK_HOME,
        PATH: `${path.dirname(NODE_BIN)}:${path.dirname(HVIGORW_BIN)}:${process.env.PATH || ''}`,
      },
      encoding: 'utf8',
      maxBuffer: 16 * 1024 * 1024,
      timeout: 180_000,
    }
  );
  const combined = `${proc.stdout || ''}\n${proc.stderr || ''}`;
  const durationMs = Date.now() - t0;
  if (proc.status !== 0 || /COMPILE RESULT:FAIL/i.test(combined)) {
    const tail = combined.trim().split('\n').slice(-40).join('\n');
    throw new Error(`DevEco default@CompileArkTS failed (exit=${proc.status}, ${durationMs}ms):\n${tail}`);
  }
  const summaryMatch = combined.match(/COMPILE RESULT:[^\n]+/);
  return {
    executed: true,
    durationMs,
    summary: summaryMatch ? summaryMatch[0].trim() : 'BUILD SUCCESSFUL',
  };
}

function main() {
  const t0 = Date.now();
  const elfCheck = verifySourceAndElfBinaries();
  const apiAudit = runApiAndPermissionAudit();
  const arkTsCompile = runDevEcoArkTsCompile();
  const codeLinter = FAULT_INJECT === 'layer5_elf'
    ? { executed: false, skippedForFastFaultTest: true }
    : runCodeLinter();

  const summary = {
    layer: 'layer5_static_and_binary_gates',
    generatedAt: new Date().toISOString(),
    durationMs: Date.now() - t0,
    arkTsCompile,
    codeLinter,
    apiAndPermissionAudit: apiAudit,
    hapAndElfGate: elfCheck,
  };

  if (!FAULT_INJECT) {
    fs.mkdirSync(REPORT_DIR, { recursive: true });
    fs.writeFileSync(path.join(REPORT_DIR, 'static-gates.json'), JSON.stringify(summary, null, 2));
  }

  console.log(
    `OK: Layer 5 Static & ELF Gates passed (mode=${elfCheck.mode}, ELF=${elfCheck.elfBinaries.length}, ` +
    `rawfiles=${elfCheck.rawfilesVerified}/3, API>=20 guards=${apiAudit.highApiChecks.length}, ` +
    `ArkTS=${arkTsCompile.executed ? arkTsCompile.summary : 'skipped'}, ` +
    `CodeLinter prodErrors=${codeLinter.prodErrors ?? 'skipped'} warnings=${codeLinter.prodWarnings ?? 'skipped'}) (${summary.durationMs}ms)`
  );
}

try {
  main();
} catch (err) {
  console.error(`FAIL [Layer 5 Static Gates]: ${err && err.stack ? err.stack : err}`);
  process.exit(1);
}
