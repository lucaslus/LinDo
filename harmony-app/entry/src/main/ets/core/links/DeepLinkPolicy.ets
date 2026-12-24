/**
 * 1:1 对齐 Android `AndroidDeepLinkPolicy.kt` (`LD-027`) + `AndroidOrientationPolicy.kt` (`LD-094`)
 * + `CommunityPanel.kt` / `MiniAppsPanel.kt` (`AppLibrary` / `SavedApp` / `wikiEntries`)。
 * 纯无 `@kit` 依赖模块，便于本地单元测试全覆盖验证。
 */
import { asArray, asRecord, readBool, readStr } from '../model/LinuxDoModels';
import { HarmonyRustSync } from '../network/LindoCoreSyncDispatcher';

export class HarmonyOrientationPolicy {
  static readonly TABLET_OR_UNFOLDED_SW_VP_THRESHOLD: number = 600;

  static shouldLockPortrait(lockPhonePortrait: boolean, smallestScreenWidthVp: number): boolean {
    if (!lockPhonePortrait || !Number.isFinite(smallestScreenWidthVp) || smallestScreenWidthVp <= 0) {
      return false;
    }
    return smallestScreenWidthVp < HarmonyOrientationPolicy.TABLET_OR_UNFOLDED_SW_VP_THRESHOLD;
  }
}

export class HarmonyDeepLinkPolicy {
  static extractInAppRouteUrl(rawUri: string): string | null {
    const resolved: string = HarmonyRustSync.callStr(
      'extract_in_app_route_url',
      '{"uri":' + HarmonyRustSync.encodeStr(rawUri) + '}',
      ''
    );
    return resolved.length > 0 ? resolved : null;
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
