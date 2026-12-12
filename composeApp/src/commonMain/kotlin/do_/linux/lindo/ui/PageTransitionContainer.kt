package do_.linux.lindo.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier

/**
 * 移动端主页面与帖子详情页之间的平滑过渡容器（论坛 #287）：
 * - 独立 Composable 文件封装，避免增加主界面方法字节码寄存器数量
 * - 轻量主题或关闭动画时零开销瞬切
 */
@Composable
internal fun MobileDetailTransitionHost(
    showingDetail: Boolean,
    detailKey: Any?,
    enableAnimations: Boolean,
    detailContent: @Composable () -> Unit,
    mainContent: @Composable () -> Unit
) {
    val palette = LocalPalette.current
    val animate = enableAnimations && LocalLinDoAnimations.current && !palette.isLightweight
    val targetState = if (showingDetail) Pair(true, detailKey) else Pair(false, null)

    AnimatedContent(
        targetState = targetState,
        modifier = Modifier.fillMaxSize(),
        transitionSpec = {
            if (!animate) {
                EnterTransition.None togetherWith ExitTransition.None
            } else if (!initialState.first && targetState.first) {
                (slideInHorizontally(tween(210)) { fullWidth -> fullWidth / 6 } + fadeIn(tween(190)))
                    .togetherWith(fadeOut(tween(140)))
            } else if (initialState.first && !targetState.first) {
                fadeIn(tween(175))
                    .togetherWith(slideOutHorizontally(tween(190)) { fullWidth -> fullWidth / 6 } + fadeOut(tween(150)))
            } else {
                fadeIn(tween(160)) togetherWith fadeOut(tween(120))
            }
        },
        label = "mobile_detail_transition"
    ) { (isDetail, _) ->
        if (isDetail) {
            detailContent()
        } else {
            mainContent()
        }
    }
}
