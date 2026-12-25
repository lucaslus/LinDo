package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.overlays.LindoStatusBanner
import do_.linux.lindoui.overlays.LindoStatusKind
import do_.linux.lindoui.overlays.LindoStatusVariant
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoProgressBar
import do_.linux.lindoui.primitives.LindoProgressTone
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlin.math.roundToInt

@Immutable
data class LindoPollOption(
    val id: String,
    val label: String,
    val votes: Int = 0,
    val percent: Float? = null,
)

/**
 * Pure data-driven community poll card (`LD-POLL-CARD`) reusing `LindoProgressBar`:
 * - Calm `subtleSurface` (`radius.md`) outer card + `cardSurface` (`radius.sm`) option rows with in-row translucent fill
 * - Single-choice renders hollow `18.dp` radio ring (`1.5.dp accent`) + `8.5.dp` solid `accent` inner dot;
 *   multi-choice renders rounded checkbox + checkmark
 * - Inline header `"查看结果"` / `"返回投票"` toggle + clean footer vote/revoke actions
 */
@Composable
fun LindoPollCard(
    options: List<LindoPollOption>,
    selectedIds: Set<String>,
    onToggleOption: (String) -> Unit,
    modifier: Modifier = Modifier,
    title: String = "投票",
    multiple: Boolean = false,
    minSelections: Int = 1,
    maxSelections: Int = if (multiple) options.size.coerceAtLeast(1) else 1,
    totalVotes: Int = 0,
    hasVoted: Boolean = false,
    showResults: Boolean = false,
    closed: Boolean = false,
    submitting: Boolean = false,
    errorText: String? = null,
    onSubmitVote: (() -> Unit)? = null,
    onRevokeVote: (() -> Unit)? = null,
    onToggleResults: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.MD)
    val effectiveTotal = totalVotes.coerceAtLeast(options.sumOf { it.votes.coerceAtLeast(0) })
    val displayingResults = showResults || hasVoted || closed
    val minSel = minSelections.coerceAtLeast(1)
    val maxSel = maxSelections.coerceAtLeast(minSel)
    val canSubmit = !closed && !submitting && selectedIds.size in minSel..maxSel

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        PollHeaderRow(
            title = title,
            multiple = multiple,
            minSel = minSel,
            maxSel = maxSel,
            hasVoted = hasVoted,
            closed = closed,
            showResults = displayingResults,
            submitting = submitting,
            totalVotes = effectiveTotal,
            onToggleResults = onToggleResults,
            testTag = testTag,
        )

        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            options.forEach { option ->
                val isSelected = option.id in selectedIds
                val pct = option.percent?.coerceIn(0f, 100f)
                    ?: if (effectiveTotal > 0) (option.votes.coerceAtLeast(0) * 100f / effectiveTotal) else 0f
                PollOptionRow(
                    option = option,
                    selected = isSelected,
                    multiple = multiple,
                    showResults = displayingResults,
                    percent = pct,
                    enabled = !closed && !submitting,
                    onClick = { onToggleOption(option.id) },
                    testTag = testTag?.let { "$it.opt.${option.id}" },
                )
            }
        }

        if (!errorText.isNullOrBlank()) {
            LindoStatusBanner(
                kind = LindoStatusKind.ERROR,
                variant = LindoStatusVariant.INLINE,
                title = errorText,
            )
        }

        if ((onSubmitVote != null && !closed) || (onRevokeVote != null && hasVoted && !closed)) {
            LindoDivider(soft = true)
            PollFooterActions(
                closed = closed,
                hasVoted = hasVoted,
                canSubmit = canSubmit,
                submitting = submitting,
                onSubmitVote = onSubmitVote,
                onRevokeVote = onRevokeVote,
                testTag = testTag,
            )
        }
    }
}

@Composable
private fun PollHeaderRow(
    title: String,
    multiple: Boolean,
    minSel: Int,
    maxSel: Int,
    hasVoted: Boolean,
    closed: Boolean,
    showResults: Boolean,
    submitting: Boolean,
    totalVotes: Int,
    onToggleResults: (() -> Unit)?,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        LindoIcon(imageVector = LindoIcons.BarChartPoll, size = 16.dp, tint = palette.accent)
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = palette.surface.inkPrimary,
                fontSize = lindoReadingSp(14.5f),
                fontWeight = FontWeight.SemiBold,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            val ruleText = buildString {
                append(if (multiple) "多选（$minSel–$maxSel 项）" else "单选")
                append(" · ")
                append("$totalVotes 票")
            }
            Text(
                text = ruleText,
                color = palette.surface.inkTertiary,
                style = TextStyle(fontSize = lindoMetaSp(12f), fontFeatureSettings = "tnum"),
                maxLines = 1,
            )
        }
        if (onToggleResults != null && !closed && !hasVoted) {
            LindoButton(
                text = if (showResults) "返回投票" else "查看结果",
                onClick = onToggleResults,
                size = LindoButtonSize.SM,
                variant = LindoButtonVariant.GHOST,
                enabled = !submitting,
                testTag = testTag?.let { "$it.results" },
            )
        }
        if (closed) {
            LindoBadge(tone = LindoBadgeTone.NEUTRAL, text = "已结束")
        } else if (hasVoted) {
            LindoBadge(tone = LindoBadgeTone.SUCCESS, text = "已投票")
        }
    }
}

