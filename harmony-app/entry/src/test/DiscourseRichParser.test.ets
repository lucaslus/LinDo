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
import {
  buildSvgRasterPlanFromBytes,
  isSvgPayloadBytes,
  MAX_RAW_SVG_FALLBACK_BYTES,
  NormalizedSvgRasterPlan,
  parseSvgCssLengthPx,
} from '../main/ets/core/render/SvgRasterNormalizer';

function asciiBytes(text: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(text.length);
  for (let i = 0; i < text.length; i++) {
    out[i] = text.charCodeAt(i) & 0xff;
  }
  return out;
}

function bytesToAsciiPrefix(bytes: Uint8Array, maxLen: number = 256): string {
  const n: number = Math.min(bytes.length, maxLen);
  let out: string = '';
  for (let i = 0; i < n; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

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

    it('svgRasterNormalizer_detectsPayloadsAndRejectsHtmlOrBinary', 0, () => {
      expect(MAX_RAW_SVG_FALLBACK_BYTES).assertEqual(48 * 1024);
      expect(isSvgPayloadBytes(asciiBytes('<svg viewBox="0 0 10 10"></svg>'))).assertTrue();
      expect(isSvgPayloadBytes(asciiBytes(
        '<?xml version="1.0" encoding="UTF-8"?><!-- poster --><!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd"><SVG xmlns="http://www.w3.org/2000/svg" viewBox="0 0 529 750"></SVG>'
      ))).assertTrue();
      const bomSvg: Uint8Array = new Uint8Array([0xef, 0xbb, 0xbf, 0x3c, 0x73, 0x76, 0x67, 0x3e, 0x3c, 0x2f, 0x73, 0x76, 0x67, 0x3e]);
      expect(isSvgPayloadBytes(bomSvg)).assertTrue();

      expect(isSvgPayloadBytes(asciiBytes('<!DOCTYPE html><html><body><svg></svg></body></html>'))).assertFalse();
      expect(isSvgPayloadBytes(asciiBytes('<html><head><title>Just a moment</title></head></html>'))).assertFalse();
      expect(isSvgPayloadBytes(new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))).assertFalse();
      expect(isSvgPayloadBytes(new Uint8Array([0x3c, 0x73]))).assertFalse();
    });

    it('svgRasterNormalizer_buildsDeterministicPlansAndRoutesCssFeatures', 0, () => {
      expect(parseSvgCssLengthPx('529')).assertEqual(529);
      expect(parseSvgCssLengthPx('529.5px')).assertEqual(529.5);
      expect(Math.round(parseSvgCssLengthPx('72pt'))).assertEqual(96);
      expect(parseSvgCssLengthPx('100%')).assertEqual(0);
      expect(parseSvgCssLengthPx('')).assertEqual(0);
      expect(parseSvgCssLengthPx('-20')).assertEqual(0);

      // Floor 16 raster-to-SVG poster shape: viewBox-only 529x750
      const posterBody: string = '<path d="M0 0 L529 750 Z" fill="#c8922d"/>';
      const posterPlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 529 750">' + posterBody + '</svg>')
      );
      expect(posterPlan !== null).assertTrue();
      const p: NormalizedSvgRasterPlan = posterPlan as NormalizedSvgRasterPlan;
      expect(p.intrinsicWidthCssPx).assertEqual(529);
      expect(p.intrinsicHeightCssPx).assertEqual(750);
      expect(p.targetWidthPx).assertEqual(1016);
      expect(p.targetHeightPx).assertEqual(1440);
      expect(p.prefersBrowserEngine).assertFalse();
      const rewrittenPoster: string = bytesToAsciiPrefix(p.normalizedSvgBytes, 400);
      expect(rewrittenPoster).assertContain('width="1016" height="1440"');
      expect(rewrittenPoster).assertContain('viewBox="0 0 529 750"');
      expect(rewrittenPoster).assertContain(posterBody);

      // Percentage width/height falls back to viewBox and strips '%'
      const pctPlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg width="100%" height="100%" viewBox="0 0 800 400"><rect width="800" height="400"/></svg>')
      );
      expect(pctPlan !== null).assertTrue();
      expect((pctPlan as NormalizedSvgRasterPlan).targetWidthPx).assertEqual(1440);
      expect((pctPlan as NormalizedSvgRasterPlan).targetHeightPx).assertEqual(720);
      const rewrittenPct: string = bytesToAsciiPrefix((pctPlan as NormalizedSvgRasterPlan).normalizedSvgBytes, 200);
      expect(rewrittenPct.includes('100%')).assertFalse();
      expect(rewrittenPct).assertContain('width="1440" height="720"');

      // Missing viewBox injects viewBox="0 0 W H" so upscaling never clips
      const noVbPlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg width="200" height="100"><rect width="200" height="100"/></svg>')
      );
      expect(noVbPlan !== null).assertTrue();
      expect((noVbPlan as NormalizedSvgRasterPlan).targetWidthPx).assertEqual(600);
      expect((noVbPlan as NormalizedSvgRasterPlan).targetHeightPx).assertEqual(300);
      const rewrittenNoVb: string = bytesToAsciiPrefix((noVbPlan as NormalizedSvgRasterPlan).normalizedSvgBytes, 200);
      expect(rewrittenNoVb).assertContain('width="600" height="300"');
      expect(rewrittenNoVb).assertContain('viewBox="0 0 200 100"');

      // Small shield badge stays crisp at 3x density
      const badgePlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg width="80" height="20" viewBox="0 0 80 20"><rect width="80" height="20"/></svg>')
      );
      expect(badgePlan !== null).assertTrue();
      expect((badgePlan as NormalizedSvgRasterPlan).targetWidthPx).assertEqual(240);
      expect((badgePlan as NormalizedSvgRasterPlan).targetHeightPx).assertEqual(60);

      // CSS <style>, <filter>, <foreignObject>, currentColor, var(-- route to Chromium Stage B
      const styledPlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg viewBox="0 0 529 750"><style>.p{fill:#f00}</style><path class="p" d="M0 0"/></svg>')
      );
      expect(styledPlan !== null).assertTrue();
      expect((styledPlan as NormalizedSvgRasterPlan).prefersBrowserEngine).assertTrue();

      const filterPlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg viewBox="0 0 100 100"><defs><filter id="b"></filter></defs></svg>')
      );
      expect(filterPlan !== null && filterPlan.prefersBrowserEngine).assertTrue();

      const varPlan: NormalizedSvgRasterPlan | null = buildSvgRasterPlanFromBytes(
        asciiBytes('<svg viewBox="0 0 100 100"><path fill="var(--accent)" stroke="currentColor"/></svg>')
      );
      expect(varPlan !== null && varPlan.prefersBrowserEngine).assertTrue();

      // HTML page rejected
      expect(buildSvgRasterPlanFromBytes(asciiBytes('<!DOCTYPE html><html></html>')) === null).assertTrue();
    });
  });
}
