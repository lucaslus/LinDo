// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/community.tokens.json and run `npm run tokens:build`.

export interface LindoCategoryVisualRule {
  readonly id: string;
  readonly iconKey: string;
  readonly iconName: string;
  readonly color: string;
  readonly keywords: string[];
  readonly restricted: boolean;
}

export interface LindoTagVisualRule {
  readonly id: string;
  readonly iconName: string;
  readonly color: string;
  readonly exact: string[];
  readonly contains: string[];
  readonly exactLower: string[];
}

export const LINDO_DEFAULT_CATEGORY_ICON_NAME: string = "FaCode";
export const LINDO_DEFAULT_CATEGORY_COLOR: string = "#32C3C3";
export const LINDO_DEFAULT_TAG_ICON_NAME: string = "FaTag";
export const LINDO_RESTRICTED_CATEGORY_KEYWORDS: string[] = ["深海","幽域","虫洞"];

export const LINDO_CATEGORY_RULES: LindoCategoryVisualRule[] = [
  { id: "dev", iconKey: "code", iconName: "FaCode", color: "#32C3C3", keywords: ["开发"], restricted: false },
  { id: "daily", iconKey: "droplet", iconName: "FaDroplet", color: "#3AB54A", keywords: ["搞七","日常"], restricted: false },
  { id: "welfare", iconKey: "piggy-bank", iconName: "FaPiggyBank", color: "#E45735", keywords: ["福利","羊毛"], restricted: false },
  { id: "resources", iconKey: "square-share-nodes", iconName: "FaShareNodes", color: "#12A89D", keywords: ["资源荟萃"], restricted: false },
  { id: "drive", iconKey: "hard-drive", iconName: "FaHardDrive", color: "#16B176", keywords: ["网盘"], restricted: false },
  { id: "docs", iconKey: "book", iconName: "FaBook", color: "#9CB6C4", keywords: ["文档"], restricted: false },
  { id: "jobs", iconKey: "briefcase", iconName: "FaBriefcase", color: "#A8C6FE", keywords: ["非我","招聘"], restricted: false },
  { id: "reading", iconKey: "book-open-reader", iconName: "FaBookOpenReader", color: "#E0D900", keywords: ["读书"], restricted: false },
  { id: "news", iconKey: "newspaper", iconName: "FaNewspaper", color: "#BB8FCE", keywords: ["快讯","前沿"], restricted: false },
  { id: "memory", iconKey: "rss", iconName: "FaRss", color: "#F7941D", keywords: ["记忆"], restricted: false },
  { id: "domestic", iconKey: "seedling", iconName: "FaSeedling", color: "#D12C25", keywords: ["国产"], restricted: false },
  { id: "wormhole", iconKey: "hurricane", iconName: "FaHurricane", color: "#FF00F7", keywords: ["虫洞","广场"], restricted: true },
  { id: "feedback", iconKey: "comments", iconName: "FaComments", color: "#808281", keywords: ["运营","反馈"], restricted: false },
  { id: "announce", iconKey: "bullhorn", iconName: "FaBullhorn", color: "#F1592A", keywords: ["公告"], restricted: false },
  { id: "bounty", iconKey: "award", iconName: "FaAward", color: "#C4B512", keywords: ["悬赏"], restricted: false },
  { id: "events", iconKey: "users", iconName: "FaUsers", color: "#38571A", keywords: ["活动"], restricted: false },
  { id: "templates", iconKey: "clone", iconName: "FaClone", color: "#04A407", keywords: ["模板"], restricted: false },
  { id: "market", iconKey: "store", iconName: "FaStore", color: "#ED207B", keywords: ["跳蚤","市场"], restricted: false },
  { id: "sail", iconKey: "rocket", iconName: "FaRocket", color: "#F7941D", keywords: ["扬帆","起航"], restricted: false },
  { id: "points", iconKey: "coins", iconName: "FaCoins", color: "#E0D900", keywords: ["积分","乐园"], restricted: false },
  { id: "incubate", iconKey: "lightbulb", iconName: "FaLightbulb", color: "#F7941D", keywords: ["孵化"], restricted: false },
  { id: "deepsea", iconKey: "water", iconName: "FaWater", color: "#12A89D", keywords: ["深海","幽域"], restricted: true },
];

