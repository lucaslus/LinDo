// @contract
// Owned state:    UIAbilityContext ref & single-shot notification permission guard (policy lives in crates/lindo-core)
// Inputs/Events:  init, requestPermissionIfNeeded, evaluateAndDeliver, reset, parsePendingOpenMessagesTab
// Forbidden:      duplicating unread delta/cooldown/baseline policy in ArkTS
// Log tag:        [harmony.local_notify]
// Targeted test:  node scripts/test-harmony-regressions.cjs

import { common, Want, wantAgent, WantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from '../network/LindoCoreSyncDispatcher';

export const APP_STORAGE_PENDING_OPEN_MESSAGES_TAB: string = 'lindoPendingOpenMessagesTab';
export const EXTRA_OPEN_MESSAGES_SUBTAB_KEY: string = 'lindoOpenMessagesSubTab';
export type HarmonyMessagesRouteTab = 'notifications' | 'pm' | 'chat';

export interface LocalNotificationObservation {
  owner: string;
  notifications: number;
  privateMessages: number;
  chatUnread: number;
  appInForeground: boolean;
  activeSurface: string;
  enabled?: boolean;
  forumReady?: boolean;
  chatReady?: boolean;
  latestNotificationId?: number;
  latestActor?: string;
  latestTitle?: string;
  fromLivePush?: boolean;
  nowMs?: number;
  scope?: string;
}

export interface LocalNotificationDecision {
  shouldNotify: boolean;
  title: string;
  body: string;
  routeTab: string;
  totalDelta: number;
  reason: string;
  badgeCount: number;
  clearAllDelivered: boolean;
  clearDeliveredSlots: string[];
}

export type LocalNotificationDeliverHook = (title: string, body: string, routeTab: HarmonyMessagesRouteTab) => void;
export type LocalNotificationBadgeClearHook = (badgeCount: number, clearAll: boolean, clearSlots: string[]) => void;

const LINDO_LOCAL_NOTIFY_ID_NOTIFICATIONS: number = 0x4C440101;
const LINDO_LOCAL_NOTIFY_ID_PM: number = 0x4C440102;
const LINDO_LOCAL_NOTIFY_ID_CHAT: number = 0x4C440103;
const LINDO_LOCAL_NOTIFY_REQ_CODE_BASE: number = 0x4C440101;

function notificationIdForSlot(slot: string): number {
  const norm: HarmonyMessagesRouteTab = HarmonyLocalNotificationBridge.normalizeRouteTab(slot);
  if (norm === 'pm') {
    return LINDO_LOCAL_NOTIFY_ID_PM;
  }
  if (norm === 'chat') {
    return LINDO_LOCAL_NOTIFY_ID_CHAT;
  }
  return LINDO_LOCAL_NOTIFY_ID_NOTIFICATIONS;
}

/**
 * Single-track ArkTS thin adapter for `crates/lindo-core`'s `LocalNotificationPolicyState`.
 *
 * Baseline seeding, per-channel delta computation, 1->1 unread replacement tracking,
 * foreground-surface suppression, coalescing cooldown, badge clear directives, and Chinese copy
 * are computed once in Rust Core.
 */
export class HarmonyLocalNotificationBridge {
  private static abilityContext: common.UIAbilityContext | null = null;
  private static permissionRequested: boolean = false;
  private static customDeliverHook: LocalNotificationDeliverHook | null = null;
  private static customBadgeClearHook: LocalNotificationBadgeClearHook | null = null;

  static init(context: common.UIAbilityContext): void {
    HarmonyLocalNotificationBridge.abilityContext = context;
  }

  static destroy(context: common.UIAbilityContext): void {
    if (HarmonyLocalNotificationBridge.abilityContext === context) {
      HarmonyLocalNotificationBridge.abilityContext = null;
    }
  }

  static setCustomDeliverHook(hook: LocalNotificationDeliverHook | null): void {
    HarmonyLocalNotificationBridge.customDeliverHook = hook;
  }

  static setCustomBadgeClearHook(hook: LocalNotificationBadgeClearHook | null): void {
    HarmonyLocalNotificationBridge.customBadgeClearHook = hook;
  }

  static normalizeRouteTab(raw: string): HarmonyMessagesRouteTab {
    const clean: string = raw.trim().toLowerCase();
    if (clean === 'pm') {
      return 'pm';
    }
    if (clean === 'chat') {
      return 'chat';
    }
    return 'notifications';
  }

  static encodePendingRouteSignal(raw: string, nowMs: number = Date.now()): string {
    return HarmonyLocalNotificationBridge.normalizeRouteTab(raw) + '#' + Math.max(1, Math.floor(nowMs)).toString();
  }

  static parsePendingRouteSignal(raw: string): HarmonyMessagesRouteTab | null {
    const clean: string = raw.trim();
    if (clean.length === 0) {
      return null;
    }
    const hashIdx: number = clean.indexOf('#');
    const head: string = hashIdx >= 0 ? clean.slice(0, hashIdx) : clean;
    if (head.trim().length === 0) {
      return null;
    }
    return HarmonyLocalNotificationBridge.normalizeRouteTab(head);
  }

  static requestPermissionIfNeeded(): void {
    if (HarmonyLocalNotificationBridge.permissionRequested) {
      return;
    }
    const ctx: common.UIAbilityContext | null = HarmonyLocalNotificationBridge.abilityContext;
    if (ctx === null) {
      return;
    }
    try {
      notificationManager.isNotificationEnabled().then((enabled: boolean) => {
        if (enabled || HarmonyLocalNotificationBridge.permissionRequested) {
          return;
        }
        HarmonyLocalNotificationBridge.permissionRequested = true;
        notificationManager.requestEnableNotification(ctx).catch(() => {
          // User declined or notification dialog unavailable on this form factor.
        });
      }).catch(() => {
        // Ignore on devices where NotificationKit query fails.
      });
    } catch (_err) {
      // Ignore in headless/test hosts.
    }
  }

  static async isOsNotificationEnabled(): Promise<boolean> {
    try {
      return await notificationManager.isNotificationEnabled();
    } catch (_err) {
      return true;
    }
  }

  static requestOrOpenNotificationSettings(): Promise<void> {
    const ctx: common.UIAbilityContext | null = HarmonyLocalNotificationBridge.abilityContext;
    if (ctx === null) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve) => {
      try {
        notificationManager.isNotificationEnabled().then((enabled: boolean) => {
          if (enabled) {
            resolve();
            return;
          }
          notificationManager.requestEnableNotification(ctx).then(() => {
            resolve();
          }).catch(() => {
            HarmonyLocalNotificationBridge.openSystemNotificationSettings(ctx);
            resolve();
          });
        }).catch(() => {
          HarmonyLocalNotificationBridge.openSystemNotificationSettings(ctx);
          resolve();
        });
      } catch (_err) {
        resolve();
      }
    });
  }

  private static openSystemNotificationSettings(ctx: common.UIAbilityContext): void {
    const bundleName: string = ctx.abilityInfo !== undefined ? ctx.abilityInfo.bundleName : 'do.linux.lindo';
    const notifWant: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'systemui_notification_settings',
      parameters: {
        'pushParams': {
          'bundleName': bundleName
        }
      }
    };
    ctx.startAbility(notifWant).catch(() => {
      const appInfoWant: Want = {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: {
          'pushParams': bundleName
        }
      };
      ctx.startAbility(appInfoWant).catch(() => {
        // Ignore if Settings ability route differs on emulator.
      });
    });
  }

  static syncBadgeAndClearDelivered(badgeCount: number, clearAll: boolean, clearSlots: string[]): void {
    const safeBadge: number = Math.max(0, Math.floor(badgeCount));
    if (HarmonyLocalNotificationBridge.customBadgeClearHook !== null) {
      HarmonyLocalNotificationBridge.customBadgeClearHook(safeBadge, clearAll, clearSlots);
      return;
    }
    try {
      notificationManager.setBadgeNumber(safeBadge).catch(() => {
        // Ignore on devices/simulators where launcher badge API is restricted.
      });
      if (clearAll || safeBadge <= 0) {
        notificationManager.cancel(LINDO_LOCAL_NOTIFY_ID_NOTIFICATIONS).catch(() => {});
        notificationManager.cancel(LINDO_LOCAL_NOTIFY_ID_PM).catch(() => {});
        notificationManager.cancel(LINDO_LOCAL_NOTIFY_ID_CHAT).catch(() => {});
      } else {
        for (let i: number = 0; i < clearSlots.length; i++) {
          notificationManager.cancel(notificationIdForSlot(clearSlots[i])).catch(() => {});
        }
      }
    } catch (_err) {
      // Ignore in non-device environments.
    }
  }

  static evaluateAndDeliver(obs: LocalNotificationObservation): LocalNotificationDecision | null {
    const args: Record<string, Object> = {
      'scope': obs.scope !== undefined && obs.scope.length > 0 ? obs.scope : 'harmony',
      'owner': obs.owner,
      'notifications': Math.max(0, Math.floor(obs.notifications)),
      'privateMessages': Math.max(0, Math.floor(obs.privateMessages)),
      'chatUnread': Math.max(0, Math.floor(obs.chatUnread)),
      'appInForeground': obs.appInForeground,
      'activeSurface': obs.activeSurface,
      'enabled': obs.enabled !== false,
      'forumReady': obs.forumReady !== false,
      'chatReady': obs.chatReady !== false,
      'latestNotificationId': Math.max(0, Math.floor(obs.latestNotificationId ?? 0)),
      'latestActor': obs.latestActor ?? '',
      'latestTitle': obs.latestTitle ?? '',
      'fromLivePush': obs.fromLivePush === true,
      'nowMs': obs.nowMs !== undefined ? Math.max(0, Math.floor(obs.nowMs)) : Date.now()
    };
    const rec: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_local_notify_evaluate',
      JSON.stringify(args)
    );
    if (rec === null) {
      return null;
    }
    const rawSlots: Object | undefined = rec['clearDeliveredSlots'];
    const clearSlots: string[] = [];
    if (Array.isArray(rawSlots)) {
      const slotArr: Object[] = rawSlots as Object[];
      for (let i: number = 0; i < slotArr.length; i++) {
        if (typeof slotArr[i] === 'string') {
          const cleanSlot: string = (slotArr[i] as string).trim();
          if (cleanSlot.length > 0) {
            clearSlots.push(cleanSlot);
          }
        }
      }
    }
    const decision: LocalNotificationDecision = {
      shouldNotify: readBool(rec, 'shouldNotify', false),
      title: readStr(rec, 'title', ''),
      body: readStr(rec, 'body', ''),
      routeTab: readStr(rec, 'routeTab', ''),
      totalDelta: Math.floor(readNum(rec, 'totalDelta', 0)),
      reason: readStr(rec, 'reason', ''),
      badgeCount: Math.floor(readNum(rec, 'badgeCount', -1)),
      clearAllDelivered: readBool(rec, 'clearAllDelivered', false),
      clearDeliveredSlots: clearSlots
    };
    if (decision.badgeCount >= 0) {
      HarmonyLocalNotificationBridge.syncBadgeAndClearDelivered(
        decision.badgeCount,
        decision.clearAllDelivered,
        decision.clearDeliveredSlots
      );
    }
    if (decision.shouldNotify && decision.body.length > 0) {
      const title: string = decision.title.length > 0 ? decision.title : 'Lindo 消息中心';
      const routeTab: HarmonyMessagesRouteTab = HarmonyLocalNotificationBridge.normalizeRouteTab(decision.routeTab);
      if (HarmonyLocalNotificationBridge.customDeliverHook !== null) {
        HarmonyLocalNotificationBridge.customDeliverHook(title, decision.body, routeTab);
      } else {
        HarmonyLocalNotificationBridge.publishSystemNotification(
          title,
          decision.body,
          routeTab
        );
      }
    }
    return decision;
  }

  static reset(scope: string = 'harmony'): void {
    const args: Record<string, Object> = { 'scope': scope };
    HarmonyRustSync.callRawOk('ug_local_notify_reset', JSON.stringify(args));
    HarmonyLocalNotificationBridge.syncBadgeAndClearDelivered(0, true, ['notifications', 'pm', 'chat']);
  }

  private static publishSystemNotification(
    title: string,
    body: string,
    routeTab: HarmonyMessagesRouteTab
  ): void {
    try {
      notificationManager.isNotificationEnabled().then((enabled: boolean) => {
        if (!enabled) {
          return;
        }
        const ctx: common.UIAbilityContext | null = HarmonyLocalNotificationBridge.abilityContext;
        const bundleName: string = ctx !== null && ctx.abilityInfo !== undefined && ctx.abilityInfo.bundleName.length > 0
          ? ctx.abilityInfo.bundleName
          : 'do.linux.lindo';
        const notifId: number = notificationIdForSlot(routeTab);
        const wantParams: Record<string, Object> = {};
        wantParams[EXTRA_OPEN_MESSAGES_SUBTAB_KEY] = routeTab;
        const targetWant: Want = {
          bundleName: bundleName,
          abilityName: 'EntryAbility',
          parameters: wantParams
        };
        const agentInfo: wantAgent.WantAgentInfo = {
          wants: [targetWant],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: LINDO_LOCAL_NOTIFY_REQ_CODE_BASE + (notifId - LINDO_LOCAL_NOTIFY_ID_NOTIFICATIONS),
          actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        };
        wantAgent.getWantAgent(agentInfo).then((agent: WantAgent) => {
          const req: notificationManager.NotificationRequest = {
            id: notifId,
            notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
            isAlertOnce: false,
            tapDismissed: true,
            wantAgent: agent,
            content: {
              notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
              normal: {
                title: title,
                text: body
              }
            }
          };
          notificationManager.publish(req).catch((err: Object) => {
            DiagnosticLogger.warn('SYSTEM', 'LocalNotify', 'HarmonyOS notification publish failed: ' + JSON.stringify(err));
          });
        }).catch(() => {
          const fallbackReq: notificationManager.NotificationRequest = {
            id: notifId,
            notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
            isAlertOnce: false,
            tapDismissed: true,
            content: {
              notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
              normal: {
                title: title,
                text: body
              }
            }
          };
          notificationManager.publish(fallbackReq).catch((err: Object) => {
            DiagnosticLogger.warn('SYSTEM', 'LocalNotify', 'HarmonyOS fallback notification publish failed: ' + JSON.stringify(err));
          });
        });
      }).catch(() => {
        // Ignore when notification permission query fails.
      });
    } catch (_err) {
      // Ignore in non-device environments.
    }
  }
}
