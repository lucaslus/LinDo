package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoCopyAction
import do_.linux.lindoui.primitives.LindoCopyActionVariant
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoContentBlockKind { QUOTE, CALLOUT, CODE, SPECIAL }

/**
 * Unified reading content blocks (`LD-CONTENT-BLOCK`):
 * - `QUOTE` / `CALLOUT`: single `2.5.dp` left rail + `subtleSurface`
 * - `CODE`: monospace + `codeBg` + optional copy action
 * - `SPECIAL`: calm neutral embed (no glossy gradient ad cards) + optional `collapsible` disclosure (`<details>`)
 */
@Composable
fun LindoContentBlock(
    kind: LindoContentBlockKind,
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    icon: ImageVector? = null,
    language: String? = null,
    copyText: String? = null,
    collapsible: Boolean = false,
    defaultCollapsed: Boolean = false,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)

    when (kind) {
        LindoContentBlockKind.QUOTE, LindoContentBlockKind.CALLOUT -> {
            val railColor = if (kind == LindoContentBlockKind.CALLOUT) palette.accent else palette.surface.inkTertiary
            val quoteShape = if (palette.isLightweight) shape else RoundedCornerShape(topEnd = 10.dp, bottomEnd = 10.dp)
            Column(
                modifier = modifier
                    .fillMaxWidth()
                    .clip(quoteShape)
                    .background(palette.surface.subtleSurface)
                    .drawBehind {
                        drawRect(color = railColor, topLeft = Offset.Zero, size = Size(2.5.dp.toPx(), size.height))
                    }
                    .padding(start = 14.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (!title.isNullOrEmpty()) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        if (icon != null) LindoIcon(icon, size = 14.dp, tint = palette.accent)
                        Text(title, color = palette.surface.inkPrimary, fontSize = lindoMetaSp(12.5f), fontWeight = FontWeight.SemiBold)
                    }
                }
                content()
            }
        }
        LindoContentBlockKind.CODE -> {
            val showHeader = !language.isNullOrEmpty() || !copyText.isNullOrEmpty() || !title.isNullOrEmpty()
            Column(
                modifier = modifier
                    .fillMaxWidth()
                    .clip(shape)
                    .background(palette.surface.codeBg)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
            ) {
                if (showHeader) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = (title ?: language ?: "code").uppercase(),
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(11.5f),
                            fontFamily = FontFamily.Monospace,
                        )
                        if (!copyText.isNullOrEmpty()) {
                            LindoCopyAction(text = copyText, variant = LindoCopyActionVariant.BUTTON)
                        }
                    }
                    LindoDivider(soft = true)
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(12.dp),
                ) {
                    content()
                }
            }
        }
        LindoContentBlockKind.SPECIAL -> {
            if (collapsible) {
                var collapsed by remember { mutableStateOf(defaultCollapsed) }
                Column(
                    modifier = modifier
                        .fillMaxWidth()
                        .clip(shape)
                        .background(palette.surface.subtleSurface)
                        .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = LindoTokens.MobileMinHitTarget)
                            .clickable(role = Role.Button) { collapsed = !collapsed }
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        LindoIcon(
                            imageVector = if (collapsed) LindoIcons.ChevronRight else LindoIcons.ChevronDown,
                            size = 14.dp,
                            tint = palette.surface.inkTertiary,
                        )
                        if (icon != null) LindoIcon(icon, size = 15.dp, tint = palette.accent)
                        Text(
                            text = title ?: "展开详情",
                            color = palette.surface.inkPrimary,
                            fontSize = lindoReadingSp(14f),
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                    }
                    if (!collapsed) {
                        LindoDivider(soft = true)
                        Box(modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp)) {
                            content()
                        }
                    }
                }
            } else {
                Row(
                    modifier = modifier
                        .fillMaxWidth()
                        .clip(shape)
                        .background(palette.surface.subtleSurface)
                        .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = if (!title.isNullOrEmpty()) Alignment.Top else Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    if (icon != null) {
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .clip(palette.shape(LindoRadiusToken.XS))
                                .background(palette.activeChipBg),
                            contentAlignment = Alignment.Center,
                        ) {
                            LindoIcon(icon, size = 15.dp, tint = palette.accent)
                        }
                    }
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        if (!title.isNullOrEmpty()) {
                            Text(title, color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f), fontWeight = FontWeight.SemiBold)
                        }
                        if (!subtitle.isNullOrEmpty()) {
                            Text(subtitle, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                        }
                        content()
                    }
                }
            }
        }
    }
}

/** Theme-adaptive selection quote pill (`LD-SELECTION-BAR`) — zero hardcoded dark hex. */
@Composable
fun LindoSelectionQuoteBar(
    onQuote: () -> Unit,
    modifier: Modifier = Modifier,
    onCopy: (() -> Unit)? = null,
    quoteLabel: String = "引用回复",
    copyLabel: String = "复制",
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    Row(
        modifier = modifier
            .clip(shape)
            .background(palette.surface.elevatedSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(horizontal = 6.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Row(
            modifier = Modifier
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .clip(palette.shape(LindoRadiusToken.XS))
                .clickable(role = Role.Button, onClick = onQuote)
                .padding(horizontal = 10.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            LindoIcon(LindoIcons.Quote, size = 13.dp, tint = palette.accent)
            Text(quoteLabel, color = palette.surface.inkPrimary, fontSize = lindoMetaSp(12f), fontWeight = FontWeight.SemiBold)
        }
        if (onCopy != null) {
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(palette.shape(LindoRadiusToken.XS))
                    .clickable(role = Role.Button, onClick = onCopy)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                LindoIcon(LindoIcons.Copy, size = 13.dp, tint = palette.surface.inkSecondary)
                Text(copyLabel, color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f))
            }
        }
    }
}
