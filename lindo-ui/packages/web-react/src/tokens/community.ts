/* GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/community.tokens.json and run `npm run tokens:build`. */
import type { LindoIconName } from "./icons";

export interface LindoCategoryVisualRule {
  readonly id: string;
  readonly iconKey: string;
  readonly iconName: LindoIconName;
  readonly color: string;
  readonly keywords: readonly string[];
  readonly restricted: boolean;
}

export interface LindoTagVisualRule {
  readonly id: string;
  readonly iconName: LindoIconName;
  readonly color: string;
  readonly exact: readonly string[];
  readonly contains: readonly string[];
  readonly exactLower: readonly string[];
}

export interface LindoCategoryVisual {
  readonly iconName: LindoIconName;
  readonly color: string;
  readonly restricted: boolean;
  readonly displayLabel: string;
}

export interface LindoTagVisual {
  readonly iconName: LindoIconName;
  readonly color: string;
}

export type LindoBadgeTierKey = "gold" | "silver" | "bronze";

export const LINDO_CATEGORY_RULES: readonly LindoCategoryVisualRule[] = [
  {
    "id": "dev",
    "iconKey": "code",
    "iconName": "FaCode",
    "color": "#32C3C3",
    "keywords": [
      "开发"
    ],
    "restricted": false
  },
  {
    "id": "daily",
    "iconKey": "droplet",
    "iconName": "FaDroplet",
    "color": "#3AB54A",
    "keywords": [
      "搞七",
      "日常"
    ],
    "restricted": false
  },
  {
    "id": "welfare",
    "iconKey": "piggy-bank",
    "iconName": "FaPiggyBank",
    "color": "#E45735",
    "keywords": [
      "福利",
      "羊毛"
    ],
    "restricted": false
  },
  {
    "id": "resources",
    "iconKey": "square-share-nodes",
    "iconName": "FaShareNodes",
    "color": "#12A89D",
    "keywords": [
      "资源荟萃"
    ],
    "restricted": false
  },
  {
    "id": "drive",
    "iconKey": "hard-drive",
    "iconName": "FaHardDrive",
    "color": "#16B176",
    "keywords": [
      "网盘"
    ],
    "restricted": false
  },
  {
    "id": "docs",
    "iconKey": "book",
    "iconName": "FaBook",
    "color": "#9CB6C4",
    "keywords": [
      "文档"
    ],
    "restricted": false
  },
  {
    "id": "jobs",
    "iconKey": "briefcase",
    "iconName": "FaBriefcase",
    "color": "#A8C6FE",
    "keywords": [
      "非我",
      "招聘"
    ],
    "restricted": false
  },
  {
    "id": "reading",
    "iconKey": "book-open-reader",
    "iconName": "FaBookOpenReader",
    "color": "#E0D900",
    "keywords": [
      "读书"
    ],
    "restricted": false
  },
  {
    "id": "news",
    "iconKey": "newspaper",
    "iconName": "FaNewspaper",
    "color": "#BB8FCE",
    "keywords": [
      "快讯",
      "前沿"
    ],
    "restricted": false
  },
  {
    "id": "memory",
    "iconKey": "rss",
    "iconName": "FaRss",
    "color": "#F7941D",
    "keywords": [
      "记忆"
    ],
    "restricted": false
  },
  {
    "id": "domestic",
    "iconKey": "seedling",
    "iconName": "FaSeedling",
    "color": "#D12C25",
    "keywords": [
      "国产"
    ],
    "restricted": false
  },
  {
    "id": "wormhole",
    "iconKey": "hurricane",
    "iconName": "FaHurricane",
    "color": "#FF00F7",
    "keywords": [
      "虫洞",
      "广场"
    ],
    "restricted": true
  },
  {
    "id": "feedback",
    "iconKey": "comments",
    "iconName": "FaComments",
    "color": "#808281",
    "keywords": [
      "运营",
      "反馈"
    ],
    "restricted": false
  },
  {
    "id": "announce",
    "iconKey": "bullhorn",
    "iconName": "FaBullhorn",
    "color": "#F1592A",
    "keywords": [
      "公告"
    ],
    "restricted": false
  },
  {
    "id": "bounty",
    "iconKey": "award",
    "iconName": "FaAward",
    "color": "#C4B512",
    "keywords": [
      "悬赏"
    ],
    "restricted": false
  },
  {
    "id": "events",
    "iconKey": "users",
    "iconName": "FaUsers",
    "color": "#38571A",
    "keywords": [
      "活动"
    ],
    "restricted": false
  },
  {
    "id": "templates",
    "iconKey": "clone",
    "iconName": "FaClone",
    "color": "#04A407",
    "keywords": [
      "模板"
    ],
    "restricted": false
  },
  {
    "id": "market",
    "iconKey": "store",
    "iconName": "FaStore",
    "color": "#ED207B",
    "keywords": [
      "跳蚤",
      "市场"
    ],
    "restricted": false
  },
  {
    "id": "sail",
    "iconKey": "rocket",
    "iconName": "FaRocket",
    "color": "#F7941D",
    "keywords": [
      "扬帆",
      "起航"
    ],
    "restricted": false
  },
  {
    "id": "points",
    "iconKey": "coins",
    "iconName": "FaCoins",
    "color": "#E0D900",
    "keywords": [
      "积分",
      "乐园"
    ],
    "restricted": false
  },
  {
    "id": "incubate",
    "iconKey": "lightbulb",
    "iconName": "FaLightbulb",
    "color": "#F7941D",
    "keywords": [
      "孵化"
    ],
    "restricted": false
  },
  {
    "id": "deepsea",
    "iconKey": "water",
    "iconName": "FaWater",
    "color": "#12A89D",
    "keywords": [
      "深海",
      "幽域"
    ],
    "restricted": true
  }
] as const;

