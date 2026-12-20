import { describe, it, expect } from '@ohos/hypium';
import { stripHtmlToPlainText } from '../main/ets/core/model/LinuxDoModels';
import { LinuxDoEmojiCatalog } from '../main/ets/core/site/LinuxDoEmojiCatalog';
import {
  DisplayRichSpan,
  RichBlockNode,
  RichImageItem,
  RichInlineSpan,
  RichSelectableRun,
  extractAllGalleryImages,
  extractSelectedPlainTextFromDisplaySpans,
  groupBlocksForContinuousSelection,
  parseDiscourseCooked,
  parseMarkdownToRichBlocks,
  sanitizeSafeCssColor,
} from '../main/ets/core/render/DiscourseRichParser';

export default function discourseRichParserTest(): void {
  describe('DiscourseRichParserSuite', () => {
    it('regression_nonSelfClosingHrDoesNotSwallowFollowingParagraph', 0, () => {
      const html: string = '<p>段落一</p><hr><p>段落二必须完整保留</p>';
      const blocks: RichBlockNode[] = parseDiscourseCooked(html);
      let hasDivider: boolean = false;
      let hasSecondPara: boolean = false;
      for (let i: number = 0; i < blocks.length; i++) {
        const b: RichBlockNode = blocks[i];
        if (b.kind === 'divider') {
          hasDivider = true;
        }
        if (b.kind === 'paragraph') {
          const text: string = b.spans.map((s) => s.text).join('');
          if (text.includes('段落二必须完整保留')) {
            hasSecondPara = true;
          }
        }
      }
      expect(hasDivider).assertTrue();
      expect(hasSecondPara).assertTrue();
    });

    it('parsesHeadingsCodeBlocksDetailsAndQuotes', 0, () => {
      const html: string =
        '<h2>章节标题</h2>' +
        '<pre><code class="lang-ts">const x = 1;</code></pre>' +
        '<details><summary>展开详情</summary><p>隐藏正文</p></details>' +
        '<aside class="quote" data-username="alice" data-post="2" data-topic="99"><blockquote><p>引用内容</p></blockquote></aside>';
      const blocks: RichBlockNode[] = parseDiscourseCooked(html);
      const kinds: string[] = blocks.map((b) => b.kind);
      expect(kinds.includes('heading')).assertTrue();
      expect(kinds.includes('code')).assertTrue();
      expect(kinds.includes('details')).assertTrue();
      expect(kinds.includes('quote')).assertTrue();
    });

    it('extractsGalleryImagesFromCookedHtml', 0, () => {
      const html: string =
        '<p><a class="lightbox" href="https://cdn.ldstatic.com/original/1.png">' +
        '<img src="https://cdn.ldstatic.com/optimized/1.png" width="800" height="600" alt="demo">' +
        '</a></p>';
      const blocks: RichBlockNode[] = parseDiscourseCooked(html);
      const images: RichImageItem[] = extractAllGalleryImages(blocks);
      expect(images.length).assertEqual(1);
      expect(images[0].fullUrl).assertContain('cdn.ldstatic.com');
    });

    it('preservesLightboxOriginalAndAltWithoutRenderingUploadMetadata', 0, () => {
      const link: string = '<a class="lightbox" href="https://cdn.ldstatic.com/original/1.png">' +
        '<img src="https://cdn.ldstatic.com/optimized/1.png" alt="展开后的布局">' +
        '<div class="meta"><span class="filename">screenshot.png</span>' +
        '<span class="informations">1920×1926 520 KB</span></div></a>';
      for (const html of [link + '<p>图片后正文</p>', '<p>图片前文字' + link + '图片后正文</p>']) {
        const blocks: RichBlockNode[] = parseDiscourseCooked(html);
        const images: RichImageItem[] = extractAllGalleryImages(blocks);
        expect(images.length).assertEqual(1);
        expect(images[0].fullUrl).assertEqual('https://cdn.ldstatic.com/original/1.png');
        expect(images[0].alt).assertEqual('展开后的布局');
        const visibleText: string = blocks.map((block) => block.spans.map((span) => span.text).join('')).join('');
        expect(visibleText.includes('图片后正文')).assertTrue();
        expect(visibleText.includes('screenshot.png') || visibleText.includes('520 KB')).assertFalse();
      }
    });

    it('sanitizesSafeCssColorAndRejectsInjection', 0, () => {
      expect(sanitizeSafeCssColor('#3b82f6')).assertEqual('#3B82F6');
      expect(sanitizeSafeCssColor('rgb(10, 20, 30)')).assertEqual('#0A141E');
      expect(sanitizeSafeCssColor('url(javascript:alert(1))')).assertEqual('');
    });

    it('rendersImagesInsideHtmlTablesAndListsWhileStrippingLightboxMetadata', 0, () => {
      const html: string =
        '<table><thead><tr><th>示例图</th><th>说明</th></tr></thead>' +
        '<tbody><tr>' +
        '<td><a class="lightbox" href="https://cdn.ldstatic.com/original/table1.png">' +
        '<img src="https://cdn.ldstatic.com/optimized/table1_2_320x200.png" width="320" height="200" alt="表内截图">' +
        '<div class="meta"><span class="filename">snap.png</span><span class="informations">1920×1080 1.05 MB</span></div>' +
        '</a></td>' +
        '<td>状态正常</td>' +
        '</tr></tbody></table>' +
        '<ul><li>列表截图：<img src="https://cdn.ldstatic.com/original/list1.png" width="240" height="180" alt="列表图"></li></ul>';
      const blocks: RichBlockNode[] = parseDiscourseCooked(html);
      const tableNode: RichBlockNode | undefined = blocks.find((b) => b.kind === 'table');
      const listNode: RichBlockNode | undefined = blocks.find((b) => b.kind === 'list');
      expect(tableNode !== undefined).assertTrue();
      expect(listNode !== undefined).assertTrue();

      const cellSpans: RichInlineSpan[] = (tableNode as RichBlockNode).tableRowsRich[0][0];
      expect(cellSpans.some((sp) => sp.kind === 'image' && sp.imageFullUrl === 'https://cdn.ldstatic.com/original/table1.png')).assertTrue();
      const leakedMeta: string = cellSpans.map((sp) => sp.text).join('');
      expect(leakedMeta.includes('snap.png') || leakedMeta.includes('1.05 MB')).assertFalse();

      const listSpans: RichInlineSpan[] = (listNode as RichBlockNode).listItems[0];
      expect(listSpans.some((sp) => sp.kind === 'image' && sp.url === 'https://cdn.ldstatic.com/original/list1.png')).assertTrue();

      const gallery: RichImageItem[] = extractAllGalleryImages(blocks);
      expect(gallery.length).assertEqual(2);
      expect(gallery[0].resolvedFullUrl()).assertEqual('https://cdn.ldstatic.com/original/table1.png');
      expect(gallery[1].resolvedFullUrl()).assertEqual('https://cdn.ldstatic.com/original/list1.png');
    });

    it('parsesMarkdownTableImagesWithDimensionPipeAndStripsMetaInPlainText', 0, () => {
      const md: string =
        '| 截图 | 说明 |\n' +
        '| --- | --- |\n' +
        '| ![预览|640x360](https://cdn.ldstatic.com/a.png) | 正常 |';
      const blocks: RichBlockNode[] = parseMarkdownToRichBlocks(md);
      const tableNode: RichBlockNode | undefined = blocks.find((b) => b.kind === 'table');
      expect(tableNode !== undefined).assertTrue();
      expect((tableNode as RichBlockNode).tableHeaderRich.length).assertEqual(2);
      expect((tableNode as RichBlockNode).tableRowsRich[0].length).assertEqual(2);
      const imgSpan: RichInlineSpan | undefined = (tableNode as RichBlockNode).tableRowsRich[0][0].find((s) => s.kind === 'image');
      expect(imgSpan !== undefined).assertTrue();
      expect((imgSpan as RichInlineSpan).imageWidth).assertEqual(640);
      expect((imgSpan as RichInlineSpan).imageHeight).assertEqual(360);
      expect((imgSpan as RichInlineSpan).url).assertEqual('https://cdn.ldstatic.com/a.png');
      const gallery: RichImageItem[] = extractAllGalleryImages(blocks);
      expect(gallery.length).assertEqual(1);
      expect(gallery[0].url).assertEqual('https://cdn.ldstatic.com/a.png');

      const plain: string = stripHtmlToPlainText(
        '<p>正文<a class="lightbox" href="https://linux.do/uploads/x.png"><img src="x.png" alt="配图"><div class="meta"><span class="filename">hero.png</span><span class="informations">1280×720 840 KB</span></div></a></p>',
        false
      );
      expect(plain.includes('正文')).assertTrue();
      expect(plain.includes('hero.png') || plain.includes('840 KB') || plain.includes('1280×720')).assertFalse();
    });

    it('rendersRegisteredCustomEmojiShortcodesInHtmlWhileProtectingCodeLinksAndUnknown', 0, () => {
      LinuxDoEmojiCatalog.registerSingleEmojiUrl('lark_008', 'https://linux.do/images/emoji/lark_008.png');
      const html: string =
        '<p>Hi :smiling_face_with_three_hearts: :lark_008: :unknown_x:</p>' +
        '<p><code>:lark_008:</code> <a href="https://example.com/:lark_008:">https://example.com:8080/:lark_008:</a></p>';
      const blocks: RichBlockNode[] = parseDiscourseCooked(html);
      expect(blocks.length).assertEqual(2);
      const p0: RichBlockNode = blocks[0];
      expect(p0.spans.some((s) => s.kind === 'emoji' && s.text === ':lark_008:' && s.url === 'https://linux.do/images/emoji/lark_008.png')).assertTrue();
      const p0Text: string = p0.spans.filter((s) => s.kind !== 'emoji').map((s) => s.text).join('');
      expect(p0Text.includes('🥰')).assertTrue();
      expect(p0Text.includes(':unknown_x:')).assertTrue();
      const p1: RichBlockNode = blocks[1];
      expect(p1.spans.some((s) => s.kind === 'emoji')).assertFalse();
      expect(p1.spans.some((s) => s.kind === 'code' && s.text === ':lark_008:')).assertTrue();
      expect(p1.spans.some((s) => s.kind === 'link' && s.text.includes(':lark_008:'))).assertTrue();
    });

    it('preservesVideoSourceMimeTypeAndShortUrlAndTableExternalImageLink', 0, () => {
      const videoHtml: string =
        '<p><video preload="metadata"><source src="/uploads/short-url/testVideoToken.xz" type="video/mp4"></video></p>';
      const vBlocks: RichBlockNode[] = parseDiscourseCooked(videoHtml);
      expect(vBlocks.length).assertEqual(1);
      expect(vBlocks[0].kind).assertEqual('media');
      expect(vBlocks[0].mediaKind).assertEqual('video');
      expect(vBlocks[0].mediaMimeType).assertEqual('video/mp4');
      expect(vBlocks[0].mediaUrl).assertEqual('https://linux.do/uploads/short-url/testVideoToken.xz');

      const mixedVideoHtml: string =
        '<p>演示视频：<video preload="metadata"><source src="/uploads/short-url/testVideoToken.xz" type="video/mp4"></video></p>';
      const mvBlocks: RichBlockNode[] = parseDiscourseCooked(mixedVideoHtml);
      expect(mvBlocks.length).assertEqual(2);
      expect(mvBlocks[0].kind).assertEqual('paragraph');
      expect(mvBlocks[0].spans.map((s) => s.text).join('').includes('演示视频：')).assertTrue();
      expect(mvBlocks[1].kind).assertEqual('media');
      expect(mvBlocks[1].mediaKind).assertEqual('video');
      expect(mvBlocks[1].mediaMimeType).assertEqual('video/mp4');
      expect(mvBlocks[1].mediaUrl).assertEqual('https://linux.do/uploads/short-url/testVideoToken.xz');

      const tableHtml: string =
        '<table><tbody><tr>' +
        '<td><a href="https://img.example.com/full.png"><img src="https://cdn.ldstatic.com/thumb.png" width="320" height="180"></a></td>' +
        '<td><a href="https://example.com/article/42"><img src="https://cdn.ldstatic.com/thumb2.png" width="320" height="180"></a></td>' +
        '</tr></tbody></table>';
      const tBlocks: RichBlockNode[] = parseDiscourseCooked(tableHtml);
      expect(tBlocks.length).assertEqual(1);
      expect(tBlocks[0].kind).assertEqual('table');
      expect(tBlocks[0].tableRowsRich.length).assertEqual(1);
      const cellImg: RichInlineSpan | undefined = tBlocks[0].tableRowsRich[0][0].find((s) => s.kind === 'image');
      expect(cellImg !== undefined).assertTrue();
      expect((cellImg as RichInlineSpan).url).assertEqual('https://cdn.ldstatic.com/thumb.png');
      expect((cellImg as RichInlineSpan).imageFullUrl).assertEqual('https://img.example.com/full.png');
      expect((cellImg as RichInlineSpan).linkUrl).assertEqual('');

      const articleCellImg: RichInlineSpan | undefined = tBlocks[0].tableRowsRich[0][1].find((s) => s.kind === 'image');
      expect(articleCellImg !== undefined).assertTrue();
      expect((articleCellImg as RichInlineSpan).url).assertEqual('https://cdn.ldstatic.com/thumb2.png');
      expect((articleCellImg as RichInlineSpan).linkUrl).assertEqual('https://example.com/article/42');
    });

    it('ld154_mergesConsecutiveParagraphsHeadingsListsAndExtractsSelectionCleanly', 0, () => {
      const html: string =
        '<h2>更新重点</h2>' +
        '<p>第一段支持长按跨段落连续选字。</p>' +
        '<p>第二段不会再被单个段落截断。</p>' +
        '<ul><li>列表项 A</li><li>列表项 B</li></ul>' +
        '<p><a href="https://credit.linux.do/redenvelope/888888">https://credit.linux.do/redenvelope/888888</a></p>' +
        '<p>红包卡片后的独立段落</p>';
      const blocks: RichBlockNode[] = parseDiscourseCooked(html);
      const runs: RichSelectableRun[] = groupBlocksForContinuousSelection(blocks, false);
      // Expected runs: [0] merged (heading + 2 paragraphs + list = 4 blocks), [1] special red-envelope paragraph, [2] trailing single paragraph
      expect(runs.length).assertEqual(3);
      expect(runs[0].isMergedText).assertTrue();
      expect(runs[0].blockCount).assertEqual(4);
      const joinedRunText: string = runs[0].mergedSpans.map((s: RichInlineSpan) => s.text).join('');
      expect(joinedRunText).assertContain('更新重点\n\n第一段支持长按跨段落连续选字。\n\n第二段不会再被单个段落截断。\n\n• 列表项 A\n• 列表项 B');
      expect(runs[1].isMergedText).assertFalse();
      expect(runs[2].isMergedText).assertFalse();

      // Verify exact UTF-16 offset mapping across ImageSpan emoji (1 slot) and unrevealed spoiler
      const displaySpans: DisplayRichSpan[] = [
        new DisplayRichSpan('text', '第一段', '', false),
        new DisplayRichSpan('text', '\n\n', '', false),
        new DisplayRichSpan('emoji', ':lark_008:', 'https://linux.do/images/emoji/lark_008.png', false,
          false, false, false, false, false, false, '', '', '', false, 'file://cache/lark_008.png', ''),
        new DisplayRichSpan('text', '第二段', '', false),
        new DisplayRichSpan('spoiler', '机密口令123', '', false,
          false, false, false, false, false, false, '', '', 'sp_0', false)
      ];
      // Offsets: "第一段" [0..3), "\n\n" [3..5), ImageSpan [5..6), "第二段" [6..9), unrevealed spoiler " [剧透内容 · 点击查看] " [9..24)
      const sliceAcrossEmoji: string = extractSelectedPlainTextFromDisplaySpans(displaySpans, 1, 8);
      expect(sliceAcrossEmoji).assertEqual('一段\n\n:lark_008:第二');

      const sliceAcrossUnrevealedSpoiler: string = extractSelectedPlainTextFromDisplaySpans(displaySpans, 6, 20);
      expect(sliceAcrossUnrevealedSpoiler).assertEqual('第二段［剧透内容］');
      expect(sliceAcrossUnrevealedSpoiler.includes('机密口令123')).assertFalse();
    });
  });
}
