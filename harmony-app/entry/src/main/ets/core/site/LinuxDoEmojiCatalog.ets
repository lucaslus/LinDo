import { LinuxDoSiteRules } from './LinuxDoSiteRules';

export const APP_STORAGE_EMOJI_CATALOG_VERSION: string = 'lindoEmojiCatalogVersion';

export class LinuxDoEmojiItem {
  shortcode: string;
  unicode: string;
  customUrl: string;
  group: string;
  keywordsZh: string;

  constructor(
    shortcode: string,
    unicode: string = '',
    customUrl: string = '',
    group: string = 'default',
    keywordsZh: string = ''
  ) {
    this.shortcode = shortcode;
    this.unicode = unicode;
    this.customUrl = customUrl;
    this.group = group;
    this.keywordsZh = keywordsZh;
  }

  markdownCode(): string {
    return ':' + this.shortcode.toLowerCase() + ':';
  }

  resolvedImageUrl(): string {
    if (this.customUrl.trim().length > 0) {
      return LinuxDoSiteRules.resolveUrl(this.customUrl);
    }
    return LinuxDoEmojiCatalog.resolveReactionImageUrl(this.shortcode);
  }
}

export class LinuxDoEmojiGroup {
  id: string;
  labelZh: string;
  items: LinuxDoEmojiItem[];
  iconKey: string;
  iconUnicode: string;
  iconUrl: string;

  constructor(
    id: string,
    labelZh: string,
    items: LinuxDoEmojiItem[],
    iconKey: string = id,
    iconUnicode: string = '',
    iconUrl: string = ''
  ) {
    this.id = id;
    this.labelZh = labelZh;
    this.items = items;
    this.iconKey = iconKey;
    this.iconUnicode = iconUnicode;
    this.iconUrl = iconUrl;
  }
}

class GroupMetaSpec {
  labelZh: string;
  iconKey: string;
  iconUnicode: string;
  isBrandPack: boolean;

  constructor(labelZh: string, iconKey: string, iconUnicode: string = '', isBrandPack: boolean = false) {
    this.labelZh = labelZh;
    this.iconKey = iconKey;
    this.iconUnicode = iconUnicode;
    this.isBrandPack = isBrandPack;
  }
}

export class ServerEmojiEntry {
  group: string;
  name: string;
  url: string;

  constructor(group: string, name: string, url: string) {
    this.group = group;
    this.name = name;
    this.url = url;
  }
}

const CUSTOM_PREFIXES: string[] = [
  'feishu_', 'lark_', 'bili_', 'bilibili_', 'tieba_', 'qq_', 'coolapk_',
  'weibo_', 'xhs_', 'acfun_', 'ac_', 'menhera_', 'doraemon_', 'aru_',
  'onion_', 'blob_', 'linuxdo_'
];

/**
 * Linux.do 官方表情与 Discourse Reactions 统一注册表（1:1 对齐 Android `LinuxDoEmojiCatalog.kt`）。
 */
