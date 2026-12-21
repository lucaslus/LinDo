import { hilog } from '@kit.PerformanceAnalysisKit';
import { display } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { MiniAppLibrary } from '../main/ets/core/links/DeepLinkPolicy';
import { ArkWebApiBridge, BinaryFetchResult } from '../main/ets/core/network/ArkWebApiBridge';
import { EchGatewayBridge } from '../main/ets/core/network/EchGatewayBridge';
import { EchImageCache } from '../main/ets/core/network/EchImageCache';
import { BridgeHttpResponse } from '../main/ets/core/network/WebBridgeContract';
import { BookmarkTagHistoryStore } from '../main/ets/core/site/BookmarkTagStore';
import { LinuxDoEmojiCatalog } from '../main/ets/core/site/LinuxDoEmojiCatalog';
import { SessionStore } from '../main/ets/core/storage/SessionStore';
import { installAsyncPreviewerShims, installSyncPreviewerShims } from './previewerShims';

class SyncPreviewerDeps {
  appStorage: Object = AppStorage as Object;
  getDisplaySnapshot: () => Object = (): Object => display.getDefaultDisplaySync() as Object;
  webviewCookieMgr: Object = webview.WebCookieManager as Object;
  webviewController: Object = webview.WebviewController as Object;
  SessionStore: Object = SessionStore as Object;
  BookmarkTagHistoryStore: Object = BookmarkTagHistoryStore as Object;
  MiniAppLibrary: Object = MiniAppLibrary as Object;
  onTick: () => void = (): void => {
    ensureAsyncPreviewerShimsInstalled();
  };
}

class AsyncPreviewerDeps {
  appStorage: Object = AppStorage as Object;
  ArkWebApiBridge: Object = ArkWebApiBridge as Object;
  EchGatewayBridge: Object = EchGatewayBridge as Object;
  BinaryFetchResult: Object = BinaryFetchResult as Object;
  BridgeHttpResponse: Object = BridgeHttpResponse as Object;
}

let previewerSyncDone: boolean = false;
let previewerAsyncDone: boolean = false;
let previewerAsyncTimer: number = -1;

export function ensureAsyncPreviewerShimsInstalled(): void {
  if (!previewerSyncDone || previewerAsyncDone) {
    if (previewerAsyncDone && previewerAsyncTimer >= 0) {
      clearInterval(previewerAsyncTimer);
      previewerAsyncTimer = -1;
    }
    return;
  }
  try {
    LinuxDoEmojiCatalog.registerSingleEmojiUrl('lark_008', 'https://linux.do/images/emoji/lark_008.png');
    EchGatewayBridge.setPreviewerMockSupported(true);
    EchImageCache.setPreviewerInlineDataUri(
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAWElEQVR4nGNgoBAwMjAw/GfAAf7//8/AyMiIX5ORkREuTpwYbjUgw6gBowYMPQOQ5R8zMvK4wP//fyQ3MDJCMYgP0iZ6GgB2A8hG4jQAGz2DAwAAAABJRU5ErkJggg=='
    );
    previewerAsyncDone = installAsyncPreviewerShims(new AsyncPreviewerDeps());
    if (previewerAsyncDone) {
      hilog.info(0x1d00, 'LinDo_Mock', 'ensureAsync done=true');
      if (previewerAsyncTimer >= 0) {
        clearInterval(previewerAsyncTimer);
        previewerAsyncTimer = -1;
      }
    }
  } catch (err) {
    hilog.error(0x1d00, 'LinDo_Mock', 'ensureAsync err=%{public}s', String(err));
  }
}

export function installPreviewerRuntimeIfNeeded(): boolean {
  if (!previewerSyncDone) {
    previewerSyncDone = installSyncPreviewerShims(new SyncPreviewerDeps());
    hilog.info(0x1d00, 'LinDo_Mock', 'installSync=%{public}s', String(previewerSyncDone));
    if (previewerSyncDone) {
      try {
        AppStorage.setOrCreate<string>('__lindoPreviewerEchMock', 'previewer_api20');
      } catch (_err) {
        // ignore
      }
    }
  }
  if (previewerSyncDone && !previewerAsyncDone && previewerAsyncTimer < 0) {
    setTimeout(() => {
      ensureAsyncPreviewerShimsInstalled();
    }, 0);
    previewerAsyncTimer = setInterval(() => {
      ensureAsyncPreviewerShimsInstalled();
    }, 40);
  }
  return previewerSyncDone;
}
