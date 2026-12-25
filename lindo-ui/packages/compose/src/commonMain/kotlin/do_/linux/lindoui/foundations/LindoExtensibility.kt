package do_.linux.lindoui.foundations

import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import do_.linux.lindoui.tokens.LindoCategoryVisualRule
import do_.linux.lindoui.tokens.LindoCommunityTokens
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTagVisualRule
import do_.linux.lindoui.tokens.LindoThemePack
import do_.linux.lindoui.tokens.LindoThemePacks
import kotlin.math.min

enum class LindoAvatarGlow { NONE, BLUE, GOLD }
enum class LindoBadgeTier(val id: Int, val label: String) {
    GOLD(1, "金徽章"),
    SILVER(2, "银徽章"),
    BRONZE(3, "铜徽章");

    val color: Color
        get() = when (this) {
            GOLD -> LindoCommunityTokens.badgeGoldColor
            SILVER -> LindoCommunityTokens.badgeSilverColor
            BRONZE -> LindoCommunityTokens.badgeBronzeColor
        }

    companion object {
        fun fromId(id: Int?): LindoBadgeTier = when (id) {
            1 -> GOLD
            2 -> SILVER
            else -> BRONZE
        }
    }
}

@Immutable
data class LindoCategoryVisual(
    val iconName: String,
    val color: Color,
    val restricted: Boolean,
    val displayLabel: String,
)

@Immutable
data class LindoTagVisual(
    val iconName: String,
    val color: Color,
)

@Immutable
data class LindoBoostStats(
    val visibleLength: Int,
    val emojiCount: Int,
    val maxVisibleLength: Int = LindoCommunityTokens.boostMaxVisibleLength,
    val maxEmojiCount: Int = LindoCommunityTokens.boostMaxEmojiCount,
) {
    val canAddEmoji: Boolean get() = emojiCount < maxEmojiCount
    val exceedsLength: Boolean get() = visibleLength > maxVisibleLength
    val exceedsEmojiLimit: Boolean get() = emojiCount > maxEmojiCount
    val canSubmit: Boolean get() = visibleLength > 0 && !exceedsLength && !exceedsEmojiLimit
}

enum class LindoPageLoaderVariant { AUTO, BRAND, SPINNER }

enum class LindoPageLoaderStyle {
    AUTO,
    AMBER_COMET,
    INK_PULSE,
    HAIRLINE_ORBIT,
    EMBER_SNOW,
    LANTERN_GLOW,
}

fun parseLindoPageLoaderStyle(raw: String?): LindoPageLoaderStyle? =
    when (raw?.trim()?.lowercase()) {
        "amber-comet" -> LindoPageLoaderStyle.AMBER_COMET
        "ink-pulse" -> LindoPageLoaderStyle.INK_PULSE
        "hairline-orbit" -> LindoPageLoaderStyle.HAIRLINE_ORBIT
        "ember-snow" -> LindoPageLoaderStyle.EMBER_SNOW
        "lantern-glow" -> LindoPageLoaderStyle.LANTERN_GLOW
        else -> null
    }

@Immutable
data class LindoComponentDefaults(
    val avatarAutoSiteRules: Boolean = true,
    val topicRowCompact: Boolean = false,
    val topicRowShowAvatar: Boolean = true,
    val modalCloseOnScrim: Boolean = true,
    val modalCloseOnEscape: Boolean = true,
    val loadingAnimated: Boolean = true,
    val pageLoaderVariant: LindoPageLoaderVariant = LindoPageLoaderVariant.BRAND,
    val pageLoaderStyle: LindoPageLoaderStyle = LindoPageLoaderStyle.AMBER_COMET,
    val brandVariant: LindoBrandVariant = LindoBrandVariant.AUTO,
)

/** Runtime-extensible ThemePack registry (merges compiled SSOT packs + host app custom/seasonal packs). */
object LindoThemePackRegistry {
    private val lock = createLindoPlatformLock()
    private val runtime = LinkedHashMap<String, LindoThemePack>()

