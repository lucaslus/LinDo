package do_.linux.lindo

import do_.linux.lindo.core.site.LinuxDoEmojiCatalog
import do_.linux.lindo.ui.components.parseTopicTitleSegments
import do_.linux.lindo.ui.components.resolvePlainTopicTitle
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class TopicTitleEmojiTest {
    @Test
    fun standardShortcodeResolvesToUnicodeWithoutBreakingPortColons() {
        val plain = resolvePlainTopicTitle("分享开源工具 :tada: :rocket: http://127.0.0.1:8080")
        assertEquals("分享开源工具 🎉 🚀 http://127.0.0.1:8080", plain)
    }

    @Test
    fun fancyTitleExtractsCustomEmojiImageAndStandardUnicode() {
        val fancy =
            """太强了 <img src="https://cdn3.linux.do/images/emoji/twemoji/tada.png?v=12" title=":tada:" class="emoji" alt=":tada:"> """ +
                """<img src="/uploads/default/original/3X/a/b/custom.png" title=":bili_01:" class="emoji emoji-custom" alt=":bili_01:">"""
        val segs = parseTopicTitleSegments("太强了 :tada: :bili_01:", fancy)
        assertTrue(segs.any { it.text == "🎉" && it.emojiUrl == null })
        val custom = segs.firstOrNull { it.emojiAlt == ":bili_01:" }
        assertNotNull(custom)
        assertEquals("https://linux.do/uploads/default/original/3X/a/b/custom.png", custom.emojiUrl)
    }

    @Test
    fun registeredCustomEmojiShortcodeResolvesWithoutFancyTitle() {
        LinuxDoEmojiCatalog.registerSingleEmojiUrl(
            "linuxdo_title_unit_test",
            "https://linux.do/uploads/default/test_title_emoji.png"
        )
        val segs = parseTopicTitleSegments("标题 :linuxdo_title_unit_test: 测试")
        val custom = segs.firstOrNull { it.emojiAlt == ":linuxdo_title_unit_test:" }
        assertNotNull(custom)
        assertEquals("https://linux.do/uploads/default/test_title_emoji.png", custom.emojiUrl)
    }
}
