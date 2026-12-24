import { AbilityConstant, bundleManager, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { HarmonyOrientationPolicy } from '../core/links/DeepLinkPolicy';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { APP_STORAGE_ECH_READY, EchGatewayBridge } from '../core/network/EchGatewayBridge';
import { EchImageCache } from '../core/network/EchImageCache';
import { HarmonyLindoWebViewHost } from '../core/network/HarmonyLindoWebViewHost';
import { LindoCoreBridge } from '../core/network/LindoCoreBridge';
import { APP_STORAGE_EMOJI_CATALOG_VERSION, LinuxDoEmojiCatalog } from '../core/site/LinuxDoEmojiCatalog';
import { TopicLastViewedFloorStore } from '../core/site/TopicLastViewedFloorStore';
import { SessionStore, StoredPreferencesSnapshot } from '../core/storage/SessionStore';
import {
  APP_STORAGE_BOTTOM_AVOID_VP,
  APP_STORAGE_FOLD_STATUS,
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  APP_STORAGE_LEFT_AVOID_VP,
  APP_STORAGE_RIGHT_AVOID_VP,
  APP_STORAGE_TOP_AVOID_VP,
  APP_STORAGE_WINDOW_HEIGHT_VP,
  APP_STORAGE_WINDOW_WIDTH_VP
} from '../ui/layout/LayoutMetrics';

export const APP_STORAGE_SYSTEM_DARK: string = 'lindoSystemDark';
export const APP_STORAGE_PENDING_DEEP_LINK: string = 'lindoPendingDeepLink';
export const APP_STORAGE_APP_IN_FOREGROUND: string = 'lindoAppInForeground';
export {
  APP_STORAGE_TOP_AVOID_VP,
  APP_STORAGE_BOTTOM_AVOID_VP,
  APP_STORAGE_LEFT_AVOID_VP,
  APP_STORAGE_RIGHT_AVOID_VP,
  APP_STORAGE_WINDOW_WIDTH_VP,
  APP_STORAGE_WINDOW_HEIGHT_VP,
  APP_STORAGE_FOLD_STATUS,
  APP_STORAGE_KEYBOARD_HEIGHT_VP
};

export default class EntryAbility extends UIAbility {
  private static activeMainWindow: window.Window | null = null;
  private mainWindow: window.Window | null = null;
  private mainUiContext: UIContext | null = null;
  private systemTopAvoidVp: number = 0;
  private cutoutTopAvoidVp: number = 0;
  private systemBottomAvoidVp: number = 0;
  private navBottomAvoidVp: number = 0;
  private systemLeftAvoidVp: number = 0;
  private cutoutLeftAvoidVp: number = 0;
  private systemRightAvoidVp: number = 0;
  private cutoutRightAvoidVp: number = 0;
  private foldListenerRegistered: boolean = false;
  private lastBackgroundAtMs: number = 0;
  private stageGeneration: number = 0;
  private readonly foldStatusHandler = (status: display.FoldStatus): void => {
    AppStorage.setOrCreate<number>(APP_STORAGE_FOLD_STATUS, status);
    this.refreshWindowMetrics();
  };

  static syncSystemBarForDarkMode(isDark: boolean): void {
    const win: window.Window | null = EntryAbility.activeMainWindow;
    if (win === null) {
      return;
    }
    try {
      win.setWindowBackgroundColor(isDark ? '#101217' : '#F4F6F8');
    } catch (_bgErr) {
      // ignore if window not ready
    }
    if (deviceInfo.deviceType === '2in1') {
      return;
    }
    const barProps: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: isDark ? '#DADBDF' : '#161A22',
      navigationBarContentColor: isDark ? '#DADBDF' : '#161A22'
    };
    win.setWindowSystemBarProperties(barProps).catch((_err: BusinessError) => {
      // ignore on unsupported form factors
    });
  }

  static syncPreferredOrientation(lockPhonePortraitOverride?: boolean): void {
    const win: window.Window | null = EntryAbility.activeMainWindow;
    if (win === null || deviceInfo.deviceType === '2in1') {
      return;
    }
    const lockPref: boolean = lockPhonePortraitOverride !== undefined
      ? lockPhonePortraitOverride
      : SessionStore.loadPreferences().lockPhonePortrait;
    const widthVp: number = AppStorage.get<number>(APP_STORAGE_WINDOW_WIDTH_VP) ?? 390;
    const heightVp: number = AppStorage.get<number>(APP_STORAGE_WINDOW_HEIGHT_VP) ?? 844;
    const smallestWidthVp: number = Math.min(widthVp, heightVp);
    const shouldLock: boolean = HarmonyOrientationPolicy.shouldLockPortrait(lockPref, smallestWidthVp);
    const targetOrientation: window.Orientation = shouldLock
      ? window.Orientation.PORTRAIT
      : window.Orientation.FOLLOW_DESKTOP;
    win.setPreferredOrientation(targetOrientation).catch((_err: BusinessError) => {
      // ignore on unsupported windowing modes
    });
  }

  private static resolveEffectiveDark(systemDark: boolean): boolean {
    const snap: StoredPreferencesSnapshot = SessionStore.loadPreferences();
    if (snap.appearance === 'dark') {
      return true;
    }
    if (snap.appearance === 'light') {
      return false;
    }
    return systemDark;
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    const isDark: boolean = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate<boolean>(APP_STORAGE_SYSTEM_DARK, isDark);
    AppStorage.setOrCreate<number>(APP_STORAGE_TOP_AVOID_VP, 0);
    AppStorage.setOrCreate<number>(APP_STORAGE_BOTTOM_AVOID_VP, 0);
    AppStorage.setOrCreate<number>(APP_STORAGE_LEFT_AVOID_VP, 0);
    AppStorage.setOrCreate<number>(APP_STORAGE_RIGHT_AVOID_VP, 0);
    AppStorage.setOrCreate<number>(APP_STORAGE_WINDOW_WIDTH_VP, 390);
    AppStorage.setOrCreate<number>(APP_STORAGE_WINDOW_HEIGHT_VP, 844);
    AppStorage.setOrCreate<number>(APP_STORAGE_FOLD_STATUS, 0);
    AppStorage.setOrCreate<string>(APP_STORAGE_PENDING_DEEP_LINK, '');
    AppStorage.setOrCreate<boolean>(APP_STORAGE_ECH_READY, false);
    AppStorage.setOrCreate<boolean>(APP_STORAGE_APP_IN_FOREGROUND, true);
    AppStorage.setOrCreate<number>(APP_STORAGE_KEYBOARD_HEIGHT_VP, 0);
    AppStorage.setOrCreate<number>(APP_STORAGE_EMOJI_CATALOG_VERSION, LinuxDoEmojiCatalog.catalogVersion);

    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT
      );
      if (info && typeof info.versionName === 'string' && typeof info.versionCode === 'number') {
        DiagnosticLogger.setRuntimeVersion(info.versionName, info.versionCode);
      }
    } catch (_verErr) {
      // ignore in headless/mock tests
    }

    try {
      webview.WebviewController.initializeWebEngine();
      webview.WebCookieManager.putAcceptCookieEnabled(true);
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(true);
      const thirdPartyOk: boolean = webview.WebCookieManager.isThirdPartyCookieAllowed();
      DiagnosticLogger.info('SYSTEM', 'EntryAbility', 'ArkWeb initialized (thirdPartyCookies=' + (thirdPartyOk ? 'true' : 'false') + ')');
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'EntryAbility', 'initializeWebEngine warning: ' + JSON.stringify(err));
    }

    this.captureIncomingWant(want);
    LindoCoreBridge.ensureRegistered();
    SessionStore.init(this.context)
      .catch(() => {
        // continue with defaults if preferences unavailable
      })
      .then(() => {
        HarmonyLindoWebViewHost.shared().startAndRegister(
          'host-encrypted://' + this.context.filesDir,
          DiagnosticLogger.getRuntimeVersionLabel()
        );
      });
    EchImageCache.init(this.context);
    EchGatewayBridge.initializeAndApply(this.context);
    DiagnosticLogger.info('SYSTEM', 'EntryAbility', 'onCreate completed (systemDark=' + (isDark ? 'true' : 'false') + ')');
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.captureIncomingWant(want);
  }

  onForeground(): void {
    AppStorage.setOrCreate<boolean>(APP_STORAGE_APP_IN_FOREGROUND, true);
    LindoCoreBridge.setCoreForeground(true);
    ArkWebApiBridge.shared().setBridgePaused(false);
    ArkWebApiBridge.shared().recoverPendingRendererExitIfNeeded();
    if (this.lastBackgroundAtMs > 0) {
      const pausedMs: number = Math.max(0, Date.now() - this.lastBackgroundAtMs);
      this.lastBackgroundAtMs = 0;
      ArkWebApiBridge.shared().reapStaleRequests(pausedMs);
      if (!HarmonyLindoWebViewHost.shared().isAsyncBridgeReady()) {
        ArkWebApiBridge.shared().ensureOriginLoaded();
      }
    }
  }

  onBackground(): void {
    this.lastBackgroundAtMs = Date.now();
    AppStorage.setOrCreate<boolean>(APP_STORAGE_APP_IN_FOREGROUND, false);
    LindoCoreBridge.setCoreForeground(false);
    AppStorage.setOrCreate<number>(APP_STORAGE_KEYBOARD_HEIGHT_VP, 0);
    ArkWebApiBridge.shared().flushCookiesOnLifecyclePause();
    ArkWebApiBridge.shared().abortPendingBackgroundRequests();
    ArkWebApiBridge.shared().setBridgePaused(true);
    TopicLastViewedFloorStore.flushPendingPersist();
    SessionStore.flushNowSync();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    const generation: number = ++this.stageGeneration;
    SessionStore.init(this.context)
      .catch(() => {
        // continue with defaults if preferences unavailable
      })
      .then(() => {
        if (generation !== this.stageGeneration) {
          return;
        }
        const persistedReactions: string = SessionStore.loadEnabledReactions();
        if (persistedReactions.length > 0) {
          const parts: string[] = persistedReactions.split('|');
          const likeId: string = parts.length > 0 && parts[0].trim().length > 0 ? parts[0].trim() : 'heart';
          LinuxDoEmojiCatalog.updateEnabledReactions(persistedReactions, likeId);
        }
        // 在 loadContent 前预先写入真实窗口尺寸与安全区，避免折叠屏展开态/平板首帧闪现 390vp 窄屏布局
        this.seedWindowMetricsBeforeLoad(windowStage);
        windowStage.loadContent('pages/Index', (err: BusinessError) => {
          if (generation !== this.stageGeneration) {
            return;
          }
          if (err.code !== 0) {
            DiagnosticLogger.error('SYSTEM', 'EntryAbility', 'loadContent failed: ' + JSON.stringify(err));
            return;
          }
          this.setupImmersiveWindow(windowStage);
        });
      }).catch(() => {
        DiagnosticLogger.error('SYSTEM', 'EntryAbility', 'Window initialization failed');
      });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppStorage.setOrCreate<boolean>(APP_STORAGE_SYSTEM_DARK, isDark);
      this.syncSystemBarStyle(EntryAbility.resolveEffectiveDark(isDark));
    }
    if (newConfig.screenDensity !== undefined || newConfig.direction !== undefined) {
      this.refreshWindowMetrics();
    }
  }

  onWindowStageDestroy(): void {
    this.stageGeneration += 1;
    AppStorage.setOrCreate<boolean>(APP_STORAGE_APP_IN_FOREGROUND, false);
    ArkWebApiBridge.shared().flushCookiesOnLifecyclePause();
    TopicLastViewedFloorStore.flushPendingPersist();
    SessionStore.flushNowSync();
    if (this.foldListenerRegistered) {
      try {
        display.off('foldStatusChange', this.foldStatusHandler);
      } catch (_foldErr) {
        // ignore fold listener cleanup errors
      }
      this.foldListenerRegistered = false;
    }
    if (this.mainWindow !== null) {
      try {
        this.mainWindow.off('avoidAreaChange');
        this.mainWindow.off('windowSizeChange');
        this.mainWindow.off('keyboardHeightChange');
        this.mainWindow.off('windowStatusChange');
      } catch (_err) {
        // ignore listener cleanup errors
      }
      AppStorage.setOrCreate<number>(APP_STORAGE_KEYBOARD_HEIGHT_VP, 0);
      if (EntryAbility.activeMainWindow === this.mainWindow) {
        EntryAbility.activeMainWindow = null;
      }
      this.mainWindow = null;
      this.mainUiContext = null;
    }
  }

  onDestroy(): void {
    this.stageGeneration += 1;
    HarmonyLindoWebViewHost.shared().unregister();
    AppStorage.setOrCreate<boolean>(APP_STORAGE_APP_IN_FOREGROUND, false);
    ArkWebApiBridge.shared().flushCookiesOnLifecyclePause();
    TopicLastViewedFloorStore.flushPendingPersist();
    SessionStore.flushNowSync();
    EchGatewayBridge.destroy();
  }

  private captureIncomingWant(want: Want): void {
    let uri: string = (want.uri ?? '').trim();
    if (uri.length === 0 && want.parameters !== undefined) {
      const params: Record<string, Object> = want.parameters as Record<string, Object>;
      const candidateKeys: string[] = [
        'ohos.extra.param.key.shareAbstract',
        'ability.params.stream',
        'shareContent',
        'text',
        'url',
        'android.intent.extra.TEXT'
      ];
      for (let i = 0; i < candidateKeys.length; i++) {
        const val: Object | undefined = params[candidateKeys[i]];
        if (typeof val === 'string' && val.trim().length > 0) {
          const urlMatch: RegExpExecArray | null = /https?:\/\/(?:www\.)?linux\.do\/[^\s"'<>]+/i.exec(val);
          if (urlMatch !== null && urlMatch[0].length > 0) {
            uri = urlMatch[0];
            break;
          }
        }
      }
    }
    if (uri.length > 0) {
      DiagnosticLogger.info('AUTH', 'DeepLink', 'Captured incoming Want URI');
      AppStorage.setOrCreate<string>(APP_STORAGE_PENDING_DEEP_LINK, uri);
    }
  }

  private pxToVpSafe(px: number, uiCtx: UIContext | null): number {
    if (!Number.isFinite(px) || px <= 0) {
      return 0;
    }
    if (uiCtx !== null) {
      try {
        return uiCtx.px2vp(px);
      } catch (_err) {
        // fall through to display density
      }
    }
    try {
      const density: number = display.getDefaultDisplaySync().densityPixels;
      if (Number.isFinite(density) && density > 0) {
        return px / density;
      }
    } catch (_dispErr) {
      // ignore
    }
    return px / 3;
  }

  private publishAvoidAreas(): void {
    AppStorage.setOrCreate<number>(APP_STORAGE_TOP_AVOID_VP, Math.max(this.systemTopAvoidVp, this.cutoutTopAvoidVp));
    AppStorage.setOrCreate<number>(APP_STORAGE_BOTTOM_AVOID_VP, Math.max(this.systemBottomAvoidVp, this.navBottomAvoidVp));
    AppStorage.setOrCreate<number>(APP_STORAGE_LEFT_AVOID_VP, Math.max(this.systemLeftAvoidVp, this.cutoutLeftAvoidVp));
    AppStorage.setOrCreate<number>(APP_STORAGE_RIGHT_AVOID_VP, Math.max(this.systemRightAvoidVp, this.cutoutRightAvoidVp));
  }

  private applyAvoidAreaPayload(
    areaType: window.AvoidAreaType,
    area: window.AvoidArea,
    winWidthPx: number,
    uiCtx: UIContext | null
  ): void {
    if (areaType === window.AvoidAreaType.TYPE_SYSTEM) {
      this.systemTopAvoidVp = this.pxToVpSafe(area.topRect.height, uiCtx);
      this.systemBottomAvoidVp = this.pxToVpSafe(area.bottomRect.height, uiCtx);
      this.systemLeftAvoidVp = this.pxToVpSafe(area.leftRect.width, uiCtx);
      this.systemRightAvoidVp = this.pxToVpSafe(area.rightRect.width, uiCtx);
      this.publishAvoidAreas();
    } else if (areaType === window.AvoidAreaType.TYPE_CUTOUT) {
      this.cutoutTopAvoidVp = area.topRect.height > 0
        ? this.pxToVpSafe(area.topRect.top + area.topRect.height, uiCtx)
        : 0;
      const rawLeftPx: number = area.leftRect.width > 0 ? (area.leftRect.left + area.leftRect.width) : 0;
      const rawRightPx: number = area.rightRect.width > 0
        ? (winWidthPx > 0 ? Math.max(area.rightRect.width, winWidthPx - area.rightRect.left) : area.rightRect.width)
        : 0;
      this.cutoutLeftAvoidVp = Math.min(96, this.pxToVpSafe(rawLeftPx, uiCtx));
      this.cutoutRightAvoidVp = Math.min(96, this.pxToVpSafe(rawRightPx, uiCtx));
      this.publishAvoidAreas();
    } else if (areaType === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
      this.navBottomAvoidVp = this.pxToVpSafe(area.bottomRect.height, uiCtx);
      this.publishAvoidAreas();
    } else if (areaType === window.AvoidAreaType.TYPE_KEYBOARD) {
      if (AppStorage.get<boolean>(APP_STORAGE_APP_IN_FOREGROUND) !== false) {
        const kbVp: number = area.bottomRect.height > 0 ? this.pxToVpSafe(area.bottomRect.height, uiCtx) : 0;
        AppStorage.setOrCreate<number>(APP_STORAGE_KEYBOARD_HEIGHT_VP, kbVp);
      }
    }
  }

  private refreshWindowMetrics(): void {
    const win: window.Window | null = this.mainWindow;
    if (win === null) {
      return;
    }
    try {
      const props: window.WindowProperties = win.getWindowProperties();
      const winWidthPx: number = props.windowRect.width;
      const winHeightPx: number = props.windowRect.height;
      const widthVp: number = this.pxToVpSafe(winWidthPx, this.mainUiContext);
      const heightVp: number = this.pxToVpSafe(winHeightPx, this.mainUiContext);
      if (widthVp > 0) {
        AppStorage.setOrCreate<number>(APP_STORAGE_WINDOW_WIDTH_VP, widthVp);
      }
      if (heightVp > 0) {
        AppStorage.setOrCreate<number>(APP_STORAGE_WINDOW_HEIGHT_VP, heightVp);
      }
      EntryAbility.syncPreferredOrientation();
      this.applyAvoidAreaPayload(
        window.AvoidAreaType.TYPE_SYSTEM,
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM),
        winWidthPx,
        this.mainUiContext
      );
      this.applyAvoidAreaPayload(
        window.AvoidAreaType.TYPE_CUTOUT,
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT),
        winWidthPx,
        this.mainUiContext
      );
      this.applyAvoidAreaPayload(
        window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR,
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR),
        winWidthPx,
        this.mainUiContext
      );
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'EntryAbility', 'refreshWindowMetrics failed: ' + JSON.stringify(err));
    }
  }

  private seedWindowMetricsBeforeLoad(windowStage: window.WindowStage): void {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      this.mainWindow = win;
      EntryAbility.activeMainWindow = win;
      this.refreshWindowMetrics();
      if (display.isFoldable()) {
        AppStorage.setOrCreate<number>(APP_STORAGE_FOLD_STATUS, display.getFoldStatus());
      }
    } catch (_err) {
      // ignore if main window properties are not yet populated pre-load
    }
  }

  private setupImmersiveWindow(windowStage: window.WindowStage): void {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      this.mainWindow = win;
      EntryAbility.activeMainWindow = win;
      if (deviceInfo.deviceType !== '2in1') {
        win.setWindowLayoutFullScreen(true).then(() => {
          try {
            win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
          } catch (_kbRetryErr) {
            // ignore
          }
          this.refreshWindowMetrics();
        }).catch((err: BusinessError) => {
          DiagnosticLogger.warn('SYSTEM', 'EntryAbility', 'setWindowLayoutFullScreen failed: ' + JSON.stringify(err));
        });
      }

      const uiCtx: UIContext = win.getUIContext();
      this.mainUiContext = uiCtx;
      try {
        uiCtx.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      } catch (kbErr) {
        DiagnosticLogger.warn('SYSTEM', 'EntryAbility', 'setKeyboardAvoidMode failed: ' + JSON.stringify(kbErr));
      }

      this.refreshWindowMetrics();

      win.on('avoidAreaChange', (change: window.AvoidAreaOptions) => {
        let winWidthPx: number = 0;
        try {
          winWidthPx = win.getWindowProperties().windowRect.width;
        } catch (_err) {
          winWidthPx = 0;
        }
        this.applyAvoidAreaPayload(change.type, change.area, winWidthPx, this.mainUiContext);
      });

      win.on('windowSizeChange', (size: window.Size) => {
        const nextW: number = this.pxToVpSafe(size.width, this.mainUiContext);
        const nextH: number = this.pxToVpSafe(size.height, this.mainUiContext);
        if (nextW > 0) {
          AppStorage.setOrCreate<number>(APP_STORAGE_WINDOW_WIDTH_VP, nextW);
        }
        if (nextH > 0) {
          AppStorage.setOrCreate<number>(APP_STORAGE_WINDOW_HEIGHT_VP, nextH);
        }
        this.refreshWindowMetrics();
      });

      try {
        win.on('windowStatusChange', (_status: window.WindowStatusType) => {
          this.refreshWindowMetrics();
        });
      } catch (_wsErr) {
        // ignore on devices without windowStatusChange support
      }

      try {
        if (display.isFoldable() && !this.foldListenerRegistered) {
          AppStorage.setOrCreate<number>(APP_STORAGE_FOLD_STATUS, display.getFoldStatus());
          display.on('foldStatusChange', this.foldStatusHandler);
          this.foldListenerRegistered = true;
        }
      } catch (_foldErr) {
        // ignore on non-foldable or restricted form factors
      }

      win.on('keyboardHeightChange', (heightPx: number) => {
        if (this.mainWindow !== win || AppStorage.get<boolean>(APP_STORAGE_APP_IN_FOREGROUND) === false) {
          return;
        }
        // 优先读取窗口级 TYPE_KEYBOARD 真实重叠高度，防止悬浮窗/分屏或折叠屏下屏幕级 heightPx 大于窗口重叠区导致输入框上移过多（LD-116）
        let effectivePx: number = heightPx;
        if (heightPx > 0) {
          try {
            const kbArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
            if (kbArea && kbArea.bottomRect && kbArea.bottomRect.height >= 0) {
              effectivePx = Math.min(heightPx, kbArea.bottomRect.height > 0 ? kbArea.bottomRect.height : heightPx);
            }
          } catch (_kbAreaErr) {
            // fallback to heightPx
          }
        }
        const kbVp: number = effectivePx > 0 ? this.pxToVpSafe(effectivePx, this.mainUiContext) : 0;
        AppStorage.setOrCreate<number>(APP_STORAGE_KEYBOARD_HEIGHT_VP, kbVp);
      });

      const systemDark: boolean = AppStorage.get<boolean>(APP_STORAGE_SYSTEM_DARK) ?? false;
      this.syncSystemBarStyle(EntryAbility.resolveEffectiveDark(systemDark));
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'EntryAbility', 'setupImmersiveWindow failed: ' + JSON.stringify(err));
    }
  }

  private syncSystemBarStyle(isDark: boolean): void {
    EntryAbility.syncSystemBarForDarkMode(isDark);
  }
}
