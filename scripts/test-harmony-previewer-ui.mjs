#!/Applications/DevEco-Studio.app/Contents/tools/node/bin/node
'use strict';

/**
 * Layer 1: Headless ArkUI Previewer Multi-Form-Factor UI + Coordinate Hit-Test + Huawei UX Audit
 *
 * Drives Huawei DevEco Studio's real C++ ArkUI `Previewer` over Unix domain socket (`commandPipe`)
 * and WebSocket (`JPEG` surface frames) across 5 device geometries, asserting:
 *   1. Real interactive UI navigation via coordinate taps (`MousePress` / `MouseRelease`) and `BackClicked`
 *   2. Zero glass/translucent overlay hit-test occlusion on toolbar & bottom dock controls
 *   3. Zero pairwise bounding-box collisions or out-of-viewport overflows across form factors
 *   4. Single-pane (phone, narrow, 16:10 flip) vs dual-pane (unfolded foldable, tablet) continuity
 *   5. Dark mode rendering delta and Huawei `UxTestService/config/rule_config_en.json` static audit
 */

import { createRequire } from 'module';
import { fileURLToPath } from 'url';
const require = createRequire(import.meta.url);
const __filename = fileURLToPath(import.meta.url);

const fs = require('fs');
const path = require('path');
const __dirname = path.dirname(__filename);
const net = require('net');
const crypto = require('crypto');
const { spawn, execFileSync } = require('child_process');
const WebSocket = require('/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/ws');

const ROOT_DIR = path.resolve(__dirname, '..');
const HARMONY_APP_DIR = path.join(ROOT_DIR, 'harmony-app');
const PREVIEW_ROOT = path.join(HARMONY_APP_DIR, 'entry/.preview');
const REPORT_DIR = path.join(HARMONY_APP_DIR, 'build/device-free-report');
const SCREENSHOT_DIR = path.join(REPORT_DIR, 'screenshots');

const DEVECO_SDK_HOME = '/Applications/DevEco-Studio.app/Contents/sdk';
const HVIGORW = '/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw';
const PREVIEWER_BIN = '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/previewer/common/bin/Previewer';
const HMS_PREVIEWER_HSP = '/Applications/DevEco-Studio.app/Contents/sdk/default/hms/previewer';
const UX_RULE_CONFIG_EN = '/Applications/DevEco-Studio.app/Contents/tools/UxTestService/config/rule_config_en.json';

const FAULT_INJECT = process.env.LINDO_FAULT_INJECT || '';
const FAST_FAULT_MODE = process.argv.includes('--fast-fault') || FAULT_INJECT === 'layer1_hittest' || FAULT_INJECT === 'layer1_overlap';
const SKIP_PREVIEW_BUILD = process.argv.includes('--skip-preview-build');

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function assert(cond, message) {
  if (!cond) {
    throw new Error(message);
  }
}

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function getFreePort() {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.once('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      srv.close(() => resolve(addr.port));
    });
  });
}

function ensurePreviewBuild() {
  const loaderEtsDir = path.join(PREVIEW_ROOT, 'default/intermediates/loader_out/default/ets');
  const loaderJson = path.join(PREVIEW_ROOT, 'default/intermediates/loader/default/loader.json');
  const resDir = path.join(PREVIEW_ROOT, 'default/intermediates/res/default');
  let buildDurationMs = 0;

  if (!SKIP_PREVIEW_BUILD || !fs.existsSync(loaderEtsDir) || !fs.existsSync(loaderJson)) {
    const t0 = Date.now();
    console.log('[Layer 1] Running hvigorw PreviewBuild...');
    execFileSync(
      HVIGORW,
      [
        '--mode', 'module',
        '-p', 'module=entry@default',
        '-p', 'product=default',
        '-p', 'pageType=page',
        '-p', 'compileResInc=true',
        '-p', 'previewMode=true',
        '-p', 'buildRoot=.preview',
        '-p', 'unit.test.replace.page=pages/Index',
        '-p', 'compileHspDependencies=true',
        '-p', 'mainModule=_preview',
        'PreviewBuild',
        '--no-daemon',
      ],
      {
        cwd: HARMONY_APP_DIR,
        env: { ...process.env, DEVECO_SDK_HOME },
        stdio: 'inherit',
      }
    );
    buildDurationMs = Date.now() - t0;
  }

  // StageContext::ParseMockJsonFile reads res/default/mock-config.json rather than process_profile/default/mock-config.json.
  const srcMock = path.join(PREVIEW_ROOT, 'default/intermediates/process_profile/default/mock-config.json');
  const dstMock = path.join(resDir, 'mock-config.json');
  if (fs.existsSync(srcMock)) {
    fs.mkdirSync(resDir, { recursive: true });
    fs.copyFileSync(srcMock, dstMock);
  }
  const cfgDir = path.join(PREVIEW_ROOT, 'config');
  fs.mkdirSync(cfgDir, { recursive: true });
  fs.writeFileSync(path.join(cfgDir, 'buildConfig.json'), JSON.stringify({ aceModuleBuild: loaderEtsDir }));

  assert(fs.existsSync(loaderEtsDir), `Missing PreviewBuild ets output: ${loaderEtsDir}`);
  assert(fs.existsSync(dstMock), `Missing copied mock-config.json: ${dstMock}`);
  return { buildDurationMs, loaderEtsDir, loaderJson, resDir };
}

function parseRect(rectStr) {
  const parts = String(rectStr || '0,0,0,0').split(',').map((v) => Number.parseFloat(v.trim()));
  const x = Number.isFinite(parts[0]) ? parts[0] : 0;
  const y = Number.isFinite(parts[1]) ? parts[1] : 0;
  const w = Number.isFinite(parts[2]) ? parts[2] : 0;
  const h = Number.isFinite(parts[3]) ? parts[3] : 0;
  return {
    x,
    y,
    w,
    h,
    right: x + w,
    bottom: y + h,
    cx: Math.round(x + w / 2),
    cy: Math.round(y + h / 2),
    area: Math.max(0, w) * Math.max(0, h),
  };
}

function rectIntersection(a, b) {
  const left = Math.max(a.x, b.x);
  const top = Math.max(a.y, b.y);
  const right = Math.min(a.right, b.right);
  const bottom = Math.min(a.bottom, b.bottom);
  const w = Math.max(0, right - left);
  const h = Math.max(0, bottom - top);
  return { left, top, w, h, area: w * h };
}

function walkTree(node, fn, parent = null, depth = 0, pathIds = []) {
  if (!node || typeof node !== 'object') return;
  const vis = node.$attrs && node.$attrs.visibility;
  if (vis === 'Visibility.None' || vis === 'Visibility.Hidden') {
    return;
  }
  const nextPath = pathIds.concat(node.$ID !== undefined ? [node.$ID] : []);
  fn(node, parent, depth, nextPath);
  const children = Array.isArray(node.$children) ? node.$children : [];
  for (const child of children) {
    walkTree(child, fn, node, depth + 1, nextPath);
  }
}

function findNodes(tree, predicate, includeZeroSize = false) {
  const matches = [];
  walkTree(tree, (node, parent, depth, pathIds) => {
    const rect = parseRect(node.$rect);
    if (!includeZeroSize && (rect.w <= 0 || rect.h <= 0)) {
      return;
    }
    if (predicate(node, parent, depth, pathIds)) {
      matches.push({ node, parent, depth, pathIds, rect });
    }
  });
  return matches;
}

function nodeById(tree, id) {
  return findNodes(tree, (n) => n.$attrs && n.$attrs.id === id)[0] || null;
}

function nodeByText(tree, snippet) {
  return findNodes(tree, (n) => {
    const a = n.$attrs || {};
    const txt = [a.content, a.value, a.label, a.placeholder, a.accessibilityText].filter(Boolean).join(' ');
    return txt.includes(snippet);
  })[0] || null;
}

function extractJpegFromFrame(buf) {
  const soiIdx = buf.indexOf(Buffer.from([0xff, 0xd8, 0xff]));
  if (soiIdx === -1) return null;
  let eoiIdx = -1;
  for (let i = buf.length - 2; i >= soiIdx + 2; i--) {
    if (buf[i] === 0xff && buf[i + 1] === 0xd9) {
      eoiIdx = i + 2;
      break;
    }
  }
  return eoiIdx !== -1 ? buf.subarray(soiIdx, eoiIdx) : buf.subarray(soiIdx);
}

function parseJpegDimensions(jpegBuf) {
  if (!jpegBuf || jpegBuf.length < 4 || jpegBuf[0] !== 0xff || jpegBuf[1] !== 0xd8) {
    return null;
  }
  let offset = 2;
  while (offset + 4 < jpegBuf.length) {
    if (jpegBuf[offset] !== 0xff) {
      offset++;
      continue;
    }
    const marker = jpegBuf[offset + 1];
    if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      offset += 2;
      continue;
    }
    if (marker === 0xd9 || marker === 0xda) break;
    const len = jpegBuf.readUInt16BE(offset + 2);
    if (marker === 0xc0 || marker === 0xc1 || marker === 0xc2) {
      if (offset + 9 <= jpegBuf.length) {
        return {
          height: jpegBuf.readUInt16BE(offset + 5),
          width: jpegBuf.readUInt16BE(offset + 7),
        };
      }
      break;
    }
    offset += 2 + len;
  }
  return null;
}