    fun register(pack: LindoThemePack) {
        lock.withLock { runtime[pack.id] = pack }
    }

    fun unregister(id: String) {
        lock.withLock { runtime.remove(id) }
    }

    fun find(id: String): LindoThemePack? = lock.withLock {
        runtime[id] ?: LindoThemePacks.findById(id)
    }

    fun all(): List<LindoThemePack> = lock.withLock {
        val map = LinkedHashMap<String, LindoThemePack>()
        LindoThemePacks.builtIn.forEach { map[it.id] = it }
        runtime.forEach { (k, v) -> map[k] = v }
        map.values.toList()
    }
}

/** Runtime-extensible custom icon registry supplementing the 157 canonical icons. */
object LindoIconRegistry {
    private val lock = createLindoPlatformLock()
    private val runtime = LinkedHashMap<String, ImageVector>()

    fun register(name: String, icon: ImageVector) {
        lock.withLock { runtime[name] = icon }
    }

    fun unregister(name: String) {
        lock.withLock { runtime.remove(name) }
    }

    fun find(name: String): ImageVector? = lock.withLock {
        runtime[name] ?: LindoIcons.byName(name)
    }
}

/** Runtime-extensible LINUX DO community category & tag visual rules. */
object LindoCommunityRegistry {
    private val categoriesLock = createLindoPlatformLock()
    private val tagsLock = createLindoPlatformLock()
    private val customCategories = ArrayList<LindoCategoryVisualRule>()
    private val customTags = ArrayList<LindoTagVisualRule>()
    private val restrictedRegex = Regex("lv\\s*[123]", RegexOption.IGNORE_CASE)
    private val restrictedKeywords: List<String> get() = LindoCommunityTokens.restrictedCategoryKeywords

    fun registerCategories(rules: List<LindoCategoryVisualRule>) {
        categoriesLock.withLock {
            for (r in rules) {
                customCategories.removeAll { it.id == r.id }
                customCategories.add(0, r)
            }
        }
    }

    fun registerTags(rules: List<LindoTagVisualRule>) {
        tagsLock.withLock {
            for (r in rules) {
                customTags.removeAll { it.id == r.id }
                customTags.add(0, r)
            }
        }
    }

    fun clearCustomRules() {
        categoriesLock.withLock { customCategories.clear() }
        tagsLock.withLock { customTags.clear() }
    }

    fun resolveCategoryVisual(
        categoryName: String,
        fallbackColor: Color? = null,
        iconKeyOverride: String? = null,
        restrictedOverride: Boolean? = null,
    ): LindoCategoryVisual {
        val raw = categoryName.trim()
        val displayLabel = raw.replace(Regex(",\\s*"), " · ").trim()
        val base = raw.substringBefore(',').trim()
        val key = iconKeyOverride?.trim()?.lowercase().orEmpty()
        val all = categoriesLock.withLock {
            if (customCategories.isEmpty()) LindoCommunityTokens.categories
            else customCategories + LindoCommunityTokens.categories
        }
        val matched = all.firstOrNull { rule ->
            (key.isNotEmpty() && rule.iconKey == key) || rule.keywords.any { kw -> base.contains(kw) }
        }
        val restricted = restrictedOverride
            ?: ((matched?.restricted == true) || restrictedRegex.containsMatchIn(raw) || restrictedKeywords.any { base.contains(it) })
        return LindoCategoryVisual(
            iconName = matched?.iconName ?: LindoCommunityTokens.defaultCategoryIconName,
            color = matched?.color ?: fallbackColor ?: LindoCommunityTokens.defaultCategoryColor,
            restricted = restricted,
            displayLabel = displayLabel,
        )
    }

