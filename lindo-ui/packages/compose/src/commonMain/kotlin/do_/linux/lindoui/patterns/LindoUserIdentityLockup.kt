package do_.linux.lindoui.patterns

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.lindoMetaSp
import do_.linux.lindoui.foundations.lindoReadingSp
import do_.linux.lindoui.primitives.LindoAvatar
import do_.linux.lindoui.primitives.LindoAvatarFlair
import do_.linux.lindoui.primitives.LindoBadge
import do_.linux.lindoui.primitives.LindoBadgeKind
import do_.linux.lindoui.primitives.LindoUserTitleTag
import do_.linux.lindoui.tokens.LindoIcons
import do_.linux.lindoui.tokens.LindoRadiusToken
import do_.linux.lindoui.tokens.LindoTokens
import kotlinx.coroutines.delay

enum class LindoUserLockupVariant { HERO, COMPACT, INLINE }

/**
 * Unified user identity header lockup (`LD-USER-LOCKUP`, directly fixes `LD-222`):
 * - Normalizes `@username` without double `@@`
 * - Uses wrapping `FlowRow` so `Lv.N` & `titleTag` wrap cleanly onto the next line instead of squashing `@handle`
 * - Enforces zero nested interactive clickables & `>= 44.dp` hit target on copyable handle
 */
@Composable
fun LindoUserIdentityLockup(
    displayName: String,
    username: String,
    modifier: Modifier = Modifier,
    avatarContent: (@Composable (Modifier) -> Unit)? = null,
    avatarFlair: LindoAvatarFlair? = null,
    primaryGroupName: String? = null,
    trustLevel: Int? = null,
    titleTag: String? = null,
    merchantGroupTitle: Boolean = false,
    variant: LindoUserLockupVariant = LindoUserLockupVariant.COMPACT,
    copyableHandle: Boolean = false,
    onCopyHandle: ((String) -> Unit)? = null,
    onClick: (() -> Unit)? = null,
    actions: (@Composable RowScope.() -> Unit)? = null,
    testTag: String? = null,
) {
    val cleanUsername = username.trim().trimStart('@').trim()
    val handleText = if (cleanUsername.isNotEmpty()) "@$cleanUsername" else ""
    val avatarSize = when (variant) {
        LindoUserLockupVariant.HERO -> 56.dp
        LindoUserLockupVariant.COMPACT -> 44.dp
        LindoUserLockupVariant.INLINE -> 28.dp
    }
    val wholeClick = if (!copyableHandle && actions == null) onClick else null
    val partialClick = if (copyableHandle || actions != null) onClick else null

    val rootMod = modifier
        .then(if (!testTag.isNullOrBlank()) Modifier.testTag(testTag) else Modifier)
        .fillMaxWidth()
        .then(
            if (wholeClick != null) {
                Modifier
                    .heightIn(min = LindoTokens.MobileMinHitTarget)
                    .clickable(role = Role.Button, onClick = wholeClick)
            } else {
                Modifier
            },
        )

    Column(
        modifier = rootMod,
        verticalArrangement = Arrangement.spacedBy(if (variant == LindoUserLockupVariant.HERO) 10.dp else 4.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = if (variant == LindoUserLockupVariant.INLINE) Alignment.CenterVertically else Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(if (variant == LindoUserLockupVariant.INLINE) 8.dp else 12.dp),
        ) {
            Box(
                modifier = if (partialClick != null) {
                    Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clickable(role = Role.Button, onClick = partialClick)
                } else {
                    Modifier
                },
                contentAlignment = Alignment.Center,
            ) {
                LindoAvatar(
                    name = displayName.ifBlank { cleanUsername },
                    username = cleanUsername.ifEmpty { displayName },
                    primaryGroupName = primaryGroupName,
                    flair = avatarFlair,
                    size = avatarSize,
                    imageContent = avatarContent,
                )
            }

            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(if (variant == LindoUserLockupVariant.INLINE) 2.dp else 4.dp),
            ) {
                LockupDisplayName(
                    displayName = displayName.ifBlank { cleanUsername },
                    variant = variant,
                    onClick = partialClick,
                )
                LockupHandleAndBadgesRow(
                    handleText = handleText,
                    trustLevel = trustLevel,
                    titleTag = titleTag,
                    merchantGroupTitle = merchantGroupTitle,
                    copyableHandle = copyableHandle,
                    onCopyHandle = onCopyHandle,
                    testTag = testTag,
                )
            }

            if (actions != null && variant != LindoUserLockupVariant.HERO) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    content = actions,
                )
            }
        }

        if (actions != null && variant == LindoUserLockupVariant.HERO) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                content = actions,
            )
        }
    }
}

