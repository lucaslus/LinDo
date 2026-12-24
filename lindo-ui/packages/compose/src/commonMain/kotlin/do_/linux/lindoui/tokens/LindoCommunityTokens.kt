// GENERATED FILE — DO NOT EDIT DIRECTLY. Edit lindo-ui/tokens/community.tokens.json and run `npm run tokens:build`.
package do_.linux.lindoui.tokens

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color

@Immutable
data class LindoCategoryVisualRule(
    val id: String,
    val iconKey: String,
    val iconName: String,
    val color: Color,
    val keywords: List<String>,
    val restricted: Boolean,
)

@Immutable
data class LindoTagVisualRule(
    val id: String,
    val iconName: String,
    val color: Color,
    val exact: Set<String>,
    val contains: List<String>,
    val exactLower: Set<String>,
)

object LindoCommunityTokens {
    val defaultCategoryIconName: String = "FaCode"
    val defaultCategoryColor: Color = Color(0xFF32C3C3)
    val defaultTagIconName: String = "FaTag"
    val restrictedCategoryKeywords: List<String> = listOf("深海", "幽域", "虫洞")

    val squareAvatarUsers: Set<String> = setOf("neo")
    val blueGlowUsers: Set<String> = setOf("neo", "kevin", "delph1s", "king-huiwen-of-qin", "nulluser", "dos.do", "musifei", "smnet", "syokatu")
    val goldGlowGroups: Set<String> = setOf("g-merchant", "g-merchant2")
    val blueGlowColor: Color = Color(0xFF00AEFF)
    val goldGlowColor: Color = Color(0xFFF5BF03)

    val holographicTitles: Set<String> = setOf("种子用户", "破界者", "premium")
    val holographicGradientDark: List<Color> = listOf(Color(0xFFE879F9), Color(0xFF38BDF8), Color(0xFFFACC15), Color(0xFFE879F9))
    val holographicGradientLight: List<Color> = listOf(Color(0xFFC026D3), Color(0xFF0284C7), Color(0xFFD97706), Color(0xFFC026D3))

    val badgeGoldColor: Color = Color(0xFFE7C300)
    val badgeSilverColor: Color = Color(0xFFC0C0C0)
    val badgeBronzeColor: Color = Color(0xFFCD7F32)

    const val boostMaxVisibleLength: Int = 16
    const val boostMaxEmojiCount: Int = 5
    val boostQuickEmojis: List<String> = listOf("🚀", "🎉", "👍", "❤️", "🔥", "👏", "😂", "🤣", "😮", "🤗", "🫠", "🫡", "✨", "💯", "🙏", "💡")
    val boostQuickPhrases: List<String> = listOf("✋ 俺也一样", "🚀 前排支持", "🎉 感谢分享", "🔥 太强了", "❤️ 学到了", "🫡 瑞思拜")

    val categories: List<LindoCategoryVisualRule> = listOf(
        LindoCategoryVisualRule("dev", "code", "FaCode", Color(0xFF32C3C3), listOf("开发"), false),
        LindoCategoryVisualRule("daily", "droplet", "FaDroplet", Color(0xFF3AB54A), listOf("搞七", "日常"), false),
        LindoCategoryVisualRule("welfare", "piggy-bank", "FaPiggyBank", Color(0xFFE45735), listOf("福利", "羊毛"), false),
        LindoCategoryVisualRule("resources", "square-share-nodes", "FaShareNodes", Color(0xFF12A89D), listOf("资源荟萃"), false),
        LindoCategoryVisualRule("drive", "hard-drive", "FaHardDrive", Color(0xFF16B176), listOf("网盘"), false),
        LindoCategoryVisualRule("docs", "book", "FaBook", Color(0xFF9CB6C4), listOf("文档"), false),
        LindoCategoryVisualRule("jobs", "briefcase", "FaBriefcase", Color(0xFFA8C6FE), listOf("非我", "招聘"), false),
        LindoCategoryVisualRule("reading", "book-open-reader", "FaBookOpenReader", Color(0xFFE0D900), listOf("读书"), false),
        LindoCategoryVisualRule("news", "newspaper", "FaNewspaper", Color(0xFFBB8FCE), listOf("快讯", "前沿"), false),
        LindoCategoryVisualRule("memory", "rss", "FaRss", Color(0xFFF7941D), listOf("记忆"), false),
        LindoCategoryVisualRule("domestic", "seedling", "FaSeedling", Color(0xFFD12C25), listOf("国产"), false),
        LindoCategoryVisualRule("wormhole", "hurricane", "FaHurricane", Color(0xFFFF00F7), listOf("虫洞", "广场"), true),
        LindoCategoryVisualRule("feedback", "comments", "FaComments", Color(0xFF808281), listOf("运营", "反馈"), false),
        LindoCategoryVisualRule("announce", "bullhorn", "FaBullhorn", Color(0xFFF1592A), listOf("公告"), false),
        LindoCategoryVisualRule("bounty", "award", "FaAward", Color(0xFFC4B512), listOf("悬赏"), false),
        LindoCategoryVisualRule("events", "users", "FaUsers", Color(0xFF38571A), listOf("活动"), false),
        LindoCategoryVisualRule("templates", "clone", "FaClone", Color(0xFF04A407), listOf("模板"), false),
        LindoCategoryVisualRule("market", "store", "FaStore", Color(0xFFED207B), listOf("跳蚤", "市场"), false),
        LindoCategoryVisualRule("sail", "rocket", "FaRocket", Color(0xFFF7941D), listOf("扬帆", "起航"), false),
        LindoCategoryVisualRule("points", "coins", "FaCoins", Color(0xFFE0D900), listOf("积分", "乐园"), false),
        LindoCategoryVisualRule("incubate", "lightbulb", "FaLightbulb", Color(0xFFF7941D), listOf("孵化"), false),
        LindoCategoryVisualRule("deepsea", "water", "FaWater", Color(0xFF12A89D), listOf("深海", "幽域"), true),
    )

