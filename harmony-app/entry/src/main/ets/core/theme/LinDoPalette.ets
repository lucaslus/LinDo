/**
 * 1:1 复刻 Android 端 `LinDoThemePalette`（温润白底 / 深色炭灰 / 7 套主题色 / 5 档字号 / 莫兰迪版块色）
 * 以及 `LinuxDoSiteRules`（方头像、蓝金光晕、全息头衔）。
 */

export type AppearanceMode = 'system' | 'light' | 'dark';
export type ColorSchemePreset = 'lindo_default' | 'linuxdo_web' | 'soft_charcoal';

export function normalizeColorSchemePreset(raw: string): ColorSchemePreset {
  const key: string = raw.trim().toLowerCase();
  return key === 'linuxdo_web' || key === 'soft_charcoal' ? key : 'lindo_default';
}

export function colorSchemePresetLabel(preset: ColorSchemePreset): string {
  if (preset === 'linuxdo_web') {
    return '官方网页版';
  }
  return preset === 'soft_charcoal' ? '柔和深灰' : 'Lindo 默认';
}

export type BrandThemeKey =
  'WARM_ORANGE' |
  'OFFICIAL_GOLD' |
  'GEEK_BLUE' |
  'BAMBOO_GREEN' |
  'IDEAL_RED' |
  'SOFT_PURPLE' |
  'CLEAR_TEAL';

export class BrandThemeSpec {
  key: BrandThemeKey;
  label: string;
  swatchColor: string;
  lightChipBg: string;
  lightChipText: string;
  darkChipBg: string;
  darkChipText: string;

  constructor(
    key: BrandThemeKey,
    label: string,
    swatchColor: string,
    lightChipBg: string,
    lightChipText: string,
    darkChipBg: string,
    darkChipText: string
  ) {
    this.key = key;
    this.label = label;
    this.swatchColor = swatchColor;
    this.lightChipBg = lightChipBg;
    this.lightChipText = lightChipText;
    this.darkChipBg = darkChipBg;
    this.darkChipText = darkChipText;
  }
}

export const BRAND_THEMES: BrandThemeSpec[] = [
  new BrandThemeSpec('WARM_ORANGE', '橙', '#F97316', '#FFEDD5', '#9A3412', '#482913', '#FDBA74'),
  new BrandThemeSpec('OFFICIAL_GOLD', '金', '#F59E0B', '#FEF3C7', '#B45309', '#3F2E05', '#FCD34D'),
  new BrandThemeSpec('GEEK_BLUE', '蓝', '#2563EB', '#EFF6FF', '#1D4ED8', '#172554', '#60A5FA'),
  new BrandThemeSpec('BAMBOO_GREEN', '绿', '#059669', '#ECFDF5', '#047857', '#064E3B', '#34D399'),
  new BrandThemeSpec('IDEAL_RED', '红', '#E03E3E', '#FDF2F2', '#B91C1C', '#3F1515', '#F87171'),
  new BrandThemeSpec('SOFT_PURPLE', '紫', '#8B5CF6', '#F3E8FF', '#6D28D9', '#30204B', '#C4B5FD'),
  new BrandThemeSpec('CLEAR_TEAL', '青', '#0891B2', '#CFFAFE', '#0E7490', '#153C46', '#67E8F9')
];

export const FONT_SCALE_PRESETS: number[] = [0.88, 0.94, 1.0, 1.12, 1.28];
export const FONT_SCALE_LABELS: string[] = ['最小', '小', '标准', '大', '最大'];

export class LinDoPalette {
  isDark: boolean;
  themeKey: BrandThemeKey;
  canvas: string;
  groupedCanvas: string;
  cardSurface: string;
  feedSurface: string;
  elevatedCardSurface: string;
  subtleSurface: string;
  navBarSurface: string;
  tonalPill: string;
  onTonalPill: string;
  inkPrimary: string;
  inkBody: string;
  inkSecondary: string;
  inkTertiary: string;
  hairline: string;
  accent: string;
  onAccent: string;
  brandGold: string;
  logoDoColor: string;
  tabIndicatorColor: string;
  activeChipBg: string;
  activeChipText: string;
  publishBtnBg: string;
  publishBtnContent: string;
  successContainer: string;
  onSuccessContainer: string;
  dangerText: string;
  dangerBg: string;
  isLightweight: boolean;

