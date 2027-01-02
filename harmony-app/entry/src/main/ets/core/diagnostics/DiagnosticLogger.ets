import { hilog } from '@kit.PerformanceAnalysisKit';
import { FeatureLinks } from '../links/FeatureLinks';

export type LogLevel = 'INFO' | 'WARN' | 'ERROR' | 'CRASH';
export type DiagnosticTimeRangeKey = 'ALL' | 'HOUR' | 'SIX_HOURS' | 'DAY' | 'WEEK' | 'MONTH';

export class DiagnosticTimeRangeSpec {
  readonly key: DiagnosticTimeRangeKey;
  readonly hours: number;
  readonly label: string;

  constructor(key: DiagnosticTimeRangeKey, hours: number, label: string) {
    this.key = key;
    this.hours = hours;
    this.label = label;
  }
}

export const DIAGNOSTIC_TIME_RANGES: DiagnosticTimeRangeSpec[] = [
  new DiagnosticTimeRangeSpec('ALL', 0, '全部时间'),
  new DiagnosticTimeRangeSpec('HOUR', 1, '近 1 小时'),
  new DiagnosticTimeRangeSpec('SIX_HOURS', 6, '近 6 小时'),
  new DiagnosticTimeRangeSpec('DAY', 24, '近 24 小时'),
  new DiagnosticTimeRangeSpec('WEEK', 168, '近 7 天'),
  new DiagnosticTimeRangeSpec('MONTH', 720, '近 30 天')
];

export function diagnosticRangeHours(range: DiagnosticTimeRangeKey): number {
  for (let i = 0; i < DIAGNOSTIC_TIME_RANGES.length; i++) {
    if (DIAGNOSTIC_TIME_RANGES[i].key === range) {
      return DIAGNOSTIC_TIME_RANGES[i].hours;
    }
  }
  return 0;
}

export function diagnosticRangeIncludes(
  range: DiagnosticTimeRangeKey,
  timestampMs: number,
  nowMs: number = Date.now()
): boolean {
  if (range === 'ALL') {
    return true;
  }
  const hours: number = diagnosticRangeHours(range);
  if (hours <= 0) {
    return true;
  }
  const lowerBound: number = nowMs - hours * 3_600_000;
  return timestampMs >= lowerBound && timestampMs <= nowMs;
}

export class DiagnosticEntry {
  timestamp: string;
  timestampMs: number;
  level: LogLevel;
  category: string;
  tag: string;
  message: string;

  constructor(
    timestamp: string,
    level: LogLevel,
    category: string,
    tag: string,
    message: string,
    timestampMs: number = Date.now()
  ) {
    this.timestamp = timestamp;
    this.timestampMs = timestampMs;
    this.level = level;
    this.category = category;
    this.tag = tag;
    this.message = message;
  }

  formatLine(): string {
    return '[' + this.timestamp + '] [' + this.level + '] [' + this.category + '/' + this.tag + '] ' + this.message;
  }
}

class HttpTrafficSample {
  timestampMs: number;
  method: string;
  normPath: string;
  statusCode: number;
  elapsedMs: number;
  transport: string;
  isChallenge: boolean;
  background: boolean;

  constructor(
    timestampMs: number,
    method: string,
    normPath: string,
    statusCode: number,
    elapsedMs: number,
    transport: string,
    isChallenge: boolean,
    background: boolean
  ) {
    this.timestampMs = timestampMs;
    this.method = method;
    this.normPath = normPath;
    this.statusCode = statusCode;
    this.elapsedMs = elapsedMs;
    this.transport = transport;
    this.isChallenge = isChallenge;
    this.background = background;
  }
}

export type AvatarSource = 'memory' | 'disk' | 'network' | 'shared' | 'local';

// Only timings and coarse source labels are kept. No URL, account ID or username.
export class AvatarTiming {
  source: AvatarSource = 'network';
  networkAttempts: number = 0;
  decoded: boolean = false;
  completedAt: number = 0;
  queueMs: number = 0;
  networkMs: number = 0;
  diskMs: number = 0;
  decodeMs: number = 0;
}

class AvatarSample {
  time: number = Date.now();
  timing: AvatarTiming;
  totalMs: number;
  renderMs: number;
  success: boolean;

  constructor(timing: AvatarTiming, totalMs: number, renderMs: number, success: boolean) {
    this.timing = timing;
    this.totalMs = Math.max(0, totalMs);
    this.renderMs = Math.max(0, renderMs);
    this.success = success;
  }
}

class MediaTrafficSample {
  timestampMs: number;
  statusCode: number;
  elapsedMs: number;
  route: string;

  constructor(timestampMs: number, statusCode: number, elapsedMs: number, route: string) {
    this.timestampMs = timestampMs;
    this.statusCode = statusCode;
    this.elapsedMs = elapsedMs;
    this.route = route;
  }
}

