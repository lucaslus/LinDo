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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoCopyAction
import do_.linux.lindoui.primitives.LindoCopyActionVariant
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoContentBlockKind { QUOTE, CALLOUT, CODE, SPECIAL, SPOILER, ONEBOX }
enum class LindoCalloutTone { NOTE, TIP, SUCCESS, WARNING, DANGER, EXAMPLE }

/**
 * Unified reading content blocks (`LD-CONTENT-BLOCK`):
 * - `QUOTE` / `CALLOUT` (6 semantic tones)
 * - `CODE` (monospace + `wrapToggle` + `copyText` + `trailing`)
 * - `SPECIAL` (neutral embed + uncontrolled/controlled `expanded` disclosure)
 * - `SPOILER` (click-to-reveal masked spoiler with controlled/uncontrolled `revealed`)
 * - `ONEBOX` (calm bordered link preview card with `domain`, `thumbnailSlot`/`thumbnailUrl`, `title`, `subtitle`, `onClick`)
 */
@Composable
fun LindoContentBlock(
    kind: LindoContentBlockKind,
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    icon: ImageVector? = null,
    calloutTone: LindoCalloutTone = LindoCalloutTone.NOTE,
    language: String? = null,
    copyText: String? = null,
    wrapToggle: Boolean = false,
    defaultWrapped: Boolean = false,
    collapsible: Boolean = false,
    defaultCollapsed: Boolean = false,
    expanded: Boolean? = null,
    onExpandedChange: ((Boolean) -> Unit)? = null,
    revealed: Boolean? = null,
    onRevealedChange: ((Boolean) -> Unit)? = null,
    domain: String? = null,
    thumbnailUrl: String? = null,
    thumbnailSlot: (@Composable () -> Unit)? = null,
    onClick: (() -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    testTag: String? = null,
    content: @Composable () -> Unit,
) {
    val taggedMod = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
    when (kind) {
        LindoContentBlockKind.QUOTE, LindoContentBlockKind.CALLOUT -> {
            QuoteOrCalloutBlock(
                isCallout = kind == LindoContentBlockKind.CALLOUT,
                calloutTone = calloutTone,
                title = title,
                icon = icon,
                trailing = trailing,
                modifier = taggedMod,
                content = content,
            )
        }
        LindoContentBlockKind.CODE -> {
            CodeContentBlock(
                title = title,
                language = language,
                copyText = copyText,
                wrapToggle = wrapToggle,
                defaultWrapped = defaultWrapped,
                trailing = trailing,
                modifier = taggedMod,
                content = content,
            )
        }
        LindoContentBlockKind.SPECIAL -> {
            SpecialContentBlock(
                title = title,
                subtitle = subtitle,
                icon = icon,
                collapsible = collapsible,
                defaultCollapsed = defaultCollapsed,
                expanded = expanded,
                onExpandedChange = onExpandedChange,
                trailing = trailing,
                modifier = taggedMod,
                content = content,
            )
        }
        LindoContentBlockKind.SPOILER -> {
            SpoilerContentBlock(
                title = title,
                revealed = revealed,
                onRevealedChange = onRevealedChange,
                trailing = trailing,
                modifier = taggedMod,
                content = content,
            )
        }
        LindoContentBlockKind.ONEBOX -> {
            OneboxContentBlock(
                domain = domain,
                title = title,
                subtitle = subtitle,
                thumbnailUrl = thumbnailUrl,
                thumbnailSlot = thumbnailSlot,
                onClick = onClick,
                trailing = trailing,
                modifier = taggedMod,
                content = content,
            )
        }
    }
}

@Composable
private fun QuoteOrCalloutBlock(
    isCallout: Boolean,
    calloutTone: LindoCalloutTone,
    title: String?,
    icon: ImageVector?,
    trailing: (@Composable () -> Unit)?,
    modifier: Modifier,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val (railColor, bgColor, defaultIcon) = if (!isCallout) {
        Triple(palette.surface.inkTertiary, palette.surface.subtleSurface, null)
    } else {
        when (calloutTone) {
            LindoCalloutTone.NOTE -> Triple(palette.semantic.info, palette.semantic.infoBg, LindoIcons.InfoCircle)
            LindoCalloutTone.TIP -> Triple(palette.semantic.success, palette.semantic.successBg, LindoIcons.Sparkles)
            LindoCalloutTone.SUCCESS -> Triple(palette.semantic.success, palette.semantic.successBg, LindoIcons.CheckCircle)
            LindoCalloutTone.WARNING -> Triple(palette.semantic.warning, palette.semantic.warningBg, LindoIcons.AlertTriangle)
            LindoCalloutTone.DANGER -> Triple(palette.semantic.danger, palette.semantic.dangerBg, LindoIcons.AlertTriangle)
            LindoCalloutTone.EXAMPLE -> Triple(palette.accent, palette.activeChipBg, LindoIcons.BookOpen)
        }
    }
    val quoteShape = if (palette.isLightweight) shape else RoundedCornerShape(topEnd = 10.dp, bottomEnd = 10.dp)
    val resolvedIcon = icon ?: defaultIcon

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(quoteShape)
            .background(bgColor)
            .drawBehind {
                drawRect(color = railColor, topLeft = Offset.Zero, size = Size(2.5.dp.toPx(), size.height))
            }
            .padding(start = 14.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (!title.isNullOrEmpty() || trailing != null) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    modifier = Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (resolvedIcon != null) LindoIcon(resolvedIcon, size = 14.dp, tint = railColor)
                    if (!title.isNullOrEmpty()) {
                        Text(
                            text = title,
                            color = palette.surface.inkPrimary,
                            fontSize = lindoMetaSp(12.5f),
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                trailing?.invoke()
            }
        }
        content()
    }
}

@Composable
private fun CodeContentBlock(
    title: String?,
    language: String?,
    copyText: String?,
    wrapToggle: Boolean,
    defaultWrapped: Boolean,
    trailing: (@Composable () -> Unit)?,
    modifier: Modifier,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    var wrapped by remember(defaultWrapped) { mutableStateOf(defaultWrapped) }
    val showHeader = !language.isNullOrEmpty() || !copyText.isNullOrEmpty() || !title.isNullOrEmpty() || wrapToggle || trailing != null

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
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (wrapToggle) {
                        LindoButton(
                            text = if (wrapped) "不换行" else "自动换行",
                            onClick = { wrapped = !wrapped },
                            size = LindoButtonSize.SM,
                            variant = LindoButtonVariant.GHOST,
                        )
                    }
                    if (!copyText.isNullOrEmpty()) {
                        LindoCopyAction(text = copyText, variant = LindoCopyActionVariant.BUTTON)
                    }
                    trailing?.invoke()
                }
            }
            LindoDivider(soft = true)
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(if (wrapped) Modifier else Modifier.horizontalScroll(rememberScrollState()))
                .padding(12.dp),
        ) {
            content()
        }
    }
}

