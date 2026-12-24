package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoStatusKind { INFO, VERIFY, WARNING, ERROR, SUCCESS }
enum class LindoStatusVariant { BANNER, INLINE }

/**
 * Unified inline status banner (`LD-STATUS-BANNER`):
 * - HARD REDLINE #4: `VERIFY` ALWAYS renders neutral `verifyBg` + accent `verifyTint` shield — NEVER red danger.
 * - `INLINE` variant mirrors production `VerificationInlineStatus.kt` (zero-box pure surface bar).
 */
@Composable
fun LindoStatusBanner(
    kind: LindoStatusKind,
    title: String,
    modifier: Modifier = Modifier,
    variant: LindoStatusVariant = LindoStatusVariant.BANNER,
    description: String? = null,
    icon: ImageVector? = defaultStatusIcon(kind),
    busy: Boolean = false,
    actionLabel: String? = null,
    onAction: (() -> Unit)? = null,
    onDismiss: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val (bg, border, fg, iconTint) = when (kind) {
        LindoStatusKind.VERIFY -> Quad(palette.verifyBg, palette.surface.hairline, palette.surface.inkPrimary, palette.verifyTint)
        LindoStatusKind.ERROR -> Quad(palette.semantic.dangerBg, palette.semantic.dangerBorder, palette.semantic.danger, palette.semantic.danger)
        LindoStatusKind.WARNING -> Quad(palette.semantic.warningBg, palette.semantic.warningBorder, palette.semantic.warning, palette.semantic.warning)
        LindoStatusKind.SUCCESS -> Quad(palette.semantic.successBg, palette.semantic.successRail, palette.semantic.success, palette.semantic.success)
        LindoStatusKind.INFO -> Quad(palette.semantic.infoBg, palette.surface.hairline, palette.semantic.info, palette.semantic.info)
    }
    val hasDesc = !description.isNullOrEmpty()
    val isInline = variant == LindoStatusVariant.INLINE
    val shape = palette.shape(LindoRadiusToken.SM)

    Row(
        modifier = modifier
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .then(
                if (isInline) {
                    Modifier.heightIn(min = 38.dp).padding(horizontal = 4.dp, vertical = 4.dp)
                } else {
                    Modifier
                        .clip(shape)
                        .background(bg)
                        .border(LindoTokens.HairlineWidth, border, shape)
                        .padding(horizontal = 12.dp, vertical = 10.dp)
                },
            )
            .semantics {
                liveRegion = if (kind == LindoStatusKind.ERROR) LiveRegionMode.Assertive else LiveRegionMode.Polite
            },
        verticalAlignment = if (hasDesc) Alignment.Top else Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (busy) {
            LindoSpinner(
                size = 14.dp,
                color = iconTint,
                modifier = if (hasDesc) Modifier.padding(top = 2.dp) else Modifier,
            )
        } else if (icon != null) {
            LindoIcon(
                imageVector = icon,
                size = if (isInline) 15.dp else 16.dp,
                tint = iconTint,
                modifier = if (hasDesc) Modifier.padding(top = 2.dp) else Modifier,
            )
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(if (hasDesc) 2.dp else 0.dp)) {
            Text(
                text = title,
                color = if (isInline && kind == LindoStatusKind.VERIFY) palette.surface.inkSecondary else fg,
                fontSize = if (isInline) lindoMetaSp(12.5f) else lindoReadingSp(14f),
                fontWeight = if (isInline) FontWeight.Normal else FontWeight.Medium,
            )
            if (description != null && description.isNotEmpty()) {
                Text(text = description, color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12f))
            }
        }
        if (!actionLabel.isNullOrEmpty() && onAction != null) {
            if (isInline) {
                Row(
                    modifier = Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onAction)
                        .padding(horizontal = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = actionLabel,
                        color = if (busy) palette.surface.inkSecondary else iconTint,
                        fontSize = lindoMetaSp(12.5f),
                        fontWeight = FontWeight.Medium,
                    )
                    if (!busy) LindoIcon(imageVector = LindoIcons.ChevronRight, size = 13.dp, tint = iconTint)
                }
            } else {
                LindoButton(
                    text = actionLabel,
                    onClick = onAction,
                    size = LindoButtonSize.SM,
                    variant = LindoButtonVariant.TONAL,
                )
            }
        }
        if (onDismiss != null) {
            LindoIconButton(icon = LindoIcons.Close, contentDescription = "关闭提示", size = LindoButtonSize.SM, onClick = onDismiss)
        }
    }
}

