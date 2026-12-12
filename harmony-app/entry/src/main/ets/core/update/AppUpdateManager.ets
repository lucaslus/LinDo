import { http } from '@kit.NetworkKit';
import { DiagnosticLogger } from '../diagnostics/DiagnosticLogger';
import { asArray, asRecord, readBool, readStr } from '../model/LinuxDoModels';
import { SessionStore } from '../storage/SessionStore';

class SemverParts {
  core: number[] = [0, 0, 0];
  pre: string[] | null = null;
}

export class UpdateCheckInfo {
  hasUpdate: boolean = false;
  hasHapAsset: boolean = false;
  shouldAutoPrompt: boolean = false;
  isPrerelease: boolean = false;
  currentVersion: string = '1.1.59';
  latestVersion: string = '1.1.59';
  tagName: string = 'v1.1.59';
  notes: string[] = [];
  releaseUrl: string = 'https://github.com/lucaslus/LinDo/releases';
  updatedAt: string = '';
  errorMessage: string = '';
}

/**
 * GitHub Release 更新检查器（1:1 对齐 Android `AppUpdateManager.kt` v1.1.59，含 Beta 尝鲜通道）。
 */
export class AppUpdateManager {
  static readonly GITHUB_LATEST_RELEASE_API: string = 'https://api.github.com/repos/lucaslus/LinDo/releases/latest';
  static readonly GITHUB_RELEASES_LIST_API: string = 'https://api.github.com/repos/lucaslus/LinDo/releases?per_page=20';
  static readonly DOWNLOAD_PAGE_URL: string = 'https://github.com/lucaslus/LinDo/releases';
  static readonly CURRENT_VERSION: string = '1.1.59';
  private static readonly CHECK_THROTTLE_MS: number = 30 * 60_000;

  private static latestInfoCache: UpdateCheckInfo | null = null;
  private static betaInfoCache: UpdateCheckInfo | null = null;
  private static checkingNow: boolean = false;
  private static betaCheckingNow: boolean = false;
  private static lastCheckAtMs: number = 0;

  static getLatestInfo(): UpdateCheckInfo | null {
    return AppUpdateManager.latestInfoCache;
  }

  static getBetaInfo(): UpdateCheckInfo | null {
    return AppUpdateManager.betaInfoCache;
  }

  static hasAvailableUpdate(): boolean {
    return AppUpdateManager.latestInfoCache !== null &&
      AppUpdateManager.latestInfoCache.hasUpdate &&
      AppUpdateManager.latestInfoCache.hasHapAsset &&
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
      if (name.endsWith('.hap')) {
        const dl: string = readStr(a, 'browser_download_url', '').trim();
        if (AppUpdateManager.isAllowedUpdateDownloadUrl(dl)) {
          info.releaseUrl = dl;
          hasHapAsset = true;
          break;
        }
      }
    }
    info.hasHapAsset = hasHapAsset;
    const newerSemver: boolean = AppUpdateManager.compareSemver(info.latestVersion, info.currentVersion) > 0;
    const eligible: boolean = !isDraft && (allowPrerelease ? isPre : !isPre);
    info.hasUpdate = eligible && newerSemver;
    const promptedTag: string = SessionStore.loadLastPromptedRelease();
    info.shouldAutoPrompt = !allowPrerelease && info.hasUpdate && hasHapAsset && promptedTag !== info.tagName;
    return info;
  }

  static async checkForUpdates(force: boolean = false): Promise<UpdateCheckInfo> {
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
      const url: string = AppUpdateManager.GITHUB_LATEST_RELEASE_API + '?_t=' + Date.now().toString();
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: {
          'Accept': 'application/vnd.github+json',
          'Cache-Control': 'no-cache',
          'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
        },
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
      if (res.responseCode < 200 || res.responseCode >= 300 || typeof res.result !== 'string') {
        throw new Error('GitHub 接口响应异常 (HTTP ' + res.responseCode.toString() + ')');
      }
      const parsedObj: Object = JSON.parse(res.result) as Object;
      const root: Record<string, Object> | null = asRecord(parsedObj);
      const info: UpdateCheckInfo = AppUpdateManager.parseReleaseObject(root, false);
      AppUpdateManager.lastCheckAtMs = Date.now();
      AppUpdateManager.latestInfoCache = info;
      return info;
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'AppUpdate', '检查更新失败: ' + JSON.stringify(err));
      const errInfo: UpdateCheckInfo = new UpdateCheckInfo();
      errInfo.currentVersion = AppUpdateManager.CURRENT_VERSION;
      errInfo.latestVersion = AppUpdateManager.CURRENT_VERSION;
      errInfo.errorMessage = '检查更新失败，请检查网络或稍后重试';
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
    AppUpdateManager.betaCheckingNow = true;
    const req: http.HttpRequest = http.createHttp();
    try {
      const url: string = AppUpdateManager.GITHUB_RELEASES_LIST_API + '&_t=' + Date.now().toString();
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: {
          'Accept': 'application/vnd.github+json',
          'Cache-Control': 'no-cache',
          'User-Agent': 'Lindo-Harmony/' + AppUpdateManager.CURRENT_VERSION
        },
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
      if (res.responseCode < 200 || res.responseCode >= 300 || typeof res.result !== 'string') {
        throw new Error('GitHub Beta 接口响应异常 (HTTP ' + res.responseCode.toString() + ')');
      }
      const parsedArr: Object[] = asArray(JSON.parse(res.result) as Object);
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
      DiagnosticLogger.warn('SYSTEM', 'AppUpdate', '检查 Beta 版本失败: ' + JSON.stringify(err));
      const errInfo: UpdateCheckInfo = new UpdateCheckInfo();
      errInfo.isPrerelease = true;
      errInfo.errorMessage = '检查 Beta 测试版失败，请检查网络或稍后重试';
      return errInfo;
    } finally {
      AppUpdateManager.betaCheckingNow = false;
      try {
        req.destroy();
      } catch (_) {
      }
    }
  }
}