export const LINDO_TAG_RULES: LindoTagVisualRule[] = [
  { id: "water", iconName: "FaFaucet", color: "#F7941D", exact: ["纯水"], contains: ["水"], exactLower: [] },
  { id: "qa", iconName: "FaCircleQuestion", color: "#32C3C3", exact: ["快问快答"], contains: ["问答","求助"], exactLower: [] },
  { id: "ai", iconName: "FaRobot", color: "#A8C6FE", exact: ["人工智能"], contains: [], exactLower: ["ai","chatgpt","claude","claudecode","gemini","openai","deepseek","codex","cursor","mcp","antigravity"] },
  { id: "announce", iconName: "FaBullhorn", color: "#F1592A", exact: ["公告"], contains: ["站务"], exactLower: [] },
  { id: "original", iconName: "FaFeatherPointed", color: "#3AB54A", exact: ["原创"], contains: [], exactLower: [] },
  { id: "welfare", iconName: "FaGift", color: "#E45735", exact: ["抽奖"], contains: ["福利","公益","羊毛"], exactLower: [] },
  { id: "featured", iconName: "FaFire", color: "#F59E0B", exact: ["精华神帖"], contains: ["精华"], exactLower: [] },
  { id: "collection", iconName: "FaLayerGroup", color: "#12A89D", exact: ["集中帖"], contains: ["合集"], exactLower: [] },
  { id: "treehole", iconName: "FaTree", color: "#16B176", exact: ["树洞","情感","病友"], contains: [], exactLower: [] },
  { id: "cloud", iconName: "FaCloud", color: "#38BDF8", exact: [], contains: ["网盘","夸克","云盘"], exactLower: [] },
  { id: "dev", iconName: "FaCode", color: "#32C3C3", exact: ["软件开发","配置优化","教程","软件调试"], contains: ["开源"], exactLower: ["linux"] },
  { id: "security", iconName: "FaShieldHalved", color: "#10B981", exact: ["网络安全"], contains: [], exactLower: [] },
  { id: "infra", iconName: "FaServer", color: "#60A5FA", exact: [], contains: ["服务"], exactLower: ["vps","nas","pt","docker"] },
  { id: "media", iconName: "FaFilm", color: "#BB8FCE", exact: ["影视","电影","动漫"], contains: [], exactLower: [] },
  { id: "gaming", iconName: "FaGamepad", color: "#F472B6", exact: ["游戏"], contains: [], exactLower: [] },
  { id: "books", iconName: "FaBook", color: "#E0D900", exact: ["读书","书籍"], contains: [], exactLower: [] },
  { id: "career", iconName: "FaBriefcase", color: "#A8C6FE", exact: ["职场","求职"], contains: [], exactLower: [] },
  { id: "finance", iconName: "FaCoins", color: "#FADB14", exact: ["金融经济"], contains: [], exactLower: ["aff"] },
];

export const LINDO_SQUARE_AVATAR_USERS: string[] = ["neo"];
export const LINDO_BLUE_GLOW_USERS: string[] = ["neo","kevin","delph1s","king-huiwen-of-qin","nulluser","dos.do","musifei","smnet","syokatu"];
export const LINDO_GOLD_GLOW_GROUPS: string[] = ["g-merchant","g-merchant2"];
export const LINDO_BLUE_GLOW_COLOR: string = "#00AEFF";
export const LINDO_GOLD_GLOW_COLOR: string = "#F5BF03";
export const LINDO_HOLOGRAPHIC_TITLES: string[] = ["种子用户","破界者","premium"];
export const LINDO_HOLOGRAPHIC_GRADIENT_DARK: string[] = ["#E879F9", "#38BDF8", "#FACC15", "#E879F9"];
export const LINDO_HOLOGRAPHIC_GRADIENT_LIGHT: string[] = ["#C026D3", "#0284C7", "#D97706", "#C026D3"];
export const LINDO_BADGE_GOLD_COLOR: string = "#E7C300";
export const LINDO_BADGE_SILVER_COLOR: string = "#C0C0C0";
export const LINDO_BADGE_BRONZE_COLOR: string = "#CD7F32";
export const LINDO_BOOST_MAX_LENGTH: number = 16;
export const LINDO_BOOST_MAX_EMOJIS: number = 5;
export const LINDO_BOOST_QUICK_EMOJIS: string[] = ["🚀","🎉","👍","❤️","🔥","👏","😂","🤣","😮","🤗","🫠","🫡","✨","💯","🙏","💡"];
export const LINDO_BOOST_QUICK_PHRASES: string[] = ["✋ 俺也一样","🚀 前排支持","🎉 感谢分享","🔥 太强了","❤️ 学到了","🫡 瑞思拜"];
