package do_.linux.lindoui.primitives

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import do_.linux.lindoui.foundations.LindoAvatarGlow
import do_.linux.lindoui.foundations.LindoIcon
import do_.linux.lindoui.foundations.LindoTheme
import do_.linux.lindoui.foundations.isLindoSquareAvatarUser
import do_.linux.lindoui.foundations.lindoChromeSp
import do_.linux.lindoui.foundations.resolveLindoAvatarGlow
import do_.linux.lindoui.tokens.LindoCommunityTokens
import do_.linux.lindoui.tokens.LindoTokens

enum class LindoAvatarSize(val dp: Dp) { XS(20.dp), SM(28.dp), MD(36.dp), LG(48.dp), XL(64.dp) }
enum class LindoAvatarShape { CIRCLE, ROUNDED, SQUARE }
enum class LindoAvatarRing { NONE, ACCENT, SUBTLE }

@Immutable
data class LindoAvatarFlair(
    val icon: ImageVector? = null,
    val bgColor: Color? = null,
    val fgColor: Color? = null,
    val label: String? = null,
)

/**
 * Canonical SmartAvatar (`LD-AVATAR`, consolidated from `SmartAvatar` 31x & `GoogleAccountRingAvatar` 6x):
 * - Zero image-loader coupling via optional `imageContent` slot + graceful letter initial fallback
 * - Automatic LINUX DO site rules (`@neo` 10% square + `#00AEFF` ice-blue aura; `g-merchant` `#F5BF03` gold aura)
 * - Lightweight mode collapses to crisp square and disables aura & flair cleanly
 */
@Composable
fun LindoAvatar(
    name: String,
    modifier: Modifier = Modifier,
    username: String? = null,
    primaryGroupName: String? = null,
    autoSiteRules: Boolean? = null,
    size: Dp = LindoAvatarSize.MD.dp,
    shape: LindoAvatarShape? = null,
    glow: LindoAvatarGlow? = null,
    ring: LindoAvatarRing = LindoAvatarRing.NONE,
    flair: LindoAvatarFlair? = null,
    statusEmoji: String? = null,
    online: Boolean = false,
    onClick: (() -> Unit)? = null,
    imageContent: (@Composable (Modifier) -> Unit)? = null,
) {
    val palette = LindoTheme.palette
    val defaults = LindoTheme.defaults
    val effectiveAutoRules = autoSiteRules ?: defaults.avatarAutoSiteRules
    val isLightweight = palette.isLightweight
    val handle = username ?: name

    val isSquare = when {
        shape != null -> shape == LindoAvatarShape.SQUARE
        else -> effectiveAutoRules && isLindoSquareAvatarUser(handle)
    }
    val effectiveGlow = when {
        isLightweight -> LindoAvatarGlow.NONE
        glow != null -> glow
        effectiveAutoRules -> resolveLindoAvatarGlow(handle, primaryGroupName)
        else -> LindoAvatarGlow.NONE
    }
    val glowColor = when (effectiveGlow) {
        LindoAvatarGlow.BLUE -> LindoCommunityTokens.blueGlowColor
        LindoAvatarGlow.GOLD -> LindoCommunityTokens.goldGlowColor
        LindoAvatarGlow.NONE -> null
    }
    val avatarShape = when {
        isLightweight -> RectangleShape
        shape == LindoAvatarShape.ROUNDED -> RoundedCornerShape(6.dp)
        isSquare -> RoundedCornerShape(percent = 12)
        else -> CircleShape
    }
    val initial = name.trim().firstOrNull()?.uppercase() ?: "?"

    // Outer wrapper carries >= 44×44.dp clickable hit target BEFORE inner .size(size) locks the visual avatar dimensions.
    Box(
        modifier = modifier
            .then(
                if (onClick != null) {
                    Modifier
                        .sizeIn(minWidth = LindoTokens.MobileMinHitTarget, minHeight = LindoTokens.MobileMinHitTarget)
                        .clickable(role = Role.Button, onClick = onClick)
                } else {
                    Modifier
                },
            )
            .semantics { contentDescription = name },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .size(size)
                .then(
                    if (glowColor != null) {
                        Modifier.drawWithCache {
                            val minDim = this.size.minDimension
                            val spread = (minDim * 0.16f).coerceIn(2.dp.toPx(), 6.dp.toPx())
                            val corner = minDim * 0.12f
                            onDrawBehind {
                                for (layer in 3 downTo 1) {
                                    val t = layer / 3f
                                    val s = spread * t
                                    val c = glowColor.copy(alpha = 0.08f + (1f - t) * 0.12f)
                                    if (isSquare) {
                                        drawRoundRect(
                                            color = c,
                                            topLeft = Offset(-s, -s),
                                            size = Size(this.size.width + s * 2f, this.size.height + s * 2f),
                                            cornerRadius = CornerRadius(corner + s, corner + s),
                                        )
                                    } else {
                                        drawCircle(color = c, radius = minDim * 0.5f + s, center = center)
                                    }
                                }
                            }
                        }
                    } else {
                        Modifier
                    },
                )
                .then(
                    if (ring != LindoAvatarRing.NONE) {
                        Modifier.border(
                            width = if (ring == LindoAvatarRing.ACCENT) 1.5.dp else 1.dp,
                            color = if (ring == LindoAvatarRing.ACCENT) palette.accent else palette.surface.hairline,
                            shape = avatarShape,
                        )
                    } else {
                        Modifier
                    },
                ),
            contentAlignment = Alignment.Center,
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(avatarShape)
                    .background(palette.surface.subtleSurface)
                    .border(
                        width = if (glowColor != null) 1.dp else LindoTokens.HairlineWidth,
                        color = glowColor?.copy(alpha = 0.55f) ?: palette.surface.hairline,
                        shape = avatarShape,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                if (imageContent != null) {
                    imageContent(Modifier.fillMaxSize())
                } else {
                    Text(
                        text = initial,
                        color = palette.surface.inkSecondary,
                        fontSize = lindoChromeSp((size.value * 0.42f).coerceAtLeast(10f)),
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }

            if (!isLightweight && flair != null && size >= 28.dp) {
                val fSize = when {
                    size >= 60.dp -> 24.dp
                    size >= 48.dp -> 20.dp
                    size >= 36.dp -> 17.dp
                    else -> 14.dp
                }
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .offset(x = 2.dp, y = 2.dp)
                        .size(fSize)
                        .clip(CircleShape)
                        .background(flair.bgColor ?: palette.surface.elevatedSurface)
                        .border(1.dp, palette.surface.canvas, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    if (flair.icon != null) {
                        LindoIcon(
                            imageVector = flair.icon,
                            size = fSize * 0.62f,
                            tint = flair.fgColor ?: palette.surface.inkPrimary,
                        )
                    }
                }
            } else if (!statusEmoji.isNullOrEmpty() && size >= 24.dp) {
                Text(
                    text = statusEmoji,
                    fontSize = lindoChromeSp((size.value * 0.32f).coerceAtLeast(10f)),
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .offset(x = 2.dp, y = 2.dp),
                )
            } else if (online) {
                val dotSize = (size * 0.24f).coerceAtLeast(7.dp)
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .size(dotSize)
                        .clip(CircleShape)
                        .background(palette.semantic.success)
                        .border(1.5.dp, palette.surface.canvas, CircleShape),
                )
            }
        }
    }
}
