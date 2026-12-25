package do_.linux.lindoui.overlays

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeTone
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoProgressBar
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoUploadStatus { PENDING, UPLOADING, FAILED, NEEDS_VERIFY }

/**
 * Unified inline upload status strip (`LD-UPLOAD-STATUS`, directly fixes `LD-212`).
 * HARD REDLINE #4: `NEEDS_VERIFY` ALWAYS uses neutral `verifyBg` + `hairline` + `ShieldCheck` (`verifyTint`) + `TONAL` CTA.
 */
@Composable
fun LindoUploadStatusBar(
    status: LindoUploadStatus,
    fileName: String,
    modifier: Modifier = Modifier,
    progress: Float? = null,
    errorText: String? = null,
    thumbnailUrl: String? = null,
    thumbnailSlot: (@Composable () -> Unit)? = null,
    count: Int? = null,
    retryLabel: String? = null,
    onRetry: (() -> Unit)? = null,
    onCancel: (() -> Unit)? = null,
    onDismiss: (() -> Unit)? = null,
    testTag: String? = null,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val style = resolveUploadBarVisuals(status)
    val effectiveRetryLabel = retryLabel?.takeIf { it.isNotBlank() }
        ?: if (status == LindoUploadStatus.NEEDS_VERIFY) "去验证" else "重试"

    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .fillMaxWidth()
            .clip(shape)
            .background(style.bg)
            .border(LindoTokens.HairlineWidth, style.border, shape)
            .padding(start = 12.dp, end = 6.dp, top = 8.dp, bottom = 8.dp)
            .semantics {
                liveRegion = if (status == LindoUploadStatus.FAILED) LiveRegionMode.Assertive else LiveRegionMode.Polite
            },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        UploadLeadingVisual(
            status = status,
            iconTint = style.iconTint,
            thumbnailUrl = thumbnailUrl,
            thumbnailSlot = thumbnailSlot,
        )

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = fileName,
                    color = style.titleColor,
                    fontSize = lindoReadingSp(13.5f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (count != null && count > 1) {
                    LindoBadge(tone = LindoBadgeTone.NEUTRAL, text = "共 $count 项")
                }
            }
            when (status) {
                LindoUploadStatus.UPLOADING -> {
                    LindoProgressBar(
                        progress = progress,
                        height = 3.dp,
                        showPercent = progress != null,
                    )
                }
                LindoUploadStatus.PENDING -> {
                    Text(
                        text = "等待上传…",
                        color = palette.surface.inkTertiary,
                        style = TextStyle(fontSize = lindoMetaSp(12f), fontFeatureSettings = "tnum"),
                        maxLines = 1,
                    )
                }
                LindoUploadStatus.FAILED, LindoUploadStatus.NEEDS_VERIFY -> {
                    val detail = errorText?.takeIf { it.isNotBlank() }
                        ?: if (status == LindoUploadStatus.NEEDS_VERIFY) "需安全确认后继续上传" else "上传失败，请重试"
                    Text(
                        text = detail,
                        color = if (status == LindoUploadStatus.FAILED) palette.semantic.danger else palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(12f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }

        UploadBarTrailingActions(
            status = status,
            retryLabel = effectiveRetryLabel,
            onRetry = onRetry,
            onCancel = onCancel,
            onDismiss = onDismiss,
            testTag = testTag,
        )
    }
}

private data class UploadBarVisuals(
    val bg: Color,
    val border: Color,
    val titleColor: Color,
    val iconTint: Color,
)

@Composable
private fun resolveUploadBarVisuals(status: LindoUploadStatus): UploadBarVisuals {
    val palette = LindoTheme.palette
    return when (status) {
        LindoUploadStatus.NEEDS_VERIFY -> UploadBarVisuals(
            bg = palette.verifyBg,
            border = palette.surface.hairline,
            titleColor = palette.surface.inkPrimary,
            iconTint = palette.verifyTint,
        )
        LindoUploadStatus.FAILED -> UploadBarVisuals(
            bg = palette.semantic.dangerBg,
            border = palette.semantic.dangerBorder,
            titleColor = palette.semantic.danger,
            iconTint = palette.semantic.danger,
        )
        LindoUploadStatus.PENDING, LindoUploadStatus.UPLOADING -> UploadBarVisuals(
            bg = palette.surface.subtleSurface,
            border = palette.surface.hairline,
            titleColor = palette.surface.inkPrimary,
            iconTint = palette.surface.inkSecondary,
        )
    }
}

@Composable
private fun UploadLeadingVisual(
    status: LindoUploadStatus,
    iconTint: Color,
    thumbnailUrl: String?,
    thumbnailSlot: (@Composable () -> Unit)?,
) {
    val palette = LindoTheme.palette
    val thumbShape = palette.shape(LindoRadiusToken.XS)
    when {
        thumbnailSlot != null -> {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(thumbShape)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, thumbShape),
                contentAlignment = Alignment.Center,
            ) {
                thumbnailSlot()
            }
        }
        !thumbnailUrl.isNullOrBlank() -> {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(thumbShape)
                    .background(palette.surface.tonalPill)
                    .border(LindoTokens.HairlineWidth, palette.surface.hairline, thumbShape),
                contentAlignment = Alignment.Center,
            ) {
                LindoIcon(imageVector = LindoIcons.Image, size = 16.dp, tint = iconTint)
            }
        }
        status == LindoUploadStatus.PENDING -> LindoSpinner(size = 14.dp, color = iconTint, label = "等待上传")
        status == LindoUploadStatus.UPLOADING -> LindoIcon(imageVector = LindoIcons.FileUpload, size = 16.dp, tint = iconTint)
        status == LindoUploadStatus.FAILED -> LindoIcon(imageVector = LindoIcons.AlertTriangle, size = 16.dp, tint = iconTint)
        status == LindoUploadStatus.NEEDS_VERIFY -> LindoIcon(imageVector = LindoIcons.ShieldCheck, size = 16.dp, tint = iconTint)
    }
}

@Composable
private fun UploadBarTrailingActions(
    status: LindoUploadStatus,
    retryLabel: String,
    onRetry: (() -> Unit)?,
    onCancel: (() -> Unit)?,
    onDismiss: (() -> Unit)?,
    testTag: String?,
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        if ((status == LindoUploadStatus.FAILED || status == LindoUploadStatus.NEEDS_VERIFY) && onRetry != null) {
            LindoButton(
                text = retryLabel,
                onClick = onRetry,
                size = LindoButtonSize.SM,
                variant = LindoButtonVariant.TONAL,
                testTag = testTag?.let { "$it.retry" },
            )
        }
        if ((status == LindoUploadStatus.PENDING || status == LindoUploadStatus.UPLOADING) && onCancel != null) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "取消上传",
                size = LindoButtonSize.SM,
                onClick = onCancel,
                testTag = testTag?.let { "$it.cancel" },
            )
        }
        if ((status == LindoUploadStatus.FAILED || status == LindoUploadStatus.NEEDS_VERIFY) && onDismiss != null) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "关闭上传提示",
                size = LindoButtonSize.SM,
                onClick = onDismiss,
                testTag = testTag?.let { "$it.dismiss" },
            )
        }
    }
}