  constructor(
    isDark: boolean,
    themeKey: BrandThemeKey,
    canvas: string,
    groupedCanvas: string,
    cardSurface: string,
    feedSurface: string,
    elevatedCardSurface: string,
    subtleSurface: string,
    navBarSurface: string,
    tonalPill: string,
    onTonalPill: string,
    inkPrimary: string,
    inkBody: string,
    inkSecondary: string,
    inkTertiary: string,
    hairline: string,
    accent: string,
    onAccent: string,
    brandGold: string,
    logoDoColor: string,
    tabIndicatorColor: string,
    activeChipBg: string,
    activeChipText: string,
    publishBtnBg: string,
    publishBtnContent: string,
    successContainer: string,
    onSuccessContainer: string,
    dangerText: string,
    dangerBg: string,
    isLightweight: boolean = false
  ) {
    this.isDark = isDark;
    this.themeKey = themeKey;
    this.canvas = canvas;
    this.groupedCanvas = groupedCanvas;
    this.cardSurface = cardSurface;
    this.feedSurface = feedSurface;
    this.elevatedCardSurface = elevatedCardSurface;
    this.subtleSurface = subtleSurface;
    this.navBarSurface = navBarSurface;
    this.tonalPill = tonalPill;
    this.onTonalPill = onTonalPill;
    this.inkPrimary = inkPrimary;
    this.inkBody = inkBody;
    this.inkSecondary = inkSecondary;
    this.inkTertiary = inkTertiary;
    this.hairline = hairline;
    this.accent = accent;
    this.onAccent = onAccent;
    this.brandGold = brandGold;
    this.logoDoColor = logoDoColor;
    this.tabIndicatorColor = tabIndicatorColor;
    this.activeChipBg = activeChipBg;
    this.activeChipText = activeChipText;
    this.publishBtnBg = publishBtnBg;
    this.publishBtnContent = publishBtnContent;
    this.successContainer = successContainer;
    this.onSuccessContainer = onSuccessContainer;
    this.dangerText = dangerText;
    this.dangerBg = dangerBg;
    this.isLightweight = isLightweight;
  }
}

export function findBrandTheme(key: string): BrandThemeSpec {
  for (let i = 0; i < BRAND_THEMES.length; i++) {
    if (BRAND_THEMES[i].key === key) {
      return BRAND_THEMES[i];
    }
  }
  return BRAND_THEMES[0];
}

export function blendSurface(surface: string, accent: string, fraction: number): string {
  let result: string = '#';
  for (let i = 1; i <= 5; i += 2) {
    const a: number = Number.parseInt(surface.substring(i, i + 2), 16);
    const b: number = Number.parseInt(accent.substring(i, i + 2), 16);
    result += Math.round(a + (b - a) * fraction).toString(16).padStart(2, '0');
  }
  return result;
}

export const LIGHTWEIGHT_STYLE_KEY: string = 'lindo.lightweightStyle';
export const HEAVY_EFFECTS_ENABLED_KEY: string = 'lindo.heavyEffectsEnabled';
export const HIDE_AVATARS_ENABLED_KEY: string = 'lindo.hideAvatarsEnabled';
export const FOCUS_SCROLL_AUTO_HIDE_KEY: string = 'lindo.focusScrollAutoHide';

