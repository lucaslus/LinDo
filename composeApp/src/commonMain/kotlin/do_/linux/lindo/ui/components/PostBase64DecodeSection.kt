// @contract
// Owned state:    local expand/collapse & copied feedback state per detected Base64 block
// Inputs/Events:  PostRichRunsBase64Section, PostCodeBlockBase64Section, PostBase64DecodeSection
// Forbidden:      inflating PostRichContentBody bytecode; network I/O
// Log tag:        [ui.base64_decode]
// Targeted test:  scripts/fast-verify.sh --compose-only

package do_.linux.lindo.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.DisableSelection
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import do_.linux.lindo.core.render.Base64CipherDetector
import do_.linux.lindo.core.render.DetectedBase64Snippet
import do_.linux.lindo.core.render.RichText
import do_.linux.lindo.ui.theme.LinDoThemePalette
import kotlinx.coroutines.delay

@Composable
internal fun PostRichRunsBase64Section(
    rich: RichText,
    palette: LinDoThemePalette,
    onOpenLink: ((String) -> Unit)? = null
) {
    val items = remember(rich) { Base64CipherDetector.detectFromRichRuns(rich.runs) }
    if (items.isNotEmpty()) {
        PostBase64DecodeSection(items = items, palette = palette, onOpenLink = onOpenLink)
    }
}

@Composable
internal fun PostCodeBlockBase64Section(
    code: String,
    palette: LinDoThemePalette,
    onOpenLink: ((String) -> Unit)? = null
) {
    val items = remember(code) { Base64CipherDetector.detectFromPlainText(code) }
    if (items.isNotEmpty()) {
        PostBase64DecodeSection(items = items, palette = palette, onOpenLink = onOpenLink)
    }
}

@Composable
internal fun PostBase64DecodeSection(
    items: List<DetectedBase64Snippet>,
    palette: LinDoThemePalette,
    onOpenLink: ((String) -> Unit)? = null
) {
    if (items.isEmpty()) return
    val clipboard = LocalClipboardManager.current
    var expanded by remember(items) { mutableStateOf(false) }
    var copiedIndex by remember(items) { mutableIntStateOf(-1) }

    LaunchedEffect(copiedIndex) {
        if (copiedIndex >= 0) {
            delay(1_800L)
            copiedIndex = -1
        }
    }

    DisableSelection {
        if (!expanded) {
            val countSuffix = if (items.size > 1) " (${items.size})" else ""
            Row(
                modifier = Modifier
                    .padding(top = 4.dp)
                    .testTag("post_base64_decode_pill")
                    .clip(CircleShape)
                    .background(palette.subtleSurface.copy(alpha = 0.78f))
                    .border(0.5.dp, palette.hairline, CircleShape)
                    .clickable { expanded = true }
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                Icon(
                    imageVector = LinDoIcons.Code,
                    contentDescription = null,
                    tint = palette.brandGold,
                    modifier = Modifier.size(12.5.dp)
                )
                Text(
                    text = "识别到 Base64$countSuffix · 一键解码",
                    fontSize = 11.8.sp,
                    lineHeight = 15.sp,
                    fontWeight = FontWeight.Medium,
                    color = palette.inkSecondary,
                    maxLines = 1
                )
            }
        } else {
            Column(
                modifier = Modifier
                    .padding(top = 4.dp)
                    .fillMaxWidth()
                    .testTag("post_base64_decode_panel")
                    .clip(RoundedCornerShape(10.dp))
                    .background(palette.subtleSurface.copy(alpha = 0.72f))
                    .border(0.5.dp, palette.hairline, RoundedCornerShape(10.dp))
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(
                        imageVector = LinDoIcons.Code,
                        contentDescription = null,
                        tint = palette.brandGold,
                        modifier = Modifier.size(12.5.dp)
                    )
                    Spacer(Modifier.width(5.dp))
                    Text(
                        text = "Base64 解码结果",
                        fontSize = 11.8.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.inkSecondary,
                        modifier = Modifier.weight(1f)
                    )
                    Text(
                        text = "收起",
                        fontSize = 11.5.sp,
                        color = palette.inkTertiary,
                        modifier = Modifier
                            .clip(RoundedCornerShape(4.dp))
                            .clickable { expanded = false }
                            .padding(horizontal = 6.dp, vertical = 2.dp)
                    )
                }

                items.forEachIndexed { idx, item ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(8.dp))
                            .background(palette.cardSurface)
                            .border(0.5.dp, palette.hairline, RoundedCornerShape(8.dp))
                            .padding(horizontal = 9.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = item.encoded,
                                fontSize = 10.8.sp,
                                lineHeight = 14.sp,
                                fontFamily = FontFamily.Monospace,
                                color = palette.inkTertiary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = item.decoded,
                                fontSize = 13.sp,
                                lineHeight = 18.sp,
                                color = if (item.isUrl && onOpenLink != null) palette.activeChipText else palette.inkPrimary,
                                modifier = if (item.isUrl && onOpenLink != null) {
                                    Modifier.clickable { onOpenLink(item.decoded) }
                                } else {
                                    Modifier
                                }
                            )
                        }
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(palette.subtleSurface)
                                .clickable {
                                    clipboard.setText(AnnotatedString(item.decoded))
                                    copiedIndex = idx
                                }
                                .padding(horizontal = 8.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Icon(
                                imageVector = LinDoIcons.Copy,
                                contentDescription = null,
                                tint = if (copiedIndex == idx) palette.brandGold else palette.inkSecondary,
                                modifier = Modifier.size(12.dp)
                            )
                            Text(
                                text = if (copiedIndex == idx) "已复制" else "复制",
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium,
                                color = if (copiedIndex == idx) palette.brandGold else palette.inkSecondary,
                                maxLines = 1
                            )
                        }
                    }
                }
            }
        }
    }
}
