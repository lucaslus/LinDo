/**
 * Linux.do 社区专属规则与站点定制引擎（1:1 对齐 Android `LinuxDoSiteRules.kt`）。
 */
export enum ExternalUrlSafetyTier {
  INTERNAL = 0,
  TRUSTED = 1,
  STANDARD = 2,
  RISKY = 3,
  BLOCKED = 4
}

export class ExternalUrlAssessment {
  tier: ExternalUrlSafetyTier;
  normalizedUrl: string;
  hostname: string;
  canRememberHost: boolean;
  riskReason: string;

  constructor(
    tier: ExternalUrlSafetyTier,
    normalizedUrl: string,
    hostname: string,
    canRememberHost: boolean,
    riskReason: string = ''
  ) {
    this.tier = tier;
    this.normalizedUrl = normalizedUrl;
    this.hostname = hostname;
    this.canRememberHost = canRememberHost;
    this.riskReason = riskReason;
  }
}

export type InternalRouteKind = 'topic' | 'post' | 'user' | 'category' | 'tag' | 'search' | 'chat' | 'badges';

export type ForumSpecialEmbedKind = 'red_envelope' | 'cdk' | 'mini_app';

export class ForumSpecialEmbedSpec {
  kind: ForumSpecialEmbedKind;
  host: string;
  title: string;
  subtitle: string;
  ctaLabel: string;
  compactSheet: boolean;

  constructor(
    kind: ForumSpecialEmbedKind,
    host: string,
    title: string,
    subtitle: string,
    ctaLabel: string,
    compactSheet: boolean = true
  ) {
    this.kind = kind;
    this.host = host;
    this.title = title;
    this.subtitle = subtitle;
    this.ctaLabel = ctaLabel;
    this.compactSheet = compactSheet;
  }
}

export class LinuxDoInternalRoute {
  kind: InternalRouteKind;
  topicId: number;
  postNumber: number;
  postId: number;
  username: string;
  categoryId: number;
  categorySlug: string;
  tag: string;
  searchQuery: string;
  chatChannelId: number;
  chatMessageId: number;

  constructor(
    kind: InternalRouteKind,
    topicId: number = 0,
    postNumber: number = 0,
    postId: number = 0,
    username: string = '',
    categoryId: number = 0,
    categorySlug: string = '',
    tag: string = '',
    searchQuery: string = '',
    chatChannelId: number = 0,
    chatMessageId: number = 0
  ) {
    this.kind = kind;
    this.topicId = topicId;
    this.postNumber = postNumber;
    this.postId = postId;
    this.username = username;
    this.categoryId = categoryId;
    this.categorySlug = categorySlug;
    this.tag = tag;
    this.searchQuery = searchQuery;
    this.chatChannelId = chatChannelId;
    this.chatMessageId = chatMessageId;
  }
}

export class SearchDirectTopicTarget {
  route: LinuxDoInternalRoute;
  isExplicit: boolean;

  constructor(route: LinuxDoInternalRoute, isExplicit: boolean) {
    this.route = route;
    this.isExplicit = isExplicit;
  }
}

const SQUARE_AVATAR_USERS: Set<string> = new Set<string>(['neo']);
const BLUE_GLOW_USERS: Set<string> = new Set<string>([
  'neo',
  'kevin',
  'delph1s',
  'king-huiwen-of-qin',
  'nulluser',
  'dos.do',
  'musifei',
  'smnet',
  'syokatu'
]);
const HOLOGRAPHIC_TITLES: Set<string> = new Set<string>(['种子用户', '破界者', 'premium']);
const SHORT_LINK_DOMAINS: Set<string> = new Set<string>([
  'bit.ly', 't.cn', 'tinyurl.com', 'dwz.cn', 'url.cn', 'is.gd',
  'cutt.ly', 'rb.gy', 'reurl.cc', 'suo.im', 'shorturl.at', 'goo.gl',
  'ow.ly', 'v.gd', 'tiny.cc', 't.co', 'b23.tv'
]);
const TYPOSQUAT_DOMAINS: Set<string> = new Set<string>([
  'linuxdo.com', 'linux-do.com', 'linuxdo.org', 'linux-do.org',
  'linuxdo.net', 'linux-do.net', '1inux.do', 'llnux.do', 'iinux.do', 'linux.d0'
]);

