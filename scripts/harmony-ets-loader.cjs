'use strict';

/**
 * Scanner-based whole-module ArkTS (`.ets`) loader for Node.js offline verification.
 *
 * Uses the real TypeScript compiler scanner (`ts.createScanner`) and transpiler
 * (`ts.transpileModule`) to load entire production `.ets` modules — including
 * `@Component struct` files — without brittle comment/line-slice `part(...)` evals.
 */

const fs = require('node:fs');
const path = require('node:path');

const ROOT_DIR = path.resolve(__dirname, '..');
const DEVECO_HOME = process.env.DEVECO_HOME || '/Applications/DevEco-Studio.app/Contents';
const DEVECO_TS = path.join(DEVECO_HOME, 'tools/hvigor/hvigor/node_modules/typescript');
const ts = require(fs.existsSync(DEVECO_TS) ? DEVECO_TS : path.join(ROOT_DIR, 'desktop-tauri/node_modules/typescript'));

const ARKTS_STRIP_DECORATORS = new Set([
  'Entry',
  'Component',
  'ComponentV2',
  'CustomDialog',
  'Reusable',
  'ReusableV2',
  'Observed',
  'ObservedV2',
  'State',
  'Prop',
  'Link',
  'Provide',
  'Consume',
  'ObjectLink',
  'Watch',
  'StorageProp',
  'StorageLink',
  'LocalStorageProp',
  'LocalStorageLink',
  'BuilderParam',
  'Require',
  'Local',
  'Param',
  'Once',
  'Event',
  'Monitor',
  'Computed',
  'Trace',
  'Track',
  'Concurrent',
  'Sendable',
]);

const ARKTS_UI_DSL_DECORATORS = new Set([
  'Builder',
  'Styles',
  'Extend',
  'AnimatableExtend',
]);

const REGEX_PREV_KEYWORDS = new Set([
  ts.SyntaxKind.ReturnKeyword,
  ts.SyntaxKind.CaseKeyword,
  ts.SyntaxKind.ThrowKeyword,
  ts.SyntaxKind.ElseKeyword,
  ts.SyntaxKind.DoKeyword,
  ts.SyntaxKind.InKeyword,
  ts.SyntaxKind.OfKeyword,
  ts.SyntaxKind.InstanceOfKeyword,
  ts.SyntaxKind.TypeOfKeyword,
  ts.SyntaxKind.VoidKeyword,
  ts.SyntaxKind.DeleteKeyword,
  ts.SyntaxKind.NewKeyword,
  ts.SyntaxKind.AwaitKeyword,
  ts.SyntaxKind.YieldKeyword,
  ts.SyntaxKind.ExportKeyword,
  ts.SyntaxKind.DefaultKeyword,
]);

const NON_REGEX_PREV_KINDS = new Set([
  ts.SyntaxKind.Identifier,
  ts.SyntaxKind.NumericLiteral,
  ts.SyntaxKind.BigIntLiteral,
  ts.SyntaxKind.StringLiteral,
  ts.SyntaxKind.NoSubstitutionTemplateLiteral,
  ts.SyntaxKind.TemplateTail,
  ts.SyntaxKind.RegularExpressionLiteral,
  ts.SyntaxKind.ThisKeyword,
  ts.SyntaxKind.SuperKeyword,
  ts.SyntaxKind.TrueKeyword,
  ts.SyntaxKind.FalseKeyword,
  ts.SyntaxKind.NullKeyword,
  ts.SyntaxKind.CloseParenToken,
  ts.SyntaxKind.CloseBracketToken,
  ts.SyntaxKind.CloseBraceToken,
  ts.SyntaxKind.PlusPlusToken,
  ts.SyntaxKind.MinusMinusToken,
]);

function canPrecedeRegex(prevKind) {
  if (prevKind === null) return true;
  if (REGEX_PREV_KEYWORDS.has(prevKind)) return true;
  return !NON_REGEX_PREV_KINDS.has(prevKind);
}

