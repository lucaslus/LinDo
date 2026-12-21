/**
 * 1:1 对齐 Android `AndroidDeepLinkPolicy.kt` (`LD-027`) + `AndroidOrientationPolicy.kt` (`LD-094`)
 * + `CommunityPanel.kt` / `MiniAppsPanel.kt` (`AppLibrary` / `SavedApp` / `wikiEntries`)。
 * 纯无 `@kit` 依赖模块，便于本地单元测试全覆盖验证。
 */
import { asArray, asRecord, readBool, readStr } from '../model/LinuxDoModels';
import { LindoCoreSyncDispatcher } from '../network/LindoCoreSyncDispatcher';
import { FeatureLinks, NativeFeature } from './FeatureLinks';

export class HarmonyOrientationPolicy {
  static readonly TABLET_OR_UNFOLDED_SW_VP_THRESHOLD: number = 600;

  static shouldLockPortrait(lockPhonePortrait: boolean, smallestScreenWidthVp: number): boolean {
    if (!lockPhonePortrait || !Number.isFinite(smallestScreenWidthVp) || smallestScreenWidthVp <= 0) {
      return false;
    }
    return smallestScreenWidthVp < HarmonyOrientationPolicy.TABLET_OR_UNFOLDED_SW_VP_THRESHOLD;
  }
}

class ParsedBasicUri {
  scheme: string = '';
  userInfo: string = '';
  host: string = '';
  port: number = -1;
  rawPath: string = '';
  decodedPath: string = '';
  rawQuery: string = '';
  rawFragment: string = '';
}

function parseBasicUri(raw: string): ParsedBasicUri | null {
  const schemeSep: number = raw.indexOf('://');
  if (schemeSep <= 0) {
    return null;
  }
  const scheme: string = raw.slice(0, schemeSep).toLowerCase();
  if (!/^[a-z][a-z0-9+.-]*$/.test(scheme)) {
    return null;
  }
  let rest: string = raw.slice(schemeSep + 3);
  let rawFragment: string = '';
  const hashIdx: number = rest.indexOf('#');
  if (hashIdx >= 0) {
    rawFragment = rest.slice(hashIdx + 1);
    rest = rest.slice(0, hashIdx);
  }
  let rawQuery: string = '';
  const qIdx: number = rest.indexOf('?');
  if (qIdx >= 0) {
    rawQuery = rest.slice(qIdx + 1);
    rest = rest.slice(0, qIdx);
  }
  if (rest.includes('\\')) {
    return null;
  }
  const slashIdx: number = rest.indexOf('/');
  const authority: string = slashIdx >= 0 ? rest.slice(0, slashIdx) : rest;
  const rawPath: string = slashIdx >= 0 ? rest.slice(slashIdx) : '';
  if (authority.length === 0) {
    return null;
  }
  const atIdx: number = authority.indexOf('@');
  if (atIdx >= 0) {
    return null;
  }
  let host: string = authority;
  let port: number = -1;
  const colonIdx: number = authority.lastIndexOf(':');
  if (colonIdx >= 0 && !authority.endsWith(']')) {
    const portStr: string = authority.slice(colonIdx + 1);
    if (!/^\d+$/.test(portStr)) {
      return null;
    }
    port = Number(portStr);
    if (!Number.isFinite(port) || port <= 0 || port > 65535) {
      return null;
    }
    host = authority.slice(0, colonIdx);
  }
  if (host.length === 0) {
    return null;
  }
  let decodedPath: string = rawPath;
  if (rawPath.length > 0) {
    try {
      decodedPath = decodeURIComponent(rawPath);
    } catch (_err) {
      return null;
    }
  }
  const out: ParsedBasicUri = new ParsedBasicUri();
  out.scheme = scheme;
  out.host = host.toLowerCase();
  out.port = port;
  out.rawPath = rawPath;
  out.decodedPath = decodedPath;
  out.rawQuery = rawQuery;
  out.rawFragment = rawFragment;
  return out;
}

