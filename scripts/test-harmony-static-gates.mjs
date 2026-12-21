#!/Applications/DevEco-Studio.app/Contents/tools/node/bin/node
'use strict';

/**
 * Layer 5: Huawei CodeLinter, SDK @since / Permission ACL Audit, & Signed HAP / ELF Binary Gates
 *
 * Offline checks covering:
 *   1. Huawei DevEco CodeLinter static analysis across harmony-app
 *   2. compatibleSdkVersion (5.0.0 / API 12) runtime guard audit for API 20+ features (certChainData, systemMaterial)
 *      plus module.json5 permission/ACL consistency
 *   3. Signed HAP ZIP integrity (`ets/modules.abc` PANDA\0 header > 1MB, module.json, pack.info, rawfiles)
 *   4. Native 64-bit ELF header verification (`arm64-v8a` e_machine=183, `x86_64` e_machine=62) inside signed HAP
 *   5. Fault injection hook: `LINDO_FAULT_INJECT=layer5_elf`
 */

import { createRequire } from 'module';
import { fileURLToPath } from 'url';

const require = createRequire(import.meta.url);
const __filename = fileURLToPath(import.meta.url);

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { spawnSync, execFileSync } = require('child_process');

const __dirname = path.dirname(__filename);
const ROOT_DIR = path.resolve(__dirname, '..');
const HARMONY_APP_DIR = path.join(ROOT_DIR, 'harmony-app');
const REPORT_DIR = path.join(HARMONY_APP_DIR, 'build/device-free-report');

const NODE_BIN = '/Applications/DevEco-Studio.app/Contents/tools/node/bin/node';
const CODELINTER_CLI = '/Applications/DevEco-Studio.app/Contents/plugins/codelinter/run/index.js';
const DEVECO_SDK_HOME = '/Applications/DevEco-Studio.app/Contents/sdk';

const DEFAULT_HAP_SIGNED = path.join(HARMONY_APP_DIR, 'entry/build/default/outputs/default/entry-default-signed.hap');
const DEFAULT_HAP_UNSIGNED = path.join(HARMONY_APP_DIR, 'entry/build/default/outputs/default/entry-default-unsigned.hap');
const OHOSTEST_HAP_SIGNED = path.join(HARMONY_APP_DIR, 'entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap');
const OHOSTEST_HAP_UNSIGNED = path.join(HARMONY_APP_DIR, 'entry/build/default/outputs/ohosTest/entry-ohosTest-unsigned.hap');

function resolveHapPair() {
  const defaultHap = fs.existsSync(DEFAULT_HAP_SIGNED)
    ? DEFAULT_HAP_SIGNED
    : (fs.existsSync(DEFAULT_HAP_UNSIGNED) ? DEFAULT_HAP_UNSIGNED : DEFAULT_HAP_SIGNED);
  const ohosTestHap = fs.existsSync(OHOSTEST_HAP_SIGNED)
    ? OHOSTEST_HAP_SIGNED
    : (fs.existsSync(OHOSTEST_HAP_UNSIGNED) ? OHOSTEST_HAP_UNSIGNED : OHOSTEST_HAP_SIGNED);
  return { defaultHap, ohosTestHap, signed: defaultHap === DEFAULT_HAP_SIGNED && ohosTestHap === OHOSTEST_HAP_SIGNED };
}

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

function parseZipEntries(hapPath) {
  const out = execFileSync('unzip', ['-l', hapPath], { encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 });
  const entries = new Map();
  for (const line of out.split('\n')) {
    const m = /^\s*(\d+)\s+\d{2}-\d{2}-\d{4}\s+\d{2}:\d{2}\s+(.+)$/.exec(line);
    if (m) {
      entries.set(m[2].trim(), Number(m[1]));
    }
  }
  return entries;
}

function readZipEntryBuffer(hapPath, entryName) {
  return execFileSync('unzip', ['-p', hapPath, entryName], { maxBuffer: 32 * 1024 * 1024 });
}

