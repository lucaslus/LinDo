package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.computeLindoBoostStats
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoChip
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoIconButtonTone
import do_.linux.lindoui.tokens.LindoCommunityTokens
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

@Immutable
data class LindoBoostItem(
    val id: String,
    val username: String,
    val content: String,
    val canDelete: Boolean = false,
)

/** Single LINUX DO floor Boost capsule (`LD-BOOST-PILL`): 16.dp avatar + short text + click to reveal `@username` & semantic danger delete. */
@Composable
fun LindoBoostPill(
    item: LindoBoostItem,
    modifier: Modifier = Modifier,
    expanded: Boolean = false,
    onToggleExpand: () -> Unit = {},
    onInspectUser: ((String) -> Unit)? = null,
    onDelete: ((String) -> Unit)? = null,
    avatarContent: (@Composable (Modifier) -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    Box(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .heightIn(min = LindoTokens.MobileMinHitTarget),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            modifier = Modifier
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .clip(CircleShape)
                .background(palette.surface.subtleSurface)
                .border(LindoTokens.HairlineWidth, palette.surface.hairline, CircleShape)
                .padding(start = 9.dp, end = if (item.canDelete && onDelete != null) 2.dp else 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button, onClick = onToggleExpand),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
            ) {
                LindoAvatar(
                    name = item.username,
                    username = item.username,
                    size = 16.dp,
                    autoSiteRules = false,
                    imageContent = avatarContent,
                )
                Text(
                    text = item.content,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoMetaSp(12f),
                    maxLines = 1,
                )
            }
            if (expanded && onInspectUser != null) {
                Box(
                    modifier = Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clickable(role = Role.Button) { onInspectUser(item.username) }
                        .padding(horizontal = 4.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "@${item.username}",
                        color = palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(11.5f),
                        fontWeight = FontWeight.Medium,
                    )
                }
            }
            if (item.canDelete && onDelete != null) {
                Row(
                    modifier = Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(CircleShape)
                        .clickable(role = Role.Button) { onDelete(item.id) }
                        .semantics { contentDescription = "删除短评" }
                        .padding(horizontal = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterHorizontally),
                ) {
                    LindoIcon(LindoIcons.Trash, size = 12.dp, tint = palette.semantic.danger)
                    if (expanded) {
                        Text("删除", color = palette.semantic.danger, fontSize = lindoMetaSp(11.5f))
                    }
                }
            }
        }
    }
}