export const LINDO_DEFAULT_CATEGORY: { readonly iconName: LindoIconName; readonly color: string } = {"iconName":"FaCode","color":"#32C3C3"} as const;

export const LINDO_RESTRICTED_CATEGORY_KEYWORDS: readonly string[] = ["深海","幽域","虫洞"] as const;

export const LINDO_TAG_RULES: readonly LindoTagVisualRule[] = [
  {
    "id": "water",
    "iconName": "FaFaucet",
    "color": "#F7941D",
    "exact": [
      "纯水"
    ],
    "contains": [
      "水"
    ],
    "exactLower": []
  },
  {
    "id": "qa",
    "iconName": "FaCircleQuestion",
    "color": "#32C3C3",
    "exact": [
      "快问快答"
    ],
    "contains": [
      "问答",
      "求助"
    ],
    "exactLower": []
  },
  {
    "id": "ai",
    "iconName": "FaRobot",
    "color": "#A8C6FE",
    "exact": [
      "人工智能"
    ],
    "contains": [],
    "exactLower": [
      "ai",
      "chatgpt",
      "claude",
      "claudecode",
      "gemini",
      "openai",
      "deepseek",
      "codex",
      "cursor",
      "mcp",
      "antigravity"
    ]
  },
  {
    "id": "announce",
    "iconName": "FaBullhorn",
    "color": "#F1592A",
    "exact": [
      "公告"
    ],
    "contains": [
      "站务"
    ],
    "exactLower": []
  },
  {
    "id": "original",
    "iconName": "FaFeatherPointed",
    "color": "#3AB54A",
    "exact": [
      "原创"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "welfare",
    "iconName": "FaGift",
    "color": "#E45735",
    "exact": [
      "抽奖"
    ],
    "contains": [
      "福利",
      "公益",
      "羊毛"
    ],
    "exactLower": []
  },
  {
    "id": "featured",
    "iconName": "FaFire",
    "color": "#F59E0B",
    "exact": [
      "精华神帖"
    ],
    "contains": [
      "精华"
    ],
    "exactLower": []
  },
  {
    "id": "collection",
    "iconName": "FaLayerGroup",
    "color": "#12A89D",
    "exact": [
      "集中帖"
    ],
    "contains": [
      "合集"
    ],
    "exactLower": []
  },
  {
    "id": "treehole",
    "iconName": "FaTree",
    "color": "#16B176",
    "exact": [
      "树洞",
      "情感",
      "病友"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "cloud",
    "iconName": "FaCloud",
    "color": "#38BDF8",
    "exact": [],
    "contains": [
      "网盘",
      "夸克",
      "云盘"
    ],
    "exactLower": []
  },
  {
    "id": "dev",
    "iconName": "FaCode",
    "color": "#32C3C3",
    "exact": [
      "软件开发",
      "配置优化",
      "教程",
      "软件调试"
    ],
    "contains": [
      "开源"
    ],
    "exactLower": [
      "linux"
    ]
  },
  {
    "id": "security",
    "iconName": "FaShieldHalved",
    "color": "#10B981",
    "exact": [
      "网络安全"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "infra",
    "iconName": "FaServer",
    "color": "#60A5FA",
    "exact": [],
    "contains": [
      "服务"
    ],
    "exactLower": [
      "vps",
      "nas",
      "pt",
      "docker"
    ]
  },
  {
    "id": "media",
    "iconName": "FaFilm",
    "color": "#BB8FCE",
    "exact": [
      "影视",
      "电影",
      "动漫"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "gaming",
    "iconName": "FaGamepad",
    "color": "#F472B6",
    "exact": [
      "游戏"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "books",
    "iconName": "FaBook",
    "color": "#E0D900",
    "exact": [
      "读书",
      "书籍"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "career",
    "iconName": "FaBriefcase",
    "color": "#A8C6FE",
    "exact": [
      "职场",
      "求职"
    ],
    "contains": [],
    "exactLower": []
  },
  {
    "id": "finance",
    "iconName": "FaCoins",
    "color": "#FADB14",
    "exact": [
      "金融经济"
    ],
    "contains": [],
    "exactLower": [
      "aff"
    ]
  }
] as const;

export const LINDO_DEFAULT_TAG_ICON: LindoIconName = "FaTag";

export const LINDO_SITE_IDENTITY = {
  "squareAvatarUsers": [
    "neo"
  ],
  "blueGlowUsers": [
    "neo",
    "kevin",
    "delph1s",
    "king-huiwen-of-qin",
    "nulluser",
    "dos.do",
    "musifei",
    "smnet",
    "syokatu"
  ],
  "goldGlowGroups": [
    "g-merchant",
    "g-merchant2"
  ],
  "glowColors": {
    "blue": "#00AEFF",
    "gold": "#F5BF03"
  },
  "holographicTitles": [
    "种子用户",
    "破界者",
    "premium"
  ],
  "holographicGradientDark": [
    "#E879F9",
    "#38BDF8",
    "#FACC15",
    "#E879F9"
  ],
  "holographicGradientLight": [
    "#C026D3",
    "#0284C7",
    "#D97706",
    "#C026D3"
  ],
  "badgeTiers": {
    "gold": {
      "id": 1,
      "color": "#E7C300",
      "label": "金徽章"
    },
    "silver": {
      "id": 2,
      "color": "#C0C0C0",
      "label": "银徽章"
    },
    "bronze": {
      "id": 3,
      "color": "#CD7F32",
      "label": "铜徽章"
    }
  }
} as const;

export const LINDO_BOOST_CONFIG = {
  "maxVisibleLength": 16,
  "maxEmojiCount": 5,
  "quickEmojis": [
    "🚀",
    "🎉",
    "👍",
    "❤️",
    "🔥",
    "👏",
    "😂",
    "🤣",
    "😮",
    "🤗",
    "🫠",
    "🫡",
    "✨",
    "💯",
    "🙏",
    "💡"
  ],
  "quickPhrases": [
    "✋ 俺也一样",
    "🚀 前排支持",
    "🎉 感谢分享",
    "🔥 太强了",
    "❤️ 学到了",
    "🫡 瑞思拜"
  ]
} as const;

const SQUARE_USERS = new Set<string>(LINDO_SITE_IDENTITY.squareAvatarUsers);
const BLUE_GLOW_USERS = new Set<string>(LINDO_SITE_IDENTITY.blueGlowUsers);
const GOLD_GLOW_GROUPS = new Set<string>(LINDO_SITE_IDENTITY.goldGlowGroups);
const HOLO_TITLES = new Set<string>(LINDO_SITE_IDENTITY.holographicTitles.map((t) => t.toLowerCase()));

const CUSTOM_CATEGORY_RULES: LindoCategoryVisualRule[] = [];
const CUSTOM_TAG_RULES: LindoTagVisualRule[] = [];

/** Register additional community category visual rules at runtime (checked ahead of built-ins). */
export function registerLindoCategoryRules(rules: readonly LindoCategoryVisualRule[]): void {
  for (const r of rules) {
    const idx = CUSTOM_CATEGORY_RULES.findIndex((x) => x.id === r.id);
    if (idx >= 0) CUSTOM_CATEGORY_RULES[idx] = r;
    else CUSTOM_CATEGORY_RULES.unshift(r);
  }
}

/** Register additional community tag visual rules at runtime (checked ahead of built-ins). */
export function registerLindoTagRules(rules: readonly LindoTagVisualRule[]): void {
  for (const r of rules) {
    const idx = CUSTOM_TAG_RULES.findIndex((x) => x.id === r.id);
    if (idx >= 0) CUSTOM_TAG_RULES[idx] = r;
    else CUSTOM_TAG_RULES.unshift(r);
  }
}

/** Clears all runtime-registered custom category and tag rules (matches mobile clearCustomRules). */
export function resetLindoCustomRules(): void {
  CUSTOM_CATEGORY_RULES.length = 0;
  CUSTOM_TAG_RULES.length = 0;
}

export function resolveLindoCategoryVisual(
  categoryName?: string | null,
  fallbackColor?: string | null,
  iconNameOverride?: string | null,
  restrictedOverride?: boolean | null
): LindoCategoryVisual {
  const raw = (categoryName || "").trim();
  const displayLabel = raw.replace(/,\s*/g, " · ").trim();
  const base = raw.split(",")[0].trim();
  const iconKey = (iconNameOverride || "").trim().toLowerCase();

  const allRules = CUSTOM_CATEGORY_RULES.length > 0
    ? [...CUSTOM_CATEGORY_RULES, ...LINDO_CATEGORY_RULES]
    : LINDO_CATEGORY_RULES;

  const matched = allRules.find(
    (rule) =>
      (iconKey !== "" && rule.iconKey === iconKey) ||
      rule.keywords.some((kw) => base.includes(kw))
  );

  const restricted =
    restrictedOverride ??
    (Boolean(matched?.restricted) ||
      /lv\s*[123]/i.test(raw) ||
      LINDO_RESTRICTED_CATEGORY_KEYWORDS.some((kw) => base.includes(kw)));

  return {
    iconName: matched ? matched.iconName : LINDO_DEFAULT_CATEGORY.iconName,
    color: matched ? matched.color : fallbackColor || LINDO_DEFAULT_CATEGORY.color,
    restricted,
    displayLabel,
  };
}

export function resolveLindoTagVisual(tagName: string): LindoTagVisual | null {
  const clean = tagName.trim().replace(/^#+/, "").trim();
  if (!clean) return null;
  const lower = clean.toLowerCase();

  const allRules = CUSTOM_TAG_RULES.length > 0
    ? [...CUSTOM_TAG_RULES, ...LINDO_TAG_RULES]
    : LINDO_TAG_RULES;

  for (const rule of allRules) {
    if (
      rule.exact.includes(clean) ||
      rule.exactLower.includes(lower) ||
      rule.contains.some((kw) => clean.includes(kw))
    ) {
      return { iconName: rule.iconName, color: rule.color };
    }
  }
  return null;
}

export function isLindoSquareAvatarUser(username?: string | null): boolean {
  const clean = (username || "").trim().replace(/^@/, "").toLowerCase();
  return clean.length > 0 && SQUARE_USERS.has(clean);
}

export function resolveLindoAvatarGlow(
  username?: string | null,
  primaryGroupName?: string | null
): "none" | "blue" | "gold" {
  const clean = (username || "").trim().replace(/^@/, "").toLowerCase();
  if (clean && BLUE_GLOW_USERS.has(clean)) return "blue";
  const grp = (primaryGroupName || "").trim().toLowerCase();
  if (grp && GOLD_GLOW_GROUPS.has(grp)) return "gold";
  return "none";
}

export function isLindoHolographicTitle(title?: string | null): boolean {
  const clean = (title || "").trim().toLowerCase();
  return clean.length > 0 && HOLO_TITLES.has(clean);
}

export function resolveLindoBadgeTier(tier?: number | LindoBadgeTierKey): {
  readonly id: number;
  readonly color: string;
  readonly label: string;
} {
  if (tier === 1 || tier === "gold") return LINDO_SITE_IDENTITY.badgeTiers.gold;
  if (tier === 2 || tier === "silver") return LINDO_SITE_IDENTITY.badgeTiers.silver;
  return LINDO_SITE_IDENTITY.badgeTiers.bronze;
}

const BOOST_SHORTCODE_RE = /:[a-z0-9_+-]+(?::t[2-6])?:/gi;
const BOOST_EMOJI_RE = /\p{Extended_Pictographic}/u;

export interface LindoBoostStats {
  readonly visibleLength: number;
  readonly emojiCount: number;
  readonly maxVisibleLength: number;
  readonly maxEmojiCount: number;
  readonly canAddEmoji: boolean;
  readonly exceedsLength: boolean;
  readonly exceedsEmojiLimit: boolean;
  readonly canSubmit: boolean;
}

export function computeLindoBoostStats(raw: string): LindoBoostStats {
  const { maxVisibleLength, maxEmojiCount } = LINDO_BOOST_CONFIG;
  const trimmed = raw.trim();
  if (!trimmed) {
    return {
      visibleLength: 0,
      emojiCount: 0,
      maxVisibleLength,
      maxEmojiCount,
      canAddEmoji: true,
      exceedsLength: false,
      exceedsEmojiLimit: false,
      canSubmit: false,
    };
  }
  let shortcodeCount = 0;
  const replaced = trimmed.replace(BOOST_SHORTCODE_RE, () => {
    shortcodeCount++;
    return "\uFFFC";
  });
  const segments =
    typeof Intl !== "undefined" && "Segmenter" in Intl
      ? Array.from(new Intl.Segmenter("zh", { granularity: "grapheme" }).segment(replaced)).map((s) => s.segment)
      : Array.from(replaced);

  let unicodeEmojiCount = 0;
  for (const seg of segments) {
    if (seg !== "\uFFFC" && BOOST_EMOJI_RE.test(seg)) {
      unicodeEmojiCount++;
    }
  }
  const visibleLength = segments.length;
  const emojiCount = shortcodeCount + unicodeEmojiCount;
  const exceedsLength = visibleLength > maxVisibleLength;
  const exceedsEmojiLimit = emojiCount > maxEmojiCount;
  return {
    visibleLength,
    emojiCount,
    maxVisibleLength,
    maxEmojiCount,
    canAddEmoji: emojiCount < maxEmojiCount,
    exceedsLength,
    exceedsEmojiLimit,
    canSubmit: visibleLength > 0 && !exceedsLength && !exceedsEmojiLimit,
  };
}
