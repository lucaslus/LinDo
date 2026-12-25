package do_.linux.lindoui.primitives

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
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
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoBadgeKind { DOT, COUNT, TRUST_LEVEL, SEMANTIC }
enum class LindoBadgeTone { NEUTRAL, ACCENT, SUCCESS, WARNING, DANGER, INFO }

/** Canonical Badge (`LD-BADGE`): unread dot, `maxCount+` (default `99+`) count, unified `Lv.N` trust level, and semantic pill with merged a11y. */
@Composable
fun LindoBadge(
    modifier: Modifier = Modifier,
    kind: LindoBadgeKind = LindoBadgeKind.SEMANTIC,
    tone: LindoBadgeTone = LindoBadgeTone.NEUTRAL,
    count: Int = 0,
    maxCount: Int = 99,
    level: Int = 0,
    text: String? = null,
    icon: ImageVector? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val baseMod = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
    when (kind) {
        LindoBadgeKind.DOT -> {
            val dotColor = if (tone == LindoBadgeTone.ACCENT) palette.accent else palette.semantic.unreadDot
            Box(
                modifier = baseMod
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(dotColor)
                    .semantics(mergeDescendants = true) { contentDescription = "未读" },
            )
        }
        LindoBadgeKind.COUNT -> {
            val safeCount = count.coerceAtLeast(0)
            val cap = maxCount.coerceAtLeast(1)
            val label = if (safeCount > cap) "${cap}+" else safeCount.toString()
            Box(
                modifier = baseMod
                    .widthIn(min = 18.dp)
                    .heightIn(min = 18.dp)
                    .clip(CircleShape)
                    .background(palette.unreadBadgeBg)
                    .padding(horizontal = 5.dp)
                    .semantics(mergeDescendants = true) { contentDescription = "$safeCount 条未读" },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = label,
                    color = palette.semantic.unreadBadgeFg,
                    fontSize = lindoMetaSp(11.5f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
            }
        }
        LindoBadgeKind.TRUST_LEVEL -> {
            val safeLevel = level.coerceAtLeast(0)
            val shape = palette.shape(LindoRadiusToken.XS)
            Box(
                modifier = baseMod
                    .clip(shape)
                    .background(palette.surface.subtleSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                    .padding(horizontal = 6.dp, vertical = 2.dp)
                    .semantics(mergeDescendants = true) { contentDescription = "信任等级 Lv.$safeLevel" },
            ) {
                Text(
                    text = "Lv.$safeLevel",
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(11.5f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                )
            }
        }
        LindoBadgeKind.SEMANTIC -> {
            val (bg, fg) = when (tone) {
                LindoBadgeTone.ACCENT -> palette.activeChipBg to palette.activeChipFg
                LindoBadgeTone.SUCCESS -> palette.semantic.successBg to palette.semantic.success
                LindoBadgeTone.WARNING -> palette.semantic.warningBg to palette.semantic.warning
                LindoBadgeTone.DANGER -> palette.semantic.dangerBg to palette.semantic.danger
                LindoBadgeTone.INFO -> palette.semantic.infoBg to palette.semantic.info
                LindoBadgeTone.NEUTRAL -> palette.surface.subtleSurface to palette.surface.inkSecondary
            }
            val shape = palette.shape(LindoRadiusToken.XS)
            Row(
                modifier = baseMod
                    .clip(shape)
                    .background(bg)
                    .padding(horizontal = 6.dp, vertical = 2.dp)
                    .semantics(mergeDescendants = true) {
                        if (!text.isNullOrEmpty()) contentDescription = text
                    },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (icon != null) LindoIcon(imageVector = icon, size = 12.dp, tint = fg)
                if (!text.isNullOrEmpty()) {
                    Text(
                        text = text,
                        color = fg,
                        fontSize = lindoMetaSp(11.5f),
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

/**
 * Canonical Chip (`LD-CHIP`) — uniform `xs(6.dp)` / lightweight `0.dp` radius, optional leading `dotColor`.
 * Interactive chips attach `.clickable(...)` directly on a `>= 44.dp` (`MobileMinHitTarget`) container
 * while keeping the visual pill compact (`28.dp`) so touch accessibility never distorts visual rhythm.
 */
@Composable
fun LindoChip(
    label: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    dotColor: Color? = null,
    selected: Boolean = false,
    showCheckWhenSelected: Boolean = false,
    enabled: Boolean = true,
    testTag: String? = null,
    onClick: (() -> Unit)? = null,
    onRemove: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    val bg = if (selected) palette.activeChipBg else palette.surface.subtleSurface
    val fg = if (selected) palette.activeChipFg else palette.surface.inkSecondary
    val border = if (selected) palette.accent.copy(alpha = 0.34f) else palette.surface.hairline
    val cornerDp = palette.radius.xs
    val tagMod = if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier

    if (onRemove != null) {
        Row(
            modifier = modifier
                .then(tagMod)
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .alpha(if (enabled) 1f else 0.45f)
                .drawBehind {
                    val pillH = 28.dp.toPx().coerceAtMost(size.height)
                    val top = (size.height - pillH) / 2f
                    val r = cornerDp.toPx()
                    drawRoundRect(
                        color = bg,
                        topLeft = Offset(0f, top),
                        size = Size(size.width, pillH),
                        cornerRadius = CornerRadius(r, r),
                    )
                    drawRoundRect(
                        color = border,
                        topLeft = Offset(0f, top),
                        size = Size(size.width, pillH),
                        cornerRadius = CornerRadius(r, r),
                        style = Stroke(width = LindoTokens.HairlineWidth.toPx()),
                    )
                },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .then(
                        if (onClick != null) {
                            Modifier.clip(shape).clickable(enabled = enabled, role = Role.Button, onClick = onClick)
                        } else {
                            Modifier
                        },
                    )
                    .padding(start = 8.dp, end = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                ChipLeadingContent(dotColor = dotColor, icon = icon, selected = selected, showCheckWhenSelected = showCheckWhenSelected, fg = fg)
                Text(
                    text = label,
                    color = fg,
                    fontSize = lindoMetaSp(12f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Box(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(shape)
                    .clickable(enabled = enabled, role = Role.Button, onClick = onRemove)
                    .semantics { contentDescription = "移除 $label" },
                contentAlignment = Alignment.Center,
            ) {
                LindoIcon(imageVector = LindoIcons.Close, size = 12.dp, tint = fg)
            }
        }
        return
    }

    if (onClick != null) {
        Box(
            modifier = modifier
                .then(tagMod)
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .clip(shape)
                .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
                .alpha(if (enabled) 1f else 0.45f),
            contentAlignment = Alignment.Center,
        ) {
            Row(
                modifier = Modifier
                    .heightIn(min = 28.dp)
                    .clip(shape)
                    .background(bg)
                    .border(LindoTokens.HairlineWidth, border, shape)
                    .padding(horizontal = 8.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                ChipLeadingContent(dotColor = dotColor, icon = icon, selected = selected, showCheckWhenSelected = showCheckWhenSelected, fg = fg)
                Text(
                    text = label,
                    color = fg,
                    fontSize = lindoMetaSp(12f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        return
    }

    Row(
        modifier = modifier
            .then(tagMod)
            .heightIn(min = 28.dp)
            .clip(shape)
            .background(bg)
            .border(LindoTokens.HairlineWidth, border, shape)
            .alpha(if (enabled) 1f else 0.45f)
            .padding(horizontal = 8.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        ChipLeadingContent(dotColor = dotColor, icon = icon, selected = selected, showCheckWhenSelected = showCheckWhenSelected, fg = fg)
        Text(
            text = label,
            color = fg,
            fontSize = lindoMetaSp(12f),
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun ChipLeadingContent(
    dotColor: Color?,
    icon: ImageVector?,
    selected: Boolean,
    showCheckWhenSelected: Boolean,
    fg: Color,
) {
    if (dotColor != null) {
        Box(
            modifier = Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(dotColor),
        )
    }
    if (selected && showCheckWhenSelected) {
        LindoIcon(imageVector = LindoIcons.Check, size = 12.dp, tint = fg)
    } else if (icon != null) {
        LindoIcon(imageVector = icon, size = 12.dp, tint = fg)
    }
}
