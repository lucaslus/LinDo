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
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isCtrlPressed
import androidx.compose.ui.input.key.isMetaPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoKbd
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/** Canonical single-line input (`LD-INPUT`) with `minHeight >= 44.dp`, CJK-aligned placeholder, clear button & error state. */
@Composable
fun LindoInput(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "",
    helperText: String? = null,
    errorText: String? = null,
    leadingIcon: ImageVector? = null,
    trailingSlot: (@Composable () -> Unit)? = null,
    clearable: Boolean = false,
    onClear: (() -> Unit)? = null,
    onSubmit: ((String) -> Unit)? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var focused by remember { mutableStateOf(false) }
    val textSize = lindoReadingSp(14f)
    val lineHeight = lindoReadingSp(20f)

    LindoInputFrame(
        isEmpty = value.isEmpty(),
        focused = focused,
        label = label,
        placeholder = placeholder,
        helperText = helperText,
        errorText = errorText,
        leadingIcon = leadingIcon,
        trailingSlot = trailingSlot,
        clearable = clearable,
        onClear = { if (onClear != null) onClear() else onValueChange("") },
        enabled = enabled,
        testTag = testTag,
        modifier = modifier,
    ) {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            enabled = enabled,
            singleLine = true,
            textStyle = TextStyle(
                color = palette.surface.inkPrimary,
                fontSize = textSize,
                lineHeight = lineHeight,
            ),
            cursorBrush = SolidColor(palette.accent),
            keyboardOptions = KeyboardOptions(imeAction = if (onSubmit != null) ImeAction.Search else ImeAction.Done),
            keyboardActions = KeyboardActions(
                onSearch = { onSubmit?.invoke(value) },
                onDone = { onSubmit?.invoke(value) },
            ),
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { focused = it.isFocused },
        )
    }
}

/** Cursor-selection-aware `TextFieldValue` overload for `LindoInput` (`LD-INPUT`). */
@Composable
fun LindoInput(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "",
    helperText: String? = null,
    errorText: String? = null,
    leadingIcon: ImageVector? = null,
    trailingSlot: (@Composable () -> Unit)? = null,
    clearable: Boolean = false,
    onClear: (() -> Unit)? = null,
    onSubmit: ((String) -> Unit)? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var focused by remember { mutableStateOf(false) }
    val textSize = lindoReadingSp(14f)
    val lineHeight = lindoReadingSp(20f)

    LindoInputFrame(
        isEmpty = value.text.isEmpty(),
        focused = focused,
        label = label,
        placeholder = placeholder,
        helperText = helperText,
        errorText = errorText,
        leadingIcon = leadingIcon,
        trailingSlot = trailingSlot,
        clearable = clearable,
        onClear = { if (onClear != null) onClear() else onValueChange(TextFieldValue("")) },
        enabled = enabled,
        testTag = testTag,
        modifier = modifier,
    ) {
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            enabled = enabled,
            singleLine = true,
            textStyle = TextStyle(
                color = palette.surface.inkPrimary,
                fontSize = textSize,
                lineHeight = lineHeight,
            ),
            cursorBrush = SolidColor(palette.accent),
            keyboardOptions = KeyboardOptions(imeAction = if (onSubmit != null) ImeAction.Search else ImeAction.Done),
            keyboardActions = KeyboardActions(
                onSearch = { onSubmit?.invoke(value.text) },
                onDone = { onSubmit?.invoke(value.text) },
            ),
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { focused = it.isFocused },
        )
    }
}