@Composable
private fun LockupDisplayName(
    displayName: String,
    variant: LindoUserLockupVariant,
    onClick: (() -> Unit)?,
) {
    val palette = LindoTheme.palette
    val fontSize = when (variant) {
        LindoUserLockupVariant.HERO -> lindoReadingSp(18f)
        LindoUserLockupVariant.COMPACT -> lindoReadingSp(15.5f)
        LindoUserLockupVariant.INLINE -> lindoReadingSp(14f)
    }
    val textMod = if (onClick != null) {
        Modifier
            .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
            .clickable(role = Role.Button, onClick = onClick)
    } else {
        Modifier
    }
    Box(modifier = textMod, contentAlignment = Alignment.CenterStart) {
        Text(
            text = displayName,
            color = palette.surface.inkPrimary,
            fontSize = fontSize,
            fontWeight = FontWeight.SemiBold,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LockupHandleAndBadgesRow(
    handleText: String,
    trustLevel: Int?,
    titleTag: String?,
    merchantGroupTitle: Boolean,
    copyableHandle: Boolean,
    onCopyHandle: ((String) -> Unit)?,
    testTag: String?,
) {
    if (handleText.isEmpty() && (trustLevel == null || trustLevel < 0) && titleTag.isNullOrBlank()) return
    val palette = LindoTheme.palette
    @Suppress("DEPRECATION")
    val clipboard = LocalClipboardManager.current
    val currentOnCopy by rememberUpdatedState(onCopyHandle)
    var copied by remember(handleText) { mutableStateOf(false) }

    LaunchedEffect(copied) {
        if (copied) {
            delay(1600L)
            copied = false
        }
    }

    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
        itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        if (handleText.isNotEmpty()) {
            if (copyableHandle) {
                val shape = palette.shape(LindoRadiusToken.XS)
                Row(
                    modifier = Modifier
                        .then(if (!testTag.isNullOrBlank()) Modifier.testTag("$testTag.handle") else Modifier)
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clip(shape)
                        .clickable(role = Role.Button) {
                            clipboard.setText(AnnotatedString(handleText))
                            copied = true
                            currentOnCopy?.invoke(handleText)
                        }
                        .semantics { contentDescription = if (copied) "已复制 $handleText" else "复制用户名 $handleText" }
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = handleText,
                        color = if (copied) palette.accent else palette.surface.inkSecondary,
                        fontSize = lindoMetaSp(12.5f),
                        softWrap = true,
                    )
                    LindoIcon(
                        imageVector = if (copied) LindoIcons.Check else LindoIcons.Copy,
                        contentDescription = null,
                        size = 12.dp,
                        tint = if (copied) palette.accent else palette.surface.inkTertiary,
                    )
                }
            } else {
                Text(
                    text = handleText,
                    color = palette.surface.inkSecondary,
                    fontSize = lindoMetaSp(12.5f),
                    softWrap = true,
                )
            }
        }
        if (trustLevel != null && trustLevel >= 0) {
            LindoBadge(kind = LindoBadgeKind.TRUST_LEVEL, level = trustLevel)
        }
        if (!titleTag.isNullOrBlank()) {
            LindoUserTitleTag(title = titleTag, merchantGroupTitle = merchantGroupTitle)
        }
    }
}