function buildBaseLinDoPalette(isDark: boolean, themeKey: BrandThemeKey, lightweight: boolean): LinDoPalette {
  const opt: BrandThemeSpec = findBrandTheme(themeKey);
  if (lightweight) {
    const accent: string = isDark ? opt.darkChipText : opt.lightChipText;
    const canvas: string = isDark ? '#111214' : '#FFFFFF';
    return new LinDoPalette(
      isDark, opt.key, canvas, isDark ? '#111214' : '#FAFAFB', canvas,
      isDark ? '#141619' : '#FAFAFB', isDark ? '#1A1D22' : '#FFFFFF',
      isDark ? '#1A1D22' : '#F3F4F6', isDark ? '#141619' : '#F7F8FA',
      isDark ? '#22252C' : '#EEF0F4', isDark ? '#ECEEF2' : '#111827',
      isDark ? '#ECEEF2' : '#111827', isDark ? '#D4D7DD' : '#1F2937',
      isDark ? '#949BA8' : '#525866', isDark ? '#7D8492' : '#687080',
      isDark ? '#23262E' : '#E9ECF0', accent, canvas, accent, opt.swatchColor,
      accent, blendSurface(canvas, accent, isDark ? 0.13 : 0.08), accent, accent, canvas,
      isDark ? '#15352D' : '#E6F5ED', isDark ? '#77DAB1' : '#166343',
      isDark ? '#FCA5A5' : '#B91C1C', isDark ? '#451A1A' : '#FEE2E2', true
    );
  }
  if (!isDark) {
    const isGold: boolean = opt.key === 'OFFICIAL_GOLD';
    return new LinDoPalette(
      false,
      opt.key,
      '#F4F6F8',
      '#ECEEF2',
      '#F4F6F8',
      '#ECEEF2',
      '#FAFBFD',
      '#E7E9ED',
      '#E5E7EB',
      '#DFE1E5',
      '#161A22',
      '#161A22',
      '#242933',
      '#4F5665',
      '#5F6776',
      '#D9DCE2',
      opt.lightChipText,
      '#FFFFFF',
      isGold ? '#936000' : opt.lightChipText,
      '#F59E0B',
      opt.lightChipText,
      opt.lightChipBg,
      opt.lightChipText,
      isGold ? opt.swatchColor : opt.lightChipText,
      isGold ? '#111827' : '#FFFFFF',
      '#DCFCE7',
      '#166534',
      '#B91C1C',
      '#FEE2E2'
    );
  }
  return new LinDoPalette(
    true,
    opt.key,
    '#101217',
    '#101217',
    '#101217',
    '#101217',
    '#181B22',
    '#181B22',
    '#11141B',
    '#212631',
    '#DADBDF',
    '#DADBDF',
    '#C9CBCF',
    '#969CA8',
    '#767E8D',
    '#1E222B',
    opt.darkChipText,
    '#101217',
    opt.darkChipText,
    '#F59E0B',
    opt.darkChipText,
    opt.darkChipBg,
    opt.darkChipText,
    opt.darkChipText,
    '#111827',
    '#143327',
    '#86EFAC',
    '#FCA5A5',
    '#3B1A1F'
  );
}