export class LinuxDoEmojiCatalog {
  static readonly officialReactions: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('heart', '❤️', '', 'official', '爱心 点赞 喜欢 心心'),
    new LinuxDoEmojiItem('+1', '👍', '', 'official', '赞 赞同 大拇指 强'),
    new LinuxDoEmojiItem('laughing', '😆', '', 'official', '大笑 哈哈 笑死'),
    new LinuxDoEmojiItem('open_mouth', '😮', '', 'official', '惊讶 哇 卧槽 吃惊'),
    new LinuxDoEmojiItem('clap', '👏', '', 'official', '鼓掌 啪啪 好棒'),
    new LinuxDoEmojiItem('confetti_ball', '🎊', '', 'official', '庆祝 撒花 恭喜 礼花'),
    new LinuxDoEmojiItem('hugs', '🤗', '', 'official', '抱抱 拥抱 贴贴 安慰'),
    new LinuxDoEmojiItem('distorted_face', '🫠', '', 'official', '融化 裂开 麻了 扭曲'),
    new LinuxDoEmojiItem('tieba_087', '', '', 'official', '贴吧 滑稽 狗头'),
    new LinuxDoEmojiItem('bili_057', '', '', 'official', 'B站 小电视 赞')
  ];

  static readonly quickBoostPresets: string[] = [
    '✋ 俺也一样',
    '🚀 前排支持',
    '🎉 感谢分享',
    '🔥 太强了',
    '❤️ 学到了',
    '🫡 瑞思拜',
    '🤣 笑死',
    '🫠 破防了'
  ];

  private static readonly communityMemeEmojis: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('distorted_face', '🫠', '', 'memes', '融化 裂开 麻了 扭曲'),
    new LinuxDoEmojiItem('saluting_face', '🫡', '', 'memes', '致敬 敬礼 收到'),
    new LinuxDoEmojiItem('holding_back_tears', '🥹', '', 'memes', '感动 强忍泪水 破防'),
    new LinuxDoEmojiItem('peeking_eye', '🫣', '', 'memes', '偷看 捂脸看 害羞'),
    new LinuxDoEmojiItem('face_with_diagonal_mouth', '🫤', '', 'memes', '撇嘴 无语 难评'),
    new LinuxDoEmojiItem('dotted_line_face', '🫥', '', 'memes', '隐身 消失 透明人'),
    new LinuxDoEmojiItem('shaking_face', '🫨', '', 'memes', '瞳孔地震 震惊 晃动'),
    new LinuxDoEmojiItem('clown_face', '🤡', '', 'memes', '小丑 竟是我自己'),
    new LinuxDoEmojiItem('nerd_face', '🤓', '', 'memes', '书呆子 懂王 眼镜'),
    new LinuxDoEmojiItem('face_with_monocle', '🧐', '', 'memes', '端详 细品 审视'),
    new LinuxDoEmojiItem('sunglasses', '😎', '', 'memes', '墨镜 酷 装逼 大佬'),
    new LinuxDoEmojiItem('smirk', '😏', '', 'memes', '滑稽 坏笑 邪魅 狗头'),
    new LinuxDoEmojiItem('upside_down_face', '🙃', '', 'memes', '倒脸 呵呵 微笑面对'),
    new LinuxDoEmojiItem('roll_eyes', '🙄', '', 'memes', '翻白眼 无语 呵呵'),
    new LinuxDoEmojiItem('sweat_smile', '😅', '', 'memes', '流汗黄豆 尴尬 汗'),
    new LinuxDoEmojiItem('pleading_face', '🥺', '', 'memes', '可怜 求求 委屈 球球了'),
    new LinuxDoEmojiItem('exploding_head', '🤯', '', 'memes', '头脑风暴 炸裂 脑洞'),
    new LinuxDoEmojiItem('scream', '😱', '', 'memes', '尖叫 惊恐 天呐'),
    new LinuxDoEmojiItem('rage', '😡', '', 'memes', '愤怒 气死 红温'),
    new LinuxDoEmojiItem('skull', '💀', '', 'memes', '骷髅 笑死 寄 凉了'),
    new LinuxDoEmojiItem('ghost', '👻', '', 'memes', '幽灵 鬼 溜了'),
    new LinuxDoEmojiItem('lemon', '🍋', '', 'memes', '柠檬 酸了 慕了 我酸了'),
    new LinuxDoEmojiItem('pill', '💊', '', 'memes', '药丸 吃药 要完'),
    new LinuxDoEmojiItem('dog', '🐶', '', 'memes', '狗头 保命 汪'),
    new LinuxDoEmojiItem('cat', '🐱', '', 'memes', '猫猫 喵 摸鱼'),
    new LinuxDoEmojiItem('fox_face', '🦊', '', 'memes', '狐狸 狡猾'),
    new LinuxDoEmojiItem('whale', '🐳', '', 'memes', '鲸鱼 Docker 大户'),
    new LinuxDoEmojiItem('penguin', '🐧', '', 'memes', '企鹅 Linux 腾讯'),
    new LinuxDoEmojiItem('bug', '🐛', '', 'memes', '虫子 漏洞 Bug'),
    new LinuxDoEmojiItem('unicorn', '🦄', '', 'memes', '独角兽 稀有'),
    new LinuxDoEmojiItem('trollface', '😏', '', 'memes', '滑稽 逗你玩'),
    new LinuxDoEmojiItem('poop', '💩', '', 'memes', '便便 屎山代码')
  ];

  private static readonly smileyEmojis: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('grinning', '😀', '', 'smileys', '笑脸 开心'),
    new LinuxDoEmojiItem('smile', '😄', '', 'smileys', '微笑 高兴'),
    new LinuxDoEmojiItem('grin', '😁', '', 'smileys', '露齿笑 嘻嘻'),
    new LinuxDoEmojiItem('laughing', '😆', '', 'smileys', '大笑 哈哈'),
    new LinuxDoEmojiItem('sweat_smile', '😅', '', 'smileys', '流汗 尴尬笑'),
    new LinuxDoEmojiItem('joy', '😂', '', 'smileys', '笑哭 喜极而泣'),
    new LinuxDoEmojiItem('rofl', '🤣', '', 'smileys', '笑得打滚 笑死'),
    new LinuxDoEmojiItem('blush', '😊', '', 'smileys', '脸红 羞涩 微笑'),
    new LinuxDoEmojiItem('innocent', '😇', '', 'smileys', '天使 乖巧 无辜'),
    new LinuxDoEmojiItem('slightly_smiling_face', '🙂', '', 'smileys', '呵呵 微微笑'),
    new LinuxDoEmojiItem('wink', '😉', '', 'smileys', '眨眼 懂的都懂'),
    new LinuxDoEmojiItem('relieved', '😌', '', 'smileys', '舒心 松一口气'),
    new LinuxDoEmojiItem('heart_eyes', '😍', '', 'smileys', '花痴 喜欢 爱了'),
    new LinuxDoEmojiItem('smiling_face_with_three_hearts', '🥰', '', 'smileys', '喜爱 幸福 贴贴'),
    new LinuxDoEmojiItem('kissing_heart', '😘', '', 'smileys', '飞吻 么么哒'),
    new LinuxDoEmojiItem('yum', '😋', '', 'smileys', '好吃 美味 馋'),
    new LinuxDoEmojiItem('stuck_out_tongue_winking_eye', '😜', '', 'smileys', '吐舌 调皮 略略略'),
    new LinuxDoEmojiItem('zany_face', '🤪', '', 'smileys', '滑稽 搞怪 疯了'),
    new LinuxDoEmojiItem('star_struck', '🤩', '', 'smileys', '星星眼 崇拜 惊艳'),
    new LinuxDoEmojiItem('partying_face', '🥳', '', 'smileys', '派对 庆祝 好耶'),
    new LinuxDoEmojiItem('smirk', '😏', '', 'smileys', '得意 坏笑'),
    new LinuxDoEmojiItem('unamused', '😒', '', 'smileys', '不屑 嫌弃'),
    new LinuxDoEmojiItem('disappointed', '😞', '', 'smileys', '失望 难过'),
    new LinuxDoEmojiItem('pensive', '😔', '', 'smileys', '叹气 忧郁'),
    new LinuxDoEmojiItem('worried', '😟', '', 'smileys', '担心 忧虑'),
    new LinuxDoEmojiItem('confused', '😕', '', 'smileys', '困惑 迷茫'),
    new LinuxDoEmojiItem('persevere', '😣', '', 'smileys', '痛苦 煎熬'),
    new LinuxDoEmojiItem('tired_face', '😫', '', 'smileys', '心累 疲惫 抓狂'),
    new LinuxDoEmojiItem('weary', '😩', '', 'smileys', '太难了 叹气'),
    new LinuxDoEmojiItem('cry', '😢', '', 'smileys', '流泪 哭泣 伤心'),
    new LinuxDoEmojiItem('sob', '😭', '', 'smileys', '痛哭 泪崩 呜呜'),
    new LinuxDoEmojiItem('triumph', '😤', '', 'smileys', '傲娇 哼 努力'),
    new LinuxDoEmojiItem('flushed', '😳', '', 'smileys', '脸红 发呆 惊呆'),
    new LinuxDoEmojiItem('fearful', '😨', '', 'smileys', '害怕 恐惧'),
    new LinuxDoEmojiItem('cold_sweat', '😰', '', 'smileys', '冷汗 慌了'),
    new LinuxDoEmojiItem('thinking', '🤔', '', 'smileys', '思考 琢磨'),
    new LinuxDoEmojiItem('shushing_face', '🤫', '', 'smileys', '嘘 保密 低调'),
    new LinuxDoEmojiItem('hand_over_mouth', '🤭', '', 'smileys', '捂嘴笑 偷笑'),
    new LinuxDoEmojiItem('yawning_face', '🥱', '', 'smileys', '哈欠 困了 无聊'),
    new LinuxDoEmojiItem('sleeping', '😴', '', 'smileys', '睡觉 晚安'),
    new LinuxDoEmojiItem('drooling_face', '🤤', '', 'smileys', '流口水 馋了'),
    new LinuxDoEmojiItem('mask', '😷', '', 'smileys', '口罩 生病 闭嘴'),
    new LinuxDoEmojiItem('thermometer_face', '🤒', '', 'smileys', '发烧 感冒'),
    new LinuxDoEmojiItem('dizzy_face', '😵', '', 'smileys', '晕 眩晕 懵了'),
    new LinuxDoEmojiItem('zipper_mouth_face', '🤐', '', 'smileys', '闭嘴 封口'),
    new LinuxDoEmojiItem('woozy_face', '🥴', '', 'smileys', '微醺 晕乎乎'),
    new LinuxDoEmojiItem('nauseated_face', '🤢', '', 'smileys', '恶心 吐了'),
    new LinuxDoEmojiItem('vomiting_face', '🤮', '', 'smileys', '呕吐 难受')
  ];

  private static readonly gestureEmojis: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('+1', '👍', '', 'people', '点赞 大拇指 牛'),
    new LinuxDoEmojiItem('-1', '👎', '', 'people', '踩 差评 反对'),
    new LinuxDoEmojiItem('clap', '👏', '', 'people', '鼓掌 叫好'),
    new LinuxDoEmojiItem('pray', '🙏', '', 'people', '感谢 拜托 合十'),
    new LinuxDoEmojiItem('hugs', '🤗', '', 'people', '抱抱 拥抱'),
    new LinuxDoEmojiItem('ok_hand', '👌', '', 'people', 'OK 没问题 搞定'),
    new LinuxDoEmojiItem('v', '✌️', '', 'people', '胜利 耶 比心'),
    new LinuxDoEmojiItem('crossed_fingers', '🤞', '', 'people', '祈祷 祝好运'),
    new LinuxDoEmojiItem('love_you_gesture', '🤟', '', 'people', '爱你 摇滚'),
    new LinuxDoEmojiItem('call_me_hand', '🤙', '', 'people', '666 打电话 六'),
    new LinuxDoEmojiItem('muscle', '💪', '', 'people', '加油 肌肉 力量 强'),
    new LinuxDoEmojiItem('wave', '👋', '', 'people', '挥手 你好 再见'),
    new LinuxDoEmojiItem('raised_hands', '🙌', '', 'people', '举双手 欢呼 万岁'),
    new LinuxDoEmojiItem('handshake', '🤝', '', 'people', '握手 合作 成交'),
    new LinuxDoEmojiItem('fist', '✊', '', 'people', '拳头 坚持 加油'),
    new LinuxDoEmojiItem('punch', '👊', '', 'people', '出拳 碰拳 铁拳'),
    new LinuxDoEmojiItem('point_up', '☝️', '', 'people', '楼上 第一 重点'),
    new LinuxDoEmojiItem('point_down', '👇', '', 'people', '楼下 往下看'),
    new LinuxDoEmojiItem('point_left', '👈', '', 'people', '左边 指'),
    new LinuxDoEmojiItem('point_right', '👉', '', 'people', '右边 看这里'),
    new LinuxDoEmojiItem('eyes', '👀', '', 'people', '眼睛 围观 看看'),
    new LinuxDoEmojiItem('brain', '🧠', '', 'people', '大脑 智商 脑子'),
    new LinuxDoEmojiItem('writing_hand', '✍️', '', 'people', '记录 记笔记 写'),
    new LinuxDoEmojiItem('selfie', '🤳', '', 'people', '自拍 手机'),
    new LinuxDoEmojiItem('man_bowing', '🙇', '', 'people', '鞠躬 道歉 感谢'),
    new LinuxDoEmojiItem('person_shrugging', '🤷', '', 'people', '摊手 无奈 不知道'),
    new LinuxDoEmojiItem('person_facepalming', '🤦', '', 'people', '捂脸 没眼看')
  ];

  private static readonly animalEmojis: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('dog', '🐶', '', 'animals', '狗 汪 狗头'),
    new LinuxDoEmojiItem('cat', '🐱', '', 'animals', '猫 喵 猫猫'),
    new LinuxDoEmojiItem('fox_face', '🦊', '', 'animals', '狐狸'),
    new LinuxDoEmojiItem('bear', '🐻', '', 'animals', '熊 小熊'),
    new LinuxDoEmojiItem('panda_face', '🐼', '', 'animals', '熊猫 国宝'),
    new LinuxDoEmojiItem('tiger', '🐯', '', 'animals', '老虎'),
    new LinuxDoEmojiItem('lion', '🦁', '', 'animals', '狮子'),
    new LinuxDoEmojiItem('rabbit', '🐰', '', 'animals', '兔子 兔兔'),
    new LinuxDoEmojiItem('penguin', '🐧', '', 'animals', '企鹅 Linux'),
    new LinuxDoEmojiItem('whale', '🐳', '', 'animals', '鲸鱼 Docker'),
    new LinuxDoEmojiItem('unicorn', '🦄', '', 'animals', '独角兽'),
    new LinuxDoEmojiItem('bug', '🐛', '', 'animals', '虫子 漏洞 Bug'),
    new LinuxDoEmojiItem('seedling', '🌱', '', 'animals', '幼苗 新手 成长'),
    new LinuxDoEmojiItem('four_leaf_clover', '🍀', '', 'animals', '四叶草 幸运')
  ];

  private static readonly foodEmojis: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('coffee', '☕', '', 'food', '咖啡 早安 Java'),
    new LinuxDoEmojiItem('beer', '🍺', '', 'food', '啤酒 干杯'),
    new LinuxDoEmojiItem('beers', '🍻', '', 'food', '碰杯 庆祝'),
    new LinuxDoEmojiItem('popcorn', '🍿', '', 'food', '爆米花 吃瓜 看戏'),
    new LinuxDoEmojiItem('watermelon', '🍉', '', 'food', '西瓜 吃瓜 围观'),
    new LinuxDoEmojiItem('lemon', '🍋', '', 'food', '柠檬 酸了'),
    new LinuxDoEmojiItem('apple', '🍎', '', 'food', '苹果 Apple'),
    new LinuxDoEmojiItem('hamburger', '🍔', '', 'food', '汉堡 美食'),
    new LinuxDoEmojiItem('pizza', '🍕', '', 'food', '披萨'),
    new LinuxDoEmojiItem('cake', '🍰', '', 'food', '蛋糕 生日 庆祝'),
    new LinuxDoEmojiItem('tea', '🍵', '', 'food', '茶 喝茶 养生'),
    new LinuxDoEmojiItem('pill', '💊', '', 'food', '药丸 吃药')
  ];

  private static readonly geekEmojis: LinuxDoEmojiItem[] = [
    new LinuxDoEmojiItem('rocket', '🚀', '', 'objects', '火箭 起飞 发布 冲'),
    new LinuxDoEmojiItem('fire', '🔥', '', 'objects', '火 热门 爆款'),
    new LinuxDoEmojiItem('tada', '🎉', '', 'objects', '礼花 庆祝 恭喜 开奖'),
    new LinuxDoEmojiItem('confetti_ball', '🎊', '', 'objects', '彩球 撒花 庆典'),
    new LinuxDoEmojiItem('sparkles', '✨', '', 'objects', '闪耀 星星 AI 灵感'),
    new LinuxDoEmojiItem('100', '💯', '', 'objects', '满分 一百分 完美'),
    new LinuxDoEmojiItem('trophy', '🏆', '', 'objects', '奖杯 冠军 第一名'),
    new LinuxDoEmojiItem('crown', '👑', '', 'objects', '皇冠 始皇 大佬'),
    new LinuxDoEmojiItem('gem', '💎', '', 'objects', '钻石 宝石 珍贵'),
    new LinuxDoEmojiItem('bulb', '💡', '', 'objects', '灯泡 灵感 想法 点子'),
    new LinuxDoEmojiItem('gear', '⚙️', '', 'objects', '齿轮 设置 配置 调优'),
    new LinuxDoEmojiItem('hammer_and_wrench', '🛠️', '', 'objects', '工具 维护 施工 开发'),
    new LinuxDoEmojiItem('shield', '🛡️', '', 'objects', '盾牌 安全 防护'),
    new LinuxDoEmojiItem('lock', '🔒', '', 'objects', '锁 加密 锁定'),
    new LinuxDoEmojiItem('key', '🔑', '', 'objects', '钥匙 密钥 Token 激活码'),
    new LinuxDoEmojiItem('computer', '💻', '', 'objects', '电脑 笔记本 写代码'),
    new LinuxDoEmojiItem('keyboard', '⌨️', '', 'objects', '键盘 码字 程序员'),
    new LinuxDoEmojiItem('mobile_phone', '📱', '', 'objects', '手机 移动端 App'),
    new LinuxDoEmojiItem('robot', '🤖', '', 'objects', '机器人 AI 智能体 Bot'),
    new LinuxDoEmojiItem('gift', '🎁', '', 'objects', '礼物 福利 抽奖 羊毛'),
    new LinuxDoEmojiItem('moneybag', '💰', '', 'objects', '钱袋 积分 发财 氪金'),
    new LinuxDoEmojiItem('chart_with_upwards_trend', '📈', '', 'objects', '上涨 暴涨 股票 遥遥领先'),
    new LinuxDoEmojiItem('chart_with_downwards_trend', '📉', '', 'objects', '下跌 暴跌 亏麻了'),
    new LinuxDoEmojiItem('warning', '⚠️', '', 'objects', '警告 注意 风险'),
    new LinuxDoEmojiItem('white_check_mark', '✅', '', 'objects', '通过 完成 对勾 已解决'),
    new LinuxDoEmojiItem('x', '❌', '', 'objects', '错误 取消 失败 叉')
  ];

  private static dynamicCustomUrls: Map<string, string> = new Map<string, string>();
  private static dynamicServerGroups: LinuxDoEmojiGroup[] = [];
  private static dynamicEnabledReactions: LinuxDoEmojiItem[] | null = null;
  private static unicodeMapCache: Map<string, string> | null = null;
  static catalogVersion: number = 0;

  private static bumpCatalogVersion(): void {
    LinuxDoEmojiCatalog.catalogVersion += 1;
    AppStorage.setOrCreate<number>(APP_STORAGE_EMOJI_CATALOG_VERSION, LinuxDoEmojiCatalog.catalogVersion);
  }

  /**
   * 当前生效的楼层表态白名单：优先采用站点 `siteSettings.discourse_reactions_enabled_reactions` 动态列表，
   * 未同步前兜底使用 `officialReactions`，确保绝不会把非白名单发帖表情误发给 `discourse-reactions` 触发 422。
   */
  static get activeReactions(): LinuxDoEmojiItem[] {
    return LinuxDoEmojiCatalog.dynamicEnabledReactions !== null
      ? LinuxDoEmojiCatalog.dynamicEnabledReactions
      : LinuxDoEmojiCatalog.officialReactions;
  }

  static updateEnabledReactions(rawEnabledReactions: string, reactionForLike: string = 'heart'): void {
    const tokens: string[] = rawEnabledReactions.split('|');
    const rawList: string[] = [];
    for (let i = 0; i < tokens.length; i++) {
      const cleaned: string = tokens[i].trim().replace(/^:/, '').replace(/:$/, '');
      if (cleaned.length > 0) {
        rawList.push(cleaned);
      }
    }
    if (rawList.length === 0) {
      return;
    }
    const cleanLike: string = reactionForLike.trim().replace(/^:/, '').replace(/:$/, '');
    const likeId: string = cleanLike.length > 0 ? cleanLike : 'heart';
    const orderedIds: string[] = [];
    const seenLower: Set<string> = new Set<string>();
    const addUnique = (id: string): void => {
      const lower: string = id.toLowerCase();
      if (!seenLower.has(lower)) {
        seenLower.add(lower);
        orderedIds.push(id);
      }
    };
    addUnique(likeId);
    for (let i = 0; i < rawList.length; i++) {
      addUnique(rawList[i]);
    }
    const officialByKey: Map<string, LinuxDoEmojiItem> = new Map<string, LinuxDoEmojiItem>();
    for (let i = 0; i < LinuxDoEmojiCatalog.officialReactions.length; i++) {
      const item: LinuxDoEmojiItem = LinuxDoEmojiCatalog.officialReactions[i];
      officialByKey.set(item.shortcode.toLowerCase(), item);
    }
    const built: LinuxDoEmojiItem[] = [];
    for (let i = 0; i < orderedIds.length; i++) {
      const id: string = orderedIds[i];
      const key: string = id.toLowerCase();
      const matched: LinuxDoEmojiItem | undefined = officialByKey.get(key);
      if (matched !== undefined) {
        built.push(matched);
      } else {
        built.push(new LinuxDoEmojiItem(
          id,
          LinuxDoEmojiCatalog.shortcodeToUnicode(id),
          LinuxDoEmojiCatalog.dynamicCustomUrls.get(key) ?? '',
          'official',
          id
        ));
      }
    }
    const prev: LinuxDoEmojiItem[] | null = LinuxDoEmojiCatalog.dynamicEnabledReactions;
    let changed: boolean = prev === null || prev.length !== built.length;
    if (!changed && prev !== null) {
      for (let i = 0; i < built.length; i++) {
        if (prev[i].shortcode !== built[i].shortcode) {
          changed = true;
          break;
        }
      }
    }
    if (changed) {
      LinuxDoEmojiCatalog.dynamicEnabledReactions = built;
      LinuxDoEmojiCatalog.bumpCatalogVersion();
    }
  }

  static hasSyncedServerEmojis(): boolean {
    return LinuxDoEmojiCatalog.dynamicServerGroups.length > 0;
  }

  static registerSingleEmojiUrl(shortcode: string, rawUrl: string): void {
    const cleanName: string = shortcode.trim().replace(/^:/, '').replace(/:$/, '').toLowerCase();
    const cleanUrl: string = rawUrl.trim();
    if (cleanName.length === 0 || cleanUrl.length === 0) {
      return;
    }
    const resolved: string = LinuxDoSiteRules.resolveUrl(cleanUrl);
    if (LinuxDoEmojiCatalog.dynamicCustomUrls.get(cleanName) !== resolved) {
      LinuxDoEmojiCatalog.dynamicCustomUrls.set(cleanName, resolved);
      LinuxDoEmojiCatalog.bumpCatalogVersion();
    }
  }

  static registerDynamicServerEmojis(entries: ServerEmojiEntry[]): void {
    if (entries.length === 0) {
      return;
    }
    const groupItems: Map<string, LinuxDoEmojiItem[]> = new Map<string, LinuxDoEmojiItem[]>();
    const groupMeta: Map<string, GroupMetaSpec> = new Map<string, GroupMetaSpec>();
    const seen: Set<string> = new Set<string>();

    for (let i = 0; i < entries.length; i++) {
      const e: ServerEmojiEntry = entries[i];
      const name: string = e.name.trim().replace(/^:/, '').replace(/:$/, '');
      const url: string = e.url.trim();
      const key: string = name.toLowerCase();
      if (name.length === 0 || url.length === 0 || seen.has(key)) {
        continue;
      }
      seen.add(key);

      let meta: GroupMetaSpec = LinuxDoEmojiCatalog.resolveGroupMeta(e.group);
      const prefixEnd: number = key.indexOf('_');
      if (prefixEnd > 0) {
        const prefix: string = key.slice(0, prefixEnd);
        if (prefix === 'lark' || prefix === 'feishu') {
          meta = LinuxDoEmojiCatalog.resolveGroupMeta('feishu');
        } else if (prefix === 'bili' || prefix === 'bilibili') {
          meta = LinuxDoEmojiCatalog.resolveGroupMeta('bilibili');
        } else if (prefix === 'tieba') {
          meta = LinuxDoEmojiCatalog.resolveGroupMeta('tieba');
        } else if (prefix === 'qq') {
          meta = LinuxDoEmojiCatalog.resolveGroupMeta('qq');
        }
      }

      const fullUrl: string = LinuxDoSiteRules.resolveUrl(url);
      LinuxDoEmojiCatalog.dynamicCustomUrls.set(key, fullUrl);
      const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(key);
      if (!groupMeta.has(meta.iconKey)) {
        groupMeta.set(meta.iconKey, meta);
        groupItems.set(meta.iconKey, []);
      }
      const bucket: LinuxDoEmojiItem[] | undefined = groupItems.get(meta.iconKey);
      if (bucket !== undefined) {
        bucket.push(new LinuxDoEmojiItem(name, uni, fullUrl, meta.labelZh, meta.labelZh + ' ' + meta.iconKey + ' ' + name));
      }
    }

    const built: LinuxDoEmojiGroup[] = [];
    groupMeta.forEach((meta: GroupMetaSpec, iconKey: string) => {
      const items: LinuxDoEmojiItem[] = groupItems.get(iconKey) ?? [];
      if (items.length > 0) {
        built.push(new LinuxDoEmojiGroup(
          'server_' + iconKey,
          meta.labelZh,
          items,
          iconKey,
          meta.iconUnicode,
          meta.isBrandPack ? items[0].resolvedImageUrl() : ''
        ));
      }
    });

    built.sort((a: LinuxDoEmojiGroup, b: LinuxDoEmojiGroup) => {
      const rank = (k: string): number => {
        if (k === 'feishu') {
          return 0;
        }
        if (k === 'bilibili') {
          return 1;
        }
        if (k === 'tieba' || k === 'qq' || k.startsWith('custom')) {
          return 2;
        }
        return 3;
      };
      return rank(a.iconKey) - rank(b.iconKey);
    });

    if (built.length > 0) {
      LinuxDoEmojiCatalog.dynamicServerGroups = built;
      LinuxDoEmojiCatalog.bumpCatalogVersion();
    }
  }

  private static ensureUnicodeMap(): Map<string, string> {
    if (LinuxDoEmojiCatalog.unicodeMapCache !== null) {
      return LinuxDoEmojiCatalog.unicodeMapCache;
    }
    const m: Map<string, string> = new Map<string, string>();
    const batches: LinuxDoEmojiItem[][] = [
      LinuxDoEmojiCatalog.officialReactions,
      LinuxDoEmojiCatalog.communityMemeEmojis,
      LinuxDoEmojiCatalog.smileyEmojis,
      LinuxDoEmojiCatalog.gestureEmojis,
      LinuxDoEmojiCatalog.animalEmojis,
      LinuxDoEmojiCatalog.foodEmojis,
      LinuxDoEmojiCatalog.geekEmojis
    ];
    for (let i = 0; i < batches.length; i++) {
      const arr: LinuxDoEmojiItem[] = batches[i];
      for (let j = 0; j < arr.length; j++) {
        if (arr[j].unicode.length > 0) {
          m.set(arr[j].shortcode.toLowerCase(), arr[j].unicode);
        }
      }
    }
    m.set('red_heart', '❤️');
    m.set('love', '❤️');
    m.set('thumbsup', '👍');
    m.set('thumbs_up', '👍');
    m.set('thumb_up', '👍');
    m.set('thumbsdown', '👎');
    m.set('thumbs_down', '👎');
    m.set('party_popper', '🎉');
    m.set('flame', '🔥');
    m.set('hugging', '🤗');
    m.set('hugging_face', '🤗');
    m.set('thinking_face', '🤔');
    m.set('folded_hands', '🙏');
    m.set('melting_face', '🫠');
    m.set('star', '⭐');
    m.set('boom', '💥');
    m.set('collision', '💥');
    m.set('zap', '⚡');
    m.set('question', '❓');
    m.set('exclamation', '❗');
    m.set('heavy_check_mark', '✔️');
    m.set('check_mark_button', '✅');
    m.set('cross_mark', '❌');
    m.set('droplet', '💧');
    m.set('sweat_drops', '💦');
    m.set('ocean', '🌊');
    m.set('construction', '🚧');
    m.set('megaphone', '📣');
    m.set('mega', '📣');
    m.set('loudspeaker', '📢');
    m.set('pushpin', '📌');
    m.set('round_pushpin', '📍');
    m.set('memo', '📝');
    m.set('pencil', '📝');
    m.set('book', '📖');
    m.set('open_book', '📖');
    m.set('books', '📚');
    m.set('link', '🔗');
    m.set('package', '📦');
    m.set('wrench', '🔧');
    m.set('hammer', '🔨');
    m.set('nut_and_bolt', '🔩');
    m.set('globe_with_meridians', '🌐');
    m.set('earth_asia', '🌏');
    m.set('dizzy', '💫');
    m.set('star2', '🌟');
    m.set('glowing_star', '🌟');
    m.set('rainbow', '🌈');
    m.set('bell', '🔔');
    m.set('no_bell', '🔕');
    m.set('art', '🎨');
    m.set('mag', '🔍');
    m.set('mag_right', '🔎');
    m.set('recycle', '♻️');
    m.set('checkered_flag', '🏁');
    m.set('triangular_flag_on_post', '🚩');
    m.set('new', '🆕');
    m.set('free', '🆓');
    m.set('cool', '🆒');
    m.set('up', '🆙');
    m.set('sos', '🆘');
    m.set('medal', '🏅');
    m.set('sports_medal', '🏅');
    m.set('first_place_medal', '🥇');
    m.set('second_place_medal', '🥈');
    m.set('third_place_medal', '🥉');
    m.set('herb', '🌿');
    m.set('shamrock', '☘️');
    m.set('cherry_blossom', '🌸');
    m.set('rose', '🌹');
    m.set('sunflower', '🌻');
    m.set('snowflake', '❄️');
    m.set('cloud', '☁️');
    m.set('umbrella', '☂️');
    m.set('anchor', '⚓');
    m.set('scissors', '✂️');
    m.set('paperclip', '📎');
    m.set('file_folder', '📁');
    m.set('open_file_folder', '📂');
    m.set('calendar', '📅');
    m.set('bar_chart', '📊');
    m.set('clipboard', '📋');
    m.set('hourglass', '⌛');
    m.set('hourglass_flowing_sand', '⏳');
    m.set('watch', '⌚');
    m.set('alarm_clock', '⏰');
    m.set('stopwatch', '⏱️');
    m.set('electric_plug', '🔌');
    m.set('plug', '🔌');
    m.set('battery', '🔋');
    m.set('satellite', '📡');
    m.set('microscope', '🔬');
    m.set('telescope', '🔭');
    m.set('crystal_ball', '🔮');
    m.set('joystick', '🕹️');
    m.set('video_game', '🎮');
    m.set('musical_note', '🎵');
    m.set('notes', '🎶');
    m.set('headphones', '🎧');
    m.set('microphone', '🎤');
    m.set('clapper', '🎬');
    m.set('camera', '📷');
    LinuxDoEmojiCatalog.unicodeMapCache = m;
    return m;
  }

  static replaceShortcodesInText(text: string): string {
    if (text.length === 0 || !text.includes(':')) {
      return text;
    }
    return text.replace(/:([a-zA-Z0-9_+-]{2,36}(?::t[2-6])?):/g, (full: string, code: string): string => {
      const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(code);
      return uni.length > 0 ? uni : full;
    });
  }

  static shortcodeToUnicode(raw: string): string {
    const trimmed: string = raw.trim().replace(/^:/, '').replace(/:$/, '').toLowerCase();
    if (trimmed.length === 0) {
      return '';
    }
    const m: Map<string, string> = LinuxDoEmojiCatalog.ensureUnicodeMap();
    const direct: string | undefined = m.get(trimmed);
    if (direct !== undefined) {
      return direct;
    }
    const noTone: string = trimmed.replace(/:t[2-6]$/, '');
    const base: string = m.get(noTone) ?? '';
    const tone: RegExpExecArray | null = /:t([2-6])$/.exec(trimmed);
    if (tone !== null && base.length > 0) {
      const modifiers: string[] = ['🏻', '🏼', '🏽', '🏾', '🏿'];
      return base.replace(/\uFE0F$/, '') + modifiers[Number(tone[1]) - 2];
    }
    return base;
  }

  static registeredImageUrl(shortcode: string): string {
    const key: string = shortcode.trim().toLowerCase();
    return LinuxDoEmojiCatalog.dynamicCustomUrls.get(key) ?? '';
  }

  static resolveReactionImageUrl(reactionIdOrShortcode: string): string {
    const clean: string = reactionIdOrShortcode.trim().replace(/^:/, '').replace(/:$/, '').toLowerCase();
    const dyn: string | undefined = LinuxDoEmojiCatalog.dynamicCustomUrls.get(clean);
    if (dyn !== undefined) {
      return dyn;
    }
    // 社区自定义表情（如 tieba_087 / bili_057 / feishu_*）在服务端 `/emojis.json` 尚未同步完成前，
    // 绝不回退到不存在的 twemoji 404 地址，等待动态注册后经 APP_STORAGE_EMOJI_CATALOG_VERSION 自动重绘。
    if (LinuxDoEmojiCatalog.isCustomImageEmoji(clean)) {
      return '';
    }
    const toneMatch: RegExpExecArray | null = /^([a-z0-9_+-]+):t([2-6])$/.exec(clean);
    if (toneMatch !== null) {
      const base: string = toneMatch[1] ?? '';
      const tone: string = toneMatch[2] ?? '';
      const baseFile: string = (base === '+1' || base === 'thumbsup' || base === 'thumb_up') ? '+1' :
        (base === '-1' || base === 'thumbsdown' ? '-1' : base);
      return 'https://linux.do/images/emoji/twemoji/' + baseFile + '/' + tone + '.png?v=12';
    }
    const file: string = (clean === '+1' || clean === 'thumbsup' || clean === 'thumb_up') ? '+1' :
      (clean === '-1' || clean === 'thumbsdown' ? '-1' : clean);
    return 'https://linux.do/images/emoji/twemoji/' + file + '.png?v=12';
  }

  static isCustomImageEmoji(reactionIdOrShortcode: string): boolean {
    const clean: string = reactionIdOrShortcode.trim().replace(/^:/, '').replace(/:$/, '').toLowerCase();
    if (clean.length === 0) {
      return false;
    }
    if (LinuxDoEmojiCatalog.dynamicCustomUrls.has(clean)) {
      return true;
    }
    for (let i = 0; i < CUSTOM_PREFIXES.length; i++) {
      if (clean.startsWith(CUSTOM_PREFIXES[i])) {
        return true;
      }
    }
    return false;
  }

  static getPickerGroups(): LinuxDoEmojiGroup[] {
    const baseFirst: LinuxDoEmojiGroup = new LinuxDoEmojiGroup(
      'official_reactions',
      '官方表态',
      LinuxDoEmojiCatalog.activeReactions,
      'official_reactions',
      '❤️'
    );
    const fallbacks: LinuxDoEmojiGroup[] = [
      new LinuxDoEmojiGroup('smileys', '笑脸', LinuxDoEmojiCatalog.smileyEmojis, 'smileys', '😀'),
      new LinuxDoEmojiGroup('gestures', '人物与手势', LinuxDoEmojiCatalog.gestureEmojis, 'people', '👋'),
      new LinuxDoEmojiGroup('animals', '动物与自然', LinuxDoEmojiCatalog.animalEmojis, 'animals', '🐻'),
      new LinuxDoEmojiGroup('food', '食物与饮品', LinuxDoEmojiCatalog.foodEmojis, 'food', '🍔'),
      new LinuxDoEmojiGroup('geek_celebration', '物品与庆典', LinuxDoEmojiCatalog.geekEmojis, 'objects', '💡'),
      new LinuxDoEmojiGroup('community_memes', '社区热梗', LinuxDoEmojiCatalog.communityMemeEmojis, 'memes', '🫠')
    ];
    const serverKeys: Set<string> = new Set<string>();
    for (let i = 0; i < LinuxDoEmojiCatalog.dynamicServerGroups.length; i++) {
      serverKeys.add(LinuxDoEmojiCatalog.dynamicServerGroups[i].iconKey);
    }
    const out: LinuxDoEmojiGroup[] = [baseFirst];
    for (let i = 0; i < LinuxDoEmojiCatalog.dynamicServerGroups.length; i++) {
      out.push(LinuxDoEmojiCatalog.dynamicServerGroups[i]);
    }
    for (let i = 0; i < fallbacks.length; i++) {
      if (!serverKeys.has(fallbacks[i].iconKey)) {
        out.push(fallbacks[i]);
      }
    }
    return out;
  }

  static searchEmojis(query: string): LinuxDoEmojiItem[] {
    const q: string = query.trim().toLowerCase().replace(/^:/, '').replace(/:$/, '');
    if (q.length === 0) {
      return LinuxDoEmojiCatalog.officialReactions.concat(LinuxDoEmojiCatalog.communityMemeEmojis);
    }
    const groups: LinuxDoEmojiGroup[] = LinuxDoEmojiCatalog.getPickerGroups();
    const seen: Set<string> = new Set<string>();
    const out: LinuxDoEmojiItem[] = [];
    for (let i = 0; i < groups.length; i++) {
      const items: LinuxDoEmojiItem[] = groups[i].items;
      for (let j = 0; j < items.length; j++) {
        const it: LinuxDoEmojiItem = items[j];
        const key: string = it.shortcode.toLowerCase();
        if (seen.has(key)) {
          continue;
        }
        if (
          key.includes(q) ||
          it.keywordsZh.toLowerCase().includes(q) ||
          it.unicode === q
        ) {
          seen.add(key);
          out.push(it);
        }
      }
    }
    return out;
  }

  private static resolveGroupMeta(rawKey: string): GroupMetaSpec {
    const clean: string = rawKey.replace(/^✨/, '').trim();
    const key: string = clean.toLowerCase().replace(/-/g, '_').replace(/\s+/g, '_');
    if (key === 'smileys_&_emotion' || key === 'smileys_&_people' || key === 'smileys' || clean === '笑脸') {
      return new GroupMetaSpec('笑脸', 'smileys', '😀');
    }
    if (key === 'people_&_body' || key === 'gestures' || clean === '人物与手势') {
      return new GroupMetaSpec('人物与手势', 'people', '👋');
    }
    if (key === 'animals_&_nature' || key === 'animals' || clean === '动物与自然') {
      return new GroupMetaSpec('动物与自然', 'animals', '🐻');
    }
    if (key === 'food_&_drink' || key === 'food' || clean === '食物与饮品') {
      return new GroupMetaSpec('食物与饮品', 'food', '🍔');
    }
    if (key === 'travel_&_places' || key === 'travel' || clean === '旅行与地点') {
      return new GroupMetaSpec('旅行与地点', 'travel', '✈️');
    }
    if (key === 'activities' || clean === '活动') {
      return new GroupMetaSpec('活动', 'activities', '⚽');
    }
    if (key === 'objects' || key === 'geek_celebration' || clean === '物品') {
      return new GroupMetaSpec('物品', 'objects', '💡');
    }
    if (key === 'symbols' || clean === '符号') {
      return new GroupMetaSpec('符号', 'symbols', '🔣');
    }
    if (key === 'flags' || clean === '旗帜') {
      return new GroupMetaSpec('旗帜', 'flags', '🏁');
    }
    if (key.includes('feishu') || key.includes('lark') || clean.includes('飞书')) {
      return new GroupMetaSpec('飞书', 'feishu', '', true);
    }
    if (key.includes('bili') || clean.toLowerCase().includes('b站') || clean.includes('小电视') || clean.includes('哔哩哔哩')) {
      return new GroupMetaSpec('B站', 'bilibili', '', true);
    }
    if (key.includes('tieba') || clean.includes('贴吧') || clean.includes('滑稽')) {
      return new GroupMetaSpec('贴吧', 'tieba', '', true);
    }
    if (key === 'qq' || clean.includes('小黄脸') || clean.toLowerCase().includes('qq')) {
      return new GroupMetaSpec('小黄脸', 'qq', '', true);
    }
    if (key.includes('coolapk') || clean.includes('酷安')) {
      return new GroupMetaSpec('酷安', 'coolapk', '', true);
    }
    if (key.includes('weibo') || clean.includes('微博')) {
      return new GroupMetaSpec('微博', 'weibo', '', true);
    }
    if (key.includes('xhs') || key.includes('xiaohongshu') || clean.includes('小红书')) {
      return new GroupMetaSpec('小红书', 'xhs', '', true);
    }
    if (key.includes('acfun') || clean.toLowerCase().includes('ac娘')) {
      return new GroupMetaSpec('AC娘', 'acfun', '', true);
    }
    if (key.includes('menhera') || clean.includes('胡桃')) {
      return new GroupMetaSpec('七濑胡桃', 'menhera', '', true);
    }
    if (key.includes('doraemon') || clean.includes('哆啦')) {
      return new GroupMetaSpec('哆啦A梦', 'doraemon', '', true);
    }
    if (key.includes('aru') || clean.includes('阿鲁')) {
      return new GroupMetaSpec('阿鲁', 'aru', '', true);
    }
    if (key.includes('onion') || clean.includes('洋葱')) {
      return new GroupMetaSpec('洋葱头', 'onion', '', true);
    }
    if (key.includes('blob') || clean.includes('果冻')) {
      return new GroupMetaSpec('果冻Blob', 'blob', '', true);
    }
    if (key === 'default' || key === 'ungrouped') {
      return new GroupMetaSpec('社区精选', 'custom_pack', '🎭', true);
    }
    return new GroupMetaSpec(clean, 'custom_' + key, '', true);
  }
}
