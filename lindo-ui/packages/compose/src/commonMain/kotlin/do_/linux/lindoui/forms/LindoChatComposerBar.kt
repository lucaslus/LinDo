package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.patterns.ChatReplyQuoteBox
import do_.linux.lindoui.patterns.LindoChatReplyPreview
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Unified chat composer bar (`LD-CHAT-COMPOSER`):
 * - Hosts optional `replyPreview`, `uploadStatusSlot` (`LindoUploadStatusBar`), `toolsSlot`, and `leadingSlot`
 * - Adaptive height (`minHeight`, zero fixed height black holes), IME-safe Enter send, round send button (`>= 44.dp`)
 */
@Composable
fun LindoChatComposerBar(
    value: String,
    onChange: (String) -> Unit,
    onSend: () -> Unit,
    modifier: Modifier = Modifier,
    placeholder: String = "输入消息…",
    sending: Boolean = false,
    enabled: Boolean = true,
    canSend: Boolean? = null,
    submitOnEnter: Boolean = true,
    replyPreview: LindoChatReplyPreview? = null,
    onCancelReply: (() -> Unit)? = null,
    uploadStatusSlot: (@Composable () -> Unit)? = null,
    toolsSlot: (@Composable () -> Unit)? = null,
    onToggleTools: (() -> Unit)? = null,
    toolsOpen: Boolean = false,
    leadingSlot: (@Composable () -> Unit)? = null,
    maxLines: Int = 5,
    sendLabel: String = "发送",
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var focused by remember { mutableStateOf(false) }
    var internalField by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    val currentField = if (internalField.text == value) internalField else TextFieldValue(value, TextRange(value.length))
    val effectiveCanSend = (canSend ?: value.trim().isNotEmpty()) && !sending && enabled
    val inputShape = RoundedCornerShape(if (palette.isLightweight) 4.dp else 20.dp)

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .background(palette.surface.canvas),
    ) {
        LindoDivider(soft = true)

        if (replyPreview != null) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 12.dp, end = 6.dp, top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                ChatReplyQuoteBox(preview = replyPreview, modifier = Modifier.weight(1f))
                if (onCancelReply != null) {
                    LindoIconButton(
                        icon = LindoIcons.Close,
                        contentDescription = "取消回复",
                        size = LindoButtonSize.SM,
                        enabled = enabled && !sending,
                        onClick = onCancelReply,
                        testTag = testTag?.let { "$it.cancelReply" },
                    )
                }
            }
        }

        if (uploadStatusSlot != null) {
            Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)) {
                uploadStatusSlot()
            }
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 6.dp, vertical = 6.dp),
            verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            if (onToggleTools != null) {
                LindoIconButton(
                    icon = if (toolsOpen) LindoIcons.Close else LindoIcons.Plus,
                    contentDescription = if (toolsOpen) "收起工具" else "展开工具",
                    size = LindoButtonSize.MD,
                    active = toolsOpen,
                    enabled = enabled && !sending,
                    onClick = onToggleTools,
                    testTag = testTag?.let { "$it.tools" },
                )
            }
            leadingSlot?.invoke()

            Box(
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = LindoTokens.MobileMinHitTarget)
                    .clip(inputShape)
                    .background(palette.surface.subtleSurface)
                    .border(
                        width = if (focused) 1.dp else LindoTokens.HairlineWidth,
                        color = if (focused) palette.accent else palette.surface.hairline,
                        shape = inputShape,
                    )
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (value.isEmpty() && placeholder.isNotEmpty()) {
                    Text(
                        text = placeholder,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoReadingSp(14.5f),
                        lineHeight = lindoReadingSp(21f),
                        maxLines = 1,
                    )
                }
                BasicTextField(
                    value = currentField,
                    onValueChange = { next ->
                        internalField = next
                        if (next.text != value) onChange(next.text)
                    },
                    enabled = enabled && !sending,
                    maxLines = maxLines.coerceAtLeast(1),
                    textStyle = TextStyle(
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(14.5f),
                        lineHeight = lindoReadingSp(21f),
                    ),
                    cursorBrush = SolidColor(palette.accent),
                    modifier = Modifier
                        .fillMaxWidth()
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.input") else Modifier)
                        .onFocusChanged { focused = it.isFocused }
                        .onPreviewKeyEvent { keyEvent ->
                            if (
                                submitOnEnter &&
                                effectiveCanSend &&
                                currentField.composition == null &&
                                keyEvent.type == KeyEventType.KeyDown &&
                                !keyEvent.isShiftPressed &&
                                (keyEvent.key == Key.Enter || keyEvent.key == Key.NumPadEnter)
                            ) {
                                onSend()
                                true
                            } else {
                                false
                            }
                        },
                )
            }

            ChatComposerSendButton(
                enabled = effectiveCanSend,
                sending = sending,
                sendLabel = sendLabel,
                onSend = onSend,
                testTag = testTag?.let { "$it.send" },
            )
        }

        if (toolsOpen && toolsSlot != null) {
            LindoDivider(soft = true)
            Box(modifier = Modifier.fillMaxWidth()) {
                toolsSlot()
            }
        }
    }
}

@Composable
private fun ChatComposerSendButton(
    enabled: Boolean,
    sending: Boolean,
    sendLabel: String,
    onSend: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val buttonShape = if (palette.isLightweight) palette.shape(LindoRadiusToken.XS) else CircleShape
    val bg = if (enabled || sending) palette.activeChipBg else palette.surface.tonalPill
    val fg = if (enabled || sending) palette.accent else palette.surface.inkTertiary
    val borderColor = if (enabled || sending) palette.accent.copy(alpha = 0.36f) else palette.surface.hairline

    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(buttonShape)
            .clickable(enabled = enabled && !sending, role = Role.Button, onClick = onSend)
            .semantics { contentDescription = if (sending) "发送中" else sendLabel }
            .alpha(if (enabled || sending) 1f else 0.6f),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .size(36.dp)
                .clip(buttonShape)
                .background(bg)
                .border(LindoTokens.HairlineWidth, borderColor, buttonShape),
            contentAlignment = Alignment.Center,
        ) {
            if (sending) {
                LindoSpinner(size = 14.dp, color = fg, label = "发送中")
            } else {
                LindoIcon(imageVector = LindoIcons.Send, contentDescription = null, size = 16.dp, tint = fg)
            }
        }
    }
}
