package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Editorial flat hairline list row (`LD-LIST-ROW`) — zero boxed cards, optional selected rail & unread tint,
 * shorthand `title`/`description?` or custom `content`, auto-centered when single-line.
 */
@Composable
fun LindoListRow(
    modifier: Modifier = Modifier,
    title: String? = null,
    description: String? = null,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    alignTop: Boolean = false,
    dense: Boolean = false,
    selected: Boolean = false,
    unread: Boolean = false,
    showDivider: Boolean = true,
    dividerInsetStart: Dp = 0.dp,
    enabled: Boolean = true,
    testTag: String? = null,
    onClick: (() -> Unit)? = null,
    content: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val bg = when {
        selected -> palette.surface.selectedRowBg
        unread -> palette.accent.copy(alpha = palette.semantic.unreadRowTintAlpha)
        else -> Color.Transparent
    }
    val hasDesc = !description.isNullOrEmpty()

    Column(modifier = modifier.fillMaxWidth().then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .background(bg)
                .then(
                    if (onClick != null) {
                        Modifier.clickable(enabled = enabled, role = Role.Button, onClick = onClick)
                    } else {
                        Modifier
                    },
                )
                .alpha(if (enabled) 1f else 0.45f),
        ) {
            if (selected) {
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .padding(vertical = 8.dp)
                        .width(2.5.dp)
                        .fillMaxHeight()
                        .clip(RoundedCornerShape(topEnd = 2.dp, bottomEnd = 2.dp))
                        .background(palette.accent),
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = if (dense) LindoTokens.MobileMinHitTarget else LindoTokens.SettingRowMinHeight)
                    .padding(horizontal = LindoTokens.PageHorizontalPadding, vertical = if (dense) 8.dp else 12.dp),
                verticalAlignment = if (alignTop) Alignment.Top else Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (leading != null) leading()
                Box(modifier = Modifier.weight(1f)) {
                    if (content != null) {
                        content()
                    } else {
                        Column(verticalArrangement = Arrangement.spacedBy(if (hasDesc) 2.dp else 0.dp)) {
                            if (!title.isNullOrEmpty()) {
                                Text(
                                    text = title,
                                    color = palette.surface.inkPrimary,
                                    fontSize = lindoReadingSp(15f),
                                    fontWeight = FontWeight.Medium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            if (description != null && description.isNotEmpty()) {
                                Text(
                                    text = description,
                                    color = palette.surface.inkTertiary,
                                    fontSize = lindoMetaSp(12f),
                                )
                            }
                        }
                    }
                }
                if (trailing != null) trailing()
            }
        }
        if (showDivider) LindoDivider(soft = true, insetStart = dividerInsetStart)
    }
}

enum class LindoSectionHeaderSize { COMPACT, TITLE }
enum class LindoSectionHeaderDensity { DEFAULT, COMPACT }

/** Section header (`LD-SECTION`) with optional icon, count, subtitle, trailing action, compact density & divider. */
@Composable
fun LindoSectionHeader(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector? = null,
    count: String? = null,
    size: LindoSectionHeaderSize = LindoSectionHeaderSize.COMPACT,
    density: LindoSectionHeaderDensity = LindoSectionHeaderDensity.DEFAULT,
    showDivider: Boolean = false,
    testTag: String? = null,
    action: (@Composable () -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val hasSub = !subtitle.isNullOrEmpty()
    val isCompactDensity = density == LindoSectionHeaderDensity.COMPACT
    val titleColor = when {
        size == LindoSectionHeaderSize.TITLE -> palette.surface.inkPrimary
        isCompactDensity -> palette.surface.inkTertiary
        else -> palette.surface.inkSecondary
    }
    val titleFontSize = when {
        size == LindoSectionHeaderSize.TITLE -> lindoReadingSp(17f)
        isCompactDensity -> lindoMetaSp(12f)
        else -> lindoMetaSp(12.5f)
    }
    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(
                    start = LindoTokens.PageHorizontalPadding,
                    end = LindoTokens.PageHorizontalPadding,
                    top = 10.dp,
                    bottom = if (isCompactDensity) 4.dp else 10.dp,
                ),
            verticalAlignment = if (hasSub) Alignment.Top else Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (icon != null) {
                        LindoIcon(
                            imageVector = icon,
                            size = if (size == LindoSectionHeaderSize.TITLE) 16.dp else 14.dp,
                            tint = palette.accent,
                        )
                    }
                    Text(
                        text = title,
                        color = titleColor,
                        fontSize = titleFontSize,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!count.isNullOrEmpty()) {
                        Text(text = count, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                    }
                }
                if (subtitle != null && subtitle.isNotEmpty()) {
                    Text(text = subtitle, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                }
            }
            if (action != null) action()
        }
        if (showDivider) LindoDivider(soft = true)
    }
}
