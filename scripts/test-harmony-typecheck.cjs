#!/usr/bin/env node
'use strict';

// Strict TypeScript 5.9 typechecker across all `harmony-app/entry/src/main/ets/**/*.ets` files.
// Uses `preprocessArkTsToTs` from `scripts/harmony-ets-loader.cjs` inside a virtual
// `ts.CompilerHost` so every production `.ets` module is resolved and checked together
// with `strict: true` against HarmonyOS SDK ambient declarations + `liblindo_ech_napi.so`.

const fs = require('node:fs');
const path = require('node:path');
const { preprocessArkTsToTs } = require('./harmony-ets-loader.cjs');

const ROOT_DIR = path.resolve(__dirname, '..');
const TS_PATH = path.join(ROOT_DIR, 'desktop-tauri/node_modules/typescript');
const ts = require(TS_PATH);
const ETS_ROOT = path.join(ROOT_DIR, 'harmony-app/entry/src/main/ets');
const NAPI_DTS_PATH = path.join(ROOT_DIR, 'harmony-app/entry/src/main/cpp/types/liblindo_ech_napi/index.d.ts');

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

const HARMONY_AMBIENT_DTS = `
declare module '@kit.AbilityKit' {
  export namespace common {
    export type Context = any;
    export type UIAbilityContext = any;
  }
  export namespace bundleManager {
    export type AlternateIconInfo = any;
    export type BundleInfo = any;
    export const BundleFlag: any;
    export function getAlternateIcons(): Promise<AlternateIconInfo[]>;
    export function getBundleInfoForSelfSync(flags: number): BundleInfo;
    export function setAlternateIcon(iconName: string): Promise<void>;
  }
  export namespace ConfigurationConstant {
    export type ColorMode = any;
    export const ColorMode: any;
  }
  export namespace AbilityConstant {
    export type LaunchParam = any;
  }
  export class UIAbility {
    context: common.UIAbilityContext;
    onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void;
    onDestroy(): void;
    onWindowStageCreate(windowStage: any): void;
    onWindowStageDestroy(): void;
    onForeground(): void;
    onBackground(): void;
    onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void;
    onConfigurationUpdate(newConfig: Configuration): void;
  }
  export type Want = any;
  export type Configuration = any;
}
declare module '@kit.ArkData' {
  export namespace preferences {
    export type Options = any;
    export type Preferences = any;
    export type ValueType = string | number | boolean | Array<string> | Array<number> | Array<boolean> | Uint8Array | bigint | Object;
    export function getPreferences(context: any, options: Options): Promise<Preferences>;
    export function getPreferencesSync(context: any, options: Options): Preferences;
    export function deletePreferences(context: any, options: Options | string): Promise<void>;
  }
}
declare module '@kit.ArkTS' {
  export namespace util {
    export class Base64Helper {
      encodeToStringSync(src: Uint8Array, options?: any): string;
      decodeSync(src: string | Uint8Array, options?: any): Uint8Array;
    }
    export class TextDecoder {
      static create(encoding?: string, options?: any): TextDecoder;
      decodeToString(input: Uint8Array, options?: any): string;
    }
    export class TextEncoder {
      static create(encoding?: string): TextEncoder;
      encodeInto(input: string): Uint8Array;
    }
  }
}
declare module '@kit.ArkUI' {
  export namespace window {
    export type AvoidArea = any;
    export type AvoidAreaOptions = any;
    export type Window = any;
    export type WindowProperties = any;
    export type WindowStage = any;
    export type Size = any;
    export type SystemBarProperties = any;
    export type WindowStatusType = any;
    export type AvoidAreaType = any;
    export type Orientation = any;
    export const AvoidAreaType: any;
    export const Orientation: any;
    export const WindowStatusType: any;
    export function getLastWindow(ctx: any): Promise<Window>;
  }
  export namespace display {
    export type FoldStatus = any;
    export const FoldStatus: any;
    export function getDefaultDisplaySync(): any;
    export function getFoldStatus(): FoldStatus;
    export function isFoldable(): boolean;
    export function on(type: string, cb: (...args: any[]) => void): void;
    export function off(type: string, cb?: (...args: any[]) => void): void;
  }
  export namespace uiMaterial {
    export class Material { static readonly empty: Material; constructor(opt?: any); [k: string]: any; }
    export class ImmersiveMaterial extends Material { constructor(opt?: any); }
    export const ImmersiveStyle: any;
    export const MaterialState: any;
    export function getMaterialInfo(): any;
    export function isImmersiveMaterialSupported(): boolean;
  }
  export namespace curves {
    export function springMotion(response?: number, dampingFraction?: number, overlapDuration?: number): any;
  }
  export const KeyboardAvoidMode: any;
  export const LengthMetrics: any;
  export const LengthMetricsUnit: any;
  export type UIContext = any;
}
declare module '@kit.ArkWeb' {
  export namespace webview {
    export class ProxyConfig { [k: string]: any; }
    export class ProxyController { static applyProxyOverride(...args: any[]): void; static removeProxyOverride(...args: any[]): void; }
    export class WebCookieManager {
      static fetchCookieSync(url: string, incognito?: boolean): string;
      static configCookieSync(url: string, value: string, incognito?: boolean, includeHttpOnly?: boolean): void;
      static clearAllCookiesSync(incognito?: boolean): void;
      static putAcceptCookieEnabled(accept: boolean): void;
      static putAcceptThirdPartyCookieEnabled(accept: boolean): void;
      static isThirdPartyCookieAllowed(): boolean;
      static saveCookieAsync(): Promise<void>;
    }
    export class WebDownloadDelegate {
      onBeforeDownload(cb: (item: WebDownloadItem) => void): void;
      onDownloadFinish(cb: (item: WebDownloadItem) => void): void;
      onDownloadFailed(cb: (item: WebDownloadItem) => void): void;
    }
    export interface WebDownloadItem {
      getGuid(): string;
      getSuggestedFileName(): string;
      getUrl(): string;
      getFullPath(): string;
      getLastErrorCode(): number;
      start(path: string): void;
      cancel(): void;
    }
    export class WebStorage { static deleteAllData(incognito?: boolean): void; }
    export class WebviewController {
      static initializeWebEngine(): void;
      static setWebDebuggingAccess(v: boolean): void;
      loadUrl(url: string, headers?: any[]): void;
      refresh(): void;
      backward(): void;
      accessBackward(): boolean;
      runJavaScript(script: string): Promise<string>;
      getUserAgent(): string;
      getUrl(): string;
      onActive(): void;
      onInactive(): void;
      setDownloadDelegate(delegate: WebDownloadDelegate): void;
      [k: string]: any;
    }
  }
}
declare module '@kit.AssetStoreKit' {
  export namespace asset {
    export type Value = any;
    export type Tag = any;
    export type AssetMap = Map<any, any>;
    export const Tag: any;
    export const Accessibility: any;
    export const ConflictResolution: any;
    export const ReturnType: any;
    export function add(attr: AssetMap): Promise<void>;
    export function query(attr: AssetMap): Promise<Array<AssetMap>>;
    export function remove(attr: AssetMap): Promise<void>;
  }
}
declare module '@kit.BasicServicesKit' {
  export type BusinessError<T = void> = Error & { code: number; data?: T };
  export namespace deviceInfo {
    export const sdkApiVersion: number;
    export const deviceType: string;
    export function apiAvailable(version: string): boolean;
  }
  export namespace pasteboard {
    export type PasteData = any;
    export const MIMETYPE_TEXT_PLAIN: string;
    export function createData(mimeType: string, value: any): PasteData;
    export function getSystemPasteboard(): any;
  }
  export namespace print {
    export type PrintAttributes = any;
    export function print(jobNameOrFiles: string | Array<string>, adapterOrContext?: any, attrs?: PrintAttributes, context?: any): Promise<any>;
  }
}
declare module '@kit.CoreFileKit' {
  export namespace fileIo {
    export type File = any;
    export type Stat = any;
    export const OpenMode: any;
    export function accessSync(path: string): boolean;
    export function statSync(path: string): Stat;
    export function stat(path: string): Promise<Stat>;
    export function openSync(path: string, mode?: number): File;
    export function open(path: string, mode?: number): Promise<File>;
    export function readSync(fd: number, buf: ArrayBuffer, opts?: any): number;
    export function read(fd: number, buf: ArrayBuffer, opts?: any): Promise<number>;
    export function readTextSync(path: string, opts?: any): string;
    export function writeSync(fd: number, data: ArrayBufferLike | string, opts?: any): number;
    export function write(fd: number, data: ArrayBufferLike | string, opts?: any): Promise<number>;
    export function closeSync(file: File | number): void;
    export function close(file: File | number): Promise<void>;
    export function copyFileSync(src: string | number, dest: string | number): void;
    export function mkdirSync(path: string, recursion?: boolean): void;
    export function renameSync(oldPath: string, newPath: string): void;
    export function rename(oldPath: string, newPath: string): Promise<void>;
    export function unlinkSync(path: string): void;
    export function unlink(path: string): Promise<void>;
    export function listFileSync(path: string, opts?: any): string[];
    export function listFile(path: string, opts?: any): Promise<string[]>;
  }
  export namespace fileUri {
    export function getUriFromPath(path: string): string;
  }
  export namespace picker {
    export class DocumentSelectOptions { [k: string]: any; }
    export class DocumentSaveOptions { [k: string]: any; }
    export class DocumentViewPicker {
      constructor(ctx?: any);
      select(opts?: DocumentSelectOptions): Promise<Array<string>>;
      save(opts?: DocumentSaveOptions): Promise<Array<string>>;
    }
  }
}
declare module '@kit.CryptoArchitectureKit' {
  export namespace cryptoFramework {
    export type AsyKeyGenerator = any;
    export type Cipher = any;
    export type DataBlob = { data: Uint8Array };
    export type GcmParamsSpec = any;
    export type KeyPair = any;
    export type PriKey = any;
    export type Random = any;
    export type SymKey = any;
    export const CryptoMode: any;
    export function createAsyKeyGenerator(algName: string): AsyKeyGenerator;
    export function createCipher(transformation: string): Cipher;
    export function createRandom(): Random;
    export function createSymKeyGenerator(algName: string): any;
  }
}
declare module '@kit.IMEKit' {
  export namespace inputMethod {
    export function getController(): any;
  }
}
declare module '@kit.ImageKit' {
  export namespace image {
    export type DecodingOptions = any;
    export type ImageInfo = any;
    export type ImagePacker = any;
    export type ImageSource = any;
    export type PackingOption = any;
    export type PixelMap = any;
    export function createImagePacker(): ImagePacker;
    export function createImageSource(src: any, opts?: any): ImageSource;
  }
}
declare module '@kit.InputKit' {
  export const KeyCode: any;
}
declare module '@kit.MediaLibraryKit' {
  export namespace photoAccessHelper {
    export type PhotoAccessHelper = any;
    export class PhotoSelectOptions { [k: string]: any; }
    export type PhotoSelectResult = { photoUris: Array<string>; isOriginalPhoto?: boolean };
    export const PhotoType: any;
    export const PhotoViewMIMETypes: any;
    export class PhotoViewPicker { select(opts?: PhotoSelectOptions): Promise<PhotoSelectResult>; }
    export function getPhotoAccessHelper(ctx: any): PhotoAccessHelper;
  }
}
declare module '@kit.NetworkKit' {
  export namespace connection {
    export type ConnectionProperties = any;
    export type HttpProxy = any;
    export type NetAddress = any;
    export type NetCapabilities = any;
    export type NetCapabilityInfo = any;
    export type NetConnection = any;
    export type NetConnectionPropertyInfo = any;
    export type NetHandle = any;
    export type RouteInfo = any;
    export type NetBearType = any;
    export type NetCap = any;
    export const NetBearType: any;
    export const NetCap: any;
    export function createNetConnection(netSpecifier?: any, timeout?: number): NetConnection;
    export function getAddressesByName(host: string): Promise<Array<NetAddress>>;
    export function getAllNets(): Promise<Array<NetHandle>>;
    export function getConnectionProperties(netHandle: NetHandle): Promise<ConnectionProperties>;
    export function getDefaultHttpProxy(): Promise<HttpProxy>;
    export function getDefaultNet(): Promise<NetHandle>;
    export function getNetCapabilities(netHandle: NetHandle): Promise<NetCapabilities>;
    export function hasDefaultNetSync(): boolean;
  }
  export namespace http {
    export type HttpRequest = any;
    export type HttpRequestOptions = any;
    export type HttpResponse = any;
    export const HttpDataType: any;
    export const RequestMethod: any;
    export function createHttp(): HttpRequest;
  }
}
declare module '@kit.PerformanceAnalysisKit' {
  export namespace hilog {
    export function info(domain: number, tag: string, format: string, ...args: any[]): void;
    export function warn(domain: number, tag: string, format: string, ...args: any[]): void;
    export function error(domain: number, tag: string, format: string, ...args: any[]): void;
  }
}
declare module '@kit.ScanKit' {
  export namespace detectBarcode { export function decode(input: any, opts?: any): Promise<any>; }
  export namespace generateBarcode {
    export type CreateOptions = any;
    export const ErrorCorrectionLevel: any;
    export function createBarcode(content: string, opts: CreateOptions): Promise<any>;
  }
  export namespace scanBarcode {
    export type ScanOptions = any;
    export type ScanResult = any;
    export function startScanForResult(ctx: any, opts?: ScanOptions): Promise<ScanResult>;
  }
  export namespace scanCore { export const ScanType: any; }
}
declare module 'liblindo_ech_napi.so' {
  const native: {
    generateCaJson: () => string;
    startGateway: (certPem: string, keyPem: string) => number;
    startGatewayWithMode: (certPem: string, keyPem: string, routeMode: number, proxyHost: string, proxyPort: number, netHandle?: number, bypassVpn?: boolean) => number;
    setRouteMode: (routeMode: number, proxyHost: string, proxyPort: number) => boolean;
    updateNetwork: (netHandle: number, bypassVpn: boolean) => void;
    canBindNetwork: (netHandle: number) => boolean;
    setBrowserMajorVersion: (major: number) => void;
    notifyNetworkChanged: () => void;
    getRouteMode: () => string;
    stopGateway: () => void;
    verifyLeafDer: (leafDer: Uint8Array, host: string) => boolean;
    shouldMitmHost: (host: string) => boolean;
    rotateStickyIp: () => void;
    rotateStickyIpForChallenge: () => void;
    getStatusJson: () => string;
    callCoreSync: (cmd: string, argsJson: string) => string;
    startCore: (appDataDir: string, appVersion: string, onEvent: (callId: number, eventOrError: string | null, payloadJson: string) => void, onOpenUrl?: (url: string) => void) => number;
    invokeCore: (callId: number, cmd: string, argsJson: string) => number;
    cancelCore: (callId: number) => number;
    setCoreForeground: (active: boolean) => void;
    notifyCoreUiActivity: (activityJson: string) => void;
    notifyCoreNetworkChanged: (networkSnapshotJson: string) => void;
    registerCoreWebViewExecutor: (executor: ((reqId: number, method: string, paramsJson: string, timeoutMs: number) => void) | null) => number;
    completeCoreWebViewCommand: (reqId: number, ok: boolean, resultOrErrJson: string) => void;
  };
  export default native;
}

declare namespace AppStorage {
  export function get<T = any>(propName: string): T | undefined;
  export function set<T = any>(propName: string, newValue: T): boolean;
  export function setOrCreate<T = any>(propName: string, newValue: T): void;
}
declare const LocalStorage: any;
declare class Scroller { scrollToIndex(...a: any[]): void; scrollTo(...a: any[]): void; scrollEdge(...a: any[]): void; scrollBy(...a: any[]): void; currentOffset(): any; isAtEnd(): boolean; getItemRect(index: number): RectResult; }
declare class ListScroller extends Scroller { closeAllSwipeActions(): void; }
declare class VideoController { start(): void; pause(): void; stop(): void; setCurrentTime(v: number, mode?: any): void; requestFullscreen(v: boolean): void; exitFullscreen(): void; reset(): void; }
declare class TabsController { changeIndex(i: number): void; }
declare class TextController { setStyledString(s: any): void; closeSelectionMenu(): void; }
declare class TextAreaController { caretPosition(v: number): void; stopEditing(): void; }
declare class TextInputController { caretPosition(v: number): void; stopEditing(): void; }
declare class SearchController { caretPosition(v: number): void; stopEditing(): void; }
declare class SwiperController { showNext(): void; showPrevious(): void; changeIndex(i: number, anim?: boolean): void; }
declare class RichEditorController { [k: string]: any; }
declare class CustomDialogController { constructor(opt?: any); open(): void; close(): void; }
declare class WebResourceResponse { setResponseData(d: any): void; setResponseEncoding(e: string): void; setResponseMimeType(m: string): void; setResponseCode(c: number): void; setReasonMessage(m: string): void; setResponseHeader(h: any[]): void; setResponseIsReady(r: boolean): void; }
declare class RenderingContextSettings { constructor(antialias?: boolean); }
declare class CanvasRenderingContext2D { constructor(settings?: RenderingContextSettings, unit?: any); [k: string]: any; }
declare class Path2D { constructor(d?: string | Path2D, unit?: any); addPath(p: Path2D, m?: any): void; [k: string]: any; }
declare type SizeOptions = { width?: Length; height?: Length };
declare type AnimateParam = any;
declare type TransitionEdge = any; declare const TransitionEdge: any;
declare type Edge = any; declare const Edge: any;
declare function canIUse(syscap: string): boolean;
declare class Resource { id: number; type: number; bundleName: string; moduleName: string; }
declare type ResourceStr = string | Resource;
declare type ResourceColor = string | number | Resource | any;
declare type Length = string | number | Resource;
declare type Dimension = string | number | Resource;
declare type AttributeModifier<T = any> = { applyNormalAttribute?(instance: T): void; applyPressedAttribute?(instance: T): void; };
declare type CommonAttribute = any;
declare type BorderOptions = any;
declare type ShadowOptions = any;
declare type Padding = any;
declare type Margin = any;
declare type Area = any;
declare type RectResult = { x: number; y: number; width: number; height: number };
declare type Header = { headerKey: string; headerValue: string };
declare type JsResult = { handleCancel(): void; handleConfirm(): void; handlePromptConfirm(v: string): void; };
declare type FileSelectorResult = { handleFileList(uris: Array<string>): void; };
declare type FileSelectorParam = { getAcceptType(): Array<string>; getMode(): number; };
declare type EditMenuOptions = any;
declare type TextMenuItem = any;
declare const TextMenuItemId: any;
declare type TextRange = { start?: number; end?: number };
declare type GestureEvent = any;
declare type ClickEvent = any;
declare type TouchEvent = any;
declare type KeyEvent = any;
declare type TransitionEffect = any;
declare const TransitionEffect: any;
declare type Color = any; declare const Color: any;
declare type Curve = any; declare const Curve: any;
declare type FontWeight = any; declare const FontWeight: any;
declare type FontStyle = any; declare const FontStyle: any;
declare type TextAlign = any; declare const TextAlign: any;
declare type TextOverflow = any; declare const TextOverflow: any;
declare type EllipsisMode = any; declare const EllipsisMode: any;
declare type Alignment = any; declare const Alignment: any;
declare type FlexAlign = any; declare const FlexAlign: any;
declare type HorizontalAlign = any; declare const HorizontalAlign: any;
declare type VerticalAlign = any; declare const VerticalAlign: any;
declare type ImageFit = any; declare const ImageFit: any;
declare type ImageSpanAlignment = any; declare const ImageSpanAlignment: any;
declare type TextDecorationType = any; declare const TextDecorationType: any;
declare type BarMode = any; declare const BarMode: any;
declare type BarPosition = any; declare const BarPosition: any;
declare type HitTestMode = any; declare const HitTestMode: any;
declare type Visibility = any; declare const Visibility: any;
declare type EdgeEffect = any; declare const EdgeEffect: any;
declare type Axis = any; declare const Axis: any;
declare type BarState = any; declare const BarState: any;
declare type StickyStyle = any; declare const StickyStyle: any;
declare type MixedMode = any; declare const MixedMode: any;
declare type CacheMode = any; declare const CacheMode: any;
declare type WebDarkMode = any; declare const WebDarkMode: any;
declare type MessageLevel = any; declare const MessageLevel: any;
declare type FileSelectorMode = any; declare const FileSelectorMode: any;
declare type NestedScrollMode = any; declare const NestedScrollMode: any;
declare type CopyOptions = any; declare const CopyOptions: any;
declare type EnterKeyType = any; declare const EnterKeyType: any;
declare type InputType = any; declare const InputType: any;
declare type Placement = any; declare const Placement: any;
declare type ArrowPointPosition = any; declare const ArrowPointPosition: any;
declare type ProgressType = any; declare const ProgressType: any;
declare type ButtonType = any; declare const ButtonType: any;
declare type SliderStyle = any; declare const SliderStyle: any;
declare type ToggleType = any; declare const ToggleType: any;
declare type NavigationTitleMode = any; declare const NavigationTitleMode: any;
declare type DialogAlignment = any; declare const DialogAlignment: any;
declare type PanDirection = any; declare const PanDirection: any;
declare type TextCase = any; declare const TextCase: any;
declare type WordBreak = any; declare const WordBreak: any;
declare type LineBreakStrategy = any; declare const LineBreakStrategy: any;
declare type ScrollState = any; declare const ScrollState: any;
declare type RefreshStatus = any; declare const RefreshStatus: any;
declare type ModalTransition = any; declare const ModalTransition: any;
declare type SheetSize = any; declare const SheetSize: any;
declare type SheetType = any; declare const SheetType: any;
declare type DismissReason = any; declare const DismissReason: any;
declare type HoverEffect = any; declare const HoverEffect: any;
declare type ResponseType = any; declare const ResponseType: any;
declare type KeyType = any; declare const KeyType: any;
declare type TouchType = any; declare const TouchType: any;
declare type GestureMode = any; declare const GestureMode: any;
declare type GestureMask = any; declare const GestureMask: any;
declare type GesturePriority = any; declare const GesturePriority: any;
declare type SourceType = any; declare const SourceType: any;
declare type PlayMode = any; declare const PlayMode: any;
declare type FillMode = any; declare const FillMode: any;
declare type ScrollAlign = any; declare const ScrollAlign: any;
declare type ScrollSource = any; declare const ScrollSource: any;
declare type BlurStyle = any; declare const BlurStyle: any;
declare type ThemeColorMode = any; declare const ThemeColorMode: any;
declare function $r(res: string, ...params: any[]): Resource;
declare function $rawfile(res: string): Resource;
declare function vp2px(v: number): number;
declare function px2vp(v: number): number;
declare function fp2px(v: number): number;
declare function px2fp(v: number): number;
declare function animateTo(param: any, event: () => void): void;
declare function getContext(component?: any): any;
declare interface IDataSource { totalCount(): number; getData(index: number): any; registerDataChangeListener(listener: DataChangeListener): void; unregisterDataChangeListener(listener: DataChangeListener): void; }
declare interface DataChangeListener { onDataReloaded(): void; onDataAdd(index: number): void; onDataChange(index: number): void; onDataDelete(index: number): void; onDataMove(from: number, to: number): void; onDatasetChange?(ops: any[]): void; }
declare function setTimeout(handler: (...args: any[]) => void, timeout?: number, ...args: any[]): number;
declare function clearTimeout(id?: number): void;
declare function setInterval(handler: (...args: any[]) => void, timeout?: number, ...args: any[]): number;
declare function clearInterval(id?: number): void;
`;