class BreadcrumbEntry {
  timestampMs: number;
  timestampIso: string;
  tag: string;
  action: string;

  constructor(timestampMs: number, timestampIso: string, tag: string, action: string) {
    this.timestampMs = timestampMs;
    this.timestampIso = timestampIso;
    this.tag = tag;
    this.action = action;
  }
}

/**
 * 脱敏诊断日志环形缓冲区：自动清除 Cookie / Token / JWT / Email / 搜索词等敏感信息后再落内存/导出。
 * v1.1.61 对齐 Android `LinDoDiagnosticLogger`：1500 条缓冲、120 样本 HTTP 流量环、4s 慢请求告警、40 条面包屑、
 * Turnstile/子资源噪音过滤、连续重复行折叠 `(×N)` 与崩溃上下文面包屑附带。
 */
export class DiagnosticLogger {
  static readonly DEFAULT_APP_VERSION_NAME: string = '1.2.8-beta.2';
  static readonly DEFAULT_APP_BUILD: number = 271;
  private static runtimeVersionName: string = DiagnosticLogger.DEFAULT_APP_VERSION_NAME;
  private static runtimeBuildNumber: number = DiagnosticLogger.DEFAULT_APP_BUILD;
  private static readonly DOMAIN: number = 0x1D00;
  private static readonly MAX_ENTRIES: number = 1500;
  private static readonly SLOW_HTTP_WARN_MS: number = 4000;
  private static readonly MAX_TRAFFIC_SAMPLES: number = 120;
  private static readonly MAX_MEDIA_SAMPLES: number = 160;
  private static readonly MAX_BREADCRUMBS: number = 40;
  private static readonly TURNSTILE_CONSOLE_PROBE_RE: RegExp = /%c%[do]\b/i;
  private static readonly SAFE_TELEMETRY_QUERY_KEYS: string[] = ['page', 'period', 'filter', 'order'];
  private static readonly SAFE_TELEMETRY_QUERY_VAL_RE: RegExp = /^[a-zA-Z0-9_-]{1,24}$/;
  private static entries: DiagnosticEntry[] = [];
  private static trafficRing: HttpTrafficSample[] = [];
  private static avatarRing: AvatarSample[] = [];
  private static avatarWork: AvatarTiming[] = [];
  private static mediaRing: MediaTrafficSample[] = [];
  private static breadcrumbs: BreadcrumbEntry[] = [];
  private static lastBreadcrumbKey: string = '';
  private static lastBreadcrumbAtMs: number = 0;
  private static uiStateSnapshotProvider: (() => string) | null = null;
  private static guardStateSnapshotProvider: ((nowMs: number) => string) | null = null;
  private static timingsSyncSnapshotProvider: ((nowMs: number) => string) | null = null;

  static setUiStateSnapshotProvider(provider: (() => string) | null): void {
    DiagnosticLogger.uiStateSnapshotProvider = provider;
  }

  static setRuntimeVersion(versionName: string, buildNumber: number): void {
    const cleanVer: string = versionName.trim();
    if (cleanVer.length > 0) {
      DiagnosticLogger.runtimeVersionName = cleanVer;
    }
    if (Number.isFinite(buildNumber) && buildNumber > 0) {
      const normalizedBuild: number = buildNumber >= 1_000_000 ? (buildNumber % 1000) : Math.floor(buildNumber);
      if (normalizedBuild > 0) {
        DiagnosticLogger.runtimeBuildNumber = normalizedBuild;
      }
    }
  }

  static getRuntimeVersionLabel(): string {
    return 'v' + DiagnosticLogger.runtimeVersionName + ' build ' + DiagnosticLogger.runtimeBuildNumber.toString();
  }

  static setGuardStateSnapshotProvider(provider: ((nowMs: number) => string) | null): void {
    DiagnosticLogger.guardStateSnapshotProvider = provider;
  }

  static setTimingsSyncSnapshotProvider(provider: ((nowMs: number) => string) | null): void {
    DiagnosticLogger.timingsSyncSnapshotProvider = provider;
  }

  static isNoisyWebViewConsoleError(sourceHost: string, message: string): boolean {
    const host: string = sourceHost.trim().toLowerCase();
    const msg: string = message.trim();
    if (msg.length === 0) {
      return true;
    }
    const lowerMsg: string = msg.toLowerCase();
    if (lowerMsg.startsWith('[report only]')) {
      return true;
    }
    const isCfOrInline: boolean = host === 'challenges.cloudflare.com' ||
      host.endsWith('.cloudflare.com') ||
      host === 'inline' ||
      host.length === 0;
    if (isCfOrInline && (
      lowerMsg.includes('font-size:0') ||
      lowerMsg.includes('color:transparent') ||
      DiagnosticLogger.TURNSTILE_CONSOLE_PROBE_RE.test(msg)
    )) {
      return true;
    }
    if (lowerMsg.includes('cdn-cgi/challenge-platform') && (
      lowerMsg.includes('font-size:0') ||
      DiagnosticLogger.TURNSTILE_CONSOLE_PROBE_RE.test(msg)
    )) {
      return true;
    }
    return false;
  }

