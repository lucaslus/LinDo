package do_.linux.lindoui.primitives

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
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
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoBadgeTier
import do_.linux.lindoui.foundations.LindoCommunityRegistry
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.isLindoHolographicTitle
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.overlays.LindoMenuItem
import do_.linux.lindoui.overlays.LindoPopoverMenu
import do_.linux.lindoui.tokens.LindoCommunityTokens
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlinx.coroutines.delay

/** Official LINUX DO 22-category badge (`LD-CATEGORY-BADGE`) with auto lock for restricted categories. */
@Composable
fun LindoCategoryBadge(
    name: String,
    modifier: Modifier = Modifier,
    iconKey: String? = null,
    colorOverride: Color? = null,
    restrictedOverride: Boolean? = null,
    compact: Boolean = false,
    onClick: (() -> Unit)? = null,
) {
    if (name.isBlank()) return
    val palette = LindoTheme.palette
    val vis = remember(name, iconKey, colorOverride, restrictedOverride) {
        LindoCommunityRegistry.resolveCategoryVisual(name, colorOverride, iconKey, restrictedOverride)
    }
    val iconSize = if (compact) 11.5.dp else 13.dp
    val rowContent: @Composable () -> Unit = {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            LindoIcon(name = vis.iconName, size = iconSize, tint = colorOverride ?: vis.color)
            if (vis.restricted) {
                LindoIcon(imageVector = LindoIcons.FaLock, size = iconSize * 0.85f, tint = palette.surface.inkTertiary)
            }
            Text(
                text = vis.displayLabel,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(if (compact) 11.5f else 12.5f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
    if (onClick != null) {
        Box(
            modifier = modifier
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .clip(palette.shape(LindoRadiusToken.XS))
                .clickable(role = Role.Button, onClick = onClick)
                .padding(horizontal = 4.dp),
            contentAlignment = Alignment.Center,
        ) {
            rowContent()
        }
    } else {
        Box(modifier = modifier, contentAlignment = Alignment.CenterStart) {
            rowContent()
        }
    }
}

/**
 * Official LINUX DO icon topic tag chip (`LD-TAG-CHIP`) with 18 icon groups + `FaTag` fallback.
 * Interactive tags mount `.clickable(...)` on `>= 44.dp` (`MobileMinHitTarget`) containers
 * while drawing the compact `20.dp`/`22.dp` visual capsule cleanly centered.
 */
@Composable
fun LindoTagChip(
    tag: String,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    selected: Boolean = false,
    showIcon: Boolean = true,
    iconNameOverride: String? = null,
    iconColorOverride: Color? = null,
    maxWidth: Dp = 128.dp,
    testTag: String? = null,
    onClick: (() -> Unit)? = null,
    onRemove: (() -> Unit)? = null,
) {
    val clean = tag.trim().trimStart('#').trim()
    if (clean.isEmpty()) return
    val palette = LindoTheme.palette
    val vis = remember(clean) { LindoCommunityRegistry.resolveTagVisual(clean) }
    val resolvedIcon = iconNameOverride ?: vis?.iconName ?: LindoCommunityTokens.defaultTagIconName
    val resolvedColor = when {
        selected -> palette.activeChipFg
        iconColorOverride != null -> iconColorOverride
        vis != null -> vis.color
        else -> palette.surface.inkTertiary
    }
    val shape = palette.shape(LindoRadiusToken.XS)
    val bg = if (selected) palette.activeChipBg else palette.surface.tonalPill
    val fg = if (selected) palette.activeChipFg else palette.surface.inkSecondary
    val visualHeight = if (compact) 20.dp else 22.dp
    val cornerDp = palette.radius.xs
    val tagMod = if (testTag != null) Modifier.testTag(testTag) else Modifier

    if (onRemove != null) {
        Row(
            modifier = modifier
                .then(tagMod)
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .drawBehind {
                    val pillH = visualHeight.toPx().coerceAtMost(size.height)
                    val top = (size.height - pillH) / 2f
                    val r = cornerDp.toPx()
                    drawRoundRect(
                        color = bg,
                        topLeft = Offset(0f, top),
                        size = Size(size.width, pillH),
                        cornerRadius = CornerRadius(r, r),
                    )
                    if (selected) {
                        drawRoundRect(
                            color = palette.accent.copy(alpha = 0.34f),
                            topLeft = Offset(0f, top),
                            size = Size(size.width, pillH),
                            cornerRadius = CornerRadius(r, r),
                            style = Stroke(width = LindoTokens.HairlineWidth.toPx()),
                        )
                    }
                },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .then(if (onClick != null) Modifier.clip(shape).clickable(role = Role.Button, onClick = onClick) else Modifier)
                    .padding(start = if (compact) 6.dp else 7.dp, end = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (showIcon) {
                    LindoIcon(name = resolvedIcon, size = if (compact) 10.dp else 11.dp, tint = resolvedColor)
                }
                Text(
                    text = clean,
                    color = fg,
                    fontSize = lindoMetaSp(if (compact) 11.5f else 12f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = maxWidth),
                )
            }
            Box(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(shape)
                    .clickable(role = Role.Button, onClick = onRemove)
                    .semantics { contentDescription = "移除标签 $clean" },
                contentAlignment = Alignment.Center,
            ) {
                LindoIcon(imageVector = LindoIcons.Close, size = 11.dp, tint = fg)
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
                .clickable(role = Role.Button, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Row(
                modifier = Modifier
                    .heightIn(min = visualHeight)
                    .clip(shape)
                    .background(bg)
                    .then(
                        if (selected) Modifier.border(LindoTokens.HairlineWidth, palette.accent.copy(alpha = 0.34f), shape)
                        else Modifier,
                    )
                    .padding(horizontal = if (compact) 6.dp else 7.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (showIcon) {
                    LindoIcon(name = resolvedIcon, size = if (compact) 10.dp else 11.dp, tint = resolvedColor)
                }
                Text(
                    text = clean,
                    color = fg,
                    fontSize = lindoMetaSp(if (compact) 11.5f else 12f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = maxWidth),
                )
            }
        }
        return
    }

    Row(
        modifier = modifier
            .then(tagMod)
            .heightIn(min = visualHeight)
            .clip(shape)
            .background(bg)
            .then(
                if (selected) Modifier.border(LindoTokens.HairlineWidth, palette.accent.copy(alpha = 0.34f), shape)
                else Modifier,
            )
            .padding(horizontal = if (compact) 6.dp else 7.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (showIcon) {
            LindoIcon(name = resolvedIcon, size = if (compact) 10.dp else 11.dp, tint = resolvedColor)
        }
        Text(
            text = clean,
            color = fg,
            fontSize = lindoMetaSp(if (compact) 11.5f else 12f),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = maxWidth),
        )
    }
}

/** Community user title tag (`LD-USER-TITLE`) with holographic/merchant treatment, auto-neutral in lightweight mode. */
@Composable
fun LindoUserTitleTag(
    title: String,
    modifier: Modifier = Modifier,
    merchantGroupTitle: Boolean = false,
    holographicOverride: Boolean? = null,
) {
    val clean = title.trim()
    if (clean.isEmpty()) return
    val palette = LindoTheme.palette
    val useHolo = !palette.isLightweight && (holographicOverride ?: isLindoHolographicTitle(clean))

    if (useHolo) {
        val brush = remember(palette.isDark) {
            Brush.linearGradient(
                if (palette.isDark) LindoCommunityTokens.holographicGradientDark
                else LindoCommunityTokens.holographicGradientLight,
            )
        }
        Text(
            text = clean,
            style = TextStyle(
                brush = brush,
                fontSize = lindoMetaSp(12f),
                fontWeight = FontWeight.Medium,
            ),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = modifier.widthIn(max = 160.dp),
        )
    } else {
        val color = when {
            !palette.isLightweight && merchantGroupTitle -> LindoCommunityTokens.goldGlowColor
            palette.isLightweight -> palette.surface.inkTertiary
            else -> palette.surface.inkSecondary
        }
        Text(
            text = clean,
            color = color,
            fontSize = lindoMetaSp(12f),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = modifier.widthIn(max = 160.dp),
        )
    }
}

enum class LindoGrantedBadgeVariant { ICON, CHIP }

/** Community granted badge (`LD-GRANTED-BADGE`): inline icon or bordered chip with gold/silver/bronze + `×N`. */
@Composable
fun LindoGrantedBadge(
    name: String,
    modifier: Modifier = Modifier,
    tier: LindoBadgeTier = LindoBadgeTier.BRONZE,
    variant: LindoGrantedBadgeVariant = LindoGrantedBadgeVariant.CHIP,
    icon: ImageVector = LindoIcons.AwardBadge,
    count: Int = 1,
    compact: Boolean = true,
    onClick: (() -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    if (variant == LindoGrantedBadgeVariant.ICON) {
        Box(
            modifier = modifier
                .then(
                    if (onClick != null) {
                        Modifier
                            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                            .clip(palette.shape(LindoRadiusToken.XS))
                            .clickable(role = Role.Button, onClick = onClick)
                    } else {
                        Modifier
                    },
                )
                .semantics { contentDescription = "$name（${tier.label}）" },
            contentAlignment = Alignment.Center,
        ) {
            LindoIcon(imageVector = icon, size = 15.dp, tint = tier.color)
        }
        return
    }
    val shape = palette.shape(LindoRadiusToken.XS)
    val visualChip: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .clip(shape)
                .background(palette.surface.cardSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                .padding(horizontal = if (compact) 7.dp else 9.dp, vertical = if (compact) 3.5.dp else 4.5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            LindoIcon(imageVector = icon, size = if (compact) 13.dp else 15.dp, tint = tier.color)
            Text(
                text = name,
                color = palette.surface.inkPrimary,
                fontSize = lindoMetaSp(if (compact) 11.5f else 12f),
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (count > 1) {
                Text(
                    text = "×$count",
                    color = tier.color,
                    fontSize = lindoMetaSp(11.5f),
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                )
            }
        }
    }
    if (onClick != null) {
        Box(
            modifier = modifier
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .clip(shape)
                .clickable(role = Role.Button, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            visualChip()
        }
    } else {
        Box(modifier = modifier, contentAlignment = Alignment.CenterStart) {
            visualChip()
        }
    }
}

/**
 * Smooth spinning refresh button (`LD-REFRESH-BTN`, `LD-211` compliant):
 * - Functional refresh spin stays active under `reduceMotion = true` by default (`keepSpinOnReduceMotion = true`),
 *   while explicit `animated = false` or `keepSpinOnReduceMotion = false` renders static.
 * - Changing `resetKey` immediately clears any transient `showDone` (`Check`) state.
 */
@Composable
fun LindoRefreshButton(
    refreshing: Boolean,
    onRefresh: () -> Unit,
    modifier: Modifier = Modifier,
    failed: Boolean = false,
    showSuccessCheck: Boolean = true,
    doneDurationMs: Long = 1150L,
    animated: Boolean? = null,
    keepSpinOnReduceMotion: Boolean = true,
    resetKey: Any? = null,
    size: LindoButtonSize = LindoButtonSize.MD,
    icon: ImageVector = LindoIcons.Refresh,
    label: String = "刷新",
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val baseAnimated = animated ?: LindoTheme.defaults.loadingAnimated
    val shouldAnimate = baseAnimated && (keepSpinOnReduceMotion || !LindoTheme.reduceMotion)
    var wasSpinning by remember(resetKey) { mutableStateOf(refreshing) }
    var showDone by remember(resetKey) { mutableStateOf(false) }

    LaunchedEffect(refreshing, failed, resetKey) {
        if (refreshing) {
            wasSpinning = true
            showDone = false
        } else if (wasSpinning) {
            wasSpinning = false
            if (!failed && showSuccessCheck) {
                showDone = true
                delay(doneDurationMs)
                showDone = false
            }
        }
    }

    val rotation = if (refreshing && shouldAnimate) {
        val transition = rememberInfiniteTransition(label = "lindoRefreshSpin")
        val value by transition.animateFloat(
            initialValue = 0f,
            targetValue = 360f,
            animationSpec = infiniteRepeatable(tween(LindoTokens.MotionRefreshSpinMs, easing = LinearEasing)),
            label = "lindoRefreshDeg",
        )
        value
    } else {
        0f
    }

    val iconSize = if (size == LindoButtonSize.SM) 15.dp else 16.dp
    val shape = palette.shape(LindoRadiusToken.XS)
    Box(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(shape)
            .clickable(enabled = enabled && !refreshing, role = Role.Button, onClick = onRefresh)
            .alpha(if (enabled) 1f else 0.45f)
            .semantics { contentDescription = if (showDone) "已刷新" else if (refreshing) "正在刷新" else label },
        contentAlignment = Alignment.Center,
    ) {
        if (showDone) {
            LindoIcon(imageVector = LindoIcons.Check, size = iconSize, tint = palette.semantic.success)
        } else {
            LindoIcon(
                imageVector = icon,
                size = iconSize,
                tint = palette.surface.inkSecondary,
                modifier = Modifier.rotate(rotation),
            )
        }
    }
}

enum class LindoCopyActionVariant { ICON, BUTTON }

/**
 * Behavioral copy trigger (`LD-COPY-ACTION`) morphing to `Check` for `1.6s`.
 * Supports optional dual-format `secondaryText` via a compact anchored `LindoPopoverMenu`.
 */
@Composable
fun LindoCopyAction(
    text: String,
    modifier: Modifier = Modifier,
    label: String = "复制",
    copiedLabel: String = "已复制",
    variant: LindoCopyActionVariant = LindoCopyActionVariant.ICON,
    icon: ImageVector = LindoIcons.Copy,
    doneDurationMs: Long = 1600L,
    secondaryText: String? = null,
    secondaryLabel: String = "复制备用格式",
    testTag: String? = null,
    onCopied: ((String) -> Unit)? = null,
) {
    @Suppress("DEPRECATION")
    val clipboard = LocalClipboardManager.current
    val currentOnCopied by rememberUpdatedState(onCopied)
    var copied by remember { mutableStateOf(false) }
    var menuOpen by remember { mutableStateOf(false) }

    LaunchedEffect(copied) {
        if (copied) {
            delay(doneDurationMs)
            copied = false
        }
    }

    val copyPayload: (String) -> Unit = { payload ->
        clipboard.setText(AnnotatedString(payload))
        copied = true
        currentOnCopied?.invoke(payload)
    }

    val primaryTrigger: () -> Unit = { copyPayload(text) }

    if (secondaryText.isNullOrEmpty()) {
        CopyActionPrimaryTrigger(
            variant = variant,
            copied = copied,
            label = label,
            copiedLabel = copiedLabel,
            icon = icon,
            testTag = testTag,
            onClick = primaryTrigger,
            modifier = modifier,
        )
        return
    }

    Box(modifier = modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            CopyActionPrimaryTrigger(
                variant = variant,
                copied = copied,
                label = label,
                copiedLabel = copiedLabel,
                icon = icon,
                testTag = testTag,
                onClick = primaryTrigger,
                modifier = Modifier,
            )
            LindoIconButton(
                icon = LindoIcons.ChevronDown,
                contentDescription = "更多复制格式",
                size = LindoButtonSize.SM,
                testTag = testTag?.let { "$it.more" },
                onClick = { menuOpen = true },
            )
        }
        LindoPopoverMenu(
            expanded = menuOpen,
            onDismiss = { menuOpen = false },
            items = listOf(
                LindoMenuItem(
                    id = "primary",
                    label = label,
                    icon = icon,
                    onSelect = { copyPayload(text) },
                ),
                LindoMenuItem(
                    id = "secondary",
                    label = secondaryLabel,
                    icon = LindoIcons.Copy,
                    onSelect = { copyPayload(secondaryText) },
                ),
            ),
        )
    }
}

@Composable
private fun CopyActionPrimaryTrigger(
    variant: LindoCopyActionVariant,
    copied: Boolean,
    label: String,
    copiedLabel: String,
    icon: ImageVector,
    testTag: String?,
    onClick: () -> Unit,
    modifier: Modifier,
) {
    if (variant == LindoCopyActionVariant.BUTTON) {
        LindoButton(
            text = if (copied) copiedLabel else label,
            onClick = onClick,
            variant = LindoButtonVariant.GHOST,
            size = LindoButtonSize.SM,
            leadingIcon = if (copied) LindoIcons.Check else icon,
            testTag = testTag,
            modifier = modifier,
        )
    } else {
        LindoIconButton(
            icon = if (copied) LindoIcons.Check else icon,
            contentDescription = if (copied) copiedLabel else label,
            tone = if (copied) LindoIconButtonTone.ACCENT else LindoIconButtonTone.DEFAULT,
            size = LindoButtonSize.SM,
            onClick = onClick,
            testTag = testTag,
            modifier = modifier,
        )
    }
}
