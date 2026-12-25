package do_.linux.lindoui.overlays

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoNewItemsDirection { UP, DOWN }
enum class LindoNewItemsTone { ACCENT, NEUTRAL }

/**
 * Floating "New messages / N new topics / Jump to latest" pill (`LD-NEW-ITEMS-PILL`, fixes `LD-224`):
 * - Solid `elevatedSurface` + `0.5.dp hairline` (ZERO glass blur per Redline #6)
 * - Supports explicit `bottomClearance` & fits cleanly inside `LindoBottomOverlayStack`
 * - Main action and optional `onDismiss` are strict sibling `>= 44.dp x 44.dp` targets
 */
@Composable
fun LindoNewItemsPill(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    visible: Boolean = true,
    count: Int? = null,
    direction: LindoNewItemsDirection = LindoNewItemsDirection.UP,
    tone: LindoNewItemsTone = LindoNewItemsTone.ACCENT,
    bottomClearance: Dp = 0.dp,
    onDismiss: (() -> Unit)? = null,
    testTag: String? = null,
) {
    if (!visible) return
    val palette = LindoTheme.palette
    val pillShape = if (palette.isLightweight) RectangleShape else CircleShape
    val accentFg = if (tone == LindoNewItemsTone.ACCENT) palette.accent else palette.surface.inkPrimary
    val borderColor = if (tone == LindoNewItemsTone.ACCENT) palette.accent.copy(alpha = 0.38f) else palette.surface.hairline
    val arrowIcon = if (direction == LindoNewItemsDirection.UP) LindoIcons.ChevronUp else LindoIcons.ChevronDown

    Box(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .padding(bottom = bottomClearance.coerceAtLeast(0.dp)),
        contentAlignment = Alignment.Center,
    ) {
        val pillBg = palette.surface.elevatedSurface
        val isLightweight = palette.isLightweight
        Row(
            modifier = Modifier
                .drawBehind {
                    val pillH = 34.dp.toPx().coerceAtMost(size.height)
                    val top = (size.height - pillH) / 2f
                    val radius = if (isLightweight) 0f else pillH / 2f
                    drawRoundRect(
                        color = pillBg,
                        topLeft = Offset(0f, top),
                        size = Size(size.width, pillH),
                        cornerRadius = CornerRadius(radius, radius),
                    )
                    drawRoundRect(
                        color = borderColor,
                        topLeft = Offset(0f, top),
                        size = Size(size.width, pillH),
                        cornerRadius = CornerRadius(radius, radius),
                        style = Stroke(width = LindoTokens.HairlineWidth.toPx()),
                    )
                },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.action") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(pillShape)
                    .clickable(role = Role.Button, onClick = onClick)
                    .padding(start = 14.dp, end = if (onDismiss != null) 8.dp else 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                LindoIcon(imageVector = arrowIcon, contentDescription = null, size = 14.dp, tint = accentFg)
                Text(
                    text = label,
                    color = accentFg,
                    style = TextStyle(
                        fontSize = lindoMetaSp(12.5f),
                        fontWeight = FontWeight.SemiBold,
                        fontFeatureSettings = "tnum",
                    ),
                    maxLines = 1,
                    softWrap = false,
                )
                if (count != null && count > 0) {
                    LindoBadge(kind = LindoBadgeKind.COUNT, count = count)
                }
            }
            if (onDismiss != null) {
                Box(
                    modifier = Modifier
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.dismiss") else Modifier)
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(pillShape)
                        .clickable(role = Role.Button, onClick = onDismiss)
                        .semantics { contentDescription = "关闭提示" },
                    contentAlignment = Alignment.Center,
                ) {
                    LindoIcon(imageVector = LindoIcons.Close, contentDescription = null, size = 13.dp, tint = palette.surface.inkTertiary)
                }
            }
        }
    }
}