@Composable
private fun SpecialContentBlock(
    title: String?,
    subtitle: String?,
    icon: ImageVector?,
    collapsible: Boolean,
    defaultCollapsed: Boolean,
    expanded: Boolean?,
    onExpandedChange: ((Boolean) -> Unit)?,
    trailing: (@Composable () -> Unit)?,
    modifier: Modifier,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)

    if (collapsible || expanded != null) {
        var internalExpanded by remember(defaultCollapsed) { mutableStateOf(!defaultCollapsed) }
        val isExpanded = expanded ?: internalExpanded
        Column(
            modifier = modifier
                .fillMaxWidth()
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = LindoTokens.MobileMinHitTarget)
                        .clickable(role = Role.Button) {
                            val next = !isExpanded
                            if (expanded == null) internalExpanded = next
                            onExpandedChange?.invoke(next)
                        }
                        .semantics { stateDescription = if (isExpanded) "已展开" else "已收起" }
                        .padding(start = 14.dp, end = if (trailing != null) 8.dp else 14.dp, top = 10.dp, bottom = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    LindoIcon(
                        imageVector = if (isExpanded) LindoIcons.ChevronDown else LindoIcons.ChevronRight,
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
                if (trailing != null) {
                    Box(modifier = Modifier.padding(end = 8.dp)) {
                        trailing()
                    }
                }
            }
            if (isExpanded) {
                LindoDivider(soft = true)
                Box(modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp)) {
                    content()
                }
            }
        }
        return
    }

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
        trailing?.invoke()
    }
}

