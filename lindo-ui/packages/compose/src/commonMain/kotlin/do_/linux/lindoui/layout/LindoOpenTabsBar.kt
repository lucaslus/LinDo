package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoOpenTabItem(
    val id: String,
    val title: String,
    val subtitle: String? = null,
    val icon: ImageVector? = null,
    val iconName: String? = null,
    val unread: Boolean = false,
    val pinned: Boolean = false,
    val closable: Boolean = !pinned,
)

/**
 * Multi-document open tabs strip (`LD-OPEN-TABS`) distinct from channel `LindoTabs`:
 * - Matches real Lindo pill tabs (`CircleShape`, `RectangleShape` lightweight) with active `accent @ 55%` border
 *   and `accent @ 11%` wash (zero bottom underline)
 * - Compact hairline pill `"关闭全部"` action (`>= 44×44.dp` hit target)
 * - Strict sibling select & close buttons (`>= 44×44.dp`, zero nested clickables) + `Cmd/Ctrl+W` close
 */
@Composable
fun LindoOpenTabsBar(
    items: List<LindoOpenTabItem>,
    activeId: String,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    onClose: ((String) -> Unit)? = null,
    onCloseAll: (() -> Unit)? = null,
    closeAllLabel: String = "关闭全部",
    enableShortcutClose: Boolean = true,
    draggableRegion: Boolean = false,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    ariaLabel: String = "已打开标签页",
    testTag: String? = null,
) {
    if (items.isEmpty()) return
    val palette = LindoTheme.palette
    val scrollState = rememberScrollState()
    @Suppress("UNUSED_VARIABLE")
    val dragRegionHint = draggableRegion

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .background(palette.surface.navBarSurface)
            .semantics { contentDescription = ariaLabel }
            .onPreviewKeyEvent { keyEvent ->
                if (
                    enableShortcutClose &&
                    onClose != null &&
                    keyEvent.type == KeyEventType.KeyDown &&
                    keyEvent.key == Key.W &&
                    (keyEvent.isCtrlPressed || keyEvent.isMetaPressed)
                ) {
                    val activeTab = items.firstOrNull { it.id == activeId }
                    if (activeTab != null && activeTab.closable) {
                        onClose(activeTab.id)
                        true
                    } else {
                        false
                    }
                } else {
                    false
                }
            },
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .horizontalScroll(scrollState),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                items.forEach { tab ->
                    OpenTabCell(
                        tab = tab,
                        active = tab.id == activeId,
                        onSelect = { onSelect(tab.id) },
                        onClose = if (tab.closable && onClose != null) ({ onClose(tab.id) }) else null,
                        testTag = testTag?.let { "$it.tab.${tab.id}" },
                    )
                }
            }

            if (onCloseAll != null && items.size >= 2 && items.any { it.closable }) {
                OpenTabsCloseAllPill(
                    label = closeAllLabel,
                    onClick = onCloseAll,
                    testTag = testTag?.let { "$it.closeAll" },
                )
            }
            if (trailing != null) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    content = trailing,
                )
            }
        }
        LindoDivider(soft = true)
    }
}

@Composable
private fun OpenTabsCloseAllPill(
    label: String,
    onClick: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val pillShape = if (palette.isLightweight) RectangleShape else CircleShape
    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(pillShape)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .heightIn(min = 30.dp)
                .clip(pillShape)
                .background(palette.surface.subtleSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, pillShape)
                .padding(horizontal = 10.dp, vertical = 5.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12f),
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

@Composable
private fun OpenTabCell(
    tab: LindoOpenTabItem,
    active: Boolean,
    onSelect: () -> Unit,
    onClose: (() -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val pillShape = if (palette.isLightweight) RectangleShape else CircleShape
    val bg = if (active) palette.accent.copy(alpha = 0.11f) else palette.surface.subtleSurface
    val borderColor = if (active) palette.accent.copy(alpha = 0.55f) else palette.surface.hairline
    val borderWidth = if (active) 0.75.dp else LindoTokens.HairlineWidth
    val fg = if (active) palette.accent else palette.surface.inkSecondary

    Row(
        modifier = Modifier
            .clip(pillShape)
            .background(bg)
            .border(borderWidth, borderColor, pillShape),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
                .widthIn(min = LindoTokens.MobileMinHitTarget, max = 188.dp)
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .clickable(role = Role.Tab, onClick = onSelect)
                .semantics { selected = active }
                .padding(start = 12.dp, end = if (onClose != null) 4.dp else 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            if (tab.pinned) {
                LindoIcon(imageVector = LindoIcons.PinFilled, contentDescription = null, size = 12.dp, tint = palette.accent)
            } else if (tab.icon != null) {
                LindoIcon(imageVector = tab.icon, contentDescription = null, size = 13.dp, tint = fg)
            } else if (!tab.iconName.isNullOrBlank()) {
                LindoIcon(name = tab.iconName, contentDescription = null, size = 13.dp, tint = fg)
            }
            if (tab.unread) {
                LindoBadge(kind = LindoBadgeKind.DOT)
            }
            Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text(
                    text = tab.title,
                    color = fg,
                    fontSize = lindoMetaSp(12.5f),
                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (!tab.subtitle.isNullOrBlank()) {
                    Text(
                        text = tab.subtitle,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(10.5f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        if (onClose != null) {
            Box(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.close") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button, onClick = onClose)
                    .semantics { contentDescription = "关闭 ${tab.title}" },
                contentAlignment = Alignment.Center,
            ) {
                LindoIcon(imageVector = LindoIcons.Close, contentDescription = null, size = 13.dp, tint = palette.surface.inkTertiary)
            }
        }
    }
}
