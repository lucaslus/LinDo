import echNative from 'liblindo_ech_napi.so';
import { readBool } from '../model/LinuxDoModels';
import {
  CoreSyncInvoker,
  HarmonyChatChannelSnapshot,
  HarmonyChatReadAckResult,
  HarmonyChatReadCoordinator,
  HarmonyChatReadPair,
  HarmonyChatReadSnapshot,
  HarmonyCoreMutationResult,
  HarmonyNotificationAckResult,
  HarmonyNotificationOverlayInput,
  HarmonyNotificationOverlayResult,
  HarmonyNotificationReadCoordinator,
  LindoCoreSyncDispatcher,
} from './LindoCoreSyncDispatcher';

export {
  CoreSyncInvoker,
  HarmonyChatChannelSnapshot,
  HarmonyChatReadAckResult,
  HarmonyChatReadCoordinator,
  HarmonyChatReadPair,
  HarmonyChatReadSnapshot,
  HarmonyCoreMutationResult,
  HarmonyNotificationAckResult,
  HarmonyNotificationOverlayInput,
  HarmonyNotificationOverlayResult,
  HarmonyNotificationReadCoordinator,
  LindoCoreSyncDispatcher,
};

export type CoreEventListener = (callId: number, eventOrError: string | null, payloadJson: string) => void;
export type CoreOpenUrlListener = (url: string) => void;
export type CoreWebViewExecutor = (reqId: number, method: string, paramsJson: string, timeoutMs: number) => void;

export class LindoCoreBridge {
  private static nativeAvailable: boolean = false;
  private static registered: boolean = false;

  static ensureRegistered(): boolean {
    if (LindoCoreBridge.registered && LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoCoreBridge.nativeAvailable;
    }
    try {
      const invoker: CoreSyncInvoker = (cmd: string, argsJson: string): string => {
        return echNative.callCoreSync(cmd, argsJson);
      };
      LindoCoreSyncDispatcher.registerInvoker(invoker);
      const probe: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
        'is_qr_login_uri',
        '{"uri":"lindo://qr-login?v=2"}'
      );
      const baseOk: boolean = probe !== null && readBool(probe, 'ok', false) && readBool(probe, 'value', false);
      const stepProbe: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
        'ug_discourse_step',
        '{"scope":"harmony","op":"normalize_short_upload_key","params":{"url":"upload://probe.png"}}'
      );
      const stepOk: boolean = stepProbe !== null && readBool(stepProbe, 'ok', false);
      const ok: boolean = baseOk && stepOk;
      LindoCoreBridge.nativeAvailable = ok;
      LindoCoreBridge.registered = ok;
      if (!ok) {
        LindoCoreSyncDispatcher.registerInvoker(null);
      }
      return ok;
    } catch (_err) {
      LindoCoreBridge.nativeAvailable = false;
      LindoCoreBridge.registered = false;
      LindoCoreSyncDispatcher.registerInvoker(null);
      return false;
    }
  }

  static isNativeAvailable(): boolean {
    return LindoCoreBridge.nativeAvailable;
  }

  static callSync(cmd: string, argsJson: string): string {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      return LindoCoreSyncDispatcher.callSyncRaw(cmd, argsJson);
    }
    try {
      return echNative.callCoreSync(cmd, argsJson);
    } catch (_err) {
      return '';
    }
  }

  static startCore(
    appDataDir: string,
    appVersion: string,
    onEvent: CoreEventListener,
    onOpenUrl?: CoreOpenUrlListener
  ): number {
    try {
      return echNative.startCore(appDataDir, appVersion, onEvent, onOpenUrl);
    } catch (_err) {
      return -1;
    }
  }

  static invokeCore(callId: number, cmd: string, argsJson: string): number {
    try {
      return echNative.invokeCore(callId, cmd, argsJson);
    } catch (_err) {
      return -1;
    }
  }

  static cancelCore(callId: number): number {
    try {
      return echNative.cancelCore(callId);
    } catch (_err) {
      return -1;
    }
  }

  static setCoreForeground(active: boolean): void {
    try {
      echNative.setCoreForeground(active);
    } catch (_err) {
      // ignore when native library is unavailable in preview/test hosts
    }
  }

  static notifyCoreUiActivity(activityJson: string): void {
    try {
      echNative.notifyCoreUiActivity(activityJson);
    } catch (_err) {
      // ignore when native library is unavailable
    }
  }

  static notifyCoreNetworkChanged(networkSnapshotJson: string): void {
    try {
      echNative.notifyCoreNetworkChanged(networkSnapshotJson);
    } catch (_err) {
      // ignore when native library is unavailable
    }
  }

  static registerCoreWebViewExecutor(executor: CoreWebViewExecutor | null): number {
    try {
      return echNative.registerCoreWebViewExecutor(executor);
    } catch (_err) {
      return -1;
    }
  }

  static completeCoreWebViewCommand(reqId: number, ok: boolean, resultOrErrJson: string): void {
    try {
      echNative.completeCoreWebViewCommand(reqId, ok, resultOrErrJson);
    } catch (_err) {
      // ignore when native library is unavailable
    }
  }
}