  static isBenignModalHttpError(host: string, path: string, statusCode: number, isMainFrame: boolean): boolean {
    if (isMainFrame) {
      return false;
    }
    const cleanHost: string = host.trim().toLowerCase();
    const cleanPath: string = path.trim().toLowerCase();
    if (statusCode === 401 &&
      (cleanHost === 'challenges.cloudflare.com' || cleanHost.endsWith('.cloudflare.com')) &&
      cleanPath.includes('/pat/')) {
      return true;
    }
    if (statusCode === 404 &&
      (cleanPath.endsWith('/favicon.ico') || cleanPath === 'favicon.ico' || cleanPath.endsWith('.map'))) {
      return true;
    }
    if (statusCode === 403 &&
      (cleanHost === 'linux.do' || cleanHost.endsWith('.linux.do')) &&
      cleanPath.includes('/optimize-dict/') &&
      cleanPath.endsWith('.dict')) {
      return true;
    }
    return false;
  }

  static formatHttpResponseSnippet(statusCode: number, body: string, cfMitigated: string = ''): string {
    if (cfMitigated.toLowerCase().includes('challenge')) {
      return 'response: challenge_page';
    }
    if (statusCode === 401 || statusCode === 403 || statusCode === 429) {
      return 'status=' + statusCode.toString() + ' body=<omitted>';
    }
    const clean: string = DiagnosticLogger.sanitize(body).replace(/\s+/g, ' ').trim();
    if (clean.length === 0) {
      return '';
    }
    return 'status=' + statusCode.toString() + ' body=' + clean.slice(0, 240);
  }

