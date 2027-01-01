// @contract
// Owned state:    single ArkWeb controller leases, exclusive flow count, modal state
// Inputs/Events:  show/hide/navigate/evaluate/setCookies
// Forbidden:      allowing background fetchBinaryOnce during active /challenge
// Log tag:        [harmony.webview_host]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { deviceInfo } from '@kit.BasicServicesKit';
import { webview } from '@kit.ArkWeb';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { SessionStore } from '../storage/SessionStore';
import { LindoCoreBridge, LindoCoreSyncDispatcher } from './LindoCoreBridge';
import { LindoDiscourseClient } from './LindoDiscourseClient';
import { WebBridgeContract } from './WebBridgeContract';

export const APP_STORAGE_BRIDGE_MODAL_VISIBLE: string = 'lindoBridgeModalVisible';
export const APP_STORAGE_BRIDGE_MODAL_LOGIN: string = 'lindoBridgeModalLogin';
export const APP_STORAGE_BRIDGE_MASK_VISIBLE: string = 'lindoBridgeMaskVisible';
export const APP_STORAGE_BRIDGE_MASK_MESSAGE: string = 'lindoBridgeMaskMessage';
export const APP_STORAGE_BRIDGE_MASK_DARK: string = 'lindoBridgeMaskDark';
export const APP_STORAGE_BRIDGE_RESCUE_VISIBLE: string = 'lindoBridgeRescueVisible';
export const APP_STORAGE_BRIDGE_RESCUE_MODE: string = 'lindoBridgeRescueMode';
export const APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED: string = 'lindoBridgeRescueVpnYielded';
export const APP_STORAGE_BRIDGE_RESCUE_LABEL: string = 'lindoBridgeRescueLabel';
export const APP_STORAGE_BRIDGE_RESCUE_REASON: string = 'lindoBridgeRescueReason';
export const APP_STORAGE_BRIDGE_MODAL_URL: string = 'lindoBridgeModalUrl';
export const APP_STORAGE_BRIDGE_MODAL_LOADING: string = 'lindoBridgeModalLoading';
export const APP_STORAGE_BRIDGE_VERIFY_PILL: string = 'lindoBridgeVerifyPillVisible';

interface CookieEntryPayload {
  name: string;
  value: string;
  domain: string;
  path: string;
  hostOnly: boolean;
}

interface PreStartMainFrameHttpError {
  url: string;
  status: number;
  isCfChallenge: boolean;
  origin404: boolean;
  atMs: number;
}

export interface CoreVerifiedEventMeta {
  refreshBlocked: boolean;
  silent: boolean;
  autoReplaying: boolean;
}

export interface HarmonyCorePushHandlers {
  onCfAttentionChanged?: (needed: boolean) => void;
  onReadingSyncVerifyChanged?: (needed: boolean) => void;
  onMessageBusRecovered?: () => void;
  onCoreVerified?: (meta: CoreVerifiedEventMeta) => void;
  onOriginWithoutChallenge?: () => void;
  onAuthNotice?: (message: string) => void;
  onSessionExpired?: (expiredUsername: string, eventSessionGen: number) => void;
  onSessionLoginHint?: (username: string, needed: boolean) => void;
}

/**
 * Unified HarmonyOS NEXT single-WebView `LindoWebViewHost` implementing the canonical 12-verb
 * WebView host protocol consumed by Rust `BridgeEngine` (`LindoHttpTransport`) via `LindoCoreBridge`.
 *
 * Single-WebView expand/collapse model (zero dual-WebView split-brain):
 * - ONE persistent ArkWeb (`HiddenApiWebHost`) stays continuously mounted in `Index.ets`'s root Stack.
 * - When hidden, its container sits at `1x1 opacity(0.01) HitTestMode.None zIndex(0)`.
 * - When Rust `BridgeEngine` emits `"show"`, `APP_STORAGE_BRIDGE_MODAL_VISIBLE` flips to `true`,
 *   expanding that EXACT same mounted `Web` to full screen (`zIndex(999)`) with native header,
 *   rescue button, and verification mask overlay — zero WebView teardown, zero Turnstile reload.
 * - Persistence is 100% host-managed & HUKS-encrypted: Rust never writes plaintext `state.json`;
 *   it pushes `lindo://persist-session-cookies`, which this host saves via `SessionStore`.
 */
export class HarmonyLindoWebViewHost {
  private static instance: HarmonyLindoWebViewHost | null = null;

  static shared(): HarmonyLindoWebViewHost {
    if (HarmonyLindoWebViewHost.instance === null) {
      HarmonyLindoWebViewHost.instance = new HarmonyLindoWebViewHost();
    }
    return HarmonyLindoWebViewHost.instance;
  }

  private controller: webview.WebviewController | null = null;
  private coreStarted: boolean = false;
  private registered: boolean = false;
  private startFailed: boolean = false;
  private unregisteredExplicitly: boolean = false;
  private controllerDetached: boolean = false;
  private cancelled: boolean = false;
  private loading: boolean = false;
  private currentUrl: string = '';
  private processTerminated: boolean = false;
  private origin404: boolean = false;
  private interactiveRequired: boolean = false;
  private mainFrameStatus: number = 0;
  private mainFrameChallenge: boolean = false;
  private mainFrameChallengeSinceMs: number = 0;
  private mainFrameChallengeCount: number = 0;
  private docChallengeCounted: boolean = false;
  private awaitingInitialPageBegin: boolean = false;
  private currentPageHasHttpError: boolean = false;
  private pendingPreStartHttpError: PreStartMainFrameHttpError | null = null;
  private observedMainFrameChallenge: boolean = false;
  private originCommitted: boolean = false;
  private maskVisible: boolean = false;
  private maskMessage: string = '';
  private maskDark: boolean = true;
  private rescueBtnVisible: boolean = false;
  private rescueVpnYielded: boolean = false;
  private rescueTextGuidance: boolean = false;
  private modalVisible: boolean = false;
  private modalLoginMode: boolean = false;
  private modalUrl: string = '';
  private lastError: string = '';
  private bridgeUa: string = '';
  private lastKnownCfValue: string = '';
  private lastKnownCfUpdatedAtMs: number = 0;
  private pendingEvalTimers: Map<number, number> = new Map();
  private lifecycleEpoch: number = 0;
  private lifecycleChain: Promise<void> = Promise.resolve();
  private controllerWaiters: Array<() => void> = [];
  private exclusiveFlowCount: number = 0;
  private coreExclusiveNavActive: boolean = false;
  private lastNotifiedExclusiveActive: boolean = false;
  private exclusiveStateListener: ((active: boolean) => void) | null = null;
  private originCommittedListener: ((url: string) => void) | null = null;
  private isSigningInCheck: (() => boolean) | null = null;
  private getSessionGenCheck: (() => number) | null = null;
  private getCsrfOwnerTagCheck: (() => string) | null = null;
  private onVerifiedClearancePersisted: ((cfValue: string, updatedAtMs: number) => void) | null = null;
  private onPersistVerifiedSessionCookies:
    ((rawCookies: string, expectedGen: number, expectedOwner: string, refreshSavedUsername: string) => Promise<boolean>) | null = null;
  private onOpenBrowser: ((url: string) => void) | null = null;
  private pushHandlers: HarmonyCorePushHandlers | null = null;