export function buildLinDoPalette(isDark: boolean, themeKey: BrandThemeKey, lightweight: boolean = false,
  preset: ColorSchemePreset = 'lindo_default'): LinDoPalette {
  const palette: LinDoPalette = buildBaseLinDoPalette(isDark, themeKey, lightweight);
  if (preset === 'linuxdo_web') {
    palette.canvas = isDark ? '#222222' : '#FFFFFF';
    palette.groupedCanvas = isDark ? '#1E1E1E' : '#F5F6F7';
    palette.cardSurface = isDark && !lightweight ? '#2A2A2A' : palette.canvas;
    palette.feedSurface = isDark ? '#222222' : '#F5F6F7';
    palette.elevatedCardSurface = isDark ? '#303030' : '#FFFFFF';
    palette.subtleSurface = isDark ? '#1C1C1C' : '#F5F6F7';
    palette.navBarSurface = isDark ? '#1C1C1C' : '#FFFFFF';
    palette.tonalPill = isDark ? '#363636' : '#EAECEF';
    palette.onTonalPill = isDark ? '#DDDDDD' : '#222222';
    palette.inkPrimary = palette.onTonalPill;
    palette.inkBody = isDark ? '#D2D2D2' : '#222222';
    palette.inkSecondary = isDark ? '#9A9A9A' : '#646464';
    palette.inkTertiary = isDark ? '#7E7E7E' : '#7A7A7A';
    palette.hairline = isDark ? '#383838' : '#E5E7EB';
    if (isDark) {
      palette.onAccent = palette.canvas;
    }
  } else if (preset === 'soft_charcoal') {
    palette.canvas = isDark ? '#1C2128' : '#F2F4F7';
    palette.groupedCanvas = isDark ? '#191E24' : '#EAECEF';
    palette.cardSurface = isDark ? (lightweight ? '#1C2128' : '#22272E') : '#F7F8FA';
    palette.feedSurface = isDark ? '#1C2128' : '#EAECEF';
    palette.elevatedCardSurface = isDark ? '#272D36' : '#FFFFFF';
    palette.subtleSurface = isDark ? '#272D36' : '#E4E7EC';
    palette.navBarSurface = isDark ? '#171B21' : '#E9ECF1';
    palette.tonalPill = isDark ? '#2D333B' : '#DCE0E6';
    palette.onTonalPill = isDark ? '#DCE3EA' : '#1D242E';
    palette.inkPrimary = palette.onTonalPill;
    palette.inkBody = isDark ? '#CDD5DF' : '#2A323F';
    palette.inkSecondary = isDark ? '#909DAB' : '#545E6D';
    palette.inkTertiary = isDark ? '#768390' : '#6B7585';
    palette.hairline = isDark ? '#373E47' : '#D5DAE2';
    if (isDark) {
      palette.onAccent = palette.canvas;
    }
  }
  return palette;
}

export const DEFAULT_LIGHT_PALETTE: LinDoPalette = buildLinDoPalette(false, 'WARM_ORANGE');

export class CategoryChipColors {
  bg: string;
  fg: string;
  dot: string;

  constructor(bg: string, fg: string, dot: string) {
    this.bg = bg;
    this.fg = fg;
    this.dot = dot;
  }
}

export function resolveCategoryChipColors(categoryName: string, colorHex: string, isDark: boolean): CategoryChipColors {
  const cleanHex: string = colorHex.replace('#', '').trim();
  if (/^[0-9a-fA-F]{6}$/.test(cleanHex)) {
    const dot: string = '#' + cleanHex;
    const bg: string = isDark ? ('#24' + cleanHex) : ('#1A' + cleanHex);
    return new CategoryChipColors(bg, isDark ? '#DADBDF' : '#242933', dot);
  }
  if (categoryName.includes('开发') || categoryName.includes('快讯') || categoryName.includes('读书')) {
    return isDark
      ? new CategoryChipColors('#1E293B', '#93C5FD', '#60A5FA')
      : new CategoryChipColors('#EEF3F8', '#3B6E9C', '#3B82F6');
  }
  if (categoryName.includes('资源') || categoryName.includes('文档') || categoryName.includes('扬帆')) {
    return isDark
      ? new CategoryChipColors('#143327', '#6EE7B7', '#34D399')
      : new CategoryChipColors('#EDF6F0', '#2E7D5B', '#10B981');
  }
  if (categoryName.includes('搞七') || categoryName.includes('福利') || categoryName.includes('市场')) {
    return isDark
      ? new CategoryChipColors('#3B2A10', '#FCD34D', '#F59E0B')
      : new CategoryChipColors('#FDF6E9', '#B7791F', '#F59E0B');
  }
  return isDark
    ? new CategoryChipColors('#3B1A1F', '#FCA5A5', '#F87171')
    : new CategoryChipColors('#FCEFF0', '#C53030', '#EF4444');
}

// LINUX DO 专属站点视觉规则（对齐 LinuxDoSiteRules.kt）
const SQUARE_AVATAR_USERS: string[] = ['neo'];
const BLUE_GLOW_USERS: string[] = [
  'neo',
  'kevin',
  'delph1s',
  'king-huiwen-of-qin',
  'nulluser',
  'dos.do',
  'musifei',
  'smnet',
  'syokatu'
];

