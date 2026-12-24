// @contract
// Owned state:    none (typed ArkTS client delegating 96 ops to Rust lindo-core)
// Inputs/Events:  invokeCoreAsync, DiscourseCallResult
// Forbidden:      duplicating Discourse protocol logic in ArkTS
// Log tag:        [harmony.discourse_client]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { LindoCoreBridge } from './LindoCoreBridge';
import { asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';

/**
 * Unified HarmonyOS NEXT thin client for `crates/lindo-core/src/discourse/` (`LindoDiscourseClient`).
 * Mirrors Desktop `LindoDiscourseClient.ts`, Android `LindoDiscourseClient.kt`, and future
 * iOS `LindoDiscourseClient.swift` 1:1.
 */
export interface DiscourseFormEntry {
  key: string;
  value: string;
}

export interface DiscourseHttpSpec {
  method: string;
  url: string;
  form: Record<string, string> | null;
  formEntries: DiscourseFormEntry[];
  jsonBody: string | null;
  headers: Record<string, string>;
  isBackground: boolean;
  isWrite: boolean;
  preserveFailure: boolean;
  operationTag: string;
}

export interface DiscourseHttpReply {
  status: number;
  body: string;
  isChallenge?: boolean;
  isUnauthenticated?: boolean;
  localCooldown?: boolean;
  rateLimitedMs?: number;
  preSendAbort?: boolean;
  targetDispatched?: boolean;
}

export type DiscourseHttpExecutor = (spec: DiscourseHttpSpec) => Promise<DiscourseHttpReply>;

export interface DiscourseCallResult {
  ok: boolean;
  data: Object | null;
  errorCode: string;
  errorMessageZh: string;
  status: number;
  retryable: boolean;
  isChallenge: boolean;
  isUnauthenticated: boolean;
  rateLimitedMs?: number;
}

interface PendingAsyncInvoker {
  cmd: string;
  createdAtMs: number;
  isBackground: boolean;
  isRead: boolean;
  resolve: (value: DiscourseCallResult) => void;
  timerId: number;
}

export class LindoDiscourseClient {
  static readonly SCOPE: string = 'harmony';
  private static readonly MAX_STEPS: number = 32;
  private static readonly ASYNC_INVOKE_TIMEOUT_MS: number = 60_000;
  private static readonly ASYNC_WRITE_INVOKE_TIMEOUT_MS: number = 90_000;
  private static readonly VERIFY_INVOKE_TIMEOUT_MS: number = 320_000;
  private static readonly UPLOAD_INVOKE_TIMEOUT_MS: number = 105_000;
  private static asyncCoreReady: boolean = false;
  private static nextCallId: number = 1;
  private static pendingAsync: Map<number, PendingAsyncInvoker> = new Map();

  static defaultTimeoutForCommand(cmd: string): number {
    if (cmd === 'site_verify') {
      return LindoDiscourseClient.VERIFY_INVOKE_TIMEOUT_MS;
    }
    if (cmd === 'site_upload') {
      return LindoDiscourseClient.UPLOAD_INVOKE_TIMEOUT_MS;
    }
    return LindoDiscourseClient.ASYNC_INVOKE_TIMEOUT_MS;
  }

  static isReadOnlyOp(op: string, params?: Record<string, Object>): boolean {
    if (!op.startsWith('fetch_') && !op.startsWith('search_')) {
      return false;
    }
    if (op === 'fetch_upload_short_urls') {
      return false;
    }
    if (op === 'fetch_topic_ai_summary' && (params === undefined || params['allowGenerate'] !== false)) {
      return false;
    }
    return true;
  }

  static markAsyncCoreReady(ready: boolean): void {
    LindoDiscourseClient.asyncCoreReady = ready;
  }

  static rejectAllPending(_reason: string): void {
    const ids: number[] = Array.from(LindoDiscourseClient.pendingAsync.keys());
    const entries: Array<PendingAsyncInvoker> = Array.from(LindoDiscourseClient.pendingAsync.values());
    LindoDiscourseClient.pendingAsync.clear();
    const readResult: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: 'host_unregistered',
      errorMessageZh: '宿主页面已注销',
      status: 0,
      retryable: true,
      isChallenge: false,
      isUnauthenticated: false,
    };
    const writeResult: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: 'unconfirmed',
      errorMessageZh: '宿主页面已重置，提交结果暂未确认，请先刷新核对后再操作',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
    for (let i = 0; i < ids.length; i++) {
      LindoCoreBridge.cancelCore(ids[i]);
    }
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].timerId >= 0) {
        clearTimeout(entries[i].timerId);
      }
      entries[i].resolve(entries[i].isRead ? readResult : writeResult);
    }
  }

  static cancelAllPending(reason: string): number {
    const cancelIds: number[] = [];
    LindoDiscourseClient.pendingAsync.forEach((entry: PendingAsyncInvoker, id: number) => {
      if (entry.cmd !== 'site_verify') {
        cancelIds.push(id);
      }
    });
    const isSessionSwitch: boolean =
      reason === 'login_succeeded' || reason === 'owner_changed' || reason.includes('session');
    const readResult: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: isSessionSwitch ? 'stale_session' : 'aborted',
      errorMessageZh: isSessionSwitch ? '账号已切换，请求已取消' : '请求已取消',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
    const writeResult: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: isSessionSwitch ? 'stale_session' : 'unconfirmed',
      errorMessageZh: isSessionSwitch
        ? '账号已切换，提交结果暂未确认，请先刷新核对后再操作'
        : '请求已中断，提交结果暂未确认，请先刷新核对后再操作',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
    for (let i = 0; i < cancelIds.length; i++) {
      const id: number = cancelIds[i];
      const entry: PendingAsyncInvoker | undefined = LindoDiscourseClient.pendingAsync.get(id);
      if (entry !== undefined) {
        LindoDiscourseClient.pendingAsync.delete(id);
        if (entry.timerId >= 0) {
          clearTimeout(entry.timerId);
        }
        LindoCoreBridge.cancelCore(id);
        entry.resolve(entry.isRead ? readResult : writeResult);
      }
    }
    return cancelIds.length;
  }

  static cancelPendingBackgroundReads(_reason: string): number {
    const cancelIds: number[] = [];
    LindoDiscourseClient.pendingAsync.forEach((entry: PendingAsyncInvoker, id: number) => {
      if (entry.isBackground && entry.isRead && entry.cmd !== 'site_verify') {
        cancelIds.push(id);
      }
    });
    const result: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: 'app_paused',
      errorMessageZh: '应用处于后台，后台请求已暂停',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
    for (let i = 0; i < cancelIds.length; i++) {
      const id: number = cancelIds[i];
      const entry: PendingAsyncInvoker | undefined = LindoDiscourseClient.pendingAsync.get(id);
      if (entry !== undefined) {
        LindoDiscourseClient.pendingAsync.delete(id);
        if (entry.timerId >= 0) {
          clearTimeout(entry.timerId);
        }
        LindoCoreBridge.cancelCore(id);
        entry.resolve(result);
      }
    }
    return cancelIds.length;
  }

  static reapStalePending(pauseMs: number): number {
    if (pauseMs < 15_000) {
      return 0;
    }
    const nowMs: number = Date.now();
    const staleIds: number[] = [];
    LindoDiscourseClient.pendingAsync.forEach((entry: PendingAsyncInvoker, id: number) => {
      if (entry.cmd === 'site_verify') {
        return;
      }
      const ageMs: number = nowMs - entry.createdAtMs;
      const maxAgeMs: number = (entry.isRead || entry.isBackground) ? 12_000 : 20_000;
      if (ageMs >= maxAgeMs) {
        staleIds.push(id);
      }
    });
    const readResult: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: 'stale_after_pause',
      errorMessageZh: '请求在后台休眠期间已过期',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
    const writeResult: DiscourseCallResult = {
      ok: false,
      data: null,
      errorCode: 'unconfirmed',
      errorMessageZh: '请求在后台休眠期间已中断，提交结果暂未确认，请先刷新核对后再操作',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
    for (let i = 0; i < staleIds.length; i++) {
      const id: number = staleIds[i];
      const entry: PendingAsyncInvoker | undefined = LindoDiscourseClient.pendingAsync.get(id);
      if (entry !== undefined) {
        LindoDiscourseClient.pendingAsync.delete(id);
        if (entry.timerId >= 0) {
          clearTimeout(entry.timerId);
        }
        LindoCoreBridge.cancelCore(id);
        entry.resolve(entry.isRead ? readResult : writeResult);
      }
    }
    return staleIds.length;
  }

  static handleAsyncCoreEvent(callId: number, eventOrError: string | null, payloadJson: string): boolean {
    if (callId <= 0) {
      return false;
    }
    const pending: PendingAsyncInvoker | undefined = LindoDiscourseClient.pendingAsync.get(callId);
    if (!pending) {
      return false;
    }
    LindoDiscourseClient.pendingAsync.delete(callId);
    if (pending.timerId >= 0) {
      clearTimeout(pending.timerId);
    }
    if (eventOrError !== null && eventOrError.length > 0) {
      pending.resolve(LindoDiscourseClient.parseErrorText(eventOrError));
      return true;
    }
    try {
      const emptyObj: Record<string, Object> = {};
      const parsed: Object = payloadJson.trim().length > 0 ? (JSON.parse(payloadJson) as Object) : emptyObj;
      pending.resolve({
        ok: true,
        data: parsed,
        errorCode: '',
        errorMessageZh: '',
        status: 200,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      });
    } catch (_e) {
      pending.resolve({
        ok: false,
        data: null,
        errorCode: 'parse_error',
        errorMessageZh: '解析响应数据失败',
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      });
    }
    return true;
  }

  static callPure(op: string, params: Record<string, Object>): DiscourseCallResult {
    const purePayload: Record<string, Object> = {};
    purePayload['scope'] = LindoDiscourseClient.SCOPE;
    purePayload['op'] = op;
    purePayload['params'] = params;
    const raw: string = LindoCoreBridge.callSync(
      'ug_discourse_step',
      JSON.stringify(purePayload)
    );
    if (raw.trim().length === 0) {
      return {
        ok: false,
        data: null,
        errorCode: 'native_unavailable',
        errorMessageZh: '原生核心库未加载，请重启应用后重试',
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    return LindoDiscourseClient.decodeSyncStepDone(raw);
  }

  static async call(
    op: string,
    params: Record<string, Object>,
    fallbackExecutor?: DiscourseHttpExecutor
  ): Promise<DiscourseCallResult> {
    if (LindoDiscourseClient.asyncCoreReady) {
      return LindoDiscourseClient.invokeRustAsync(op, params);
    }
    let stepState: Object | null = null;
    let lastReply: DiscourseHttpReply | null = null;
    let lastBatchReplies: DiscourseHttpReply[] | null = null;
    for (let step = 0; step < LindoDiscourseClient.MAX_STEPS; step++) {
      const payload: Record<string, Object> = {};
      payload['scope'] = LindoDiscourseClient.SCOPE;
      payload['op'] = op;
      payload['params'] = params;
      if (stepState !== null) {
        payload['stepState'] = stepState;
      }
      if (lastReply !== null) {
        payload['httpResponse'] = lastReply as Object;
      }
      if (lastBatchReplies !== null) {
        payload['httpResponses'] = lastBatchReplies as Object;
      }
      const raw: string = LindoCoreBridge.callSync('ug_discourse_step', JSON.stringify(payload));
      if (raw.trim().length === 0) {
        return {
          ok: false,
          data: null,
          errorCode: 'native_unavailable',
          errorMessageZh: '原生核心库未加载，请重启应用后重试',
          status: 0,
          retryable: false,
          isChallenge: false,
          isUnauthenticated: false,
        };
      }
      const outer: Record<string, Object> | null = LindoDiscourseClient.parseJsonRecord(raw);
      if (outer === null || !readBool(outer, 'ok', false)) {
        return {
          ok: false,
          data: null,
          errorCode: 'native_error',
          errorMessageZh: readStr(outer, 'error', '原生核心执行失败'),
          status: 0,
          retryable: false,
          isChallenge: false,
          isUnauthenticated: false,
        };
      }
      const val: Record<string, Object> | null = asRecord(outer['value']);
      const action: string = readStr(val, 'action', '');
      if (action === 'done') {
        return {
          ok: true,
          data: val !== null ? (val['data'] ?? null) : null,
          errorCode: '',
          errorMessageZh: '',
          status: 200,
          retryable: false,
          isChallenge: false,
          isUnauthenticated: false,
        };
      }
      if (action === 'error') {
        return LindoDiscourseClient.decodeErrorRecord(asRecord(val !== null ? val['error'] : null));
      }
      if (action === 'http') {
        if (!fallbackExecutor) {
          return {
            ok: false,
            data: null,
            errorCode: 'transport_unavailable',
            errorMessageZh: '网络传输通道尚未就绪',
            status: 0,
            retryable: true,
            isChallenge: false,
            isUnauthenticated: false,
          };
        }
        const reqRec: Record<string, Object> | null = asRecord(val !== null ? val['request'] : null);
        if (reqRec === null) {
          return {
            ok: false,
            data: null,
            errorCode: 'invalid_request',
            errorMessageZh: '请求参数构造异常',
            status: 0,
            retryable: false,
            isChallenge: false,
            isUnauthenticated: false,
          };
        }
        stepState = val !== null ? (val['nextState'] ?? null) : null;
        lastBatchReplies = null;
        const replyPromise: Promise<DiscourseHttpReply> = fallbackExecutor(LindoDiscourseClient.decodeRequestSpec(reqRec));
        lastReply = await replyPromise;
        continue;
      }
      if (action === 'httpBatch') {
        if (!fallbackExecutor) {
          return {
            ok: false,
            data: null,
            errorCode: 'transport_unavailable',
            errorMessageZh: '网络传输通道尚未就绪',
            status: 0,
            retryable: true,
            isChallenge: false,
            isUnauthenticated: false,
          };
        }
        const rawList: Object = val !== null ? (val['requests'] ?? []) : [];
        const reqItems: Object[] = Array.isArray(rawList) ? (rawList as Object[]) : [];
        const specs: DiscourseHttpSpec[] = [];
        for (let i = 0; i < reqItems.length; i++) {
          const rec: Record<string, Object> | null = asRecord(reqItems[i]);
          if (rec !== null) {
            specs.push(LindoDiscourseClient.decodeRequestSpec(rec));
          }
        }
        stepState = val !== null ? (val['nextState'] ?? null) : null;
        lastReply = null;
        const promises: Array<Promise<DiscourseHttpReply>> = [];
        for (let i = 0; i < specs.length; i++) {
          promises.push(fallbackExecutor(specs[i]));
        }
        lastBatchReplies = await Promise.all(promises);
        continue;
      }
      break;
    }
    return {
      ok: false,
      data: null,
      errorCode: 'step_limit',
      errorMessageZh: '请求步骤超过上限',
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
  }

  static clearCache(all: boolean = false): void {
    const clearPayload: Record<string, Object> = {};
    clearPayload['scope'] = LindoDiscourseClient.SCOPE;
    clearPayload['all'] = all;
    LindoCoreBridge.callSync(
      'ug_discourse_cache_clear',
      JSON.stringify(clearPayload)
    );
  }

  static normalizeShortUploadKey(raw: string): string {
    const args: Record<string, Object> = {};
    args['url'] = raw;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('normalize_short_upload_key', args);
    if (!res.ok) {
      return '';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readStr(rec, 'key', '');
  }

  static translateNotificationMessage(raw: string): string {
    const args: Record<string, Object> = {};
    args['raw'] = raw;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('translate_notification_message', args);
    if (!res.ok) {
      return '';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readStr(rec, 'text', '');
  }

  static formatNotificationGroupSummary(notificationType: number, groupName: string, count: number): string {
    const args: Record<string, Object> = {};
    args['notificationType'] = notificationType;
    args['groupName'] = groupName;
    args['count'] = count;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('format_notification_group_summary', args);
    if (!res.ok) {
      return '';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readStr(rec, 'text', '');
  }

  static normalizeNotificationsLoadMoreUrl(raw: string): string {
    const args: Record<string, Object> = {};
    args['url'] = raw;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('normalize_notifications_load_more', args);
    if (!res.ok) {
      return '';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readStr(rec, 'url', '');
  }

  static buildCustomRangeQuery(
    afterDate: string,
    beforeDate: string,
    orderBy: string = 'likes',
    categorySlug: string = '',
    tag: string = ''
  ): string {
    const params: Record<string, Object> = {};
    params['afterDate'] = afterDate;
    params['beforeDate'] = beforeDate;
    params['orderBy'] = orderBy;
    if (categorySlug.trim().length > 0) {
      params['categorySlug'] = categorySlug;
    }
    if (tag.trim().length > 0) {
      params['tag'] = tag;
    }
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('build_custom_range_query', params);
    if (!res.ok) {
      throw new Error(res.errorMessageZh.length > 0 ? res.errorMessageZh : '自定义日期范围格式无效');
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const q: string = readStr(rec, 'query', '');
    if (q.length === 0) {
      throw new Error('自定义日期范围格式无效');
    }
    return q;
  }

  static extractInlineUserTerm(query: string): string {
    const args: Record<string, Object> = {};
    args['query'] = query;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('extract_inline_user_term', args);
    if (!res.ok) {
      return '';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readStr(rec, 'term', '');
  }

  static localizeSmallActionCode(actionCode: string): string {
    const args: Record<string, Object> = {};
    args['actionCode'] = actionCode;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('localize_small_action_code', args);
    if (!res.ok) {
      return '系统状态变更';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const label: string = readStr(rec, 'label', '');
    return label.length > 0 ? label : '系统状态变更';
  }

  static normalizePmRecipients(recipients: string): string {
    const args: Record<string, Object> = {};
    args['recipients'] = recipients;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('normalize_pm_recipients', args);
    if (!res.ok) {
      return '';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readStr(rec, 'recipients', '');
  }

  static classifyBoostError(rawError: string): string {
    const args: Record<string, Object> = {};
    args['rawError'] = rawError;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('classify_boost_error', args);
    if (!res.ok) {
      return rawError.trim().length > 0 ? rawError.trim() : '发送短评失败，请稍后重试';
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const msg: string = readStr(rec, 'messageZh', '');
    return msg.length > 0 ? msg : '发送短评失败，请稍后重试';
  }

  static resolveTopicReplyCost(apiReplyCost: number, tags: string[], opPostCookedHtml: string): number {
    const args: Record<string, Object> = {};
    if (apiReplyCost > 0) {
      args['apiReplyCost'] = apiReplyCost;
    }
    args['tags'] = tags;
    if (opPostCookedHtml.length > 0) {
      args['opPostCookedHtml'] = opPostCookedHtml;
    }
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('resolve_topic_reply_cost', args);
    if (!res.ok) {
      return apiReplyCost > 0 ? apiReplyCost : 0;
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    return readNum(rec, 'replyCost', 0);
  }

  static extractNewTailIds(loadedPostIds: number[], candidatePostIds: number[], batchLimit: number = 20): number[] {
    const args: Record<string, Object> = {};
    args['loadedPostIds'] = loadedPostIds;
    args['candidatePostIds'] = candidatePostIds;
    args['batchLimit'] = batchLimit;
    const res: DiscourseCallResult = LindoDiscourseClient.callPure('extract_new_tail_ids', args);
    if (!res.ok) {
      return [];
    }
    const rec: Record<string, Object> | null = asRecord(res.data);
    const raw: Object = rec !== null ? (rec['newIds'] ?? []) : [];
    if (!Array.isArray(raw)) {
      return [];
    }
    const out: number[] = [];
    for (let i = 0; i < raw.length; i++) {
      const n: number = Number(raw[i]);
      if (Number.isFinite(n) && n > 0) {
        out.push(n);
      }
    }
    return out;
  }

  static invokeCoreAsync(
    cmd: string,
    args: Record<string, Object>,
    timeoutMs?: number,
    isBackground: boolean = false,
    isRead: boolean = false,
    onRegisterCancel?: (cancelFn: () => void) => void
  ): Promise<DiscourseCallResult> {
    const callId: number = LindoDiscourseClient.nextCallId++;
    const effectiveTimeoutMs: number = (timeoutMs !== undefined && timeoutMs > 0)
      ? timeoutMs
      : LindoDiscourseClient.defaultTimeoutForCommand(cmd);
    return new Promise<DiscourseCallResult>((resolve) => {
      const timerId: number = setTimeout(() => {
        const timedOut: PendingAsyncInvoker | undefined = LindoDiscourseClient.pendingAsync.get(callId);
        if (timedOut) {
          LindoDiscourseClient.pendingAsync.delete(callId);
          // C6: Propagate cancellation into Rust BridgeEngine so PriorityGate slots & JS AbortController release immediately.
          LindoCoreBridge.cancelCore(callId);
          timedOut.resolve({
            ok: false,
            data: null,
            errorCode: timedOut.isRead ? 'timeout' : 'unconfirmed',
            errorMessageZh: timedOut.isRead
              ? '请求超时，请稍后重试'
              : '请求超时，提交结果暂未确认，请先刷新核对后再操作',
            status: 0,
            retryable: false,
            isChallenge: false,
            isUnauthenticated: false,
          });
        }
      }, effectiveTimeoutMs);
      LindoDiscourseClient.pendingAsync.set(callId, {
        cmd,
        createdAtMs: Date.now(),
        isBackground,
        isRead,
        resolve,
        timerId,
      });
      if (onRegisterCancel !== undefined) {
        onRegisterCancel(() => {
          const cancelled: PendingAsyncInvoker | undefined = LindoDiscourseClient.pendingAsync.get(callId);
          if (cancelled !== undefined) {
            LindoDiscourseClient.pendingAsync.delete(callId);
            if (cancelled.timerId >= 0) {
              clearTimeout(cancelled.timerId);
            }
            LindoCoreBridge.cancelCore(callId);
            cancelled.resolve({
              ok: false,
              data: null,
              errorCode: 'aborted',
              errorMessageZh: '请求已取消',
              status: 0,
              retryable: false,
              isChallenge: false,
              isUnauthenticated: false,
            });
          }
        });
      }
      const rc: number = LindoCoreBridge.invokeCore(
        callId,
        cmd,
        JSON.stringify(args)
      );
      if (rc < 0) {
        LindoDiscourseClient.pendingAsync.delete(callId);
        clearTimeout(timerId);
        resolve({
          ok: false,
          data: null,
          errorCode: 'invoke_failed',
          errorMessageZh: '原生引擎调用失败',
          status: 0,
          retryable: true,
          isChallenge: false,
          isUnauthenticated: false,
        });
      }
    });
  }

  private static invokeRustAsync(op: string, params: Record<string, Object>): Promise<DiscourseCallResult> {
    const scopedParams: Record<string, Object> = {};
    scopedParams['scope'] = LindoDiscourseClient.SCOPE;
    const keys: string[] = Object.keys(params);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      scopedParams[k] = params[k];
    }
    const callArgs: Record<string, Object> = {};
    callArgs['op'] = op;
    callArgs['params'] = scopedParams;
    const isImplicitBg: boolean =
      op === 'record_template_use' ||
      op === 'send_topic_timings' ||
      (op === 'save_cloud_draft' && params['background'] !== false) ||
      (op === 'fetch_cloud_draft_by_key' && params['background'] !== false);
    const isBg: boolean = readBool(params, 'background', false) || isImplicitBg;
    const isRead: boolean = LindoDiscourseClient.isReadOnlyOp(op, params);
    const timeoutMs: number | undefined = isRead ? undefined : LindoDiscourseClient.ASYNC_WRITE_INVOKE_TIMEOUT_MS;
    return LindoDiscourseClient.invokeCoreAsync('discourse_call', callArgs, timeoutMs, isBg, isRead);
  }

  private static decodeSyncStepDone(raw: string): DiscourseCallResult {
    const outer: Record<string, Object> | null = LindoDiscourseClient.parseJsonRecord(raw);
    if (outer === null || !readBool(outer, 'ok', false)) {
      return {
        ok: false,
        data: null,
        errorCode: 'native_error',
        errorMessageZh: readStr(outer, 'error', '原生核心执行失败'),
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    const val: Record<string, Object> | null = asRecord(outer['value']);
    if (readStr(val, 'action', '') === 'done') {
      return {
        ok: true,
        data: val !== null ? (val['data'] ?? null) : null,
        errorCode: '',
        errorMessageZh: '',
        status: 200,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    return LindoDiscourseClient.decodeErrorRecord(asRecord(val !== null ? val['error'] : null));
  }

  static normalizeFormEntries(form: Record<string, string> | null): DiscourseFormEntry[] {
    if (form === null) {
      return [];
    }
    const keys: string[] = Object.keys(form);
    const tagged: Array<[string, number, string]> = [];
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const v: string = form[k] ?? '';
      const bracketIdx: number = k.indexOf('[');
      if (bracketIdx > 0 && k.endsWith(']')) {
        const base: string = k.slice(0, bracketIdx);
        const idxStr: string = k.slice(bracketIdx + 1, k.length - 1);
        const idxNum: number = Number(idxStr);
        if (
          (base === 'tags' ||
            base === 'options' ||
            base === 'post_ids' ||
            base === 'short_urls' ||
            base === 'target_usernames' ||
            base === 'upload_ids' ||
            base === 'uploads' ||
            base === 'usernames') &&
          /^\d+$/.test(idxStr) &&
          Number.isFinite(idxNum)
        ) {
          tagged.push([base + '[]', idxNum, v]);
          continue;
        }
      }
      tagged.push([k, 0, v]);
    }
    tagged.sort((a: [string, number, string], b: [string, number, string]): number => {
      if (a[0] < b[0]) return -1;
      if (a[0] > b[0]) return 1;
      return a[1] - b[1];
    });
    const out: DiscourseFormEntry[] = [];
    for (let i = 0; i < tagged.length; i++) {
      out.push({ key: tagged[i][0], value: tagged[i][2] });
    }
    return out;
  }

  private static decodeRequestSpec(reqRec: Record<string, Object>): DiscourseHttpSpec {
    const formRec: Record<string, Object> | null = asRecord(reqRec['form']);
    let form: Record<string, string> | null = null;
    if (formRec !== null) {
      form = {};
      const fKeys: string[] = Object.keys(formRec);
      for (let i = 0; i < fKeys.length; i++) {
        form[fKeys[i]] = String(formRec[fKeys[i]] ?? '');
      }
    }
    const hdrRec: Record<string, Object> | null = asRecord(reqRec['headers']);
    const headers: Record<string, string> = {};
    if (hdrRec !== null) {
      const hKeys: string[] = Object.keys(hdrRec);
      for (let i = 0; i < hKeys.length; i++) {
        headers[hKeys[i]] = String(hdrRec[hKeys[i]] ?? '');
      }
    }
    const rawJsonBody: string = readStr(reqRec, 'jsonBody', '');
    return {
      method: readStr(reqRec, 'method', 'GET'),
      url: readStr(reqRec, 'url', ''),
      form,
      formEntries: LindoDiscourseClient.normalizeFormEntries(form),
      jsonBody: rawJsonBody.length > 0 ? rawJsonBody : null,
      headers,
      isBackground: readBool(reqRec, 'isBackground', false),
      isWrite: readBool(reqRec, 'isWrite', false),
      preserveFailure: readBool(reqRec, 'preserveFailure', true),
      operationTag: readStr(reqRec, 'operationTag', ''),
    };
  }

  private static decodeErrorRecord(err: Record<string, Object> | null): DiscourseCallResult {
    const rateLimitedRaw: number = readNum(err, 'rateLimitedMs', 0);
    return {
      ok: false,
      data: null,
      errorCode: readStr(err, 'code', 'unknown'),
      errorMessageZh: readStr(err, 'messageZh', '请求失败，请稍后重试'),
      status: readNum(err, 'status', 0),
      retryable: readBool(err, 'retryable', false),
      isChallenge: readBool(err, 'isChallenge', false),
      isUnauthenticated: readBool(err, 'isUnauthenticated', false),
      rateLimitedMs: rateLimitedRaw > 0 ? rateLimitedRaw : undefined,
    };
  }

  private static parseErrorText(raw: string): DiscourseCallResult {
    const rec: Record<string, Object> | null = LindoDiscourseClient.parseJsonRecord(raw);
    if (rec !== null && readStr(rec, 'code', '').length > 0) {
      return LindoDiscourseClient.decodeErrorRecord(rec);
    }
    const trimmed: string = raw.trim();
    const isChallengeText: boolean =
      trimmed.includes('请先完成') ||
      trimmed.includes('站点验证') ||
      trimmed.includes('安全验证') ||
      trimmed.includes('[CF_MITIGATED:challenge]');
    if (isChallengeText) {
      return {
        ok: false,
        data: null,
        errorCode: 'challenge',
        errorMessageZh: trimmed,
        status: 403,
        retryable: false,
        isChallenge: true,
        isUnauthenticated: false,
      };
    }
    if (trimmed.includes('账号已切换') || trimmed.includes('会话已切换')) {
      return {
        ok: false,
        data: null,
        errorCode: 'stale_session',
        errorMessageZh: trimmed,
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    if (trimmed.includes('登录状态暂时无法确认')) {
      return {
        ok: false,
        data: null,
        errorCode: 'session_uncertain',
        errorMessageZh: trimmed,
        status: 0,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    const isAuthText: boolean =
      trimmed.includes('登录状态已失效') ||
      trimmed.includes('登录态已失效') ||
      trimmed.includes('未登录');
    if (isAuthText) {
      return {
        ok: false,
        data: null,
        errorCode: 'unauthenticated',
        errorMessageZh: trimmed,
        status: 403,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: true,
      };
    }
    if (trimmed.includes('请求过于频繁')) {
      return {
        ok: false,
        data: null,
        errorCode: 'rate_limited',
        errorMessageZh: trimmed,
        status: 429,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
      };
    }
    return {
      ok: false,
      data: null,
      errorCode: 'error',
      errorMessageZh: raw,
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
    };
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
