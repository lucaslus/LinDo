package do_.linux.lindo.ui

import do_.linux.lindo.ui.theme.*
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.test.*
import androidx.compose.ui.unit.dp
import do_.linux.lindo.core.render.PostBlockNode
import kotlin.test.*

@OptIn(ExperimentalTestApi::class)
class PostSelectionAndQuotePillUiTest {
    @Test
    fun floorSelectionHostAllowsCrossParagraphSelectionAndKeepsCodeCopyInteractive() =
        runDesktopComposeUiTest(width = 480, height = 720) {
            val palette = buildLinDoPalette(isDark = false)
            var quoted: String? = null
            val selectionLog = mutableListOf<String?>()
            val selectionOwner = mutableStateOf<Any?>(null)
            val nodes = listOf(
                PostBlockNode.Paragraph(text = "Alpha first paragraph text"),
                PostBlockNode.Paragraph(text = "Beta second paragraph text"),
                PostBlockNode.CodeBlock(
                    language = "kotlin",
                    code = "val answer = 42"
                )
            )
            setContent {
                val clipboard = LocalClipboardManager.current
                CompositionLocalProvider(
                    LocalPalette provides palette,
                    LocalLinDoAnimations provides false,
                    LocalActiveSelectionOwner provides selectionOwner
                ) {
                    MaterialTheme(colorScheme = buildMaterialSchemeFromPalette(palette)) {
                        Column(
                            Modifier
                                .fillMaxSize()
                                .background(palette.cardSurface)
                                .padding(16.dp)
                        ) {
                            PostRichContent(
                                nodes = nodes,
                                palette = palette,
                                onOpenLink = {},
                                onSelectionChange = { selectionLog += it },
                                onQuoteSelection = { quoted = it }
                            )
                        }
                        // Read clipboard lazily inside test via button assertion below
                        SideEffect { val _unused = clipboard }
                    }
                }
            }
            waitForIdle()

            // Drag across paragraph 1 down into paragraph 2
            val p1 = onNodeWithText("Alpha first paragraph text").fetchSemanticsNode().boundsInRoot
            val p2 = onNodeWithText("Beta second paragraph text").fetchSemanticsNode().boundsInRoot
            onRoot().performMouseInput {
                moveTo(Offset(p1.left + 1f, p1.center.y))
                press()
                moveTo(Offset(p2.right - 1f, p2.center.y))
                release()
            }
            waitUntil(timeoutMillis = 3_000L) {
                onAllNodesWithTag("quote_and_reply_pill").fetchSemanticsNodes().isNotEmpty()
            }
            onNodeWithText("引用并回复").performClick()
            waitForIdle()
            val captured = assertNotNull(quoted)
            assertTrue(captured.contains("Alpha"), "Expected cross-paragraph start slice, got: $captured")
            assertTrue(captured.contains("Beta"), "Expected cross-paragraph end slice, got: $captured")
            assertTrue(captured.contains("\n"), "Expected newline join across paragraphs, got: $captured")
            onAllNodesWithTag("quote_and_reply_pill").assertCountEquals(0)

            // Re-select and confirm clearing shared selection owner hides the pill (scroll/blank-tap contract)
            onRoot().performMouseInput {
                moveTo(Offset(p1.left + 1f, p1.center.y))
                press()
                moveTo(Offset(p1.right - 1f, p1.center.y))
                release()
            }
            waitUntil(timeoutMillis = 3_000L) {
                onAllNodesWithTag("quote_and_reply_pill").fetchSemanticsNodes().isNotEmpty()
            }
            runOnIdle { selectionOwner.value = null }
            waitForIdle()
            onAllNodesWithTag("quote_and_reply_pill").assertCountEquals(0)

            // Code block copy button remains interactive inside DisableSelection toolbar
            onNodeWithText("复制代码").performClick()
            waitForIdle()
            onNodeWithText("已复制").assertIsDisplayed()
        }