const AVATAR_USERNAME_RE: RegExp = /\/user_avatar\/[^/]+\/([^/]+)\//;
const SIZED_USER_AVATAR_RE: RegExp = /(\/user_avatar\/[^/]+\/[^/]+\/)\d+(\/.*)/;
const SIZED_LOCAL_LETTER_RE: RegExp = /(\/letter_avatar\/[^/]+\/)\d+(\/.*)/;
const SIZED_LETTER_RE: RegExp = /(\/(?:letter_avatar_proxy\/)?v\d+\/letter\/[^/]+\/[^/]+\/)\d+(\.[a-zA-Z0-9]+.*)/;
const LETTER_CDN_WEBP_RE: RegExp = /\.webp(\?.*)?$/i;
const RAW_IPV4_RE: RegExp = /^\d{1,3}(?:\.\d{1,3}){3}$/;
const EXPLICIT_SCHEME_RE: RegExp = /^([a-zA-Z][a-zA-Z0-9+.-]*):/;
const RED_ENVELOPE_HINT_RE: RegExp = /(?:红包|red[-_]?envelope|red[-_]?packet|hongbao|\bldc\b)/i;
const CREDIT_RED_ENVELOPE_PATH_RE: RegExp = /^\/red-?envelopes?(?:\/|$)/i;
const FORUM_MINI_APP_PATH_RE: RegExp = /^\/(?:apps(?:-sandbox)?|mapp|mini-?apps?)(?:\/|$)/i;
const FORUM_NON_APP_ASSET_PATH_RE: RegExp = /^\/(?:uploads|images|user_avatar|letter_avatar|t|c|u|users|p|tag|tags)\//i;

export class LinuxDoSiteRules {
  static readonly BASE_URL: string = 'https://linux.do';
  static readonly CDN_BASE_URL: string = 'https://cdn.ldstatic.com';
  static readonly LETTER_AVATAR_CDN_BASE_URL: string = 'https://avatars.discourse-cdn.com';
  static readonly MIN_TOPIC_TITLE_LENGTH: number = 5;
  static readonly MIN_POST_RAW_LENGTH: number = 5;
  static readonly LOTTERY_TAG: string = '抽奖';
  static readonly LOTTERY_TOPIC_COST_POINTS: number = 20;

  private static trustedHosts: Set<string> = new Set<string>();

  static hydrateTrustedExternalHosts(hosts: string[]): void {
    LinuxDoSiteRules.trustedHosts.clear();
    for (let i = 0; i < hosts.length; i++) {
      const clean: string = hosts[i].trim().toLowerCase();
      if (clean.length > 0 && !SHORT_LINK_DOMAINS.has(clean)) {
        LinuxDoSiteRules.trustedHosts.add(clean);
      }
    }
  }

  static isTrustedExternalHost(hostname: string): boolean {
    const clean: string = hostname.trim().toLowerCase();
    return clean.length > 0 && LinuxDoSiteRules.trustedHosts.has(clean);
  }

  static rememberTrustedExternalHost(hostname: string): void {
    const clean: string = hostname.trim().toLowerCase();
    if (clean.length === 0 || SHORT_LINK_DOMAINS.has(clean)) {
      return;
    }
    LinuxDoSiteRules.trustedHosts.add(clean);
  }

  static normalizeAvatarSize(sizePx: number): number {
    if (sizePx <= 24) {
      return 24;
    }
    if (sizePx <= 48) {
      return 48;
    }
    if (sizePx <= 96) {
      return 96;
    }
    if (sizePx <= 144) {
      return 144;
    }
    return 288;
  }

  static extractUsernameFromAvatarUrl(avatarUrl: string): string {
    if (avatarUrl.trim().length === 0) {
      return '';
    }
    const m: RegExpExecArray | null = AVATAR_USERNAME_RE.exec(avatarUrl);
    if (m !== null && m.length > 1) {
      return (m[1] ?? '').trim();
    }
    return '';
  }

  static isSquareAvatar(username: string, avatarUrl: string = ''): boolean {
    let clean: string = username.trim();
    if (clean.startsWith('@')) {
      clean = clean.slice(1);
    }
    clean = clean.toLowerCase();
    if (clean.length > 0 && SQUARE_AVATAR_USERS.has(clean)) {
      return true;
    }
    const extracted: string = LinuxDoSiteRules.extractUsernameFromAvatarUrl(avatarUrl).toLowerCase();
    return extracted.length > 0 && SQUARE_AVATAR_USERS.has(extracted);
  }

  static matchAvatarGlowColorHex(username: string, primaryGroupName: string, avatarUrl: string = ''): string {
    let clean: string = username.trim();
    if (clean.startsWith('@')) {
      clean = clean.slice(1);
    }
    clean = clean.toLowerCase();
    if (clean.length === 0) {
      clean = LinuxDoSiteRules.extractUsernameFromAvatarUrl(avatarUrl).toLowerCase();
    }
    if (clean.length > 0 && BLUE_GLOW_USERS.has(clean)) {
      return '#00AEFF';
    }
    const grp: string = primaryGroupName.trim().toLowerCase();
    if (grp === 'g-merchant' || grp === 'g-merchant2') {
      return '#F5BF03';
    }
    return '';
  }

  static isHolographicTitle(userTitle: string): boolean {
    const clean: string = userTitle.trim().toLowerCase();
    return clean.length > 0 && HOLOGRAPHIC_TITLES.has(clean);
  }

  private static stripControlChars(raw: string): string {
    return raw.replace(/[\u0000-\u001F\u007F]/g, '').trim();
  }