export function extractUsernameFromAvatarUrl(avatarTemplate: string): string {
  const m: RegExpMatchArray | null = avatarTemplate.match(/\/user_avatar\/[^/]+\/([^/]+)\//i);
  if (m !== null && m[1] !== undefined) {
    return m[1].trim().toLowerCase();
  }
  return '';
}

export function isSquareAvatarUser(username: string, avatarTemplate: string = ''): boolean {
  let clean: string = username.trim().replace(/^@/, '').toLowerCase();
  if (clean.length === 0 && avatarTemplate.length > 0) {
    clean = extractUsernameFromAvatarUrl(avatarTemplate);
  }
  return SQUARE_AVATAR_USERS.includes(clean);
}

export function resolveAvatarRingColor(
  username: string,
  primaryGroupName: string,
  avatarTemplate: string = ''
): string {
  let clean: string = username.trim().replace(/^@/, '').toLowerCase();
  if (clean.length === 0 && avatarTemplate.length > 0) {
    clean = extractUsernameFromAvatarUrl(avatarTemplate);
  }
  if (BLUE_GLOW_USERS.includes(clean)) {
    return '#00AEFF';
  }
  const grp: string = primaryGroupName.trim().toLowerCase();
  if (grp === 'g-merchant' || grp === 'g-merchant2' || grp === 'merchant') {
    return '#F5BF03';
  }
  return '';
}

export function withHexAlpha(hexColor: string, alphaHex2: string): string {
  const clean: string = hexColor.replace('#', '').trim();
  const rgb: string = clean.length >= 6 ? clean.slice(clean.length - 6) : '000000';
  return '#' + alphaHex2 + rgb;
}

export function resolveAvatarUrl(avatarTemplate: string, size: number = 96): string {
  const raw: string = avatarTemplate.trim();
  if (raw.length === 0) {
    return '';
  }
  // Match Android's static thumbnail buckets, including concrete URLs from chat and search.
  const tier: string = size > 144 ? '288' : '144';
  let url: string = normalizeAbsoluteLinuxDoUrl(raw.split('{size}').join(tier));
  const sized: RegExpExecArray | null =
    /\/(?:user_avatar\/[^/?#]+\/[^/?#]+|letter_avatar\/[^/?#]+|v\d+\/letter\/[^/?#]+\/[^/?#]+)\/(\d+)(?=\/|\.)/.exec(url.split('?')[0].split('#')[0]);
  if (sized !== null) {
    const end: number = sized.index + sized[0].length;
    url = url.slice(0, end - sized[1].length) + tier + url.slice(end);
  }
  url = url.replace(/^https?:\/\/linux\.do\/(user_avatar\/linux\.do|letter_avatar)\//i, 'https://cdn.ldstatic.com/$1/');
  url = url.replace(/^https?:\/\/(?:linux\.do|cdn\.ldstatic\.com)\/letter_avatar_proxy\//i, 'https://avatars.discourse-cdn.com/');
  if (url.startsWith('https://avatars.discourse-cdn.com/')) {
    url = url.replace(/\.webp(\?.*)?$/i, '.png$1');
  }
  return url;
}

export class CategoryVisualSpec {
  iconName: string;
  colorHex: string;

  constructor(iconName: string, colorHex: string) {
    this.iconName = iconName;
    this.colorHex = colorHex;
  }
}

export function resolveOfficialCategoryVisual(
  name: string,
  slug: string,
  rawColorHex: string
): CategoryVisualSpec {
  const base: string = name.split(',')[0].trim();
  const key: string = (base + ' ' + slug).toLowerCase();
  if (key.includes('开发') || key.includes('develop') || key.includes('code')) {
    return new CategoryVisualSpec('FaCode', '#32C3C3');
  }
  if (key.includes('搞七') || key.includes('日常') || key.includes('gossip') || key.includes('water')) {
    return new CategoryVisualSpec('FaDroplet', '#3AB54A');
  }
  if (key.includes('福利') || key.includes('羊毛') || key.includes('welfare')) {
    return new CategoryVisualSpec('FaPiggyBank', '#E45735');
  }
  if (base.includes('资源荟萃') || key.includes('resource') || key.includes('share')) {
    return new CategoryVisualSpec('FaShareNodes', '#12A89D');
  }
  if (key.includes('网盘') || key.includes('cloud') || key.includes('drive')) {
    return new CategoryVisualSpec('FaHardDrive', '#16B176');
  }
  if (key.includes('文档') || key.includes('doc')) {
    return new CategoryVisualSpec('FaBook', '#9CB6C4');
  }
  if (key.includes('非我') || key.includes('招聘') || key.includes('job') || key.includes('briefcase')) {
    return new CategoryVisualSpec('FaBriefcase', '#A8C6FE');
  }
  if (key.includes('读书') || key.includes('reading')) {
    return new CategoryVisualSpec('FaBookOpenReader', '#E0D900');
  }
  if (key.includes('快讯') || key.includes('前沿') || key.includes('news')) {
    return new CategoryVisualSpec('FaNewspaper', '#BB8FCE');
  }
  if (key.includes('记忆') || key.includes('rss')) {
    return new CategoryVisualSpec('FaRss', '#F7941D');
  }
  if (key.includes('国产') || key.includes('seedling') || key.includes('domestic')) {
    return new CategoryVisualSpec('FaSeedling', '#D12C25');
  }
  if (key.includes('虫洞') || key.includes('广场') || key.includes('wormhole')) {
    return new CategoryVisualSpec('FaHurricane', '#FF00F7');
  }
  if (key.includes('运营') || key.includes('反馈') || key.includes('feedback') || key.includes('meta')) {
    return new CategoryVisualSpec('FaComments', '#808281');
  }
  if (key.includes('公告') || key.includes('notice') || key.includes('announce')) {
    return new CategoryVisualSpec('FaBullhorn', '#F1592A');
  }
  if (key.includes('悬赏') || key.includes('award') || key.includes('bounty')) {
    return new CategoryVisualSpec('FaAward', '#C4B512');
  }
  if (key.includes('活动') || key.includes('activity') || key.includes('meetup')) {
    return new CategoryVisualSpec('FaUsers', '#38571A');
  }
  if (key.includes('模板') || key.includes('template')) {
    return new CategoryVisualSpec('FaClone', '#04A407');
  }
  if (key.includes('跳蚤') || key.includes('市场') || key.includes('trade')) {
    return new CategoryVisualSpec('FaStore', '#ED207B');
  }
  if (key.includes('扬帆') || key.includes('起航') || key.includes('sail')) {
    return new CategoryVisualSpec('FaRocket', '#F7941D');
  }
  if (key.includes('积分') || key.includes('乐园') || key.includes('coin')) {
    return new CategoryVisualSpec('FaCoins', '#E0D900');
  }
  if (key.includes('孵化') || key.includes('incubat')) {
    return new CategoryVisualSpec('FaLightbulb', '#F7941D');
  }
  if (key.includes('深海') || key.includes('幽域') || key.includes('abyss')) {
    return new CategoryVisualSpec('FaWater', '#12A89D');
  }
  const cleanHex: string = rawColorHex.replace('#', '').trim();
  const resolvedHex: string = /^[0-9a-fA-F]{6}$/.test(cleanHex) ? ('#' + cleanHex) : '#32C3C3';
  return new CategoryVisualSpec('FaCode', resolvedHex);
}

export class TagVisualSpec {
  iconName: string;
  colorHex: string;
  isFallback: boolean;

  constructor(iconName: string, colorHex: string, isFallback: boolean) {
    this.iconName = iconName;
    this.colorHex = colorHex;
    this.isFallback = isFallback;
  }
}

export function resolveOfficialTagVisual(tag: string): TagVisualSpec {
  const clean: string = tag.trim().replace(/^#/, '').trim();
  const lower: string = clean.toLowerCase();
  if (clean === '纯水' || clean.includes('水')) {
    return new TagVisualSpec('FaFaucet', '#F7941D', false);
  }
  if (clean === '快问快答' || clean.includes('问答') || clean.includes('求助')) {
    return new TagVisualSpec('FaCircleQuestion', '#32C3C3', false);
  }
  if (
    clean === '人工智能' ||
    lower === 'ai' || lower === 'chatgpt' || lower === 'claude' || lower === 'claudecode' ||
    lower === 'gemini' || lower === 'openai' || lower === 'deepseek' || lower === 'codex' ||
    lower === 'cursor' || lower === 'mcp'
  ) {
    return new TagVisualSpec('FaRobot', '#A8C6FE', false);
  }
  if (clean === '公告' || clean.includes('站务')) {
    return new TagVisualSpec('FaBullhorn', '#F1592A', false);
  }
  if (clean === '原创') {
    return new TagVisualSpec('FaFeatherPointed', '#3AB54A', false);
  }
  if (clean === '抽奖' || clean.includes('福利') || clean.includes('公益') || clean.includes('羊毛')) {
    return new TagVisualSpec('FaGift', '#E45735', false);
  }
  if (clean.includes('精华')) {
    return new TagVisualSpec('FaFire', '#F59E0B', false);
  }
  if (clean === '集中帖' || clean.includes('合集')) {
    return new TagVisualSpec('FaLayerGroup', '#12A89D', false);
  }
  if (clean === '树洞' || clean === '情感' || clean === '病友') {
    return new TagVisualSpec('FaTree', '#16B176', false);
  }
  if (clean.includes('网盘') || clean.includes('夸克') || clean.includes('云盘')) {
    return new TagVisualSpec('FaCloud', '#38BDF8', false);
  }
  if (
    clean === '软件开发' || clean === '配置优化' || clean.includes('开源') ||
    clean === '教程' || clean === '软件调试' || lower === 'linux'
  ) {
    return new TagVisualSpec('FaCode', '#32C3C3', false);
  }
  if (clean === '网络安全') {
    return new TagVisualSpec('FaShieldHalved', '#10B981', false);
  }
  if (lower === 'vps' || lower === 'nas' || lower === 'pt' || lower === 'docker' || clean.includes('服务')) {
    return new TagVisualSpec('FaServer', '#60A5FA', false);
  }
  if (clean === '影视' || clean === '电影' || clean === '动漫') {
    return new TagVisualSpec('FaFilm', '#BB8FCE', false);
  }
  if (clean === '游戏') {
    return new TagVisualSpec('FaGamepad', '#F472B6', false);
  }
  if (clean === '读书' || clean === '书籍') {
    return new TagVisualSpec('FaBook', '#E0D900', false);
  }
  if (clean === '职场' || clean === '求职') {
    return new TagVisualSpec('FaBriefcase', '#A8C6FE', false);
  }
  if (clean === '金融经济' || lower === 'aff') {
    return new TagVisualSpec('FaCoins', '#FADB14', false);
  }
  return new TagVisualSpec('FaTag', '', true);
}

export function resolveOfficialTagIcon(tag: string): string {
  return resolveOfficialTagVisual(tag).iconName;
}

export function formatCompactNumber(num: number): string {
  if (num < 1000) {
    return num.toString();
  }
  const k: number = num / 1000;
  return (Math.round(k * 10) / 10).toString() + 'k';
}

export function normalizeAbsoluteLinuxDoUrl(rawUrl: string): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed.length === 0) {
    return '';
  }
  if (trimmed.toLowerCase().startsWith('upload://')) {
    return 'https://linux.do/uploads/short-url/' + trimmed.slice('upload://'.length);
  }
  if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return 'https:' + trimmed;
  }
  if (trimmed.startsWith('/')) {
    return 'https://linux.do' + trimmed;
  }
  return 'https://linux.do/' + trimmed;
}

export function isHolographicTitle(title: string): boolean {
  const lower: string = title.trim().toLowerCase();
  return lower === '种子用户' || lower === '破界者' || lower === 'premium';
}