@Composable
private fun PollOptionRow(
    option: LindoPollOption,
    selected: Boolean,
    multiple: Boolean,
    showResults: Boolean,
    percent: Float,
    enabled: Boolean,
    onClick: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    val rowShape = palette.shape(LindoRadiusToken.SM)
    val borderColor = if (selected) palette.accent.copy(alpha = 0.65f) else palette.surface.hairline.copy(alpha = 0.7f)
    val fraction = (percent / 100f).coerceIn(0f, 1f)
    val fillTint = if (selected) palette.accent.copy(alpha = 0.16f) else palette.surface.inkTertiary.copy(alpha = 0.12f)

    Box(
        modifier = Modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clip(rowShape)
            .background(if (selected && !showResults) palette.activeChipBg.copy(alpha = 0.45f) else palette.surface.cardSurface)
            .border(LindoTokens.HairlineWidth, borderColor, rowShape)
            .clickable(
                enabled = enabled,
                role = if (multiple) Role.Checkbox else Role.RadioButton,
                onClick = onClick,
            )
            .alpha(if (enabled) 1f else 0.72f)
            .semantics { this.selected = selected },
    ) {
        if (showResults && fraction > 0f) {
            Box(modifier = Modifier.matchParentSize()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth(fraction)
                        .fillMaxHeight()
                        .background(fillTint),
                )
            }
        }

        Column(modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 11.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(9.dp),
            ) {
                PollOptionIndicator(selected = selected, multiple = multiple)
                Text(
                    text = option.label,
                    color = palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(14f),
                    fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                    modifier = Modifier.weight(1f),
                )
                if (showResults) {
                    Text(
                        text = "${percent.roundToInt()}% (${option.votes})",
                        color = if (selected) palette.accent else palette.surface.inkSecondary,
                        style = TextStyle(fontSize = lindoMetaSp(12f), fontWeight = FontWeight.Medium, fontFeatureSettings = "tnum"),
                        maxLines = 1,
                    )
                }
            }
            if (showResults) {
                LindoProgressBar(
                    progress = fraction,
                    height = 2.5.dp,
                    tone = if (selected) LindoProgressTone.ACCENT else LindoProgressTone.NEUTRAL,
                )
            }
        }
    }
}

@Composable
private fun PollOptionIndicator(
    selected: Boolean,
    multiple: Boolean,
) {
    val palette = LindoTheme.palette
    if (multiple) {
        val boxShape = palette.shape(LindoRadiusToken.XS)
        Box(
            modifier = Modifier
                .size(18.dp)
                .clip(boxShape)
                .background(if (selected) palette.accent else Color.Transparent)
                .border(1.5.dp, if (selected) palette.accent else palette.surface.inkTertiary, boxShape),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                LindoIcon(imageVector = LindoIcons.Check, contentDescription = null, size = 11.dp, tint = palette.publishFg)
            }
        }
    } else {
        // Single-choice radio indicator: hollow 18dp circle (1.5dp accent ring) + 8.5dp solid accent inner dot
        Box(
            modifier = Modifier
                .size(18.dp)
                .clip(CircleShape)
                .border(1.5.dp, if (selected) palette.accent else palette.surface.inkTertiary, CircleShape),
            contentAlignment = Alignment.Center,
        ) {
            if (selected) {
                Box(
                    modifier = Modifier
                        .size(8.5.dp)
                        .clip(CircleShape)
                        .background(palette.accent),
                )
            }
        }
    }
}

@Composable
private fun PollFooterActions(
    closed: Boolean,
    hasVoted: Boolean,
    canSubmit: Boolean,
    submitting: Boolean,
    onSubmitVote: (() -> Unit)?,
    onRevokeVote: (() -> Unit)?,
    testTag: String?,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onRevokeVote != null && hasVoted && !closed) {
            LindoButton(
                text = "撤销投票",
                onClick = onRevokeVote,
                size = LindoButtonSize.SM,
                variant = LindoButtonVariant.TONAL,
                loading = submitting,
                testTag = testTag?.let { "$it.revoke" },
            )
        }
        if (onSubmitVote != null && !closed) {
            LindoButton(
                text = if (hasVoted) "更新投票" else "提交投票",
                onClick = onSubmitVote,
                size = LindoButtonSize.SM,
                variant = LindoButtonVariant.PRIMARY,
                enabled = canSubmit,
                loading = submitting,
                testTag = testTag?.let { "$it.submit" },
            )
        }
    }
}