/** Wrapping strip of floor Boost capsules with shared single-expanded coordination. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoBoostStrip(
    items: List<LindoBoostItem>,
    modifier: Modifier = Modifier,
    onInspectUser: ((String) -> Unit)? = null,
    onDelete: ((String) -> Unit)? = null,
    onAddBoost: (() -> Unit)? = null,
    addLabel: String = "发短评",
    avatarContent: (@Composable (LindoBoostItem, Modifier) -> Unit)? = null,
    testTag: String? = null,
) {
    if (items.isEmpty() && onAddBoost == null) return
    val palette = LindoTheme.palette
    var expandedId by remember { mutableStateOf<String?>(null) }

    FlowRow(
        modifier = modifier.then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        items.forEach { item ->
            LindoBoostPill(
                item = item,
                expanded = expandedId == item.id,
                onToggleExpand = { expandedId = if (expandedId == item.id) null else item.id },
                onInspectUser = onInspectUser,
                onDelete = onDelete,
                avatarContent = avatarContent?.let { renderer -> { mod -> renderer(item, mod) } },
            )
        }
        if (onAddBoost != null) {
            Row(
                modifier = Modifier
                    .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                    .clip(CircleShape)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, CircleShape)
                    .clickable(role = Role.Button, onClick = onAddBoost)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                LindoIcon(LindoIcons.BoostRocket, size = 12.5.dp, tint = palette.surface.inkTertiary)
                Text(addLabel, color = palette.surface.inkTertiary, fontSize = lindoMetaSp(11.5f))
            }
        }
    }
}

/**
 * Single-line "小火箭 Boost" inline composer (`LD-BOOST-COMPOSER`):
 * - Live `16` grapheme / `5` emoji validator synced from SSOT `LindoCommunityTokens`
 * - Expandable quick-phrase & emoji tray
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LindoBoostComposer(
    onSubmit: (String) -> Unit,
    modifier: Modifier = Modifier,
    value: String? = null,
    onValueChange: ((String) -> Unit)? = null,
    onClose: (() -> Unit)? = null,
    submitting: Boolean = false,
    placeholder: String = "发一条短评（最多 16 字）…",
    quickEmojis: List<String> = LindoCommunityTokens.boostQuickEmojis,
    quickPhrases: List<String> = LindoCommunityTokens.boostQuickPhrases,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    var innerText by remember { mutableStateOf("") }
    var trayOpen by remember { mutableStateOf(false) }
    val text = value ?: innerText
    val setText: (String) -> Unit = { next ->
        if (value == null) innerText = next
        onValueChange?.invoke(next)
    }

    val stats = remember(text) { computeLindoBoostStats(text) }
    val overLimit = stats.exceedsLength || stats.exceedsEmojiLimit
    val canSend = stats.canSubmit && !submitting
    val shape = palette.shape(LindoRadiusToken.SM)

    val submitNow: (String) -> Unit = { raw ->
        val s = computeLindoBoostStats(raw)
        if (s.canSubmit && !submitting) {
            onSubmit(raw.trim())
            if (value == null) innerText = ""
            trayOpen = false
        }
    }

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (overLimit) {
            Text(
                text = if (stats.exceedsEmojiLimit) "最多添加 ${stats.maxEmojiCount} 个表情" else "最多输入 ${stats.maxVisibleLength} 个字符",
                color = palette.semantic.danger,
                fontSize = lindoMetaSp(12f),
                fontWeight = FontWeight.Medium,
            )
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = LindoTokens.MobileMinHitTarget)
                .clip(shape)
                .background(palette.surface.subtleSurface)
                .border(
                    width = LindoTokens.HairlineWidth,
                    color = if (overLimit) palette.semantic.dangerBorder else palette.surface.hairline,
                    shape = shape,
                )
                .padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            LindoIconButton(
                icon = LindoIcons.Smile,
                contentDescription = if (trayOpen) "收起快捷短语与表情" else "展开快捷短语与表情",
                size = LindoButtonSize.SM,
                active = trayOpen,
                onClick = { trayOpen = !trayOpen },
            )
            Box(modifier = Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
                if (text.isEmpty()) {
                    Text(placeholder, color = palette.surface.inkTertiary, fontSize = lindoReadingSp(14f), maxLines = 1)
                }
                BasicTextField(
                    value = text,
                    onValueChange = setText,
                    enabled = !submitting,
                    singleLine = true,
                    textStyle = TextStyle(color = palette.surface.inkPrimary, fontSize = lindoReadingSp(14f)),
                    cursorBrush = SolidColor(palette.accent),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                    keyboardActions = KeyboardActions(onSend = { submitNow(text) }),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            Text(
                text = "${stats.visibleLength}/${stats.maxVisibleLength}",
                color = if (overLimit) palette.semantic.danger else palette.surface.inkTertiary,
                fontSize = lindoMetaSp(12f),
            )
            LindoIconButton(
                icon = LindoIcons.Send,
                contentDescription = "发送短评",
                size = LindoButtonSize.SM,
                tone = if (canSend) LindoIconButtonTone.ACCENT else LindoIconButtonTone.DEFAULT,
                enabled = canSend,
                onClick = { submitNow(text) },
            )
            if (onClose != null) {
                LindoIconButton(icon = LindoIcons.Close, contentDescription = "关闭短评输入", size = LindoButtonSize.SM, onClick = onClose)
            }
        }
        if (trayOpen) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(shape)
                    .background(palette.surface.elevatedSurface)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                    .padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    quickPhrases.forEach { phrase ->
                        LindoChip(label = phrase, onClick = { submitNow(phrase) })
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    quickEmojis.forEach { em ->
                        Box(
                            modifier = Modifier
                                .size(LindoTokens.MobileMinHitTarget)
                                .clip(palette.shape(LindoRadiusToken.XS))
                                .clickable(enabled = stats.canAddEmoji, role = Role.Button) { setText(text + em) }
                                .alpha(if (stats.canAddEmoji) 1f else 0.35f),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(em, fontSize = lindoReadingSp(15f))
                        }
                    }
                }
            }
        }
    }
}