@Composable
private fun LindoInputFrame(
    isEmpty: Boolean,
    focused: Boolean,
    label: String?,
    placeholder: String,
    helperText: String?,
    errorText: String?,
    leadingIcon: ImageVector?,
    trailingSlot: (@Composable () -> Unit)?,
    clearable: Boolean,
    onClear: () -> Unit,
    enabled: Boolean,
    testTag: String?,
    modifier: Modifier,
    field: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val hasError = !errorText.isNullOrEmpty()
    val shape = palette.shape(LindoRadiusToken.SM)
    val borderColor = when {
        hasError -> palette.semantic.dangerBorder
        focused -> palette.accent
        else -> palette.surface.hairline
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.5f),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (!label.isNullOrEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = FontWeight.Medium,
            )
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(if (focused || hasError) 1.dp else LindoTokens.HairlineWidth, borderColor, shape)
                .padding(horizontal = 12.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (leadingIcon != null) {
                LindoIcon(imageVector = leadingIcon, size = 16.dp, tint = palette.surface.inkTertiary)
            }
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                if (isEmpty && placeholder.isNotEmpty()) {
                    Text(
                        text = placeholder,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoReadingSp(14f),
                        lineHeight = lindoReadingSp(20f),
                        maxLines = 1,
                    )
                }
                field()
            }
            if (clearable && !isEmpty && enabled) {
                Box(
                    modifier = Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(palette.shape(LindoRadiusToken.XS))
                        .clickable(role = Role.Button, onClick = onClear)
                        .semantics { contentDescription = "清空输入" },
                    contentAlignment = Alignment.Center,
                ) {
                    LindoIcon(imageVector = LindoIcons.Close, size = 14.dp, tint = palette.surface.inkTertiary)
                }
            }
            trailingSlot?.invoke()
        }
        if (errorText != null && errorText.isNotEmpty()) {
            Text(text = errorText, color = palette.semantic.danger, fontSize = lindoMetaSp(12f))
        } else if (!helperText.isNullOrEmpty()) {
            Text(text = helperText, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
        }
    }
}

/** Search input (`LD-SEARCH-INPUT`) with Search leading icon, clear button & optional shortcut hint. */
@Composable
fun LindoSearchInput(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "搜索话题、#标签、@用户 或粘贴帖子链接…",
    shortcutHint: String? = null,
    clearable: Boolean = true,
    onClear: (() -> Unit)? = null,
    onSubmit: ((String) -> Unit)? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    LindoInput(
        value = value,
        onValueChange = onValueChange,
        modifier = modifier,
        label = label,
        placeholder = placeholder,
        leadingIcon = LindoIcons.Search,
        clearable = clearable,
        onClear = onClear,
        onSubmit = onSubmit,
        enabled = enabled,
        testTag = testTag,
        trailingSlot = if (!shortcutHint.isNullOrEmpty()) {
            { LindoKbd(text = shortcutHint) }
        } else {
            null
        },
    )
}

/** Multi-line text area (`LD-TEXTAREA`) with CJK baseline alignment, counter, error feedback & `Ctrl/Cmd+Enter` `onQuickSubmit`. */
@Composable
fun LindoTextArea(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "",
    helperText: String? = null,
    errorText: String? = null,
    minLines: Int = 3,
    maxLength: Int? = null,
    showCount: Boolean = false,
    onQuickSubmit: ((String) -> Unit)? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var focused by remember { mutableStateOf(false) }

    LindoTextAreaFrame(
        textLength = value.length,
        isEmpty = value.isEmpty(),
        focused = focused,
        label = label,
        placeholder = placeholder,
        helperText = helperText,
        errorText = errorText,
        minLines = minLines,
        maxLength = maxLength,
        showCount = showCount,
        enabled = enabled,
        testTag = testTag,
        modifier = modifier,
    ) {
        BasicTextField(
            value = value,
            onValueChange = { next ->
                if (maxLength == null || next.length <= maxLength) onValueChange(next)
            },
            enabled = enabled,
            minLines = minLines,
            textStyle = TextStyle(
                color = palette.surface.inkPrimary,
                fontSize = lindoReadingSp(15f),
                lineHeight = lindoReadingSp(23f),
            ),
            cursorBrush = SolidColor(palette.accent),
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { focused = it.isFocused }
                .then(
                    if (onQuickSubmit != null) {
                        Modifier.onPreviewKeyEvent { keyEvent ->
                            if (
                                keyEvent.type == KeyEventType.KeyDown &&
                                (keyEvent.key == Key.Enter || keyEvent.key == Key.NumPadEnter) &&
                                (keyEvent.isCtrlPressed || keyEvent.isMetaPressed)
                            ) {
                                onQuickSubmit(value)
                                true
                            } else {
                                false
                            }
                        }
                    } else {
                        Modifier
                    },
                ),
        )
    }
}

