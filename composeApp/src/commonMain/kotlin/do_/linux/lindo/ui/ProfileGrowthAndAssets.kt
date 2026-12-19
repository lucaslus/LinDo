package do_.linux.lindo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.copy.LinDoMessagesCopy
import do_.linux.lindo.ui.components.LinDoIcons

internal const val PROFILE_CONNECT_URL = "https://connect.linux.do/"
internal const val PROFILE_CREDIT_URL = "https://credit.linux.do/"
internal const val PROFILE_CDK_URL = "https://cdk.linux.do/"

/**
 * Unified Profile row title for Connect/trust-level progress (`LD-127` / `#43`).
 * Surfaces explicit upgrade progress copy for `Lv.0` and `Lv.1` members while preserving
 * `Connect 保级与成长` for `Lv.2+` and unknown/guest states.
 */
internal fun resolveConnectGrowthRowTitle(trustLevel: Int?): String =
    if (trustLevel != null && trustLevel in 0..1) {
        "升级与成长 · Lv.${trustLevel}→Lv.${trustLevel + 1} 进度"
    } else {
        LinDoMessagesCopy.ROW_CONNECT_GROWTH.text
    }

@Composable
internal fun ProfileAssetQuickRow(
    onOpenConnect: () -> Unit,
    onOpenCredit: () -> Unit,
    onOpenCdk: () -> Unit,
    modifier: Modifier = Modifier
) {
    val palette = LocalPalette.current
    val chipShape = if (palette.isLightweight) RectangleShape else RoundedCornerShape(10.dp)
    Row(
        modifier = modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        val items = listOf(
            Triple("Connect", "profile_asset_connect", Triple(LinDoIcons.ShieldCheck, Color(0xFF3B82F6), onOpenConnect)),
            Triple("Credit 积分", "profile_asset_credit", Triple(LinDoIcons.Coins, Color(0xFFF59E0B), onOpenCredit)),
            Triple("CDK", "profile_asset_cdk", Triple(LinDoIcons.Gift, Color(0xFFEC4899), onOpenCdk))
        )
        items.forEach { (label, tag, meta) ->
            val (iconVec, tint, onClick) = meta
            Row(
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = 36.dp)
                    .testTag(tag)
                    .clip(chipShape)
                    .background(palette.subtleSurface)
                    .border(0.5.dp, palette.hairline, chipShape)
                    .pointerHoverIcon(PointerIcon.Hand)
                    .clickable(role = Role.Button, onClick = onClick)
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(
                    imageVector = iconVec,
                    contentDescription = null,
                    modifier = Modifier.size(14.5.dp),
                    tint = tint
                )
                Text(
                    text = label,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.inkPrimary,
                    maxLines = 1,
                    softWrap = false,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}