function main() {
  const t0 = Date.now();
  const etsFiles = listEtsFiles(ETS_ROOT);
  const virtualTsFiles = new Map();
  const rootNames = [];

  const ambientPath = path.join(ETS_ROOT, '__harmony_sdk_ambient__.d.ts');
  virtualTsFiles.set(ambientPath, HARMONY_AMBIENT_DTS);
  rootNames.push(ambientPath);

  for (const etsFile of etsFiles) {
    const virtualTsPath = etsFile.slice(0, -4) + '.ts';
    const raw = fs.readFileSync(etsFile, 'utf8');
    // Prepend `getUIContext` onto ArkTS struct classes by adding it to preprocessed struct bodies
    // Mark ArkUI-injected `@Prop`/`@Link`/`@Consume`/`@ObjectLink` fields without initializers with definite assignment (`!`)
    // so `strict: true` (including `strictPropertyInitialization: true`) still enforces strict initialization on all real classes.
    const rawWithDefiniteProps = raw.replace(
      /(@(?:Prop|Link|Consume|ObjectLink|Require)\b[^\n;]*?\b)([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^=;\n]+);/g,
      '$1$2!: $3;'
    );
    let tsSrc = preprocessArkTsToTs(rawWithDefiniteProps);
    tsSrc = tsSrc.replace(/\b(export class [A-Za-z0-9_]+)\s*\{/g, (m, head) => {
      // Only add ArkTS Component base helper method on files that originally declared `struct`
      if (new RegExp(`\\bstruct\\s+${head.split(' ').pop()}\\b`).test(raw)) {
        return `${head} { getUIContext(): any { return {}; }`;
      }
      return m;
    });
    virtualTsFiles.set(virtualTsPath, tsSrc);
    rootNames.push(virtualTsPath);
  }

  const options = {
    strict: true,
    noEmit: true,
    target: ts.ScriptTarget.ES2022,
    module: ts.ModuleKind.ESNext,
    moduleResolution: ts.ModuleResolutionKind.Node10,
    lib: ['lib.es2022.d.ts'],
    skipLibCheck: true,
    useUnknownInCatchVariables: false,
    allowJs: false,
  };

  const baseHost = ts.createCompilerHost(options, true);
  const host = {
    ...baseHost,
    fileExists(fileName) {
      if (virtualTsFiles.has(fileName)) return true;
      return baseHost.fileExists(fileName);
    },
    readFile(fileName) {
      if (virtualTsFiles.has(fileName)) return virtualTsFiles.get(fileName);
      return baseHost.readFile(fileName);
    },
    getSourceFile(fileName, languageVersion, onError, shouldCreateNewSourceFile) {
      if (virtualTsFiles.has(fileName)) {
        return ts.createSourceFile(fileName, virtualTsFiles.get(fileName), languageVersion, true, ts.ScriptKind.TS);
      }
      return baseHost.getSourceFile(fileName, languageVersion, onError, shouldCreateNewSourceFile);
    },
  };

  const program = ts.createProgram(rootNames, options, host);
  const allDiagnostics = ts.getPreEmitDiagnostics(program);

  if (allDiagnostics.length > 0) {
    for (const d of allDiagnostics.slice(0, 60)) {
      const fileLabel = d.file
        ? path.relative(ROOT_DIR, d.file.fileName).replace(/\.ts$/, '.ets')
        : '<global>';
      const pos = d.file && d.start !== undefined
        ? d.file.getLineAndCharacterOfPosition(d.start)
        : { line: 0, character: 0 };
      const msg = ts.flattenDiagnosticMessageText(d.messageText, '\n');
      console.error(`${fileLabel}:${pos.line + 1}:${pos.character + 1} TS${d.code}: ${msg}`);
    }
    console.error(`FAIL: TypeScript ${ts.version} strict check found ${allDiagnostics.length} error(s) across ${etsFiles.length} .ets files (${Date.now() - t0}ms)`);
    process.exit(1);
  }

  console.log(
    `OK: TypeScript ${ts.version} strict check passed: 0 errors across ${etsFiles.length} .ets files (${Date.now() - t0}ms)`
  );
}

main();