function tokenize(src) {
  const scanner = ts.createScanner(ts.ScriptTarget.Latest, true, ts.LanguageVariant.Standard, src);
  const tokens = [];
  const templateBraceStack = [];
  let prevKind = null;
  let kind = scanner.scan();
  while (kind !== ts.SyntaxKind.EndOfFileToken) {
    if (
      (kind === ts.SyntaxKind.SlashToken || kind === ts.SyntaxKind.SlashEqualsToken) &&
      canPrecedeRegex(prevKind)
    ) {
      kind = scanner.reScanSlashToken();
    } else if (kind === ts.SyntaxKind.CloseBraceToken && templateBraceStack.length > 0) {
      const top = templateBraceStack.length - 1;
      if (templateBraceStack[top] === 0) {
        kind = scanner.reScanTemplateToken(false);
        if (kind === ts.SyntaxKind.TemplateTail) {
          templateBraceStack.pop();
        }
      } else {
        templateBraceStack[top] -= 1;
      }
    } else if (kind === ts.SyntaxKind.OpenBraceToken && templateBraceStack.length > 0) {
      templateBraceStack[templateBraceStack.length - 1] += 1;
    } else if (kind === ts.SyntaxKind.TemplateHead) {
      templateBraceStack.push(0);
    }

    tokens.push({
      kind,
      start: scanner.getTokenPos(),
      end: scanner.getTextPos(),
      text: scanner.getTokenText(),
    });
    prevKind = kind;
    kind = scanner.scan();
  }
  return tokens;
}

function findMatchingClose(tokens, openIdx, openKind, closeKind) {
  let depth = 0;
  for (let i = openIdx; i < tokens.length; i += 1) {
    if (tokens[i].kind === openKind) {
      depth += 1;
    } else if (tokens[i].kind === closeKind) {
      depth -= 1;
      if (depth === 0) {
        return i;
      }
    }
  }
  return -1;
}

function isExportKeyword(tok) {
  return tok && tok.kind === ts.SyntaxKind.ExportKeyword;
}

/**
 * Transforms an ArkTS `.ets` source file into standard TypeScript by:
 *   1. Stripping ArkTS-only decorators (`@Entry`, `@Component`, `@State`, `@Prop`, `@Watch(...)`, etc.)
 *   2. Converting `struct Name` to `export class Name` (preserving explicit `export` if present)
 *   3. Emptying declarative ArkUI DSL bodies (`build() { ... }`, `@Builder`, `@Styles`, `@Extend`)
 *      using balanced brace matching on real scanner tokens (never comment/line slicing).
 */
