// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/community.tokens.json and run `npm run tokens:build`.
import SwiftUI

public struct LindoCategoryVisualRule: Sendable, Hashable {
    public let id: String
    public let iconKey: String
    public let iconName: String
    public let color: Color
    public let keywords: [String]
    public let restricted: Bool

    public init(id: String, iconKey: String, iconName: String, color: Color, keywords: [String], restricted: Bool) {
        self.id = id
        self.iconKey = iconKey
        self.iconName = iconName
        self.color = color
        self.keywords = keywords
        self.restricted = restricted
    }
}

public struct LindoTagVisualRule: Sendable, Hashable {
    public let id: String
    public let iconName: String
    public let color: Color
    public let exact: [String]
    public let contains: [String]
    public let exactLower: [String]

    public init(id: String, iconName: String, color: Color, exact: [String], contains: [String], exactLower: [String]) {
        self.id = id
        self.iconName = iconName
        self.color = color
        self.exact = exact
        self.contains = contains
        self.exactLower = exactLower
    }
}

public enum LindoCommunityTokens {
    public static let defaultCategoryIconName = "FaCode"
    public static let defaultCategoryColor = Color(lindoHex: 0x32C3C3)
    public static let defaultTagIconName = "FaTag"
    public static let restrictedCategoryKeywords = ["深海", "幽域", "虫洞"]

    public static let squareAvatarUsers: Set<String> = ["neo"]
    public static let blueGlowUsers: Set<String> = ["neo", "kevin", "delph1s", "king-huiwen-of-qin", "nulluser", "dos.do", "musifei", "smnet", "syokatu"]
    public static let goldGlowGroups: Set<String> = ["g-merchant", "g-merchant2"]
    public static let blueGlowColor = Color(lindoHex: 0x00AEFF)
    public static let goldGlowColor = Color(lindoHex: 0xF5BF03)

    public static let holographicTitles: Set<String> = ["种子用户", "破界者", "premium"]
    public static let holographicGradientDark: [Color] = [Color(lindoHex: 0xE879F9), Color(lindoHex: 0x38BDF8), Color(lindoHex: 0xFACC15), Color(lindoHex: 0xE879F9)]
    public static let holographicGradientLight: [Color] = [Color(lindoHex: 0xC026D3), Color(lindoHex: 0x0284C7), Color(lindoHex: 0xD97706), Color(lindoHex: 0xC026D3)]

    public static let badgeGoldColor = Color(lindoHex: 0xE7C300)
    public static let badgeSilverColor = Color(lindoHex: 0xC0C0C0)
    public static let badgeBronzeColor = Color(lindoHex: 0xCD7F32)

    public static let boostMaxVisibleLength = 16
    public static let boostMaxEmojiCount = 5
    public static let boostQuickEmojis = ["🚀", "🎉", "👍", "❤️", "🔥", "👏", "😂", "🤣", "😮", "🤗", "🫠", "🫡", "✨", "💯", "🙏", "💡"]
    public static let boostQuickPhrases = ["✋ 俺也一样", "🚀 前排支持", "🎉 感谢分享", "🔥 太强了", "❤️ 学到了", "🫡 瑞思拜"]

    public static let categories: [LindoCategoryVisualRule] = [
        LindoCategoryVisualRule(id: "dev", iconKey: "code", iconName: "FaCode", color: Color(lindoHex: 0x32C3C3), keywords: ["开发"], restricted: false),
        LindoCategoryVisualRule(id: "daily", iconKey: "droplet", iconName: "FaDroplet", color: Color(lindoHex: 0x3AB54A), keywords: ["搞七", "日常"], restricted: false),
        LindoCategoryVisualRule(id: "welfare", iconKey: "piggy-bank", iconName: "FaPiggyBank", color: Color(lindoHex: 0xE45735), keywords: ["福利", "羊毛"], restricted: false),
        LindoCategoryVisualRule(id: "resources", iconKey: "square-share-nodes", iconName: "FaShareNodes", color: Color(lindoHex: 0x12A89D), keywords: ["资源荟萃"], restricted: false),
        LindoCategoryVisualRule(id: "drive", iconKey: "hard-drive", iconName: "FaHardDrive", color: Color(lindoHex: 0x16B176), keywords: ["网盘"], restricted: false),
        LindoCategoryVisualRule(id: "docs", iconKey: "book", iconName: "FaBook", color: Color(lindoHex: 0x9CB6C4), keywords: ["文档"], restricted: false),
        LindoCategoryVisualRule(id: "jobs", iconKey: "briefcase", iconName: "FaBriefcase", color: Color(lindoHex: 0xA8C6FE), keywords: ["非我", "招聘"], restricted: false),
        LindoCategoryVisualRule(id: "reading", iconKey: "book-open-reader", iconName: "FaBookOpenReader", color: Color(lindoHex: 0xE0D900), keywords: ["读书"], restricted: false),
        LindoCategoryVisualRule(id: "news", iconKey: "newspaper", iconName: "FaNewspaper", color: Color(lindoHex: 0xBB8FCE), keywords: ["快讯", "前沿"], restricted: false),
        LindoCategoryVisualRule(id: "memory", iconKey: "rss", iconName: "FaRss", color: Color(lindoHex: 0xF7941D), keywords: ["记忆"], restricted: false),
        LindoCategoryVisualRule(id: "domestic", iconKey: "seedling", iconName: "FaSeedling", color: Color(lindoHex: 0xD12C25), keywords: ["国产"], restricted: false),
        LindoCategoryVisualRule(id: "wormhole", iconKey: "hurricane", iconName: "FaHurricane", color: Color(lindoHex: 0xFF00F7), keywords: ["虫洞", "广场"], restricted: true),
        LindoCategoryVisualRule(id: "feedback", iconKey: "comments", iconName: "FaComments", color: Color(lindoHex: 0x808281), keywords: ["运营", "反馈"], restricted: false),
        LindoCategoryVisualRule(id: "announce", iconKey: "bullhorn", iconName: "FaBullhorn", color: Color(lindoHex: 0xF1592A), keywords: ["公告"], restricted: false),
        LindoCategoryVisualRule(id: "bounty", iconKey: "award", iconName: "FaAward", color: Color(lindoHex: 0xC4B512), keywords: ["悬赏"], restricted: false),
        LindoCategoryVisualRule(id: "events", iconKey: "users", iconName: "FaUsers", color: Color(lindoHex: 0x38571A), keywords: ["活动"], restricted: false),
        LindoCategoryVisualRule(id: "templates", iconKey: "clone", iconName: "FaClone", color: Color(lindoHex: 0x04A407), keywords: ["模板"], restricted: false),
        LindoCategoryVisualRule(id: "market", iconKey: "store", iconName: "FaStore", color: Color(lindoHex: 0xED207B), keywords: ["跳蚤", "市场"], restricted: false),
        LindoCategoryVisualRule(id: "sail", iconKey: "rocket", iconName: "FaRocket", color: Color(lindoHex: 0xF7941D), keywords: ["扬帆", "起航"], restricted: false),
        LindoCategoryVisualRule(id: "points", iconKey: "coins", iconName: "FaCoins", color: Color(lindoHex: 0xE0D900), keywords: ["积分", "乐园"], restricted: false),
        LindoCategoryVisualRule(id: "incubate", iconKey: "lightbulb", iconName: "FaLightbulb", color: Color(lindoHex: 0xF7941D), keywords: ["孵化"], restricted: false),
        LindoCategoryVisualRule(id: "deepsea", iconKey: "water", iconName: "FaWater", color: Color(lindoHex: 0x12A89D), keywords: ["深海", "幽域"], restricted: true),
    ]

