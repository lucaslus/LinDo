package do_.linux.lindo.core.site

import do_.linux.lindo.core.model.PostItemModel
import do_.linux.lindo.core.model.TopicDetailModel
import do_.linux.lindo.core.model.TopicSummary

internal enum class MarkdownExportScope(val key: String, val label: String) {
    OP("op", "仅主楼"),
    LOADED("loaded", "已加载楼层"),
    FULL_RAW("full_raw", "整帖全文 (/raw)")
}

/**
 * 平台侧帖子 Markdown 保存 / 分享钩子（Android 通过 SAF CreateDocument 与 FileProvider Share 挂载）
 */
object PlatformTopicExport {
    @Volatile
    var saveMarkdownFile: ((suggestedFileName: String, content: String, onResult: (Boolean, String) -> Unit) -> Unit)? = null

    @Volatile
    var shareMarkdownFile: ((suggestedFileName: String, content: String, onResult: (Boolean, String) -> Unit) -> Unit)? = null
}

/**
 * 帖子导出为标准 Markdown 文档（支持 YAML Frontmatter、/raw 原文优先与 cookedHtml 兜底转换）
 */
object TopicMarkdownExporter {
    private val preCodeRegex = Regex(
        """<pre[^>]*>\s*<code(?:\s+class="([^"]*)")?[^>]*>([\s\S]*?)</code>\s*</pre>""",
        RegexOption.IGNORE_CASE
    )
    private val headingRegex = Regex("""<h([1-6])[^>]*>([\s\S]*?)</h\1>""", RegexOption.IGNORE_CASE)
    private val blockquoteRegex = Regex("""<blockquote[^>]*>([\s\S]*?)</blockquote>""", RegexOption.IGNORE_CASE)
    private val anchorRegex = Regex("""<a[^>]+href="([^"]+)"[^>]*>([\s\S]*?)</a>""", RegexOption.IGNORE_CASE)
    private val imgRegex = Regex("""<img[^>]*src="([^"]+)"[^>]*>""", RegexOption.IGNORE_CASE)
    private val altAttrRegex = Regex("""alt="([^"]*)"""", RegexOption.IGNORE_CASE)
    private val strongRegex = Regex("""<(?:strong|b)[^>]*>([\s\S]*?)</(?:strong|b)>""", RegexOption.IGNORE_CASE)
    private val emRegex = Regex("""<(?:em|i)[^>]*>([\s\S]*?)</(?:em|i)>""", RegexOption.IGNORE_CASE)
    private val delRegex = Regex("""<(?:del|s)[^>]*>([\s\S]*?)</(?:del|s)>""", RegexOption.IGNORE_CASE)
    private val inlineCodeRegex = Regex("""<code[^>]*>([\s\S]*?)</code>""", RegexOption.IGNORE_CASE)
    private val liRegex = Regex("""<li[^>]*>([\s\S]*?)</li>""", RegexOption.IGNORE_CASE)
    private val brRegex = Regex("""<br\s*/?>""", RegexOption.IGNORE_CASE)
    private val hrRegex = Regex("""<hr\s*/?>""", RegexOption.IGNORE_CASE)
    private val blockCloseRegex = Regex("""</(?:p|div|ul|ol|section|article|table|tr)>""", RegexOption.IGNORE_CASE)
    private val asideQuoteRegex = Regex("""<aside[^>]*class="[^"]*quote[^"]*"[^>]*>([\s\S]*?)</aside>""", RegexOption.IGNORE_CASE)
    private val stripTagRegex = Regex("""<[^>]+>""")
    private val langClassRegex = Regex("""(?:lang|language)-([A-Za-z0-9_+#.-]+)""", RegexOption.IGNORE_CASE)
    private val multiBlankRegex = Regex("""\n{3,}""")
    private val invalidFileNameChars = Regex("""[<>:"/\\|?*\u0000-\u001F]+""")
    private val whitespaceCollapse = Regex("""\s+""")

    fun sanitizeFileName(raw: String): String {
        val cleaned = raw
            .replace(invalidFileNameChars, " ")
            .replace(whitespaceCollapse, " ")
            .trim()
            .trim('.', ' ')
        return cleaned.take(60).ifBlank { "topic" }
    }

    fun buildFileName(topicId: Int, title: String): String {
        val slug = sanitizeFileName(title)
        return "lindo-${topicId}-${slug}.md"
    }

    private fun decodeHtmlEntities(input: String): String {
        if (input.isEmpty() || !input.contains('&')) return input
        return input
            .replace("&nbsp;", " ")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
            .replace("&#x27;", "'")
            .replace("&#x2F;", "/")
            .replace("&amp;", "&")
    }

    private fun normalizeUrl(href: String): String {
        val trimmed = href.trim()
        return when {
            trimmed.startsWith("//") -> "https:$trimmed"
            trimmed.startsWith("/") -> "https://linux.do$trimmed"
            else -> trimmed
        }
    }

    fun htmlToMarkdownFallback(html: String): String {
        if (html.isBlank()) return ""
        var text = html.replace("\r\n", "\n").replace("\r", "\n")

        // Preserve fenced code blocks with placeholder tokens so inner tags aren't stripped
        val fencedBlocks = mutableListOf<String>()
        text = preCodeRegex.replace(text) { m ->
            val cls = m.groupValues[1]
            val lang = langClassRegex.find(cls)?.groupValues?.getOrNull(1).orEmpty()
            val code = decodeHtmlEntities(stripTagRegex.replace(m.groupValues[2], ""))
                .trimEnd('\n')
            val idx = fencedBlocks.size
            fencedBlocks.add("\n```$lang\n$code\n```\n")
            "\uE002CODEBLOCK_$idx\uE003"
        }

        text = asideQuoteRegex.replace(text) { m ->
            val inner = htmlToMarkdownFallback(m.groupValues[1])
            val quoted = inner.lines().joinToString("\n") { line ->
                if (line.isBlank()) ">" else "> $line"
            }
            "\n$quoted\n"
        }

        text = blockquoteRegex.replace(text) { m ->
            val inner = decodeHtmlEntities(stripTagRegex.replace(brRegex.replace(m.groupValues[1], "\n"), "")).trim()
            val quoted = inner.lines().joinToString("\n") { line ->
                if (line.isBlank()) ">" else "> $line"
            }
            "\n$quoted\n"
        }

        text = headingRegex.replace(text) { m ->
            val level = m.groupValues[1].toIntOrNull()?.coerceIn(1, 6) ?: 2
            val inner = decodeHtmlEntities(stripTagRegex.replace(m.groupValues[2], "")).trim()
            "\n${"#".repeat(level)} $inner\n"
        }

        text = imgRegex.replace(text) { m ->
            val rawSrc = m.groupValues[1]
            val alt = decodeHtmlEntities(altAttrRegex.find(m.value)?.groupValues?.getOrNull(1).orEmpty()).trim()
            "![$alt](${normalizeUrl(rawSrc)})"
        }

        text = anchorRegex.replace(text) { m ->
            val href = normalizeUrl(m.groupValues[1])
            val label = decodeHtmlEntities(stripTagRegex.replace(m.groupValues[2], "")).trim()
            if (label.isEmpty() || label == href) href else "[$label]($href)"
        }

        text = inlineCodeRegex.replace(text) { m ->
            val inner = decodeHtmlEntities(stripTagRegex.replace(m.groupValues[1], ""))
            "`$inner`"
        }
        text = strongRegex.replace(text) { m ->
            val inner = m.groupValues[1].trim()
            if (inner.isEmpty()) "" else "**$inner**"
        }
        text = emRegex.replace(text) { m ->
            val inner = m.groupValues[1].trim()
            if (inner.isEmpty()) "" else "*$inner*"
        }
        text = delRegex.replace(text) { m ->
            val inner = m.groupValues[1].trim()
            if (inner.isEmpty()) "" else "~~$inner~~"
        }
        text = liRegex.replace(text) { m ->
            val inner = m.groupValues[1].trim()
            "\n- $inner"
        }
        text = hrRegex.replace(text, "\n---\n")
        text = brRegex.replace(text, "\n")
        text = blockCloseRegex.replace(text, "\n\n")
        text = stripTagRegex.replace(text, "")
        text = decodeHtmlEntities(text)

        fencedBlocks.forEachIndexed { idx, block ->
            text = text.replace("\uE002CODEBLOCK_$idx\uE003", block)
        }

        return text
            .lines()
            .map { it.trimEnd() }
            .joinToString("\n")
            .replace(multiBlankRegex, "\n\n")
            .trim()
    }

    private fun escapeYaml(value: String): String =
        "\"" + value.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", " ") + "\""

    internal fun buildDocument(
        summary: TopicSummary,
        detail: TopicDetailModel?,
        posts: List<PostItemModel>,
        scope: MarkdownExportScope,
        fullTopicRaw: String? = null,
        exportedAt: String = ""
    ): String {
        val title = detail?.title?.takeIf { it.isNotBlank() } ?: summary.title
        val category = detail?.categoryName?.takeIf { it.isNotBlank() } ?: summary.categoryName
        val tags = detail?.tags?.takeIf { it.isNotEmpty() } ?: summary.tags
        val author = detail?.originalPosterUsername?.takeIf { it.isNotBlank() }
            ?: posts.firstOrNull { it.postNumber == 1 }?.username
            ?: summary.originalPoster.username
        val totalPosts = detail?.postsCount ?: summary.postsCount
        val views = detail?.views ?: summary.views
        val likes = detail?.likeCount ?: summary.likeCount
        val topicUrl = "https://linux.do/t/topic/${summary.id}"

        val sb = StringBuilder()
        sb.appendLine("---")
        sb.appendLine("title: ${escapeYaml(title)}")
        sb.appendLine("topic_id: ${summary.id}")
        sb.appendLine("url: $topicUrl")
        sb.appendLine("category: ${escapeYaml(category)}")
        if (tags.isNotEmpty()) {
            sb.appendLine("tags: [${tags.joinToString(", ") { escapeYaml(it) }}]")
        }
        if (author.isNotBlank()) {
            sb.appendLine("author: ${escapeYaml(author)}")
        }
        sb.appendLine("posts_count: $totalPosts")
        sb.appendLine("views: $views")
        sb.appendLine("likes: $likes")
        sb.appendLine("export_scope: ${scope.key}")
        if (exportedAt.isNotBlank()) {
            sb.appendLine("exported_at: ${escapeYaml(exportedAt)}")
        }
        sb.appendLine("---")
        sb.appendLine()
        sb.appendLine("# $title")
        sb.appendLine()
        sb.appendLine("> 原帖链接：$topicUrl")
        if (category.isNotBlank() || tags.isNotEmpty()) {
            val metaParts = buildList {
                if (category.isNotBlank()) add("分类：$category")
                if (tags.isNotEmpty()) add("标签：${tags.joinToString(" / ") { "#$it" }}")
            }
            sb.appendLine("> ${metaParts.joinToString(" · ")}")
        }
        sb.appendLine()

        if (scope == MarkdownExportScope.FULL_RAW && !fullTopicRaw.isNullOrBlank()) {
            sb.appendLine(fullTopicRaw.trim())
            return sb.toString().trimEnd() + "\n"
        }

        val ordered = posts.sortedBy { it.postNumber }
        val targetPosts = when (scope) {
            MarkdownExportScope.OP -> ordered.filter { it.postNumber == 1 }.ifEmpty { ordered.take(1) }
            MarkdownExportScope.LOADED, MarkdownExportScope.FULL_RAW -> ordered
        }

        if (targetPosts.isEmpty()) {
            sb.appendLine("_（暂无已加载楼层内容）_")
            return sb.toString().trimEnd() + "\n"
        }

        targetPosts.forEachIndexed { idx, post ->
            if (idx > 0) {
                sb.appendLine()
                sb.appendLine("---")
                sb.appendLine()
            }
            val display = post.displayName?.takeIf { it.isNotBlank() && it != post.username }
            val authorLabel = if (display != null) "$display (@${post.username})" else "@${post.username}"
            val timePart = post.createdAtText.takeIf { it.isNotBlank() }?.let { " · $it" }.orEmpty()
            sb.appendLine("## #${post.postNumber} · $authorLabel$timePart")
            if (post.replyToPostNumber != null && post.replyToPostNumber > 0) {
                val replyTarget = post.replyToUsername?.takeIf { it.isNotBlank() }?.let { " @$it" }.orEmpty()
                sb.appendLine()
                sb.appendLine("> 回复 #${post.replyToPostNumber}$replyTarget")
            }
            sb.appendLine()
            val body = post.raw?.takeIf { it.isNotBlank() }?.trim()
                ?: htmlToMarkdownFallback(post.cookedHtml)
            sb.appendLine(body.ifBlank { "_（该楼层无正文文本）_" })
        }

        return sb.toString().trimEnd() + "\n"
    }
}