    @Test
    fun subwindowDialogsInsideFloorSelectionHostDoNotLeakOuterSelectionRegistrar() =
        runDesktopComposeUiTest(width = 520, height = 820) {
            val palette = buildLinDoPalette(isDark = true)
            val selectionOwner = mutableStateOf<Any?>(null)
            var quoted: String? = null
            val selectionLog = mutableListOf<String?>()
            var showFootnote by mutableStateOf(false)
            val nodes = listOf(
                PostBlockNode.Paragraph(text = "Floor body text before dialogs"),
                PostBlockNode.ImageGallery(
                    urls = listOf(
                        "https://linux.do/uploads/default/original/3X/a/a/test-one.png",
                        "https://linux.do/uploads/default/original/3X/b/b/test-two.png"
                    ),
                    captions = listOf("Lightbox Caption Alpha", "Lightbox Caption Beta"),
                    widths = listOf(320, 320),
                    heights = listOf(180, 180)
                ),
                PostBlockNode.CodeBlock(
                    language = "mermaid",
                    code = "graph TD\nA[Start Node] --> B[End Node]"
                ),
                PostBlockNode.Unsupported(
                    label = "数学公式",
                    text = "\\alpha + \\beta = \\gamma",
                    kind = do_.linux.lindo.core.copy.UnsupportedBlockKind.MATH.wireKey
                )
            )
            setContent {
                val clipboard = LocalClipboardManager.current
                CompositionLocalProvider(
                    LocalPalette provides palette,
                    LocalLinDoAnimations provides false,
                    LocalActiveSelectionOwner provides selectionOwner
                ) {
                    MaterialTheme(colorScheme = buildMaterialSchemeFromPalette(palette)) {
                        Column(
                            Modifier
                                .fillMaxSize()
                                .background(palette.cardSurface)
                                .padding(16.dp)
                        ) {
                            PostRichContent(
                                nodes = nodes,
                                palette = palette,
                                onOpenLink = {},
                                onSelectionChange = { selectionLog += it },
                                onQuoteSelection = { quoted = it }
                            )
                            if (showFootnote) {
                                FootnotePopoverDialog(
                                    footnote = FootnoteDefinition(
                                        id = "fn1",
                                        label = "脚注 [1]",
                                        text = "Footnote selectable body text"
                                    ),
                                    onDismiss = { showFootnote = false }
                                )
                            }
                        }
                        SideEffect { val _unused = clipboard }
                    }
                }
            }
            waitForIdle()

            // 0. Pre-select outer floor text so quote pill appears, then open Lightbox and verify outer pill auto-clears cleanly
            val preBounds = onNodeWithText("Floor body text before dialogs").fetchSemanticsNode().boundsInRoot
            onRoot().performMouseInput {
                moveTo(Offset(preBounds.left + 2f, preBounds.center.y))
                press()
                moveTo(Offset(preBounds.right - 2f, preBounds.center.y))
                release()
                exit()
            }
            waitUntil(timeoutMillis = 3_000L) {
                onAllNodesWithTag("quote_and_reply_pill").fetchSemanticsNodes().isNotEmpty()
            }

            // 1. Open PostImageLightboxDialog from inside FloorSelectionHost and trigger touch/mouse selection gestures on dialog text
            onNodeWithContentDescription("Lightbox Caption Alpha").performClick()
            waitForIdle()
            onAllNodesWithTag("quote_and_reply_pill").assertCountEquals(0)
            assertEquals(null, selectionLog.lastOrNull())
            onNodeWithText("Lightbox Caption Alpha").assertIsDisplayed()
            onNodeWithText("1 / 2").assertIsDisplayed()

            onNodeWithText("1 / 2").performTouchInput { longClick() }
            waitForIdle()
            onNodeWithText("1 / 2").performMouseInput {
                moveTo(Offset(2f, centerY))
                press()
                moveTo(Offset(right - 2f, centerY))
                release()
                exit()
            }
            waitForIdle()
            onNodeWithText("Lightbox Caption Alpha").performMouseInput {
                moveTo(Offset(2f, centerY))
                press()
                moveTo(Offset(right - 2f, centerY))
                release()
                exit()
            }
            waitForIdle()
            onNodeWithText("Lightbox Caption Alpha").performTouchInput { longClick() }
            waitForIdle()
            if (onAllNodesWithContentDescription("关闭图片预览").fetchSemanticsNodes().isNotEmpty()) {
                onNodeWithContentDescription("关闭图片预览").performClick()
                waitForIdle()
            }

            // 2. Open AcademicPreviewDialog (Mermaid) from inside FloorSelectionHost and trigger touch/mouse selection gestures
            onNodeWithTag("mermaid_render_preview_btn").performClick()
            waitForIdle()
            onNodeWithTag("academic_preview_dialog").assertIsDisplayed()
            onNodeWithText("Mermaid 图表预览").performTouchInput { longClick() }
            waitForIdle()
            val mermaidStepInDialog = onNode(
                hasText("Start Node", substring = true) and hasAnyAncestor(hasTestTag("academic_preview_dialog"))
            )
            mermaidStepInDialog.performTouchInput { longClick() }
            waitForIdle()
            mermaidStepInDialog.performMouseInput {
                moveTo(Offset(2f, centerY))
                press()
                moveTo(Offset(right - 2f, centerY))
                release()
                exit()
            }
            waitForIdle()

            // Switch to raw source inside AcademicPreviewDialog and verify its own inner SelectionContainer works cleanly
            onNode(
                hasText("源码") and hasAnyAncestor(hasTestTag("academic_preview_dialog"))
            ).performClick()
            waitForIdle()
            onNode(
                hasText("graph TD", substring = true) and hasAnyAncestor(hasTestTag("academic_preview_dialog"))
            ).performMouseInput {
                moveTo(Offset(2f, centerY))
                press()
                moveTo(Offset(40f, centerY))
                release()
                exit()
            }
            waitForIdle()
            onNodeWithContentDescription("关闭").performClick()
            waitForIdle()

            // 3. Open AcademicPreviewDialog (Math) and verify both title isolation and inner formula SelectionContainer work
            onNodeWithTag("math_render_preview_btn").performClick()
            waitForIdle()
            onNodeWithText("数学公式预览").performTouchInput { longClick() }
            waitForIdle()
            onNode(
                hasText("α + β = γ") and hasAnyAncestor(hasTestTag("academic_preview_dialog"))
            ).performMouseInput {
                moveTo(Offset(2f, centerY))
                press()
                moveTo(Offset(right - 2f, centerY))
                release()
                exit()
            }
            waitForIdle()
            onNodeWithContentDescription("关闭").performClick()
            waitForIdle()

            // 3b. Open FootnotePopoverDialog and verify header isolation + body local SelectionContainer
            runOnIdle { showFootnote = true }
            waitForIdle()
            onNodeWithText("脚注 [1]").performTouchInput { longClick() }
            waitForIdle()
            onNodeWithText("Footnote selectable body text").performMouseInput {
                moveTo(Offset(2f, centerY))
                press()
                moveTo(Offset(right - 2f, centerY))
                release()
                exit()
            }
            waitForIdle()
            onNodeWithContentDescription("关闭脚注").performClick()
            waitForIdle()

            // 4. Verify outer floor selection & quote pill work cleanly on the very first touch long-press AND mouse drag after dialog/button focus sessions
            onNodeWithText("Floor body text before dialogs").performTouchInput { longClick() }
            waitUntil(timeoutMillis = 3_000L) {
                onAllNodesWithTag("quote_and_reply_pill").fetchSemanticsNodes().isNotEmpty()
            }
            onNodeWithText("引用并回复").performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.OnClick)
            waitForIdle()
            val quotedWord = assertNotNull(quoted)
            assertTrue(
                "Floor body text before dialogs".contains(quotedWord),
                "Expected quoted word from outer floor text after dialog sessions, got: $quotedWord"
            )
            assertEquals(null, selectionLog.lastOrNull())
            onAllNodesWithTag("quote_and_reply_pill").assertCountEquals(0)

            // 5. Also verify mouse drag selection + quote pill click still works end-to-end
            quoted = null
            val postDialogBounds = onNodeWithText("Floor body text before dialogs").fetchSemanticsNode().boundsInRoot
            onRoot().performMouseInput {
                moveTo(Offset(postDialogBounds.left + 2f, postDialogBounds.center.y))
                press()
                moveTo(Offset(postDialogBounds.right - 2f, postDialogBounds.center.y))
                release()
            }
            waitUntil(timeoutMillis = 3_000L) {
                onAllNodesWithTag("quote_and_reply_pill").fetchSemanticsNodes().isNotEmpty()
            }
            onNodeWithText("引用并回复").performClick()
            waitForIdle()
            assertEquals("Floor body text before dialogs", quoted)
            onAllNodesWithTag("quote_and_reply_pill").assertCountEquals(0)
        }
}