  private static extractRawAuthority(rawUrl: string): string {
    const trimmed: string = LinuxDoSiteRules.stripControlChars(rawUrl);
    const schemeSep: number = trimmed.indexOf('://');
    if (schemeSep < 0) {
      return '';
    }
    const rest: string = trimmed.slice(schemeSep + 3);
    let endIdx: number = rest.length;
    const stopChars: string[] = ['/', '?', '#', '\\'];
    for (let i = 0; i < stopChars.length; i++) {
      const idx: number = rest.indexOf(stopChars[i]);
      if (idx >= 0 && idx < endIdx) {
        endIdx = idx;
      }
    }
    return rest.slice(0, endIdx).trim();
  }

  private static hasUnsafeAuthority(rawUrl: string): boolean {
    const trimmed: string = LinuxDoSiteRules.stripControlChars(rawUrl);
    const schemeSep: number = trimmed.indexOf('://');
    if (schemeSep < 0) {
      return false;
    }
    const rest: string = trimmed.slice(schemeSep + 3);
    let slashEnd: number = rest.length;
    const pathStops: string[] = ['/', '?', '#'];
    for (let i = 0; i < pathStops.length; i++) {
      const idx: number = rest.indexOf(pathStops[i]);
      if (idx >= 0 && idx < slashEnd) {
        slashEnd = idx;
      }
    }
    const rawAuthSegment: string = rest.slice(0, slashEnd);
    return rawAuthSegment.includes('@') || rawAuthSegment.includes('\\');
  }

  static resolveUrl(rawUrl: string): string {
    const trimmed: string = LinuxDoSiteRules.stripControlChars(rawUrl);
    if (trimmed.length === 0) {
      return '';
    }
    if (trimmed.toLowerCase().startsWith('upload://')) {
      const uploadId: string = trimmed.slice('upload://'.length);
      if (/^[A-Za-z0-9_.-]+$/.test(uploadId)) {
        return LinuxDoSiteRules.BASE_URL + '/uploads/short-url/' + uploadId;
      }
      return '';
    }
    if (/^https?:\/\//i.test(trimmed)) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:' + trimmed;
    }
    if (EXPLICIT_SCHEME_RE.test(trimmed)) {
      // Do NOT rewrite arbitrary schemes (javascript:, intent:, tel:, data:, etc.) into https://linux.do/!
      return '';
    }
    if (trimmed.startsWith('/')) {
      return LinuxDoSiteRules.BASE_URL + trimmed;
    }
    return LinuxDoSiteRules.BASE_URL + '/' + trimmed;
  }

  static extractAuthorityHost(rawUrl: string): string {
    let authority: string = LinuxDoSiteRules.extractRawAuthority(rawUrl);
    if (authority.length === 0) {
      return '';
    }
    const atIdx: number = authority.lastIndexOf('@');
    if (atIdx >= 0) {
      authority = authority.slice(atIdx + 1);
    }
    if (authority.startsWith('[')) {
      const closeBracket: number = authority.indexOf(']');
      if (closeBracket > 0) {
        return authority.slice(0, closeBracket + 1).toLowerCase();
      }
      return authority.toLowerCase();
    }
    const colonIdx: number = authority.indexOf(':');
    if (colonIdx >= 0) {
      authority = authority.slice(0, colonIdx);
    }
    return authority.trim().toLowerCase();
  }

  private static safeDecodeUri(val: string): string {
    try {
      return decodeURIComponent(val);
    } catch (_err) {
      return val;
    }
  }