class PreviewerSession {
  constructor(profile, buildPaths) {
    this.profile = profile;
    this.buildPaths = buildPaths;
    this.sid = `lp_df_${process.pid}_${profile.id}_${Date.now()}`;
    this.pipePath = `/tmp/${this.sid}_commandPipe`;
    this.cfgPath = `/tmp/${this.sid}_cfg.json`;
    this.pipeServer = null;
    this.pipeSock = null;
    this.ws = null;
    this.proc = null;
    this.inspectors = [];
    this.messages = [];
    this.latestJpeg = null;
    this.frameCount = 0;
    this.logs = [];
  }

  async start() {
    const port = await getFreePort();
    fs.writeFileSync(this.cfgPath, JSON.stringify({ aceModuleBuild: this.buildPaths.loaderEtsDir }));
    try { fs.unlinkSync(this.pipePath); } catch {}

    this.pipeServer = net.createServer();
    let byteBuf = Buffer.alloc(0);
    this.pipeServer.on('connection', (sock) => {
      this.pipeSock = sock;
      sock.on('data', (chunk) => {
        byteBuf = Buffer.concat([byteBuf, Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk)]);
        let sepIdx = byteBuf.indexOf(0);
        while (sepIdx !== -1) {
          const pkt = byteBuf.subarray(0, sepIdx).toString('utf8');
          byteBuf = byteBuf.subarray(sepIdx + 1);
          sepIdx = byteBuf.indexOf(0);
          if (!pkt.trim()) continue;
          try {
            const obj = JSON.parse(pkt);
            if (obj.command === 'inspector' && typeof obj.result === 'string' && obj.result.length > 20) {
              this.inspectors.push(JSON.parse(obj.result));
            } else {
              this.messages.push(obj);
            }
          } catch {}
        }
      });
    });
    await new Promise((resolve, reject) => {
      this.pipeServer.once('error', reject);
      this.pipeServer.listen(this.pipePath, resolve);
    });

    const args = [
      '-refresh', 'region',
      '-projectID', 'lindo_df',
      '-ts', 'trace_' + this.sid,
      '-j', this.buildPaths.loaderEtsDir,
      '-s', this.sid,
      '-cpm', 'false',
      '-device', this.profile.device,
      '-shape', 'rect',
      '-sd', String(this.profile.sd),
      '-or', String(this.profile.width), String(this.profile.height),
      '-cr', String(this.profile.width), String(this.profile.height),
      '-f', this.cfgPath,
      '-n', 'entry',
      '-av', 'ACE_2_0',
      '-url', 'pages/Index',
      '-pages', 'main_pages',
      '-arp', this.buildPaths.resDir,
      '-pm', 'Stage',
      '-l', 'zh_CN',
      '-cm', this.profile.colorMode || 'light',
      '-o', this.profile.orientation || 'portrait',
      '-ljPath', this.buildPaths.loaderJson,
      '-lws', String(port),
      '-hsp', HMS_PREVIEWER_HSP,
    ];

    this.proc = spawn(PREVIEWER_BIN, args, { cwd: path.dirname(PREVIEWER_BIN) });
    const pushLog = (l) => {
      if (l.trim() && !l.includes('[gc] ')) {
        this.logs.push(l);
        if (this.logs.length > 80) this.logs.shift();
      }
    };
    this.proc.stdout.on('data', (d) => {
      for (const l of d.toString().split('\n')) pushLog(l);
    });
    this.proc.stderr.on('data', (d) => {
      for (const l of d.toString().split('\n')) pushLog(l);
    });

    for (let i = 0; i < 80 && !this.pipeSock; i++) {
      await sleep(100);
    }
    assert(this.pipeSock, `[${this.profile.id}] Previewer failed to connect commandPipe; tail logs: ${this.logs.slice(-10).join(' | ')}`);

    for (let i = 0; i < 40; i++) {
      try {
        this.ws = await new Promise((resolve, reject) => {
          const w = new WebSocket(`ws://127.0.0.1:${port}/${this.sid}`);
          w.once('open', () => resolve(w));
          w.once('error', reject);
        });
        break;
      } catch {
        await sleep(150);
      }
    }
    assert(this.ws, `[${this.profile.id}] Previewer WebSocket failed to open`);

    this.ws.on('message', (data) => {
      const b = Buffer.isBuffer(data) ? data : Buffer.from(data);
      const jpg = extractJpegFromFrame(b);
      if (jpg && jpg.length >= 2048) {
        this.latestJpeg = jpg;
        this.frameCount++;
      }
    });

    for (let i = 0; i < 80 && (this.inspectors.length === 0 || !this.latestJpeg); i++) {
      await sleep(100);
    }
    await sleep(350);
    assert(this.inspectors.length > 0, `[${this.profile.id}] Previewer produced no initial inspector tree`);
    assert(this.latestJpeg, `[${this.profile.id}] Previewer produced no initial JPEG surface frame`);
    return this.latestTree();
  }

  latestTree() {
    return this.inspectors[this.inspectors.length - 1];
  }

  sendCmd(obj) {
    assert(this.pipeSock, 'commandPipe closed');
    this.pipeSock.write(JSON.stringify({ version: '1.0.1', ...obj }) + '\0');
  }

  async pullInspector(timeoutMs = 3500) {
    const before = this.inspectors.length;
    this.sendCmd({ type: 'action', command: 'inspector' });
    const start = Date.now();
    while (Date.now() - start < timeoutMs) {
      if (this.inspectors.length > before) {
        return this.latestTree();
      }
      await sleep(60);
    }
    return this.latestTree();
  }

  async waitSettled(prevInspectorCount, minWaitMs = 650, maxWaitMs = 2200) {
    const start = Date.now();
    let seenUpdate = false;
    while (Date.now() - start < maxWaitMs) {
      if (this.inspectors.length > prevInspectorCount) {
        seenUpdate = true;
        prevInspectorCount = this.inspectors.length;
        await sleep(280);
        if (this.inspectors.length === prevInspectorCount && Date.now() - start >= minWaitMs) {
          break;
        }
      } else {
        if (seenUpdate && Date.now() - start >= minWaitMs) break;
        if (Date.now() - start >= 1100 && !seenUpdate) break;
        await sleep(80);
      }
    }
    await sleep(250);
    return this.pullInspector();
  }

  async tapPoint(x, y, waitMs = 3500) {
    const cx = Math.max(1, Math.min(this.profile.width - 1, Math.round(x)));
    const cy = Math.max(1, Math.min(this.profile.height - 1, Math.round(y)));
    const before = this.inspectors.length;
    this.sendCmd({ type: 'action', command: 'MousePress', args: { x: cx, y: cy } });
    await sleep(70);
    this.sendCmd({ type: 'action', command: 'MouseRelease', args: { x: cx, y: cy } });
    return this.waitSettled(before, 350, waitMs);
  }

  async tapRect(rect, waitMs = 3500) {
    assert(rect && rect.w > 0 && rect.h > 0, 'Cannot tap zero-sized rect');
    return this.tapPoint(rect.cx, rect.cy, waitMs);
  }

  async tapNode(finderFn, label) {
    const tree = this.latestTree();
    const match = finderFn(tree);
    assert(match, `[${this.profile.id}] Target node not found for tap: ${label}`);
    return this.tapRect(match.rect);
  }

  async swipeVertical(x, fromY, toY, steps = 14, waitMs = 2400) {
    const cx = Math.max(1, Math.min(this.profile.width - 1, Math.round(x)));
    const y0 = Math.max(1, Math.min(this.profile.height - 1, Math.round(fromY)));
    const y1 = Math.max(1, Math.min(this.profile.height - 1, Math.round(toY)));
    const settleBack = y1 > y0 ? Math.max(1, y1 - 1) : Math.min(this.profile.height - 1, y1 + 1);
    const before = this.inspectors.length;
    this.sendCmd({ type: 'action', command: 'MousePress', args: { x: cx, y: y0 } });
    await sleep(60);
    for (let i = 1; i <= steps; i++) {
      const cy = Math.round(y0 + ((y1 - y0) * i) / steps);
      this.sendCmd({ type: 'action', command: 'MouseMove', args: { x: cx, y: cy } });
      await sleep(50);
    }
    // Non-duplicate micro-settle points keep Previewer dispatching to C++ VelocityTracker with <20px/s tail speed
    await sleep(75);
    this.sendCmd({ type: 'action', command: 'MouseMove', args: { x: cx, y: settleBack } });
    await sleep(75);
    this.sendCmd({ type: 'action', command: 'MouseMove', args: { x: cx, y: y1 } });
    await sleep(75);
    this.sendCmd({ type: 'action', command: 'MouseRelease', args: { x: cx, y: y1 } });
    return this.waitSettled(before, 400, waitMs);
  }

  async pressBack(waitMs = 3000) {
    const before = this.inspectors.length;
    this.sendCmd({ type: 'action', command: 'BackClicked', args: '' });
    return this.waitSettled(before, 350, waitMs);
  }

  async waitForTree(predicate, timeoutMs = 4500, intervalMs = 280) {
    const deadline = Date.now() + timeoutMs;
    let tree = await this.pullInspector();
    while (!predicate(tree) && Date.now() < deadline) {
      await sleep(intervalMs);
      tree = await this.pullInspector();
    }
    return tree;
  }

  async setColorMode(mode) {
    const before = this.inspectors.length;
    const beforeFrames = this.frameCount;
    this.sendCmd({ type: 'set', command: 'ColorMode', args: { ColorMode: mode } });
    const t0 = Date.now();
    while (Date.now() - t0 < 2500) {
      if (this.inspectors.length > before || this.frameCount > beforeFrames) break;
      await sleep(80);
    }
    await sleep(450);
    return this.latestTree();
  }

  captureScreenshot(filename) {
    const jpg = this.latestJpeg;
    assert(jpg && jpg.length >= 4096, `[${this.profile.id}] Screenshot buffer missing or too small for ${filename}`);
    assert(jpg[0] === 0xff && jpg[1] === 0xd8, `[${this.profile.id}] Invalid JPEG SOI header for ${filename}`);
    const dims = parseJpegDimensions(jpg);
    fs.mkdirSync(SCREENSHOT_DIR, { recursive: true });
    const outPath = path.join(SCREENSHOT_DIR, filename);
    fs.writeFileSync(outPath, jpg);
    return {
      file: filename,
      path: outPath,
      bytes: jpg.length,
      sha256: sha256(jpg),
      dimensions: dims,
      tree: this.latestTree(),
      jpg,
    };
  }

  async close() {
    try {
      if (this.pipeSock && !this.pipeSock.destroyed) {
        this.sendCmd({ type: 'set', command: 'exit', args: '' });
      }
    } catch {}
    await sleep(120);
    try { if (this.ws) this.ws.close(); } catch {}
    try { if (this.pipeServer) this.pipeServer.close(); } catch {}
    try {
      if (this.proc && this.proc.exitCode === null) {
        this.proc.kill('SIGKILL');
      }
    } catch {}
    try { fs.unlinkSync(this.cfgPath); } catch {}
    try { fs.unlinkSync(this.pipePath); } catch {}
  }
}

