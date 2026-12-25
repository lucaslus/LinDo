package do_.linux.lindoui.patterns

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoDivider
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoButton
import do_.linux.lindoui.primitives.LindoButtonSize
import do_.linux.lindoui.primitives.LindoButtonVariant
import do_.linux.lindoui.primitives.LindoIconButton
import do_.linux.lindoui.primitives.LindoIconButtonTone
import do_.linux.lindoui.primitives.LindoSkeleton
import do_.linux.lindoui.primitives.LindoSpinner
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoAttachmentKind { FILE, IMAGE }
enum class LindoAttachmentState { READY, LOADING, FAILED }

/**
 * File / image attachment preview card (`LD-ATTACHMENT-CARD`):
 * - `FILE`: compact capsule with icon, truncated filename, tabular file size, and strict sibling retry/remove buttons
 * - `IMAGE`: thumbnail preview card with `LindoSkeleton`/`LindoSpinner` loading state, `FAILED` retry overlay, and sibling remove button
 * - Zero nested clickable containers; every interactive action enforces `>= 44.dp x 44.dp` hit target
 */
@Composable
fun LindoFileAttachmentCard(
    fileName: String,
    modifier: Modifier = Modifier,
    kind: LindoAttachmentKind = LindoAttachmentKind.FILE,
    fileSizeLabel: String? = null,
    thumbnailUrl: String? = null,
    imageContent: (@Composable (Modifier) -> Unit)? = null,
    state: LindoAttachmentState = LindoAttachmentState.READY,
    errorText: String? = null,
    onClick: (() -> Unit)? = null,
    onRetry: (() -> Unit)? = null,
    onRemove: (() -> Unit)? = null,
    testTag: String? = null,
) {
    @Suppress("UNUSED_VARIABLE")
    val urlMetadata = thumbnailUrl

    if (kind == LindoAttachmentKind.IMAGE) {
        ImageAttachmentCard(
            fileName = fileName,
            fileSizeLabel = fileSizeLabel,
            imageContent = imageContent,
            state = state,
            errorText = errorText,
            onClick = onClick,
            onRetry = onRetry,
            onRemove = onRemove,
            testTag = testTag,
            modifier = modifier,
        )
    } else {
        FileAttachmentCapsule(
            fileName = fileName,
            fileSizeLabel = fileSizeLabel,
            state = state,
            errorText = errorText,
            onClick = onClick,
            onRetry = onRetry,
            onRemove = onRemove,
            testTag = testTag,
            modifier = modifier,
        )
    }
}

