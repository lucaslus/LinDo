package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoIconButtonTone
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.roundToInt

@Immutable
data class LindoChatReplyPreview(
    val authorName: String,
    val excerpt: String,
    val onJump: (() -> Unit)? = null,
)

enum class LindoChatMessageStatus { SENDING, SENT, FAILED }

/**
 * Chat message bubble (`LD-CHAT-BUBBLE`):
 * - Continuous message grouping (`groupedWithPrevious`), optional hairline `dateSeparator`
 * - Subtle tail corner (`radius.xs` on sender's leading top corner, `radius.md` elsewhere; sharp in lightweight mode)
 * - Left-swipe horizontal reply gesture (`>= 48.dp` threshold) + strict sibling reply/retry/action controls (`>= 44.dp`)
 */
@Composable
fun LindoChatBubble(
    modifier: Modifier = Modifier,
    isOwn: Boolean = false,
    senderName: String? = null,
    senderAvatar: String? = null,
    avatarContent: (@Composable (Modifier) -> Unit)? = null,
    timestamp: String? = null,
    groupedWithPrevious: Boolean = false,
    dateSeparator: String? = null,
    replyPreview: LindoChatReplyPreview? = null,
    status: LindoChatMessageStatus = LindoChatMessageStatus.SENT,
    onRetry: (() -> Unit)? = null,
    onReply: (() -> Unit)? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
    testTag: String? = null,
    content: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val density = LocalDensity.current
    val swipeThresholdPx = with(density) { 48.dp.toPx() }
    var swipeOffsetPx by remember { mutableFloatStateOf(0f) }
    val latestOnReply by rememberUpdatedState(onReply)
    @Suppress("UNUSED_VARIABLE")
    val avatarUrlMeta = senderAvatar

    val bubbleShape = if (palette.isLightweight) {
        RectangleShape
    } else {
        RoundedCornerShape(
            topStart = if (isOwn) 13.dp else 4.dp,
            topEnd = if (isOwn) 4.dp else 13.dp,
            bottomEnd = 13.dp,
            bottomStart = 13.dp,
        )
    }
    val bubbleBg = palette.surface.subtleSurface
    val ownOverlay = if (isOwn) palette.accent.copy(alpha = 0.14f) else androidx.compose.ui.graphics.Color.Transparent

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .padding(top = if (groupedWithPrevious) 4.dp else 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (!dateSeparator.isNullOrBlank()) {
            ChatDateSeparator(label = dateSeparator)
        }

        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val bubbleMaxWidth = minOf(520.dp, maxWidth * 0.82f)
            if (swipeOffsetPx < -12f && onReply != null) {
                LindoIcon(
                    imageVector = LindoIcons.Reply,
                    size = 16.dp,
                    tint = palette.surface.inkSecondary,
                    modifier = Modifier.align(Alignment.CenterEnd).padding(end = 8.dp),
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(
                        if (onReply != null) {
                            Modifier.pointerInput(swipeThresholdPx) {
                                detectHorizontalDragGestures(
                                    onDragCancel = { swipeOffsetPx = 0f },
                                    onDragEnd = {
                                        if (swipeOffsetPx <= -swipeThresholdPx) {
                                            latestOnReply?.invoke()
                                        }
                                        swipeOffsetPx = 0f
                                    },
                                    onHorizontalDrag = { change, dragAmount ->
                                        if (dragAmount < 0f || swipeOffsetPx < 0f) {
                                            change.consume()
                                            swipeOffsetPx = (swipeOffsetPx + dragAmount).coerceIn(-swipeThresholdPx * 1.25f, 0f)
                                        }
                                    },
                                )
                            }
                        } else {
                            Modifier
                        },
                    )
                    .offset { IntOffset(swipeOffsetPx.roundToInt(), 0) },
                horizontalArrangement = if (isOwn) Arrangement.End else Arrangement.Start,
                verticalAlignment = Alignment.Top,
            ) {
                if (!isOwn) {
                    if (!groupedWithPrevious && !senderName.isNullOrBlank()) {
                        LindoAvatar(
                            name = senderName,
                            username = senderName,
                            size = 32.dp,
                            imageContent = avatarContent,
                        )
                    } else {
                        Spacer(modifier = Modifier.width(32.dp))
                    }
                    Spacer(modifier = Modifier.width(8.dp))
                }

                if (isOwn) {
                    ChatBubbleStatusControls(
                        status = status,
                        onRetry = onRetry,
                        onReply = onReply,
                        actions = actions,
                        testTag = testTag,
                    )
                }

                Column(
                    modifier = Modifier
                        .widthIn(max = bubbleMaxWidth)
                        .clip(bubbleShape)
                        .background(bubbleBg)
                        .background(ownOverlay)
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (!isOwn && !groupedWithPrevious && !senderName.isNullOrBlank()) {
                        Text(
                            text = senderName,
                            color = palette.surface.inkPrimary,
                            fontSize = lindoMetaSp(12.5f),
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    if (replyPreview != null) {
                        ChatReplyQuoteBox(preview = replyPreview)
                    }
                    content()
                    if (!timestamp.isNullOrBlank()) {
                        Text(
                            text = timestamp,
                            color = palette.surface.inkTertiary,
                            fontSize = lindoMetaSp(10.5f),
                            modifier = Modifier.align(Alignment.End),
                            maxLines = 1,
                        )
                    }
                }

                if (!isOwn) {
                    ChatBubbleStatusControls(
                        status = status,
                        onRetry = onRetry,
                        onReply = onReply,
                        actions = actions,
                        testTag = testTag,
                    )
                }
            }
        }
    }
}

@Composable
private fun ChatDateSeparator(label: String) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(modifier = Modifier.weight(1f)) { LindoDivider(soft = true) }
        Text(text = label, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(11.5f), maxLines = 1)
        Box(modifier = Modifier.weight(1f)) { LindoDivider(soft = true) }
    }
}