    public static let tags: [LindoTagVisualRule] = [
        LindoTagVisualRule(id: "water", iconName: "FaFaucet", color: Color(lindoHex: 0xF7941D), exact: ["纯水"], contains: ["水"], exactLower: []),
        LindoTagVisualRule(id: "qa", iconName: "FaCircleQuestion", color: Color(lindoHex: 0x32C3C3), exact: ["快问快答"], contains: ["问答", "求助"], exactLower: []),
        LindoTagVisualRule(id: "ai", iconName: "FaRobot", color: Color(lindoHex: 0xA8C6FE), exact: ["人工智能"], contains: [], exactLower: ["ai", "chatgpt", "claude", "claudecode", "gemini", "openai", "deepseek", "codex", "cursor", "mcp", "antigravity"]),
        LindoTagVisualRule(id: "announce", iconName: "FaBullhorn", color: Color(lindoHex: 0xF1592A), exact: ["公告"], contains: ["站务"], exactLower: []),
        LindoTagVisualRule(id: "original", iconName: "FaFeatherPointed", color: Color(lindoHex: 0x3AB54A), exact: ["原创"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "welfare", iconName: "FaGift", color: Color(lindoHex: 0xE45735), exact: ["抽奖"], contains: ["福利", "公益", "羊毛"], exactLower: []),
        LindoTagVisualRule(id: "featured", iconName: "FaFire", color: Color(lindoHex: 0xF59E0B), exact: ["精华神帖"], contains: ["精华"], exactLower: []),
        LindoTagVisualRule(id: "collection", iconName: "FaLayerGroup", color: Color(lindoHex: 0x12A89D), exact: ["集中帖"], contains: ["合集"], exactLower: []),
        LindoTagVisualRule(id: "treehole", iconName: "FaTree", color: Color(lindoHex: 0x16B176), exact: ["树洞", "情感", "病友"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "cloud", iconName: "FaCloud", color: Color(lindoHex: 0x38BDF8), exact: [], contains: ["网盘", "夸克", "云盘"], exactLower: []),
        LindoTagVisualRule(id: "dev", iconName: "FaCode", color: Color(lindoHex: 0x32C3C3), exact: ["软件开发", "配置优化", "教程", "软件调试"], contains: ["开源"], exactLower: ["linux"]),
        LindoTagVisualRule(id: "security", iconName: "FaShieldHalved", color: Color(lindoHex: 0x10B981), exact: ["网络安全"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "infra", iconName: "FaServer", color: Color(lindoHex: 0x60A5FA), exact: [], contains: ["服务"], exactLower: ["vps", "nas", "pt", "docker"]),
        LindoTagVisualRule(id: "media", iconName: "FaFilm", color: Color(lindoHex: 0xBB8FCE), exact: ["影视", "电影", "动漫"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "gaming", iconName: "FaGamepad", color: Color(lindoHex: 0xF472B6), exact: ["游戏"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "books", iconName: "FaBook", color: Color(lindoHex: 0xE0D900), exact: ["读书", "书籍"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "career", iconName: "FaBriefcase", color: Color(lindoHex: 0xA8C6FE), exact: ["职场", "求职"], contains: [], exactLower: []),
        LindoTagVisualRule(id: "finance", iconName: "FaCoins", color: Color(lindoHex: 0xFADB14), exact: ["金融经济"], contains: [], exactLower: ["aff"]),
    ]
}