  private initAppStorageKeys(): void {
    try {
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_MODAL_VISIBLE, false);
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_MODAL_LOGIN, false);
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
      AppStorage.setOrCreate<string>(APP_STORAGE_BRIDGE_MASK_MESSAGE, '');
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_MASK_DARK, true);
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
      AppStorage.setOrCreate<string>(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, false);
      AppStorage.setOrCreate<string>(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
      AppStorage.setOrCreate<string>(APP_STORAGE_BRIDGE_RESCUE_REASON, 'widget_blocked');
      AppStorage.setOrCreate<string>(APP_STORAGE_BRIDGE_MODAL_URL, '');
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
      AppStorage.setOrCreate<boolean>(APP_STORAGE_BRIDGE_VERIFY_PILL, false);
    } catch (_err) {
      // ignore in headless Node tests where AppStorage is absent
    }
  }

  private setStorageBool(key: string, val: boolean): void {
    try {
      AppStorage.setOrCreate<boolean>(key, val);
    } catch (_err) {
      // ignore in headless tests
    }
  }

  private setStorageStr(key: string, val: string): void {
    try {
      AppStorage.setOrCreate<string>(key, val);
    } catch (_err) {
      // ignore in headless tests
    }
  }

  isRegistered(): boolean {
    return this.registered;
  }

  isAsyncBridgeReady(): boolean {
    return this.registered && this.controller !== null;
  }

  async awaitAsyncBridgeReady(maxWaitMs: number = 1500): Promise<boolean> {
    if (this.isAsyncBridgeReady()) {
      return true;
    }
    // Fail in 0ms if native core failed to initialize, host was explicitly unregistered,
    // or ArkWeb controller was detached during teardown.
    if (this.startFailed || this.unregisteredExplicitly || this.controllerDetached) {
      return false;
    }
    const startEpoch: number = this.lifecycleEpoch;
    return await new Promise<boolean>((resolve) => {
      let settled: boolean = false;
      const done = (ok: boolean): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        const idx: number = this.controllerWaiters.indexOf(onWake);
        if (idx >= 0) {
          this.controllerWaiters.splice(idx, 1);
        }
        resolve(ok);
      };
      const onWake = (): void => {
        if (this.isAsyncBridgeReady()) {
          done(true);
        } else if (this.startFailed || this.unregisteredExplicitly || this.controllerDetached ||
          startEpoch !== this.lifecycleEpoch) {
          done(false);
        }
      };
      const timer: number = setTimeout(() => {
        done(this.isAsyncBridgeReady());
      }, maxWaitMs);
      this.controllerWaiters.push(onWake);
    });
  }

  isBridgeModalVisible(): boolean {
    return this.modalVisible;
  }

  isInteractiveRequired(): boolean {
    return this.interactiveRequired;
  }

  isMainFrameChallenged(): boolean {
    return this.mainFrameChallenge;
  }

  isOrigin404OrError(): boolean {
    return this.origin404 || this.mainFrameStatus >= 400;
  }

  isCoreExclusiveActive(): boolean {
    return this.exclusiveFlowCount > 0 || this.coreExclusiveNavActive || this.modalVisible;
  }

  hasActiveNavigationOrEval(ignoreLoading: boolean = false): boolean {
    const activeChallenge: boolean = this.mainFrameChallenge &&
      (this.modalVisible ||
        (this.mainFrameChallengeSinceMs > 0 && (Date.now() - this.mainFrameChallengeSinceMs) < 16_000));
    return this.isCoreExclusiveActive() || (!ignoreLoading && this.loading) || activeChallenge || this.pendingEvalTimers.size > 0;
  }

  resetBrowserChallengeState(): void {
    this.mainFrameChallenge = false;
    this.mainFrameChallengeSinceMs = 0;
    this.mainFrameChallengeCount = 0;
    this.observedMainFrameChallenge = false;
    this.origin404 = false;
    this.interactiveRequired = false;
    if (!this.modalVisible) {
      this.coreExclusiveNavActive = false;
    }
    this.notifyExclusiveStateChanged();
  }

  /**
   * M4: Safe wrapper around `WebCookieManager.configCookieSync`.
   * The 4-argument overload (`includeHttpOnly`) was introduced in API 14 (`5.0.2`);
   * on HarmonyOS 5.0.0/5.0.1 (API 12–13) it throws BusinessError 401.
   */
  static safeConfigCookieSync(
    origin: string,
    spec: string,
    incognito: boolean = false,
    includeHttpOnly: boolean = true
  ): void {
    try {
      if (deviceInfo.sdkApiVersion >= 14) {
        webview.WebCookieManager.configCookieSync(origin, spec, incognito, includeHttpOnly);
        return;
      }
    } catch (_e4) {
      // fall through to API 12–13 3-arg overload
    }
    try {
      webview.WebCookieManager.configCookieSync(origin, spec, incognito);
    } catch (_e3) {
      try {
        webview.WebCookieManager.configCookieSync(origin, spec);
      } catch (_e2) {
        // ignore unsupported or invalid cookie spec on older API levels
      }
    }
  }

  bindBridgeIntegrationHooks(
    originCommittedListener: ((url: string) => void) | null,
    isSigningInCheck: (() => boolean) | null,
    getSessionGenCheck: (() => number) | null = null,
    getCsrfOwnerTagCheck: (() => string) | null = null,
    onVerifiedClearancePersisted: ((cfValue: string, updatedAtMs: number) => void) | null = null,
    onPersistVerifiedSessionCookies:
      ((rawCookies: string, expectedGen: number, expectedOwner: string, refreshSavedUsername: string) => Promise<boolean>) | null = null
  ): void {
    this.originCommittedListener = originCommittedListener;
    this.isSigningInCheck = isSigningInCheck;
    this.getSessionGenCheck = getSessionGenCheck;
    this.getCsrfOwnerTagCheck = getCsrfOwnerTagCheck;
    this.onVerifiedClearancePersisted = onVerifiedClearancePersisted;
    this.onPersistVerifiedSessionCookies = onPersistVerifiedSessionCookies;
  }

  static isLiveReloadableLinuxDoUrl(rawUrl: string): boolean {
    const trimmed: string = rawUrl.trim();
    if (!HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(trimmed)) {
      return false;
    }
    const cleanBase: string = trimmed.split('#')[0].split('?')[0].replace(/\/+$/, '').toLowerCase();
    return !cleanBase.endsWith('/__lindo_bridge__') &&
      !cleanBase.includes('/session/otp/');
  }

  getReloadTargetUrl(loginFallback: boolean = this.modalLoginMode): string {
    if (HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(this.modalUrl)) {
      return this.modalUrl;
    }
    return loginFallback ? 'https://linux.do/login' : 'https://linux.do/challenge';
  }

  recoverModalAfterRendererExit(): boolean {
    const hasSilentSiteWindow: boolean =
      this.isCoreExclusiveActive() || HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(this.currentUrl);
    if ((!this.modalVisible && !hasSilentSiteWindow) || this.controller === null) {
      return false;
    }
    // In silent (non-modal) windows, use ONLY `currentUrl` (never fall back to a stale
    // `modalUrl` from an earlier closed modal); `isLiveReloadableLinuxDoUrl` excludes `/session/otp/`.
    const target: string = this.modalVisible
      ? (HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(this.modalUrl)
        ? this.modalUrl
        : (HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(this.currentUrl)
          ? this.currentUrl
          : this.getReloadTargetUrl(this.modalLoginMode)))
      : (HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(this.currentUrl)
        ? this.currentUrl
        : (this.modalLoginMode ? 'https://linux.do/login' : 'https://linux.do/challenge'));
    this.loading = true;
    this.lastError = '';
    this.maskVisible = false;
    this.currentUrl = target;
    if (this.modalVisible) {
      this.modalUrl = target;
    }
    this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, target);
    this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, true);
    try {
      this.controller.loadUrl(target);
      return true;
    } catch (_err) {
      this.loading = false;
      this.lastError = 'render_exited';
      this.coreExclusiveNavActive = false;
      this.notifyExclusiveStateChanged();
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
      return false;
    }
  }

  private wakeControllerWaiters(): void {
    if (this.controllerWaiters.length === 0) {
      return;
    }
    const waiters: Array<() => void> = this.controllerWaiters.splice(0, this.controllerWaiters.length);
    for (let i = 0; i < waiters.length; i++) {
      waiters[i]();
    }
  }

  private async awaitControllerReady(maxWaitMs: number = 1500, expectedEpoch: number = this.lifecycleEpoch): Promise<boolean> {
    if (this.controller !== null) {
      return expectedEpoch === this.lifecycleEpoch && this.registered;
    }
    if (expectedEpoch !== this.lifecycleEpoch || !this.registered) {
      return false;
    }
    return await new Promise<boolean>((resolve) => {
      let settled: boolean = false;
      const done = (ok: boolean): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        const idx: number = this.controllerWaiters.indexOf(onWake);
        if (idx >= 0) {
          this.controllerWaiters.splice(idx, 1);
        }
        resolve(ok);
      };
      const onWake = (): void => {
        if (expectedEpoch !== this.lifecycleEpoch || !this.registered) {
          done(false);
        } else if (this.controller !== null) {
          done(true);
        }
      };
      const timer: number = setTimeout(() => {
        done(this.controller !== null && expectedEpoch === this.lifecycleEpoch && this.registered);
      }, maxWaitMs);
      this.controllerWaiters.push(onWake);
    });
  }

  bindExclusiveStateListener(listener: ((active: boolean) => void) | null): void {
    this.exclusiveStateListener = listener;
    const active: boolean = this.isCoreExclusiveActive();
    this.lastNotifiedExclusiveActive = active;
    if (listener !== null) {
      listener(active);
    }
  }

  private notifyExclusiveStateChanged(): void {
    const active: boolean = this.isCoreExclusiveActive();
    if (active === this.lastNotifiedExclusiveActive) {
      return;
    }
    this.lastNotifiedExclusiveActive = active;
    if (this.exclusiveStateListener !== null) {
      this.exclusiveStateListener(active);
    }
  }

  beginCoreExclusiveFlow(): void {
    this.exclusiveFlowCount += 1;
    this.notifyExclusiveStateChanged();
  }

  endCoreExclusiveFlow(): void {
    if (this.exclusiveFlowCount > 0) {
      this.exclusiveFlowCount -= 1;
    }
    if (this.exclusiveFlowCount === 0 && !this.modalVisible) {
      // C4: Always release leaked `coreExclusiveNavActive` when the outer verify/login flow ends
      // so ArkWebApiBridge never stays deadlocked in `isVerifying() == true` after close-time salvage fails.
      this.coreExclusiveNavActive = false;
    }
    this.notifyExclusiveStateChanged();
    if (this.exclusiveFlowCount === 0 &&
      !this.modalVisible &&
      !this.origin404 &&
      this.mainFrameStatus < 400 &&
      this.originCommitted &&
      this.currentUrl.length > 0 &&
      !HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(this.currentUrl) &&
      this.originCommittedListener !== null) {
      this.originCommittedListener(this.currentUrl);
    }
  }

  static isChallengeOrAuthPathUrl(rawUrl: string): boolean {
    const trimmed: string = rawUrl.trim();
    return /^https:\/\/(?:www\.)?linux\.do\/(?:challenge|login|session\/otp)(?:\/|\?|#|$)/i.test(trimmed);
  }

  static shouldRunBridgeDocumentJsProbes(rawUrl: string, mainFrameChallenge: boolean): boolean {
    if (mainFrameChallenge) {
      return false;
    }
    if (HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(rawUrl)) {
      return false;
    }
    return true;
  }

  private updateAsyncCoreReady(): void {
    LindoDiscourseClient.markAsyncCoreReady(this.registered && this.controller !== null);
  }

  private failAllPendingEvals(reason: string): void {
    if (this.pendingEvalTimers.size === 0) {
      return;
    }
    const errObj: Record<string, Object> = {};
    errObj['error'] = reason;
    const errPayload: string = JSON.stringify(errObj);
    const reqIds: number[] = Array.from(this.pendingEvalTimers.keys());
    for (let i = 0; i < reqIds.length; i++) {
      const reqId: number = reqIds[i];
      const timerId: number | undefined = this.pendingEvalTimers.get(reqId);
      this.pendingEvalTimers.delete(reqId);
      if (timerId !== undefined && timerId >= 0) {
        clearTimeout(timerId);
      }
      LindoCoreBridge.completeCoreWebViewCommand(reqId, false, errPayload);
    }
  }

  resolveCoreEval(reqIdStr: string, resultJson: string): void {
    const reqId: number = Number(reqIdStr);
    if (!Number.isFinite(reqId) || reqId <= 0) {
      return;
    }
    const timerId: number | undefined = this.pendingEvalTimers.get(reqId);
    if (timerId === undefined) {
      return;
    }
    this.pendingEvalTimers.delete(reqId);
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
    const out: string = resultJson && resultJson.trim().length > 0 ? resultJson : 'null';
    LindoCoreBridge.completeCoreWebViewCommand(reqId, true, out);
  }

  rejectCoreEval(reqIdStr: string, errorMsg: string): void {
    const reqId: number = Number(reqIdStr);
    if (!Number.isFinite(reqId) || reqId <= 0) {
      return;
    }
    const timerId: number | undefined = this.pendingEvalTimers.get(reqId);
    if (timerId === undefined) {
      return;
    }
    this.pendingEvalTimers.delete(reqId);
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
    const msg: string = errorMsg && errorMsg.trim().length > 0 ? errorMsg : 'ArkWeb JS evaluation failed';
    const errObj: Record<string, Object> = {};
    errObj['error'] = msg;
    LindoCoreBridge.completeCoreWebViewCommand(reqId, false, JSON.stringify(errObj));
  }

  attachController(controller: webview.WebviewController, userAgent: string = ''): void {
    this.controller = controller;
    this.controllerDetached = false;
    if (userAgent.trim().length > 0) {
      this.bridgeUa = userAgent.trim();
    }
    this.wakeControllerWaiters();
    this.updateAsyncCoreReady();
  }

  detachController(controller: webview.WebviewController): void {
    if (this.controller === controller) {
      this.controller = null;
      this.controllerDetached = true;
      this.loading = false;
      this.originCommitted = false;
      this.wakeControllerWaiters();
      this.failAllPendingEvals('ArkWeb controller detached');
      this.updateAsyncCoreReady();
    }
  }

  bindOpenBrowserHandler(handler: ((url: string) => void) | null): void {
    this.onOpenBrowser = handler;
  }

  bindPushEventHandlers(handlers: HarmonyCorePushHandlers | null): void {
    this.pushHandlers = handlers;
  }

  unbindModalHandlers(): void {
    this.onOpenBrowser = null;
    this.pushHandlers = null;
  }

  syncHostSessionAuth(
    isLoggedIn: boolean,
    username: string,
    userId: number,
    sessionGeneration: number,
    rawCookiesOverride?: string,
    deferBrowserTSweep: boolean = false
  ): void {
    if (!this.coreStarted || !LindoCoreSyncDispatcher.hasInvoker()) {
      return;
    }
    let rawCookies: string = rawCookiesOverride !== undefined ? rawCookiesOverride : '';
    if (rawCookiesOverride === undefined && isLoggedIn) {
      try {
        rawCookies = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
      } catch (_err) {
        rawCookies = '';
      }
    }
    const payload: Record<string, Object> = {};
    payload['scope'] = LindoDiscourseClient.SCOPE;
    payload['isLoggedIn'] = isLoggedIn;
    payload['sessionGeneration'] = sessionGeneration;
    if (deferBrowserTSweep) {
      payload['deferBrowserTSweep'] = true;
    }
    // M7: Omit `rawCookies` on logout/guest when empty so Rust preserves `cf_clearance` across logout.
    if (isLoggedIn || rawCookies.trim().length > 0) {
      payload['rawCookies'] = rawCookies;
    }
    const cfVal: string = HarmonyLindoWebViewHost.extractCookieValue(rawCookies, 'cf_clearance');
    if (cfVal.length > 0) {
      if (cfVal !== this.lastKnownCfValue || this.lastKnownCfUpdatedAtMs <= 0) {
        this.lastKnownCfValue = cfVal;
        this.lastKnownCfUpdatedAtMs = Date.now();
      }
      payload['cfClearanceUpdatedAtMs'] = this.lastKnownCfUpdatedAtMs;
    }
    const cleanUser: string = username.trim();
    if (isLoggedIn && cleanUser.length > 0 && cleanUser !== 'linuxdo_user') {
      payload['username'] = cleanUser;
    }
    if (isLoggedIn && userId > 0) {
      payload['userId'] = userId;
    }
    // Synchronous call preserves strict ordering across rapid account switches and never uses invalid callId=0.
    LindoCoreBridge.callSync('ug_sync_host_session_auth', JSON.stringify(payload));
  }

  private syncInitialPersistedSession(): void {
    try {
      const rawCookies: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
      const hasAuthCookie: boolean = /(?:^|;\s*)_t=[^;\s]+/.test(rawCookies);
      const hasCfCookie: boolean = HarmonyLindoWebViewHost.extractCookieValue(rawCookies, 'cf_clearance').length > 0;
      const lastUser: string = SessionStore.loadLastUsername().trim();
      // D1: Preserve the host's current monotonic sessionGeneration instead of resetting to 0 on re-register.
      const initGen: number = this.getSessionGenCheck !== null ? Math.max(0, this.getSessionGenCheck()) : 0;
      if (hasAuthCookie) {
        this.syncHostSessionAuth(true, lastUser, 0, initGen, rawCookies);
      } else {
        this.syncHostSessionAuth(false, '', 0, initGen, hasCfCookie ? rawCookies : '');
      }
    } catch (_err) {
      // ignore if WebCookieManager not yet initialized
    }
  }

  private static readonly PRE_START_HTTP_ERROR_TTL_MS: number = 1500;

  private static sameNavigationUrl(a: string, b: string): boolean {
    const normA: string = a.trim().split('#')[0].replace(/\/+$/, '');
    const normB: string = b.trim().split('#')[0].replace(/\/+$/, '');
    return normA.length > 0 && normA === normB;
  }

  notePageBegin(url: string, nowMs: number = Date.now()): boolean {
    const clean: string = url.trim();
    this.awaitingInitialPageBegin = false;
    if (clean.length > 0) {
      this.currentUrl = clean;
      if (this.modalVisible) {
        this.modalUrl = clean;
      }
      this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, clean);
    }
    this.loading = true;
    this.lastError = '';
    const pending: PreStartMainFrameHttpError | null = this.pendingPreStartHttpError;
    this.pendingPreStartHttpError = null;
    const ageMs: number = pending !== null ? nowMs - pending.atMs : -1;
    const preservedPreStartError: boolean = pending !== null &&
      ageMs >= 0 &&
      ageMs <= HarmonyLindoWebViewHost.PRE_START_HTTP_ERROR_TTL_MS &&
      HarmonyLindoWebViewHost.sameNavigationUrl(clean, pending.url);
    if (preservedPreStartError && pending !== null) {
      this.currentPageHasHttpError = true;
      this.mainFrameStatus = pending.status;
      this.mainFrameChallenge = pending.isCfChallenge;
      this.mainFrameChallengeSinceMs = pending.isCfChallenge ? nowMs : 0;
      this.origin404 = pending.origin404;
      this.docChallengeCounted = pending.isCfChallenge;
      this.originCommitted = false;
    } else {
      this.currentPageHasHttpError = false;
      this.origin404 = false;
      this.mainFrameStatus = 0;
      this.mainFrameChallenge = false;
      this.mainFrameChallengeSinceMs = 0;
      this.docChallengeCounted = false;
    }
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, true);
    // Fail any in-flight `evaluate` commands from the previous V8 document immediately so
    // BridgeEngine never stalls 27 seconds waiting on a destroyed context.
    this.failAllPendingEvals('ArkWeb navigated');
    return preservedPreStartError;
  }

  notePageEnd(url: string, isValidOrigin: boolean): void {
    const clean: string = url.trim();
    if (clean.length > 0) {
      this.currentUrl = clean;
      if (this.modalVisible) {
        this.modalUrl = clean;
      }
      this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, clean);
    }
    this.loading = false;
    this.processTerminated = false;
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
    if (isValidOrigin && !this.mainFrameChallenge && (this.origin404 || this.mainFrameStatus < 400)) {
      this.originCommitted = true;
    }
    if (clean === WebBridgeContract.BRIDGE_BOOTSTRAP_URL || clean === 'about:blank') {
      this.coreExclusiveNavActive = false;
      this.notifyExclusiveStateChanged();
    }
  }

  noteNavigationError(url: string, errorMessage: string): void {
    const clean: string = url.trim();
    if (clean.length > 0) {
      this.currentUrl = clean;
    }
    this.loading = false;
    this.originCommitted = false;
    this.lastError = errorMessage;
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
    if (!this.modalVisible && this.coreExclusiveNavActive) {
      this.coreExclusiveNavActive = false;
      this.notifyExclusiveStateChanged();
    }
  }

  noteRenderExited(willAutoRecover: boolean = true): void {
    this.processTerminated = true;
    this.originCommitted = false;
    this.mainFrameChallenge = false;
    this.mainFrameChallengeSinceMs = 0;
    this.failAllPendingEvals('ArkWeb render process exited');
    if (willAutoRecover) {
      // Keep `loading = true` and suppress `lastError` while `ArkWebApiBridge.onRendererExit`
      // auto-reloads ArkWeb (both visible modal AND silent pre-modal verify/login windows).
      this.loading = true;
      this.lastError = '';
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, true);
      return;
    }
    this.loading = false;
    this.lastError = 'render_exited';
    this.coreExclusiveNavActive = false;
    this.notifyExclusiveStateChanged();
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
  }

  noteModalChallengeDetected(interactive: boolean): void {
    this.observedMainFrameChallenge = true;
    this.mainFrameChallenge = true;
    this.mainFrameChallengeSinceMs = Date.now();
    if (!this.docChallengeCounted) {
      this.docChallengeCounted = true;
      this.mainFrameChallengeCount += 1;
    }
    this.origin404 = false;
    this.originCommitted = false;
    // Major 6: Never re-lock `coreExclusiveNavActive` from a late background refresh after
    // `parkHiddenFrame` has already released the lease (`!modalVisible && exclusiveFlowCount === 0 && !loading`).
    if (this.modalVisible || this.exclusiveFlowCount > 0 || this.loading) {
      this.coreExclusiveNavActive = true;
    }
    if (interactive) {
      this.interactiveRequired = true;
    }
    // C1: Never keep the full-screen settle mask covering a live Cloudflare challenge or Turnstile checkbox.
    this.maskVisible = false;
    this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
    this.notifyExclusiveStateChanged();
  }

  noteOriginProbeClean(url: string): void {
    const cleanUrl: string = url.trim();
    if (cleanUrl.length > 0) {
      this.currentUrl = cleanUrl;
      if (this.modalVisible && HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(cleanUrl)) {
        this.modalUrl = cleanUrl;
      }
      if (HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(cleanUrl)) {
        this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, cleanUrl);
      }
    }
    // C3: NEVER overwrite `/challenge` 404 (or any >= 400 HTTP error status) back to 200 OK;
    // Rust VerifySessionStateMachine relies on `mainFrameStatus == 404 && origin404 == true`
    // to enter HoldMaskAndSettleClearanceInPlace instead of hanging 300s!
    if (this.origin404 || this.mainFrameStatus >= 400) {
      this.loading = false;
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
      return;
    }
    this.mainFrameStatus = 200;
    this.mainFrameChallenge = false;
    this.mainFrameChallengeSinceMs = 0;
    this.interactiveRequired = false;
    this.origin404 = false;
    this.originCommitted = true;
    this.loading = false;
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
    if (this.modalVisible && !this.modalLoginMode) {
      this.maskVisible = true;
      this.maskMessage = '正在确认验证结果…';
      this.setStorageStr(APP_STORAGE_BRIDGE_MASK_MESSAGE, this.maskMessage);
      this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, true);
    }
    // C2 / C4: Release exclusive navigation lease when clean non-challenge origin settles outside modal
    // and mark ArkWebApiBridge origin committed immediately (eliminates 6-9s post-verify image stall).
    if (!this.modalVisible && !HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(cleanUrl)) {
      if (this.coreExclusiveNavActive) {
        this.coreExclusiveNavActive = false;
        this.notifyExclusiveStateChanged();
      }
      if (this.originCommittedListener !== null) {
        this.originCommittedListener(cleanUrl);
      }
    }
  }

  dismissRescueBanner(): void {
    this.rescueBtnVisible = false;
    this.rescueVpnYielded = false;
    this.rescueTextGuidance = false;
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
    this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, false);
    this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
  }

  noteModalDismissedByUser(): void {
    this.lifecycleEpoch += 1;
    this.wakeControllerWaiters();
    this.cancelled = true;
    this.modalVisible = false;
    this.modalLoginMode = false;
    this.modalUrl = '';
    this.maskVisible = false;
    this.rescueBtnVisible = false;
    this.rescueVpnYielded = false;
    this.interactiveRequired = false;
    this.mainFrameChallenge = false;
    this.mainFrameChallengeSinceMs = 0;
    this.observedMainFrameChallenge = false;
    this.mainFrameChallengeCount = 0;
    this.docChallengeCounted = false;
    this.awaitingInitialPageBegin = false;
    this.currentPageHasHttpError = false;
    this.pendingPreStartHttpError = null;
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOGIN, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
    this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, false);
    this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
    this.coreExclusiveNavActive = false;
    this.notifyExclusiveStateChanged();
  }

  noteModalVerifyPassed(): void {
    this.lifecycleEpoch += 1;
    this.wakeControllerWaiters();
    this.cancelled = false;
    this.modalVisible = false;
    this.modalLoginMode = false;
    this.modalUrl = '';
    this.maskVisible = false;
    this.rescueBtnVisible = false;
    this.rescueVpnYielded = false;
    this.interactiveRequired = false;
    this.mainFrameChallenge = false;
    this.mainFrameChallengeSinceMs = 0;
    this.observedMainFrameChallenge = false;
    this.mainFrameChallengeCount = 0;
    this.docChallengeCounted = false;
    this.awaitingInitialPageBegin = false;
    this.currentPageHasHttpError = false;
    this.pendingPreStartHttpError = null;
    this.origin404 = false;
    this.coreExclusiveNavActive = false;
    this.notifyExclusiveStateChanged();
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOGIN, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
    this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, false);
    this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
  }

  noteMainFrameNavigation(
    url: string,
    httpStatus: number,
    isCfChallenge: boolean,
    nowMs: number = Date.now()
  ): void {
    const cleanUrl: string = url.trim();
    const isPreStart: boolean = httpStatus >= 400 && (
      this.awaitingInitialPageBegin ||
      !this.loading ||
      this.currentPageHasHttpError ||
      (cleanUrl.length > 0 && this.currentUrl.length > 0 &&
        !HarmonyLindoWebViewHost.sameNavigationUrl(cleanUrl, this.currentUrl))
    );
    if (cleanUrl.length > 0) {
      this.currentUrl = cleanUrl;
      if (this.modalVisible && HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(cleanUrl)) {
        this.modalUrl = cleanUrl;
      }
      if (HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(cleanUrl)) {
        this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, cleanUrl);
      }
    }
    this.mainFrameStatus = httpStatus;
    this.mainFrameChallenge = isCfChallenge;
    this.mainFrameChallengeSinceMs = isCfChallenge ? nowMs : 0;
    if (isCfChallenge) {
      this.observedMainFrameChallenge = true;
      if (isPreStart || !this.docChallengeCounted) {
        this.docChallengeCounted = true;
        this.mainFrameChallengeCount += 1;
      }
      this.origin404 = false;
      this.originCommitted = false;
      this.maskVisible = false;
      this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
    } else {
      const cleanBase: string = this.currentUrl.toLowerCase().split('#')[0].split('?')[0];
      const isChallengeRoute: boolean =
        cleanBase === 'https://linux.do/challenge' || cleanBase === 'https://linux.do/challenge/';
      this.origin404 = httpStatus === 404 && isChallengeRoute;
      if (this.origin404) {
        this.interactiveRequired = false;
        this.originCommitted = true;
        if (this.modalVisible && !this.modalLoginMode) {
          this.maskVisible = true;
          this.maskMessage = '正在确认验证结果…';
          this.setStorageStr(APP_STORAGE_BRIDGE_MASK_MESSAGE, this.maskMessage);
          this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, true);
        }
      }
      if (httpStatus >= 200 && httpStatus < 400) {
        this.originCommitted = true;
      }
    }
    if (httpStatus >= 400) {
      if (isPreStart) {
        this.pendingPreStartHttpError = {
          url: cleanUrl,
          status: httpStatus,
          isCfChallenge,
          origin404: this.origin404,
          atMs: nowMs
        };
        this.currentPageHasHttpError = false;
      } else {
        this.pendingPreStartHttpError = null;
        this.currentPageHasHttpError = true;
      }
    } else {
      this.pendingPreStartHttpError = null;
      this.currentPageHasHttpError = false;
    }
  }

  isMainFrameChallengeActive(): boolean {
    return this.mainFrameChallenge;
  }

  private handleCorePushEvent(eventName: string, payloadJson: string): void {
    if (eventName === 'lindo://persist-session-cookies') {
      if (this.isSigningInCheck !== null && this.isSigningInCheck()) {
        return;
      }
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      const rawCookies: string = readStr(rec, 'rawCookies', '').trim();
      const isLoggedIn: boolean = readBool(rec, 'isLoggedIn', false);
      const hasCfClearance: boolean = readBool(rec, 'hasCfClearance', false);
      const verifiedWithoutRotation: boolean = readBool(rec, 'verifiedWithoutRotation', false);
      const verifiedClearance: boolean = readBool(rec, 'verifiedClearance', false) || verifiedWithoutRotation;
      const cfUpdatedAtMs: number = readNum(rec, 'cfClearanceUpdatedAtMs', 0);
      const username: string = readStr(rec, 'username', '').trim();
      const hasAuthToken: boolean = /(?:^|;\s*)_t=[^;\s]+/.test(rawCookies);

      // B4: Strictly fail-closed session generation & account owner verification so stale or
      // detached pushes NEVER resurrect a dead `_t` or poison another account's HUKS slot.
      const currentGen: number = this.getSessionGenCheck !== null ? this.getSessionGenCheck() : -1;
      const hasEventGen: boolean = rec !== null && typeof rec['sessionGeneration'] === 'number';
      const eventGen: number = readNum(rec, 'sessionGeneration', -1);
      const genMatches: boolean = this.registered && currentGen >= 0 && hasEventGen && eventGen === currentGen;
      const activeOwner: string = this.getCsrfOwnerTagCheck !== null ? this.getCsrfOwnerTagCheck().trim() : '';
      const ownerMatches: boolean =
        activeOwner.length > 0 &&
        activeOwner !== 'guest' &&
        username.length > 0 &&
        username.toLowerCase() === activeOwner.toLowerCase();

      // B3/M1 (Round 13): Rehabilitate `cf_clearance` and flush SQLite ONLY on authoritative
      // verified clearance events that pass strict fail-closed `genMatches` (no unbound-hook bypass)
      // and have a live `onVerifiedClearancePersisted` handler bound.
      if (verifiedClearance && (hasCfClearance || verifiedWithoutRotation) && genMatches) {
        const cfVal: string = HarmonyLindoWebViewHost.extractCookieValue(rawCookies, 'cf_clearance');
        if (cfVal.length > 0) {
          this.lastKnownCfValue = cfVal;
          this.lastKnownCfUpdatedAtMs = cfUpdatedAtMs > 0 ? cfUpdatedAtMs : Date.now();
          if (this.onVerifiedClearancePersisted !== null) {
            this.onVerifiedClearancePersisted(cfVal, cfUpdatedAtMs);
            this.saveCookieAsyncBounded().catch(() => {
              // ignore transient SQLite cookie flush error
            });
          }
        }
      }

      if (rawCookies.length > 0 && isLoggedIn && hasAuthToken && genMatches && ownerMatches &&
        this.onPersistVerifiedSessionCookies !== null) {
        // Route through ArkWebApiBridge's serialized `persistCookieChain` with execution-time
        // gen/owner re-validation so late push events never bypass the chain and overwrite HUKS.
        this.onPersistVerifiedSessionCookies(rawCookies, eventGen, activeOwner, username).catch(() => {
          // ignore transient HUKS failure
        });
        this.saveCookieAsyncBounded().catch(() => {
          // ignore transient SQLite cookie flush error
        });
      }
      return;
    }
    if (eventName === 'lindo://verify-pill') {
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      this.setStorageBool(APP_STORAGE_BRIDGE_VERIFY_PILL, readBool(rec, 'visible', false));
      return;
    }
    if (eventName === 'lindo://site-window-rescue') {
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      const visible: boolean = readBool(rec, 'visible', false);
      const canForceDirect: boolean = readBool(rec, 'canForceDirect', false);
      const vpnYielded: boolean = readBool(rec, 'vpnYielded', false);
      const rawRecMode: string = readStr(rec, 'recommendedMode', '').trim();
      const recMode: string = rawRecMode.length > 0 ? rawRecMode : (canForceDirect ? 'ech_force_direct' : '');
      const reason: string = readStr(rec, 'reason', 'widget_blocked').trim() || 'widget_blocked';
      const recLabel: string = recMode === 'ech_force_direct'
        ? '切内置直连'
        : (recMode === 'smart_auto'
          ? '切代理优先'
          : (recMode === 'system_default' ? '跟随系统' : ''));
      const showBanner: boolean = visible;
      this.rescueBtnVisible = visible && recMode.length > 0;
      this.rescueVpnYielded = visible && vpnYielded;
      this.rescueTextGuidance = visible && recMode.length === 0;
      this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, showBanner);
      if (showBanner) {
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, recMode);
        this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, vpnYielded);
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, recLabel);
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_REASON, reason);
      } else {
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
        this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, false);
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
      }
      return;
    }
    if (eventName === 'lindo://cf-attention-needed') {
      const needed: boolean = HarmonyLindoWebViewHost.parseBooleanPayload(payloadJson);
      if (!needed) {
        this.setStorageBool(APP_STORAGE_BRIDGE_VERIFY_PILL, false);
      }
      if (this.pushHandlers !== null && this.pushHandlers.onCfAttentionChanged !== undefined) {
        this.pushHandlers.onCfAttentionChanged(needed);
      }
      return;
    }
    if (eventName === 'lindo://reading-sync-verify-needed') {
      const needed: boolean = HarmonyLindoWebViewHost.parseBooleanPayload(payloadJson);
      if (this.pushHandlers !== null && this.pushHandlers.onReadingSyncVerifyChanged !== undefined) {
        this.pushHandlers.onReadingSyncVerifyChanged(needed);
      }
      return;
    }
    if (eventName === 'lindo://message-bus-recovered') {
      if (this.pushHandlers !== null && this.pushHandlers.onMessageBusRecovered !== undefined) {
        this.pushHandlers.onMessageBusRecovered();
      }
      return;
    }
    if (eventName === 'lindo://verified') {
      // Major 1: Release exclusive/challenge state BEFORE firing `onCoreVerified()` so
      // `ArkWebApiBridge.canResumePostImage()` is already true when image recovery runs.
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      const meta: CoreVerifiedEventMeta = {
        refreshBlocked: readBool(rec, 'refreshBlocked', true),
        silent: readBool(rec, 'silent', false),
        autoReplaying: readBool(rec, 'autoReplaying', false),
      };
      this.mainFrameChallenge = false;
      this.mainFrameChallengeSinceMs = 0;
      this.coreExclusiveNavActive = false;
      this.exclusiveFlowCount = 0;
      this.notifyExclusiveStateChanged();
      this.setStorageBool(APP_STORAGE_BRIDGE_VERIFY_PILL, false);
      if (this.pushHandlers !== null && this.pushHandlers.onCoreVerified !== undefined) {
        this.pushHandlers.onCoreVerified(meta);
      }
      return;
    }
    if (eventName === 'lindo://cf-origin-without-challenge') {
      if (this.pushHandlers !== null && this.pushHandlers.onOriginWithoutChallenge !== undefined) {
        this.pushHandlers.onOriginWithoutChallenge();
      }
      return;
    }
    if (eventName === 'lindo://auth-notice') {
      const msg: string = HarmonyLindoWebViewHost.parseStringPayload(payloadJson).trim();
      if (msg.length > 0 && this.pushHandlers !== null && this.pushHandlers.onAuthNotice !== undefined) {
        this.pushHandlers.onAuthNotice(msg);
      }
      return;
    }
    if (eventName === 'lindo://state-updated') {
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      const expired: boolean = readBool(rec, 'expired', false);
      const hasIsAuth: boolean = rec !== null && rec['isAuthorized'] !== undefined;
      const isAuthorized: boolean = readBool(rec, 'isAuthorized', true);
      if ((expired || (hasIsAuth && !isAuthorized)) &&
        this.pushHandlers !== null &&
        this.pushHandlers.onSessionExpired !== undefined) {
        const expiredUsername: string = readStr(rec, 'expiredUsername', '').trim();
        const eventSessionGen: number = Math.floor(readNum(rec, 'sessionGeneration', -1));
        this.pushHandlers.onSessionExpired(expiredUsername, eventSessionGen);
      }
      return;
    }
    if (eventName === 'lindo://session-login-hint') {
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      const username: string = readStr(rec, 'username', '').trim();
      const needed: boolean = readBool(rec, 'needed', false);
      if (this.pushHandlers !== null && this.pushHandlers.onSessionLoginHint !== undefined) {
        this.pushHandlers.onSessionLoginHint(username, needed);
      }
      return;
    }
    if (eventName === 'lindo://diag-event') {
      const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(payloadJson);
      if (rec === null) {
        return;
      }
      const level: string = readStr(rec, 'level', 'INFO').toUpperCase();
      const cat: string = readStr(rec, 'category', 'NETWORK').toUpperCase();
      const tag: string = readStr(rec, 'tag', 'RustCore') || 'RustCore';
      const summary: string = readStr(rec, 'summary', '').trim();
      const msg: string = summary.length > 0 ? summary : readStr(rec, 'message', '').trim();
      const detail: string = readStr(rec, 'detail', '').trim();
      if (msg.length === 0) {
        return;
      }
      const fullMsg: string = detail.length > 0 ? msg + ' | ' + detail : msg;
      const diagCat: string = cat === 'AUTH' ? 'AUTH' : (cat === 'SYSTEM' ? 'SYSTEM' : (cat === 'UI' ? 'UI' : 'NETWORK'));
      if (level === 'ERROR') {
        DiagnosticLogger.error(diagCat, tag, fullMsg);
      } else if (level === 'WARN') {
        DiagnosticLogger.warn(diagCat, tag, fullMsg);
      } else {
        DiagnosticLogger.info(diagCat, tag, fullMsg);
      }
    }
  }

  startAndRegister(appDataDir: string, appVersion: string): boolean {
    this.initAppStorageKeys();
    this.unregisteredExplicitly = false;
    if (!LindoCoreBridge.ensureRegistered()) {
      this.startFailed = true;
      this.wakeControllerWaiters();
      return false;
    }
    // M3: Idempotent guard — avoid tearing down & re-binding N-API TSFNs when already active.
    if (this.coreStarted && this.registered) {
      this.startFailed = false;
      this.wakeControllerWaiters();
      this.updateAsyncCoreReady();
      return true;
    }
    const effectiveDir: string = appDataDir.startsWith('host-encrypted://')
      ? appDataDir
      : 'host-encrypted://' + appDataDir;
    if (!this.coreStarted) {
      const startRc: number = LindoCoreBridge.startCore(
        effectiveDir,
        appVersion,
        (callId: number, eventOrError: string | null, payloadJson: string): void => {
          if (callId > 0) {
            LindoDiscourseClient.handleAsyncCoreEvent(callId, eventOrError, payloadJson);
          } else if (eventOrError !== null && eventOrError.length > 0) {
            this.handleCorePushEvent(eventOrError, payloadJson);
          }
        },
        (url: string): void => {
          if (HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(url) && this.onOpenBrowser !== null) {
            this.onOpenBrowser(url);
          }
        }
      );
      if (startRc < 0) {
        this.startFailed = true;
        this.wakeControllerWaiters();
        DiagnosticLogger.warn('NETWORK', 'HarmonyWebViewHost', 'startCore returned ' + startRc.toString());
        return false;
      }
      this.coreStarted = true;
    }
    const regRc: number = LindoCoreBridge.registerCoreWebViewExecutor(
      (reqId: number, method: string, paramsJson: string, timeoutMs: number): void => {
        this.handleCommand(reqId, method, paramsJson, timeoutMs);
      }
    );
    this.registered = regRc >= 0;
    this.startFailed = !this.registered;
    this.wakeControllerWaiters();
    this.updateAsyncCoreReady();
    if (this.registered) {
      this.syncInitialPersistedSession();
    }
    return this.registered;
  }

  unregister(): void {
    this.unregisteredExplicitly = true;
    this.lifecycleEpoch += 1;
    this.wakeControllerWaiters();
    this.failAllPendingEvals('HarmonyLindoWebViewHost unregistered');
    this.exclusiveFlowCount = 0;
    this.coreExclusiveNavActive = false;
    this.mainFrameChallenge = false;
    this.mainFrameChallengeSinceMs = 0;
    this.modalVisible = false;
    this.modalLoginMode = false;
    this.maskVisible = false;
    this.rescueBtnVisible = false;
    this.notifyExclusiveStateChanged();
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOGIN, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
    this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
    if (this.registered) {
      this.registered = false;
      LindoCoreBridge.registerCoreWebViewExecutor(null);
    }
    this.updateAsyncCoreReady();
    LindoDiscourseClient.rejectAllPending('HarmonyLindoWebViewHost unregistered');
  }

  private handleCommand(reqId: number, method: string, paramsJson: string, timeoutMs: number): void {
    // D3 (B6): Capture `enqueueEpoch` SYNCHRONOUSLY when the command enters the queue so a
    // user dismiss/hide between enqueue and dequeue invalidates a queued `show`/`navigate`.
    const enqueueEpoch: number = this.lifecycleEpoch;
    const run = async (): Promise<void> => {
      try {
        await this.dispatchCommandAsync(reqId, method, paramsJson, timeoutMs, enqueueEpoch);
      } catch (err) {
        const errObj: Record<string, Object> = {};
        errObj['error'] = String(err);
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, JSON.stringify(errObj));
      }
    };
    if (method === 'hide') {
      this.lifecycleEpoch += 1;
      this.wakeControllerWaiters();
    }
    // Serialize modal/nav lifecycle AND cookie-mutating commands so mask/park/read commands
    // never suffer 1.5s HOL blocking while cookie mutations stay ordered with nav/lifecycle.
    const isSerializedLifecycle: boolean =
      method === 'init' || method === 'navigate' || method === 'show' || method === 'hide' ||
      method === 'setCookies' || method === 'clearForumClearance' ||
      method === 'sweepAuthCookies' || method === 'resetAccountBrowser';
    if (isSerializedLifecycle) {
      const next: Promise<void> = this.lifecycleChain.then(run, run);
      this.lifecycleChain = next.catch(() => {
        // keep queue alive
      });
    } else {
      run().catch(() => {
        // already handled inside run()
      });
    }
  }

  private async saveCookieAsyncBounded(timeoutMs: number = 2000): Promise<void> {
    await new Promise<void>((resolve: () => void) => {
      let settled: boolean = false;
      const done = (): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        resolve();
      };
      const timer: number = setTimeout(done, timeoutMs);
      try {
        webview.WebCookieManager.saveCookieAsync().then(done, done);
      } catch (_err) {
        done();
      }
    });
  }

  public async purgeAllForumClearanceCookies(): Promise<void> {
    const origins: string[] = ['https://linux.do', 'https://www.linux.do'];
    const expirySuffix: string = '; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT';
    const specs: string[] = [
      'cf_clearance=; Path=/' + expirySuffix,
      'cf_clearance=; Path=/; Secure; HttpOnly' + expirySuffix,
      'cf_clearance=; Path=/; Secure' + expirySuffix,
      'cf_clearance=; Path=/; Secure; HttpOnly; SameSite=None' + expirySuffix,
      'cf_clearance=; Path=/; Secure; SameSite=None' + expirySuffix,
      'cf_clearance=; Path=/; Secure; HttpOnly; SameSite=None; Partitioned' + expirySuffix,
      'cf_clearance=; Path=/; Secure; SameSite=None; Partitioned' + expirySuffix,
      'cf_clearance=; Domain=.linux.do; Path=/; Secure; HttpOnly' + expirySuffix,
      'cf_clearance=; Domain=.linux.do; Path=/; Secure' + expirySuffix,
      'cf_clearance=; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None' + expirySuffix,
      'cf_clearance=; Domain=.linux.do; Path=/; Secure; SameSite=None' + expirySuffix,
      'cf_clearance=; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None; Partitioned' + expirySuffix,
      'cf_clearance=; Domain=.linux.do; Path=/; Secure; SameSite=None; Partitioned' + expirySuffix,
      'cf_clearance=; Domain=linux.do; Path=/; Secure; HttpOnly' + expirySuffix,
      'cf_clearance=; Domain=linux.do; Path=/; Secure; HttpOnly; SameSite=None' + expirySuffix,
      'cf_clearance=; Domain=linux.do; Path=/; Secure; HttpOnly; SameSite=None; Partitioned' + expirySuffix,
    ];
    let prevCf: string = '';
    for (let round = 0; round < 3; round++) {
      for (let oi = 0; oi < origins.length; oi++) {
        for (let si = 0; si < specs.length; si++) {
          HarmonyLindoWebViewHost.safeConfigCookieSync(origins[oi], specs[si], false, true);
        }
      }
      await this.saveCookieAsyncBounded();
      let afterCf: string = '';
      try {
        const afterHeader: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
        afterCf = HarmonyLindoWebViewHost.extractCookieValue(afterHeader, 'cf_clearance');
      } catch (_err) {
        afterCf = '';
      }
      if (afterCf.length === 0 || (round > 0 && afterCf === prevCf)) {
        break;
      }
      prevCf = afterCf;
    }
  }

  private async dispatchCommandAsync(
    reqId: number,
    method: string,
    paramsJson: string,
    timeoutMs: number,
    startEpoch: number
  ): Promise<void> {
    const params: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(paramsJson);

    if (method === 'init') {
      if (startEpoch !== this.lifecycleEpoch || !this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"Command superseded by hide/unregister"}');
        return;
      }
      const ready: boolean = await this.awaitControllerReady(1500, startEpoch);
      if (!ready) {
        LindoCoreBridge.completeCoreWebViewCommand(
          reqId,
          false,
          startEpoch !== this.lifecycleEpoch
            ? '{"error":"Command superseded by hide/unregister"}'
            : '{"error":"ArkWeb controller unavailable"}'
        );
        return;
      }
      this.cancelled = false;
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'navigate') {
      if (startEpoch !== this.lifecycleEpoch || !this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"Command superseded by hide/unregister"}');
        return;
      }
      const rawTargetUrl: string = readStr(params, 'url', '').trim();
      const backgroundBootstrap: boolean = readBool(params, 'backgroundBootstrap', false);
      const allowSyntheticBootstrap: boolean =
        (params !== null && params['allowSyntheticBootstrap'] !== undefined)
          ? readBool(params, 'allowSyntheticBootstrap', backgroundBootstrap)
          : backgroundBootstrap;
      if (rawTargetUrl !== 'about:blank' && !HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(rawTargetUrl)) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"Invalid navigation target"}');
        return;
      }
      // C2/C4 cold-start fast path: synthetic `/__lindo_bridge__` is controlled by
      // `allowSyntheticBootstrap` (separate from `backgroundBootstrap` so Windows WebView2 stays protected).
      const targetUrl: string = (allowSyntheticBootstrap &&
        (rawTargetUrl === 'https://linux.do/about' || rawTargetUrl === 'https://linux.do/about/'))
        ? WebBridgeContract.BRIDGE_BOOTSTRAP_URL
        : rawTargetUrl;
      if (!await this.awaitControllerReady(1500, startEpoch) || this.controller === null) {
        LindoCoreBridge.completeCoreWebViewCommand(
          reqId,
          false,
          startEpoch !== this.lifecycleEpoch
            ? '{"error":"Command superseded by hide/unregister"}'
            : '{"error":"ArkWeb controller unavailable"}'
        );
        return;
      }
      // Critical 1: Always invoke `loadUrl(targetUrl)` even when `currentUrl === BRIDGE_BOOTSTRAP_URL`
      // (matching Android) so Rust's `window.__lindoLeavingNonce` is cleared by a fresh ~1ms synthetic load
      // instead of hanging `boot_probe_script` for 14 seconds.
      this.cancelled = false;
      this.processTerminated = false;
      this.origin404 = false;
      this.interactiveRequired = false;
      this.mainFrameStatus = 0;
      this.mainFrameChallenge = false;
      this.mainFrameChallengeSinceMs = 0;
      this.mainFrameChallengeCount = 0;
      this.docChallengeCounted = false;
      this.awaitingInitialPageBegin = true;
      this.currentPageHasHttpError = false;
      this.pendingPreStartHttpError = null;
      this.observedMainFrameChallenge = false;
      this.originCommitted = false;
      this.lastError = '';
      this.loading = true;
      this.currentUrl = targetUrl;
      if (targetUrl === WebBridgeContract.BRIDGE_BOOTSTRAP_URL || targetUrl === 'about:blank') {
        this.coreExclusiveNavActive = false;
      } else if (HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(targetUrl) || !allowSyntheticBootstrap) {
        // Major 1: Keep exclusive lease across silent pre-modal Turnstile polls (1.2s-6.0s)
        // and real-network /about refreshes so ArkWebApiBridge pauses image fetches & IP rotation
        // and reloadOriginDocument never stomps /challenge during 100-650ms Rust poll sleeps.
        this.coreExclusiveNavActive = true;
      }
      this.notifyExclusiveStateChanged();
      if (this.modalVisible) {
        this.modalUrl = targetUrl;
      }
      this.maskVisible = false;
      this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
      this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, targetUrl);
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, true);
      if (this.modalVisible && !this.modalLoginMode) {
        try {
          this.controller.runJavaScript(
            'try{var s=document.getElementById("d-splash");if(s)s.remove();if(document.querySelector("#data-preloaded,header.d-header")&&document.body){document.body.innerHTML="";}}catch(_){}'
          );
        } catch (_ignore) {
        }
      }
      try {
        this.controller.loadUrl(targetUrl);
      } catch (loadErr) {
        this.loading = false;
        this.coreExclusiveNavActive = false;
        this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
        this.notifyExclusiveStateChanged();
        const errObj: Record<string, Object> = {};
        errObj['error'] = String(loadErr);
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, JSON.stringify(errObj));
        return;
      }
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'evaluate') {
      const script: string = readStr(params, 'script', 'null');
      if (!this.registered || !await this.awaitControllerReady(1500) || this.controller === null || !this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"ArkWeb controller unavailable"}');
        return;
      }
      const effectiveTimeoutMs: number = (timeoutMs > 0 ? timeoutMs : 25000) + 2000;
      const timerId: number = setTimeout(() => {
        if (this.pendingEvalTimers.has(reqId)) {
          this.pendingEvalTimers.delete(reqId);
          LindoCoreBridge.completeCoreWebViewCommand(
            reqId,
            false,
            '{"error":"ArkWeb JS evaluation timed out"}'
          );
        }
      }, effectiveTimeoutMs);
      this.pendingEvalTimers.set(reqId, timerId);
      const reqIdQuoted: string = JSON.stringify(reqId.toString());
      const wrapped: string =
        '(() => {' +
        '  if (!window.LinDoJsBridge || !window.LinDoJsBridge.onCoreEvalResolve) return "__LINDO_NO_BRIDGE__";' +
        '  (async () => {' +
        '    try {' +
        '      const __r = await (\n' + script + '\n);' +
        '      const __raw = JSON.stringify(__r === undefined ? null : __r);' +
        '      const __out = typeof __raw === "string" ? __raw : "null";' +
        '      if (window.LinDoJsBridge && window.LinDoJsBridge.onCoreEvalResolve) {' +
        '        window.LinDoJsBridge.onCoreEvalResolve(' + reqIdQuoted + ', __out);' +
        '      }' +
        '    } catch (err) {' +
        '      const __msg = err && err.message ? String(err.message) : String(err);' +
        '      if (window.LinDoJsBridge && window.LinDoJsBridge.onCoreEvalReject) {' +
        '        window.LinDoJsBridge.onCoreEvalReject(' + reqIdQuoted + ', __msg);' +
        '      }' +
        '    }' +
        '  })();' +
        '  return "__LINDO_EVAL_DISPATCHED__";' +
        '})()';
      try {
        const syncRet: string = await this.controller.runJavaScript(wrapped);
        if (syncRet && syncRet.includes('__LINDO_NO_BRIDGE__')) {
          this.rejectCoreEval(reqId.toString(), 'LinDoJsBridge proxy not injected in current document');
        }
      } catch (err) {
        this.rejectCoreEval(reqId.toString(), String(err));
      }
      return;
    }

    if (method === 'status') {
      let liveUrl: string = this.currentUrl;
      if (this.controller !== null) {
        try {
          const u: string = this.controller.getUrl();
          if (u && u.length > 0) {
            liveUrl = u;
          }
        } catch (_err) {
          // keep tracked URL
        }
      }
      const effectiveUrl: string = liveUrl.length > 0 ? liveUrl : this.modalUrl;
      const statusObj: Record<string, Object> = {};
      statusObj['cancelled'] = this.cancelled;
      statusObj['loading'] = this.loading;
      statusObj['url'] = effectiveUrl;
      statusObj['processTerminated'] = this.processTerminated;
      statusObj['origin404'] = this.origin404;
      statusObj['interactiveRequired'] = this.interactiveRequired;
      statusObj['mainFrameStatus'] = this.mainFrameStatus;
      statusObj['mainFrameChallenge'] = this.mainFrameChallenge;
      statusObj['mainFrameChallengeCount'] = this.mainFrameChallengeCount;
      statusObj['observedMainFrameChallenge'] = this.observedMainFrameChallenge;
      statusObj['originCommitted'] = this.originCommitted;
      statusObj['maskVisible'] = this.maskVisible;
      statusObj['maskMessage'] = this.maskMessage;
      statusObj['bridgeUa'] = this.bridgeUa;
      statusObj['error'] = this.lastError;
      const payload: string = JSON.stringify(statusObj);
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, payload);
      return;
    }

    if (method === 'show') {
      if (startEpoch !== this.lifecycleEpoch || !this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"Command superseded by hide/unregister"}');
        return;
      }
      if (!await this.awaitControllerReady(1500, startEpoch) || this.controller === null) {
        LindoCoreBridge.completeCoreWebViewCommand(
          reqId,
          false,
          startEpoch !== this.lifecycleEpoch
            ? '{"error":"Command superseded by hide/unregister"}'
            : '{"error":"ArkWeb controller unavailable"}'
        );
        return;
      }
      this.cancelled = false;
      const loginMode: boolean = readBool(params, 'login', false);
      const explicitUrl: string = readStr(params, 'url', '').trim();
      if (params !== null && typeof params['dark'] === 'boolean') {
        this.maskDark = params['dark'] as boolean;
        this.setStorageBool(APP_STORAGE_BRIDGE_MASK_DARK, this.maskDark);
      }
      this.modalVisible = true;
      this.modalLoginMode = loginMode;
      // C1: Always clear any prior settle mask when showing interactive modal.
      this.maskVisible = false;
      this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
      this.notifyExclusiveStateChanged();
      let currentLiveUrl: string = '';
      try {
        currentLiveUrl = this.controller.getUrl() ?? '';
      } catch (_err) {
        currentLiveUrl = this.currentUrl;
      }
      if (explicitUrl.length > 0 && HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(explicitUrl)) {
        this.modalUrl = explicitUrl;
      } else if (!HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(this.modalUrl)) {
        this.modalUrl = HarmonyLindoWebViewHost.isLiveReloadableLinuxDoUrl(currentLiveUrl)
          ? currentLiveUrl
          : (loginMode ? 'https://linux.do/login' : 'https://linux.do/challenge');
      }
      if (explicitUrl.length > 0 && HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(explicitUrl) &&
        currentLiveUrl !== explicitUrl) {
        this.loading = true;
        this.currentUrl = explicitUrl;
        this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, explicitUrl);
        this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, true);
        try {
          this.controller.loadUrl(explicitUrl);
        } catch (loadErr) {
          this.loading = false;
          this.modalVisible = false;
          this.modalLoginMode = false;
          this.coreExclusiveNavActive = false;
          this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOADING, false);
          this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOGIN, false);
          this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_VISIBLE, false);
          this.notifyExclusiveStateChanged();
          const errObj: Record<string, Object> = {};
          errObj['error'] = String(loadErr);
          LindoCoreBridge.completeCoreWebViewCommand(reqId, false, JSON.stringify(errObj));
          return;
        }
      } else if (currentLiveUrl.length > 0 && HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(currentLiveUrl)) {
        this.setStorageStr(APP_STORAGE_BRIDGE_MODAL_URL, currentLiveUrl);
      }
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOGIN, loginMode);
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_VISIBLE, true);
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'hide') {
      this.modalVisible = false;
      this.modalLoginMode = false;
      this.coreExclusiveNavActive = false;
      this.modalUrl = '';
      this.maskVisible = false;
      this.origin404 = false;
      this.rescueBtnVisible = false;
      this.rescueVpnYielded = false;
      this.mainFrameChallenge = false;
      this.mainFrameChallengeSinceMs = 0;
      this.observedMainFrameChallenge = false;
      this.mainFrameChallengeCount = 0;
      this.docChallengeCounted = false;
      this.awaitingInitialPageBegin = false;
      this.currentPageHasHttpError = false;
      this.pendingPreStartHttpError = null;
      this.interactiveRequired = false;
      this.notifyExclusiveStateChanged();
      if (this.originCommitted &&
        !this.mainFrameChallenge &&
        !HarmonyLindoWebViewHost.isChallengeOrAuthPathUrl(this.currentUrl) &&
        this.originCommittedListener !== null) {
        this.originCommittedListener(this.currentUrl);
      }
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_VISIBLE, false);
      this.setStorageBool(APP_STORAGE_BRIDGE_MODAL_LOGIN, false);
      this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, false);
      this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
      this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
      this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VPN_YIELDED, false);
      this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'parkHiddenFrame') {
      if (!this.modalVisible) {
        this.coreExclusiveNavActive = false;
        this.mainFrameChallenge = false;
        this.mainFrameChallengeSinceMs = 0;
        this.origin404 = false;
        this.interactiveRequired = false;
        if (this.originCommitted && this.mainFrameStatus === 404) {
          this.mainFrameStatus = 200;
        }
        this.notifyExclusiveStateChanged();
        if (this.originCommitted) {
          this.currentUrl = WebBridgeContract.BRIDGE_BOOTSTRAP_URL;
          if (this.originCommittedListener !== null) {
            this.originCommittedListener(this.currentUrl);
          }
        }
      }
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'parkIdle' || method === 'setDockBadge') {
      if (method === 'parkIdle' && !this.modalVisible && this.coreExclusiveNavActive) {
        this.coreExclusiveNavActive = false;
        this.notifyExclusiveStateChanged();
      }
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'setVerifyMask') {
      this.maskVisible = readBool(params, 'visible', false);
      const msg: string = readStr(params, 'message', '').trim();
      if (msg.length > 0) {
        this.maskMessage = msg;
        this.setStorageStr(APP_STORAGE_BRIDGE_MASK_MESSAGE, msg);
      }
      if (params !== null && typeof params['dark'] === 'boolean') {
        this.maskDark = params['dark'] as boolean;
        this.setStorageBool(APP_STORAGE_BRIDGE_MASK_DARK, this.maskDark);
      }
      this.setStorageBool(APP_STORAGE_BRIDGE_MASK_VISIBLE, this.maskVisible);
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'setRescueButton') {
      const vis: boolean = readBool(params, 'visible', false);
      const targetMode: string = readStr(params, 'targetMode', '').trim();
      const reason: string = readStr(params, 'reason', '').trim();
      const label: string = targetMode === 'ech_force_direct'
        ? '切内置直连'
        : (targetMode === 'smart_auto'
          ? '切代理优先'
          : (targetMode === 'system_default' ? '跟随系统' : ''));
      this.rescueBtnVisible = vis && targetMode.length > 0;
      if (vis && targetMode.length > 0) {
        this.rescueTextGuidance = false;
        this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, true);
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, targetMode);
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, label);
        if (reason.length > 0) {
          this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_REASON, reason);
        }
      } else if (!vis && !this.rescueVpnYielded && !this.rescueTextGuidance) {
        // Keep text-only guidance from `lindo://site-window-rescue` intact.
        this.setStorageBool(APP_STORAGE_BRIDGE_RESCUE_VISIBLE, false);
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_MODE, '');
        this.setStorageStr(APP_STORAGE_BRIDGE_RESCUE_LABEL, '');
      }
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'cookies') {
      const header: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
      const cookies: CookieEntryPayload[] = HarmonyLindoWebViewHost.parseCookieHeader(header);
      const cookiesObj: Record<string, Object> = {};
      cookiesObj['cookies'] = cookies as Object;
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, JSON.stringify(cookiesObj));
      return;
    }

    if (method === 'setCookies') {
      if (startEpoch !== this.lifecycleEpoch || !this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"Command superseded by hide/unregister"}');
        return;
      }
      const incoming: Object[] = params !== null ? asArray(params['cookies']) : [];
      for (let i = 0; i < incoming.length; i++) {
        const rec: Record<string, Object> | null = asRecord(incoming[i]);
        const name: string = readStr(rec, 'name', '');
        const value: string = readStr(rec, 'value', '');
        if (value.length === 0) {
          continue;
        }
        if (name === '_t' || name === '_forum_session') {
          const maxAge: string = name === '_t' ? '; Max-Age=5184000' : '';
          const spec: string = name + '=' + value + '; Path=/' + maxAge + '; Secure; HttpOnly; SameSite=Lax';
          HarmonyLindoWebViewHost.safeConfigCookieSync('https://linux.do', spec, false, true);
        }
      }
      await this.saveCookieAsyncBounded();
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'clearForumClearance') {
      if (!this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"HarmonyLindoWebViewHost unregistered"}');
        return;
      }
      const keepValue: string = params !== null ? readStr(params, 'keepValue', '').trim() : '';
      const origins: string[] = ['https://linux.do', 'https://www.linux.do'];
      const expirySuffix: string = '; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT';
      const hostOnlySpecs: string[] = [
        'cf_clearance=; Path=/' + expirySuffix,
        'cf_clearance=; Path=/; Secure; HttpOnly' + expirySuffix,
        'cf_clearance=; Path=/; Secure' + expirySuffix,
        'cf_clearance=; Path=/; Secure; HttpOnly; SameSite=None' + expirySuffix,
        'cf_clearance=; Path=/; Secure; SameSite=None' + expirySuffix,
        'cf_clearance=; Path=/; Secure; HttpOnly; SameSite=None; Partitioned' + expirySuffix,
        'cf_clearance=; Path=/; Secure; SameSite=None; Partitioned' + expirySuffix,
      ];
      const specs: string[] = [
        ...hostOnlySpecs,
        'cf_clearance=; Domain=.linux.do; Path=/; Secure; HttpOnly' + expirySuffix,
        'cf_clearance=; Domain=.linux.do; Path=/; Secure' + expirySuffix,
        'cf_clearance=; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None' + expirySuffix,
        'cf_clearance=; Domain=.linux.do; Path=/; Secure; SameSite=None' + expirySuffix,
        'cf_clearance=; Domain=.linux.do; Path=/; Secure; HttpOnly; SameSite=None; Partitioned' + expirySuffix,
        'cf_clearance=; Domain=.linux.do; Path=/; Secure; SameSite=None; Partitioned' + expirySuffix,
        'cf_clearance=; Domain=linux.do; Path=/; Secure; HttpOnly' + expirySuffix,
        'cf_clearance=; Domain=linux.do; Path=/; Secure; HttpOnly; SameSite=None' + expirySuffix,
        'cf_clearance=; Domain=linux.do; Path=/; Secure; HttpOnly; SameSite=None; Partitioned' + expirySuffix,
      ];
      if (keepValue.length > 0) {
        let needFullReseed: boolean = false;
        let prevCount: number = 999;
        for (let round = 0; round < 3; round++) {
          for (let oi = 0; oi < origins.length; oi++) {
            for (let si = 0; si < hostOnlySpecs.length; si++) {
              HarmonyLindoWebViewHost.safeConfigCookieSync(origins[oi], hostOnlySpecs[si], false, true);
            }
          }
          await this.saveCookieAsyncBounded();
          let cfs: string[] = [];
          try {
            const hdr: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
            cfs = HarmonyLindoWebViewHost.extractAllCookieValues(hdr, 'cf_clearance');
          } catch (_err) {
            cfs = [];
          }
          if (cfs.length === 1 && cfs[0] === keepValue) {
            needFullReseed = false;
            break;
          }
          needFullReseed = true;
          if (cfs.length === 0 || (round > 0 && cfs.length >= prevCount)) {
            break;
          }
          prevCount = cfs.length;
        }
        if (needFullReseed) {
          let prevRem: number = 999;
          for (let round = 0; round < 3; round++) {
            for (let oi = 0; oi < origins.length; oi++) {
              for (let si = 0; si < specs.length; si++) {
                HarmonyLindoWebViewHost.safeConfigCookieSync(origins[oi], specs[si], false, true);
              }
            }
            await this.saveCookieAsyncBounded();
            let remCfs: string[] = [];
            try {
              const afterHdr: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
              remCfs = HarmonyLindoWebViewHost.extractAllCookieValues(afterHdr, 'cf_clearance');
            } catch (_err) {
              remCfs = [];
            }
            if (remCfs.length === 0 || (round > 0 && remCfs.length >= prevRem)) {
              break;
            }
            prevRem = remCfs.length;
          }
          HarmonyLindoWebViewHost.safeConfigCookieSync(
            'https://linux.do',
            'cf_clearance=' + keepValue + '; Domain=.linux.do; Path=/; Max-Age=39600; Secure; HttpOnly; SameSite=None; Partitioned',
            false,
            true
          );
          await this.saveCookieAsyncBounded();
        }
        LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
        return;
      }
      await this.purgeAllForumClearanceCookies();
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'sweepAuthCookies') {
      if (!this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"HarmonyLindoWebViewHost unregistered"}');
        return;
      }
      const mode: string = readStr(params, 'mode', 'dedupe');
      const preferredT: string = readStr(params, 'preferredT', '').trim();
      let fallbackT: string = '';
      if (mode === 'dedupe' && preferredT.length === 0) {
        const existingHeader: string = webview.WebCookieManager.fetchCookieSync('https://linux.do') ?? '';
        fallbackT = HarmonyLindoWebViewHost.extractCookieValue(existingHeader, '_t');
      }
      const authNames: string[] = ['_t', '_forum_session', 'authentication_data', '_rt'];
      for (let i = 0; i < authNames.length; i++) {
        const n: string = authNames[i];
        if (mode === 'clear') {
          HarmonyLindoWebViewHost.safeConfigCookieSync('https://linux.do', n + '=; Max-Age=0; Path=/; Secure; HttpOnly', false, true);
        }
        HarmonyLindoWebViewHost.safeConfigCookieSync('https://linux.do', n + '=; Max-Age=0; Domain=.linux.do; Path=/; Secure; HttpOnly', false, true);
        HarmonyLindoWebViewHost.safeConfigCookieSync('https://linux.do', n + '=; Max-Age=0; Domain=.linux.do; Path=/; Secure', false, true);
      }
      // Preserve host-only `_t` in `dedupe` mode (aligning macOS/iOS/Android):
      // explicitly re-pin `preferredT` (or pre-sweep `_t`) on `https://linux.do` after expiring `.linux.do`.
      if (mode === 'dedupe') {
        const effectiveT: string = preferredT.length > 0 ? preferredT : fallbackT;
        if (effectiveT.length > 0) {
          HarmonyLindoWebViewHost.safeConfigCookieSync(
            'https://linux.do',
            '_t=' + effectiveT + '; Path=/; Max-Age=5184000; Secure; HttpOnly; SameSite=Lax',
            false,
            true
          );
        }
      }
      await this.saveCookieAsyncBounded();
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'resetAccountBrowser') {
      if (!this.registered) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"HarmonyLindoWebViewHost unregistered"}');
        return;
      }
      const subs: string[] = [
        'https://connect.linux.do',
        'https://credit.linux.do',
        'https://cdk.linux.do',
        'https://hub.linux.do',
        'https://lottery.linux.do',
      ];
      for (let i = 0; i < subs.length; i++) {
        HarmonyLindoWebViewHost.safeConfigCookieSync(subs[i], '_t=; Max-Age=0; Path=/; Secure; HttpOnly', false, true);
        HarmonyLindoWebViewHost.safeConfigCookieSync(subs[i], '_forum_session=; Max-Age=0; Path=/; Secure; HttpOnly', false, true);
      }
      await this.saveCookieAsyncBounded();
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    if (method === 'openBrowser') {
      const url: string = readStr(params, 'url', '').trim();
      if (!HarmonyLindoWebViewHost.isAllowedLinuxDoUrl(url)) {
        LindoCoreBridge.completeCoreWebViewCommand(reqId, false, '{"error":"Invalid browser URL"}');
        return;
      }
      if (this.onOpenBrowser !== null) {
        this.onOpenBrowser(url);
      }
      LindoCoreBridge.completeCoreWebViewCommand(reqId, true, '{}');
      return;
    }

    const unsupportedObj: Record<string, Object> = {};
    unsupportedObj['error'] = 'Unsupported HarmonyLindoWebViewHost command: ' + method;
    LindoCoreBridge.completeCoreWebViewCommand(
      reqId,
      false,
      JSON.stringify(unsupportedObj)
    );
  }

  static isAllowedLinuxDoUrl(rawUrl: string): boolean {
    const trimmed: string = rawUrl.trim().toLowerCase();
    return trimmed.startsWith('https://linux.do/') ||
      trimmed === 'https://linux.do' ||
      /^https:\/\/[a-z0-9-]+\.linux\.do(?:\/|$)/i.test(trimmed);
  }

  static extractAllCookieValues(header: string, cookieName: string): string[] {
    const out: string[] = [];
    if (!header || header.trim().length === 0) {
      return out;
    }
    const parts: string[] = header.split(';');
    for (let i = 0; i < parts.length; i++) {
      const seg: string = parts[i];
      const eqIdx: number = seg.indexOf('=');
      if (eqIdx <= 0) {
        continue;
      }
      if (seg.slice(0, eqIdx).trim() === cookieName) {
        const val: string = seg.slice(eqIdx + 1).trim();
        if (val.length > 0) {
          out.push(val);
        }
      }
    }
    return out;
  }

  static extractCookieValue(header: string, cookieName: string): string {
    if (!header || header.trim().length === 0) {
      return '';
    }
    // C1 (RFC 6265 §5.4): ArkWeb/Chromium serializes older `.linux.do` cookies BEFORE newer
    // host-only rotated cookies; always select the LAST non-empty match.
    let winner: string = '';
    const parts: string[] = header.split(';');
    for (let i = 0; i < parts.length; i++) {
      const seg: string = parts[i];
      const eqIdx: number = seg.indexOf('=');
      if (eqIdx <= 0) {
        continue;
      }
      if (seg.slice(0, eqIdx).trim() === cookieName) {
        const val: string = seg.slice(eqIdx + 1).trim();
        if (val.length > 0) {
          winner = val;
        }
      }
    }
    return winner;
  }

  static parseCookieHeader(header: string): CookieEntryPayload[] {
    const out: CookieEntryPayload[] = [];
    if (!header || header.trim().length === 0) {
      return out;
    }
    const parts: string[] = header.split(';');
    for (let i = 0; i < parts.length; i++) {
      const seg: string = parts[i];
      const eqIdx: number = seg.indexOf('=');
      if (eqIdx <= 0) {
        continue;
      }
      const name: string = seg.slice(0, eqIdx).trim();
      const value: string = seg.slice(eqIdx + 1).trim();
      if (name.length === 0) {
        continue;
      }
      out.push({
        name,
        value,
        domain: 'linux.do',
        path: '/',
        hostOnly: true,
      });
    }
    return out;
  }

  private static parseBooleanPayload(payloadJson: string): boolean {
    const trimmed: string = payloadJson.trim();
    if (trimmed === 'true') {
      return true;
    }
    if (trimmed === 'false') {
      return false;
    }
    const rec: Record<string, Object> | null = HarmonyLindoWebViewHost.parseJsonRecord(trimmed);
    if (rec !== null) {
      return readBool(rec, 'needed', readBool(rec, 'visible', false));
    }
    return false;
  }

  private static parseStringPayload(payloadJson: string): string {
    const trimmed: string = payloadJson.trim();
    if (trimmed.length === 0) {
      return '';
    }
    try {
      const parsed: Object = JSON.parse(trimmed) as Object;
      if (typeof parsed === 'string') {
        return parsed;
      }
      const rec: Record<string, Object> | null = asRecord(parsed);
      return readStr(rec, 'message', readStr(rec, 'error', ''));
    } catch (_e) {
      return trimmed;
    }
  }

  private static parseJsonRecord(raw: string): Record<string, Object> | null {
    if (!raw || !raw.trim().startsWith('{')) {
      return null;
    }
    try {
      return asRecord(JSON.parse(raw) as Object);
    } catch (_e) {
      return null;
    }
  }
}