  static secretTag(prefix: string, raw: string): string {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return prefix + '#none';
    }
    const hash64: bigint = FeatureLinks.fnv1a64('lindo-diag-salt:' + prefix + ':' + trimmed);
    const hex6: string = (hash64 & 0xffffffn).toString(16).padStart(6, '0');
    return prefix + '#' + hex6;
  }

  static sanitize(raw: string): string {
    if (raw.length === 0) {
      return '';
    }
    return FeatureLinks.redactLegacyHost(raw)
      .replace(/(\/session\/otp\/)[^\s/?#&"']+/gi, '$1[REDACTED]')
      .replace(/\/message-bus\/(?:[^/?#\s"']+\/)?poll\b/gi, '/message-bus/[REDACTED]/poll')
      .replace(
        /([?&](?:payload|oneTimePassword|one_time_password|public_key|nonce|api_key|user_api_key|token|csrf|password|secret|k|o|q|term|search|query|email|login|username)=)[^&#\s"']+/gi,
        '$1[REDACTED]'
      )
      .replace(
        /"(_t|_rt|authentication_data|_forum_session|cf_clearance|__cf_bm|cf_chl_2|cf_chl_prog|__cflb|__cfuvid|api_key|user_api_key|token|csrf|password|secret|one_time_password|oneTimePassword|payload|cookies)"\s*:\s*"[^"]*"/gi,
        '"$1":"[REDACTED]"'
      )
      .replace(
        /\b(_t|_rt|authentication_data|_forum_session|cf_clearance|__cf_bm|cf_chl_2|cf_chl_prog|__cflb|__cfuvid|api_key|User-Api-Key|X-CSRF-Token)\s*[:=]\s*[^\s;,&"']+/gi,
        '$1=[REDACTED]'
      )
      .replace(/\b(User-Api-Key|X-CSRF-Token|Authorization|Set-Cookie|Cookie)\s*:\s*[^\r\n]+/gi, '$1: [REDACTED]')
      .replace(/\b(Bearer)\s+[A-Za-z0-9._\-+/=]+/gi, '$1 [REDACTED]')
      .replace(/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, '[REDACTED_JWT]')
      .replace(/\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/g, '[REDACTED_EMAIL]');
  }

  static normalizePathForTelemetry(rawUrl: string): string {
    const trimmed: string = rawUrl.trim();
    const hIdx: number = trimmed.indexOf('#');
    const withoutHash: string = hIdx >= 0 ? trimmed.substring(0, hIdx) : trimmed;
    const qIdx: number = withoutHash.indexOf('?');
    const rawQuery: string = qIdx >= 0 ? withoutHash.substring(qIdx + 1) : '';
    let path: string = qIdx >= 0 ? withoutHash.substring(0, qIdx) : withoutHash;
    let hostPrefix: string = '';
    const schemeIdx: number = path.indexOf('://');
    if (schemeIdx >= 0) {
      const slashIdx: number = path.indexOf('/', schemeIdx + 3);
      const rawHost: string = (slashIdx >= 0 ? path.substring(schemeIdx + 3, slashIdx) : path.substring(schemeIdx + 3))
        .toLowerCase();
      const colonIdx: number = rawHost.indexOf(':');
      const cleanHost: string = colonIdx >= 0 ? rawHost.substring(0, colonIdx) : rawHost;
      if (cleanHost.length > 0 && cleanHost !== 'linux.do' && cleanHost !== 'www.linux.do') {
        hostPrefix = cleanHost;
      }
      path = slashIdx >= 0 ? path.substring(slashIdx) : '/';
    }
    if (path.length === 0) {
      path = '/';
    }
    let normalizedPath: string = path;
    if (/^\/message-bus\/(?:[^/]+\/)?poll$/i.test(path)) {
      normalizedPath = '/message-bus/{client}/poll';
    } else {
      const slugMatch: RegExpExecArray | null = /^\/t\/[^/]+\/(\d+)(?:\/(\d+))?(\.json)?$/i.exec(path);
      if (slugMatch !== null) {
        const hasPost: boolean = (slugMatch[2] ?? '').length > 0;
        const ext: string = slugMatch[3] ?? '';
        normalizedPath = hasPost ? ('/t/{id}/{post}' + ext) : ('/t/{id}' + ext);
      } else {
        const directMatch: RegExpExecArray | null = /^\/t\/(\d+)(?:\/(\d+))?(\.json)?$/i.exec(path);
        if (directMatch !== null) {
          const hasPost: boolean = (directMatch[2] ?? '').length > 0;
          const ext: string = directMatch[3] ?? '';
          normalizedPath = hasPost ? ('/t/{id}/{post}' + ext) : ('/t/{id}' + ext);
        } else {
          const userMatch: RegExpExecArray | null = /^\/(u|users)\/[^/]+(.*)$/i.exec(path);
          if (userMatch !== null) {
            const tail: string = (userMatch[2] ?? '').replace(/\/\d+(?=[/.]|$)/g, '/{n}');
            normalizedPath = '/u/{user}' + tail;
          } else {
            normalizedPath = path.replace(/\/\d+(?=[/.]|$)/g, '/{n}');
          }
        }
      }
    }

    let safeQuery: string = '';
    if (rawQuery.trim().length > 0) {
      const pairs: string[] = rawQuery.split('&');
      const kept: string[] = [];
      for (let i = 0; i < pairs.length && kept.length < 3; i++) {
        const pair: string = pairs[i];
        const eq: number = pair.indexOf('=');
        if (eq <= 0) {
          continue;
        }
        const k: string = pair.substring(0, eq).trim().toLowerCase();
        const v: string = pair.substring(eq + 1).trim();
        if (
          DiagnosticLogger.SAFE_TELEMETRY_QUERY_KEYS.includes(k) &&
          DiagnosticLogger.SAFE_TELEMETRY_QUERY_VAL_RE.test(v)
        ) {
          kept.push(k + '=' + v);
        }
      }
      if (kept.length > 0) {
        safeQuery = '?' + kept.join('&');
      }
    }
    return (hostPrefix + normalizedPath + safeQuery).slice(0, 96);
  }

  static recordBreadcrumb(tag: string, action: string): void {
    const cleanTag: string = tag.trim();
    const cleanAction: string = DiagnosticLogger.sanitize(action.trim());
    if (cleanTag.length === 0 || cleanAction.length === 0) {
      return;
    }
    const nowMs: number = Date.now();
    const dedupeKey: string = cleanTag + '|' + cleanAction;
    if (dedupeKey === DiagnosticLogger.lastBreadcrumbKey && (nowMs - DiagnosticLogger.lastBreadcrumbAtMs) < 500) {
      return;
    }
    DiagnosticLogger.lastBreadcrumbKey = dedupeKey;
    DiagnosticLogger.lastBreadcrumbAtMs = nowMs;
    const ts: string = DiagnosticLogger.formatClock(nowMs);
    DiagnosticLogger.breadcrumbs.push(new BreadcrumbEntry(nowMs, ts, cleanTag, cleanAction));
    if (DiagnosticLogger.breadcrumbs.length > DiagnosticLogger.MAX_BREADCRUMBS) {
      DiagnosticLogger.breadcrumbs.shift();
    }
  }

  static recordHttpObservation(
    method: string,
    url: string,
    statusCode: number,
    elapsedMs: number,
    transport: string,
    isChallenge: boolean,
    background: boolean
  ): void {
    const nowMs: number = Date.now();
    const normPath: string = DiagnosticLogger.normalizePathForTelemetry(url);
    DiagnosticLogger.trafficRing.push(new HttpTrafficSample(
      nowMs,
      method.toUpperCase(),
      normPath,
      statusCode,
      Math.max(0, elapsedMs),
      transport,
      isChallenge,
      background
    ));
    if (DiagnosticLogger.trafficRing.length > DiagnosticLogger.MAX_TRAFFIC_SAMPLES) {
      DiagnosticLogger.trafficRing.shift();
    }
    if (elapsedMs >= DiagnosticLogger.SLOW_HTTP_WARN_MS && !isChallenge && statusCode > 0) {
      DiagnosticLogger.warn(
        'NETWORK',
        'SlowHttp',
        method.toUpperCase() + ' ' + normPath + ' status=' + statusCode.toString() +
          ' elapsed=' + elapsedMs.toString() + 'ms transport=' + transport +
          (background ? ' bg=true' : '')
      );
    }
  }

  static recordHttpFailure(
    method: string,
    url: string,
    statusCode: number,
    elapsedMs: number,
    transport: string,
    detail: string,
    isChallenge: boolean,
    background: boolean
  ): void {
    const nowMs: number = Date.now();
    const normPath: string = DiagnosticLogger.normalizePathForTelemetry(url);
    DiagnosticLogger.trafficRing.push(new HttpTrafficSample(
      nowMs,
      method.toUpperCase(),
      normPath,
      statusCode,
      Math.max(0, elapsedMs),
      transport,
      isChallenge,
      background
    ));
    if (DiagnosticLogger.trafficRing.length > DiagnosticLogger.MAX_TRAFFIC_SAMPLES) {
      DiagnosticLogger.trafficRing.shift();
    }
    let trailSuffix: string = '';
    if (isChallenge || statusCode === 429 || statusCode === 403 || statusCode === 502 || statusCode <= 0) {
      const trail: string = DiagnosticLogger.formatRecentTrafficTrail(nowMs, 10_000, 8);
      if (trail.length > 0) {
        trailSuffix = ' last10s_requests=[' + trail + ']';
      }
    }
    DiagnosticLogger.warn(
      'NETWORK',
      'HttpFail',
      method.toUpperCase() + ' ' + normPath + ' status=' + statusCode.toString() +
        ' elapsed=' + elapsedMs.toString() + 'ms transport=' + transport +
        (isChallenge ? ' challenge=true' : '') + (background ? ' bg=true' : '') +
        (detail.length > 0 ? (' ' + detail) : '') + trailSuffix
    );
  }

  static recordAvatarWork(timing: AvatarTiming): void {
    timing.completedAt = Date.now();
    if (DiagnosticLogger.avatarWork.length >= DiagnosticLogger.MAX_MEDIA_SAMPLES) {
      DiagnosticLogger.avatarWork.shift();
    }
    DiagnosticLogger.avatarWork.push(timing);
  }

  static recordAvatar(timing: AvatarTiming, totalMs: number, renderMs: number, success: boolean): void {
    if (DiagnosticLogger.avatarRing.length >= DiagnosticLogger.MAX_MEDIA_SAMPLES) {
      DiagnosticLogger.avatarRing.shift();
    }
    DiagnosticLogger.avatarRing.push(new AvatarSample(timing, totalMs, renderMs, success));
  }

  private static summarizeAvatars(nowMs: number): string {
    const rows: AvatarSample[] = DiagnosticLogger.avatarRing.filter((s: AvatarSample) => nowMs - s.time <= 60000);
    if (rows.length === 0) {
      return '';
    }
    const ok = rows.filter((s: AvatarSample) => s.success);
    const totals: number[] = ok.map((s: AvatarSample) => s.totalMs).sort((a: number, b: number) => a - b);
    const files = DiagnosticLogger.avatarWork.filter((t: AvatarTiming) => nowMs - t.completedAt <= 60000);
    const network = files.filter((t: AvatarTiming) => t.networkAttempts > 0);
    const decoded = files.filter((t: AvatarTiming) => t.decoded);
    let requests = 0;
    let elapsed = 0;
    for (const timing of network) {
      requests += timing.networkAttempts;
      elapsed += timing.networkMs;
    }
    const avg = (values: number[]): string => {
      if (values.length === 0) {
        return '-';
      }
      let sum: number = 0;
      for (const value of values) {
        sum += value;
      }
      return Math.round(sum / values.length).toString();
    };
    const count = (src: AvatarSource): number => rows.filter((s: AvatarSample) => s.timing.source === src).length;
    return 'ok=' + ok.length + '/' + rows.length + ' memory=' + count('memory') + ' disk=' + count('disk') +
      ' net=' + requests + ' decoded=' + decoded.length + ' shared=' + count('shared') + ' local=' + count('local') +
      ' totalP95Ms=' + (totals.length > 0 ? totals[Math.ceil(totals.length * 0.95) - 1].toString() : '-') +
      ' avgMs[queue=' + avg(network.map((t: AvatarTiming) => t.queueMs)) +
      ' fetch=' + (requests > 0 ? Math.round(elapsed / requests).toString() : '-') +
      ' io=' + avg(files.map((t: AvatarTiming) => t.diskMs)) +
      ' decode=' + avg(decoded.map((t: AvatarTiming) => t.decodeMs)) +
      ' render=' + avg(ok.map((s: AvatarSample) => s.renderMs)) + ']';
  }

  static recordMediaObservation(statusCode: number, elapsedMs: number, route: string, nowMs: number = Date.now()): void {
    const cleanedRaw: string = route.split('|').join('/').trim();
    const cleanRoute: string = (cleanedRaw.length > 0 ? cleanedRaw : 'media').slice(0, 24);
    while (DiagnosticLogger.mediaRing.length >= DiagnosticLogger.MAX_MEDIA_SAMPLES) {
      DiagnosticLogger.mediaRing.shift();
    }
    DiagnosticLogger.mediaRing.push(new MediaTrafficSample(
      nowMs,
      statusCode,
      Math.max(0, Math.floor(elapsedMs)),
      cleanRoute
    ));
  }

  private static summarizeRecentMedia60s(nowMs: number, windowMs: number = 60_000): string {
    const recent: MediaTrafficSample[] = [];
    for (let i = 0; i < DiagnosticLogger.mediaRing.length; i++) {
      const s: MediaTrafficSample = DiagnosticLogger.mediaRing[i];
      const age: number = nowMs - s.timestampMs;
      if (age >= 0 && age <= windowMs) {
        recent.push(s);
      }
    }
    if (recent.length === 0) {
      return '';
    }
    let ok2xx: number = 0;
    let r429: number = 0;
    let r403: number = 0;
    let err: number = 0;
    let totalElapsed: number = 0;
    const routeCounts: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < recent.length; i++) {
      const s: MediaTrafficSample = recent[i];
      if (s.statusCode >= 200 && s.statusCode <= 299) {
        ok2xx += 1;
      } else if (s.statusCode === 429) {
        r429 += 1;
      } else if (s.statusCode === 403) {
        r403 += 1;
      }
      if (s.statusCode <= 0 || s.statusCode >= 500) {
        err += 1;
      }
      totalElapsed += s.elapsedMs;
      routeCounts.set(s.route, (routeCounts.get(s.route) ?? 0) + 1);
    }
    const avgMs: number = Math.floor(totalElapsed / recent.length);
    const routeKeys: string[] = [];
    routeCounts.forEach((_cnt: number, key: string) => {
      routeKeys.push(key);
    });
    routeKeys.sort((a: string, b: string): number => (routeCounts.get(b) ?? 0) - (routeCounts.get(a) ?? 0));
    const topRoutes: string[] = [];
    for (let i = 0; i < routeKeys.length && i < 3; i++) {
      const k: string = routeKeys[i];
      topRoutes.push(k + 'x' + (routeCounts.get(k) ?? 0).toString());
    }
    return 'total=' + recent.length.toString() +
      ' (2xx=' + ok2xx.toString() +
      ', 429=' + r429.toString() +
      ', 403=' + r403.toString() +
      ', err=' + err.toString() +
      ', avg=' + avgMs.toString() + 'ms) routes=[' + topRoutes.join(',') + ']';
  }

  private static formatRecentTrafficTrail(nowMs: number, windowMs: number, maxItems: number): string {
    const cutoff: number = nowMs - windowMs;
    const parts: string[] = [];
    for (let i = DiagnosticLogger.trafficRing.length - 1; i >= 0 && parts.length < maxItems; i--) {
      const s: HttpTrafficSample = DiagnosticLogger.trafficRing[i];
      if (s.timestampMs < cutoff) {
        break;
      }
      parts.push(
        s.method + ' ' + s.normPath + '->' + s.statusCode.toString() +
          (s.isChallenge ? '(cf)' : '') + '(' + s.elapsedMs.toString() + 'ms)'
      );
    }
    parts.reverse();
    return parts.join('; ');
  }

  private static summarizeRecentTraffic60s(nowMs: number): string {
    const cutoff: number = nowMs - 60_000;
    let total: number = 0;
    let ok2xx: number = 0;
    let cfCount: number = 0;
    let err429: number = 0;
    let err5xx: number = 0;
    let errNet: number = 0;
    let slowCount: number = 0;
    for (let i = DiagnosticLogger.trafficRing.length - 1; i >= 0; i--) {
      const s: HttpTrafficSample = DiagnosticLogger.trafficRing[i];
      if (s.timestampMs < cutoff) {
        break;
      }
      total += 1;
      if (s.isChallenge) {
        cfCount += 1;
      }
      if (s.statusCode >= 200 && s.statusCode < 300) {
        ok2xx += 1;
      } else if (s.statusCode === 429) {
        err429 += 1;
      } else if (s.statusCode >= 500) {
        err5xx += 1;
      } else if (s.statusCode <= 0) {
        errNet += 1;
      }
      if (s.elapsedMs >= DiagnosticLogger.SLOW_HTTP_WARN_MS) {
        slowCount += 1;
      }
    }
    if (total === 0) {
      return '';
    }
    return 'total=' + total.toString() + ' ok=' + ok2xx.toString() + ' cf=' + cfCount.toString() +
      ' 429=' + err429.toString() + ' 5xx=' + err5xx.toString() + ' netErr=' + errNet.toString() +
      ' slow4s=' + slowCount.toString();
  }

  private static formatClock(nowMs: number): string {
    const now: Date = new Date(nowMs);
    const hh: string = now.getHours().toString().padStart(2, '0');
    const mm: string = now.getMinutes().toString().padStart(2, '0');
    const ss: string = now.getSeconds().toString().padStart(2, '0');
    const ms: string = now.getMilliseconds().toString().padStart(3, '0');
    return hh + ':' + mm + ':' + ss + '.' + ms;
  }

  static info(category: string, tag: string, message: string): void {
    DiagnosticLogger.push('INFO', category, tag, message);
  }

  static warn(category: string, tag: string, message: string): void {
    DiagnosticLogger.push('WARN', category, tag, message);
  }

  static error(category: string, tag: string, message: string): void {
    DiagnosticLogger.push('ERROR', category, tag, message);
  }

  static crash(category: string, tag: string, message: string): void {
    let fullMsg: string = message;
    const recentCrumbs: string[] = DiagnosticLogger.getRecentBreadcrumbs(15);
    if (recentCrumbs.length > 0) {
      fullMsg = fullMsg + ' | breadcrumbs=[' + recentCrumbs.join(' -> ') + ']';
    }
    DiagnosticLogger.push('CRASH', category, tag, fullMsg);
  }

  private static push(level: LogLevel, category: string, tag: string, message: string): void {
    const clean: string = DiagnosticLogger.sanitize(message);
    const nowMs: number = Date.now();
    const now: Date = new Date(nowMs);
    const hh: string = now.getHours().toString().padStart(2, '0');
    const mm: string = now.getMinutes().toString().padStart(2, '0');
    const ss: string = now.getSeconds().toString().padStart(2, '0');
    const ms: string = now.getMilliseconds().toString().padStart(3, '0');
    const entry: DiagnosticEntry = new DiagnosticEntry(
      hh + ':' + mm + ':' + ss + '.' + ms,
      level,
      category,
      tag,
      clean,
      nowMs
    );

    DiagnosticLogger.entries.push(entry);
    if (DiagnosticLogger.entries.length > DiagnosticLogger.MAX_ENTRIES) {
      DiagnosticLogger.entries.shift();
    }

    if (level === 'ERROR' || level === 'CRASH') {
      hilog.error(DiagnosticLogger.DOMAIN, 'LinDo_' + tag, '%{public}s', '[' + category + '] ' + clean);
    } else if (level === 'WARN') {
      hilog.warn(DiagnosticLogger.DOMAIN, 'LinDo_' + tag, '%{public}s', '[' + category + '] ' + clean);
    } else {
      hilog.info(DiagnosticLogger.DOMAIN, 'LinDo_' + tag, '%{public}s', '[' + category + '] ' + clean);
    }
  }

  static getRecentEntries(limit: number = 120): DiagnosticEntry[] {
    if (DiagnosticLogger.entries.length <= limit) {
      return DiagnosticLogger.entries.slice();
    }
    return DiagnosticLogger.entries.slice(DiagnosticLogger.entries.length - limit);
  }

  static getAvatarSummary60s(): string {
    return DiagnosticLogger.summarizeAvatars(Date.now());
  }

  static getTrafficSummary60s(): string {
    return DiagnosticLogger.summarizeRecentTraffic60s(Date.now());
  }

  static getRecentBreadcrumbs(limit: number = 20): string[] {
    const start: number = Math.max(0, DiagnosticLogger.breadcrumbs.length - limit);
    const out: string[] = [];
    for (let i = start; i < DiagnosticLogger.breadcrumbs.length; i++) {
      const bc: BreadcrumbEntry = DiagnosticLogger.breadcrumbs[i];
      out.push('[' + bc.timestampIso + '] [' + bc.tag + '] ' + bc.action);
    }
    return out;
  }

  static exportPlainText(range: DiagnosticTimeRangeKey = 'ALL', nowMs: number = Date.now()): string {
    const lines: string[] = [];
    const rangeHours: number = diagnosticRangeHours(range);
    const filteredEntries: DiagnosticEntry[] = [];
    for (let idx = 0; idx < DiagnosticLogger.entries.length; idx++) {
      if (diagnosticRangeIncludes(range, DiagnosticLogger.entries[idx].timestampMs, nowMs)) {
        filteredEntries.push(DiagnosticLogger.entries[idx]);
      }
    }
    const filteredCrumbs: BreadcrumbEntry[] = [];
    for (let idx = 0; idx < DiagnosticLogger.breadcrumbs.length; idx++) {
      if (diagnosticRangeIncludes(range, DiagnosticLogger.breadcrumbs[idx].timestampMs, nowMs)) {
        filteredCrumbs.push(DiagnosticLogger.breadcrumbs[idx]);
      }
    }
    lines.push(
      '=== Lindo HarmonyOS Diagnostic Log (v' +
        DiagnosticLogger.runtimeVersionName +
        ' build ' +
        DiagnosticLogger.runtimeBuildNumber.toString() +
        ') ==='
    );
    lines.push('Time range   : ' + (range === 'ALL' ? 'all retained' : ('last ' + rangeHours.toString() + 'h')));
    if (DiagnosticLogger.guardStateSnapshotProvider !== null) {
      try {
        const guardSnap: string = DiagnosticLogger.sanitize(DiagnosticLogger.guardStateSnapshotProvider(nowMs).trim());
        if (guardSnap.length > 0) {
          lines.push('Guard State  : ' + guardSnap);
        }
      } catch (_err) {
        // ignore provider failure
      }
    }
    if (DiagnosticLogger.timingsSyncSnapshotProvider !== null) {
      try {
        const timingsSnap: string = DiagnosticLogger.sanitize(DiagnosticLogger.timingsSyncSnapshotProvider(nowMs).trim());
        if (timingsSnap.length > 0) {
          lines.push('TimingsSync  : ' + timingsSnap);
        }
      } catch (_err) {
        // ignore provider failure
      }
    }
    const traffic60s: string = DiagnosticLogger.summarizeRecentTraffic60s(nowMs);
    if (traffic60s.length > 0) {
      lines.push('Traffic(60s) : ' + traffic60s);
    }
    const media60s: string = DiagnosticLogger.summarizeRecentMedia60s(nowMs);
    if (media60s.length > 0) {
      lines.push('Media(60s)   : ' + media60s);
    }
    const avatar60s: string = DiagnosticLogger.summarizeAvatars(nowMs);
    if (avatar60s.length > 0) {
      lines.push('Avatar(60s)  : ' + avatar60s);
    }
    if (DiagnosticLogger.uiStateSnapshotProvider !== null) {
      try {
        const uiSnap: string = DiagnosticLogger.sanitize(DiagnosticLogger.uiStateSnapshotProvider().trim());
        if (uiSnap.length > 0) {
          lines.push('UI State     : ' + uiSnap);
        }
      } catch (_err) {
        // ignore provider failure
      }
    }
    lines.push('Log Entries  : ' + filteredEntries.length.toString() + ' scope=ALL (All tokens, cookies, emails & search queries redacted)');
    lines.push('============================================================');
    if (filteredCrumbs.length > 0) {
      lines.push('--- Recent Breadcrumbs (last ' + filteredCrumbs.length.toString() + ') ---');
      for (let i = 0; i < filteredCrumbs.length; i++) {
        const bc: BreadcrumbEntry = filteredCrumbs[i];
        lines.push('[' + bc.timestampIso + '] [' + bc.tag + '] ' + bc.action);
      }
      lines.push('');
    }
    // 对齐 Android v1.1.61/v1.1.63：连续重复的非 CRASH 行折叠为 `(×N)` 减少日志噪音
    let i: number = 0;
    while (i < filteredEntries.length) {
      const cur: DiagnosticEntry = filteredEntries[i];
      if (cur.level === 'CRASH') {
        lines.push(cur.formatLine());
        i += 1;
        continue;
      }
      let runEnd: number = i + 1;
      while (
        runEnd < filteredEntries.length &&
        filteredEntries[runEnd].level === cur.level &&
        filteredEntries[runEnd].category === cur.category &&
        filteredEntries[runEnd].tag === cur.tag &&
        filteredEntries[runEnd].message === cur.message
      ) {
        runEnd += 1;
      }
      const repeatCount: number = runEnd - i;
      if (repeatCount > 1) {
        lines.push(cur.formatLine() + ' (×' + repeatCount.toString() + ')');
      } else {
        lines.push(cur.formatLine());
      }
      i = runEnd;
    }
    return FeatureLinks.redactLegacyHost(lines.join('\n'));
  }

  static clear(): void {
    DiagnosticLogger.entries = [];
    DiagnosticLogger.trafficRing = [];
    DiagnosticLogger.mediaRing = [];
    DiagnosticLogger.avatarRing = [];
    DiagnosticLogger.avatarWork = [];
    DiagnosticLogger.breadcrumbs = [];
  }
}
