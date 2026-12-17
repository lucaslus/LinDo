import { describe, it, expect } from '@ohos/hypium';
import {
  RichBlockNode,
  RichImageItem,
  extractAllGalleryImages,
  parseDiscourseCooked,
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
  });
}
