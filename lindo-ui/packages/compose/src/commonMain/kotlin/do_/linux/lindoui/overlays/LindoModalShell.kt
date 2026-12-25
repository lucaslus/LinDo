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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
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

enum class LindoModalPadding { DEFAULT, NONE }

/**
 * The ONE canonical centered modal shell (`LD-MODAL`) — replaces raw Material AlertDialog (28.dp):
 * - `md(14.dp)` / lightweight `6.dp` radius, `elevatedSurface`, `0.5.dp` hairline
 * - Supports `padding` (`DEFAULT` / `NONE`), `busy` dismissal guard, `dirtyGuardBanner`, and `expandable` width toggle
 */
@Composable
fun LindoModalShell(
    open: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    icon: ImageVector? = null,
    iconTint: Color? = null,
    size: LindoModalSize = LindoModalSize.STANDARD,
    padding: LindoModalPadding = LindoModalPadding.DEFAULT,
    busy: Boolean = false,
    dirtyGuardBanner: (@Composable () -> Unit)? = null,
    expandable: Boolean = false,
    expanded: Boolean? = null,
    onExpandedChange: ((Boolean) -> Unit)? = null,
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
    var internalExpanded by remember(open) { mutableStateOf(false) }
    val isExpanded = if (expandable) (expanded ?: internalExpanded) else false
    val effectiveMaxWidth = if (isExpanded) LindoTokens.TopicReaderMaxWidth else size.maxWidth
    val effectiveMaxHeight = if (isExpanded) 760.dp else 640.dp
    val hasHeader = !title.isNullOrEmpty() || !subtitle.isNullOrEmpty() || headerActions != null || expandable || !hideCloseButton
    val hasFooter = footer != null || footerLeading != null
    val safeDismiss: () -> Unit = { if (!busy) onDismiss() }

    Dialog(
        onDismissRequest = safeDismiss,
        properties = DialogProperties(
            dismissOnBackPress = !busy && (closeOnEscape ?: defaults.modalCloseOnEscape),
            dismissOnClickOutside = !busy && (closeOnScrim ?: defaults.modalCloseOnScrim),
            usePlatformDefaultWidth = false,
        ),
    ) {
        Column(
            modifier = modifier
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .padding(horizontal = 16.dp, vertical = 20.dp)
                .widthIn(max = effectiveMaxWidth)
                .fillMaxWidth()
                .heightIn(max = effectiveMaxHeight)
                .clip(shape)
                .background(palette.surface.elevatedSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape),
        ) {
            if (hasHeader) {
                ModalHeaderRow(
                    title = title,
                    subtitle = subtitle,
                    icon = icon,
                    iconTint = iconTint,
                    expandable = expandable,
                    isExpanded = isExpanded,
                    onToggleExpand = {
                        val next = !isExpanded
                        if (expanded == null) internalExpanded = next
                        onExpandedChange?.invoke(next)
                    },
                    busy = busy,
                    hideCloseButton = hideCloseButton,
                    headerActions = headerActions,
                    onDismiss = safeDismiss,
                )
                if (showHeaderDivider) LindoDivider(soft = true)
            }
            if (dirtyGuardBanner != null) {
                Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
                    dirtyGuardBanner()
                }
                LindoDivider(soft = true)
            }
            Box(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .fillMaxWidth()
                    .then(if (scrollableContent) Modifier.verticalScroll(rememberScrollState()) else Modifier)
                    .then(
                        if (padding == LindoModalPadding.DEFAULT) Modifier.padding(horizontal = 16.dp, vertical = 12.dp)
                        else Modifier,
                    ),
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
    iconTint: Color?,
    expandable: Boolean,
    isExpanded: Boolean,
    onToggleExpand: () -> Unit,
    busy: Boolean,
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
        if (icon != null) LindoIcon(imageVector = icon, size = 17.dp, tint = iconTint ?: palette.accent)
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
        if (expandable) {
            LindoIconButton(
                icon = if (isExpanded) LindoIcons.Minimize else LindoIcons.Maximize,
                contentDescription = if (isExpanded) "还原弹窗宽度" else "展开弹窗宽度",
                size = LindoButtonSize.SM,
                onClick = onToggleExpand,
            )
        }
        if (!hideCloseButton) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "关闭弹窗",
                size = LindoButtonSize.SM,
                enabled = !busy,
                onClick = onDismiss,
            )
        }
    }
}

/**
 * Standard confirmation dialog (`LD-CONFIRM`) built on `LindoModalShell(COMPACT)`:
 * Supports 3-button `alternateLabel`/`onAlternate`, inline `errorText`, `titleAction`, and `busy` loading guard.
 */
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
    alternateLabel: String? = null,
    onAlternate: (() -> Unit)? = null,
    errorText: String? = null,
    titleAction: (@Composable RowScope.() -> Unit)? = null,
    hideCancel: Boolean = false,
    destructive: Boolean = false,
    loading: Boolean = false,
    testTag: String? = null,
    extraContent: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    LindoModalShell(
        open = open,
        onDismiss = onDismiss,
        title = title,
        icon = icon,
        size = LindoModalSize.COMPACT,
        busy = loading,
        headerActions = titleAction,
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
            if (!alternateLabel.isNullOrEmpty() && onAlternate != null) {
                LindoButton(
                    text = alternateLabel,
                    onClick = onAlternate,
                    variant = LindoButtonVariant.GHOST,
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
            if (!errorText.isNullOrEmpty()) {
                LindoStatusBanner(
                    kind = LindoStatusKind.ERROR,
                    variant = LindoStatusVariant.INLINE,
                    title = errorText,
                )
            }
            extraContent?.invoke()
        }
    }
}
