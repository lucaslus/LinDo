package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoModalSize(val maxWidth: Dp) {
    COMPACT(LindoTokens.ModalCompactMaxWidth),
    STANDARD(LindoTokens.ModalStandardMaxWidth),
    WIDE(720.dp),
    SEARCH(LindoTokens.ModalSearchMaxWidth),
}

/**
 * The ONE canonical centered modal shell (`LD-MODAL`) — replaces raw Material AlertDialog (28.dp):
 * - `md(14.dp)` / lightweight `6.dp` radius, `elevatedSurface`, `0.5.dp` hairline
 * - Elastic content height up to `640.dp` (never dead empty black voids)
 */
@Composable
fun LindoModalShell(
    open: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    icon: ImageVector? = null,
    size: LindoModalSize = LindoModalSize.STANDARD,
    closeOnScrim: Boolean? = null,
    closeOnEscape: Boolean? = null,
    hideCloseButton: Boolean = false,
    showHeaderDivider: Boolean = true,
    showFooterDivider: Boolean = true,
    /** Set `false` when embedding a `LazyColumn`/`LazyRow` inside the modal body. */
    scrollableContent: Boolean = true,
    testTag: String? = null,
    headerActions: (@Composable RowScope.() -> Unit)? = null,
    footerLeading: (@Composable () -> Unit)? = null,
    footer: (@Composable RowScope.() -> Unit)? = null,
    content: @Composable () -> Unit,
) {
    if (!open) return
    val palette = LindoTheme.palette
    val defaults = LindoTheme.defaults
    val shape = palette.shape(LindoRadiusToken.MD)
    val hasHeader = !title.isNullOrEmpty() || !subtitle.isNullOrEmpty() || headerActions != null || !hideCloseButton
    val hasFooter = footer != null || footerLeading != null

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            dismissOnBackPress = closeOnEscape ?: defaults.modalCloseOnEscape,
            dismissOnClickOutside = closeOnScrim ?: defaults.modalCloseOnScrim,
            usePlatformDefaultWidth = false,
        ),
    ) {
        Column(
            modifier = modifier
                .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
                .padding(horizontal = 16.dp, vertical = 20.dp)
                .widthIn(max = size.maxWidth)
                .fillMaxWidth()
                .heightIn(max = 640.dp)
                .clip(shape)
                .background(palette.surface.elevatedSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
        ) {
            if (hasHeader) {
                ModalHeaderRow(
                    title = title,
                    subtitle = subtitle,
                    icon = icon,
                    hideCloseButton = hideCloseButton,
                    headerActions = headerActions,
                    onDismiss = onDismiss,
                )
                if (showHeaderDivider) LindoDivider(soft = true)
            }
            Box(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .fillMaxWidth()
                    .then(if (scrollableContent) Modifier.verticalScroll(rememberScrollState()) else Modifier)
                    .padding(horizontal = 16.dp, vertical = 12.dp),
            ) {
                content()
            }
            if (hasFooter) {
                if (showFooterDivider) LindoDivider(soft = true)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Box(modifier = Modifier.weight(1f, fill = false)) {
                        footerLeading?.invoke()
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        footer?.invoke(this)
                    }
                }
            }
        }
    }
}

@Composable
private fun ModalHeaderRow(
    title: String?,
    subtitle: String?,
    icon: ImageVector?,
    hideCloseButton: Boolean,
    headerActions: (@Composable RowScope.() -> Unit)?,
    onDismiss: () -> Unit,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (icon != null) LindoIcon(imageVector = icon, size = 17.dp, tint = palette.accent)
        Column(modifier = Modifier.weight(1f)) {
            if (!title.isNullOrEmpty()) {
                Text(
                    text = title,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(17f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (!subtitle.isNullOrEmpty()) {
                Text(
                    text = subtitle,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(12f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        headerActions?.invoke(this)
        if (!hideCloseButton) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "关闭弹窗",
                size = LindoButtonSize.SM,
                onClick = onDismiss,
            )
        }
    }
}

/** Standard confirmation dialog (`LD-CONFIRM`) built on `LindoModalShell(COMPACT)`. */
@Composable
fun LindoConfirmDialog(
    open: Boolean,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit,
    title: String,
    description: String? = null,
    icon: ImageVector? = null,
    confirmLabel: String = "确认",
    cancelLabel: String = "取消",
    hideCancel: Boolean = false,
    destructive: Boolean = false,
    loading: Boolean = false,
    testTag: String? = null,
    extraContent: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    LindoModalShell(
        open = open,
        onDismiss = { if (!loading) onDismiss() },
        title = title,
        icon = icon,
        size = LindoModalSize.COMPACT,
        testTag = testTag,
        footer = {
            if (!hideCancel) {
                LindoButton(
                    text = cancelLabel,
                    onClick = onDismiss,
                    variant = LindoButtonVariant.TONAL,
                    enabled = !loading,
                )
            }
            LindoButton(
                text = confirmLabel,
                onClick = onConfirm,
                variant = if (destructive) LindoButtonVariant.DANGER_SOLID else LindoButtonVariant.PRIMARY,
                loading = loading,
            )
        },
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (!description.isNullOrEmpty()) {
                Text(
                    text = description,
                    color = palette.surface.inkSecondary,
                    fontSize = lindoReadingSp(14f),
                    lineHeight = lindoReadingSp(21f),
                )
            }
            extraContent?.invoke()
        }
    }
}
