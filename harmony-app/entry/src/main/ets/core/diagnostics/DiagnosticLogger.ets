import { hilog } from '@kit.PerformanceAnalysisKit';

export type LogLevel = 'INFO' | 'WARN' | 'ERROR' | 'CRASH';

export class DiagnosticEntry {
  timestamp: string;
  level: LogLevel;
  category: string;
  tag: string;
  message: string;

  constructor(timestamp: string, level: LogLevel, category: string, tag: string, message: string) {
    this.timestamp = timestamp;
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
 * v1.1.58 对齐 Android `LinDoDiagnosticLogger`：1500 条缓冲、120 样本 HTTP 流量环、4s 慢请求告警、40 条面包屑。
 */
export class DiagnosticLogger {
  private static readonly DOMAIN: number = 0x1D00;
  private static readonly MAX_ENTRIES: number = 1500;
  private static readonly SLOW_HTTP_WARN_MS: number = 4000;
  private static readonly MAX_TRAFFIC_SAMPLES: number = 120;
  private static readonly MAX_BREADCRUMBS: number = 40;
  private static entries: DiagnosticEntry[] = [];
  private static trafficRing: HttpTrafficSample[] = [];
  private static breadcrumbs: BreadcrumbEntry[] = [];
  private static lastBreadcrumbKey: string = '';
  private static lastBreadcrumbAtMs: number = 0;

  static formatHttpResponseSnippet(statusCode: number, body: string, cfMitigated: string = ''): string {
    if (cfMitigated.toLowerCase().includes('challenge')) {
      return 'response: challenge_page';
    }
    const clean: string = body.replace(/\s+/g, ' ').trim();
    if (clean.length === 0) {
      return '';
    }
    return 'status=' + statusCode.toString() + ' body=' + clean.slice(0, 240);
  }

  static sanitize(raw: string): string {
    if (raw.length === 0) {
      return '';
    }
    return raw
      .replace(/(\/session\/otp\/)[^\s/?#&"']+/gi, '$1[REDACTED]')
      .replace(/\/message-bus\/(?:[^/?#\s"']+\/)?poll\b/gi, '/message-bus/[REDACTED]/poll')
      .replace(
        /([?&](?:payload|oneTimePassword|one_time_password|public_key|nonce|api_key|user_api_key|token|csrf|password|secret|k|o|q|term|search|query|email|login|username)=)[^&#\s"']+/gi,
        '$1[REDACTED]'
      )
      .replace(
        /"(_t|_forum_session|cf_clearance|__cf_bm|cf_chl_2|cf_chl_prog|__cflb|__cfuvid|api_key|user_api_key|token|csrf|password|secret|one_time_password|oneTimePassword|payload|cookies)"\s*:\s*"[^"]*"/gi,
        '"$1":"[REDACTED]"'
      )
      .replace(
        /\b(_t|_forum_session|cf_clearance|__cf_bm|cf_chl_2|cf_chl_prog|__cflb|__cfuvid|api_key|User-Api-Key|X-CSRF-Token)\s*[:=]\s*[^\s;,&"']+/gi,
        '$1=[REDACTED]'
      )
      .replace(/\b(User-Api-Key|X-CSRF-Token|Authorization|Set-Cookie|Cookie)\s*:\s*[^;\r\n]+/gi, '$1: [REDACTED]')
      .replace(/\b(Bearer)\s+[A-Za-z0-9._\-+/=]+/gi, '$1 [REDACTED]')
      .replace(/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b/g, '[REDACTED_JWT]')
      .replace(/\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/g, '[REDACTED_EMAIL]');
  }

  static normalizePathForTelemetry(rawUrl: string): string {
    let path: string = rawUrl.trim();
    const schemeIdx: number = path.indexOf('://');
    if (schemeIdx >= 0) {
      const slashIdx: number = path.indexOf('/', schemeIdx + 3);
      path = slashIdx >= 0 ? path.substring(slashIdx) : '/';
    }
    const qIdx: number = path.indexOf('?');
    if (qIdx >= 0) {
      path = path.substring(0, qIdx);
    }
    const hIdx: number = path.indexOf('#');
    if (hIdx >= 0) {
      path = path.substring(0, hIdx);
    }
    if (path.length === 0) {
      return '/';
    }
    if (/^\/message-bus\/(?:[^/]+\/)?poll$/i.test(path)) {
      return '/message-bus/{client}/poll';
    }
    const slugMatch: RegExpExecArray | null = /^\/t\/[^/]+\/(\d+)(?:\/(\d+))?(\.json)?$/i.exec(path);
    if (slugMatch !== null) {
      const hasPost: boolean = (slugMatch[2] ?? '').length > 0;
      const ext: string = slugMatch[3] ?? '';
      return hasPost ? ('/t/{id}/{post}' + ext) : ('/t/{id}' + ext);
    }
    const directMatch: RegExpExecArray | null = /^\/t\/(\d+)(?:\/(\d+))?(\.json)?$/i.exec(path);
    if (directMatch !== null) {
      const hasPost: boolean = (directMatch[2] ?? '').length > 0;
      const ext: string = directMatch[3] ?? '';
      return hasPost ? ('/t/{id}/{post}' + ext) : ('/t/{id}' + ext);
    }
    const userMatch: RegExpExecArray | null = /^\/(u|users)\/[^/]+(.*)$/i.exec(path);
    if (userMatch !== null) {
      const tail: string = (userMatch[2] ?? '').replace(/\/\d+(?=[/.]|$)/g, '/{n}');
      return '/u/{user}' + tail;
    }
    return path.replace(/\/\d+(?=[/.]|$)/g, '/{n}');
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
    DiagnosticLogger.push('CRASH', category, tag, message);
  }

  private static push(level: LogLevel, category: string, tag: string, message: string): void {
    const clean: string = DiagnosticLogger.sanitize(message);
    const now: Date = new Date();
    const hh: string = now.getHours().toString().padStart(2, '0');
    const mm: string = now.getMinutes().toString().padStart(2, '0');
    const ss: string = now.getSeconds().toString().padStart(2, '0');
    const ms: string = now.getMilliseconds().toString().padStart(3, '0');
    const entry: DiagnosticEntry = new DiagnosticEntry(hh + ':' + mm + ':' + ss + '.' + ms, level, category, tag, clean);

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

  static exportPlainText(): string {
    const lines: string[] = [];
    const nowMs: number = Date.now();
    lines.push('=== Lindo HarmonyOS Diagnostic Log (v1.1.59 build 161) ===');
    const traffic60s: string = DiagnosticLogger.summarizeRecentTraffic60s(nowMs);
    if (traffic60s.length > 0) {
      lines.push('Traffic(60s) : ' + traffic60s);
    }
    lines.push('Log Entries  : ' + DiagnosticLogger.entries.length.toString() + ' (All tokens, cookies, emails & search queries redacted)');
    lines.push('============================================================');
    if (DiagnosticLogger.breadcrumbs.length > 0) {
      lines.push('--- Recent Breadcrumbs (last ' + DiagnosticLogger.breadcrumbs.length.toString() + ') ---');
      for (let i = 0; i < DiagnosticLogger.breadcrumbs.length; i++) {
        const bc: BreadcrumbEntry = DiagnosticLogger.breadcrumbs[i];
        lines.push('[' + bc.timestampIso + '] [' + bc.tag + '] ' + bc.action);
      }
      lines.push('');
    }
    for (let i = 0; i < DiagnosticLogger.entries.length; i++) {
      lines.push(DiagnosticLogger.entries[i].formatLine());
    }
    return lines.join('\n');
  }

  static clear(): void {
    DiagnosticLogger.entries = [];
    DiagnosticLogger.trafficRing = [];
    DiagnosticLogger.breadcrumbs = [];
  }
}
