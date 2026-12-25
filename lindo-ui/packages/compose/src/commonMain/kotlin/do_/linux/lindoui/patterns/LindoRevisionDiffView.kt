package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.overlays.LindoLoadFailure
import do_.linux.lindoui.overlays.LindoLoadFailureVariant
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoDiffSegmentKind { UNCHANGED, ADDED, REMOVED }

@Immutable
data class LindoDiffSegment(
    val kind: LindoDiffSegmentKind,
    val text: String,
)

/**
 * Structured revision history diff viewer (`LD-REVISION-DIFF`):
 * - Version pager `第 X / Y 版` (`tabular-nums`) with `>= 44.dp x 44.dp` prev/next controls
 * - Renders semantic `ADDED` (`successBg`/`success`) and `REMOVED` (`dangerBg`/`danger` + strikethrough) segments safely
 */
@Composable
fun LindoRevisionDiffView(
    currentVersion: Int,
    totalVersions: Int,
    onVersionChange: (Int) -> Unit,
    bodyDiff: List<LindoDiffSegment>,
    modifier: Modifier = Modifier,
    authorName: String? = null,
    authorAvatar: String? = null,
    avatarContent: (@Composable (Modifier) -> Unit)? = null,
    timestamp: String? = null,
    editReason: String? = null,
    titleDiff: List<LindoDiffSegment>? = null,
    loading: Boolean = false,
    errorText: String? = null,
    onRetry: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val safeTotal = totalVersions.coerceAtLeast(1)
    val safeVersion = currentVersion.coerceIn(1, safeTotal)
    val shape = palette.shape(LindoRadiusToken.SM)
    @Suppress("UNUSED_VARIABLE")
    val avatarUrlMeta = authorAvatar

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        RevisionHeaderBar(
            currentVersion = safeVersion,
            totalVersions = safeTotal,
            loading = loading,
            authorName = authorName,
            avatarContent = avatarContent,
            timestamp = timestamp,
            onPrev = { if (safeVersion > 1) onVersionChange(safeVersion - 1) },
            onNext = { if (safeVersion < safeTotal) onVersionChange(safeVersion + 1) },
            testTag = testTag,
        )

        if (!editReason.isNullOrBlank()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(palette.shape(LindoRadiusToken.XS))
                    .background(palette.surface.subtleSurface)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            ) {
                Text(
                    text = "编辑原因：$editReason",
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(12f),
                )
            }
        }

        when {
            loading -> {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 24.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    LindoSpinner(size = 16.dp, color = palette.accent, label = "加载修订记录")
                    Text("加载修订记录…", color = palette.surface.inkSecondary, fontSize = lindoMetaSp(12.5f))
                }
            }
            !errorText.isNullOrBlank() -> {
                LindoLoadFailure(
                    title = errorText,
                    variant = LindoLoadFailureVariant.INLINE,
                    onRetry = onRetry,
                    testTag = testTag?.let { "$it.error" },
                )
            }
            else -> {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(shape)
                        .background(palette.surface.subtleSurface)
                        .border(LindoTokens.HairlineWidth, palette.surface.hairline, shape)
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    if (!titleDiff.isNullOrEmpty()) {
                        val titleAnnotated = rememberDiffAnnotatedString(titleDiff)
                        Text(
                            text = titleAnnotated,
                            color = palette.surface.inkPrimary,
                            fontSize = lindoReadingSp(15f),
                            fontWeight = FontWeight.SemiBold,
                            lineHeight = lindoReadingSp(22f),
                        )
                        LindoDivider(soft = true)
                    }
                    val bodyAnnotated = rememberDiffAnnotatedString(bodyDiff)
                    Text(
                        text = bodyAnnotated,
                        color = palette.surface.inkBody,
                        fontSize = lindoReadingSp(14f),
                        lineHeight = lindoReadingSp(22f),
                    )
                }
            }
        }
    }
}

@Composable
private fun RevisionHeaderBar(
    currentVersion: Int,
    totalVersions: Int,
    loading: Boolean,
    authorName: String?,
    avatarContent: (@Composable (Modifier) -> Unit)?,
    timestamp: String?,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    testTag: String?,
) {
    val palette = LindoTheme.palette
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Row(
            modifier = Modifier.weight(1f),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (!authorName.isNullOrBlank()) {
                LindoAvatar(
                    name = authorName,
                    username = authorName,
                    size = 28.dp,
                    autoSiteRules = false,
                    imageContent = avatarContent,
                )
            }
            Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                if (!authorName.isNullOrBlank()) {
                    Text(
                        text = authorName,
                        color = palette.surface.inkPrimary,
                        fontSize = lindoReadingSp(13.5f),
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (!timestamp.isNullOrBlank()) {
                    Text(
                        text = timestamp,
                        color = palette.surface.inkTertiary,
                        fontSize = lindoMetaSp(11.5f),
                        maxLines = 1,
                    )
                }
            }
        }

        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            LindoIconButton(
                icon = LindoIcons.ChevronLeft,
                contentDescription = "上一版",
                size = LindoButtonSize.SM,
                enabled = !loading && currentVersion > 1,
                onClick = onPrev,
                testTag = testTag?.let { "$it.prev" },
            )
            Text(
                text = "第 $currentVersion / $totalVersions 版",
                color = palette.surface.inkPrimary,
                style = TextStyle(fontSize = lindoMetaSp(12.5f), fontWeight = FontWeight.Medium, fontFeatureSettings = "tnum"),
                maxLines = 1,
            )
            LindoIconButton(
                icon = LindoIcons.ChevronRight,
                contentDescription = "下一版",
                size = LindoButtonSize.SM,
                enabled = !loading && currentVersion < totalVersions,
                onClick = onNext,
                testTag = testTag?.let { "$it.next" },
            )
        }
    }
}

@Composable
private fun rememberDiffAnnotatedString(segments: List<LindoDiffSegment>): AnnotatedString {
    val palette = LindoTheme.palette
    return remember(segments, palette.semantic.success, palette.semantic.successBg, palette.semantic.danger, palette.semantic.dangerBg) {
        buildAnnotatedString {
            segments.forEach { seg ->
                when (seg.kind) {
                    LindoDiffSegmentKind.UNCHANGED -> append(seg.text)
                    LindoDiffSegmentKind.ADDED -> {
                        withStyle(SpanStyle(color = palette.semantic.success, background = palette.semantic.successBg)) {
                            append(seg.text)
                        }
                    }
                    LindoDiffSegmentKind.REMOVED -> {
                        withStyle(
                            SpanStyle(
                                color = palette.semantic.danger,
                                background = palette.semantic.dangerBg,
                                textDecoration = TextDecoration.LineThrough,
                            ),
                        ) {
                            append(seg.text)
                        }
                    }
                }
            }
        }
    }
}
