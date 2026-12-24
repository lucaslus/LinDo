// @contract
// Owned state:    UI-scoped Compose remember/state (LinDoScaledPopupContent, LinDoPrimaryButton)
// Inputs/Events:  same package do_.linux.lindo.ui
// Forbidden:      adding business/network policy logic inside UI composables; keep <60KB bytecode per @Composable
// Log tag:        [ui.primitives]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ui.components

import do_.linux.lindo.ui.*
import do_.linux.lindo.ui.theme.*
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.copy.*
import do_.linux.lindo.core.compose.*
import lindo.composeapp.generated.resources.*

@Composable
internal fun LinDoScaledPopupContent(content: @Composable () -> Unit) {
    val current = LocalDensity.current
    val targetFontScale = LocalTargetFontScale.current
    val adjusted = remember(current.density, targetFontScale) {
        Density(density = current.density, fontScale = targetFontScale)
    }
    CompositionLocalProvider(LocalDensity provides adjusted, content = content)
}

@Composable
internal fun LinDoPrimaryButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    busy: Boolean = false,
    busyLabel: String = label,
    leadingIcon: ImageVector? = null
) {
    val palette = LocalPalette.current
    val active = enabled && !busy
    val bg = if (active || busy) palette.publishBtnBg else palette.subtleSurface
    val fg = if (active || busy) palette.publishBtnContent else palette.inkTertiary.copy(alpha = 0.55f)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(46.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(bg)
            .clickable(enabled = active, onClick = onClick)
            .padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center
    ) {
        if (busy) {
            LinDoBusyButtonLabel(busy = true, busyLabel = busyLabel, label = label, color = fg)
        } else {
            if (leadingIcon != null) {
                Icon(
                    imageVector = leadingIcon,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp),
                    tint = fg
                )
                Spacer(modifier = Modifier.width(8.dp))
            }
            Text(
                text = label,
                fontSize = 14.5.sp,
                fontWeight = FontWeight.Bold,
                color = fg,
                maxLines = 1
            )
        }
    }
}