    val tags: List<LindoTagVisualRule> = listOf(
        LindoTagVisualRule("water", "FaFaucet", Color(0xFFF7941D), setOf("纯水"), listOf("水"), setOf()),
        LindoTagVisualRule("qa", "FaCircleQuestion", Color(0xFF32C3C3), setOf("快问快答"), listOf("问答", "求助"), setOf()),
        LindoTagVisualRule("ai", "FaRobot", Color(0xFFA8C6FE), setOf("人工智能"), listOf(), setOf("ai", "chatgpt", "claude", "claudecode", "gemini", "openai", "deepseek", "codex", "cursor", "mcp", "antigravity")),
        LindoTagVisualRule("announce", "FaBullhorn", Color(0xFFF1592A), setOf("公告"), listOf("站务"), setOf()),
        LindoTagVisualRule("original", "FaFeatherPointed", Color(0xFF3AB54A), setOf("原创"), listOf(), setOf()),
        LindoTagVisualRule("welfare", "FaGift", Color(0xFFE45735), setOf("抽奖"), listOf("福利", "公益", "羊毛"), setOf()),
        LindoTagVisualRule("featured", "FaFire", Color(0xFFF59E0B), setOf("精华神帖"), listOf("精华"), setOf()),
        LindoTagVisualRule("collection", "FaLayerGroup", Color(0xFF12A89D), setOf("集中帖"), listOf("合集"), setOf()),
        LindoTagVisualRule("treehole", "FaTree", Color(0xFF16B176), setOf("树洞", "情感", "病友"), listOf(), setOf()),
        LindoTagVisualRule("cloud", "FaCloud", Color(0xFF38BDF8), setOf(), listOf("网盘", "夸克", "云盘"), setOf()),
        LindoTagVisualRule("dev", "FaCode", Color(0xFF32C3C3), setOf("软件开发", "配置优化", "教程", "软件调试"), listOf("开源"), setOf("linux")),
        LindoTagVisualRule("security", "FaShieldHalved", Color(0xFF10B981), setOf("网络安全"), listOf(), setOf()),
        LindoTagVisualRule("infra", "FaServer", Color(0xFF60A5FA), setOf(), listOf("服务"), setOf("vps", "nas", "pt", "docker")),
        LindoTagVisualRule("media", "FaFilm", Color(0xFFBB8FCE), setOf("影视", "电影", "动漫"), listOf(), setOf()),
        LindoTagVisualRule("gaming", "FaGamepad", Color(0xFFF472B6), setOf("游戏"), listOf(), setOf()),
        LindoTagVisualRule("books", "FaBook", Color(0xFFE0D900), setOf("读书", "书籍"), listOf(), setOf()),
        LindoTagVisualRule("career", "FaBriefcase", Color(0xFFA8C6FE), setOf("职场", "求职"), listOf(), setOf()),
        LindoTagVisualRule("finance", "FaCoins", Color(0xFFFADB14), setOf("金融经济"), listOf(), setOf("aff")),
    )
}
