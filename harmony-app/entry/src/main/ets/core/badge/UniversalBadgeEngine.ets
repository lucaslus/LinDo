import { GrantedBadgeItem } from '../model/LinuxDoModels';

export interface BadgeTierPaletteSpec {
  tierName: string;
  tierColorHex: string;
}

const KNOWN_BADGE_SUFFIXES: Set<string> = new Set<string>([
  'angles_up',
  'at',
  'baby',
  'book_open_reader',
  'bullhorn',
  'certificate',
  'cube',
  'dragon',
  'envelope',
  'fab_apple',
  'fab_git_alt',
  'face_smile',
  'far_eye',
  'far_pen_to_square',
  'file_lines',
  'file_signature',
  'flag',
  'hammer',
  'heart',
  'link',
  'medal',
  'pen',
  'pencil',
  'quote_right',
  'reply',
  'seedling',
  'share_nodes',
  'shield_halved',
  'square_check',
  'stamp',
  'user',
  'user_pen',
  'user_plus',
  'water'
]);

/**
 * Discourse 通用徽章渲染引擎（1:1 对齐 Android `UniversalBadgeEngine.kt`）。
 * 金/银/铜三阶金属色在浅色与深色主题下保持一致高饱和对比。
 */
export class UniversalBadgeEngine {
  static readonly GOLD_HEX: string = '#E7C300';
  static readonly SILVER_HEX: string = '#C0C0C0';
  static readonly BRONZE_HEX: string = '#CD7F32';

  static badgeTierColor(badgeTypeId: number): string {
    if (badgeTypeId === 1) {
      return UniversalBadgeEngine.GOLD_HEX;
    }
    if (badgeTypeId === 2) {
      return UniversalBadgeEngine.SILVER_HEX;
    }
    return UniversalBadgeEngine.BRONZE_HEX;
  }

  static badgeTierName(badgeTypeId: number): string {
    if (badgeTypeId === 1) {
      return '金质徽章';
    }
    if (badgeTypeId === 2) {
      return '银质徽章';
    }
    return '铜质徽章';
  }

  static resolveTierSpec(badgeTypeId: number): BadgeTierPaletteSpec {
    return {
      tierName: UniversalBadgeEngine.badgeTierName(badgeTypeId),
      tierColorHex: UniversalBadgeEngine.badgeTierColor(badgeTypeId)
    };
  }

  static artworkUrl(badge: GrantedBadgeItem): string {
    const raw: string = badge.imageUrl.trim();
    if (raw.length === 0) {
      return '';
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    if (raw.startsWith('//')) {
      return 'https:' + raw;
    }
    if (raw.startsWith('/')) {
      return 'https://linux.do' + raw;
    }
    return 'https://linux.do/' + raw;
  }

  static resolveLocalBadgeIconKey(iconName: string, badgeId: number, badgeName: string): string {
    const normalized: string = UniversalBadgeEngine.normalizeDiscourseIcon(iconName);
    if (normalized.length > 0 && KNOWN_BADGE_SUFFIXES.has(normalized)) {
      return 'Badge_' + normalized;
    }

    const strippedPrefix: string = normalized
      .replace(/^far_/, '')
      .replace(/^fab_/, '')
      .replace(/^fas_/, '');
    if (strippedPrefix.length > 0 && KNOWN_BADGE_SUFFIXES.has(strippedPrefix)) {
      return 'Badge_' + strippedPrefix;
    }

    if (normalized === 'eye' || badgeId === 45 || badgeId === 46 || badgeId === 47 ||
      badgeName.includes('全年不落') || badgeName.includes('狂热') || badgeName.includes('迷人')) {
      return 'Badge_far_eye';
    }
    if (badgeName.includes('受欢迎') || badgeName.includes('喜爱') || badgeName.includes('感激') ||
      badgeName.includes('赞') || badgeName.includes('秋波') || badgeName.includes('博爱') ||
      badgeName.includes('点赞') || normalized === 'thumbs_up' || normalized === 'thumbsup') {
      return 'Badge_heart';
    }
    if (badgeName.includes('善解人意') || badgeName.includes('表情') || normalized === 'smile') {
      return 'Badge_face_smile';
    }
    if (badgeId === 102 || badgeName.includes('种子') || badgeName.includes('新人')) {
      return 'Badge_seedling';
    }
    if (badgeName.includes('阅读') || badgeName.includes('读者')) {
      return 'Badge_book_open_reader';
    }
    if (badgeName.includes('编辑') || normalized === 'edit' || normalized === 'pen_to_square') {
      return 'Badge_pen';
    }
    if (badgeName.includes('链接') || badgeName.includes('分享') || normalized === 'share') {
      return 'Badge_share_nodes';
    }
    if (badgeName.includes('解决方案') || badgeName.includes('解答') || badgeName.includes('最佳')) {
      return 'Badge_square_check';
    }
    if (badgeName.includes('公告') || badgeName.includes('宣传')) {
      return 'Badge_bullhorn';
    }
    if (badgeName.includes('开发者') || badgeName.includes('代码') || normalized === 'git_alt') {
      return 'Badge_fab_git_alt';
    }
    if (badgeName.includes('邀请') || badgeName.includes('欢迎')) {
      return 'Badge_user_plus';
    }
    if (badgeName.includes('龙') || badgeName.includes('破界')) {
      return 'Badge_dragon';
    }
    if (badgeName.includes('水') || badgeName.includes('活跃')) {
      return 'Badge_water';
    }
    if (badgeName.includes('引用')) {
      return 'Badge_quote_right';
    }
    if (badgeName.includes('私信') || badgeName.includes('邮件')) {
      return 'Badge_envelope';
    }
    if (badgeName.includes('认证') || badgeName.includes('信任') || badgeName.includes('护卫')) {
      return 'Badge_shield_halved';
    }
    if (badgeName.includes('签署') || badgeName.includes('协议')) {
      return 'Badge_file_signature';
    }
    if (badgeName.includes('勋章') || badgeName.includes('奖章')) {
      return 'Badge_medal';
    }
    if (badgeName.includes('升级') || badgeName.includes('晋升')) {
      return 'Badge_angles_up';
    }
    return 'Badge_certificate';
  }

  private static normalizeDiscourseIcon(raw: string): string {
    let s: string = raw.trim().toLowerCase();
    if (s.length === 0) {
      return '';
    }
    if (s.startsWith('fab ')) {
      s = 'fab_' + s.slice(4).trim();
    } else if (s.startsWith('far ')) {
      s = 'far_' + s.slice(4).trim();
    } else if (s.startsWith('fas ')) {
      s = s.slice(4).trim();
    }
    s = s.replace(/^d-icon-/, '');
    s = s.replace(/^fa-/, '');
    s = s.replace(/^(fab_|far_|fas_)fa-/, '$1');
    s = s.replace(/-/g, '_').replace(/\s+/g, '_');
    return s;
  }
}