  // Share text may contain Markdown, a Chinese slug, an anchor or no scheme.
  // Only an exact forum authority and complete topic/post path can trigger navigation.
  static pastedTopicLink(text: string): LinuxDoInternalRoute | null {
    if (!text.toLowerCase().includes('linux.do/')) {
      return null;
    }
    const token: RegExp = /(?:^|[^a-z0-9_@./:-])((?:https?:\/\/|\/\/)?(?:www\.)?linux\.do(?::(?:443|80))?\/(?:t|p)\/[^\s<>"'()\[\]{}，。！？；：、）》】」』”’]+)/ig;
    let match: RegExpExecArray | null = token.exec(text);
    while (match !== null) {
      const url: string = match[1].replace(/[.,;:!?]+$/, '').replace(/^(?:https?:)?\/\//i, '');
      const path: string = url.slice(url.indexOf('/'));
      const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseTopicPath(path);
      if (route !== null) {
        return route;
      }
      match = token.exec(text);
    }
    return null;
  }

  static searchDirectTopicTarget(rawInput: string): SearchDirectTopicTarget | null {
    const pasted: LinuxDoInternalRoute | null = LinuxDoSiteRules.pastedTopicLink(rawInput);
    if (pasted !== null) {
      return new SearchDirectTopicTarget(pasted, true);
    }
    const clean: string = rawInput.trim();
    if (clean.length === 0) {
      return null;
    }
    const postShort: RegExpExecArray | null = /^\/?p\/([1-9]\d{0,9})\/?$/i.exec(clean);
    if (postShort !== null) {
      const postId: number = Number(postShort[1]);
      if (Number.isSafeInteger(postId) && postId > 0 && postId <= 2147483647) {
        return new SearchDirectTopicTarget(new LinuxDoInternalRoute('post', 0, 0, postId), true);
      }
    }
    const explicitTopic: RegExpExecArray | null =
      /^(?:#([1-9]\d{0,9})(?:\/([1-9]\d{0,9}|last)|#post_([1-9]\d{0,9}))?|\/?t\/(?:(?!\d+(?:\/|#|$))[^/\s]+\/)?([1-9]\d{0,9})(?:\/([1-9]\d{0,9}|last))?\/?(?:#post_([1-9]\d{0,9}))?|([1-9]\d{0,9})(?:\/(last)|#post_([1-9]\d{0,9})))$/i.exec(clean);
    if (explicitTopic !== null) {
      const idRaw: string = (explicitTopic[1] ?? '') || (explicitTopic[4] ?? '') || (explicitTopic[7] ?? '');
      const floorRaw: string = (explicitTopic[2] ?? '') || (explicitTopic[3] ?? '') ||
        (explicitTopic[5] ?? '') || (explicitTopic[6] ?? '') ||
        (explicitTopic[8] ?? '') || (explicitTopic[9] ?? '');
      const topicId: number = Number(idRaw);
      if (!Number.isSafeInteger(topicId) || topicId <= 0 || topicId > 2147483647) {
        return null;
      }
      let floor: number = 0;
      if (floorRaw.length > 0) {
        if (floorRaw.toLowerCase() === 'last') {
          floor = 999999;
        } else {
          const parsedFloor: number = Number(floorRaw);
          if (!Number.isSafeInteger(parsedFloor) || parsedFloor <= 0 || parsedFloor > 2147483647) {
            return null;
          }
          floor = parsedFloor;
        }
      }
      return new SearchDirectTopicTarget(new LinuxDoInternalRoute('topic', topicId, floor), true);
    }
    const bareNumeric: RegExpExecArray | null = /^([1-9]\d{0,9})(?:\/([1-9]\d{0,9}))?$/.exec(clean);
    if (bareNumeric !== null) {
      const topicId: number = Number(bareNumeric[1]);
      if (!Number.isSafeInteger(topicId) || topicId <= 0 || topicId > 2147483647) {
        return null;
      }
      let floor: number = 0;
      if ((bareNumeric[2] ?? '').length > 0) {
        const parsedFloor: number = Number(bareNumeric[2]);
        if (!Number.isSafeInteger(parsedFloor) || parsedFloor <= 0 || parsedFloor > 2147483647) {
          return null;
        }
        floor = parsedFloor;
      }
      return new SearchDirectTopicTarget(new LinuxDoInternalRoute('topic', topicId, floor), false);
    }
    return null;
  }

  private static parseTopicPath(path: string): LinuxDoInternalRoute | null {
    const clean: string = path.split(/[?#]/)[0].replace(/\/{2,}/g, '/');
    const post: RegExpExecArray | null = /^\/p\/(\d+)\/?$/i.exec(clean);
    if (post !== null && Number(post[1]) > 0 && Number(post[1]) <= 2147483647) {
      return new LinuxDoInternalRoute('post', 0, 0, Number(post[1]));
    }
    const topic: RegExpExecArray | null = /^\/t\/(?:(?!\d+(?:\/|$))[^/]+\/)?(\d+)(?:\/(\d+|last))?\/?$/i.exec(clean);
    if (topic === null || Number(topic[1]) < 1 || Number(topic[1]) > 2147483647) {
      return null;
    }
    const anchor: RegExpExecArray | null = /#post_(\d+)$/i.exec(path);
    const segment: string = topic[2] ?? '';
    const floor: number = segment.toLowerCase() === 'last' ? 999999 : Number(segment || (anchor === null ? '0' : anchor[1]));
    return new LinuxDoInternalRoute('topic', Number(topic[1]), floor <= 2147483647 ? floor : 0);
  }

  static parseInternalRoute(rawUrl: string): LinuxDoInternalRoute | null {
    const resolved: string = LinuxDoSiteRules.resolveUrl(rawUrl);
    if (resolved.length === 0) {
      return null;
    }
    const host: string = LinuxDoSiteRules.extractAuthorityHost(resolved);
    if (host !== 'linux.do' && host !== 'www.linux.do') {
      return null;
    }
    const schemeSep: number = resolved.indexOf('://');
    const afterHost: string = schemeSep >= 0 ? resolved.slice(schemeSep + 3) : resolved;
    const slashIdx: number = afterHost.indexOf('/');
    const pathAndQuery: string = slashIdx >= 0 ? afterHost.slice(slashIdx) : '/';
    const cleanPath: string = pathAndQuery.split('?')[0].split('#')[0];

    const direct: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseTopicPath(pathAndQuery);
    if (direct !== null) {
      return direct;
    }
    // /p/{postId} or /posts/{postId}
    const pMatch: RegExpExecArray | null = /^\/(?:p|posts)\/(\d+)(?:\/.*)?$/i.exec(cleanPath);
    if (pMatch !== null) {
      const postId: number = Number(pMatch[1] ?? '');
      if (postId > 0) {
        return new LinuxDoInternalRoute('post', 0, 0, postId);
      }
    }

    // /t/{slug}/{topicId}/{postNumber?} or /t/{topicId}/{postNumber?}
    const tSlugMatch: RegExpExecArray | null = /^\/t\/(?!\d+\/)[^/]+\/(\d+)(?:\/(\d+))?(?:\/.*)?$/i.exec(cleanPath);
    if (tSlugMatch !== null) {
      const tid: number = Number(tSlugMatch[1] ?? '');
      const floor: number = (tSlugMatch[2] ?? '').length > 0 ? Number(tSlugMatch[2] ?? '0') : 0;
      if (tid > 0) {
        return new LinuxDoInternalRoute('topic', tid, floor);
      }
    }
    const tIdMatch: RegExpExecArray | null = /^\/t\/(\d+)(?:\/(\d+))?(?:\/.*)?$/i.exec(cleanPath);
    if (tIdMatch !== null) {
      const tid: number = Number(tIdMatch[1] ?? '');
      const floor: number = (tIdMatch[2] ?? '').length > 0 ? Number(tIdMatch[2] ?? '0') : 0;
      if (tid > 0) {
        return new LinuxDoInternalRoute('topic', tid, floor);
      }
    }

    // /u/{username} or /users/{username}
    const uMatch: RegExpExecArray | null = /^\/(?:u|users)\/([^/?#]+)/i.exec(cleanPath);
    if (uMatch !== null && (uMatch[1] ?? '').length > 0 && (uMatch[1] ?? '').toLowerCase() !== 'search') {
      return new LinuxDoInternalRoute('user', 0, 0, 0, LinuxDoSiteRules.safeDecodeUri(uMatch[1] ?? ''));
    }

    // /c/{slug...}/{id} or /c/{id}
    const cMatch: RegExpExecArray | null = /^\/c\/(?:[^/]+\/)*([^/]+)\/(\d+)(?:\/.*)?$/i.exec(cleanPath);
    if (cMatch !== null) {
      const cid: number = Number(cMatch[2] ?? '');
      if (cid > 0) {
        return new LinuxDoInternalRoute('category', 0, 0, 0, '', cid, LinuxDoSiteRules.safeDecodeUri(cMatch[1] ?? ''));
      }
    }
    const cIdOnlyMatch: RegExpExecArray | null = /^\/c\/(\d+)(?:\/.*)?$/i.exec(cleanPath);
    if (cIdOnlyMatch !== null) {
      const cid: number = Number(cIdOnlyMatch[1] ?? '');
      if (cid > 0) {
        return new LinuxDoInternalRoute('category', 0, 0, 0, '', cid, '');
      }
    }
    const cSlugOnlyMatch: RegExpExecArray | null = /^\/c\/([^/?#]+)(?:\/([^/?#]+))?\/?$/i.exec(cleanPath);
    if (cSlugOnlyMatch !== null) {
      const seg1: string = LinuxDoSiteRules.safeDecodeUri(cSlugOnlyMatch[1] ?? '').trim();
      const seg2: string = LinuxDoSiteRules.safeDecodeUri(cSlugOnlyMatch[2] ?? '').trim();
      const targetSlug: string = (seg2.length > 0 && !/^\d+$/.test(seg2) && seg2.toLowerCase() !== 'l')
        ? seg2
        : seg1;
      if (targetSlug.length > 0) {
        return new LinuxDoInternalRoute('category', 0, 0, 0, '', 0, targetSlug);
      }
    }

    // /badges or /badges/{id}/{slug?}
    const badgesMatch: RegExpExecArray | null = /^\/badges(?:\/(\d+)(?:\/[^/?#]+)?)?\/?$/i.exec(cleanPath);
    if (badgesMatch !== null) {
      const badgeId: number = (badgesMatch[1] ?? '').length > 0 ? (Number(badgesMatch[1] ?? '0') || 0) : 0;
      return new LinuxDoInternalRoute('badges', 0, 0, badgeId);
    }

    // /tag/{tag}, /tag/{tag}/l/{sort}, /tags/c/{...}/{tag}(/l/{sort})
    const tagMatch: RegExpExecArray | null = /^\/tags?(?:\/c(?:\/[^/?#]+)+)?\/([^/?#]+?)(?:\/l\/[^/?#]+)?\/?$/i.exec(cleanPath);
    if (tagMatch !== null && (tagMatch[1] ?? '').length > 0) {
      const tagRaw: string = LinuxDoSiteRules.safeDecodeUri(tagMatch[1] ?? '').trim();
      if (tagRaw.length > 0 && tagRaw.toLowerCase() !== 'intersection' && tagRaw.toLowerCase() !== 'none') {
        return new LinuxDoInternalRoute('tag', 0, 0, 0, '', 0, '', tagRaw);
      }
    }

    // /search or /search?q=...
    if (/^\/search\/?$/i.test(cleanPath)) {
      let queryVal: string = '';
      const qIdx: number = pathAndQuery.indexOf('?');
      if (qIdx >= 0) {
        const rawQuery: string = pathAndQuery.slice(qIdx + 1).split('#')[0];
        const pairs: string[] = rawQuery.split('&');
        for (let i = 0; i < pairs.length; i++) {
          const eq: number = pairs[i].indexOf('=');
          if (eq > 0 && pairs[i].slice(0, eq).toLowerCase() === 'q') {
            queryVal = LinuxDoSiteRules.safeDecodeUri(pairs[i].slice(eq + 1).split('+').join(' ')).trim();
            break;
          }
        }
      }
      return new LinuxDoInternalRoute('search', 0, 0, 0, '', 0, '', '', queryVal);
    }

    // /chat or /chat/c/{slug}/{channelId}(/{messageId})
    const chatMatch: RegExpExecArray | null = /^\/chat(?:\/c\/[^/]+\/(\d+)(?:\/(\d+))?)?\/?$/i.exec(cleanPath);
    if (chatMatch !== null) {
      const chId: number = (chatMatch[1] ?? '').length > 0 ? (Number(chatMatch[1] ?? '0') || 0) : 0;
      const msgId: number = (chatMatch[2] ?? '').length > 0 ? (Number(chatMatch[2] ?? '0') || 0) : 0;
      return new LinuxDoInternalRoute('chat', 0, 0, 0, '', 0, '', '', '', chId, msgId);
    }

    return null;
  }

  static resolveStaticAvatarUrl(avatarTemplate: string, sizePx: number = 144): string {
    const trimmed: string = avatarTemplate.trim();
    if (trimmed.length === 0) {
      return '';
    }
    const targetSize: string = LinuxDoSiteRules.normalizeAvatarSize(sizePx).toString();
    let sized: string;
    if (trimmed.includes('{size}')) {
      sized = trimmed.split('{size}').join(targetSize);
    } else {
      sized = trimmed
        .replace(SIZED_USER_AVATAR_RE, '$1' + targetSize + '$2')
        .replace(SIZED_LOCAL_LETTER_RE, '$1' + targetSize + '$2')
        .replace(SIZED_LETTER_RE, '$1' + targetSize + '$2');
    }

    const normalizeLetterCdn = (url: string): string => {
      return url.replace(LETTER_CDN_WEBP_RE, '.png$1');
    };

    if (sized.startsWith('/user_avatar/linux.do/')) {
      return LinuxDoSiteRules.CDN_BASE_URL + sized;
    }
    if (sized.startsWith('https://linux.do/user_avatar/linux.do/')) {
      return sized.replace('https://linux.do', LinuxDoSiteRules.CDN_BASE_URL);
    }
    if (sized.startsWith('http://linux.do/user_avatar/linux.do/')) {
      return sized.replace('http://linux.do', LinuxDoSiteRules.CDN_BASE_URL);
    }
    if (sized.startsWith('/letter_avatar/')) {
      return LinuxDoSiteRules.CDN_BASE_URL + sized;
    }
    if (sized.startsWith('https://linux.do/letter_avatar/')) {
      return sized.replace('https://linux.do', LinuxDoSiteRules.CDN_BASE_URL);
    }
    if (sized.startsWith('http://linux.do/letter_avatar/')) {
      return sized.replace('http://linux.do', LinuxDoSiteRules.CDN_BASE_URL);
    }
    if (sized.startsWith('/letter_avatar_proxy/')) {
      return normalizeLetterCdn(
        LinuxDoSiteRules.LETTER_AVATAR_CDN_BASE_URL + '/' + sized.slice('/letter_avatar_proxy/'.length)
      );
    }
    if (sized.startsWith('https://linux.do/letter_avatar_proxy/')) {
      return normalizeLetterCdn(
        sized.replace('https://linux.do/letter_avatar_proxy', LinuxDoSiteRules.LETTER_AVATAR_CDN_BASE_URL)
      );
    }
    if (sized.startsWith('http://linux.do/letter_avatar_proxy/')) {
      return normalizeLetterCdn(
        sized.replace('http://linux.do/letter_avatar_proxy', LinuxDoSiteRules.LETTER_AVATAR_CDN_BASE_URL)
      );
    }
    if (sized.startsWith(LinuxDoSiteRules.CDN_BASE_URL + '/letter_avatar_proxy/')) {
      return normalizeLetterCdn(
        sized.replace(LinuxDoSiteRules.CDN_BASE_URL + '/letter_avatar_proxy', LinuxDoSiteRules.LETTER_AVATAR_CDN_BASE_URL)
      );
    }
    if (sized.startsWith(LinuxDoSiteRules.LETTER_AVATAR_CDN_BASE_URL + '/')) {
      return normalizeLetterCdn(sized);
    }
    return LinuxDoSiteRules.resolveUrl(sized);
  }

  static requiresTopicCostConfirmation(tags: string[]): boolean {
    for (let i = 0; i < tags.length; i++) {
      if (tags[i].trim() === LinuxDoSiteRules.LOTTERY_TAG) {
        return true;
      }
    }
    return false;
  }

  static canDeletePost(postNumber: number, isOwnPost: boolean, serverCanDelete: boolean, isStaff: boolean = false): boolean {
    if (isStaff) {
      return true;
    }
    if (postNumber <= 1) {
      return false;
    }
    return isOwnPost && serverCanDelete;
  }

  private static sanitizeSpecialHintTitle(raw: string): string {
    const clean: string = raw.replace(/\s+/g, ' ').trim();
    if (clean.length === 0) {
      return '';
    }
    const lower: string = clean.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://') || lower.startsWith('//')) {
      return '';
    }
    if (
      clean === '外部嵌入内容' ||
      clean === '嵌入内容' ||
      clean.startsWith('嵌入内容 ·') ||
      lower === 'iframe' ||
      lower === 'embed'
    ) {
      return '';
    }
    return clean.slice(0, 48);
  }

  /**
   * 1:1 对齐 Android/Desktop v1.1.59 `classifyForumSpecialEmbed`：
   * 识别 LDC 积分红包、CDK 福利分发与 LINUX DO 社区微应用（MApp / Apps）。
   */
  static classifyForumSpecialEmbed(
    rawUrl: string,
    fromIframe: boolean = false,
    hintTitle: string = ''
  ): ForumSpecialEmbedSpec | null {
    const resolved: string = LinuxDoSiteRules.resolveUrl(rawUrl);
    if (resolved.length === 0 || !/^https?:\/\//i.test(resolved) || LinuxDoSiteRules.hasUnsafeAuthority(resolved)) {
      return null;
    }
    const rawHost: string = LinuxDoSiteRules.extractAuthorityHost(resolved);
    if (rawHost.length === 0) {
      return null;
    }
    const host: string = rawHost.startsWith('www.') ? rawHost.slice(4) : rawHost;
    const schemeSep: number = resolved.indexOf('://');
    const afterHost: string = schemeSep >= 0 ? resolved.slice(schemeSep + 3) : resolved;
    const slashIdx: number = afterHost.indexOf('/');
    const pathAndQuery: string = slashIdx >= 0 ? afterHost.slice(slashIdx) : '/';
    const qIdx: number = pathAndQuery.indexOf('?');
    const hashIdx: number = pathAndQuery.indexOf('#');
    const pathEnd: number = qIdx >= 0 ? qIdx : (hashIdx >= 0 ? hashIdx : pathAndQuery.length);
    const normPath: string = pathAndQuery.slice(0, pathEnd).replace(/\/{2,}/g, '/');
    const lowerPath: string = normPath.toLowerCase();
    const queryPart: string = qIdx >= 0
      ? pathAndQuery.slice(qIdx + 1, hashIdx >= 0 && hashIdx > qIdx ? hashIdx : pathAndQuery.length).toLowerCase()
      : '';
    const hint: string = LinuxDoSiteRules.sanitizeSpecialHintTitle(hintTitle);

    if (host === 'credit.linux.do' && CREDIT_RED_ENVELOPE_PATH_RE.test(lowerPath)) {
      return new ForumSpecialEmbedSpec(
        'red_envelope',
        host,
        hint.length > 0 ? hint : 'LDC 积分红包',
        '点击拆开领取 · credit.linux.do',
        '领取',
        true
      );
    }

    if (host === 'cdk.linux.do' && (fromIframe || (lowerPath.length > 0 && lowerPath !== '/'))) {
      return new ForumSpecialEmbedSpec(
        'cdk',
        host,
        hint.length > 0 ? hint : 'CDK 福利分发',
        '点击前往领取 · cdk.linux.do',
        '领取',
        true
      );
    }

    // Only individual tools belong in the compact sheet. The catalog needs a full page.
    if (host === 'linux.do' && (lowerPath === '/apps' || lowerPath === '/apps/')) {
      return null;
    }
    const isForumAppHost: boolean = host === 'linux.do' || host === 'mapp.linux.do' || host === 'app.linux.do';
    const isMiniAppPath: boolean = FORUM_MINI_APP_PATH_RE.test(lowerPath);
    const isNonAppAsset: boolean = FORUM_NON_APP_ASSET_PATH_RE.test(lowerPath);
    if (isForumAppHost && (isMiniAppPath || (fromIframe && !isNonAppAsset))) {
      const combinedHint: string = hint + ' ' + lowerPath + ' ' + queryPart;
      if (RED_ENVELOPE_HINT_RE.test(combinedHint)) {
        return new ForumSpecialEmbedSpec(
          'red_envelope',
          host,
          hint.length > 0 ? hint : 'LDC 红包分发',
          'LINUX DO 微应用 · 点击拆开领取',
          '领取',
          true
        );
      }
      return new ForumSpecialEmbedSpec(
        'mini_app',
        host,
        hint.length > 0 ? hint : 'LINUX DO 社区微应用',
        '点击在浮窗中打开 · linux.do',
        '打开',
        true
      );
    }
    return null;
  }

  static isCompactBrowseWebUrl(rawUrl: string): boolean {
    const spec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(rawUrl, false, '');
    return spec !== null && spec.compactSheet;
  }

  static classifyExternalUrl(rawUrl: string, anchorDisplayText: string = ''): ExternalUrlAssessment {
    const trimmed: string = LinuxDoSiteRules.stripControlChars(rawUrl);
    if (trimmed.length === 0) {
      return new ExternalUrlAssessment(ExternalUrlSafetyTier.BLOCKED, '', '', false, '无效的空链接');
    }
    const lower: string = trimmed.toLowerCase();
    const explicitScheme: RegExpExecArray | null = EXPLICIT_SCHEME_RE.exec(lower);
    if (explicitScheme !== null) {
      const proto: string = (explicitScheme[1] ?? '').toLowerCase();
      if (proto === 'mailto') {
        return new ExternalUrlAssessment(ExternalUrlSafetyTier.INTERNAL, trimmed, 'mailto', false);
      }
      if (proto !== 'http' && proto !== 'https' && proto !== 'upload') {
        return new ExternalUrlAssessment(ExternalUrlSafetyTier.BLOCKED, trimmed, '', false, '已拦截不支持或不安全的协议链接（' + proto + ':）');
      }
    }
    const resolved: string = LinuxDoSiteRules.resolveUrl(trimmed);
    const schemeMatch: RegExpExecArray | null = /^(https?):\/\/([^\/?#\\]+)/i.exec(resolved);
    if (schemeMatch === null) {
      return new ExternalUrlAssessment(ExternalUrlSafetyTier.BLOCKED, resolved, '', false, '链接地址格式异常，无法安全解析');
    }
    if (LinuxDoSiteRules.hasUnsafeAuthority(resolved)) {
      return new ExternalUrlAssessment(
        ExternalUrlSafetyTier.BLOCKED,
        resolved,
        '',
        false,
        '检测到包含异常认证前缀（@）或反斜杠的伪装链接，已拦截访问'
      );
    }
    const scheme: string = (schemeMatch[1] ?? '').toLowerCase();
    const host: string = LinuxDoSiteRules.extractAuthorityHost(resolved);
    if (host.length === 0) {
      return new ExternalUrlAssessment(ExternalUrlSafetyTier.BLOCKED, resolved, '', false, '链接主机名为空，已拦截访问');
    }
    if (host === 'linux.do' || host.endsWith('.linux.do') || host === 'ldstatic.com' || host.endsWith('.ldstatic.com')) {
      return new ExternalUrlAssessment(ExternalUrlSafetyTier.INTERNAL, resolved, host, false);
    }
    const bareHost: string = host.startsWith('www.') ? host.slice(4) : host;
    if (TYPOSQUAT_DOMAINS.has(host) || TYPOSQUAT_DOMAINS.has(bareHost)) {
      return new ExternalUrlAssessment(
        ExternalUrlSafetyTier.BLOCKED,
        resolved,
        host,
        false,
        '检测到疑似仿冒 LINUX DO 社区的混淆域名，已为您拦截访问'
      );
    }
    const shownText: string = anchorDisplayText.trim();
    if (/^https?:\/\//i.test(shownText)) {
      const shownHost: string = LinuxDoSiteRules.extractAuthorityHost(shownText);
      const shownBare: string = shownHost.startsWith('www.') ? shownHost.slice(4) : shownHost;
      if (shownBare.length > 0 && shownBare !== bareHost && !bareHost.endsWith('.' + shownBare)) {
        return new ExternalUrlAssessment(
          ExternalUrlSafetyTier.RISKY,
          resolved,
          host,
          false,
          '链接文字显示为 ' + shownBare + '，但实际指向 ' + host + '，请警惕伪装链接'
        );
      }
    }
    if (SHORT_LINK_DOMAINS.has(host) || SHORT_LINK_DOMAINS.has(bareHost)) {
      return new ExternalUrlAssessment(
        ExternalUrlSafetyTier.RISKY,
        resolved,
        host,
        false,
        '短链接跳转服务隐藏了最终目标站点，打开前请确认发帖人可信'
      );
    }
    if (RAW_IPV4_RE.test(host) || host.startsWith('[')) {
      return new ExternalUrlAssessment(
        ExternalUrlSafetyTier.RISKY,
        resolved,
        host,
        false,
        '该链接直接指向裸 IP 地址而非经过认证的域名，请注意甄别'
      );
    }
    if (host.includes('xn--')) {
      return new ExternalUrlAssessment(
        ExternalUrlSafetyTier.RISKY,
        resolved,
        host,
        false,
        '检测到国际化编码域名 (Punycode)，请核对域名拼写以防同形异义字符仿冒'
      );
    }
    if (scheme === 'http') {
      return new ExternalUrlAssessment(
        ExternalUrlSafetyTier.RISKY,
        resolved,
        host,
        false,
        '该链接使用未加密的 HTTP 协议，请勿在目标页面输入任何账号或密码'
      );
    }
    if (LinuxDoSiteRules.isTrustedExternalHost(host)) {
      return new ExternalUrlAssessment(ExternalUrlSafetyTier.TRUSTED, resolved, host, true);
    }
    return new ExternalUrlAssessment(ExternalUrlSafetyTier.STANDARD, resolved, host, true);
  }
}