private data class Quad(val bg: Color, val border: Color, val fg: Color, val icon: Color)

private fun defaultStatusIcon(kind: LindoStatusKind): ImageVector = when (kind) {
    LindoStatusKind.INFO -> LindoIcons.InfoCircle
    LindoStatusKind.VERIFY -> LindoIcons.ShieldCheck
    LindoStatusKind.WARNING -> LindoIcons.AlertTriangle
    LindoStatusKind.ERROR -> LindoIcons.AlertTriangle
    LindoStatusKind.SUCCESS -> LindoIcons.CheckCircle
}

/** Calm restrained empty state (`LD-EMPTY`). */
@Composable
fun LindoEmptyState(
    title: String,
    modifier: Modifier = Modifier,
    description: String? = null,
    icon: ImageVector? = null,
    compact: Boolean = false,
    action: (@Composable () -> Unit)? = null,
    secondaryAction: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = if (compact) 24.dp else 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (icon != null) {
            LindoIcon(imageVector = icon, size = if (compact) 20.dp else 24.dp, tint = palette.surface.inkTertiary)
        }
        Text(
            text = title,
            color = palette.surface.inkSecondary,
            fontSize = lindoReadingSp(14f),
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.Center,
        )
        if (!description.isNullOrEmpty()) {
            Text(
                text = description,
                color = palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12f),
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 320.dp),
            )
        }
        if (action != null || secondaryAction != null) {
            Row(
                modifier = Modifier.padding(top = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                action?.invoke()
                secondaryAction?.invoke()
            }
        }
    }
}

enum class LindoToastTone { NEUTRAL, SUCCESS, DANGER }

@Immutable
data class LindoToastItem(
    val id: String,
    val message: String,
    val tone: LindoToastTone = LindoToastTone.NEUTRAL,
)

/** Single-line pill toast host (`LD-TOAST`). */
@Composable
fun LindoToastHost(
    toasts: List<LindoToastItem>,
    modifier: Modifier = Modifier,
    onDismiss: ((String) -> Unit)? = null,
) {
    if (toasts.isEmpty()) return
    val palette = LindoTheme.palette
    Column(
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        toasts.forEach { t ->
            val fg = when (t.tone) {
                LindoToastTone.SUCCESS -> palette.semantic.success
                LindoToastTone.DANGER -> palette.semantic.danger
                LindoToastTone.NEUTRAL -> palette.surface.inkPrimary
            }
            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.surface.elevatedSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, CircleShape)
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (t.tone == LindoToastTone.SUCCESS) LindoIcon(LindoIcons.CheckCircle, size = 14.dp, tint = fg)
                if (t.tone == LindoToastTone.DANGER) LindoIcon(LindoIcons.AlertTriangle, size = 14.dp, tint = fg)
                Text(text = t.message, color = fg, fontSize = lindoMetaSp(12.5f), fontWeight = FontWeight.Medium, maxLines = 1)
                if (onDismiss != null) {
                    LindoIconButton(
                        icon = LindoIcons.Close,
                        contentDescription = "关闭通知",
                        size = LindoButtonSize.SM,
                        onClick = { onDismiss(t.id) },
                    )
                }
            }
        }
    }
}

@Immutable
data class LindoBottomOverlaySlot(
    val id: String,
    val priority: Int,
    val content: @Composable () -> Unit,
)

/** Single priority-sorted vertical bottom overlay queue (`LD-OVERLAY-STACK`) preventing bottom bar collisions. */
@Composable
fun LindoBottomOverlayStack(
    slots: List<LindoBottomOverlaySlot>,
    modifier: Modifier = Modifier,
) {
    if (slots.isEmpty()) return
    val ordered = slots.sortedByDescending { it.priority }
    Column(
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        ordered.forEach { slot ->
            Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                slot.content()
            }
        }
    }
}
