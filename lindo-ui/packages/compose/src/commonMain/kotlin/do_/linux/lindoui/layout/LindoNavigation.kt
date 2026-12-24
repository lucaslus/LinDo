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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoChromeSp
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoTabItem<T>(
    val value: T,
    val label: String,
    val icon: ImageVector? = null,
    val badge: String? = null,
    val enabled: Boolean = true,
)

/** Editorial channel tabs (`LD-TABS`) with hairline bottom divider and accent indicator. */
@Composable
fun <T> LindoTabs(
    items: List<LindoTabItem<T>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    trailing: (@Composable () -> Unit)? = null,
    showDivider: Boolean = true,
) {
    val palette = LindoTheme.palette
    Column(modifier = modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(
                modifier = Modifier.weight(1f).horizontalScroll(rememberScrollState()),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items.forEach { item ->
                    val active = item.value == selected
                    Column(
                        modifier = Modifier
                            .heightIn(min = LindoTokens.MobileMinHitTarget)
                            .clickable(enabled = item.enabled, role = Role.Tab) { onSelect(item.value) }
                            .alpha(if (item.enabled) 1f else 0.45f)
                            .padding(horizontal = 10.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Row(
                            modifier = Modifier.padding(top = 10.dp, bottom = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp),
                        ) {
                            if (item.icon != null) {
                                LindoIcon(
                                    imageVector = item.icon,
                                    size = 14.dp,
                                    tint = if (active) palette.surface.inkPrimary else palette.surface.inkSecondary,
                                )
                            }
                            Text(
                                text = item.label,
                                color = if (active) palette.surface.inkPrimary else palette.surface.inkSecondary,
                                fontSize = lindoChromeSp(14f),
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                maxLines = 1,
                            )
                            if (!item.badge.isNullOrEmpty()) {
                                Text(
                                    text = item.badge,
                                    color = if (active) palette.accent else palette.surface.inkTertiary,
                                    fontSize = lindoMetaSp(11.5f),
                                )
                            }
                        }
                        Box(
                            modifier = Modifier
                                .width(20.dp)
                                .height(2.dp)
                                .clip(RoundedCornerShape(topStart = 2.dp, topEnd = 2.dp))
                                .background(if (active) palette.accent else palette.surface.canvas.copy(alpha = 0f)),
                        )
                    }
                }
            }
            if (trailing != null) trailing()
        }
        if (showDivider) LindoDivider(soft = true)
    }
}

/** Responsive master-detail split pane (`LD-SPLIT`) for foldables / tablets / wide screens. */
@Composable
fun LindoSplitPane(
    list: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    rail: (@Composable () -> Unit)? = null,
    detail: (@Composable () -> Unit)? = null,
    listWidth: Dp = 340.dp,
) {
    val palette = LindoTheme.palette
    Row(modifier = modifier.fillMaxWidth().background(palette.surface.canvas)) {
        if (rail != null) {
            Box(modifier = Modifier.fillMaxHeight().background(palette.surface.navBarSurface)) {
                rail()
            }
            LindoDivider(vertical = true)
        }
        Box(
            modifier = Modifier
                .then(if (detail != null) Modifier.width(listWidth) else Modifier.weight(1f))
                .fillMaxHeight()
                .background(palette.surface.feedSurface),
        ) {
            list()
        }
        if (detail != null) {
            LindoDivider(vertical = true)
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .background(palette.surface.canvas),
            ) {
                detail()
            }
        }
    }
}

/**
 * STRICT GLASS ALLOWLIST CARRIER (`LD-GLASS-BAR`):
 * ONLY for floating mobile bottom navigation, floating reader quick-nav pill, or floating refresh/scroll-top ball.
 * Automatically renders solid elevatedSurface in lightweight mode or when `reduceMotion = true`.
 */
@Composable
fun LindoFloatingGlassBar(
    modifier: Modifier = Modifier,
    content: @Composable RowScope.() -> Unit,
) {
    val palette = LindoTheme.palette
    val reduceMotion = LindoTheme.reduceMotion
    val bgAlpha = if (palette.isLightweight || reduceMotion) 1f else 0.88f
    Row(
        modifier = modifier
            .clip(CircleShape)
            .background(palette.surface.elevatedSurface.copy(alpha = bgAlpha))
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, CircleShape)
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        content = content,
    )
}