@Composable
internal fun ChatReplyQuoteBox(
    preview: LindoChatReplyPreview,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.XS)
    val jump = preview.onJump
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min)
            .clip(shape)
            .background(palette.surface.elevatedSurface.copy(alpha = 0.65f))
            .then(
                if (jump != null) {
                    Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clickable(role = Role.Button, onClick = jump)
                } else {
                    Modifier
                },
            ),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .width(2.5.dp)
                .fillMaxHeight()
                .background(palette.accent, CircleShape),
        )
        Column(
            modifier = Modifier.weight(1f).padding(horizontal = 8.dp, vertical = 5.dp),
            verticalArrangement = Arrangement.spacedBy(1.dp),
        ) {
            Text(
                text = preview.authorName,
                color = palette.surface.inkPrimary,
                fontSize = lindoMetaSp(12f),
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = preview.excerpt,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun ChatBubbleStatusControls(
    status: LindoChatMessageStatus,
    onRetry: (() -> Unit)?,
    onReply: (() -> Unit)?,
    actions: (@Composable RowScope.() -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        modifier = Modifier.padding(horizontal = 2.dp),
    ) {
        when (status) {
            LindoChatMessageStatus.SENDING -> Box(
                modifier = Modifier.padding(horizontal = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                LindoSpinner(size = 13.dp, color = palette.surface.inkTertiary, label = "发送中")
            }
            LindoChatMessageStatus.FAILED -> {
                if (onRetry != null) {
                    LindoIconButton(
                        icon = LindoIcons.AlertTriangle,
                        contentDescription = "发送失败，点击重试",
                        size = LindoButtonSize.SM,
                        tone = LindoIconButtonTone.DANGER,
                        onClick = onRetry,
                        testTag = testTag?.let { "$it.retry" },
                    )
                } else {
                    LindoIcon(imageVector = LindoIcons.AlertTriangle, contentDescription = "发送失败", size = 15.dp, tint = palette.semantic.danger)
                }
            }
            LindoChatMessageStatus.SENT -> Unit
        }
        if (onReply != null) {
            LindoIconButton(
                icon = LindoIcons.Reply,
                contentDescription = "回复此消息",
                size = LindoButtonSize.SM,
                onClick = onReply,
                testTag = testTag?.let { "$it.reply" },
            )
        }
        actions?.invoke(this)
    }
}