export class HarmonyDeepLinkPolicy {
  private static readonly BLOCKED_PREFIXES: string[] = [
    '/user-api-key',
    '/login',
    '/session',
    '/challenge',
    '/auth'
  ];
  private static readonly SAFE_SLUG_RE: RegExp = /^[a-zA-Z0-9_-]{1,48}$/;

  static extractInAppRouteUrl(rawUri: string): string | null {
    if (LindoCoreSyncDispatcher.hasInvoker()) {
      const rec: Record<string, Object> | null = LindoCoreSyncDispatcher.callSyncRecord(
        'extract_in_app_route_url',
        '{"uri":' + JSON.stringify(rawUri) + '}'
      );
      if (rec !== null && readBool(rec, 'ok', false)) {
        const resolved: string = readStr(rec, 'value', '');
        return resolved.length > 0 ? resolved : null;
      }
    }
    const trimmed: string = rawUri.trim();
    if (trimmed.length === 0 || trimmed.length > 2048) {
      return null;
    }
    for (let i = 0; i < trimmed.length; i++) {
      const code: number = trimmed.charCodeAt(i);
      if (code < 32 || code === 127 || /\s/.test(trimmed.charAt(i))) {
        return null;
      }
    }
    const uri: ParsedBasicUri | null = parseBasicUri(trimmed);
    if (uri === null) {
      return null;
    }
    if (HarmonyDeepLinkPolicy.hasWebOneQueryParam(uri.rawQuery) || uri.rawFragment.toLowerCase() === 'lindo-verify') {
      return null;
    }

    if (uri.scheme === 'lindo') {
      if (uri.host !== 'go' || uri.port !== -1) {
        return null;
      }
      if (HarmonyDeepLinkPolicy.isAllowedHttpsContentPath(uri.rawPath, uri.decodedPath)) {
        return HarmonyDeepLinkPolicy.buildNormalizedHttpsUrl(uri.rawPath, uri.rawQuery, uri.rawFragment);
      }
      const trimmedSlug: string = uri.rawPath.replace(/^\/+|\/+$/g, '');
      const featureCandidate: string = 'lindo://go/' + trimmedSlug;
      const feature: NativeFeature | null = FeatureLinks.resolveFeature(featureCandidate);
      if (feature !== null) {
        return feature.url;
      }
      if (trimmedSlug.length > 0 && HarmonyDeepLinkPolicy.SAFE_SLUG_RE.test(trimmedSlug)) {
        return 'lindo://go/' + trimmedSlug;
      }
      return null;
    }

    if (uri.scheme !== 'https') {
      return null;
    }
    if (uri.host !== 'linux.do' && uri.host !== 'www.linux.do') {
      return null;
    }
    if (uri.port !== -1 && uri.port !== 443) {
      return null;
    }
    if (!HarmonyDeepLinkPolicy.isAllowedHttpsContentPath(uri.rawPath, uri.decodedPath)) {
      return null;
    }
    return HarmonyDeepLinkPolicy.buildNormalizedHttpsUrl(uri.rawPath, uri.rawQuery, uri.rawFragment);
  }

  private static hasWebOneQueryParam(rawQuery: string): boolean {
    if (rawQuery.trim().length === 0) {
      return false;
    }
    const pairs: string[] = rawQuery.split('&');
    for (let i = 0; i < pairs.length; i++) {
      const clean: string = pairs[i].trim();
      if (clean.toLowerCase() === 'web=1') {
        return true;
      }
      const eq: number = clean.indexOf('=');
      if (eq > 0) {
        const k: string = clean.slice(0, eq).trim().toLowerCase();
        const v: string = clean.slice(eq + 1).trim().toLowerCase();
        if (k === 'web' && v === '1') {
          return true;
        }
      }
    }
    return false;
  }

