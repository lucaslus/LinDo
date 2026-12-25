package do_.linux.lindoui.forms

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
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
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoTagChip
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * Multi-tag input (`LD-TAG-MULTI-INPUT`) reusing `LindoTagChip`:
 * - IME-safe Enter / Comma (`,` / `，`) / Tab adds trimmed tags (strips leading `#`, case-insensitive dedupe, enforces `maxTags`)
 * - Backspace on empty draft removes the last tag
 * - Filters `suggestions` to exclude already-selected tags
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoTagMultiInput(
    tags: List<String>,
    onChange: (List<String>) -> Unit,
    modifier: Modifier = Modifier,
    suggestions: List<String> = emptyList(),
    maxTags: Int = 5,
    label: String? = null,
    placeholder: String = "输入标签后回车添加…",
    helperText: String? = null,
    errorText: String? = null,
    allowCustom: Boolean = true,
    enabled: Boolean = true,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var draft by remember { mutableStateOf(TextFieldValue("")) }
    var focused by remember { mutableStateOf(false) }
    val safeMax = maxTags.coerceAtLeast(1)
    val atLimit = tags.size >= safeMax
    val hasError = !errorText.isNullOrEmpty()
    val shape = palette.shape(LindoRadiusToken.SM)

    val filteredSuggestions = remember(suggestions, tags) {
        val existingLower = tags.map { it.trim().trimStart('#').lowercase() }.toSet()
        suggestions
            .map { it.trim().trimStart('#').trim() }
            .filter { it.isNotEmpty() && it.lowercase() !in existingLower }
            .distinctBy { it.lowercase() }
    }

    fun tryCommitRaw(raw: String): Boolean {
        if (!enabled || atLimit) return false
        val tokens = raw.split(',', '，').map { it.trim().trimStart('#').trim() }.filter { it.isNotEmpty() }
        if (tokens.isEmpty()) return false
        val next = tags.toMutableList()
        val seen = next.map { it.lowercase() }.toMutableSet()
        val allowedLower = suggestions.map { it.trim().trimStart('#').lowercase() }.toSet()
        var changed = false
        for (token in tokens) {
            if (next.size >= safeMax) break
            val lower = token.lowercase()
            if (lower in seen) continue
            if (!allowCustom && lower !in allowedLower) continue
            next.add(token)
            seen.add(lower)
            changed = true
        }
        if (changed) onChange(next)
        return changed
    }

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

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(if (focused || hasError) 1.dp else LindoTokens.HairlineWidth, borderColor, shape)
                .padding(horizontal = 10.dp, vertical = 6.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            if (tags.isNotEmpty()) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                    itemVerticalAlignment = Alignment.CenterVertically,
                ) {
                    tags.forEachIndexed { idx, tag ->
                        LindoTagChip(
                            tag = tag,
                            selected = true,
                            testTag = testTag?.let { "$it.tag.$idx" },
                            onRemove = if (enabled) {
                                { onChange(tags.filterIndexed { i, _ -> i != idx }) }
                            } else {
                                null
                            },
                        )
                    }
                }
            }

            if (!atLimit) {
                Row(
                    modifier = Modifier.fillMaxWidth().heightIn(min = LindoTokens.MobileMinHitTarget),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(
                        modifier = Modifier.weight(1f).widthIn(min = 100.dp),
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        if (draft.text.isEmpty()) {
                            Text(
                                text = placeholder,
                                color = palette.surface.inkTertiary,
                                fontSize = lindoReadingSp(14f),
                                lineHeight = lindoReadingSp(20f),
                                maxLines = 1,
                            )
                        }
                        BasicTextField(
                            value = draft,
                            onValueChange = { next ->
                                if (next.composition == null && (next.text.contains(',') || next.text.contains('，'))) {
                                    tryCommitRaw(next.text)
                                    draft = TextFieldValue("")
                                } else {
                                    draft = next
                                }
                            },
                            enabled = enabled,
                            singleLine = true,
                            textStyle = TextStyle(
                                color = palette.surface.inkPrimary,
                                fontSize = lindoReadingSp(14f),
                                lineHeight = lindoReadingSp(20f),
                            ),
                            cursorBrush = SolidColor(palette.accent),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                            keyboardActions = KeyboardActions(
                                onDone = {
                                    if (draft.composition == null && draft.text.isNotBlank()) {
                                        tryCommitRaw(draft.text)
                                        draft = TextFieldValue("")
                                    }
                                },
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.input") else Modifier)
                                .onFocusChanged { focused = it.isFocused }
                                .onPreviewKeyEvent { keyEvent ->
                                    if (keyEvent.type != KeyEventType.KeyDown || draft.composition != null) {
                                        return@onPreviewKeyEvent false
                                    }
                                    when (keyEvent.key) {
                                        Key.Enter, Key.NumPadEnter, Key.Tab -> {
                                            if (draft.text.isNotBlank()) {
                                                tryCommitRaw(draft.text)
                                                draft = TextFieldValue("")
                                                true
                                            } else {
                                                false
                                            }
                                        }
                                        Key.Backspace -> {
                                            if (draft.text.isEmpty() && tags.isNotEmpty() && enabled) {
                                                onChange(tags.dropLast(1))
                                                true
                                            } else {
                                                false
                                            }
                                        }
                                        else -> false
                                    }
                                },
                        )
                    }
                    if (draft.text.isNotBlank() && enabled) {
                        LindoButton(
                            text = "添加",
                            onClick = {
                                tryCommitRaw(draft.text)
                                draft = TextFieldValue("")
                            },
                            size = LindoButtonSize.SM,
                            variant = LindoButtonVariant.GHOST,
                            testTag = testTag?.let { "$it.add" },
                        )
                    }
                }
            }
        }

        if (filteredSuggestions.isNotEmpty() && !atLimit) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                Text(text = "推荐：", color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
                filteredSuggestions.forEach { sug ->
                    LindoTagChip(
                        tag = sug,
                        compact = true,
                        testTag = testTag?.let { "$it.sug.$sug" },
                        onClick = if (enabled) {
                            { tryCommitRaw(sug) }
                        } else {
                            null
                        },
                    )
                }
            }
        }

        if (errorText != null && errorText.isNotEmpty()) {
            Text(text = errorText, color = palette.semantic.danger, fontSize = lindoMetaSp(12f))
        } else if (!helperText.isNullOrEmpty()) {
            Text(text = helperText, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(12f))
        }
    }
}