/** Cursor-selection-aware `TextFieldValue` overload for `LindoTextArea` (`LD-TEXTAREA`) with `onQuickSubmit`. */
@Composable
fun LindoTextArea(
    value: TextFieldValue,
    onValueChange: (TextFieldValue) -> Unit,
    modifier: Modifier = Modifier,
    label: String? = null,
    placeholder: String = "",
    helperText: String? = null,
    errorText: String? = null,
    minLines: Int = 3,
    maxLength: Int? = null,
    showCount: Boolean = false,
    onQuickSubmit: ((String) -> Unit)? = null,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var focused by remember { mutableStateOf(false) }

    LindoTextAreaFrame(
        textLength = value.text.length,
        isEmpty = value.text.isEmpty(),
        focused = focused,
        label = label,
        placeholder = placeholder,
        helperText = helperText,
        errorText = errorText,
        minLines = minLines,
        maxLength = maxLength,
        showCount = showCount,
        enabled = enabled,
        testTag = testTag,
        modifier = modifier,
    ) {
        BasicTextField(
            value = value,
            onValueChange = { next ->
                if (maxLength == null || next.text.length <= maxLength) onValueChange(next)
            },
            enabled = enabled,
            minLines = minLines,
            textStyle = TextStyle(
                color = palette.surface.inkPrimary,
                fontSize = lindoReadingSp(15f),
                lineHeight = lindoReadingSp(23f),
            ),
            cursorBrush = SolidColor(palette.accent),
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { focused = it.isFocused }
                .then(
                    if (onQuickSubmit != null) {
                        Modifier.onPreviewKeyEvent { keyEvent ->
                            if (
                                keyEvent.type == KeyEventType.KeyDown &&
                                (keyEvent.key == Key.Enter || keyEvent.key == Key.NumPadEnter) &&
                                (keyEvent.isCtrlPressed || keyEvent.isMetaPressed)
                            ) {
                                onQuickSubmit(value.text)
                                true
                            } else {
                                false
                            }
                        }
                    } else {
                        Modifier
                    },
                ),
        )
    }
}

@Composable
private fun LindoTextAreaFrame(
    textLength: Int,
    isEmpty: Boolean,
    focused: Boolean,
    label: String?,
    placeholder: String,
    helperText: String?,
    errorText: String?,
    minLines: Int,
    maxLength: Int?,
    showCount: Boolean,
    enabled: Boolean,
    testTag: String?,
    modifier: Modifier,
    field: @Composable () -> Unit,
) {
    val palette = LindoTheme.palette
    val hasError = !errorText.isNullOrEmpty()
    val shape = palette.shape(LindoRadiusToken.SM)
    val borderColor = when {
        hasError -> palette.semantic.dangerBorder
        focused -> palette.accent
        else -> palette.surface.hairline
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.5f),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (!label.isNullOrEmpty()) {
            Text(
                text = label,
                color = palette.surface.inkSecondary,
                fontSize = lindoMetaSp(12.5f),
                fontWeight = FontWeight.Medium,
            )
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = (minLines * 24 + 20).dp)
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(if (focused || hasError) 1.dp else LindoTokens.HairlineWidth, borderColor, shape)
                .padding(horizontal = 12.dp, vertical = 10.dp),
            contentAlignment = Alignment.TopStart,
        ) {
            if (isEmpty && placeholder.isNotEmpty()) {
                Text(
                    text = placeholder,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoReadingSp(15f),
                    lineHeight = lindoReadingSp(23f),
                )
            }
            field()
        }
        if (hasError || !helperText.isNullOrEmpty() || showCount) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = errorText ?: helperText.orEmpty(),
                    color = if (hasError) palette.semantic.danger else palette.surface.inkTertiary,
                    fontSize = lindoMetaSp(12f),
                    modifier = Modifier.weight(1f),
                )
                if (showCount) {
                    Text(
                        text = if (maxLength != null) "$textLength / $maxLength" else "$textLength",
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(12f),
                    )
                }
            }
        }
    }
}