  private static isAllowedHttpsContentPath(rawPath: string, decodedPath: string): boolean {
    if (rawPath.length === 0 || !rawPath.startsWith('/')) {
      return false;
    }
    if (rawPath.startsWith('//') || rawPath.includes('//') || decodedPath.includes('\\')) {
      return false;
    }
    const segments: string[] = decodedPath.split('/');
    for (let i = 0; i < segments.length; i++) {
      if (segments[i] === '..' || segments[i] === '.') {
        return false;
      }
    }
    const lowerDecoded: string = decodedPath.toLowerCase();
    const lowerRaw: string = rawPath.toLowerCase();
    for (let i = 0; i < HarmonyDeepLinkPolicy.BLOCKED_PREFIXES.length; i++) {
      const blocked: string = HarmonyDeepLinkPolicy.BLOCKED_PREFIXES[i];
      if (
        HarmonyDeepLinkPolicy.matchesPathSegmentPrefix(lowerDecoded, blocked) ||
        HarmonyDeepLinkPolicy.matchesPathSegmentPrefix(lowerRaw, blocked)
      ) {
        return false;
      }
    }
    const contentPrefixes: string[] = ['/t/', '/p/', '/c/', '/tag/', '/tags/', '/u/'];
    for (let i = 0; i < contentPrefixes.length; i++) {
      const p: string = contentPrefixes[i];
      if (HarmonyDeepLinkPolicy.hasNonEmptyTail(rawPath, p) && HarmonyDeepLinkPolicy.hasNonEmptyTail(decodedPath, p)) {
        return true;
      }
    }
    if (
      HarmonyDeepLinkPolicy.matchesPathSegmentPrefix(lowerRaw, '/badges') &&
      HarmonyDeepLinkPolicy.matchesPathSegmentPrefix(lowerDecoded, '/badges')
    ) {
      return true;
    }
    return false;
  }

  private static hasNonEmptyTail(path: string, prefix: string): boolean {
    if (!path.toLowerCase().startsWith(prefix)) {
      return false;
    }
    return path.slice(prefix.length).replace(/^\/+|\/+$/g, '').length > 0;
  }

  private static matchesPathSegmentPrefix(lowerPath: string, prefix: string): boolean {
    if (!lowerPath.startsWith(prefix)) {
      return false;
    }
    if (lowerPath.length === prefix.length) {
      return true;
    }
    return lowerPath.charAt(prefix.length) === '/';
  }

  private static buildNormalizedHttpsUrl(rawPath: string, rawQuery: string, rawFragment: string): string {
    let url: string = 'https://linux.do' + rawPath;
    if (rawQuery.trim().length > 0) {
      url += '?' + rawQuery;
    }
    if (rawFragment.trim().length > 0) {
      url += '#' + rawFragment;
    }
    return url;
  }
}

// ============================================================================
// 应用广场 (`MiniAppsPanel`) & 社区 Wiki (`WikiDirectory`) 纯数据契约与按账号持久化
// ============================================================================

export class MiniAppServiceDef {
  readonly url: string;
  readonly title: string;
  readonly subtitle: string;
  readonly iconName: string;
  readonly colorHex: string;

  constructor(url: string, title: string, subtitle: string, iconName: string, colorHex: string) {
    this.url = url;
    this.title = title;
    this.subtitle = subtitle;
    this.iconName = iconName;
    this.colorHex = colorHex;
  }
}

export class WikiGuideEntryDef {
  readonly title: string;
  readonly slug: string;
  readonly url: string;
  readonly iconName: string;

  constructor(title: string, slug: string, iconName: string) {
    this.title = title;
    this.slug = slug;
    this.url = 'https://wiki.linux.do/' + slug;
    this.iconName = iconName;
  }
}

export const MINI_APP_SERVICES: MiniAppServiceDef[] = [
  new MiniAppServiceDef('https://hub.linux.do/', 'LD Hub', 'AI 工具与服务', 'Sparkles', '#9067DB'),
  new MiniAppServiceDef('https://credit.linux.do/', 'Credit 积分', '积分余额与交易记录', 'Coins', '#D38A16'),
  new MiniAppServiceDef('https://cdk.linux.do/', 'CDK 分发', '发布与领取社区福利', 'Gift', '#DA5586'),
  new MiniAppServiceDef('https://lottery.linux.do/', '社区抽奖', '发起或参与抽奖', 'Trophy', '#E67532')
];

