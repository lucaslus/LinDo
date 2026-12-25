package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Compact quick-entry / Bento grid tile (`LD-QUICK-TILE`):
 * - `subtleSurface` (or `activeChipBg` when `accented`) + hairline + `radius.sm` / lightweight `0`
 * - Enforces `minWidth >= 44.dp`, `minHeight >= 64.dp`, single-line truncation, and merged a11y semantics
 */
@Composable
fun LindoQuickEntryTile(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    iconName: String? = null,
    badgeText: String? = null,
    badgeCount: Int = 0,
    locked: Boolean = false,
    accented: Boolean = false,
    showChevron: Boolean? = null,
    enabled: Boolean = true,
    onClick: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val bg = if (accented) palette.activeChipBg else palette.surface.subtleSurface
    val borderColor = if (accented) palette.accent.copy(alpha = 0.34f) else palette.surface.hairline
    val iconTint = if (accented) palette.accent else palette.surface.inkSecondary
    val effectiveChevron = showChevron ?: (!locked && onClick != null)
    val a11ySummary = buildList {
        add(title)
        if (!subtitle.isNullOrBlank()) add(subtitle)
        if (badgeCount > 0) add("$badgeCount 条未读")
        if (!badgeText.isNullOrBlank()) add(badgeText)
        if (locked) add("已锁定")
    }.joinToString("，")

    val tileMinHeight = if (subtitle.isNullOrBlank()) 48.dp else 60.dp
    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = tileMinHeight)
            .clip(shape)
            .background(bg)
            .border(LindoTokens.HairlineWidth, borderColor, shape)
            .then(
                if (onClick != null) {
                    Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onClick)
                } else {
                    Modifier
                },
            )
            .alpha(if (enabled) 1f else 0.45f)
            .semantics(mergeDescendants = true) { contentDescription = a11ySummary }
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(contentAlignment = Alignment.Center) {
            when {
                icon != null -> LindoIcon(imageVector = icon, size = 20.dp, tint = iconTint)
                !iconName.isNullOrBlank() -> LindoIcon(name = iconName, size = 20.dp, tint = iconTint)
                else -> LindoIcon(imageVector = LindoIcons.AppsGrid, size = 20.dp, tint = iconTint)
            }
        }

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(if (!subtitle.isNullOrBlank()) 2.dp else 0.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = title,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(14f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (badgeCount > 0) {
                    LindoBadge(kind = LindoBadgeKind.COUNT, count = badgeCount)
                } else if (!badgeText.isNullOrBlank()) {
                    LindoBadge(
                        kind = LindoBadgeKind.SEMANTIC,
                        tone = if (accented) LindoBadgeTone.ACCENT else LindoBadgeTone.NEUTRAL,
                        text = badgeText,
                    )
                }
            }
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(12f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        if (locked) {
            LindoIcon(imageVector = LindoIcons.Lock, size = 14.dp, tint = palette.surface.inkTertiary)
        } else if (effectiveChevron) {
            LindoIcon(imageVector = LindoIcons.ChevronRight, size = 14.dp, tint = palette.surface.inkTertiary)
        }
    }
}