function preprocessArkTsToTs(src) {
  const tokens = tokenize(src);
  const replacements = []; // { start, end, text }

  // Track active `struct` bodies as a stack of their opening brace depths.
  let braceDepth = 0;
  const structBraceDepths = [];
  let pendingStructBody = false;

  for (let i = 0; i < tokens.length; i += 1) {
    const tok = tokens[i];

    // Handle ArkTS decorators starting with `@`
    if (tok.kind === ts.SyntaxKind.AtToken && i + 1 < tokens.length) {
      const next = tokens[i + 1];
      if (next.kind === ts.SyntaxKind.Identifier) {
        const decName = next.text;
        if (ARKTS_STRIP_DECORATORS.has(decName) || ARKTS_UI_DSL_DECORATORS.has(decName)) {
          let endIdx = i + 1;
          if (endIdx + 1 < tokens.length && tokens[endIdx + 1].kind === ts.SyntaxKind.OpenParenToken) {
            const closeParen = findMatchingClose(
              tokens,
              endIdx + 1,
              ts.SyntaxKind.OpenParenToken,
              ts.SyntaxKind.CloseParenToken
            );
            if (closeParen > endIdx) {
              endIdx = closeParen;
            }
          }
          replacements.push({ start: tok.start, end: tokens[endIdx].end, text: '' });

          if (ARKTS_UI_DSL_DECORATORS.has(decName)) {
            // Find the method/function opening `{` belonging to this @Builder/@Styles/@Extend declaration
            // (skip over signature params and return type annotations, including object types in params).
            let j = endIdx + 1;
            let parenD = 0;
            let angleD = 0;
            let sawParamClose = false;
            while (j < tokens.length) {
              const t = tokens[j];
              if (t.kind === ts.SyntaxKind.OpenParenToken) {
                parenD += 1;
              } else if (t.kind === ts.SyntaxKind.CloseParenToken) {
                parenD -= 1;
                if (parenD === 0) {
                  sawParamClose = true;
                }
              } else if (t.kind === ts.SyntaxKind.LessThanToken && parenD === 0) {
                angleD += 1;
              } else if (t.kind === ts.SyntaxKind.GreaterThanToken && parenD === 0 && angleD > 0) {
                angleD -= 1;
              } else if (t.kind === ts.SyntaxKind.OpenBraceToken && parenD === 0 && angleD === 0 && sawParamClose) {
                const closeBrace = findMatchingClose(
                  tokens,
                  j,
                  ts.SyntaxKind.OpenBraceToken,
                  ts.SyntaxKind.CloseBraceToken
                );
                if (closeBrace > j) {
                  replacements.push({ start: tokens[j].start, end: tokens[closeBrace].end, text: '{}' });
                  i = closeBrace;
                }
                break;
              } else if (t.kind === ts.SyntaxKind.SemicolonToken && parenD === 0) {
                break;
              }
              j += 1;
            }
            if (i > endIdx) {
              continue;
            }
          }
          i = endIdx;
          continue;
        }
      }
    }

    // Handle top-level `struct Name {` -> `export class Name {`
    if (
      braceDepth === 0 &&
      tok.kind === ts.SyntaxKind.Identifier &&
      tok.text === 'struct' &&
      i + 1 < tokens.length &&
      tokens[i + 1].kind === ts.SyntaxKind.Identifier
    ) {
      const prev = i > 0 ? tokens[i - 1] : null;
      const alreadyExported = isExportKeyword(prev);
      replacements.push({
        start: tok.start,
        end: tok.end,
        text: alreadyExported ? 'class' : 'export class',
      });
      pendingStructBody = true;
      continue;
    }

    // Track brace depth and detect `build()` method directly inside a struct body
    if (tok.kind === ts.SyntaxKind.OpenBraceToken) {
      braceDepth += 1;
      if (pendingStructBody) {
        structBraceDepths.push(braceDepth);
        pendingStructBody = false;
      }
      continue;
    }
    if (tok.kind === ts.SyntaxKind.CloseBraceToken) {
      if (structBraceDepths.length > 0 && structBraceDepths[structBraceDepths.length - 1] === braceDepth) {
        structBraceDepths.pop();
      }
      braceDepth = Math.max(0, braceDepth - 1);
      continue;
    }

    const inStructMemberScope =
      structBraceDepths.length > 0 && structBraceDepths[structBraceDepths.length - 1] === braceDepth;

    if (
      inStructMemberScope &&
      tok.kind === ts.SyntaxKind.Identifier &&
      tok.text === 'build' &&
      i + 2 < tokens.length &&
      tokens[i + 1].kind === ts.SyntaxKind.OpenParenToken &&
      tokens[i + 2].kind === ts.SyntaxKind.CloseParenToken
    ) {
      let j = i + 3;
      if (j < tokens.length && tokens[j].kind === ts.SyntaxKind.ColonToken) {
        // Optional return type annotation before `{`
        j += 1;
        while (j < tokens.length && tokens[j].kind !== ts.SyntaxKind.OpenBraceToken) {
          j += 1;
        }
      }
      if (j < tokens.length && tokens[j].kind === ts.SyntaxKind.OpenBraceToken) {
        const closeBrace = findMatchingClose(
          tokens,
          j,
          ts.SyntaxKind.OpenBraceToken,
          ts.SyntaxKind.CloseBraceToken
        );
        if (closeBrace > j) {
          replacements.push({ start: tokens[j].start, end: tokens[closeBrace].end, text: '{}' });
          i = closeBrace;
          continue;
        }
      }
    }
  }

  if (replacements.length === 0) {
    return src;
  }

  // Apply non-overlapping replacements from end to start
  replacements.sort((a, b) => a.start - b.start);
  const filtered = [];
  let lastEnd = -1;
  for (const r of replacements) {
    if (r.start >= lastEnd) {
      filtered.push(r);
      lastEnd = r.end;
    }
  }

  let out = '';
  let cursor = 0;
  for (const r of filtered) {
    out += src.slice(cursor, r.start) + r.text;
    cursor = r.end;
  }
  out += src.slice(cursor);
  return out;
}