@Composable
private fun SpoilerContentBlock(
    title: String?,
    revealed: Boolean?,
    onRevealedChange: ((Boolean) -> Unit)?,
    trailing: (@Composable () -> Unit)?,
    modifier: Modifier,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    var internalRevealed by remember { mutableStateOf(false) }
    val isRevealed = revealed ?: internalRevealed
    val toggle: () -> Unit = {
        val next = !isRevealed
        if (revealed == null) internalRevealed = next
        onRevealedChange?.invoke(next)
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (isRevealed) palette.surface.subtleSurface else palette.surface.tonalPill)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button, onClick = toggle)
                    .semantics { stateDescription = if (isRevealed) "已显示剧透" else "已隐藏剧透" }
                    .padding(start = 12.dp, end = if (trailing != null) 8.dp else 12.dp, top = 8.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                LindoIcon(
                    imageVector = if (isRevealed) LindoIcons.Eye else LindoIcons.EyeOff,
                    size = 15.dp,
                    tint = if (isRevealed) palette.accent else palette.surface.inkSecondary,
                )
                Text(
                    text = if (isRevealed) (title ?: "剧透内容（点击收起）") else (title ?: "剧透内容 · 点击查看"),
                    color = if (isRevealed) palette.surface.inkSecondary else palette.surface.inkPrimary,
                    fontSize = lindoMetaSp(12.5f),
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier.weight(1f),
                )
            }
            if (trailing != null) {
                Box(modifier = Modifier.padding(end = 8.dp)) {
                    trailing()
                }
            }
        }
        if (isRevealed) {
            LindoDivider(soft = true)
            Box(modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp)) {
                content()
            }
        }
    }
}

@Composable
private fun OneboxContentBlock(
    domain: String?,
    title: String?,
    subtitle: String?,
    thumbnailUrl: String?,
    thumbnailSlot: (@Composable () -> Unit)?,
    onClick: (() -> Unit)?,
    trailing: (@Composable () -> Unit)?,
    modifier: Modifier,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val thumbShape = palette.shape(LindoRadiusToken.XS)
    val hasThumb = thumbnailSlot != null || !thumbnailUrl.isNullOrBlank()

    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
        verticalAlignment = Alignment.Top,
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .then(
                    if (onClick != null) {
                        Modifier
                            .heightIn(min = LindoTokens.MobileMinHitTarget)
                            .clickable(role = Role.Button, onClick = onClick)
                    } else {
                        Modifier
                    },
                )
                .padding(start = 12.dp, end = if (trailing != null) 8.dp else 12.dp, top = 10.dp, bottom = 10.dp),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (hasThumb) {
                Box(
                    modifier = Modifier
                        .size(48.dp)
                        .clip(thumbShape)
                        .background(palette.surface.tonalPill)
                        .border(LindoTokens.HairlineWidth, palette.surface.hairline, thumbShape),
                    contentAlignment = Alignment.Center,
                ) {
                    if (thumbnailSlot != null) {
                        thumbnailSlot()
                    } else {
                        LindoIcon(imageVector = LindoIcons.Link, size = 18.dp, tint = palette.surface.inkTertiary)
                    }
                }
            }
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                if (!domain.isNullOrEmpty()) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        LindoIcon(imageVector = LindoIcons.Globe, size = 12.dp, tint = palette.surface.inkTertiary)
                        Text(
                            text = domain,
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(11.5f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                if (!title.isNullOrEmpty()) {
                    Text(
                        text = title,
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(14f),
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (!subtitle.isNullOrEmpty()) {
                    Text(
                        text = subtitle,
                        color = palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(12f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                content()
            }
        }
        if (trailing != null) {
            Box(modifier = Modifier.padding(end = 8.dp, top = 6.dp, bottom = 6.dp)) {
                trailing()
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
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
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
