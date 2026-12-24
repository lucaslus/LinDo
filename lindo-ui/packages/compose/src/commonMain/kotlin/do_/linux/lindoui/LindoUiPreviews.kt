package do_.linux.lindoui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.forms.LindoRadioGroup
import do_.linux.lindoui.forms.LindoRadioOption
import do_.linux.lindoui.foundations.LindoBrandMark
import do_.linux.lindoui.foundations.LindoThemeProvider
import do_.linux.lindoui.overlays.LindoStatusBanner
import do_.linux.lindoui.overlays.LindoStatusKind
import do_.linux.lindoui.patterns.LindoTopicRow
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.tokens.LindoBrandTheme
import do_.linux.lindoui.tokens.LindoFontScalePreset
import org.jetbrains.compose.ui.tooling.preview.Preview

@Preview
@Composable
private fun LindoUiDarkPreview() {
    LindoThemeProvider(isDark = true, paintCanvasBackground = true) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiLightPreview() {
    LindoThemeProvider(isDark = false, brandTheme = LindoBrandTheme.GEEK_BLUE, paintCanvasBackground = true) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiLightweightMaxFontPreview() {
    LindoThemeProvider(
        isDark = true,
        isLightweight = true,
        fontScale = LindoFontScalePreset.MAXIMUM.scale,
        paintCanvasBackground = true,
    ) {
        LindoPreviewSampleBody()
    }
}

@Preview
@Composable
private fun LindoUiWinterHearthPreview() {
    LindoThemeProvider(
        isDark = true,
        themePackId = "winter_hearth",
        paintCanvasBackground = true,
    ) {
        LindoPreviewSampleBody()
    }
}

@Composable
private fun LindoPreviewSampleBody() {
    Column(
        modifier = Modifier.padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        LindoBrandMark(size = 28.dp, showWordmark = true)
        LindoStatusBanner(
            kind = LindoStatusKind.VERIFY,
            title = "站点安全确认中，验证状态永不标红",
            actionLabel = "立即验证",
            onAction = {},
        )
        LindoTopicRow(
            title = "Lindo UI 多端原生组件库五维审查修复预览",
            authorName = "neo",
            category = "开发调优",
            tags = listOf("开源", "AI"),
            likes = 42,
            replies = 12,
            views = "1.2k",
            timeAgo = "刚刚",
            unread = true,
        )
        LindoRadioGroup(
            options = listOf(
                LindoRadioOption("a", "仅主帖 (#1)", "导出当前话题首楼内容"),
                LindoRadioOption("b", "全部已加载楼层"),
            ),
            selected = "a",
            onSelect = {},
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LindoButton(text = "取消", onClick = {}, variant = LindoButtonVariant.TONAL)
            LindoButton(text = "确认", onClick = {}, variant = LindoButtonVariant.PRIMARY)
        }
    }
}