export const WIKI_GUIDE_ENTRIES: WikiGuideEntryDef[] = [
  new WikiGuideEntryDef('社区文化', 'LinuxDo/culture', 'BookOpen'),
  new WikiGuideEntryDef('社区守则', 'LinuxDo/rules', 'ShieldCheck'),
  new WikiGuideEntryDef('信任等级', 'LinuxDo/trustlevel', 'AwardBadge'),
  new WikiGuideEntryDef('管理者组', 'LinuxDo/administrator', 'Users'),
  new WikiGuideEntryDef('社区邮箱', 'Community/LinuxDoWebMail', 'AtSign'),
  new WikiGuideEntryDef('社区抽奖指南', 'Community/LinuxDoLottery', 'Trophy'),
  new WikiGuideEntryDef('社区元宇宙', 'Community/LinuxDoMetaverse', 'Globe'),
  new WikiGuideEntryDef('VPS', 'Encyclopedia/Cant/VPS', 'CloudServer')
];

const MINI_APP_URL_RE: RegExp = /^https:\/\/linux\.do\/apps\/([a-zA-Z0-9_-]{1,100})\/?(?:[?#].*)?$/;

export class SavedMiniApp {
  url: string = '';
  title: string = '';
  favorite: boolean = false;
  opened: boolean = true;

  constructor(url: string = '', title: string = '', favorite: boolean = false, opened: boolean = true) {
    this.url = url;
    this.title = title;
    this.favorite = favorite;
    this.opened = opened;
  }

  get isMiniApp(): boolean {
    return this.url.startsWith('https://linux.do/apps/');
  }

  cloneWith(title?: string, favorite?: boolean, opened?: boolean): SavedMiniApp {
    return new SavedMiniApp(
      this.url,
      title !== undefined ? title : this.title,
      favorite !== undefined ? favorite : this.favorite,
      opened !== undefined ? opened : this.opened
    );
  }
}

export function findMiniAppService(url: string): MiniAppServiceDef | null {
  for (let i = 0; i < MINI_APP_SERVICES.length; i++) {
    if (MINI_APP_SERVICES[i].url === url) {
      return MINI_APP_SERVICES[i];
    }
  }
  return null;
}

export function findWikiGuideByUrl(url: string): WikiGuideEntryDef | null {
  for (let i = 0; i < WIKI_GUIDE_ENTRIES.length; i++) {
    if (WIKI_GUIDE_ENTRIES[i].url === url) {
      return WIKI_GUIDE_ENTRIES[i];
    }
  }
  return null;
}

export function parseSavedMiniApp(rawUrl: string): SavedMiniApp | null {
  const trimmed: string = rawUrl.trim();
  if (trimmed.length === 0) {
    return null;
  }
  const svc: MiniAppServiceDef | null = findMiniAppService(trimmed);
  if (svc !== null) {
    return new SavedMiniApp(svc.url, svc.title, false, true);
  }
  if (trimmed.startsWith('https://wiki.linux.do/')) {
    const guide: WikiGuideEntryDef | null = findWikiGuideByUrl(trimmed);
    return guide !== null ? new SavedMiniApp(guide.url, guide.title, false, true) : null;
  }
  const m: RegExpExecArray | null = MINI_APP_URL_RE.exec(trimmed);
  if (m === null || (m[1] ?? '').length === 0) {
    return null;
  }
  const id: string = m[1] ?? '';
  return new SavedMiniApp('https://linux.do/apps/' + id, id, false, true);
}

export function parseMiniAppLinkOnly(rawText: string): SavedMiniApp | null {
  const parsed: SavedMiniApp | null = parseSavedMiniApp(rawText);
  return parsed !== null && parsed.isMiniApp ? parsed : null;
}

export class MiniAppLibrary {
  static read: ((owner: string) => string) | null = null;
  static write: ((owner: string, jsonStr: string) => void) | null = null;

  static load(owner: string): SavedMiniApp[] {
    const raw: string = MiniAppLibrary.read !== null ? MiniAppLibrary.read(owner) : '';
    if (raw.trim().length === 0) {
      return [];
    }
    try {
      const arr: Object[] = asArray(JSON.parse(raw) as Object);
      const seen: Set<string> = new Set<string>();
      const out: SavedMiniApp[] = [];
      for (let i = 0; i < arr.length; i++) {
        const rec: Record<string, Object> | null = asRecord(arr[i]);
        if (rec === null) {
          continue;
        }
        const url: string = readStr(rec, 'url', '').trim();
        const canonical: SavedMiniApp | null = parseSavedMiniApp(url);
        if (canonical === null || canonical.url !== url || seen.has(url)) {
          continue;
        }
        seen.add(url);
        const title: string = readStr(rec, 'title', canonical.title).trim();
        const favorite: boolean = readBool(rec, 'favorite', false);
        const opened: boolean = readBool(rec, 'opened', true);
        out.push(new SavedMiniApp(url, title.length > 0 ? title.slice(0, 64) : canonical.title, favorite, opened));
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  static save(owner: string, entries: SavedMiniApp[]): SavedMiniApp[] {
    let recentCount: number = 0;
    const seen: Set<string> = new Set<string>();
    const kept: SavedMiniApp[] = [];
    for (let i = 0; i < entries.length; i++) {
      const e: SavedMiniApp = entries[i];
      if (seen.has(e.url)) {
        continue;
      }
      seen.add(e.url);
      let keep: boolean = false;
      if (e.favorite) {
        keep = true;
        if (e.opened) {
          recentCount += 1;
        }
      } else if (e.opened && recentCount < 30) {
        recentCount += 1;
        keep = true;
      }
      if (keep) {
        kept.push(new SavedMiniApp(e.url, e.title, e.favorite, e.opened));
      }
    }
    if (MiniAppLibrary.write !== null) {
      MiniAppLibrary.write(owner, kept.length > 0 ? JSON.stringify(kept) : '');
    }
    return kept;
  }

  static update(owner: string, entries: SavedMiniApp[], item: SavedMiniApp, launch: boolean): SavedMiniApp[] {
    let exists: boolean = false;
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].url === item.url) {
        exists = true;
        break;
      }
    }
    const next: SavedMiniApp[] = [];
    if (launch || !exists) {
      next.push(item);
      for (let i = 0; i < entries.length; i++) {
        if (entries[i].url !== item.url) {
          next.push(entries[i]);
        }
      }
    } else {
      for (let i = 0; i < entries.length; i++) {
        next.push(entries[i].url === item.url ? item : entries[i]);
      }
    }
    return MiniAppLibrary.save(owner, next);
  }

  static record(owner: string, url: string, customTitle: string = ''): void {
    const parsed: SavedMiniApp | null = parseSavedMiniApp(url);
    if (parsed === null) {
      return;
    }
    const trimmedTitle: string = customTitle.trim();
    const candidateTitle: string = trimmedTitle.length > 0 ? trimmedTitle.slice(0, 64) : parsed.title;
    const existing: SavedMiniApp[] = MiniAppLibrary.load(owner);
    let previous: SavedMiniApp | null = null;
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].url === parsed.url) {
        previous = existing[i];
        break;
      }
    }
    const item: SavedMiniApp = previous !== null
      ? new SavedMiniApp(
          parsed.url,
          previous.title === parsed.title ? candidateTitle : previous.title,
          previous.favorite,
          true
        )
      : new SavedMiniApp(parsed.url, candidateTitle, false, true);
    if (
      existing.length > 0 &&
      existing[0].url === item.url &&
      existing[0].title === item.title &&
      existing[0].favorite === item.favorite &&
      existing[0].opened === item.opened
    ) {
      return;
    }
    MiniAppLibrary.update(owner, existing, item, true);
  }
}
