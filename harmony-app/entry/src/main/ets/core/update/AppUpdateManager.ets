import { bundleManager } from '@kit.AbilityKit';
import { HarmonyPreview } from './HarmonyPreview';
import { http } from '@kit.NetworkKit';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readBool, readNum, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from '../network/LindoCoreSyncDispatcher';
import { NetworkPolicyEngine } from '../network/NetworkPolicyEngine';
import { SessionStore } from '../storage/SessionStore';

class ReleaseBackoffBlock {
  status: number;
  untilMs: number;

  constructor(status: number, untilMs: number) {
    this.status = status;
    this.untilMs = untilMs;
  }
}

export class ReleaseCheckRejectedError extends Error {
  readonly status: number;
  readonly waitMs: number;
  readonly waitSource: string;

  constructor(status: number, waitMs: number, waitSource: string) {
    super('HTTP ' + status.toString() + ' waitSource=' + waitSource + ' waitMs=' + waitMs.toString());
    this.status = status;
    this.waitMs = waitMs;
    this.waitSource = waitSource;
  }
}

/**
 * GitHub Release 查询独立退避门控（1:1 对齐 Android `ReleaseCheckBackoff`）：
 * - 独立于论坛会话限流，绝不污染论坛读写门控，也不保存响应体；
 * - 携带 `429` / `X-RateLimit-Remaining: 0` / `Retry-After` 时按同源共享冷却，普通 `403` 仅按当前端点冷却。
 */
export class ReleaseCheckBackoff {
  private blocks: Map<string, ReleaseBackoffBlock> = new Map<string, ReleaseBackoffBlock>();