function assertToolbarAligned(matches, label, maxDeltaCyPx = 8, maxOverlapPx = 3) {
  assert(matches.length >= 2, `[${label}] expected >=2 visible controls, found ${matches.length}`);
  const sorted = [...matches].sort((a, b) => a.rect.x - b.rect.x);
  const cys = sorted.map((m) => m.rect.cy);
  const spread = Math.max(...cys) - Math.min(...cys);
  assert(spread <= maxDeltaCyPx, `[${label}] vertical misalignment spread=${spread}px > ${maxDeltaCyPx}px (${cys.join(',')})`);
  for (let i = 0; i < sorted.length; i++) {
    assert(sorted[i].rect.w > 0 && sorted[i].rect.h > 0, `[${label}] control ${i} has zero area`);
    for (let j = i + 1; j < sorted.length; j++) {
      const ov = rectIntersection(sorted[i].rect, sorted[j].rect);
      assert(
        ov.w <= maxOverlapPx || ov.h <= maxOverlapPx,
        `[${label}] controls ${sorted[i].node.$attrs?.id || i} and ${sorted[j].node.$attrs?.id || j} overlap (${ov.w.toFixed(1)}x${ov.h.toFixed(1)}px)`
      );
    }
  }
}

function assertPairwiseNonOverlap(nodes, label, maxOverlapPx = 4) {
  let effectiveNodes = nodes.map((m) => ({
    id: m.node.$attrs?.id || m.node.$type || 'node',
    rect: { ...m.rect },
  }));
  if (FAULT_INJECT === 'layer1_overlap' && effectiveNodes.length >= 2) {
    effectiveNodes[1].rect = { ...effectiveNodes[0].rect };
  }
  for (let i = 0; i < effectiveNodes.length; i++) {
    for (let j = i + 1; j < effectiveNodes.length; j++) {
      const ov = rectIntersection(effectiveNodes[i].rect, effectiveNodes[j].rect);
      if (ov.w > maxOverlapPx && ov.h > maxOverlapPx) {
        throw new Error(
          `[${label}] geometry overlap between "${effectiveNodes[i].id}" and "${effectiveNodes[j].id}": ${ov.w.toFixed(1)}x${ov.h.toFixed(1)}px`
        );
      }
    }
  }
}

function assertNoGlassHitTestOcclusion(tree, targetIds, label) {
  const linear = [];
  walkTree(tree, (node, _parent, _d, pathIds) => {
    linear.push({
      node,
      idSet: new Set(pathIds),
      rect: parseRect(node.$rect),
    });
  });

  if (FAULT_INJECT === 'layer1_hittest') {
    const targetIdx = linear.findIndex((entry) => targetIds.includes(entry.node.$attrs?.id));
    if (targetIdx !== -1) {
      linear.splice(targetIdx + 1, 0, {
        node: {
          $type: 'Row',
          $ID: -9999,
          $attrs: {
            id: 'fault_injected_glass_overlay',
            touchable: true,
            hitTestBehavior: 'HitTestMode.Default',
            visibility: 'Visibility.Visible',
          },
          $rect: linear[targetIdx].node.$rect,
        },
        idSet: new Set([-9999]),
        rect: { ...linear[targetIdx].rect },
      });
    }
  }

  for (const targetId of targetIds) {
    const idx = linear.findIndex((e) => e.node.$attrs?.id === targetId);
    if (idx === -1) continue;
    const target = linear[idx];
    if (target.rect.area <= 0) continue;

    for (let k = idx + 1; k < linear.length; k++) {
      const later = linear[k];
      // Ancestor/descendant cannot occlude (descendant is inside container; container walked earlier)
      if (later.idSet.has(target.node.$ID)) continue;
      if (target.idSet.has(later.node.$ID)) continue;
      const attrs = later.node.$attrs || {};
      if (attrs.visibility === 'Visibility.Hidden' || attrs.visibility === 'Visibility.None') continue;
      const touchable = attrs.touchable !== false;
      const htb = String(attrs.hitTestBehavior || 'HitTestMode.Default');
      if (!touchable || htb === 'HitTestMode.Transparent' || htb === 'HitTestMode.None') continue;

      // Only flag siblings/later layers that actually cover the target's tap center AND have interactive semantics, backdropBlur/backgroundBlurStyle, or explicit fault overlay
      const hasBlur = Boolean(
        attrs.backdropBlur > 0 ||
        (attrs.backgroundBlurStyle && String(attrs.backgroundBlurStyle.value || '') !== 'BlurStyle.NONE') ||
        attrs.id === 'fault_injected_glass_overlay' ||
        (attrs.onClick !== undefined)
      );
      if (!hasBlur) continue;

      const coversCenter =
        target.rect.cx >= later.rect.x &&
        target.rect.cx <= later.rect.right &&
        target.rect.cy >= later.rect.y &&
        target.rect.cy <= later.rect.bottom;
      const ov = rectIntersection(target.rect, later.rect);
      if (coversCenter && ov.area >= target.rect.area * 0.55) {
        throw new Error(
          `[${label}] hit-test occlusion on "${targetId}" by later node "${attrs.id || later.node.$type}" (hitTestBehavior=${htb}, overlap=${Math.round((ov.area / target.rect.area) * 100)}%)`
        );
      }
    }
  }
}

function assertInViewport(nodes, widthPx, heightPx, label, tolPx = 2) {
  for (const m of nodes) {
    if (m.rect.w <= 0 || m.rect.h <= 0) continue;
    assert(
      m.rect.x >= -tolPx &&
      m.rect.right <= widthPx + tolPx &&
      m.rect.y >= -tolPx &&
      m.rect.bottom <= heightPx + tolPx,
      `[${label}] control "${m.node.$attrs?.id || m.node.$type}" out of viewport (${m.rect.x},${m.rect.y}..${m.rect.right},${m.rect.bottom}) for ${widthPx}x${heightPx}`
    );
  }
}