class StubController {
  scrollToIndex() {}
  scrollTo() {}
  scrollEdge() {}
  scrollBy() {}
  getItemRect() { return { x: 0, y: 0, width: 0, height: 0 }; }
  isAtEnd() { return false; }
  currentOffset() { return { xOffset: 0, yOffset: 0 }; }
  loadUrl() {}
  refresh() {}
  backward() {}
  accessBackward() { return false; }
  runJavaScript() { return Promise.resolve(''); }
  getUserAgent() { return ''; }
  getUrl() { return ''; }
  onActive() {}
  onInactive() {}
  setDownloadDelegate() {}
  onBeforeDownload() {}
  onDownloadFinish() {}
  onDownloadFailed() {}
  open() {}
  close() {}
  changeIndex() {}
  setStyledString() {}
  closeSelectionMenu() {}
}

function createArkUiGlobals(customAppStorage, lib) {
  const noop = () => {};
  const enumProxy = new Proxy({}, { get: (_t, prop) => String(prop) });
  const defaultScrollAlign = { START: 0, CENTER: 1, END: 2, AUTO: 3 };
  const defaultScrollSource = { DRAG: 0, FLING: 1, OTHER_USER_INPUT: 3, SCROLL_BAR: 4, SCROLLER: 6, SCROLLER_ANIMATION: 7 };
  const defaultLengthMetrics = { vp: (v) => v, fp: (v) => v, px: (v) => v };
  const liveGlobal = (key, fallback) => new Proxy(fallback, {
    get(target, prop) {
      const override = lib && lib[key];
      if (override && prop in override) return override[prop];
      return target[prop];
    },
  });
  return {
    AppStorage: customAppStorage || { get: () => true, setOrCreate: noop, set: noop },
    Scroller: StubController,
    ListScroller: StubController,
    TabsController: StubController,
    TextController: StubController,
    TextAreaController: StubController,
    TextInputController: StubController,
    RichEditorController: StubController,
    SearchController: StubController,
    SwiperController: StubController,
    CustomDialogController: StubController,
    WebResourceResponse: class {
      setResponseData() {}
      setResponseEncoding() {}
      setResponseMimeType() {}
      setResponseCode() {}
      setReasonMessage() {}
      setResponseHeader() {}
      setResponseIsReady() {}
    },
    Color: enumProxy,
    Curve: enumProxy,
    FontWeight: enumProxy,
    FontStyle: enumProxy,
    TextAlign: enumProxy,
    TextOverflow: enumProxy,
    EllipsisMode: enumProxy,
    Alignment: enumProxy,
    FlexAlign: enumProxy,
    HorizontalAlign: enumProxy,
    VerticalAlign: enumProxy,
    ImageFit: enumProxy,
    ImageSpanAlignment: enumProxy,
    TextDecorationType: enumProxy,
    BarMode: enumProxy,
    BarPosition: enumProxy,
    HitTestMode: enumProxy,
    Visibility: enumProxy,
    EdgeEffect: enumProxy,
    Axis: enumProxy,
    BarState: enumProxy,
    StickyStyle: enumProxy,
    MixedMode: enumProxy,
    CacheMode: enumProxy,
    WebDarkMode: enumProxy,
    MessageLevel: enumProxy,
    FileSelectorMode: enumProxy,
    NestedScrollMode: enumProxy,
    CopyOptions: enumProxy,
    EnterKeyType: enumProxy,
    InputType: enumProxy,
    Placement: enumProxy,
    ArrowPointPosition: enumProxy,
    ProgressType: enumProxy,
    ButtonType: enumProxy,
    SliderStyle: enumProxy,
    ToggleType: enumProxy,
    NavigationTitleMode: enumProxy,
    DialogAlignment: enumProxy,
    PanDirection: enumProxy,
    TextCase: enumProxy,
    WordBreak: enumProxy,
    LineBreakStrategy: enumProxy,
    ScrollState: enumProxy,
    RefreshStatus: enumProxy,
    ModalTransition: enumProxy,
    SheetSize: enumProxy,
    SheetType: enumProxy,
    DismissReason: enumProxy,
    HoverEffect: enumProxy,
    ResponseType: enumProxy,
    KeyType: enumProxy,
    TouchType: enumProxy,
    GestureMode: enumProxy,
    GestureMask: enumProxy,
    GesturePriority: enumProxy,
    SourceType: enumProxy,
    PlayMode: enumProxy,
    FillMode: enumProxy,
    CanvasRenderingContext2D: StubController,
    RenderingContextSettings: StubController,
    ScrollAlign: liveGlobal('ScrollAlign', defaultScrollAlign),
    ScrollSource: liveGlobal('ScrollSource', defaultScrollSource),
    BlurStyle: { Thin: 1, Regular: 2, Thick: 3, NONE: 0 },
    ThemeColorMode: { SYSTEM: 0, LIGHT: 1, DARK: 2 },
    LengthMetrics: liveGlobal('LengthMetrics', defaultLengthMetrics),
    TransitionEffect: new Proxy({ IDENTITY: { animation: () => ({}) } }, {
      get: (target, prop) => (prop in target ? target[prop] : { combine: () => ({ animation: () => ({}) }), animation: () => ({}) }),
    }),
    $r: (s) => s,
    $rawfile: (s) => s,
    vp2px: (v) => v * 3,
    px2vp: (v) => v / 3,
    fp2px: (v) => v * 3,
    px2fp: (v) => v / 3,
    animateTo: (_param, fn) => { if (typeof fn === 'function') fn(); },
    getContext: () => ({}),
  };
}

