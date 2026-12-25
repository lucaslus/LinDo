package do_.linux.lindoui.layout

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoTheme

/**
 * Canonical full-screen sub-page shell (`LD-FULLSCREEN-PAGE`):
 * Unifies status-bar/navigation-bar safe-area insets, optional IME avoidance, built-in `LindoPageTopBar`,
 * and sticky footer across mobile sub-pages while remaining 100% KMP `commonMain` pure.
 */
@Composable
fun LindoFullScreenPage(
    modifier: Modifier = Modifier,
    title: String? = null,
    subtitle: String? = null,
    onBack: (() -> Unit)? = null,
    backLabel: String = "返回",
    topBar: (@Composable () -> Unit)? = null,
    topBarTrailing: (@Composable RowScope.() -> Unit)? = null,
    footer: (@Composable () -> Unit)? = null,
    containerColor: Color? = null,
    imePadding: Boolean = true,
    showTopBarDivider: Boolean = true,
    testTag: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val palette = LindoTheme.palette
    val resolvedBg = containerColor ?: palette.surface.canvas
    val hasBuiltInTopBar = topBar == null &&
        (!title.isNullOrEmpty() || !subtitle.isNullOrEmpty() || onBack != null || topBarTrailing != null)

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxSize()
            .background(resolvedBg)
            .windowInsetsPadding(WindowInsets.statusBars)
            .then(if (imePadding) Modifier.windowInsetsPadding(WindowInsets.ime) else Modifier)
            .windowInsetsPadding(WindowInsets.navigationBars),
    ) {
        when {
            topBar != null -> topBar()
            hasBuiltInTopBar -> LindoPageTopBar(
                title = title,
                subtitle = subtitle,
                onBack = onBack,
                backLabel = backLabel,
                trailing = topBarTrailing,
                showDivider = showTopBarDivider,
            )
        }
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
            content = content,
        )
        if (footer != null) {
            LindoDivider(soft = true)
            Box(modifier = Modifier.fillMaxWidth()) {
                footer()
            }
        }
    }
}