@Composable
private fun FileAttachmentCapsule(
    fileName: String,
    fileSizeLabel: String?,
    state: LindoAttachmentState,
    errorText: String?,
    onClick: (() -> Unit)?,
    onRetry: (() -> Unit)?,
    onRemove: (() -> Unit)?,
    testTag: String?,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val isFailed = state == LindoAttachmentState.FAILED
    val bg = if (isFailed) palette.semantic.dangerBg else palette.surface.subtleSurface
    val borderColor = if (isFailed) palette.semantic.dangerBorder else palette.surface.hairline
    val subText = when {
        isFailed -> errorText?.takeIf { it.isNotBlank() } ?: "上传或加载失败"
        !fileSizeLabel.isNullOrBlank() -> fileSizeLabel
        else -> null
    }

    Row(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .clip(shape)
            .background(bg)
            .border(LindoTokens.HairlineWidth, borderColor, shape)
            .padding(start = 10.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.body") else Modifier)
                .then(
                    if (onClick != null && state == LindoAttachmentState.READY) {
                        Modifier.clickable(role = Role.Button, onClick = onClick)
                    } else {
                        Modifier
                    },
                )
                .padding(vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            when (state) {
                LindoAttachmentState.LOADING -> LindoSpinner(size = 15.dp, color = palette.accent, label = "加载附件")
                LindoAttachmentState.FAILED -> LindoIcon(
                    imageVector = LindoIcons.AlertTriangle,
                    size = 16.dp,
                    tint = palette.semantic.danger,
                )
                LindoAttachmentState.READY -> LindoIcon(
                    imageVector = LindoIcons.Paperclip,
                    size = 16.dp,
                    tint = palette.surface.inkSecondary,
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = fileName,
                    color = if (isFailed) palette.semantic.danger else palette.surface.inkPrimary,
                    fontSize = lindoReadingSp(13.5f),
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (!subText.isNullOrBlank()) {
                    Text(
                        text = subText,
                        color = if (isFailed) palette.semantic.danger else palette.surface.inkTertiary,
                        style = TextStyle(
                            fontSize = lindoMetaSp(11.5f),
                            fontFeatureSettings = "tnum",
                        ),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }

        if (isFailed && onRetry != null) {
            LindoIconButton(
                icon = LindoIcons.Refresh,
                contentDescription = "重试附件 $fileName",
                size = LindoButtonSize.SM,
                tone = LindoIconButtonTone.DANGER,
                onClick = onRetry,
                testTag = testTag?.let { "$it.retry" },
            )
        }
        if (onRemove != null) {
            LindoIconButton(
                icon = LindoIcons.Close,
                contentDescription = "移除附件 $fileName",
                size = LindoButtonSize.SM,
                onClick = onRemove,
                testTag = testTag?.let { "$it.remove" },
            )
        }
    }
}

@Composable
private fun ImageAttachmentCard(
    fileName: String,
    fileSizeLabel: String?,
    imageContent: (@Composable (Modifier) -> Unit)?,
    state: LindoAttachmentState,
    errorText: String?,
    onClick: (() -> Unit)?,
    onRetry: (() -> Unit)?,
    onRemove: (() -> Unit)?,
    testTag: String?,
    modifier: Modifier = Modifier,
) {
    val palette = LindoTheme.palette
    val shape = palette.shape(LindoRadiusToken.SM)
    val isFailed = state == LindoAttachmentState.FAILED
    val borderColor = if (isFailed) palette.semantic.dangerBorder else palette.surface.hairline

    Column(
        modifier = modifier
            .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
            .widthIn(min = 160.dp, max = 240.dp)
            .clip(shape)
            .background(palette.surface.subtleSurface)
            .border(LindoTokens.HairlineWidth, borderColor, shape),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(108.dp)
                .background(if (isFailed) palette.semantic.dangerBg else palette.surface.canvas),
        ) {
            // Preview surface is a strict sibling of remove/retry buttons — never nested!
            when (state) {
                LindoAttachmentState.LOADING -> {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        LindoSkeleton(height = 108.dp)
                        LindoSpinner(size = 18.dp, color = palette.accent, label = "加载图片")
                    }
                }
                LindoAttachmentState.FAILED -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(horizontal = 10.dp, vertical = 8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
                    ) {
                        LindoIcon(imageVector = LindoIcons.AlertTriangle, size = 18.dp, tint = palette.semantic.danger)
                        Text(
                            text = errorText?.takeIf { it.isNotBlank() } ?: "图片加载失败",
                            color = palette.semantic.danger,
                            fontSize = lindoMetaSp(11.5f),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (onRetry != null) {
                            LindoButton(
                                text = "重试",
                                onClick = onRetry,
                                variant = LindoButtonVariant.TONAL,
                                size = LindoButtonSize.SM,
                                testTag = testTag?.let { "$it.retry" },
                            )
                        }
                    }
                }
                LindoAttachmentState.READY -> {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.body") else Modifier)
                            .then(
                                if (onClick != null) {
                                    Modifier.clickable(role = Role.Button, onClick = onClick)
                                } else {
                                    Modifier
                                },
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (imageContent != null) {
                            imageContent(Modifier.fillMaxSize())
                        } else {
                            LindoIcon(
                                imageVector = LindoIcons.Image,
                                size = 24.dp,
                                tint = palette.surface.inkTertiary,
                            )
                        }
                    }
                }
            }

            if (onRemove != null) {
                Box(modifier = Modifier.align(Alignment.TopEnd)) {
                    LindoIconButton(
                        icon = LindoIcons.Close,
                        contentDescription = "移除图片 $fileName",
                        size = LindoButtonSize.SM,
                        onClick = onRemove,
                        testTag = testTag?.let { "$it.remove" },
                    )
                }
            }
        }

        LindoDivider(soft = true)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                text = fileName,
                color = palette.surface.inkPrimary,
                fontSize = lindoMetaSp(12f),
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (!fileSizeLabel.isNullOrBlank()) {
                Text(
                    text = fileSizeLabel,
                    color = palette.surface.inkTertiary,
                    style = TextStyle(
                        fontSize = lindoMetaSp(11.5f),
                        fontFeatureSettings = "tnum",
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}