  private static extractOrigin(endpoint: string): string {
    const m: RegExpExecArray | null = /^(https?:\/\/[^/?#]+)/i.exec(endpoint.trim());
    return m !== null ? (m[1] ?? endpoint).toLowerCase() : endpoint;
  }

  check(endpoint: string, nowMs: number = Date.now()): void {
    const expiredKeys: string[] = [];
    this.blocks.forEach((b: ReleaseBackoffBlock, k: string) => {
      if (b.untilMs <= nowMs) {
        expiredKeys.push(k);
      }
    });
    for (let i = 0; i < expiredKeys.length; i++) {
      this.blocks.delete(expiredKeys[i]);
    }
    const originKey: string = ReleaseCheckBackoff.extractOrigin(endpoint);
    const block: ReleaseBackoffBlock | undefined = this.blocks.get(originKey) ?? this.blocks.get(endpoint);
    if (block !== undefined) {
      throw new ReleaseCheckRejectedError(block.status, Math.max(0, block.untilMs - nowMs), 'local-cooldown');
    }
  }

  reject(
    endpoint: string,
    status: number,
    retryAfter: string,
    remaining: string,
    reset: string,
    nowMs: number = Date.now()
  ): ReleaseCheckRejectedError {
    const exhausted: boolean = remaining.trim() === '0';
    const retryMs: number = NetworkPolicyEngine.serverRetryAfterMs(retryAfter, '', '', nowMs);
    const resetMs: number = exhausted ? NetworkPolicyEngine.serverRetryAfterMs('', reset, '', nowMs) : 0;
    const bestHint: number = Math.max(retryMs, resetMs);
    const waitMs: number = bestHint > 0 ? bestHint : 60_000;
    let source: string = 'local';
    if (bestHint > 0 && waitMs === resetMs) {
      source = 'quota-reset';
    } else if (bestHint > 0 && waitMs === retryMs) {
      source = 'retry-after';
    }
    const key: string = (status === 429 || exhausted || retryMs > 0)
      ? ReleaseCheckBackoff.extractOrigin(endpoint)
      : endpoint;
    const existing: ReleaseBackoffBlock | undefined = this.blocks.get(key);
    if (existing === undefined || existing.untilMs < (nowMs + waitMs)) {
      this.blocks.set(key, new ReleaseBackoffBlock(status, nowMs + waitMs));
    }
    return new ReleaseCheckRejectedError(status, waitMs, source);
  }
}

class SemverParts {
  core: number[] = [0, 0, 0];
  pre: string[] | null = null;
}

export class UpdateCheckInfo {
  preview: HarmonyPreview | null = null;
  hasUpdate: boolean = false;
  hasHapAsset: boolean = false;
  shouldAutoPrompt: boolean = false;
  isPrerelease: boolean = false;
  currentVersion: string = '1.2.8-beta.2';
  latestVersion: string = '1.2.8-beta.2';
  tagName: string = 'v1.2.8-beta.2';
  notes: string[] = [];
  releaseUrl: string = 'https://github.com/lucaslus/LinDo/releases';
  updatedAt: string = '';
  errorMessage: string = '';
}

/**
 * GitHub Release 更新检查器（1:1 对齐 Android `AppUpdateManager.kt` v1.1.64-beta.3，含静态 Manifest / 302 抗 403 降级、ETag 304 复用与 Beta 通道）。
 */
export class AppAnnouncementInfo {
  active: boolean = false;
  reason: string = '';
  id: string = '';
  display: string = 'banner';
  level: string = 'info';
  title: string = '';
  body: string = '';
  topicId: number = 0;
  actionText: string = '';
}

export class AppUpdateManager {
  static readonly GITHUB_LATEST_RELEASE_API: string = 'https://api.github.com/repos/lucaslus/LinDo/releases/latest';
  static readonly GITHUB_RELEASES_LIST_API: string = 'https://api.github.com/repos/lucaslus/LinDo/releases?per_page=20';
  static readonly DOWNLOAD_PAGE_URL: string = 'https://github.com/lucaslus/LinDo/releases';
  static readonly PAGES_STATIC_UPDATE_MANIFEST_URL: string = 'https://lucaslus.github.io/LinDo/update-manifest.json';
  static readonly PAGES_ANNOUNCEMENT_URL: string = 'https://lucaslus.github.io/LinDo/announcement.json';
  static readonly RELEASE_ASSET_STATIC_UPDATE_MANIFEST_URL: string =
    'https://github.com/lucaslus/LinDo/releases/latest/download/update-manifest.json';
  static readonly GITHUB_LATEST_RELEASE_REDIRECT_URL: string = 'https://github.com/lucaslus/LinDo/releases/latest';
  static readonly CURRENT_VERSION: string = '1.2.8-beta.2';
  static readonly CURRENT_BUILD_NUMBER: number = 271;
  static readonly CURRENT_HARMONY_VERSION_CODE: number = 1002271;
  private static readonly CHECK_THROTTLE_MS: number = 30 * 60_000;
  private static readonly PREVIEW_FAILURE_RETRY_MS: number = 60_000;
  private static readonly releaseBackoff: ReleaseCheckBackoff = new ReleaseCheckBackoff();
  private static readonly etagBodyCache: Map<string, string[]> = new Map<string, string[]>();

  private static installed: bundleManager.BundleInfo | null = null;
  private static previewRequest: Promise<UpdateCheckInfo> | null = null;
  private static previewForceInFlight: boolean = false;
  private static latestInfoCache: UpdateCheckInfo | null = null;
  private static betaInfoCache: UpdateCheckInfo | null = null;
  private static checkingNow: boolean = false;
  private static betaCheckingNow: boolean = false;
  private static lastCheckAtMs: number = 0;
  private static lastFailedPreviewCheckAtMs: number = 0;
  private static readonly ANNOUNCEMENT_COOLDOWN_MS: number = 60_000;
  private static readonly MAX_ANNOUNCEMENT_BYTES: number = 16_384;
  private static lastAnnouncementCheckAtMs: number = 0;
  private static announcementCheckingNow: boolean = false;
  private static activeAnnouncementCache: AppAnnouncementInfo | null = null;

  static resetPreviewStateForTest(): void {
    AppUpdateManager.previewRequest = null;
    AppUpdateManager.previewForceInFlight = false;
    AppUpdateManager.latestInfoCache = null;
    AppUpdateManager.checkingNow = false;
    AppUpdateManager.lastCheckAtMs = 0;
    AppUpdateManager.lastFailedPreviewCheckAtMs = 0;
  }

  static getLatestInfo(): UpdateCheckInfo | null {
    return AppUpdateManager.latestInfoCache;
  }

  static getBetaInfo(): UpdateCheckInfo | null {
    return AppUpdateManager.betaInfoCache;
  }

  static hasAvailableUpdate(): boolean {
    return AppUpdateManager.latestInfoCache !== null &&
      AppUpdateManager.latestInfoCache.hasUpdate &&
      (AppUpdateManager.latestInfoCache.hasHapAsset ||
        AppUpdateManager.latestInfoCache.preview?.available(AppUpdateManager.installed?.versionCode ?? 0, Date.now()) === true) &&
      AppUpdateManager.latestInfoCache.errorMessage.length === 0;
  }

  static isChecking(): boolean {
    return AppUpdateManager.checkingNow;
  }

  static isBetaChecking(): boolean {
    return AppUpdateManager.betaCheckingNow;
  }

  static isAllowedUpdateDownloadUrl(rawUrl: string): boolean {
    const trimmed: string = rawUrl.replace(/[\u0000-\u001F\u007F]/g, '').trim();
    if (!trimmed.toLowerCase().startsWith('https://')) {
      return false;
    }
    const rest: string = trimmed.slice('https://'.length);
    let endIdx: number = rest.length;
    const stopChars: string[] = ['/', '?', '#', '\\'];
    for (let i = 0; i < stopChars.length; i++) {
      const idx: number = rest.indexOf(stopChars[i]);
      if (idx >= 0 && idx < endIdx) {
        endIdx = idx;
      }
    }
    const authority: string = rest.slice(0, endIdx);
    if (authority.length === 0 || authority.includes('@') || authority.includes('\\')) {
      return false;
    }
    const colonIdx: number = authority.lastIndexOf(':');
    let host: string = authority;
    if (colonIdx >= 0) {
      const port: string = authority.slice(colonIdx + 1);
      if (port !== '443') {
        return false;
      }
      host = authority.slice(0, colonIdx);
    }
    host = host.toLowerCase();
    return host === 'github.com' ||
      host === 'release-assets.githubusercontent.com' ||
      host === 'objects.githubusercontent.com' ||
      host.endsWith('.githubusercontent.com');
  }

  private static parseSemver(v: string): SemverParts {
    const out: SemverParts = new SemverParts();
    const trimmed: string = v.trim().replace(/^v/i, '');
    const plusIdx: number = trimmed.indexOf('+');
    const withoutBuild: string = plusIdx >= 0 ? trimmed.substring(0, plusIdx) : trimmed;
    const dashIdx: number = withoutBuild.indexOf('-');
    const coreStr: string = dashIdx >= 0 ? withoutBuild.substring(0, dashIdx) : withoutBuild;
    const preStr: string = dashIdx >= 0 ? withoutBuild.substring(dashIdx + 1).trim() : '';

    const coreTokens: string[] = coreStr.split('.');
    const coreNums: number[] = [0, 0, 0];
    for (let i = 0; i < 3 && i < coreTokens.length; i++) {
      const m: RegExpExecArray | null = /^(\d+)/.exec(coreTokens[i].trim());
      if (m !== null) {
        const parsed: number = Number(m[1] ?? '0');
        coreNums[i] = Number.isFinite(parsed) ? parsed : 0;
      }
    }
    out.core = coreNums;
    if (preStr.length > 0) {
      const preParts: string[] = [];
      const splitPre: string[] = preStr.split('.');
      for (let i = 0; i < splitPre.length; i++) {
        if (splitPre[i].length > 0) {
          preParts.push(splitPre[i]);
        }
      }
      out.pre = preParts.length > 0 ? preParts : null;
    }
    return out;
  }

  private static parseDecimalIdentifier(token: string): number {
    if (!/^\d+$/.test(token)) {
      return -1;
    }
    const n: number = Number(token);
    return Number.isFinite(n) && n >= 0 ? n : -1;
  }

  static compareSemver(a: string, b: string): number {
    const pa: SemverParts = AppUpdateManager.parseSemver(a);
    const pb: SemverParts = AppUpdateManager.parseSemver(b);
    for (let i = 0; i < 3; i++) {
      if (pa.core[i] !== pb.core[i]) {
        return pa.core[i] > pb.core[i] ? 1 : -1;
      }
    }
    if (pa.pre === null && pb.pre === null) {
      return 0;
    }
    if (pa.pre === null) {
      return 1;
    }
    if (pb.pre === null) {
      return -1;
    }
    const count: number = Math.min(pa.pre.length, pb.pre.length);
    for (let i = 0; i < count; i++) {
      const ia: string = pa.pre[i];
      const ib: string = pb.pre[i];
      if (ia === ib) {
        continue;
      }
      const na: number = AppUpdateManager.parseDecimalIdentifier(ia);
      const nb: number = AppUpdateManager.parseDecimalIdentifier(ib);
      if (na >= 0 && nb >= 0) {
        if (na !== nb) {
          return na > nb ? 1 : -1;
        }
      } else if (na >= 0) {
        return -1;
      } else if (nb >= 0) {
        return 1;
      } else {
        return ia > ib ? 1 : -1;
      }
    }
    if (pa.pre.length !== pb.pre.length) {
      return pa.pre.length > pb.pre.length ? 1 : -1;
    }
    return 0;
  }

  static extractNotesFromMarkdown(body: string): string[] {
    if (body.trim().length === 0) {
      return [];
    }
    const rawLines: string[] = body.split(/\r?\n/);
    const notes: string[] = [];
    for (let i = 0; i < rawLines.length; i++) {
      const line: string = rawLines[i].trim();
      const lower: string = line.toLowerCase();
      if (lower.includes('download based on your os') || line.includes('按系统选择下载')) {
        break;
      }
      if (
        line.length === 0 ||
        line.startsWith('#') ||
        line.startsWith('|') ||
        line.startsWith('<') ||
        line.startsWith('![') ||
        line.startsWith('[![') ||
        line.startsWith('```') ||
        line.startsWith('---')
      ) {
        continue;
      }
      let clean: string = line
        .replace(/^\s*[-*•]\s+/, '')
        .replace(/^\s*\d+\.\s+/, '')
        .replace(/\*\*([^*]+)\*\*/g, '$1')
        .replace(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/g, '$1')
        .replace(/\s+by\s+@\S+\s+in\s+https?:\/\/\S+/gi, '')
        .replace(/https?:\/\/\S+/gi, '')
        .replace(/`([^`]+)`/g, '$1')
        .trim();
      const lowerClean: string = clean.toLowerCase();
      if (lowerClean.startsWith('what\'s changed') || lowerClean.startsWith('full changelog')) {
        continue;
      }
      if (clean.length > 0) {
        notes.push(clean);
      }
      if (notes.length >= 6) {
        break;
      }
    }
    return notes;
  }

  private static parseReleaseObject(root: Record<string, Object> | null, allowPrerelease: boolean): UpdateCheckInfo {
    const rawTag: string = readStr(root, 'tag_name', AppUpdateManager.CURRENT_VERSION).trim();
    const isDraft: boolean = readBool(root, 'draft', false);
    const isPre: boolean = readBool(root, 'prerelease', false);
    const tagName: string = rawTag.replace(/^v/i, '').trim();
    const htmlUrl: string = readStr(root, 'html_url', AppUpdateManager.DOWNLOAD_PAGE_URL).trim();
    const bodyText: string = readStr(root, 'body', '');
    const publishedAt: string = readStr(root, 'published_at', '');

    const info: UpdateCheckInfo = new UpdateCheckInfo();
    info.isPrerelease = isPre;
    info.currentVersion = AppUpdateManager.CURRENT_VERSION;
    info.latestVersion = tagName.length > 0 ? tagName : AppUpdateManager.CURRENT_VERSION;
    info.tagName = rawTag.length > 0 ? rawTag : ('v' + info.latestVersion);
    info.releaseUrl = AppUpdateManager.isAllowedUpdateDownloadUrl(htmlUrl) ? htmlUrl : AppUpdateManager.DOWNLOAD_PAGE_URL;
    info.updatedAt = publishedAt;
    info.notes = AppUpdateManager.extractNotesFromMarkdown(bodyText);

    const assets: Object[] = asArray(root !== null ? root['assets'] : null);
    let hasHapAsset: boolean = false;
    for (let i = 0; i < assets.length; i++) {
      const a: Record<string, Object> | null = asRecord(assets[i]);
      const name: string = readStr(a, 'name', '').toLowerCase();
      const prefix: string = 'lindo-' + info.latestVersion.toLowerCase() + '-';
      // Only accept the release naming convention and the matching repository asset.
      if (name.startsWith(prefix) && /^(?:build[0-9]+-)?(?:harmony-)?arm64-signed\.hap$/.test(name.slice(prefix.length))) {
        const dl: string = readStr(a, 'browser_download_url', '').trim();
        const expected: string = AppUpdateManager.DOWNLOAD_PAGE_URL + '/download/' + rawTag + '/' + readStr(a, 'name', '');
        if (dl === expected && AppUpdateManager.isAllowedUpdateDownloadUrl(dl)) {
          info.releaseUrl = dl;
          hasHapAsset = true;
          break;
        }
      }
    }
    info.hasHapAsset = hasHapAsset;
    const newerSemver: boolean = AppUpdateManager.compareSemver(info.latestVersion, info.currentVersion) > 0;
    const eligible: boolean = !isDraft && (allowPrerelease ? isPre : !isPre);
    info.hasUpdate = eligible && newerSemver && hasHapAsset;
    const promptedTag: string = SessionStore.loadLastPromptedRelease();
    info.shouldAutoPrompt = !allowPrerelease && info.hasUpdate && hasHapAsset && promptedTag !== info.tagName;
    return info;
  }

  static parseStaticManifestChannel(manifestRawJson: string, betaChannel: boolean): UpdateCheckInfo | null {
    const trimmed: string = manifestRawJson.trim();
    if (trimmed.length === 0) {
      return null;
    }
    try {
      const root: Record<string, Object> | null = asRecord(JSON.parse(trimmed) as Object);
      if (root === null) {
        return null;
      }
      let relObj: Record<string, Object> | null = null;
      if (betaChannel) {
        relObj = asRecord(root['beta']);
        if (relObj === null && readBool(root, 'prerelease', false) && Array.isArray(root['assets'])) {
          relObj = root;
        }
      } else {
        relObj = asRecord(root['stable']);
        if (relObj === null && !readBool(root, 'prerelease', false) && Array.isArray(root['assets'])) {
          relObj = root;
        }
      }
      if (relObj === null) {
        return null;
      }
      const parsed: UpdateCheckInfo = AppUpdateManager.parseReleaseObject(relObj, betaChannel);
      if (parsed.latestVersion.trim().length === 0) {
        return null;
      }
      if (!parsed.hasHapAsset && AppUpdateManager.compareSemver(parsed.latestVersion, parsed.currentVersion) > 0) {
        return null;
      }
      return parsed;
    } catch (_err) {
      return null;
    }
  }

  static synthesizeReleaseJsonFromSums(
    tag: string,
    sumsRaw: string,
    repo: string = 'lucaslus/LinDo'
  ): string | null {
    const cleanTag: string = tag.trim();
    if (cleanTag.length === 0 || !/^[A-Za-z0-9._-]+$/.test(cleanTag)) {
      return null;
    }
    const lineRe: RegExp = /^([0-9a-fA-F]{64})\s+\*?(.+)$/;
    const rawLines: string[] = sumsRaw.split(/\r?\n/);
    const assets: Array<Record<string, Object>> = [];
    for (let i = 0; i < rawLines.length; i++) {
      const m: RegExpExecArray | null = lineRe.exec(rawLines[i].trim());
      if (m === null) {
        continue;
      }
      const sha: string = (m[1] ?? '').toLowerCase();
      const rawPath: string = (m[2] ?? '').trim();
      const slashIdx: number = rawPath.lastIndexOf('/');
      const fname: string = (slashIdx >= 0 ? rawPath.slice(slashIdx + 1) : rawPath).trim();
      if (fname.length === 0 || !/^[A-Za-z0-9._-]+$/.test(fname)) {
        continue;
      }
      const assetObj: Record<string, Object> = {
        'name': fname,
        'size': 0,
        'browser_download_url': 'https://github.com/' + repo + '/releases/download/' + cleanTag + '/' + fname,
        'digest': 'sha256:' + sha
      };
      assets.push(assetObj);
    }
    if (assets.length === 0) {
      return null;
    }
    const relObj: Record<string, Object> = {
      'tag_name': cleanTag,
      'prerelease': cleanTag.replace(/^v/i, '').includes('-'),
      'draft': false,
      'html_url': 'https://github.com/' + repo + '/releases/tag/' + cleanTag,
      'assets': assets
    };
    return JSON.stringify(relObj);
  }

  private static async fetchOptionalText(url: string): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: {
          'Accept': 'application/json, text/plain, */*',
          'Cache-Control': 'no-cache',
          'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
        },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 7000,
        readTimeout: 8000
      });
      if (res.responseCode >= 200 && res.responseCode < 300 && typeof res.result === 'string') {
        return res.result;
      }
      return '';
    } catch (_err) {
      return '';
    } finally {
      try {
        req.destroy();
      } catch (_ignored) {
      }
    }
  }

  private static extractTagFromReleaseLocationOrHtml(rawText: string): string {
    const m: RegExpExecArray | null = /\/releases\/tag\/([A-Za-z0-9._-]+)/.exec(rawText);
    if (m !== null && (m[1] ?? '').trim().length > 0) {
      return (m[1] ?? '').trim();
    }
    return '';
  }

  private static async resolveLatestTagViaRedirect(): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await req.request(AppUpdateManager.GITHUB_LATEST_RELEASE_REDIRECT_URL, {
        method: http.RequestMethod.GET,
        header: {
          'Accept': 'text/html',
          'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
        },
        expectDataType: http.HttpDataType.STRING,
        maxLimit: 65536,
        connectTimeout: 7000,
        readTimeout: 8000
      });
      const loc: string = AppUpdateManager.readResponseHeader(res.header, 'location');
      if (loc.length > 0) {
        const fromLoc: string = AppUpdateManager.extractTagFromReleaseLocationOrHtml(loc);
        if (fromLoc.length > 0) {
          return fromLoc;
        }
      }
      if (res.responseCode >= 200 && res.responseCode < 400 && typeof res.result === 'string') {
        return AppUpdateManager.extractTagFromReleaseLocationOrHtml(res.result.slice(0, 32768));
      }
      return '';
    } catch (_err) {
      return '';
    } finally {
      try {
        req.destroy();
      } catch (_ignored) {
      }
    }
  }

  private static async tryFetchStableViaStaticManifestOrRedirect(): Promise<UpdateCheckInfo | null> {
    const manifestUrls: string[] = [
      AppUpdateManager.PAGES_STATIC_UPDATE_MANIFEST_URL,
      AppUpdateManager.RELEASE_ASSET_STATIC_UPDATE_MANIFEST_URL
    ];
    for (let i = 0; i < manifestUrls.length; i++) {
      const raw: string = await AppUpdateManager.fetchOptionalText(manifestUrls[i]);
      if (raw.length > 0) {
        const parsed: UpdateCheckInfo | null = AppUpdateManager.parseStaticManifestChannel(raw, false);
        if (parsed !== null) {
          return parsed;
        }
      }
    }
    const tag: string = await AppUpdateManager.resolveLatestTagViaRedirect();
    if (tag.length === 0) {
      return null;
    }
    const remoteSemver: string = tag.replace(/^[vV]/, '').trim();
    if (remoteSemver.length > 0 && AppUpdateManager.compareSemver(remoteSemver, AppUpdateManager.CURRENT_VERSION) <= 0) {
      const upToDate: UpdateCheckInfo = new UpdateCheckInfo();
      upToDate.hasUpdate = false;
      upToDate.currentVersion = AppUpdateManager.CURRENT_VERSION;
      upToDate.latestVersion = remoteSemver;
      upToDate.tagName = tag;
      return upToDate;
    }
    const sumsRaw: string = await AppUpdateManager.fetchOptionalText(
      'https://github.com/lucaslus/LinDo/releases/download/' + tag + '/SHA256SUMS.txt'
    );
    if (sumsRaw.length === 0) {
      return null;
    }
    const synthJson: string | null = AppUpdateManager.synthesizeReleaseJsonFromSums(tag, sumsRaw);
    if (synthJson === null) {
      return null;
    }
    try {
      const synthRoot: Record<string, Object> | null = asRecord(JSON.parse(synthJson) as Object);
      const parsed: UpdateCheckInfo = AppUpdateManager.parseReleaseObject(synthRoot, false);
      if (!parsed.hasHapAsset && AppUpdateManager.compareSemver(parsed.latestVersion, parsed.currentVersion) > 0) {
        return null;
      }
      return parsed;
    } catch (_err) {
      return null;
    }
  }

  private static async tryFetchBetaViaStaticManifest(): Promise<UpdateCheckInfo | null> {
    const raw: string = await AppUpdateManager.fetchOptionalText(AppUpdateManager.PAGES_STATIC_UPDATE_MANIFEST_URL);
    if (raw.length === 0) {
      return null;
    }
    return AppUpdateManager.parseStaticManifestChannel(raw, true);
  }

  private static readResponseHeader(headersObj: Object | undefined, targetName: string): string {
    const rec: Record<string, Object> | null = asRecord(headersObj);
    if (rec === null) {
      return '';
    }
    const lowerTarget: string = targetName.toLowerCase();
    const keys: string[] = Object.keys(rec);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === lowerTarget) {
        const val: Object | undefined = rec[keys[i]];
        if (typeof val === 'string') {
          return val.trim();
        }
        if (Array.isArray(val) && val.length > 0 && typeof val[0] === 'string') {
          return (val[0] as string).trim();
        }
      }
    }
    return '';
  }

  private static localBundle(): bundleManager.BundleInfo | null {
    if (AppUpdateManager.installed === null) {
      try {
        const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
        if (info.name.length > 0 && Number.isSafeInteger(info.versionCode) && info.versionCode > 0) {
          AppUpdateManager.installed = info;
        }
      } catch (_err) {
        // An unreadable identity must never send a preview user to a GitHub HAP.
      }
    }
    return AppUpdateManager.installed;
  }

  static usesPreviewChannel(): boolean {
    const local = AppUpdateManager.localBundle();
    return local === null || local.name === HarmonyPreview.BUNDLE;
  }

  static previewCheckDue(now: number = Date.now()): boolean {
    if (AppUpdateManager.lastFailedPreviewCheckAtMs > 0) {
      const failElapsed: number = now - AppUpdateManager.lastFailedPreviewCheckAtMs;
      if (failElapsed >= 0 && failElapsed < AppUpdateManager.PREVIEW_FAILURE_RETRY_MS) {
        return false;
      }
      if (AppUpdateManager.lastCheckAtMs === 0) {
        return true;
      }
    }
    const elapsed: number = now - AppUpdateManager.lastCheckAtMs;
    return AppUpdateManager.lastCheckAtMs === 0 || elapsed < 0 || elapsed >= AppUpdateManager.CHECK_THROTTLE_MS;
  }

  static confirmedPreviewLink(displayed: UpdateCheckInfo, checked: UpdateCheckInfo): string {
    const local = AppUpdateManager.localBundle();
    if (local === null || local.name !== HarmonyPreview.BUNDLE || !displayed.hasUpdate || !checked.hasUpdate ||
      displayed.preview === null || checked.preview === null || checked.errorMessage.length > 0) {
      return '';
    }
    return checked.preview.linkFor(displayed.preview, local.versionCode, Date.now());
  }

  private static async loadPreview(): Promise<UpdateCheckInfo> {
    const info = new UpdateCheckInfo();
    info.preview = new HarmonyPreview();
    info.releaseUrl = '';
    info.tagName = '';
    const local = AppUpdateManager.localBundle();
    if (local === null || local.name !== HarmonyPreview.BUNDLE) {
      info.errorMessage = '无法读取当前应用版本，请稍后重试';
      return info;
    }
    info.currentVersion = local.versionCode === AppUpdateManager.CURRENT_HARMONY_VERSION_CODE
      ? AppUpdateManager.CURRENT_VERSION : local.versionName;
    info.latestVersion = info.currentVersion;
    const url: string = HarmonyPreview.URL;
    let req: http.HttpRequest | null = null;
    try {
      AppUpdateManager.releaseBackoff.check(url);
      req = http.createHttp();
      const res: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'application/json', 'Cache-Control': 'no-cache' },
        usingCache: false,
        expectDataType: http.HttpDataType.STRING,
        maxLimit: HarmonyPreview.MAX_BYTES,
        connectTimeout: 8000,
        readTimeout: 8000
      });
      if (res.responseCode === 403 || res.responseCode === 429 || res.responseCode === 503) {
        throw AppUpdateManager.releaseBackoff.reject(url, res.responseCode,
          AppUpdateManager.readResponseHeader(res.header, 'retry-after'), '', '');
      }
      if (res.responseCode !== 200 || typeof res.result !== 'string' || res.performanceTiming?.redirectTiming > 0) {
        throw new Error('Preview manifest unavailable');
      }
      const release = HarmonyPreview.parse(res.result);
      info.preview = release;
      if (release.available(local.versionCode, Date.now())) {
        info.hasUpdate = true;
        info.latestVersion = release.versionName;
        info.tagName = HarmonyPreview.CHANNEL + ':' + release.versionCode.toString();
        info.notes = release.notes;
        info.shouldAutoPrompt = SessionStore.loadLastPromptedRelease() !== info.tagName;
      }
    } catch (err) {
      info.errorMessage = err instanceof ReleaseCheckRejectedError
        ? '检查过于频繁，请稍后再试'
        : '暂时无法获取测试版本，请稍后重试。也可打开华为应用市场，在「应用尝鲜」中查找 Lindo。';
    } finally {
      try {
        req?.destroy();
      } catch (_ignored) {
        // Request cleanup must not mask a result or leave the UI waiting.
      }
    }
    return info;
  }

  private static async checkPreview(force: boolean): Promise<UpdateCheckInfo> {
    if (AppUpdateManager.previewRequest !== null) {
      if (force) {
        AppUpdateManager.previewForceInFlight = true;
      }
      return AppUpdateManager.previewRequest;
    }
    const cached = AppUpdateManager.latestInfoCache;
    if (!force && cached !== null && cached.preview !== null && !AppUpdateManager.previewCheckDue() &&
      (!cached.hasUpdate || AppUpdateManager.hasAvailableUpdate())) {
      return cached;
    }
    AppUpdateManager.checkingNow = true;
    AppUpdateManager.previewForceInFlight = force;
    try {
      const req: Promise<UpdateCheckInfo> = AppUpdateManager.loadPreview();
      AppUpdateManager.previewRequest = req;
      const info = await req;
      const effectiveForce: boolean = force || AppUpdateManager.previewForceInFlight;
      const nowMs: number = Date.now();
      if (info.errorMessage.length === 0) {
        AppUpdateManager.latestInfoCache = info;
        AppUpdateManager.lastCheckAtMs = nowMs;
        AppUpdateManager.lastFailedPreviewCheckAtMs = 0;
      } else if (effectiveForce) {
        AppUpdateManager.latestInfoCache = info;
        AppUpdateManager.lastFailedPreviewCheckAtMs = nowMs;
      } else {
        AppUpdateManager.lastFailedPreviewCheckAtMs = nowMs;
        if (cached === null || !AppUpdateManager.hasAvailableUpdate()) {
          AppUpdateManager.latestInfoCache = info;
        }
      }
      return info;
    } finally {
      AppUpdateManager.previewRequest = null;
      AppUpdateManager.previewForceInFlight = false;
      AppUpdateManager.checkingNow = false;
    }
  }

  static async checkForUpdates(force: boolean = false): Promise<UpdateCheckInfo> {
    if (AppUpdateManager.usesPreviewChannel()) {
      return AppUpdateManager.checkPreview(force);
    }
    if (
      !force &&
      AppUpdateManager.latestInfoCache !== null &&
      AppUpdateManager.latestInfoCache.errorMessage.length === 0 &&
      (Date.now() - AppUpdateManager.lastCheckAtMs) < AppUpdateManager.CHECK_THROTTLE_MS
    ) {
      return AppUpdateManager.latestInfoCache;
    }
    AppUpdateManager.checkingNow = true;
    const req: http.HttpRequest = http.createHttp();
    try {
      const viaStatic: UpdateCheckInfo | null = await AppUpdateManager.tryFetchStableViaStaticManifestOrRedirect();
      if (viaStatic !== null) {
        AppUpdateManager.lastCheckAtMs = Date.now();
        AppUpdateManager.latestInfoCache = viaStatic;
        return viaStatic;
      }
      AppUpdateManager.releaseBackoff.check(AppUpdateManager.GITHUB_LATEST_RELEASE_API);
      const cachedPair: string[] | undefined = AppUpdateManager.etagBodyCache.get(AppUpdateManager.GITHUB_LATEST_RELEASE_API);
      const url: string = cachedPair !== undefined
        ? AppUpdateManager.GITHUB_LATEST_RELEASE_API
        : (AppUpdateManager.GITHUB_LATEST_RELEASE_API + '?_t=' + Date.now().toString());
      const reqHeaders: Record<string, string> = {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
      };
      if (cachedPair !== undefined && cachedPair[0].length > 0) {
        reqHeaders['If-None-Match'] = cachedPair[0];
      } else {
        reqHeaders['Cache-Control'] = 'no-cache';
      }
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: reqHeaders,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 10000
      };
      const res: http.HttpResponse = await req.request(url, opts);
      if (res.responseCode === 404) {
        const upToDate: UpdateCheckInfo = new UpdateCheckInfo();
        upToDate.hasUpdate = false;
        upToDate.currentVersion = AppUpdateManager.CURRENT_VERSION;
        upToDate.latestVersion = AppUpdateManager.CURRENT_VERSION;
        AppUpdateManager.lastCheckAtMs = Date.now();
        AppUpdateManager.latestInfoCache = upToDate;
        return upToDate;
      }
      if (res.responseCode === 403 || res.responseCode === 429) {
        throw AppUpdateManager.releaseBackoff.reject(
          AppUpdateManager.GITHUB_LATEST_RELEASE_API,
          res.responseCode,
          AppUpdateManager.readResponseHeader(res.header, 'retry-after'),
          AppUpdateManager.readResponseHeader(res.header, 'x-ratelimit-remaining'),
          AppUpdateManager.readResponseHeader(res.header, 'x-ratelimit-reset')
        );
      }
      let releaseRaw: string = '';
      if (res.responseCode === 304 && cachedPair !== undefined) {
        releaseRaw = cachedPair[1];
      } else if (res.responseCode >= 200 && res.responseCode < 300 && typeof res.result === 'string') {
        releaseRaw = res.result;
        const etag: string = AppUpdateManager.readResponseHeader(res.header, 'etag');
        if (etag.length > 0) {
          AppUpdateManager.etagBodyCache.set(AppUpdateManager.GITHUB_LATEST_RELEASE_API, [etag, releaseRaw]);
        }
      } else {
        throw new Error('GitHub 接口响应异常 (HTTP ' + res.responseCode.toString() + ')');
      }
      const parsedObj: Object = JSON.parse(releaseRaw) as Object;
      const root: Record<string, Object> | null = asRecord(parsedObj);
      const info: UpdateCheckInfo = AppUpdateManager.parseReleaseObject(root, false);
      AppUpdateManager.lastCheckAtMs = Date.now();
      AppUpdateManager.latestInfoCache = info;
      return info;
    } catch (err) {
      const isRateLimited: boolean = err instanceof ReleaseCheckRejectedError;
      DiagnosticLogger.warn('SYSTEM', 'AppUpdate', '检查更新失败: ' + (isRateLimited ? (err as ReleaseCheckRejectedError).message : JSON.stringify(err)));
      const errInfo: UpdateCheckInfo = new UpdateCheckInfo();
      errInfo.currentVersion = AppUpdateManager.CURRENT_VERSION;
      errInfo.latestVersion = AppUpdateManager.CURRENT_VERSION;
      errInfo.errorMessage = isRateLimited
        ? 'GitHub 请求受限 (HTTP 403/429)，请稍后重试'
        : '检查更新失败，请检查网络或稍后重试';
      return errInfo;
    } finally {
      AppUpdateManager.checkingNow = false;
      try {
        req.destroy();
      } catch (_) {
      }
    }
  }

  /**
   * 仅在用户主动通过「我的 -> Beta 版本」确认后调用（对齐 Android v1.1.59 `checkBetaUpdate`）：
   * - 查询 `/releases?per_page=20` 过滤 `!draft && prerelease`，选出 SemVer 最高的测试版；
   * - 绝不写入 `latestInfoCache` / `lastPromptedRelease` / 全局红点状态。
   */
  static async checkBetaUpdate(): Promise<UpdateCheckInfo> {
    if (AppUpdateManager.usesPreviewChannel()) {
      return AppUpdateManager.checkPreview(true);
    }
    AppUpdateManager.betaCheckingNow = true;
    const req: http.HttpRequest = http.createHttp();
    try {
      const viaStaticBeta: UpdateCheckInfo | null = await AppUpdateManager.tryFetchBetaViaStaticManifest();
      if (viaStaticBeta !== null) {
        AppUpdateManager.betaInfoCache = viaStaticBeta;
        return viaStaticBeta;
      }
      AppUpdateManager.releaseBackoff.check(AppUpdateManager.GITHUB_RELEASES_LIST_API);
      const cachedPair: string[] | undefined = AppUpdateManager.etagBodyCache.get(AppUpdateManager.GITHUB_RELEASES_LIST_API);
      const url: string = cachedPair !== undefined
        ? AppUpdateManager.GITHUB_RELEASES_LIST_API
        : (AppUpdateManager.GITHUB_RELEASES_LIST_API + '&_t=' + Date.now().toString());
      const reqHeaders: Record<string, string> = {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
      };
      if (cachedPair !== undefined && cachedPair[0].length > 0) {
        reqHeaders['If-None-Match'] = cachedPair[0];
      } else {
        reqHeaders['Cache-Control'] = 'no-cache';
      }
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: reqHeaders,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 10000
      };
      const res: http.HttpResponse = await req.request(url, opts);
      if (res.responseCode === 404) {
        const emptyBeta: UpdateCheckInfo = new UpdateCheckInfo();
        emptyBeta.isPrerelease = true;
        emptyBeta.hasUpdate = false;
        AppUpdateManager.betaInfoCache = emptyBeta;
        return emptyBeta;
      }
      if (res.responseCode === 403 || res.responseCode === 429) {
        throw AppUpdateManager.releaseBackoff.reject(
          AppUpdateManager.GITHUB_RELEASES_LIST_API,
          res.responseCode,
          AppUpdateManager.readResponseHeader(res.header, 'retry-after'),
          AppUpdateManager.readResponseHeader(res.header, 'x-ratelimit-remaining'),
          AppUpdateManager.readResponseHeader(res.header, 'x-ratelimit-reset')
        );
      }
      let releasesRaw: string = '';
      if (res.responseCode === 304 && cachedPair !== undefined) {
        releasesRaw = cachedPair[1];
      } else if (res.responseCode >= 200 && res.responseCode < 300 && typeof res.result === 'string') {
        releasesRaw = res.result;
        const etag: string = AppUpdateManager.readResponseHeader(res.header, 'etag');
        if (etag.length > 0) {
          AppUpdateManager.etagBodyCache.set(AppUpdateManager.GITHUB_RELEASES_LIST_API, [etag, releasesRaw]);
        }
      } else {
        throw new Error('GitHub Beta 接口响应异常 (HTTP ' + res.responseCode.toString() + ')');
      }
      const parsedArr: Object[] = asArray(JSON.parse(releasesRaw) as Object);
      let bestBeta: UpdateCheckInfo | null = null;
      for (let i = 0; i < parsedArr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(parsedArr[i]);
        if (rec === null || readBool(rec, 'draft', false) || !readBool(rec, 'prerelease', false)) {
          continue;
        }
        const cand: UpdateCheckInfo = AppUpdateManager.parseReleaseObject(rec, true);
        if (bestBeta === null || AppUpdateManager.compareSemver(cand.latestVersion, bestBeta.latestVersion) > 0) {
          bestBeta = cand;
        }
      }
      if (bestBeta === null) {
        const none: UpdateCheckInfo = new UpdateCheckInfo();
        none.isPrerelease = true;
        none.hasUpdate = false;
        AppUpdateManager.betaInfoCache = none;
        return none;
      }
      AppUpdateManager.betaInfoCache = bestBeta;
      return bestBeta;
    } catch (err) {
      const isRateLimited: boolean = err instanceof ReleaseCheckRejectedError;
      DiagnosticLogger.warn('SYSTEM', 'AppUpdate', '检查 Beta 版本失败: ' + (isRateLimited ? (err as ReleaseCheckRejectedError).message : JSON.stringify(err)));
      const errInfo: UpdateCheckInfo = new UpdateCheckInfo();
      errInfo.isPrerelease = true;
      errInfo.errorMessage = isRateLimited
        ? 'GitHub 请求受限 (HTTP 403/429)，请稍后重试'
        : '检查 Beta 测试版失败，请检查网络或稍后重试';
      return errInfo;
    } finally {
      AppUpdateManager.betaCheckingNow = false;
      try {
        req.destroy();
      } catch (_) {
      }
    }
  }

  static evaluateAnnouncementRaw(
    rawJson: string,
    dismissedIds: string[],
    nowEpochMs: number = Date.now()
  ): AppAnnouncementInfo {
    const out: AppAnnouncementInfo = new AppAnnouncementInfo();
    const argsObj: Record<string, Object> = {};
    argsObj['rawJson'] = rawJson;
    argsObj['platform'] = 'harmony';
    argsObj['appVersion'] = AppUpdateManager.CURRENT_VERSION;
    argsObj['nowEpochMs'] = nowEpochMs;
    argsObj['dismissedIds'] = dismissedIds;
    const rec: Record<string, Object> | null = HarmonyRustSync.callObj(
      'ug_evaluate_announcement',
      JSON.stringify(argsObj)
    );
    if (rec === null) {
      out.reason = 'bridge_unavailable';
      return out;
    }
    out.active = readBool(rec, 'active', false);
    out.reason = readStr(rec, 'reason', '');
    out.id = readStr(rec, 'id', '');
    out.display = readStr(rec, 'display', 'banner');
    out.level = readStr(rec, 'level', 'info');
    out.title = readStr(rec, 'title', '');
    out.body = readStr(rec, 'body', '');
    out.topicId = Math.max(0, Math.floor(readNum(rec, 'topicId', 0)));
    out.actionText = readStr(rec, 'actionText', '');
    return out;
  }

  static dismissAnnouncement(id: string): void {
    const clean: string = id.trim();
    if (clean.length === 0) {
      return;
    }
    SessionStore.recordDismissedAnnouncementId(clean);
    if (AppUpdateManager.activeAnnouncementCache !== null &&
      AppUpdateManager.activeAnnouncementCache.id === clean) {
      AppUpdateManager.activeAnnouncementCache = null;
    }
  }

  static resetAnnouncementStateForTest(): void {
    AppUpdateManager.activeAnnouncementCache = null;
    AppUpdateManager.lastAnnouncementCheckAtMs = 0;
    AppUpdateManager.announcementCheckingNow = false;
  }

  static filterUndismissedAnnouncement(info: AppAnnouncementInfo | null): AppAnnouncementInfo | null {
    if (info === null || !info.active || info.id.length === 0) {
      return null;
    }
    const dismissed: string[] = SessionStore.loadDismissedAnnouncementIds();
    for (let i = 0; i < dismissed.length; i++) {
      if (dismissed[i] === info.id) {
        if (AppUpdateManager.activeAnnouncementCache !== null &&
          AppUpdateManager.activeAnnouncementCache.id === info.id) {
          AppUpdateManager.activeAnnouncementCache = null;
        }
        return null;
      }
    }
    return info;
  }

  static async checkAnnouncement(force: boolean = false): Promise<AppAnnouncementInfo | null> {
    const now: number = Date.now();
    if (!force &&
      AppUpdateManager.lastAnnouncementCheckAtMs > 0 &&
      (now - AppUpdateManager.lastAnnouncementCheckAtMs) < AppUpdateManager.ANNOUNCEMENT_COOLDOWN_MS) {
      return AppUpdateManager.filterUndismissedAnnouncement(AppUpdateManager.activeAnnouncementCache);
    }
    if (AppUpdateManager.announcementCheckingNow) {
      return AppUpdateManager.filterUndismissedAnnouncement(AppUpdateManager.activeAnnouncementCache);
    }
    AppUpdateManager.announcementCheckingNow = true;
    const req: http.HttpRequest = http.createHttp();
    try {
      const targetUrl: string = AppUpdateManager.PAGES_ANNOUNCEMENT_URL + '?_t=' + now.toString();
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        usingCache: false,
        maxLimit: AppUpdateManager.MAX_ANNOUNCEMENT_BYTES,
        header: {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
          'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
        },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 10000
      };
      const res: http.HttpResponse = await req.request(targetUrl, opts);
      AppUpdateManager.lastAnnouncementCheckAtMs = Date.now();
      if (res.responseCode < 200 || res.responseCode >= 300) {
        return AppUpdateManager.filterUndismissedAnnouncement(AppUpdateManager.activeAnnouncementCache);
      }
      const rawText: string = typeof res.result === 'string' ? res.result : '';
      if (rawText.length === 0 || rawText.length > AppUpdateManager.MAX_ANNOUNCEMENT_BYTES) {
        return AppUpdateManager.filterUndismissedAnnouncement(AppUpdateManager.activeAnnouncementCache);
      }
      const dismissed: string[] = SessionStore.loadDismissedAnnouncementIds();
      const evaluated: AppAnnouncementInfo = AppUpdateManager.evaluateAnnouncementRaw(rawText, dismissed);
      const next: AppAnnouncementInfo | null = AppUpdateManager.filterUndismissedAnnouncement(
        (evaluated.active && evaluated.id.length > 0) ? evaluated : null
      );
      AppUpdateManager.activeAnnouncementCache = next;
      return next;
    } catch (_err) {
      AppUpdateManager.lastAnnouncementCheckAtMs = Date.now();
      return AppUpdateManager.filterUndismissedAnnouncement(AppUpdateManager.activeAnnouncementCache);
    } finally {
      AppUpdateManager.announcementCheckingNow = false;
      try {
        req.destroy();
      } catch (_ignore) {
      }
    }
  }
}