function createKitStubs() {
  const noop = () => {};
  return {
    webview: {
      WebviewController: StubController,
      WebDownloadDelegate: StubController,
      WebCookieManager: {
        fetchCookieSync: () => '',
        configCookieSync: noop,
        clearAllCookiesSync: noop,
        putAcceptCookieEnabled: noop,
        putAcceptThirdPartyCookieEnabled: noop,
        saveCookieAsync: async () => {},
      },
    },
    deviceInfo: { sdkApiVersion: 14, apiAvailable: () => false },
    inputMethod: { getController: () => ({ stopInputSession: async () => {} }) },
    pasteboard: { getSystemPasteboard: () => ({ setData: async () => {}, getData: async () => ({ getPrimaryText: () => '' }) }), createData: () => ({}), MIMETYPE_TEXT_PLAIN: 'text/plain' },
    bundleManager: { getBundleInfoForSelfSync: () => ({ name: 'do.linux.lindo', versionCode: 1001232, versionName: '1.1.77-beta.1' }) },
    photoAccessHelper: { PhotoViewPicker: StubController, PhotoViewMIMETypes: {} },
    picker: { DocumentViewPicker: StubController, DocumentSelectOptions: class {}, DocumentSaveOptions: class {} },
    fileIo: {},
    fileUri: { getUriFromPath: (p) => 'file://' + p },
    image: {},
    http: { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 0, ARRAY_BUFFER: 1 }, createHttp: () => ({ request: async () => ({ responseCode: 200, result: '' }), destroy: noop }) },
    connection: {},
    wantAgent: {},
    notificationManager: {},
    promptAction: { showToast: noop },
    window: {},
    display: { getDefaultDisplaySync: () => ({ width: 1080, height: 2400, densityPixels: 3 }) },
    configurationConstant: { ColorMode: { COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1 } },
    LengthMetrics: { vp: (v) => v, fp: (v) => v, px: (v) => v },
    ScrollAlign: { START: 0, CENTER: 1, END: 2, AUTO: 3 },
    ScrollSource: { DRAG: 0, FLING: 1, OTHER_USER_INPUT: 3, SCROLL_BAR: 4, SCROLLER: 6, SCROLLER_ANIMATION: 7 },
  };
}