function evaluateHuaweiUxRules(captures) {
  let ruleConfig = {};
  if (fs.existsSync(UX_RULE_CONFIG_EN)) {
    ruleConfig = JSON.parse(fs.readFileSync(UX_RULE_CONFIG_EN, 'utf8'));
  }

  const ruleChecks = {
    '7.1.1.1.1': { name: ruleConfig['7.1.1.1.1']?.name || 'System Return', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.1.1.2.1': { name: ruleConfig['7.1.1.2.1']?.name || 'Basic Layout Requirements', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.1.1.3.3': { name: ruleConfig['7.1.1.3.3']?.name || 'Click Hotspot', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.1.1.4.2': { name: ruleConfig['7.1.1.4.2']?.name || 'Font Size', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.1.2.1.1': { name: ruleConfig['7.1.2.1.1']?.name || 'Bottom Navigation Bar Adaptation', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.1.2.5.1': { name: ruleConfig['7.1.2.5.1']?.name || 'Display Normally in Dark Mode', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.2.2.1.1': { name: ruleConfig['7.2.2.1.1']?.name || 'Large-Screen Basic Layout', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.3.1.1.1': { name: ruleConfig['7.3.1.1.1']?.name || 'Foldable Continuity', hardFailures: [], advisories: [], checkedScreens: 0 },
    '7.99.1.1.2': { name: ruleConfig['7.99.1.1.2']?.name || 'Viewport Bounds', hardFailures: [], advisories: [], checkedScreens: 0 },
  };

  for (const cap of captures) {
    const scale = cap.sd / 160;
    const { tree, width, height, screenName } = cap;

    // 7.1.1.1.1 System Return on non-top-level views (dual-pane split reader uses pane collapse / split close instead of pushed back arrow)
    if (screenName.includes('search') || screenName.includes('reader')) {
      ruleChecks['7.1.1.1.1'].checkedScreens++;
      const isDualPaneReader = screenName.includes('dualpane');
      const hasBack = Boolean(
        nodeById(tree, 'search_back') ||
        nodeById(tree, 'reader_back') ||
        (isDualPaneReader && (
          nodeById(tree, 'reader_split_close') ||
          nodeByText(tree, '收起话题列表') ||
          nodeByText(tree, '展开话题列表')
        ))
      );
      if (!hasBack) {
        ruleChecks['7.1.1.1.1'].hardFailures.push(`${screenName}: missing explicit back affordance`);
      }
    }

    // 7.1.1.4.2 Font Size >= 8fp & 7.1.1.3.3 Hotspot & 7.99.1.1.2 Bounds
    ruleChecks['7.1.1.4.2'].checkedScreens++;
    ruleChecks['7.1.1.3.3'].checkedScreens++;
    ruleChecks['7.99.1.1.2'].checkedScreens++;

    const idNodes = findNodes(tree, (n) => n.$attrs && typeof n.$attrs.id === 'string' && n.$attrs.visibility !== 'Visibility.Hidden');
    for (const entry of idNodes) {
      const id = entry.node.$attrs.id;
      const wVp = entry.rect.w / scale;
      const hVp = entry.rect.h / scale;
      if (wVp > 0 && hVp > 0) {
        if (entry.rect.x < -3 || entry.rect.right > width + 3 || entry.rect.y < -3 || entry.rect.bottom > height + 3) {
          ruleChecks['7.99.1.1.2'].hardFailures.push(`${screenName}:${id} out of bounds (${entry.rect.x},${entry.rect.y}..${entry.rect.right},${entry.rect.bottom})`);
        }
        // Interactive icons/buttons should maintain usable tap targets (>= 24vp hard, >= 40vp Huawei spec advisory)
        const isActionBtn = id.includes('btn') || id.startsWith('bottom_nav_') || id === 'reader_back' || id === 'reader_more_actions' || id === 'home_global_search';
        if (isActionBtn && (wVp < 24 || hVp < 24)) {
          ruleChecks['7.1.1.3.3'].hardFailures.push(`${screenName}:${id} too small (${wVp.toFixed(1)}x${hVp.toFixed(1)}vp < 24vp)`);
        } else if (isActionBtn && (wVp < 40 || hVp < 40)) {
          ruleChecks['7.1.1.3.3'].advisories.push(`${screenName}:${id} hotspot ${wVp.toFixed(1)}x${hVp.toFixed(1)}vp (< 40vp Huawei spec recommendation)`);
        }
      }
    }

    const textNodes = findNodes(tree, (n) => n.$type === 'Text' && n.$attrs && n.$attrs.fontSize);
    for (const t of textNodes) {
      const raw = String(t.node.$attrs.fontSize);
      const val = Number.parseFloat(raw);
      if (Number.isFinite(val) && val > 0 && val < 8) {
        ruleChecks['7.1.1.4.2'].hardFailures.push(`${screenName}: text "${t.node.$attrs.content || ''}" fontSize=${raw} < 8fp`);
      }
    }

    // 7.1.2.1.1 Bottom nav bar clearance
    const dock = nodeById(tree, 'main_navigation_dock');
    if (dock && dock.rect.h > 0) {
      ruleChecks['7.1.2.1.1'].checkedScreens++;
      if (dock.rect.bottom > height + 1) {
        ruleChecks['7.1.2.1.1'].hardFailures.push(`${screenName}: main_navigation_dock overflows bottom (${dock.rect.bottom} > ${height})`);
      }
    }

    // 7.1.1.2.1 / 7.2.2.1.1 Basic Layout recorded as checked by runtime layout assertions
    if (width >= 1600) {
      ruleChecks['7.2.2.1.1'].checkedScreens++;
    } else {
      ruleChecks['7.1.1.2.1'].checkedScreens++;
    }
  }

  // Dark Mode delta check (7.1.2.5.1)
  const lightWelcome = captures.find((c) => c.screenName === '01-phone-welcome-light.jpg');
  const darkWelcome = captures.find((c) => c.screenName === '02-phone-welcome-dark.jpg');
  if (lightWelcome && darkWelcome) {
    ruleChecks['7.1.2.5.1'].checkedScreens = 2;
    if (lightWelcome.sha256 === darkWelcome.sha256) {
      ruleChecks['7.1.2.5.1'].hardFailures.push('WelcomeView light and dark mode rendered identical JPEG frame');
    }
  }

  // Foldable continuity check (7.3.1.1.1)
  const flip = captures.find((c) => c.screenName === '11-flip-foldable-16x10.jpg');
  const unfolded = captures.find((c) => c.screenName === '12-book-foldable-unfolded.jpg');
  if (flip && unfolded) {
    ruleChecks['7.3.1.1.1'].checkedScreens = 2;
  }

  const totalHardFailures = Object.values(ruleChecks).reduce((acc, r) => acc + r.hardFailures.length, 0);
  const totalAdvisories = Object.values(ruleChecks).reduce((acc, r) => acc + r.advisories.length, 0);
  return {
    ruleConfigLoaded: fs.existsSync(UX_RULE_CONFIG_EN),
    ruleConfigPath: UX_RULE_CONFIG_EN,
    totalScreensAudited: captures.length,
    totalHardFailures,
    totalAdvisories,
    rules: ruleChecks,
  };
}

async function runPhoneProfile(buildPaths, captures, results) {
  const profile = {
    id: 'phone',
    label: 'Standard Phone (1080x2340 @ 480dpi)',
    device: 'phone',
    width: 1080,
    height: 2340,
    sd: 480,
    orientation: 'portrait',
    colorMode: 'light',
  };
  const session = new PreviewerSession(profile, buildPaths);
  const steps = [];
  const t0 = Date.now();

  try {
    let tree = await session.start();
    const guestBtn = nodeByText(tree, '先逛逛');
    assert(guestBtn, '[phone] WelcomeView missing "先逛逛" button');
    assertInViewport([guestBtn], profile.width, profile.height, 'phone-welcome');
    const c1 = session.captureScreenshot('01-phone-welcome-light.jpg');
    captures.push({ ...c1, screenName: c1.file, width: profile.width, height: profile.height, sd: profile.sd });
    steps.push('01-phone-welcome-light');

    if (!FAST_FAULT_MODE) {
      // LD-137: verify container browser guidance on initial WelcomeView
      assert(nodeByText(tree, '出境易 / 卓易通'), '[phone] WelcomeView missing container browser OAuth guidance (LD-137)');

      // Dark mode verification via real UI appearance toggle + inspector check
      const toggleBtn = nodeById(tree, 'welcome_toggle_appearance');
      assert(toggleBtn, '[phone] WelcomeView missing welcome_toggle_appearance');
      tree = await session.tapRect(toggleBtn.rect);
      let darkToggle = nodeById(tree, 'welcome_toggle_appearance');
      if (darkToggle && darkToggle.node.$attrs?.accessibilityText !== '切换到浅色模式') {
        tree = await session.tapRect(darkToggle.rect);
        darkToggle = nodeById(tree, 'welcome_toggle_appearance');
      }
      assert(
        darkToggle && darkToggle.node.$attrs?.accessibilityText === '切换到浅色模式',
        '[phone] Tapping welcome_toggle_appearance did not switch palette to dark mode'
      );
      await sleep(350);
      const c2 = session.captureScreenshot('02-phone-welcome-dark.jpg');
      assert(c2.sha256 !== c1.sha256, '[phone] Dark mode frame identical to Light mode frame');
      captures.push({ ...c2, screenName: c2.file, width: profile.width, height: profile.height, sd: profile.sd });
      steps.push('02-phone-welcome-dark');
      // Restore light mode for light-theme captures (also triggers WelcomeView re-render after async ECH shims attach)
      tree = await session.tapRect(darkToggle.rect);
      await sleep(250);
      tree = await session.waitForTree((t) => Boolean(nodeByText(t, '网络设置')), 2500);

      // LD-136: verify ExpandableSettingRow("网络设置") expands without ArkUI crash in C++ Previewer
      let netRow = nodeByText(tree, '网络设置');
      assert(netRow, '[phone] WelcomeView missing "网络设置" row after async shims');
      if (netRow.rect.bottom > profile.height - 120) {
        tree = await session.swipeVertical(Math.round(profile.width * 0.5), Math.round(profile.height * 0.75), Math.round(profile.height * 0.35), 8);
        netRow = nodeByText(tree, '网络设置');
      }
      assert(netRow, '[phone] WelcomeView "网络设置" lost after scroll');
      tree = await session.tapRect(netRow.rect);
      tree = await session.waitForTree((t) => Boolean(nodeByText(t, '测试连接') && nodeByText(t, '跟随系统网络')), 3000);
      let testConn = nodeByText(tree, '测试连接');
      if (!testConn || testConn.rect.bottom > profile.height) {
        tree = await session.swipeVertical(Math.round(profile.width * 0.5), Math.round(profile.height * 0.75), Math.round(profile.height * 0.35), 8);
        testConn = nodeByText(tree, '测试连接');
      }
      assert(
        Boolean(nodeByText(tree, '测试连接') && nodeByText(tree, '跟随系统网络')),
        '[phone] WelcomeView "网络设置" failed to expand cleanly (LD-136)'
      );
      const c1b = session.captureScreenshot('01b-phone-welcome-network-expanded.jpg');
      captures.push({ ...c1b, screenName: c1b.file, width: profile.width, height: profile.height, sd: profile.sd });
      steps.push('01b-phone-welcome-network-expanded');
      tree = await session.tapNode((t) => nodeByText(t, '网络设置'), 'collapse 网络设置');
      await sleep(220);

      // Scroll back up if QR button or guest button was scrolled above viewport
      let qrCheck = nodeByText(tree, '扫码 / 口令');
      if (!qrCheck || qrCheck.rect.y < 0) {
        tree = await session.swipeVertical(Math.round(profile.width * 0.5), Math.round(profile.height * 0.30), Math.round(profile.height * 0.80), 8);
        qrCheck = nodeByText(tree, '扫码 / 口令');
      }

      // QR Login sheet open + BackClicked dismiss
      tree = session.latestTree();
      const qrBtn = nodeByText(tree, '扫码 / 口令');
      assert(qrBtn, '[phone] WelcomeView missing "扫码 / 口令"');
      tree = await session.tapRect(qrBtn.rect);
      const qrSheetNode = nodeByText(tree, '扫码 / 口令登录') || nodeByText(tree, '口令登录') || nodeByText(tree, '启动相机扫码');
      assert(qrSheetNode, '[phone] QrLoginSheet did not appear after tapping "扫码 / 口令"');
      tree = await session.pressBack();
      const qrDismissed = !nodeByText(tree, '扫码 / 口令登录') && Boolean(nodeByText(session.latestTree(), '先逛逛'));
      assert(qrDismissed, '[phone] BackClicked did not restore WelcomeView after QrLoginSheet');
      steps.push('qr-login-open-and-back');
    }

    // Enter guest home feed
    const freshGuest = nodeByText(session.latestTree(), '先逛逛') || guestBtn;
    tree = await session.tapRect(freshGuest.rect, 4500);
    await sleep(600);
    tree = session.latestTree();

    const toolbarIds = [
      'feed_sort_latest',
      'feed_sort_hot',
      'feed_sort_top',
      'home_feed_category_filter_btn',
      'home_feed_tag_filter_btn',
      'home_feed_refresh_btn',
      'home_feed_layout_btn',
    ];
    const toolbarNodes = toolbarIds.map((id) => nodeById(tree, id)).filter(Boolean);
    assert(toolbarNodes.length === toolbarIds.length, `[phone] Missing toolbar IDs: found ${toolbarNodes.length}/${toolbarIds.length}`);
    assertToolbarAligned(toolbarNodes, 'phone-feed-toolbar');
    assertInViewport(toolbarNodes, profile.width, profile.height, 'phone-feed-toolbar');

    const dock = nodeById(tree, 'main_navigation_dock');
    assert(dock, '[phone] Missing main_navigation_dock');
    const navIds = ['bottom_nav_HOME', 'bottom_nav_DISCOVER', 'bottom_nav_PUBLISH', 'bottom_nav_MESSAGES', 'bottom_nav_PROFILE'];
    const navNodes = navIds.map((id) => nodeById(tree, id)).filter(Boolean);
    assert(navNodes.length === navIds.length, `[phone] Missing bottom nav tabs: ${navNodes.length}/5`);
    assertToolbarAligned(navNodes, 'phone-bottom-dock');
    assertNoGlassHitTestOcclusion(tree, ['home_feed_refresh_btn', 'home_feed_category_filter_btn', 'bottom_nav_HOME', 'bottom_nav_DISCOVER'], 'phone-home-hittest');
    assertPairwiseNonOverlap([...toolbarNodes, dock], 'phone-home-overlap');

    if (FAST_FAULT_MODE) {
      results.push({ profile: profile.id, width: profile.width, height: profile.height, sd: profile.sd, passed: true, durationMs: Date.now() - t0, steps: ['fast-fault-home'] });
      return;
    }

    const dockSlotLabelColor = (rootTree, slotId) => {
      const m = nodeById(rootTree, slotId);
      if (!m) return '';
      let color = '';
      walkTree(m.node, (n) => {
        if (!color && n.$type === 'Text' && n.$attrs?.fontColor) {
          color = String(n.$attrs.fontColor);
        }
      });
      return color;
    };
    const activeDockColor = dockSlotLabelColor(tree, 'bottom_nav_HOME');
    const c3 = session.captureScreenshot('03-phone-home-feed.jpg');
    captures.push({ ...c3, screenName: c3.file, width: profile.width, height: profile.height, sd: profile.sd });
    steps.push('03-phone-home-feed');

    // Category filter Back dismissal -> re-open -> Tag filter mutual exclusion -> BackClicked (LD-112)
    tree = await session.tapNode((t) => nodeById(t, 'home_feed_category_filter_btn'), 'home_feed_category_filter_btn');
    assert(nodeById(tree, 'home_category_filter_panel'), '[phone] home_category_filter_panel failed to open');
    const c4 = session.captureScreenshot('04-phone-category-filter.jpg');
    captures.push({ ...c4, screenName: c4.file, width: profile.width, height: profile.height, sd: profile.sd });
    await session.pressBack();
    tree = await session.waitForTree((t) => !nodeById(t, 'home_category_filter_panel'), 3500);
    assert(!nodeById(tree, 'home_category_filter_panel'), '[phone] BackClicked failed to dismiss home_category_filter_panel (LD-112)');
    assert(!nodeByText(tree, '再按一次退出'), '[phone] Dismissing category filter should not trigger root exit toast');
    tree = await session.tapNode((t) => nodeById(t, 'home_feed_category_filter_btn'), 'home_feed_category_filter_btn');
    assert(nodeById(tree, 'home_category_filter_panel'), '[phone] home_category_filter_panel failed to reopen');
    tree = await session.tapNode((t) => nodeById(t, 'home_feed_tag_filter_btn'), 'home_feed_tag_filter_btn');
    assert(!nodeById(tree, 'home_category_filter_panel'), '[phone] Category panel stayed open after opening Tag panel');
    assert(nodeById(tree, 'home_tag_filter_panel'), '[phone] home_tag_filter_panel failed to open');
    await session.pressBack();
    tree = await session.waitForTree((t) => !nodeById(t, 'home_tag_filter_panel'), 2200);
    if (nodeById(tree, 'home_tag_filter_panel')) {
      // Fallback only if focused TextInput consumed the first BackClicked to defocus IME
      await session.pressBack();
      tree = await session.waitForTree((t) => !nodeById(t, 'home_tag_filter_panel'), 2500);
    }
    assert(!nodeById(tree, 'home_tag_filter_panel'), '[phone] BackClicked failed to dismiss home_tag_filter_panel (LD-112)');
    assert(!nodeByText(tree, '再按一次退出'), '[phone] Dismissing tag filter should not trigger root exit toast');
    steps.push('04-phone-filter-panels-exclusive');

    // Global Search overlay + BackClicked
    tree = await session.tapNode((t) => nodeById(t, 'home_global_search'), 'home_global_search');
    assert(nodeById(tree, 'global_search_input'), '[phone] global_search_input missing');
    assert(nodeById(tree, 'search_scope_users') && nodeById(tree, 'search_scope_all') && nodeById(tree, 'search_back'), '[phone] search scope buttons or back missing');
    tree = await session.tapNode((t) => nodeById(t, 'search_scope_users'), 'search_scope_users');
    const c5 = session.captureScreenshot('05-phone-global-search.jpg');
    captures.push({ ...c5, screenName: c5.file, width: profile.width, height: profile.height, sd: profile.sd });
    await session.pressBack();
    tree = await session.waitForTree((t) => !nodeById(t, 'global_search_input'), 3500);
    assert(!nodeById(tree, 'global_search_input'), '[phone] BackClicked failed to close global search');
    steps.push('05-phone-global-search-and-back');

    // Open topic into TopicDetailView BEFORE mounting Discover/Messages/Profile so LocalSocket::WriteData stays under cap.
    // Prefer topic 900104 (last_read_post_number: 0) so Post #1 (:lark_008:, table, poll, boosts) stays at top for LD-118 verification.
    const topicNode =
      nodeById(tree, 'home_topic_900104') ||
      nodeByText(tree, '本地无真机自动化验证管线') ||
      nodeById(tree, 'home_topic_900102') ||
      nodeById(tree, 'home_topic_900101') ||
      findNodes(tree, (n) => n.$attrs?.id && String(n.$attrs.id).startsWith('home_topic_'))[0] ||
      nodeByText(tree, 'LinDo 跨端双栏阅读器设计') ||
      nodeByText(tree, 'HarmonyOS NEXT ArkUI');
    assert(topicNode, '[phone] Offline feed topic row not rendered');
    const isReaderReady = (t) => Boolean(nodeById(t, 'reader_back') && nodeById(t, 'reader_top_toolbar'));
    await session.tapRect(topicNode.rect, 4500);
    tree = await session.waitForTree(isReaderReady, 2200);
    if (!isReaderReady(tree)) {
      await session.tapRect(topicNode.rect, 4500);
      tree = await session.waitForTree(isReaderReady, 2500);
    }

    const readerBack = nodeById(tree, 'reader_back');
    const readerToolbar = nodeById(tree, 'reader_top_toolbar');
    const readerActions = nodeById(tree, 'reader_action_group') || nodeById(tree, 'reader_reply_button');
    if (!readerBack || !readerToolbar) {
      const seenIds = findNodes(tree, (n) => n.$attrs?.id).map((m) => `${m.node.$attrs.id}@${m.node.$rect}`);
      const seenTexts = findNodes(tree, (n) => n.$type === 'Text' && n.$attrs?.content).map((m) => m.node.$attrs.content).slice(0, 25);
      throw new Error(`[phone] TopicDetailView toolbar or reader_back missing; tappedRect=${JSON.stringify(topicNode.rect)} seenIds=${JSON.stringify(seenIds)} seenTexts=${JSON.stringify(seenTexts)} logs=${JSON.stringify(session.logs.slice(-20))}`);
    }
    assert(
      !nodeByText(tree, ':lark_008:') && !nodeByText(tree, ':smiling_face_with_three_hearts:'),
      '[phone] Raw emoji shortcode leaked as literal text in TopicDetailView (LD-118)'
    );
    if (readerActions) {
      assertPairwiseNonOverlap([readerToolbar, readerActions], 'phone-reader-toolbar-vs-actions');
      assertNoGlassHitTestOcclusion(tree, ['reader_back', 'reader_more_actions', 'reader_reply_button'], 'phone-reader-hittest');
    }
    const c9 = session.captureScreenshot('09-phone-topic-reader.jpg');
    captures.push({ ...c9, screenName: c9.file, width: profile.width, height: profile.height, sd: profile.sd });

    // LD-141 / LD-142 / LD-130 / LD-115 / LD-140: verify full-bleed viewport, 44vp single-row capsule, boost folding, video card, & real scroll behind glass
    const readerViewport = nodeById(tree, 'reader_post_viewport');
    assert(readerViewport, '[phone] reader_post_viewport missing');
    assert(
      readerViewport.rect.y <= 8 && readerViewport.rect.bottom >= profile.height - 8,
      `[phone] reader_post_viewport (${readerViewport.rect.y}..${readerViewport.rect.bottom}) clipped short of full 0..${profile.height} viewport (LD-142)`
    );
    const floorJump = nodeById(tree, 'reader_floor_jump_button');
    const replyBtn = nodeById(tree, 'reader_reply_button');
    assert(floorJump && replyBtn, '[phone] reader_floor_jump_button or reader_reply_button missing');
    assert(
      Math.abs(floorJump.rect.cy - replyBtn.rect.cy) <= 10,
      `[phone] Bottom reader controls wrapped to 2 rows: floorJump.cy=${floorJump.rect.cy} vs replyBtn.cy=${replyBtn.rect.cy}`
    );
    const replyHeightVp = replyBtn.rect.h / (profile.sd / 160);
    assert(
      replyHeightVp >= 41 && replyHeightVp <= 47,
      `[phone] Expected compact 44vp reader reply capsule, got ${replyHeightVp.toFixed(1)}vp`
    );
    assertNoGlassHitTestOcclusion(
      tree,
      ['reader_back', 'reader_more_actions', 'reader_floor_jump_button', 'reader_reply_button'],
      'phone-reader-hittest'
    );
    // Scroll TopicDetailView in controlled steps through Post #1's folded Boosts ("+ 6 条") into Post #2's inline video card
    const hasInlineVideo = (t) => Boolean(
      nodeByText(t, '▶') ||
      nodeByText(t, '视频预览') ||
      nodeByText(t, '点击播放视频') ||
      nodeByText(t, '全屏 / 外部播放')
    );
    let sawBoostFoldChip = Boolean(nodeByText(tree, '+ 6 条'));
    let sawInlineVideoCard = hasInlineVideo(tree);
    for (let swipeAttempt = 0; swipeAttempt < 14 && !(sawBoostFoldChip && sawInlineVideoCard); swipeAttempt++) {
      tree = await session.swipeVertical(
        Math.round(profile.width * 0.5),
        Math.round(profile.height * 0.64),
        Math.round(profile.height * 0.48),
        16,
        2400
      );
      if (nodeByText(tree, '+ 6 条')) {
        sawBoostFoldChip = true;
      }
      if (hasInlineVideo(tree)) {
        sawInlineVideoCard = true;
      }
      assert(!nodeByText(tree, 'testVideoToken.xz'), '[phone] Raw .xz short-url leaked into visible text (LD-140)');
    }
    assert(sawBoostFoldChip, '[phone] Expected 24 Boosts on Post #1 to fold with "+ 6 条" chip while scrolling (LD-115)');
    assert(sawInlineVideoCard, '[phone] InlineVideoPlayerCard missing after scrolling to Post #2 (LD-140)');
    let liveViewport = nodeById(tree, 'reader_post_viewport');
    assert(liveViewport, '[phone] reader_post_viewport missing after scroll');
    const findContentNodesBelowBottomDock = (rootTree, vpNode) => findNodes(
      rootTree,
      (n, _p, _d, pathIds) =>
        pathIds.includes(vpNode.node.$ID) &&
        n.$ID !== vpNode.node.$ID &&
        (n.$attrs?.content !== undefined || n.$type === 'Image' || n.$type === 'Video' || n.$type === 'Stack')
    ).filter((m) => m.rect.h > 0 && m.rect.h < Math.round(profile.height * 0.65) && m.rect.bottom > replyBtn.rect.y + 12);
    let contentNodesBelowBottomDock = findContentNodesBelowBottomDock(tree, liveViewport);
    if (contentNodesBelowBottomDock.length === 0) {
      tree = await session.swipeVertical(
        Math.round(profile.width * 0.5),
        Math.round(profile.height * 0.60),
        Math.round(profile.height * 0.46),
        8,
        2000
      );
      liveViewport = nodeById(tree, 'reader_post_viewport');
      assert(liveViewport, '[phone] reader_post_viewport missing after nudge scroll');
      contentNodesBelowBottomDock = findContentNodesBelowBottomDock(tree, liveViewport);
    }
    assert(
      contentNodesBelowBottomDock.length > 0,
      `[phone] Expected scrolled post text to extend behind bottom capsule (y > ${replyBtn.rect.y + 12}), found 0 items (possible white bottom clipping regression)`
    );
    const c9b = session.captureScreenshot('09b-phone-topic-reader-scrolled-glass.jpg');
    captures.push({ ...c9b, screenName: c9b.file, width: profile.width, height: profile.height, sd: profile.sd });
    steps.push('09b-phone-topic-reader-scrolled-glass');

    // Multi-layer back stack test: open reader_more_actions -> BackClicked closes sheet -> BackClicked exits reader
    const moreBtn = nodeById(tree, 'reader_more_actions');
    if (moreBtn) {
      await session.tapRect(moreBtn.rect);
      tree = await session.waitForTree((t) => Boolean(nodeById(t, 'reader_secondary_actions')), 2500);
      if (nodeById(tree, 'reader_secondary_actions')) {
        await session.pressBack();
        tree = await session.waitForTree((t) => !nodeById(t, 'reader_secondary_actions'), 3000);
        assert(!nodeById(tree, 'reader_secondary_actions'), '[phone] First BackClicked did not dismiss reader_secondary_actions');
        assert(Boolean(nodeById(tree, 'reader_back')), '[phone] First BackClicked prematurely exited TopicDetailView');
      }
    }
    await session.pressBack();
    tree = await session.waitForTree((t) => !nodeById(t, 'reader_back'), 3500);
    assert(!nodeById(tree, 'reader_back'), '[phone] Second BackClicked failed to return from TopicDetailView');
    steps.push('09-phone-topic-reader-and-back-stack');

    // Bottom Navigation Tabs: visit PROFILE first (before DISCOVER & MESSAGES mount) so inspector stays well below Previewer's 256 KB LocalSocket cap when expanding LD-135.
    const hasProfileTopContent = (t) => Boolean(
      nodeByText(t, '未登录游客') ||
      nodeByText(t, '外观与主题') ||
      nodeByText(t, '阅读与排版') ||
      nodeByText(t, '切换深色模式')
    );
    const isProfileReady = (t) => dockSlotLabelColor(t, 'bottom_nav_PROFILE') === activeDockColor && hasProfileTopContent(t);
    await session.tapNode((t) => nodeById(t, 'bottom_nav_PROFILE'), 'bottom_nav_PROFILE');
    tree = await session.waitForTree(isProfileReady, 2200);
    if (!isProfileReady(tree)) {
      await session.tapNode((t) => nodeById(t, 'bottom_nav_PROFILE'), 'bottom_nav_PROFILE');
      tree = await session.waitForTree(isProfileReady, 2800);
    }
    if (!isProfileReady(tree)) {
      const seenIds = findNodes(tree, (n) => n.$attrs?.id).map((m) => `${m.node.$attrs.id}@${m.node.$rect}`);
      const seenTexts = findNodes(tree, (n) => n.$type === 'Text' && n.$attrs?.content).map((m) => m.node.$attrs.content).slice(-25);
      throw new Error(`[phone] ProfileTabView settings content missing; profileColor=${dockSlotLabelColor(tree, 'bottom_nav_PROFILE')} expected=${activeDockColor} seenIds=${JSON.stringify(seenIds)} tailTexts=${JSON.stringify(seenTexts)} logs=${JSON.stringify(session.logs.slice(-20))}`);
    }
    const c8 = session.captureScreenshot('08-phone-profile.jpg');
    captures.push({ ...c8, screenName: c8.file, width: profile.width, height: profile.height, sd: profile.sd });

    // LD-193 + LD-135: expand default-collapsed "外观与主题" accordion first, then scroll gently so "配色预设" sits cleanly above bottom dock
    let appearanceGroup = nodeById(tree, 'settings_group_appearance') || nodeByText(tree, '外观与主题');
    assert(appearanceGroup, '[phone] ProfileTabView missing "外观与主题" accordion group (LD-193)');
    tree = await session.tapRect(appearanceGroup.rect, 2500);
    tree = await session.waitForTree((t) => Boolean(nodeByText(t, '配色预设') || nodeByText(t, '外观')), 2500);

    let colorSchemeRow = nodeByText(tree, '配色预设');
    for (let s = 0; s < 4 && (!colorSchemeRow || colorSchemeRow.rect.bottom > profile.height - 520); s++) {
      tree = await session.swipeVertical(
        Math.round(profile.width * 0.5),
        Math.round(profile.height * 0.68),
        Math.round(profile.height * 0.46),
        8,
        2200
      );
      colorSchemeRow = nodeByText(tree, '配色预设');
    }
    assert(colorSchemeRow, '[phone] ProfileTabView missing "配色预设" row (LD-135/LD-193)');
    tree = await session.tapRect(colorSchemeRow.rect, 3000);
    tree = await session.waitForTree((t) => Boolean(nodeByText(t, '官方网页版') && nodeByText(t, '柔和深灰')), 3000);
    assert(
      Boolean(nodeByText(tree, '官方网页版') && nodeByText(tree, '柔和深灰')),
      '[phone] ProfileTabView "配色预设" failed to expand cleanly (LD-135)'
    );
    const c8b = session.captureScreenshot('08b-phone-profile-color-scheme-expanded.jpg');
    captures.push({ ...c8b, screenName: c8b.file, width: profile.width, height: profile.height, sd: profile.sd });
    steps.push('08b-phone-profile-color-scheme-expanded');
    // Collapse 配色预设 & 外观与主题 back so ProfileTabView stays compact for subsequent tabs
    tree = await session.tapNode((t) => nodeByText(t, '配色预设'), 'collapse 配色预设');
    await sleep(180);
    tree = await session.tapNode((t) => nodeById(t, 'settings_group_appearance') || nodeByText(t, '外观与主题'), 'collapse 外观与主题');
    await sleep(220);

    await session.tapNode((t) => nodeById(t, 'bottom_nav_DISCOVER'), 'bottom_nav_DISCOVER');
    tree = await session.waitForTree((t) =>
      dockSlotLabelColor(t, 'bottom_nav_DISCOVER') === activeDockColor &&
      Boolean(nodeById(t, 'discover_mini_apps') || nodeById(t, 'discover_search'))
    );
    assert(nodeById(tree, 'discover_mini_apps') || nodeById(tree, 'discover_search'), '[phone] DiscoverTabView content missing');
    const c6 = session.captureScreenshot('06-phone-discover.jpg');
    captures.push({ ...c6, screenName: c6.file, width: profile.width, height: profile.height, sd: profile.sd });

    await session.tapNode((t) => nodeById(t, 'bottom_nav_MESSAGES'), 'bottom_nav_MESSAGES');
    tree = await session.waitForTree((t) =>
      dockSlotLabelColor(t, 'bottom_nav_MESSAGES') === activeDockColor &&
      Boolean(nodeById(t, 'messages_header_login') || nodeById(t, 'messages_header_tab_pm') || nodeById(t, 'messages_header_tab_notifications'))
    );
    if (!nodeById(tree, 'messages_header_login') && !nodeById(tree, 'messages_header_tab_pm') && !nodeById(tree, 'messages_header_tab_notifications')) {
      const seenIds = findNodes(tree, (n) => n.$attrs?.id).map((m) => `${m.node.$attrs.id}@${m.node.$rect}`);
      const seenTexts = findNodes(tree, (n) => n.$type === 'Text' && n.$attrs?.content).map((m) => m.node.$attrs.content).slice(0, 20);
      throw new Error(`[phone] MessagesTabView header controls missing; seenIds=${JSON.stringify(seenIds)} seenTexts=${JSON.stringify(seenTexts)} logs=${JSON.stringify(session.logs.slice(-15))}`);
    }
    const c7 = session.captureScreenshot('07-phone-messages.jpg');
    captures.push({ ...c7, screenName: c7.file, width: profile.width, height: profile.height, sd: profile.sd });
    steps.push('06-08-tabs-discover-messages-profile');

    results.push({
      profile: profile.id,
      label: profile.label,
      width: profile.width,
      height: profile.height,
      sd: profile.sd,
      layoutMode: 'single-pane',
      frames: session.frameCount,
      passed: true,
      durationMs: Date.now() - t0,
      steps,
    });
  } finally {
    await session.close();
  }
}

async function runFormFactorProfile(spec, captures, results) {
  const session = new PreviewerSession(spec, spec.buildPaths);
  const t0 = Date.now();
  const steps = [];

  try {
    let tree = await session.start();
    await sleep(400);
    tree = await session.pullInspector();
    let guestBtn = nodeByText(tree, '先逛逛');
    for (let s = 0; s < 3 && (!guestBtn || guestBtn.rect.bottom > spec.height - 12 || guestBtn.rect.y < 12); s++) {
      tree = await session.swipeVertical(
        Math.round(spec.width * 0.5),
        Math.round(spec.height * 0.75),
        Math.round(spec.height * 0.30),
        10,
        2200
      );
      guestBtn = nodeByText(tree, '先逛逛');
    }
    assert(guestBtn, `[${spec.id}] WelcomeView missing "先逛逛"`);
    await session.tapRect(guestBtn.rect, 4500);
    tree = await session.waitForTree((t) => Boolean(nodeById(t, 'main_navigation_dock')), 3000);
    if (!nodeById(tree, 'main_navigation_dock')) {
      const retryGuest = nodeByText(session.latestTree(), '先逛逛') || guestBtn;
      await session.tapRect(retryGuest.rect, 4500);
      tree = await session.waitForTree((t) => Boolean(nodeById(t, 'main_navigation_dock')), 3500);
    }

    const dock = nodeById(tree, 'main_navigation_dock');
    const toolbarNodes = [
      'feed_sort_latest',
      'feed_sort_hot',
      'feed_sort_top',
      'home_feed_category_filter_btn',
      'home_feed_tag_filter_btn',
      'home_feed_refresh_btn',
      'home_feed_layout_btn',
    ].map((id) => nodeById(tree, id)).filter(Boolean);
    const navNodes = [
      'bottom_nav_HOME',
      'bottom_nav_DISCOVER',
      'bottom_nav_PUBLISH',
      'bottom_nav_MESSAGES',
      'bottom_nav_PROFILE',
    ].map((id) => nodeById(tree, id)).filter(Boolean);

    assert(dock, `[${spec.id}] Missing main_navigation_dock`);
    assert(toolbarNodes.length >= 6, `[${spec.id}] Expected feed toolbar controls, got ${toolbarNodes.length}`);
    assert(navNodes.length === 5, `[${spec.id}] Expected 5 dock nav slots, got ${navNodes.length}`);
    assertInViewport([dock, ...toolbarNodes, ...navNodes], spec.width, spec.height, `${spec.id}-bounds`);
    assertToolbarAligned(navNodes, `${spec.id}-dock`);
    assertToolbarAligned(toolbarNodes, `${spec.id}-toolbar`);

    const expandReaderBtn = nodeByText(tree, '展开阅读区');
    const collapseReaderBtn = nodeByText(tree, '收起阅读区');
    const readerVisibleBeforeTap = Boolean(
      nodeById(tree, 'reader_post_viewport') ||
      nodeById(tree, 'reader_top_toolbar') ||
      nodeByText(tree, '选一篇帖子，开始阅读')
    );
    if (spec.expectSplitLayout) {
      // On wide screens with no open topic yet, Index.ets starts with readerCollapsed=true and shows 展开阅读区.
      assert(
        Boolean(expandReaderBtn || collapseReaderBtn || readerVisibleBeforeTap),
        `[${spec.id}] Expected wide dual-pane mode toggle (展开阅读区/收起阅读区) at ${spec.width}x${spec.height}@${spec.sd}`
      );
      if (readerVisibleBeforeTap || collapseReaderBtn) {
        const feedToolbarRight = Math.max(...toolbarNodes.map((n) => n.rect.right));
        assert(
          feedToolbarRight <= Math.round(spec.width * 0.62),
          `[${spec.id}] Feed toolbar right edge ${feedToolbarRight}px exceeded dual-pane left split boundary`
        );
      }
    } else {
      assert(!expandReaderBtn && !collapseReaderBtn, `[${spec.id}] Single-pane device should NOT show wide split toggle (展开阅读区/收起阅读区)`);
      assert(!nodeById(tree, 'reader_top_toolbar'), `[${spec.id}] Single-pane device should NOT show reader toolbar simultaneously`);
      assertInViewport(toolbarNodes, spec.width, spec.height, `${spec.id}-singlepane-toolbar`);
    }

    const capHome = session.captureScreenshot(spec.homeScreenshot);
    captures.push({ ...capHome, screenName: capHome.file, width: spec.width, height: spec.height, sd: spec.sd });
    steps.push(spec.homeScreenshot);

    if (spec.readerScreenshot) {
      const topicNode =
        nodeById(tree, 'home_topic_900102') ||
        nodeById(tree, 'home_topic_900101') ||
        findNodes(tree, (n) => n.$attrs?.id && String(n.$attrs.id).startsWith('home_topic_'))[0] ||
        nodeByText(tree, 'LinDo 跨端双栏阅读器设计') ||
        nodeByText(tree, '本地无真机自动化验证管线') ||
        nodeByText(tree, 'HarmonyOS NEXT ArkUI');
      assert(topicNode, `[${spec.id}] Offline topic row missing for dual-pane reader check`);
      await session.tapRect(topicNode.rect, 4500);
      tree = await session.waitForTree((t) => Boolean(nodeById(t, 'reader_top_toolbar') || nodeById(t, 'reader_back')), 2500);
      if (!nodeById(tree, 'reader_top_toolbar') && !nodeById(tree, 'reader_back')) {
        await session.tapRect(topicNode.rect, 4500);
        tree = await session.waitForTree((t) => Boolean(nodeById(t, 'reader_top_toolbar') || nodeById(t, 'reader_back')), 3000);
      }
      const readerBack = nodeById(tree, 'reader_back');
      const readerToolbar = nodeById(tree, 'reader_top_toolbar');
      const dockInReader = nodeById(tree, 'main_navigation_dock');
      const readerActions = nodeById(tree, 'reader_action_group') || nodeById(tree, 'reader_reply_button');
      const splitToolbarRight = Math.max(
        ...['feed_sort_latest', 'home_feed_layout_btn'].map((id) => nodeById(tree, id)?.rect?.right || 0)
      );
      assert(readerToolbar || readerBack, `[${spec.id}] Dual-pane topic detail did not open`);
      assert(
        splitToolbarRight > 0 && splitToolbarRight <= Math.round(spec.width * 0.62),
        `[${spec.id}] Dual-pane feed toolbar right edge ${splitToolbarRight}px exceeded left split boundary after opening topic`
      );
      const dualViewport = nodeById(tree, 'reader_post_viewport');
      assert(
        Boolean(dualViewport && dualViewport.rect.bottom >= spec.height - 8),
        `[${spec.id}] Dual-pane reader_post_viewport clipped above bottom (${dualViewport?.rect.bottom} < ${spec.height})`
      );
      if (dockInReader && readerActions) {
        assertPairwiseNonOverlap([dockInReader, readerActions], `${spec.id}-dock-vs-reader-actions`);
      }
      if (readerToolbar && readerActions) {
        assertPairwiseNonOverlap([readerToolbar, readerActions], `${spec.id}-reader-toolbar-vs-actions`);
      }
      const capReader = session.captureScreenshot(spec.readerScreenshot);
      captures.push({ ...capReader, screenName: capReader.file, width: spec.width, height: spec.height, sd: spec.sd });
      steps.push(spec.readerScreenshot);
    }

    results.push({
      profile: spec.id,
      label: spec.label,
      width: spec.width,
      height: spec.height,
      sd: spec.sd,
      layoutMode: spec.expectSplitLayout ? 'dual-pane' : 'single-pane',
      frames: session.frameCount,
      passed: true,
      durationMs: Date.now() - t0,
      steps,
    });
  } finally {
    await session.close();
  }
}

async function main() {
  const startedAt = Date.now();
  fs.mkdirSync(SCREENSHOT_DIR, { recursive: true });
  const buildPaths = ensurePreviewBuild();
  const captures = [];
  const profileResults = [];

  await runPhoneProfile(buildPaths, captures, profileResults);

  if (!FAST_FAULT_MODE) {
    const extraProfiles = [
      {
        id: 'narrow_phone',
        label: 'Narrow Compact Phone (720x1560 @ 320dpi)',
        device: 'phone',
        width: 720,
        height: 1560,
        sd: 320,
        orientation: 'portrait',
        expectSplitLayout: false,
        homeScreenshot: '10-narrow-phone-home.jpg',
        buildPaths,
      },
      {
        id: 'flip_16x10',
        label: 'Pura X 16:10 Wide-Flip Unfolded Portrait (1280x2048 @ 320dpi, 640x1024vp single-pane)',
        device: 'phone',
        width: 1280,
        height: 2048,
        sd: 320,
        orientation: 'portrait',
        expectSplitLayout: false,
        homeScreenshot: '11-flip-foldable-16x10.jpg',
        buildPaths,
      },
      {
        id: 'tablet_portrait',
        label: 'Pura X Max / Foldable / Tablet Unfolded Portrait (1680x2600 @ 320dpi, 840x1300vp LD-101 single-pane)',
        device: 'tablet',
        width: 1680,
        height: 2600,
        sd: 320,
        orientation: 'portrait',
        expectSplitLayout: false,
        homeScreenshot: '15-portrait-tablet-840x1300-singlepane.jpg',
        buildPaths,
      },
      {
        id: 'pura_x_compact_landscape',
        label: 'Pura X 6.3" Wide-Flip Compact Landscape (1350x844 @ 320dpi, 675x422vp single-pane)',
        device: 'phone',
        width: 1350,
        height: 844,
        sd: 320,
        orientation: 'landscape',
        expectSplitLayout: false,
        homeScreenshot: '16-pura-x-compact-landscape-singlepane.jpg',
        buildPaths,
      },
      {
        id: 'book_foldable',
        label: 'Book Foldable Unfolded (2160x1920 @ 320dpi)',
        device: 'tablet',
        width: 2160,
        height: 1920,
        sd: 320,
        orientation: 'landscape',
        expectSplitLayout: true,
        homeScreenshot: '12-book-foldable-unfolded.jpg',
        readerScreenshot: '13-book-foldable-dualpane-reader.jpg',
        buildPaths,
      },
      {
        id: 'tablet_landscape',
        label: 'Tablet Landscape (2560x1600 @ 320dpi)',
        device: 'tablet',
        width: 2560,
        height: 1600,
        sd: 320,
        orientation: 'landscape',
        expectSplitLayout: true,
        homeScreenshot: '14-tablet-landscape-dualpane.jpg',
        buildPaths,
      },
    ];

    for (const spec of extraProfiles) {
      await runFormFactorProfile(spec, captures, profileResults);
    }
  }

  const uxAudit = evaluateHuaweiUxRules(captures);
  assert(uxAudit.totalHardFailures === 0, `Huawei UX hard rules failed: ${JSON.stringify(uxAudit.rules, null, 2)}`);

  const summary = {
    layer: 'layer1_previewer_ui',
    generatedAt: new Date().toISOString(),
    durationMs: Date.now() - startedAt,
    previewBuildDurationMs: buildPaths.buildDurationMs,
    profilesPassed: profileResults.filter((p) => p.passed).length,
    profilesTotal: profileResults.length,
    screenshotsCaptured: captures.length,
    profiles: profileResults,
    screenshots: captures.map((c) => ({
      file: c.file,
      bytes: c.bytes,
      sha256: c.sha256,
      dimensions: c.dimensions,
    })),
    uxHardFailures: uxAudit.totalHardFailures,
    uxAdvisories: uxAudit.totalAdvisories,
  };

  if (!FAST_FAULT_MODE) {
    fs.writeFileSync(path.join(REPORT_DIR, 'previewer-ui.json'), JSON.stringify(summary, null, 2));
    fs.writeFileSync(path.join(REPORT_DIR, 'ux-audit.json'), JSON.stringify(uxAudit, null, 2));
  }

  console.log(
    `OK: Layer 1 Previewer UI ${summary.profilesPassed}/${summary.profilesTotal} profiles passed, ` +
    `${summary.screenshotsCaptured} screenshots, UX hardFailures=${uxAudit.totalHardFailures}, advisories=${uxAudit.totalAdvisories} (${summary.durationMs}ms)`
  );
}

main().catch((err) => {
  console.error(`FAIL [Layer 1 Previewer UI]: ${err && err.stack ? err.stack : err}`);
  process.exit(1);
});