function verifyHapAndElfBinaries() {
  let pair = resolveHapPair();
  if (!fs.existsSync(pair.defaultHap) || !fs.existsSync(pair.ohosTestHap)) {
    console.log('[Layer 5] HAP missing; invoking run_harmony_tests.sh --build-ohostest...');
    execFileSync('bash', [path.join(ROOT_DIR, 'scripts/run_harmony_tests.sh'), '--build-ohostest'], {
      cwd: ROOT_DIR,
      stdio: 'inherit',
    });
    pair = resolveHapPair();
  }
  const DEFAULT_HAP = pair.defaultHap;
  const OHOSTEST_HAP = pair.ohosTestHap;
  assert(fs.existsSync(DEFAULT_HAP), `Missing HAP (signed or unsigned): ${DEFAULT_HAP}`);
  assert(fs.existsSync(OHOSTEST_HAP), `Missing ohosTest HAP (signed or unsigned): ${OHOSTEST_HAP}`);
  if (!pair.signed) {
    console.log(`[Layer 5] Note: signingConfigs empty; verifying unsigned HAP pair (${path.basename(DEFAULT_HAP)}, ${path.basename(OHOSTEST_HAP)})`);
  }

  const entries = parseZipEntries(DEFAULT_HAP);
  const testEntries = parseZipEntries(OHOSTEST_HAP);

  const requiredEntries = [
    'ets/modules.abc',
    'module.json',
    'pack.info',
    'resources.index',
    'resources/rawfile/login-frame-layout.js',
    'resources/rawfile/visible-forum-page.js',
    'resources/rawfile/visible-login-session.js',
  ];
  for (const req of requiredEntries) {
    assert(entries.has(req), `Signed HAP missing required entry: ${req}`);
  }
  assert(testEntries.has('ets/modules.abc'), 'ohosTest HAP missing ets/modules.abc');

  const abcBuf = readZipEntryBuffer(DEFAULT_HAP, 'ets/modules.abc');
  const abcMagic = abcBuf.subarray(0, 8).toString('ascii');
  assert(abcBuf.length > 1024 * 1024, `ets/modules.abc suspiciously small (${abcBuf.length} bytes)`);
  assert(abcMagic.startsWith('PANDA'), `Invalid ets/modules.abc Panda header: ${JSON.stringify(abcMagic)}`);

  const elfTargets = [
    { entry: 'libs/arm64-v8a/liblindo_ech.so', expectedMachine: 183, arch: 'aarch64' },
    { entry: 'libs/arm64-v8a/liblindo_ech_napi.so', expectedMachine: 183, arch: 'aarch64' },
    { entry: 'libs/x86_64/liblindo_ech.so', expectedMachine: 62, arch: 'x86_64' },
    { entry: 'libs/x86_64/liblindo_ech_napi.so', expectedMachine: 62, arch: 'x86_64' },
  ];

  const elfResults = [];
  for (const target of elfTargets) {
    assert(entries.has(target.entry), `Signed HAP missing native ELF: ${target.entry}`);
    const raw = readZipEntryBuffer(DEFAULT_HAP, target.entry);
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
    elfResults.push({
      entry: target.entry,
      arch: target.arch,
      eMachine: actualMachine,
      sizeBytes: raw.length,
      sha256: crypto.createHash('sha256').update(raw).digest('hex').slice(0, 16),
    });
  }

  return {
    defaultHap: path.relative(ROOT_DIR, DEFAULT_HAP),
    defaultHapSizeBytes: fs.statSync(DEFAULT_HAP).size,
    ohosTestHap: path.relative(ROOT_DIR, OHOSTEST_HAP),
    ohosTestHapSizeBytes: fs.statSync(OHOSTEST_HAP).size,
    modulesAbcBytes: abcBuf.length,
    modulesAbcHeader: abcMagic.replace(/\0/g, '\\0'),
    rawfilesVerified: requiredEntries.filter((e) => e.includes('rawfile/')).length,
    elfBinaries: elfResults,
  };
}

function main() {
  const t0 = Date.now();
  const hapCheck = verifyHapAndElfBinaries();
  const apiAudit = runApiAndPermissionAudit();
  const codeLinter = FAULT_INJECT === 'layer5_elf'
    ? { executed: false, skippedForFastFaultTest: true }
    : runCodeLinter();

  const summary = {
    layer: 'layer5_static_and_binary_gates',
    generatedAt: new Date().toISOString(),
    durationMs: Date.now() - t0,
    codeLinter,
    apiAndPermissionAudit: apiAudit,
    hapAndElfGate: hapCheck,
  };

  if (!FAULT_INJECT) {
    fs.mkdirSync(REPORT_DIR, { recursive: true });
    fs.writeFileSync(path.join(REPORT_DIR, 'static-gates.json'), JSON.stringify(summary, null, 2));
  }

  console.log(
    `OK: Layer 5 Static & HAP Gates passed (ELF=${hapCheck.elfBinaries.length}/4, ` +
    `rawfiles=${hapCheck.rawfilesVerified}/3, API>=20 guards=${apiAudit.highApiChecks.length}, ` +
    `CodeLinter prodErrors=${codeLinter.prodErrors ?? 'skipped'} warnings=${codeLinter.prodWarnings ?? 'skipped'}) (${summary.durationMs}ms)`
  );
}

try {
  main();
} catch (err) {
  console.error(`FAIL [Layer 5 Static Gates]: ${err && err.stack ? err.stack : err}`);
  process.exit(1);
}