function loadArkTsModule({ rootDir, relPath, lib, appStorage, customSrc }) {
  const fullPath = path.join(rootDir, relPath.endsWith('.ets') ? relPath : (relPath + '.ets'));
  const rawSrc = customSrc !== undefined ? customSrc : fs.readFileSync(fullPath, 'utf8');
  const tsSrc = preprocessArkTsToTs(rawSrc);
  const transpiled = ts.transpileModule(tsSrc, {
    fileName: fullPath,
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2021,
      esModuleInterop: true,
    },
  }).outputText;

  const kitStubs = createKitStubs();
  const globals = createArkUiGlobals(appStorage, lib);
  const globalNames = Object.keys(globals);
  const globalValues = globalNames.map((k) => globals[k]);

  const fallbackCallable = new Proxy(function () {}, {
    construct() {
      return new Proxy({}, {
        get(_t, p) {
          if (p === 'then' || typeof p === 'symbol') return undefined;
          return fallbackCallable;
        },
      });
    },
    apply() {
      return undefined;
    },
    get(_t, p) {
      if (p === 'prototype') return {};
      if (p === 'then' || typeof p === 'symbol') return undefined;
      return fallbackCallable;
    },
  });

  const exportsObj = {};
  const reqProxy = new Proxy(lib, {
    get(_target, prop) {
      if (prop in lib) {
        const val = lib[prop];
        if (val && typeof val === 'object' && prop in kitStubs && kitStubs[prop] && typeof kitStubs[prop] === 'object') {
          const stubObj = kitStubs[prop];
          return new Proxy(val, {
            get(target, key) {
              if (key in target) return target[key];
              if (key in stubObj) return stubObj[key];
              return undefined;
            },
          });
        }
        return val;
      }
      if (prop in kitStubs) return kitStubs[prop];
      if (prop in globals) return globals[prop];
      if (prop === '__esModule') return true;
      return fallbackCallable;
    },
    ownKeys(target) {
      return Reflect.ownKeys(target);
    },
    getOwnPropertyDescriptor(target, prop) {
      return Object.getOwnPropertyDescriptor(target, prop);
    },
  });
  const req = () => reqProxy;

  const fn = new Function('exports', 'require', ...globalNames, transpiled);
  fn(exportsObj, req, ...globalValues);
  return exportsObj;
}

function findNewestRustCoreSource(rootDir = ROOT_DIR) {
  const candidates = [
    path.join(rootDir, 'crates/lindo-core/Cargo.toml'),
    path.join(rootDir, 'scripts/host_lindo_core_napi.cpp'),
  ];
  let newestPath = null;
  let newestMtimeMs = 0;

  function checkFile(filePath) {
    try {
      const st = fs.statSync(filePath);
      if (st.isFile() && st.mtimeMs > newestMtimeMs) {
        newestMtimeMs = st.mtimeMs;
        newestPath = filePath;
      }
    } catch (_) {
      // ignore missing optional paths
    }
  }

  for (const c of candidates) checkFile(c);

  const srcDir = path.join(rootDir, 'crates/lindo-core/src');
  if (fs.existsSync(srcDir)) {
    const stack = [srcDir];
    while (stack.length > 0) {
      const cur = stack.pop();
      for (const entry of fs.readdirSync(cur, { withFileTypes: true })) {
        const full = path.join(cur, entry.name);
        if (entry.isDirectory()) {
          stack.push(full);
        } else if (entry.isFile() && entry.name.endsWith('.rs')) {
          checkFile(full);
        }
      }
    }
  }

  return { newestPath, newestMtimeMs };
}

function loadFreshHostLindoCoreAddon(rootDir = ROOT_DIR) {
  const addonPath = path.join(rootDir, 'crates/lindo-core/target/host-napi/lindo_core_host.node');
  if (!fs.existsSync(addonPath)) {
    throw new Error(
      `Missing ${path.relative(rootDir, addonPath)}; run ./scripts/build_host_core_napi.sh first.`
    );
  }
  if (process.env.LINDO_SKIP_NAPI_FRESHNESS_CHECK !== '1') {
    const addonMtimeMs = fs.statSync(addonPath).mtimeMs;
    const { newestPath, newestMtimeMs } = findNewestRustCoreSource(rootDir);
    if (newestPath && newestMtimeMs > addonMtimeMs + 1000) {
      throw new Error(
        `Stale ${path.relative(rootDir, addonPath)} is older than ${path.relative(rootDir, newestPath)}; ` +
          `rebuild with ./scripts/build_host_core_napi.sh before running Harmony Node tests.`
      );
    }
  }
  return require(addonPath);
}

module.exports = {
  ts,
  preprocessArkTsToTs,
  createArkUiGlobals,
  createKitStubs,
  loadArkTsModule,
  loadFreshHostLindoCoreAddon,
};
