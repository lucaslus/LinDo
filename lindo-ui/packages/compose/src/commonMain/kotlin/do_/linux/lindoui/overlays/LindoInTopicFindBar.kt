package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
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
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

/**
 * In-topic / reader Ctrl+F find bar (`LD-FIND-BAR`):
 * - Solid `elevatedSurface` + `hairline` (zero backdrop blur)
 * - IME-safe `Enter` -> `onNext()`, `Shift+Enter` -> `onPrev()`, `Escape` -> `onClose()`
 * - Displays `activeMatch/totalMatches` (`tabular-nums`) or `"无匹配"` when query is non-blank with 0 matches
 * - Enforces `>= 44.dp x 44.dp` targets on every interactive control
 */
@Composable
fun LindoInTopicFindBar(
    query: String,
    onQueryChange: (String) -> Unit,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    onClose: () -> Unit,
    modifier: Modifier = Modifier,
    open: Boolean = true,
    activeMatch: Int = 0,
    totalMatches: Int = 0,
    placeholder: String = "在帖内查找…",
    caseSensitive: Boolean = false,
    onToggleCaseSensitive: (() -> Unit)? = null,
    testTag: String? = null,
) {
    if (!open) return
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val hasMatches = totalMatches > 0
    val hasQuery = query.trim().isNotEmpty()
    val counterText = when {
        hasMatches -> "${activeMatch.coerceIn(0, totalMatches)}/$totalMatches"
        hasQuery -> "无匹配"
        else -> ""
    }

    var internalField by remember { mutableStateOf(TextFieldValue(query, TextRange(query.length))) }
    val currentField = if (internalField.text == query) internalField else TextFieldValue(query, TextRange(query.length))

    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(palette.surface.elevatedSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(start = 10.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        LindoIcon(imageVector = LindoIcons.Search, size = 15.dp, tint = palette.surface.inkTertiary)

        Box(
            modifier = Modifier
                .weight(1f)
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .padding(horizontal = 4.dp),
            contentAlignment = Alignment.CenterStart,
        ) {
            if (query.isEmpty() && placeholder.isNotEmpty()) {
                Text(
                    text = placeholder,
                    color = palette.surface.inkTertiary,
                    fontSize = lindoReadingSp(13.5f),
                    maxLines = 1,
                )
            }
            BasicTextField(
                value = currentField,
                onValueChange = { nextField ->
                    internalField = nextField
                    if (nextField.text != query) {
                        onQueryChange(nextField.text)
                    }
                },
                singleLine = true,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(
                    onSearch = {
                        if (hasMatches) onNext()
                    },
                ),
                textStyle = TextStyle(
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(13.5f),
                ),
                cursorBrush = SolidColor(palette.accent),
                modifier = Modifier
                    .fillMaxWidth()
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.input") else Modifier)
                    .semantics { contentDescription = placeholder }
                    .onPreviewKeyEvent { event ->
                        if (event.type == KeyEventType.KeyDown && currentField.composition == null) {
                            when (event.key) {
                                Key.Escape -> {
                                    onClose()
                                    true
                                }
                                Key.Enter, Key.NumPadEnter -> {
                                    if (hasMatches) {
                                        if (event.isShiftPressed) onPrev() else onNext()
                                        true
                                    } else {
                                        false
                                    }
                                }
                                else -> false
                            }
                        } else {
                            false
                        }
                    },
            )
        }

        if (counterText.isNotEmpty()) {
            Text(
                text = counterText,
                color = if (hasMatches) palette.surface.inkSecondary else palette.semantic.danger,
                style = TextStyle(
                    fontSize = lindoMetaSp(12f),
                    fontWeight = FontWeight.Medium,
                    fontFeatureSettings = "tnum",
                ),
                maxLines = 1,
                modifier = Modifier
                    .padding(horizontal = 4.dp)
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.counter") else Modifier),
            )
        }

        if (onToggleCaseSensitive != null) {
            val toggleShape = palette.shape(LindoRadiusToken.XS)
            Box(
                modifier = Modifier
                    .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.case") else Modifier)
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(toggleShape)
                    .background(if (caseSensitive) palette.activeChipBg else Color.Transparent)
                    .clickable(role = Role.Button, onClick = onToggleCaseSensitive)
                    .semantics {
                        contentDescription = if (caseSensitive) "已区分大小写" else "区分大小写"
                        selected = caseSensitive
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "Aa",
                    color = if (caseSensitive) palette.accent else palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(12.5f),
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
            }
        }

        LindoIconButton(
            icon = LindoIcons.ChevronUp,
            contentDescription = "上一个匹配",
            size = LindoButtonSize.SM,
            enabled = hasMatches,
            onClick = onPrev,
            testTag = testTag?.let { "$it.prev" },
        )
        LindoIconButton(
            icon = LindoIcons.ChevronDown,
            contentDescription = "下一个匹配",
            size = LindoButtonSize.SM,
            enabled = hasMatches,
            onClick = onNext,
            testTag = testTag?.let { "$it.next" },
        )
        LindoIconButton(
            icon = LindoIcons.Close,
            contentDescription = "关闭查找",
            size = LindoButtonSize.SM,
            onClick = onClose,
            testTag = testTag?.let { "$it.close" },
        )
    }
}