    fun resolveTagVisual(tagName: String): LindoTagVisual? {
        val clean = tagName.trim().trimStart('#').trim()
        if (clean.isEmpty()) return null
        val lower = clean.lowercase()
        val all = tagsLock.withLock {
            if (customTags.isEmpty()) LindoCommunityTokens.tags
            else customTags + LindoCommunityTokens.tags
        }
        val matched = all.firstOrNull { rule ->
            clean in rule.exact || lower in rule.exactLower || rule.contains.any { clean.contains(it) }
        } ?: return null
        return LindoTagVisual(iconName = matched.iconName, color = matched.color)
    }
}

fun isLindoSquareAvatarUser(username: String?): Boolean {
    val clean = username?.trim()?.removePrefix("@")?.lowercase().orEmpty()
    return clean.isNotEmpty() && clean in LindoCommunityTokens.squareAvatarUsers
}

fun resolveLindoAvatarGlow(username: String?, primaryGroupName: String? = null): LindoAvatarGlow {
    val clean = username?.trim()?.removePrefix("@")?.lowercase().orEmpty()
    if (clean.isNotEmpty() && clean in LindoCommunityTokens.blueGlowUsers) return LindoAvatarGlow.BLUE
    val grp = primaryGroupName?.trim()?.lowercase().orEmpty()
    if (grp.isNotEmpty() && grp in LindoCommunityTokens.goldGlowGroups) return LindoAvatarGlow.GOLD
    return LindoAvatarGlow.NONE
}

fun isLindoHolographicTitle(title: String?): Boolean {
    val clean = title?.trim()?.lowercase().orEmpty()
    return clean.isNotEmpty() && clean in LindoCommunityTokens.holographicTitles
}

private val BOOST_SHORTCODE_REGEX = Regex(":[a-z0-9_+-]+(?::t[2-6])?:", RegexOption.IGNORE_CASE)

/** Pure KMP UTF-16 code point decoding (zero JVM-only `java.lang.Character` dependency in `commonMain`). */
private fun codePointAtKmp(text: String, index: Int): Int {
    val first = text[index]
    if (first.isHighSurrogate() && index + 1 < text.length) {
        val second = text[index + 1]
        if (second.isLowSurrogate()) {
            return ((first.code - 0xD800) shl 10) + (second.code - 0xDC00) + 0x10000
        }
    }
    return first.code
}

private fun codePointCharCountKmp(codePoint: Int): Int = if (codePoint > 0xFFFF) 2 else 1

/** Counts visible grapheme-like units & emojis for LINUX DO floor Boost validation (16 chars / 5 emojis). */
fun computeLindoBoostStats(raw: String): LindoBoostStats {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return LindoBoostStats(visibleLength = 0, emojiCount = 0)
    var shortcodes = 0
    val replaced = BOOST_SHORTCODE_REGEX.replace(trimmed) {
        shortcodes++
        "\uFFFC"
    }
    var visible = 0
    var unicodeEmojis = 0
    var i = 0
    while (i < replaced.length) {
        val cp = codePointAtKmp(replaced, i)
        val step = codePointCharCountKmp(cp)
        // Skip variation selectors & zero-width joiners as part of previous grapheme cluster
        if (cp == 0xFE0F || cp == 0xFE0E || cp == 0x200D) {
            i += step
            if (cp == 0x200D && i < replaced.length) {
                i += codePointCharCountKmp(codePointAtKmp(replaced, i))
            }
            continue
        }
        visible++
        if (cp != 0xFFFC && isEmojiCodePoint(cp)) {
            unicodeEmojis++
        }
        i += step
    }
    return LindoBoostStats(
        visibleLength = visible,
        emojiCount = min(999, shortcodes + unicodeEmojis),
    )
}

private fun isEmojiCodePoint(cp: Int): Boolean =
    cp in 0x1F300..0x1FAFF ||
        cp in 0x2600..0x27BF ||
        cp in 0x1F1E6..0x1F1FF ||
        cp == 0x2764 || cp == 0x270B || cp == 0x2728
