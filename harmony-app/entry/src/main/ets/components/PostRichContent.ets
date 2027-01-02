// @contract
// Owned state:    none (cooked HTML rich content renderer)
// Inputs/Events:  PostRichContent segments
// Forbidden:      direct network fetches bypassing ArkWebApiBridge
// Log tag:        [harmony.rich_content]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { pasteboard } from '@kit.BasicServicesKit';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { FeatureLinks } from '../core/links/FeatureLinks';
import { PollModel, PostItem, stripHtmlToPlainText } from '../core/model/LinuxDoModels';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { EchImageCache, ImageRequest, ImageLoadOutcome } from '../core/network/EchImageCache';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { CodeSyntaxHighlighter, HighlightSpan, MermaidPreviewModel } from '../core/render/CodeSyntaxHighlighter';
import {
  DisplayRichSpan,
  extractAllGalleryImages,
  extractSelectedPlainTextFromDisplaySpans,
  extractStandaloneSpecialLink,
  groupBlocksForContinuousSelection,
  isBlockEligibleForContinuousSelection,
  parseDiscourseCooked,
  parseMarkdownToRichBlocks,
  RichBlockNode,
  RichImageItem,
  RichInlineSpan,
  RichInlineSpanKind,
  RichSelectableRun,
  StandaloneSpecialLink
} from '../core/render/DiscourseRichParser';
import { APP_STORAGE_EMOJI_CATALOG_VERSION, LinuxDoEmojiCatalog } from '../core/site/LinuxDoEmojiCatalog';
import { ForumSpecialEmbedSpec, LinuxDoInternalRoute, LinuxDoSiteRules } from '../core/site/LinuxDoSiteRules';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_MEDIA_RECOVERY_EPOCH,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from './LinDoIcon';
import {
  AcademicPreviewDialog,
  extractFootnotesFromHtml,
  FootnoteDefinition,
  FootnotePopoverDialog,
  formatMathForNativeDisplay,
  InlineAudioPlayerBar,
  InlineVideoPlayerCard,
  MermaidPreviewDialog,
  resolveFootnoteForAnchor
} from '../ui/Wave2RichMediaViews';
import { EchImage } from './EchImage';
import { PollCardView } from './PollCardView';
import { PostBase64DecodeBar } from './PostBase64DecodeBar';
import { Base64CipherDetector } from '../core/site/Base64CipherDetector';

class InlineRenderSegment {
  readonly isImage: boolean;
  readonly imageSpan: RichInlineSpan | null;
  readonly textSpans: RichInlineSpan[];

  constructor(isImage: boolean, imageSpan: RichInlineSpan | null, textSpans: RichInlineSpan[]) {
    this.isImage = isImage;
    this.imageSpan = imageSpan;
    this.textSpans = textSpans;
  }

  toImageItem(): RichImageItem {
    if (this.imageSpan === null) {
      return new RichImageItem('');
    }
    return new RichImageItem(
      this.imageSpan.url,
      this.imageSpan.imageAlt.length > 0 ? this.imageSpan.imageAlt : this.imageSpan.text,
      this.imageSpan.imageWidth,
      this.imageSpan.imageHeight,
      this.imageSpan.imageFullUrl.length > 0 ? this.imageSpan.imageFullUrl : this.imageSpan.url,
      this.imageSpan.linkUrl
    );
  }
}

class ResolvedImageBoxSize {
  widthVp: number;
  heightVp: number;

  constructor(widthVp: number, heightVp: number) {
    this.widthVp = widthVp;
    this.heightVp = heightVp;
  }
}

class CachedImageDims {
  widthVp: number;
  heightVp: number;

  constructor(widthVp: number, heightVp: number) {
    this.widthVp = widthVp;
    this.heightVp = heightVp;
  }
}

class CachedParsedRichEntry {
  readonly blocks: RichBlockNode[];
  readonly topLevelRuns: RichSelectableRun[];
  readonly galleryImages: RichImageItem[];
  readonly footnotes: Map<string, FootnoteDefinition>;

  constructor(
    blocks: RichBlockNode[],
    topLevelRuns: RichSelectableRun[],
    galleryImages: RichImageItem[],
    footnotes: Map<string, FootnoteDefinition>
  ) {
    this.blocks = blocks;
    this.topLevelRuns = topLevelRuns;
    this.galleryImages = galleryImages;
    this.footnotes = footnotes;
  }
}

/**
 * 跨 LazyForEach 回收重建的富文本解析 LRU 缓存，消除长帖回滑重构 AST 与画廊的高频卡顿。
 */
class ParsedRichContentCache {
  private static readonly MAX_ENTRIES: number = 96;
  private static readonly cache: Map<string, CachedParsedRichEntry> = new Map<string, CachedParsedRichEntry>();

  static get(key: string): CachedParsedRichEntry | undefined {
    const hit: CachedParsedRichEntry | undefined = ParsedRichContentCache.cache.get(key);
    if (hit !== undefined) {
      ParsedRichContentCache.cache.delete(key);
      ParsedRichContentCache.cache.set(key, hit);
    }
    return hit;
  }

  static put(key: string, entry: CachedParsedRichEntry): void {
    if (ParsedRichContentCache.cache.size >= ParsedRichContentCache.MAX_ENTRIES) {
      const oldest: string | undefined = ParsedRichContentCache.cache.keys().next().value;
      if (oldest !== undefined) {
        ParsedRichContentCache.cache.delete(oldest);
      }
    }
    ParsedRichContentCache.cache.set(key, entry);
  }
}

/**
 * 会话内图片真实解码尺寸缓存（上限 500 条），与 Android `PostImageDimensionCache` 1:1 对齐。
 */
export class PostImageDimensionCache {
  private static readonly MAX_ENTRIES: number = 500;
  private static cache: Map<string, CachedImageDims> = new Map<string, CachedImageDims>();

  static get(url: string): CachedImageDims | null {
    const key: string = url.trim();
    if (key.length === 0) {
      return null;
    }
    const hit: CachedImageDims | undefined = PostImageDimensionCache.cache.get(key);
    if (hit === undefined) {
      return null;
    }
    // 刷新 LRU 顺序
    PostImageDimensionCache.cache.delete(key);
    PostImageDimensionCache.cache.set(key, hit);
    return hit;
  }

  static put(url: string, widthVp: number, heightVp: number): void {
    const key: string = url.trim();
    if (key.length === 0 || widthVp < 1 || widthVp > 20000 || heightVp < 1 || heightVp > 20000) {
      return;
    }
    if (PostImageDimensionCache.cache.has(key)) {
      PostImageDimensionCache.cache.delete(key);
    }
    PostImageDimensionCache.cache.set(key, new CachedImageDims(widthVp, heightVp));
    if (PostImageDimensionCache.cache.size > PostImageDimensionCache.MAX_ENTRIES) {
      const firstKeyIter: IteratorResult<string> = PostImageDimensionCache.cache.keys().next();
      if (!firstKeyIter.done && firstKeyIter.value !== undefined) {
        PostImageDimensionCache.cache.delete(firstKeyIter.value);
      }
    }
  }

  static clear(): void {
    PostImageDimensionCache.cache.clear();
  }
}

/**
 * 1:1 复刻 Android `computeUnifiedImageBoxSize`：
 * - 竖屏长图：按 maxHeightVp 封顶并等比收缩宽度，不裁切不拉伸；
 * - 小图 / 图标：按逻辑宽度原样展示，不硬撑满 100% 宽度；
 * - 超宽横幅：按真实比例计算真实高度，不强行撑高。
 */
function computeUnifiedImageBoxSize(
  availableWidthVp: number,
  widthVp: number,
  heightVp: number,
  aspectRatio: number,
  maxHeightVp: number = 360
): ResolvedImageBoxSize | null {
  const availW: number = Math.max(1, availableWidthVp);
  const maxH: number = Math.max(1, maxHeightVp);
  if (widthVp > 0 && heightVp > 0) {
    const ar: number = widthVp / heightVp;
    const targetW: number = Math.max(1, Math.min(availW, widthVp, maxH * ar));
    const targetH: number = Math.max(1, Math.min(maxH, targetW / ar));
    return new ResolvedImageBoxSize(targetW, targetH);
  }
  if (aspectRatio > 0) {
    const targetW: number = Math.max(1, Math.min(availW, maxH * aspectRatio));
    const targetH: number = Math.max(1, Math.min(maxH, targetW / aspectRatio));
    return new ResolvedImageBoxSize(targetW, targetH);
  }
  return null;
}

function isPostImageAssetUrl(rawUrl: string): boolean {
  const cleanPath: string = rawUrl.split('#')[0].split('?')[0].toLowerCase();
  const lower: string = rawUrl.toLowerCase();
  return cleanPath.endsWith('.png') ||
    cleanPath.endsWith('.jpg') ||
    cleanPath.endsWith('.jpeg') ||
    cleanPath.endsWith('.webp') ||
    cleanPath.endsWith('.gif') ||
    cleanPath.endsWith('.avif') ||
    cleanPath.endsWith('.svg') ||
    lower.includes('/uploads/') ||
    lower.includes('.ldstatic.com');
}

function isExternalArticleImageLink(img: RichImageItem): boolean {
  const rawLink: string = img.linkUrl.trim();
  if (rawLink.length === 0) {
    return false;
  }
  const lowerLink: string = rawLink.toLowerCase();
  if (lowerLink === img.url.trim().toLowerCase() || lowerLink === img.resolvedFullUrl().trim().toLowerCase()) {
    return false;
  }
  return !isPostImageAssetUrl(rawLink);
}

function extractHostWithoutWww(rawUrl: string): string {
  const m: RegExpExecArray | null = /^https?:\/\/([^/?#:]+)/i.exec(rawUrl.trim());
  if (m === null) {
    return '';
  }
  const host: string = (m[1] ?? '').toLowerCase();
  return host.startsWith('www.') ? host.slice(4) : host;
}

/**
 * v1.1.59 Onebox 全宽顶部封面图组件（1:1 对齐 Android `cee1eac`）：
 * 纵横比限制在 [1.1, 2.4]，最大高度 220vp，加载失败自动隐藏不留破损占位。
 */
@Component
struct OneboxCoverImage {
  @Prop imageUrl: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;

  @State private failed: boolean = false;
  @State private aspectRatioVal: number = 16 / 9;

  build() {
    if (!this.failed && this.imageUrl.trim().length > 0) {
      Column() {
        EchImage({
          url: this.imageUrl,
          imgWidth: '100%',
          imgHeight: 'auto',
          aspectRatioValue: this.aspectRatioVal,
          maxImgHeight: 220,
          radiusVp: 8,
          fit: ImageFit.Cover,
          placeholderBg: withHexAlpha(this.palette.cardSurface, '73'),
          showLoadingIcon: false,
          enableAnimations: this.enableAnimations,
          isDarkSurface: this.palette.isDark,
          onLoadedDimensions: (wVp: number, hVp: number) => {
            if (wVp > 0 && hVp > 0) {
              this.aspectRatioVal = Math.max(1.1, Math.min(2.4, wVp / hVp));
            }
          },
          onLoadFailed: () => {
            this.failed = true;
          }
        })
      }
      .width('100%')
      .borderRadius(8)
      .clip(true)
      .border({ width: 0.5, color: this.palette.hairline })
    }
  }
}

/**
 * v1.1.59 LDC 积分红包 / CDK 福利分发 / 社区微应用品牌交互卡片（1:1 对齐 Android `ForumSpecialEmbedCard`）。
 */
@Component
struct ForumSpecialEmbedCard {
  @Prop spec: ForumSpecialEmbedSpec = new ForumSpecialEmbedSpec('mini_app', '', '', '', '打开', true);
  @Prop url: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onOpenLink: (url: string) => void = () => {};

  private cardGradientColors(): Array<[ResourceColor, number]> {
    const isDark: boolean = this.palette.isDark;
    if (this.spec.kind === 'red_envelope') {
      return isDark
        ? [['#47B91C1C', 0.0], ['#387F1D1D', 0.55], ['#24D97706', 1.0]]
        : [['#FFFFF5F5', 0.0], ['#FFFEF2F2', 0.55], ['#FFFFFBEB', 1.0]];
    }
    if (this.spec.kind === 'cdk') {
      return isDark
        ? [['#38BE185D', 0.0], [this.palette.subtleSurface, 1.0]]
        : [['#FFFDF2F8', 0.0], ['#FFFFFFFF', 1.0]];
    }
    return isDark
      ? [['#2ED97706', 0.0], [this.palette.subtleSurface, 1.0]]
      : [['#FFFFFBEB', 0.0], ['#FFFFFFFF', 1.0]];
  }

  private borderColorHex(): string {
    const isDark: boolean = this.palette.isDark;
    if (this.spec.kind === 'red_envelope') {
      return isDark ? '#6BEF4444' : '#47EF4444';
    }
    if (this.spec.kind === 'cdk') {
      return isDark ? '#5CEC4899' : '#42EC4899';
    }
    return isDark ? '#5CF59E0B' : '#47F59E0B';
  }

  private iconGradientColors(): Array<[ResourceColor, number]> {
    if (this.spec.kind === 'red_envelope') {
      return [['#FFDC2626', 0.0], ['#FFB91C1C', 1.0]];
    }
    if (this.spec.kind === 'cdk') {
      return [['#FFEC4899', 0.0], ['#FFBE185D', 1.0]];
    }
    return [['#FFF59E0B', 0.0], ['#FFD97706', 1.0]];
  }

  private iconTintHex(): string {
    if (this.spec.kind === 'red_envelope') {
      return '#FDE68A';
    }
    if (this.spec.kind === 'cdk') {
      return '#FDF2F8';
    }
    return this.palette.isDark ? '#1C1917' : '#FFFFFF';
  }

  private iconName(): string {
    return this.spec.kind === 'mini_app' ? 'Sparkles' : 'Gift';
  }

  private titleColorHex(): string {
    const isDark: boolean = this.palette.isDark;
    if (this.spec.kind === 'red_envelope') {
      return isDark ? '#FEF3C7' : '#991B1B';
    }
    if (this.spec.kind === 'cdk') {
      return isDark ? '#FCE7F3' : '#9D174D';
    }
    return this.palette.inkPrimary;
  }

  private subColorHex(): string {
    if (this.spec.kind === 'red_envelope') {
      return this.palette.isDark ? '#CCFED7AA' : '#B45309';
    }
    return this.palette.inkSecondary;
  }

  private ctaBgHex(): string {
    const isDark: boolean = this.palette.isDark;
    if (this.spec.kind === 'red_envelope') {
      return isDark ? '#F59E0B' : '#DC2626';
    }
    if (this.spec.kind === 'cdk') {
      return isDark ? '#3DEC4899' : '#DB2777';
    }
    return isDark ? '#2EF59E0B' : '#D97706';
  }

  private ctaFgHex(): string {
    const isDark: boolean = this.palette.isDark;
    if (this.spec.kind === 'red_envelope') {
      return isDark ? '#1C1917' : '#FEF3C7';
    }
    if (this.spec.kind === 'cdk') {
      return isDark ? '#FBCFE8' : '#FFFFFF';
    }
    return isDark ? this.palette.brandGold : '#FFFFFF';
  }

  build() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({ name: this.iconName(), sizeVp: 20, color: this.iconTintHex() })
      }
      .width(38)
      .height(38)
      .borderRadius(10)
      .linearGradient({ direction: GradientDirection.RightBottom, colors: this.iconGradientColors() })

      Column({ space: 2 }) {
        Text(this.spec.title)
          .fontSize(14)
          .fontWeight(600)
          .fontColor(this.titleColorHex())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.spec.subtitle)
          .fontSize(11.5)
          .fontColor(this.subColorHex())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 2 }) {
        Text(this.spec.ctaLabel)
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.ctaFgHex())
          .maxLines(1)
        LinDoIcon({ name: 'ChevronRight', sizeVp: 13, color: this.ctaFgHex() })
      }
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(999)
      .backgroundColor(this.ctaBgHex())
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ maxWidth: 440 })
    .padding({ left: 13, right: 13, top: 11, bottom: 11 })
    .borderRadius(12)
    .linearGradient({ direction: GradientDirection.Right, colors: this.cardGradientColors() })
    .border({ width: 0.6, color: this.borderColorHex() })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.url.trim().length > 0) {
        this.onOpenLink(this.url.trim());
      }
    })
  }
}

/**
 * v1.1.59 通用外部 iframe 嵌入卡片（1:1 对齐 Android `GenericIframeEmbedCard`，不再误落入深色视频播放器占位）。
 */
@Component
struct GenericIframeEmbedCard {
  @Prop label: string = '';
  @Prop url: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onOpenLink: (url: string) => void = () => {};

  private hostText(): string {
    return extractHostWithoutWww(this.url);
  }

  build() {
    Row({ space: 10 }) {
      LinDoIcon({ name: 'Globe', sizeVp: 18, color: this.palette.activeChipText })
      Column({ space: 1 }) {
        Text(this.label.trim().length > 0 ? this.label.trim() : '外部嵌入内容')
          .fontSize(13.5)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.hostText().length > 0) {
          Text(this.hostText())
            .fontSize(11.5)
            .fontColor(this.palette.inkTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      LinDoIcon({ name: 'ExternalLink', sizeVp: 15, color: this.palette.inkTertiary })
    }
    .width('100%')
    .padding({ left: 13, right: 13, top: 10, bottom: 10 })
    .borderRadius(11)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (this.url.trim().length > 0) {
        this.onOpenLink(this.url.trim());
      }
    })
  }
}

/**
 * 单张帖子图片容器：独立管理容器宽度、解码后真实宽高与加载失败兜底，1:1 对齐 Android 等比渲染策略。
 */
@Component
struct PostSingleImageCard {
  @Prop @Watch('onImagePropChanged') image: RichImageItem = new RichImageItem('');
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onTapImage: () => void = () => {};
  onTapExternalLink: (url: string) => void = () => {};

  @State private containerWidthVp: number = 320;
  @State private measuredW: number = 0;
  @State private measuredH: number = 0;
  @State private loadFailed: boolean = false;
  @State private loadCompleted: boolean = false;
  // 0=loading, 1=loaded, -1=transient failure (eligible for 1 auto-resume), -2=explicit/permanent failure
  @State private loadState: number = 0;
  @State private reloadNonce: number = 0;
  @State private stalledLoading: boolean = false;
  @StorageProp(APP_STORAGE_MEDIA_RECOVERY_EPOCH) @Watch('onMediaRecoveryEpochChanged') private mediaRecoveryEpoch: number = 0;
  private lastUrl: string = '';
  private autoResumeCount: number = 0;
  private stallTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncImageState();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearStallTimer();
  }

  private clearStallTimer(): void {
    if (this.stallTimerId >= 0) {
      clearTimeout(this.stallTimerId);
      this.stallTimerId = -1;
    }
  }

  private armStallTimer(): void {
    this.clearStallTimer();
    this.stalledLoading = false;
    const expectedUrl: string = this.image.url;
    const expectedNonce: number = this.reloadNonce;
    this.stallTimerId = setTimeout(() => {
      this.stallTimerId = -1;
      if (!this.disposed && this.loadState === 0 && this.image.url === expectedUrl && this.reloadNonce === expectedNonce) {
        this.stalledLoading = true;
      }
    }, 12_500);
  }

  private onImagePropChanged(): void {
    if (this.image.url !== this.lastUrl) {
      this.syncImageState();
    }
  }

  private onMediaRecoveryEpochChanged(): void {
    if (this.disposed || this.loadState !== -1 || this.autoResumeCount >= 1) {
      return;
    }
    if (!ArkWebApiBridge.shared().canResumePostImage()) {
      return;
    }
    this.autoResumeCount += 1;
    this.retryImageLoad(false);
  }

  private syncImageState(): void {
    this.lastUrl = this.image.url;
    this.loadFailed = false;
    this.loadCompleted = false;
    this.loadState = 0;
    this.stalledLoading = false;
    this.autoResumeCount = 0;
    const cached: CachedImageDims | null = PostImageDimensionCache.get(this.image.url);
    if (cached !== null) {
      this.measuredW = cached.widthVp;
      this.measuredH = cached.heightVp;
    } else {
      this.measuredW = 0;
      this.measuredH = 0;
    }
    this.armStallTimer();
  }

  private retryImageLoad(resetAutoCount: boolean = true): void {
    if (resetAutoCount) {
      this.autoResumeCount = 0;
    }
    if (this.image.url.trim().length > 0) {
      EchImageCache.evictCachedUrl(this.image.url);
    }
    const fullUrl: string = this.image.resolvedFullUrl();
    if (fullUrl.length > 0 && fullUrl !== this.image.url) {
      EchImageCache.evictCachedUrl(fullUrl);
    }
    this.loadFailed = false;
    this.loadCompleted = false;
    this.loadState = 0;
    this.stalledLoading = false;
    this.reloadNonce += 1;
    this.armStallTimer();
  }

  private resolvedBox(): ResolvedImageBoxSize | null {
    const avail: number = Math.min(560, Math.max(120, this.containerWidthVp));
    const cached: CachedImageDims | null = PostImageDimensionCache.get(this.image.url);
    const effW: number = this.measuredW > 0
      ? this.measuredW
      : (this.image.width > 0 ? this.image.width : (cached !== null ? cached.widthVp : 0));
    const effH: number = this.measuredH > 0
      ? this.measuredH
      : (this.image.height > 0 ? this.image.height : (cached !== null ? cached.heightVp : 0));
    const effAr: number = effW > 0 && effH > 0 ? (effW / effH) : this.image.aspectRatio;
    return computeUnifiedImageBoxSize(avail, effW, effH, effAr, 360);
  }

  private boxWidthValue(): Length {
    const box: ResolvedImageBoxSize | null = this.resolvedBox();
    return box !== null ? box.widthVp : '100%';
  }

  private boxHeightValue(): Length {
    const box: ResolvedImageBoxSize | null = this.resolvedBox();
    return box !== null ? box.heightVp : 200;
  }

  private handleTap(): void {
    if (isExternalArticleImageLink(this.image)) {
      this.onTapExternalLink(this.image.linkUrl.trim());
    } else {
      this.onTapImage();
    }
  }

  private specialImageSpec(): ForumSpecialEmbedSpec | null {
    if (!isExternalArticleImageLink(this.image)) {
      return null;
    }
    return LinuxDoSiteRules.classifyForumSpecialEmbed(this.image.linkUrl.trim(), false, this.image.alt);
  }

  private imageBadgeLabel(): string {
    const spec: ForumSpecialEmbedSpec | null = this.specialImageSpec();
    if (spec !== null) {
      if (spec.kind === 'red_envelope') {
        return 'LDC 红包 · 点击领取 ›';
      }
      if (spec.kind === 'cdk') {
        return 'CDK 福利 · 点击领取 ›';
      }
      return '社区微应用 · 点击打开 ›';
    }
    if (isExternalArticleImageLink(this.image)) {
      const host: string = extractHostWithoutWww(this.image.linkUrl);
      return host.length > 0 ? (host + ' ↗') : '';
    }
    return '';
  }

  private imageBadgeBg(): string {
    const spec: ForumSpecialEmbedSpec | null = this.specialImageSpec();
    if (spec !== null) {
      if (spec.kind === 'red_envelope') {
        return '#EBDC2626';
      }
      if (spec.kind === 'cdk') {
        return '#E6DB2777';
      }
      return '#E6D97706';
    }
    return '#B80F172A';
  }

  private imageBadgeFg(): string {
    const spec: ForumSpecialEmbedSpec | null = this.specialImageSpec();
    if (spec !== null && spec.kind === 'red_envelope') {
      return '#FEF3C7';
    }
    return '#FFFFFF';
  }

  private imageBadgeBorder(): string {
    const spec: ForumSpecialEmbedSpec | null = this.specialImageSpec();
    if (spec !== null && spec.kind === 'red_envelope') {
      return '#6BFDE047';
    }
    return '#2EFFFFFF';
  }

  private imageLinkOutlineBorder(): string {
    const spec: ForumSpecialEmbedSpec | null = this.specialImageSpec();
    if (spec !== null) {
      if (spec.kind === 'red_envelope') {
        return '#66EF4444';
      }
      if (spec.kind === 'cdk') {
        return '#59EC4899';
      }
      return '#59F59E0B';
    }
    return '';
  }

  build() {
    Column() {
      if (this.loadFailed) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Image', sizeVp: 16, color: this.palette.inkTertiary })
          Text('图片加载失败')
            .fontSize(12.5)
            .fontColor(this.palette.inkSecondary)
            .layoutWeight(1)
          Text('重试图片')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkPrimary)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(999)
            .backgroundColor(this.palette.cardSurface)
            .border({ width: 0.5, color: this.palette.hairline })
            .onClick(() => {
              this.retryImageLoad(true);
            })
          Text(this.imageBadgeLabel().length > 0 ? this.imageBadgeLabel() : '查看图片')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(999)
            .backgroundColor(this.palette.activeChipBg)
            .onClick(() => {
              this.handleTap();
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .alignItems(VerticalAlign.Center)
      } else {
        Stack({ alignContent: Alignment.BottomEnd }) {
          EchImage({
            url: this.image.url,
            fallbackUrl: this.image.resolvedFullUrl(),
            imgWidth: this.boxWidthValue(),
            imgHeight: this.boxHeightValue(),
            maxImgHeight: 360,
            radiusVp: 10,
            fit: ImageFit.Contain,
            placeholderBg: withHexAlpha(this.palette.subtleSurface, 'C7'),
            showLoadingIcon: true,
            loadingIconColor: this.palette.inkTertiary,
            enableAnimations: this.enableAnimations,
            isDarkSurface: this.palette.isDark,
            reloadNonce: this.reloadNonce,
            allowRecoveryAutoResume: true,
            freezeAnimationWhileScrolling: true,
            onLoadSuccess: () => {
              this.clearStallTimer();
              this.stalledLoading = false;
              this.loadCompleted = true;
              this.loadState = 1;
            },
            onLoadedDimensions: (wVp: number, hVp: number) => {
              this.clearStallTimer();
              this.stalledLoading = false;
              this.loadCompleted = true;
              this.loadState = 1;
              PostImageDimensionCache.put(this.image.url, wVp, hVp);
              const actualAr: number = wVp / Math.max(1, hVp);
              const declaredAr: number = this.image.width > 0 && this.image.height > 0
                ? (this.image.width / this.image.height)
                : this.image.aspectRatio;
              if (declaredAr <= 0 || Math.abs(actualAr - declaredAr) / declaredAr > 0.05) {
                this.measuredW = wVp;
                this.measuredH = hVp;
              }
            },
            onLoadFailureDetailed: (transientFailure: boolean) => {
              this.clearStallTimer();
              this.stalledLoading = false;
              this.loadFailed = true;
              this.loadState = transientFailure ? -1 : -2;
            }
          })

          if (this.stalledLoading && !this.loadCompleted) {
            Text('重试图片')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkPrimary)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(999)
              .backgroundColor(withHexAlpha(this.palette.cardSurface, 'EB'))
              .border({ width: 0.5, color: this.palette.hairline })
              .onClick(() => {
                this.retryImageLoad(true);
              })
          } else if (this.imageBadgeLabel().length > 0) {
            Text(this.imageBadgeLabel())
              .fontSize(11)
              .fontWeight(600)
              .fontColor(this.imageBadgeFg())
              .maxLines(1)
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(999)
              .backgroundColor(this.imageBadgeBg())
              .border({ width: 0.5, color: this.imageBadgeBorder() })
          }
        }
        .borderRadius(10)
        .clip(true)
        .backgroundColor(this.loadCompleted ? Color.Transparent : withHexAlpha(this.palette.subtleSurface, 'C7'))
        .border(
          this.imageLinkOutlineBorder().length > 0
            ? { width: 0.8, color: this.imageLinkOutlineBorder() }
            : (this.loadCompleted ? { width: 0 } : { width: 0.5, color: this.palette.hairline })
        )
        .onClick(() => {
          this.handleTap();
        })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: 560 })
    .alignItems(HorizontalAlign.Start)
    .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
      const w: number = Number(newSize.width);
      if (Number.isFinite(w) && w > 40 && Math.abs(w - this.containerWidthVp) > 4) {
        this.containerWidthVp = w;
      }
    })
  }
}

/**
 * 1:1 复刻 Android `PostRichContent`：
 * - 富文本段落（粗/斜/下划线/删除线/着色/高亮/行内代码/大号纯表情/脚注弹窗/可点链接与 @提及、站内搜索高亮）；
 * - 代码块（语法高亮 + 语言头 + 一键复制 + Mermaid 内联图表/源码双视图）；
 * - 数学公式块（原生 Unicode 排版 + 渲染预览弹窗）；
 * - Discourse 引用块（作者头像/标题/楼号跳转/展开完整引用）、7 类 Callout（含折叠与抽奖）、
 *   `<details>` 与块级剧透、音视频原生卡片、富文本横向表格、带封面 Onebox、交互式投票与等比图片画廊。
 */
@Component
export struct PostRichContent {
  @Prop @Watch('onRichSourceChange') postId: number = 0;
  @Prop @Watch('onRichSourceChange') cookedHtml: string = '';
  @Prop @Watch('onRichSourceChange') markdownRaw: string = '';
  @Prop polls: PollModel[] = [];
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop bodyFontFamily: string = '';
  @Prop bodyFontDeltaFp: number = 0;
  @Prop searchKeyword: string = '';
  @Prop isLoggedIn: boolean = true;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop enableQuoteSelectionMenu: boolean = false;
  @Prop canQuoteReply: boolean = false;

  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onOpenInternalRoute: (route: LinuxDoInternalRoute) => void = () => {};
  onOpenExternalUrl: (url: string) => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onOpenImages: (images: RichImageItem[], index: number) => void = () => {};
  onPollUpdated: (updated: PollModel) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onQuoteReplySelection: (selectedText: string) => void = () => {};
  onQuoteCopySelection: (selectedText: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private expandedDetailsKeys: string[] = [];
  @State private toggledCalloutKeys: string[] = [];
  @State private revealedSpoilerKeys: string[] = [];
  @State private revealedSpoilerBlockKeys: string[] = [];
  @State private expandedTableKeys: string[] = [];
  @State private mermaidSourceKeys: string[] = [];
  @State private copiedCodeKeys: string[] = [];
  @State private expandedQuoteBlocks: Map<string, RichBlockNode[]> = new Map<string, RichBlockNode[]>();
  @State private loadingQuoteKeys: string[] = [];
  @State private mermaidPreviewTitle: string = '';
  @State private mermaidPreviewCode: string = '';
  @State private academicPreviewTitle: string = '';
  @State private academicPreviewCode: string = '';
  @State private activeFootnote: FootnoteDefinition | null = null;
  @State private emojiRefreshTick: number = 0;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) @Watch('onEmojiCatalogVersionChanged') private emojiCatalogVersion: number = 0;

  private cachedEmojiUris: Map<string, string> = new Map<string, string>();
  private failedEmojiUrls: Set<string> = new Set<string>();
  private resumeEmojis: boolean = false;
  private loadingEmojiUrls: Map<string, ImageRequest> = new Map<string, ImageRequest>();
  private lastBoundPostId: number = 0;
  private disposed: boolean = false;
  private pendingCopyTimers: number[] = [];
  private expandedQuoteGalleries: Map<string, RichImageItem[]> = new Map<string, RichImageItem[]>();
  private memoSourceKey: string = '';
  private memoBlocks: RichBlockNode[] = [];
  private memoTopLevelRuns: RichSelectableRun[] = [];
  private memoGalleryImages: RichImageItem[] = [];
  private static readonly INITIAL_TABLE_ROW_CAP: number = 24;
  private memoFootnotes: Map<string, FootnoteDefinition> = new Map<string, FootnoteDefinition>();
  private memoMermaidCode: string = '';
  private memoMermaidModel: MermaidPreviewModel | null = null;

  aboutToAppear(): void {
    this.disposed = false;
    this.lastBoundPostId = this.postId;
    this.prefetchEmojisFromCurrentBlocks();
  }

  private cancelEmojiRequests(): void {
    this.loadingEmojiUrls.forEach((ticket: ImageRequest) => ticket.cancel());
    this.loadingEmojiUrls.clear();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.cancelEmojiRequests();
    for (let i = 0; i < this.pendingCopyTimers.length; i++) {
      clearTimeout(this.pendingCopyTimers[i]);
    }
    this.pendingCopyTimers = [];
  }

  private quoteGalleryImages(qKey: string): RichImageItem[] {
    const imgs: RichImageItem[] | undefined = this.expandedQuoteGalleries.get(qKey);
    return imgs !== undefined ? imgs : [];
  }

  private onEmojiCatalogVersionChanged(): void {
    this.failedEmojiUrls.clear();
    this.emojiRefreshTick += 1;
    this.prefetchEmojisFromCurrentBlocks();
  }

  private onRichSourceChange(): void {
    this.cancelEmojiRequests();
    if (this.postId !== this.lastBoundPostId) {
      this.lastBoundPostId = this.postId;
      this.failedEmojiUrls.clear();
      this.expandedDetailsKeys = [];
      this.toggledCalloutKeys = [];
      this.revealedSpoilerKeys = [];
      this.revealedSpoilerBlockKeys = [];
      this.expandedTableKeys = [];
      this.mermaidSourceKeys = [];
      this.copiedCodeKeys = [];
      this.expandedQuoteBlocks = new Map<string, RichBlockNode[]>();
      this.expandedQuoteGalleries = new Map<string, RichImageItem[]>();
      this.loadingQuoteKeys = [];
      this.mermaidPreviewTitle = '';
      this.mermaidPreviewCode = '';
      this.academicPreviewTitle = '';
      this.academicPreviewCode = '';
      this.activeFootnote = null;
    }
    this.prefetchEmojisFromCurrentBlocks();
  }

  private prefetchEmojisFromCurrentBlocks(): void {
    this.resumeEmojis = false;
    const blocks: RichBlockNode[] = this.computeRichBlocks();
    this.scanBlockListForEmojis(blocks);
  }

  private scanBlockListForEmojis(blocks: RichBlockNode[]): void {
    for (let i = 0; i < blocks.length; i++) {
      const b: RichBlockNode = blocks[i];
      this.scanSpansForEmojis(b.spans);
      for (let j = 0; j < b.listItems.length; j++) {
        this.scanSpansForEmojis(b.listItems[j]);
      }
      for (let h = 0; h < b.tableHeaderRich.length; h++) {
        this.scanSpansForEmojis(b.tableHeaderRich[h]);
      }
      for (let r = 0; r < b.tableRowsRich.length; r++) {
        const row: Array<RichInlineSpan[]> = b.tableRowsRich[r];
        for (let c = 0; c < row.length; c++) {
          this.scanSpansForEmojis(row[c]);
        }
      }
      for (let hb = 0; hb < b.tableHeaderBlocks.length; hb++) {
        if (b.tableHeaderBlocks[hb].length > 0) {
          this.scanBlockListForEmojis(b.tableHeaderBlocks[hb]);
        }
      }
      for (let rb = 0; rb < b.tableRowsBlocks.length; rb++) {
        const blockRow: Array<RichBlockNode[]> = b.tableRowsBlocks[rb];
        for (let cb = 0; cb < blockRow.length; cb++) {
          if (blockRow[cb].length > 0) {
            this.scanBlockListForEmojis(blockRow[cb]);
          }
        }
      }
      if (b.innerBlocks.length > 0 && b.kind !== 'details' && b.kind !== 'spoiler_block') {
        this.scanBlockListForEmojis(b.innerBlocks);
      }
    }
  }

  private scanSpansForEmojis(spans: RichInlineSpan[]): void {
    for (let i = 0; i < spans.length; i++) {
      const sp: RichInlineSpan = spans[i];
      if (sp.kind !== 'emoji' || sp.url.length === 0) {
        continue;
      }
      if (this.cachedEmojiUris.has(sp.url) || this.loadingEmojiUrls.has(sp.url)) {
        continue;
      }
      const memUri: string = EchImageCache.peekMemoryUri(sp.url);
      if (memUri.length > 0) {
        this.cachedEmojiUris.set(sp.url, memUri);
        continue;
      }
      const targetUrl: string = sp.url;
      const ticket = EchImageCache.request(targetUrl);
      this.loadingEmojiUrls.set(targetUrl, ticket);
      ticket.result.then((result: ImageLoadOutcome) => {
        if (!this.disposed && this.loadingEmojiUrls.get(targetUrl) === ticket) {
          if (result.uri.length > 0) {
            this.failedEmojiUrls.delete(targetUrl);
            this.cachedEmojiUris.set(targetUrl, result.uri);
            this.emojiRefreshTick += 1;
          } else if (!this.failedEmojiUrls.has(targetUrl)) {
            this.failedEmojiUrls.add(targetUrl);
            this.emojiRefreshTick += 1;
          }
        }
      }).catch(() => {
        if (!this.disposed && !this.failedEmojiUrls.has(targetUrl)) {
          this.failedEmojiUrls.add(targetUrl);
          this.emojiRefreshTick += 1;
        }
      }).finally(() => {
        if (this.loadingEmojiUrls.get(targetUrl) === ticket) {
          this.loadingEmojiUrls.delete(targetUrl);
        }
      });
    }
  }

  private toggleKeyInList(list: string[], key: string): string[] {
    if (list.includes(key)) {
      const next: string[] = [];
      for (let i = 0; i < list.length; i++) {
        if (list[i] !== key) {
          next.push(list[i]);
        }
      }
      return next;
    }
    return list.concat([key]);
  }

  private toggleSpoiler(key: string): void {
    this.revealedSpoilerKeys = this.toggleKeyInList(this.revealedSpoilerKeys, key);
  }

  private toggleSpoilerBlock(key: string, innerBlocks?: RichBlockNode[]): void {
    const expanding: boolean = !this.revealedSpoilerBlockKeys.includes(key);
    this.revealedSpoilerBlockKeys = this.toggleKeyInList(this.revealedSpoilerBlockKeys, key);
    if (expanding && innerBlocks !== undefined && innerBlocks.length > 0) {
      this.scanBlockListForEmojis(innerBlocks);
    }
  }

  private toggleDetails(key: string, innerBlocks?: RichBlockNode[]): void {
    const expanding: boolean = !this.expandedDetailsKeys.includes(key);
    this.expandedDetailsKeys = this.toggleKeyInList(this.expandedDetailsKeys, key);
    if (expanding && innerBlocks !== undefined && innerBlocks.length > 0) {
      this.scanBlockListForEmojis(innerBlocks);
    }
  }

  private toggleTableExpanded(key: string): void {
    this.expandedTableKeys = this.toggleKeyInList(this.expandedTableKeys, key);
  }

  private toggleCallout(key: string): void {
    this.toggledCalloutKeys = this.toggleKeyInList(this.toggledCalloutKeys, key);
  }

  private isCalloutExpanded(block: RichBlockNode, key: string): boolean {
    if (!block.calloutCollapsible) {
      return true;
    }
    const toggled: boolean = this.toggledCalloutKeys.includes(key);
    return block.calloutDefaultExpanded ? !toggled : toggled;
  }

  private toggleMermaidSource(key: string): void {
    this.mermaidSourceKeys = this.toggleKeyInList(this.mermaidSourceKeys, key);
  }

  private calloutAccentColor(kind: string): string {
    const k: string = kind.trim().toUpperCase();
    if (k === 'NOTE') {
      return '#3B82F6';
    }
    if (k === 'TIP') {
      return '#10B981';
    }
    if (k === 'IMPORTANT') {
      return '#8B5CF6';
    }
    if (k === 'WARNING') {
      return '#D97706';
    }
    if (k === 'CAUTION') {
      return '#EF4444';
    }
    if (k === 'QUOTE') {
      return this.palette.inkSecondary;
    }
    if (k === 'LOTTERY') {
      return this.palette.brandGold;
    }
    return this.palette.accent;
  }

  private isSpoilerDetails(title: string): boolean {
    const lower: string = title.trim().toLowerCase();
    return lower === '剧透' || lower === 'spoiler' || lower.includes('剧透') || lower.includes('隐藏');
  }

  private syntaxSpans(code: string, lang: string): HighlightSpan[] {
    return CodeSyntaxHighlighter.tokenize(code, lang, this.palette.isDark);
  }

  private isMermaidDiagram(lang: string): boolean {
    return CodeSyntaxHighlighter.isMermaidLanguage(lang.trim().toLowerCase());
  }

  private isMathDiagram(lang: string, code: string): boolean {
    const norm: string = lang.trim().toLowerCase();
    if (norm === 'math' || norm === 'latex' || norm === 'tex') {
      return true;
    }
    const trimmed: string = code.trim();
    return trimmed.startsWith('$$') && trimmed.endsWith('$$');
  }

  private canRenderDiagram(lang: string, code: string): boolean {
    return this.isMermaidDiagram(lang) || this.isMathDiagram(lang, code);
  }

  private mermaidModel(code: string): MermaidPreviewModel {
    if (this.memoMermaidModel !== null && this.memoMermaidCode === code) {
      return this.memoMermaidModel;
    }
    const parsed: MermaidPreviewModel = CodeSyntaxHighlighter.parseMermaidPreview(code);
    this.memoMermaidCode = code;
    this.memoMermaidModel = parsed;
    return parsed;
  }

  private specialSpecForOnebox(block: RichBlockNode): ForumSpecialEmbedSpec | null {
    const spec: ForumSpecialEmbedSpec | null = LinuxDoSiteRules.classifyForumSpecialEmbed(
      block.oneboxUrl,
      false,
      block.oneboxTitle
    );
    if (spec === null) {
      return null;
    }
    const desc: string = block.oneboxDesc.trim();
    if (desc.length > 0 && desc.length <= 64) {
      return new ForumSpecialEmbedSpec(spec.kind, spec.host, spec.title, desc, spec.ctaLabel, spec.compactSheet);
    }
    return spec;
  }

  private specialSpecForIframe(block: RichBlockNode): ForumSpecialEmbedSpec | null {
    return LinuxDoSiteRules.classifyForumSpecialEmbed(block.mediaUrl, true, block.mediaLabel);
  }

  private standaloneSpecialLink(spans: RichInlineSpan[]): StandaloneSpecialLink | null {
    return extractStandaloneSpecialLink(spans);
  }

  private findPoll(name: string): PollModel | null {
    for (let i = 0; i < this.polls.length; i++) {
      if (this.polls[i].name === name) {
        return this.polls[i];
      }
    }
    return this.polls.length > 0 ? this.polls[0] : null;
  }

  private openFootnoteByHref(rawHref: string): void {
    this.computeRichBlocks();
    const def: FootnoteDefinition | null = resolveFootnoteForAnchor(this.memoFootnotes, rawHref);
    if (def !== null) {
      this.activeFootnote = def;
    } else {
      this.onToast('未找到对应脚注内容');
    }
  }

  private handleLinkTap(rawUrl: string): void {
    const clean: string = rawUrl.trim();
    if (clean.length === 0) {
      return;
    }
    if (FeatureLinks.resolveFeature(clean) !== null) {
      this.onOpenExternalUrl(clean);
      return;
    }
    if (clean.startsWith('#fn') || clean.startsWith('#footnote')) {
      this.openFootnoteByHref(clean);
      return;
    }
    if (clean.toLowerCase().startsWith('mailto:')) {
      const email: string = clean.slice(7).split('?')[0].trim();
      if (email.length > 0) {
        try {
          const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, email);
          pasteboard.getSystemPasteboard().setData(data);
          this.onToast('已复制邮箱地址：' + email);
          return;
        } catch (_err) {
          // fall through to external open
        }
      }
      this.onOpenExternalUrl(clean);
      return;
    }
    const route: LinuxDoInternalRoute | null = LinuxDoSiteRules.parseInternalRoute(clean);
    if (route !== null) {
      if (route.kind === 'topic') {
        this.onOpenTopicFloor(route.topicId, route.postNumber);
        return;
      }
      if (route.kind === 'user' && route.username.length > 0) {
        this.onInspectUser(route.username);
        return;
      }
      this.onOpenInternalRoute(route);
      return;
    }
    this.onOpenExternalUrl(clean);
  }

  private copyCode(key: string, code: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (this.disposed) {
          return;
        }
        if (!this.copiedCodeKeys.includes(key)) {
          this.copiedCodeKeys = this.copiedCodeKeys.concat([key]);
        }
        this.onToast('已复制代码');
        const tid: number = setTimeout(() => {
          const kept: number[] = [];
          for (let i = 0; i < this.pendingCopyTimers.length; i++) {
            if (this.pendingCopyTimers[i] !== tid) {
              kept.push(this.pendingCopyTimers[i]);
            }
          }
          this.pendingCopyTimers = kept;
          if (this.disposed) {
            return;
          }
          const next: string[] = [];
          for (let i = 0; i < this.copiedCodeKeys.length; i++) {
            if (this.copiedCodeKeys[i] !== key) {
              next.push(this.copiedCodeKeys[i]);
            }
          }
          this.copiedCodeKeys = next;
        }, 2000);
        this.pendingCopyTimers.push(tid);
      });
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private async toggleFullQuote(key: string, topicId: number, postNumber: number): Promise<void> {
    if (this.expandedQuoteBlocks.has(key)) {
      const copy: Map<string, RichBlockNode[]> = new Map<string, RichBlockNode[]>(this.expandedQuoteBlocks);
      copy.delete(key);
      this.expandedQuoteBlocks = copy;
      this.expandedQuoteGalleries.delete(key);
      return;
    }
    if (topicId <= 0 || postNumber <= 0 || this.loadingQuoteKeys.includes(key)) {
      return;
    }
    const boundPostId: number = this.postId;
    this.loadingQuoteKeys = this.loadingQuoteKeys.concat([key]);
    const res: ApiResult<PostItem> = await DiscourseClient.fetchPostByNumber(topicId, postNumber);
    if (this.disposed || this.postId !== boundPostId) {
      return;
    }
    this.loadingQuoteKeys = this.toggleKeyInList(this.loadingQuoteKeys, key);
    if (res.ok && res.data !== null) {
      const blocks: RichBlockNode[] = parseDiscourseCooked(res.data.cookedHtml);
      this.scanBlockListForEmojis(blocks);
      this.expandedQuoteGalleries.set(key, extractAllGalleryImages(blocks));
      const copy: Map<string, RichBlockNode[]> = new Map<string, RichBlockNode[]>(this.expandedQuoteBlocks);
      copy.set(key, blocks);
      this.expandedQuoteBlocks = copy;
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.onToast('获取完整引用失败');
    }
  }

  private makeDisplaySpan(sp: RichInlineSpan, text: string, matched: boolean): DisplayRichSpan {
    return new DisplayRichSpan(
      sp.kind,
      text,
      sp.url,
      matched,
      sp.bold,
      sp.italic,
      sp.strike,
      sp.underline,
      sp.code,
      sp.largeEmoji,
      sp.colorHex,
      sp.bgColorHex,
      '',
      false,
      '',
      '',
      sp.headingLevel,
      sp.mutedSecondary
    );
  }

  private expandDisplaySpans(spans: RichInlineSpan[], blockKey: string, _tick: number): DisplayRichSpan[] {
    const out: DisplayRichSpan[] = [];
    const kw: string = this.searchKeyword.trim();
    const kwLower: string = kw.toLowerCase();
    for (let i = 0; i < spans.length; i++) {
      const sp: RichInlineSpan = spans[i];
      if (sp.kind === 'spoiler') {
        const skey: string = blockKey + '_spoiler_' + i.toString();
        const revealed: boolean = this.revealedSpoilerKeys.includes(skey);
        out.push(new DisplayRichSpan('spoiler', sp.text, sp.url, false, sp.bold, sp.italic, sp.strike, sp.underline,
          sp.code, false, sp.colorHex, sp.bgColorHex, skey, revealed, '', '', sp.headingLevel, sp.mutedSecondary));
        continue;
      }
      if (sp.kind === 'emoji') {
        const uri: string = sp.url.length > 0
          ? ((this.cachedEmojiUris.get(sp.url) ?? '') || EchImageCache.peekMemoryUri(sp.url))
          : '';
        const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(sp.text);
        const isFailed: boolean = sp.url.length === 0 || this.failedEmojiUrls.has(sp.url);
        const fallback: string = uni.length > 0 ? uni : (isFailed ? sp.text : '\u3000');
        out.push(new DisplayRichSpan('emoji', sp.text, sp.url, false, false, false, false, false,
          false, sp.largeEmoji, '', '', '', false, uri, fallback, sp.headingLevel, sp.mutedSecondary));
        continue;
      }
      if (sp.kind === 'footnote' || kwLower.length === 0 || sp.text.length === 0) {
        out.push(this.makeDisplaySpan(sp, sp.text, false));
        continue;
      }
      const lower: string = sp.text.toLowerCase();
      let cursor: number = 0;
      let hitIdx: number = lower.indexOf(kwLower, cursor);
      if (hitIdx < 0) {
        out.push(this.makeDisplaySpan(sp, sp.text, false));
        continue;
      }
      while (hitIdx >= 0) {
        if (hitIdx > cursor) {
          out.push(this.makeDisplaySpan(sp, sp.text.slice(cursor, hitIdx), false));
        }
        out.push(this.makeDisplaySpan(sp, sp.text.slice(hitIdx, hitIdx + kwLower.length), true));
        cursor = hitIdx + kwLower.length;
        hitIdx = lower.indexOf(kwLower, cursor);
      }
      if (cursor < sp.text.length) {
        out.push(this.makeDisplaySpan(sp, sp.text.slice(cursor), false));
      }
    }
    return out;
  }

  private resolveSpanTextColor(sp: DisplayRichSpan, baseColor: string, inQuote: boolean): string {
    if (sp.matched) {
      return this.palette.isDark ? '#FEF08A' : '#111827';
    }
    if (sp.colorHex.length > 0) {
      return sp.colorHex;
    }
    if (sp.mutedSecondary) {
      return this.palette.inkSecondary;
    }
    if (sp.headingLevel > 0) {
      return this.palette.inkPrimary;
    }
    if (sp.strike && !sp.bold) {
      return this.palette.inkTertiary;
    }
    if (sp.bold && !inQuote) {
      return this.palette.inkPrimary;
    }
    return baseColor;
  }

  private resolveSpanFontSize(sp: DisplayRichSpan, fontSizeVp: number): number {
    if (sp.headingLevel === 1) {
      return this.effFontSize(18 * this.fontScale);
    }
    if (sp.headingLevel === 2) {
      return this.effFontSize(16.5 * this.fontScale);
    }
    if (sp.headingLevel >= 3) {
      return this.effFontSize(15.5 * this.fontScale);
    }
    return this.effFontSize(fontSizeVp);
  }

  private resolveSpanBgColor(sp: DisplayRichSpan): ResourceColor {
    if (sp.matched) {
      return this.palette.isDark ? '#66FBBF24' : '#AAFEF08A';
    }
    if (sp.bgColorHex.length > 0) {
      return sp.bgColorHex;
    }
    return Color.Transparent;
  }

  private resolveSpanDecoration(sp: DisplayRichSpan): TextDecorationType {
    if (sp.strike) {
      return TextDecorationType.LineThrough;
    }
    if (sp.underline) {
      return TextDecorationType.Underline;
    }
    return TextDecorationType.None;
  }

  private resolveSpanWeight(sp: DisplayRichSpan, defaultBold: boolean): FontWeight | number {
    if (sp.bold) {
      return FontWeight.Bold;
    }
    if (defaultBold || sp.matched) {
      return 600;
    }
    return FontWeight.Normal;
  }

  private quoteTitleDisplay(block: RichBlockNode): string {
    if (block.quoteTitle.trim().length > 0) {
      return block.quoteTitle.trim();
    }
    if (block.quoteUser.trim().length > 0) {
      return '@' + block.quoteUser.trim();
    }
    return '引用';
  }

  private findGalleryStartIndex(allImgs: RichImageItem[], target: RichImageItem, fallbackIdx: number): number {
    const targetFull: string = target.resolvedFullUrl();
    for (let i = 0; i < allImgs.length; i++) {
      if (allImgs[i].url === target.url || allImgs[i].resolvedFullUrl() === targetFull) {
        return i;
      }
    }
    return Math.max(0, Math.min(allImgs.length - 1, fallbackIdx));
  }

  private effFontSize(baseVp: number): number {
    return Math.max(11, Math.min(30, baseVp + this.bodyFontDeltaFp));
  }

  private effLineHeight(baseVp: number): number {
    return Math.max(17, Math.min(48, baseVp + this.bodyFontDeltaFp * 1.55));
  }

  private hasInlineImageSpans(spans: RichInlineSpan[]): boolean {
    for (let i = 0; i < spans.length; i++) {
      if (spans[i].kind === 'image' && spans[i].url.length > 0) {
        return true;
      }
    }
    return false;
  }

  private groupInlineRenderSegments(spans: RichInlineSpan[]): InlineRenderSegment[] {
    const out: InlineRenderSegment[] = [];
    let pendingText: RichInlineSpan[] = [];
    for (let i = 0; i < spans.length; i++) {
      const sp: RichInlineSpan = spans[i];
      if (sp.kind === 'image' && sp.url.length > 0) {
        if (pendingText.length > 0) {
          out.push(new InlineRenderSegment(false, null, pendingText));
          pendingText = [];
        }
        out.push(new InlineRenderSegment(true, sp, []));
      } else {
        pendingText.push(sp);
      }
    }
    if (pendingText.length > 0) {
      out.push(new InlineRenderSegment(false, null, pendingText));
    }
    return out;
  }

  @Builder
  private renderInlineImageThumbnail(img: RichImageItem, allImgs: RichImageItem[], maxH: number) {
    Column() {
      EchImage({
        url: img.url,
        fallbackUrl: img.resolvedFullUrl(),
        imgWidth: '100%',
        imgHeight: 'auto',
        aspectRatioValue: img.aspectRatio,
        maxImgHeight: maxH,
        radiusVp: 8,
        fit: ImageFit.Contain,
        placeholderBg: withHexAlpha(this.palette.subtleSurface, 'C7'),
        showLoadingIcon: true,
        loadingIconColor: this.palette.inkTertiary,
        enableAnimations: this.enableAnimations,
        isDarkSurface: this.palette.isDark,
        allowRecoveryAutoResume: true,
        freezeAnimationWhileScrolling: true
      })
    }
    .width('100%')
    .borderRadius(8)
    .clip(true)
    .onClick(() => {
      if (isExternalArticleImageLink(img)) {
        this.handleLinkTap(img.linkUrl.trim());
        return;
      }
      const targetList: RichImageItem[] = allImgs.length > 0 ? allImgs : [img];
      const startIdx: number = this.findGalleryStartIndex(targetList, img, 0);
      this.onOpenImages(targetList, startIdx);
    })
  }

  private extractPlainTextForBase64(spans: RichInlineSpan[]): string {
    if (spans.length === 0) {
      return '';
    }
    let out: string = '';
    for (let i: number = 0; i < spans.length; i++) {
      const sp: RichInlineSpan = spans[i];
      if (sp.kind === 'image' || sp.kind === 'emoji') {
        continue;
      }
      if (sp.linkUrl.length > 0 && sp.text.trim().toLowerCase().startsWith('http')) {
        out += '\n';
        continue;
      }
      out += sp.text;
      if (sp.kind === 'code' || sp.code) {
        out += '\n';
      }
    }
    return out;
  }

  private hasDetectedBase64InSpans(spans: RichInlineSpan[]): boolean {
    const plain: string = this.extractPlainTextForBase64(spans);
    return plain.length >= 12 && Base64CipherDetector.detectFromPlainText(plain, 1).length > 0;
  }

  private hasDetectedBase64InText(rawText: string): boolean {
    return rawText.length >= 12 && Base64CipherDetector.detectFromPlainText(rawText, 1).length > 0;
  }

  private extractListPlainTextForBase64(items: RichInlineSpan[][]): string {
    if (items.length === 0) {
      return '';
    }
    let out: string = '';
    for (let i: number = 0; i < items.length; i++) {
      const line: string = this.extractPlainTextForBase64(items[i]);
      if (line.length > 0) {
        out += line + '\n';
      }
    }
    return out;
  }

  private hasDetectedBase64InList(items: RichInlineSpan[][]): boolean {
    const plain: string = this.extractListPlainTextForBase64(items);
    return plain.length >= 12 && Base64CipherDetector.detectFromPlainText(plain, 1).length > 0;
  }

  @Builder
  private renderRichInlineContent(
    spans: RichInlineSpan[],
    fontSizeVp: number,
    lineHeightVp: number,
    baseColor: string,
    allImgs: RichImageItem[],
    blockKey: string,
    defaultBold: boolean = false,
    inQuote: boolean = false,
    compactCell: boolean = false
  ) {
    if (!this.hasInlineImageSpans(spans)) {
      this.renderSpanText(spans, fontSizeVp, lineHeightVp, baseColor, allImgs, blockKey, defaultBold, inQuote)
    } else {
      Column({ space: 6 }) {
        ForEach(this.groupInlineRenderSegments(spans), (seg: InlineRenderSegment, sIdx: number) => {
          if (seg.isImage) {
            this.renderInlineImageThumbnail(seg.toImageItem(), allImgs, compactCell ? 120 : 260)
          } else {
            this.renderSpanText(
              seg.textSpans,
              fontSizeVp,
              lineHeightVp,
              baseColor,
              allImgs,
              blockKey + '_seg_' + sIdx.toString(),
              defaultBold,
              inQuote
            )
          }
        }, (seg: InlineRenderSegment, sIdx: number) =>
          blockKey + '_iseg_' + sIdx.toString() + '_' + (seg.isImage && seg.imageSpan !== null ? seg.imageSpan.url : 'txt'))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  private buildSpanEditMenuOptions(spans: RichInlineSpan[], blockKey: string): EditMenuOptions {
    return {
      onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => {
        if (!this.enableQuoteSelectionMenu) {
          return menuItems;
        }
        const customItems: Array<TextMenuItem> = [];
        if (this.canQuoteReply) {
          customItems.push({
            id: TextMenuItemId.of('lindo_quote_reply'),
            content: '引用回复'
          });
        }
        customItems.push({
          id: TextMenuItemId.of('lindo_quote_copy'),
          content: '引用并复制'
        });
        return customItems.concat(menuItems);
      },
      onMenuItemClick: (menuItem: TextMenuItem, range: TextRange): boolean => {
        if (!this.enableQuoteSelectionMenu) {
          return false;
        }
        const isQuoteReply: boolean = menuItem.id.equals(TextMenuItemId.of('lindo_quote_reply'));
        const isQuoteCopy: boolean = menuItem.id.equals(TextMenuItemId.of('lindo_quote_copy'));
        if (!isQuoteReply && !isQuoteCopy) {
          return false;
        }
        const startIdx: number = range.start !== undefined ? range.start : 0;
        const endIdx: number = range.end !== undefined ? range.end : 0;
        const displaySpans: DisplayRichSpan[] = this.expandDisplaySpans(spans, blockKey, this.emojiRefreshTick);
        const selected: string = extractSelectedPlainTextFromDisplaySpans(displaySpans, startIdx, endIdx).trim();
        if (selected.length === 0) {
          return true;
        }
        if (isQuoteReply) {
          this.onQuoteReplySelection(selected);
        } else {
          this.onQuoteCopySelection(selected);
        }
        return true;
      }
    };
  }

  private buildCodeEditMenuOptions(code: string, lang: string): EditMenuOptions {
    return {
      onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => {
        if (!this.enableQuoteSelectionMenu) {
          return menuItems;
        }
        const customItems: Array<TextMenuItem> = [];
        if (this.canQuoteReply) {
          customItems.push({
            id: TextMenuItemId.of('lindo_quote_reply'),
            content: '引用回复'
          });
        }
        customItems.push({
          id: TextMenuItemId.of('lindo_quote_copy'),
          content: '引用并复制'
        });
        return customItems.concat(menuItems);
      },
      onMenuItemClick: (menuItem: TextMenuItem, range: TextRange): boolean => {
        if (!this.enableQuoteSelectionMenu) {
          return false;
        }
        const isQuoteReply: boolean = menuItem.id.equals(TextMenuItemId.of('lindo_quote_reply'));
        const isQuoteCopy: boolean = menuItem.id.equals(TextMenuItemId.of('lindo_quote_copy'));
        if (!isQuoteReply && !isQuoteCopy) {
          return false;
        }
        const s: number = Math.max(0, Math.min(range.start !== undefined ? range.start : 0, range.end !== undefined ? range.end : 0));
        const e: number = Math.min(code.length, Math.max(range.start !== undefined ? range.start : 0, range.end !== undefined ? range.end : 0));
        const snippet: string = code.slice(s, e).trim();
        if (snippet.length === 0) {
          return true;
        }
        const cleanLang: string = lang.trim();
        const fenced: string = '```' + cleanLang + '\n' + snippet + '\n```';
        if (isQuoteReply) {
          this.onQuoteReplySelection(fenced);
        } else {
          this.onQuoteCopySelection(fenced);
        }
        return true;
      }
    };
  }

  @Builder
  private renderSpanText(
    spans: RichInlineSpan[],
    fontSizeVp: number,
    lineHeightVp: number,
    baseColor: string,
    allImgs: RichImageItem[],
    blockKey: string,
    defaultBold: boolean = false,
    inQuote: boolean = false
  ) {
    Text() {
      ForEach(this.expandDisplaySpans(spans, blockKey, this.emojiRefreshTick), (sp: DisplayRichSpan, idx: number) => {
        if (sp.kind === 'emoji') {
          if (sp.emojiUri.length > 0) {
            ImageSpan(sp.emojiUri)
              .width(this.resolveSpanFontSize(sp, fontSizeVp) * (sp.largeEmoji ? 1.65 : 1.25))
              .height(this.resolveSpanFontSize(sp, fontSizeVp) * (sp.largeEmoji ? 1.65 : 1.25))
              .verticalAlign(ImageSpanAlignment.CENTER)
          } else {
            Span(sp.emojiFallback)
              .fontSize(sp.largeEmoji ? this.resolveSpanFontSize(sp, fontSizeVp) * 1.45 : this.resolveSpanFontSize(sp, fontSizeVp))
              .fontColor(baseColor)
          }
        } else if (sp.kind === 'spoiler') {
          Span(sp.spoilerRevealed ? (' ' + sp.text + ' ') : ' [剧透内容 · 点击查看] ')
            .fontSize(sp.spoilerRevealed ? this.resolveSpanFontSize(sp, fontSizeVp) : this.resolveSpanFontSize(sp, fontSizeVp) * 0.88)
            .fontColor(sp.spoilerRevealed ? baseColor : this.palette.brandGold)
            .fontWeight(sp.spoilerRevealed ? FontWeight.Normal : FontWeight.Medium)
            .textBackgroundStyle({
              color: sp.spoilerRevealed
                ? withHexAlpha(this.palette.brandGold, this.palette.isDark ? '24' : '18')
                : this.palette.subtleSurface,
              radius: 4
            })
            .onClick(() => {
              this.toggleSpoiler(sp.spoilerKey);
            })
        } else if (sp.kind === 'footnote') {
          Span(' ' + sp.text + ' ')
            .fontSize(this.resolveSpanFontSize(sp, fontSizeVp) * 0.82)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .textBackgroundStyle({ color: this.palette.activeChipBg, radius: 4 })
            .onClick(() => {
              this.openFootnoteByHref(sp.url);
            })
        } else if (sp.kind === 'link' || sp.kind === 'mention') {
          Span(sp.text)
            .fontSize(this.resolveSpanFontSize(sp, fontSizeVp))
            .fontWeight(sp.kind === 'mention' || sp.bold || sp.headingLevel > 0 || defaultBold ? 600 : FontWeight.Normal)
            .fontStyle(sp.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontColor(sp.matched ? (this.palette.isDark ? '#FEF08A' : '#111827') : this.palette.accent)
            .decoration({
              type: sp.strike
                ? TextDecorationType.LineThrough
                : (sp.kind === 'link' ? TextDecorationType.Underline : TextDecorationType.None),
              color: this.palette.accent
            })
            .textBackgroundStyle({ color: this.resolveSpanBgColor(sp), radius: 3 })
            .onClick(() => {
              if (sp.kind === 'mention') {
                const uname: string = sp.text.replace(/^@/, '').trim();
                if (uname.length > 0) {
                  this.onInspectUser(uname);
                  return;
                }
              }
              this.handleLinkTap(sp.url);
            })
        } else if (sp.kind === 'code' || sp.code) {
          Span(' ' + sp.text + ' ')
            .fontSize(this.resolveSpanFontSize(sp, fontSizeVp) * 0.9)
            .fontFamily('monospace')
            .fontWeight(sp.bold ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(sp.matched ? (this.palette.isDark ? '#FEF08A' : '#111827') : this.palette.inkPrimary)
            .textBackgroundStyle({
              color: sp.matched
                ? (this.palette.isDark ? '#66FBBF24' : '#AAFEF08A')
                : this.palette.subtleSurface,
              radius: 4
            })
        } else {
          Span(sp.text)
            .fontSize(this.resolveSpanFontSize(sp, fontSizeVp))
            .fontWeight(this.resolveSpanWeight(sp, defaultBold || sp.headingLevel > 0))
            .fontStyle(sp.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontColor(this.resolveSpanTextColor(sp, baseColor, inQuote))
            .decoration({
              type: this.resolveSpanDecoration(sp),
              color: sp.strike ? this.palette.inkTertiary : this.resolveSpanTextColor(sp, baseColor, inQuote)
            })
            .textBackgroundStyle({ color: this.resolveSpanBgColor(sp), radius: 3 })
        }
      }, (sp: DisplayRichSpan, idx: number) =>
        blockKey + '_' + idx.toString() + '_' + sp.kind + '_' +
          (sp.kind === 'emoji'
            ? (sp.emojiUri + '|' + sp.emojiFallback)
            : (sp.kind === 'spoiler'
              ? (sp.spoilerRevealed ? '1' : '0')
              : (this.searchKeyword.length > 0 ? (sp.text.length.toString() + ':' + this.searchKeyword) : ''))) +
          '_' + (sp.matched ? 'm' : '') + '_' + this.bodyFontFamily + '_' + this.bodyFontDeltaFp.toString())
    }
    .fontFamily(this.bodyFontFamily.length > 0 ? this.bodyFontFamily : 'HarmonyOS Sans')
    .lineHeight(this.effLineHeight(lineHeightVp))
    .letterSpacing(this.palette.isDark ? 0.2 : 0.1)
    .width('100%')
    .copyOption(CopyOptions.LocalDevice)
    .editMenuOptions(this.buildSpanEditMenuOptions(spans, blockKey))
  }

  @Builder
  private renderGallery(images: RichImageItem[], allImgs: RichImageItem[]) {
    if (images.length === 1) {
      PostSingleImageCard({
        image: images[0],
        palette: this.palette,
        enableAnimations: this.enableAnimations,
        onTapImage: () => {
          const targetList: RichImageItem[] = allImgs.length > 0 ? allImgs : images;
          const startIdx: number = this.findGalleryStartIndex(targetList, images[0], 0);
          this.onOpenImages(targetList, startIdx);
        },
        onTapExternalLink: (url: string) => {
          this.handleLinkTap(url);
        }
      })
    } else {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(images, (img: RichImageItem, idx: number) => {
          Column() {
            EchImage({
              url: img.url,
              fallbackUrl: img.resolvedFullUrl(),
              imgWidth: '100%',
              imgHeight: images.length === 2 ? 156 : 120,
              radiusVp: 10,
              fit: ImageFit.Cover,
              placeholderBg: withHexAlpha(this.palette.subtleSurface, 'C7'),
              showLoadingIcon: true,
              loadingIconColor: this.palette.inkTertiary,
              enableAnimations: this.enableAnimations,
              isDarkSurface: this.palette.isDark,
              allowRecoveryAutoResume: true,
              freezeAnimationWhileScrolling: true
            })
          }
          .width(images.length === 2 ? '48.5%' : '32%')
          .margin({ right: 4, bottom: 4 })
          .borderRadius(10)
          .clip(true)
          .onClick(() => {
            if (isExternalArticleImageLink(img)) {
              this.handleLinkTap(img.linkUrl.trim());
              return;
            }
            const targetList: RichImageItem[] = allImgs.length > 0 ? allImgs : images;
            const startIdx: number = this.findGalleryStartIndex(targetList, img, idx);
            this.onOpenImages(targetList, startIdx);
          })
        }, (img: RichImageItem, idx: number) => img.url + '_' + idx.toString())
      }
      .width('100%')
      .constraintSize({ maxWidth: 560 })
    }
  }

  @Builder
  private renderMermaidCard(key: string, lang: string, code: string) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.mermaidModel(code).diagramType)
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.activeChipText)
          .layoutWeight(1)

        Text('渲染预览')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.brandGold)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .onClick(() => {
            this.mermaidPreviewTitle = this.mermaidModel(code).diagramType;
            this.mermaidPreviewCode = code;
          })

        Text('源码')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkSecondary)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .onClick(() => {
            this.toggleMermaidSource(key);
          })

        Text(this.copiedCodeKeys.includes(key) ? '已复制' : '复制代码')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.copiedCodeKeys.includes(key) ? this.palette.brandGold : this.palette.activeChipText)
          .padding({ left: 6, right: 2, top: 2, bottom: 2 })
          .onClick(() => {
            this.copyCode(key, code);
          })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
      .alignItems(VerticalAlign.Center)

      Column({ space: 6 }) {
        ForEach(this.mermaidModel(code).lines.slice(0, 12), (step: string, si: number) => {
          Row({ space: 8 }) {
            Text((si + 1).toString())
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.activeChipText)
              .width(18)
            Text(step)
              .fontSize(12.5 * this.fontScale)
              .lineHeight(18 * this.fontScale)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 9, right: 9, top: 6, bottom: 6 })
          .borderRadius(8)
          .backgroundColor(
            (step.includes('→') || step.includes('->') || step.includes('-->'))
              ? this.palette.cardSurface
              : withHexAlpha(this.palette.activeChipBg, '8C')
          )
          .border({ width: 0.5, color: this.palette.hairline })
          .alignItems(VerticalAlign.Center)
        }, (step: string, si: number) => key + '_mm_' + si.toString() + '_' + step)

        if (this.mermaidModel(code).lines.length > 12) {
          Text('共 ' + this.mermaidModel(code).lines.length.toString() + ' 项 · 点击「渲染预览」查看完整图表')
            .fontSize(11.5)
            .fontColor(this.palette.inkTertiary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 2 })
            .onClick(() => {
              this.mermaidPreviewTitle = this.mermaidModel(code).diagramType;
              this.mermaidPreviewCode = code;
            })
        }
      }
      .width('100%')
      .padding({ left: 10, right: 10, bottom: 10 })
    }
    .width('100%')
    .borderRadius(10)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
  }

  @Builder
  private renderCodeBlock(key: string, lang: string, code: string) {
    if (this.isMermaidDiagram(lang) && !this.mermaidSourceKeys.includes(key)) {
      this.renderMermaidCard(key, lang, code)
    } else {
      Column() {
        Row({ space: 8 }) {
          Text(lang.length > 0 ? lang : 'code')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
          Blank()
          if (this.isMermaidDiagram(lang)) {
            Text('图表视图')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.brandGold)
              .padding({ left: 6, right: 4, top: 2, bottom: 2 })
              .onClick(() => {
                this.toggleMermaidSource(key);
              })
          } else if (this.canRenderDiagram(lang, code)) {
            Text(this.isMathDiagram(lang, code) ? '公式预览' : '渲染预览')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.brandGold)
              .padding({ left: 8, right: 4, top: 2, bottom: 2 })
              .onClick(() => {
                if (this.isMathDiagram(lang, code)) {
                  this.academicPreviewTitle = '数学公式 (LaTeX)';
                  this.academicPreviewCode = code;
                } else {
                  this.mermaidPreviewTitle = lang.length > 0 ? lang : '图表预览';
                  this.mermaidPreviewCode = code;
                }
              })
          }
          Text(this.copiedCodeKeys.includes(key) ? '已复制' : '复制代码')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.copiedCodeKeys.includes(key) ? this.palette.brandGold : this.palette.activeChipText)
            .padding({ left: 8, right: 4, top: 2, bottom: 2 })
            .onClick(() => {
              this.copyCode(key, code);
            })
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

        Scroll() {
          Text() {
            ForEach(this.syntaxSpans(code, lang), (sp: HighlightSpan, si: number) => {
              Span(sp.text)
                .fontColor(sp.colorHex.length > 0 ? sp.colorHex : this.palette.inkBody)
                .fontWeight(sp.bold ? 600 : FontWeight.Normal)
                .fontStyle(sp.italic ? FontStyle.Italic : FontStyle.Normal)
            }, (_sp: HighlightSpan, si: number) => key + '_sp_' + si.toString() + (this.palette.isDark ? '_d' : '_l'))
          }
          .fontSize(13 * this.fontScale)
          .fontFamily('monospace')
          .lineHeight(19 * this.fontScale)
          .copyOption(CopyOptions.LocalDevice)
          .editMenuOptions(this.buildCodeEditMenuOptions(code, lang))
        }
        .scrollable(ScrollDirection.Horizontal)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .padding(10)
      }
      .width('100%')
      .borderRadius(8)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.5, color: this.palette.hairline })
    }
  }

  @Builder
  private renderMathBlock(key: string, latex: string) {
    Column() {
      Row({ space: 8 }) {
        Text('数学公式')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkSecondary)
        Blank()
        Text('渲染预览')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.brandGold)
          .padding({ left: 6, right: 4, top: 2, bottom: 2 })
          .onClick(() => {
            this.academicPreviewTitle = '数学公式';
            this.academicPreviewCode = latex;
          })
        Text(this.copiedCodeKeys.includes(key) ? '已复制' : '复制')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.copiedCodeKeys.includes(key) ? this.palette.brandGold : this.palette.activeChipText)
          .padding({ left: 6, right: 4, top: 2, bottom: 2 })
          .onClick(() => {
            this.copyCode(key, latex);
          })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .border({ width: { bottom: 0.5 }, color: this.palette.hairline })

      Scroll() {
        Row() {
          Text(formatMathForNativeDisplay(latex))
            .fontSize(16.5 * this.fontScale)
            .lineHeight(25 * this.fontScale)
            .fontFamily('serif')
            .fontStyle(FontStyle.Italic)
            .fontColor(this.palette.inkPrimary)
            .copyOption(CopyOptions.LocalDevice)
        }
        .constraintSize({ minWidth: '100%' })
        .justifyContent(FlexAlign.Center)
        .padding({ left: 14, right: 14, top: 14, bottom: 14 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
    }
    .width('100%')
    .borderRadius(10)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
  }

  private tableHeaderCellBlocks(block: RichBlockNode, colIdx: number): RichBlockNode[] {
    return colIdx < block.tableHeaderBlocks.length ? block.tableHeaderBlocks[colIdx] : [];
  }

  private tableBodyCellBlocks(block: RichBlockNode, rowIdx: number, colIdx: number): RichBlockNode[] {
    if (rowIdx >= block.tableRowsBlocks.length) {
      return [];
    }
    const row: Array<RichBlockNode[]> = block.tableRowsBlocks[rowIdx];
    return colIdx < row.length ? row[colIdx] : [];
  }

  private visibleTableRowsRich(block: RichBlockNode, key: string): Array<Array<RichInlineSpan[]>> {
    if (block.tableRowsRich.length <= PostRichContent.INITIAL_TABLE_ROW_CAP || this.expandedTableKeys.includes(key)) {
      return block.tableRowsRich;
    }
    return block.tableRowsRich.slice(0, PostRichContent.INITIAL_TABLE_ROW_CAP);
  }

  private visibleTableRowsPlain(block: RichBlockNode, key: string): string[][] {
    if (block.tableRows.length <= PostRichContent.INITIAL_TABLE_ROW_CAP || this.expandedTableKeys.includes(key)) {
      return block.tableRows;
    }
    return block.tableRows.slice(0, PostRichContent.INITIAL_TABLE_ROW_CAP);
  }

  private totalTableRowCount(block: RichBlockNode): number {
    return block.tableRowsRich.length > 0 ? block.tableRowsRich.length : block.tableRows.length;
  }

  @Builder
  private renderTableBlock(block: RichBlockNode, key: string, allImgs: RichImageItem[]) {
    Column({ space: 6 }) {
      Scroll() {
        Column() {
          if (block.tableHeaderRich.length > 0) {
            Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
              ForEach(block.tableHeaderRich, (thSpans: RichInlineSpan[], ti: number) => {
                Column({ space: 4 }) {
                  if (this.tableHeaderCellBlocks(block, ti).length > 0) {
                    ForEach(this.tableHeaderCellBlocks(block, ti), (nested: RichBlockNode, nbi: number) => {
                      this.renderLeafBlock(nested, key + '_thb_' + ti.toString() + '_' + nbi.toString(), allImgs, this.palette.inkPrimary, true)
                    }, (_nb: RichBlockNode, nbi: number) => key + '_thb_' + ti.toString() + '_' + nbi.toString())
                  } else {
                    this.renderRichInlineContent(thSpans, 12.5 * this.fontScale, 19 * this.fontScale, this.palette.inkPrimary, allImgs, key + '_thr_' + ti.toString(), true, false, true)
                  }
                }
                .width(160)
                .padding(8)
                .alignItems(HorizontalAlign.Start)
                .border({ width: { left: ti > 0 ? 0.5 : 0 }, color: this.palette.hairline })
              }, (_th: RichInlineSpan[], ti: number) => key + '_thr_' + ti.toString())
            }
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
          } else if (block.tableHeaders.length > 0) {
            Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
              ForEach(block.tableHeaders, (th: string, ti: number) => {
                Column() {
                  Text(th)
                    .fontSize(12.5 * this.fontScale)
                    .fontWeight(600)
                    .fontColor(this.palette.inkPrimary)
                }
                .width(160)
                .padding(8)
                .alignItems(HorizontalAlign.Start)
                .border({ width: { left: ti > 0 ? 0.5 : 0 }, color: this.palette.hairline })
              }, (_th: string, ti: number) => key + '_th_' + ti.toString())
            }
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
          }

          if (block.tableRowsRich.length > 0) {
            ForEach(this.visibleTableRowsRich(block, key), (tr: Array<RichInlineSpan[]>, ri: number) => {
              Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
                ForEach(tr, (tdSpans: RichInlineSpan[], ci: number) => {
                  Column({ space: 4 }) {
                    if (this.tableBodyCellBlocks(block, ri, ci).length > 0) {
                      ForEach(this.tableBodyCellBlocks(block, ri, ci), (nested: RichBlockNode, nbi: number) => {
                        this.renderLeafBlock(nested, key + '_tdb_' + ri.toString() + '_' + ci.toString() + '_' + nbi.toString(), allImgs, this.palette.inkBody, true)
                      }, (_nb: RichBlockNode, nbi: number) => key + '_tdb_' + ri.toString() + '_' + ci.toString() + '_' + nbi.toString())
                    } else {
                      this.renderRichInlineContent(tdSpans, 12.5 * this.fontScale, 19 * this.fontScale, this.palette.inkBody, allImgs, key + '_tdr_' + ri.toString() + '_' + ci.toString(), false, false, true)
                    }
                  }
                  .width(160)
                  .padding(8)
                  .alignItems(HorizontalAlign.Start)
                  .border({ width: { left: ci > 0 ? 0.5 : 0 }, color: this.palette.hairline })
                }, (_td: RichInlineSpan[], ci: number) => key + '_tdr_' + ri.toString() + '_' + ci.toString())
              }
              .backgroundColor(this.palette.cardSurface)
              .border({ width: { bottom: ri < this.visibleTableRowsRich(block, key).length - 1 ? 0.5 : 0 }, color: this.palette.hairline })
            }, (_tr: Array<RichInlineSpan[]>, ri: number) => key + '_trr_' + ri.toString())
          } else {
            ForEach(this.visibleTableRowsPlain(block, key), (tr: string[], ri: number) => {
              Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Stretch }) {
                ForEach(tr, (td: string, ci: number) => {
                  Column() {
                    Text(td)
                      .fontSize(12.5 * this.fontScale)
                      .fontColor(this.palette.inkBody)
                  }
                  .width(160)
                  .padding(8)
                  .alignItems(HorizontalAlign.Start)
                  .border({ width: { left: ci > 0 ? 0.5 : 0 }, color: this.palette.hairline })
                }, (_td: string, ci: number) => key + '_td_' + ri.toString() + '_' + ci.toString())
              }
              .backgroundColor(this.palette.cardSurface)
              .border({ width: { bottom: ri < this.visibleTableRowsPlain(block, key).length - 1 ? 0.5 : 0 }, color: this.palette.hairline })
            }, (_tr: string[], ri: number) => key + '_tr_' + ri.toString())
          }
        }
        .border({ width: 0.5, color: this.palette.hairline })
        .borderRadius(8)
        .clip(true)
      }
      .scrollable(ScrollDirection.Horizontal)
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')

      if (this.totalTableRowCount(block) > PostRichContent.INITIAL_TABLE_ROW_CAP) {
        Text(
          this.expandedTableKeys.includes(key)
            ? '收起表格'
            : ('展开全部 ' + this.totalTableRowCount(block).toString() + ' 行表格')
        )
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.activeChipText)
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .borderRadius(999)
          .backgroundColor(this.palette.activeChipBg)
          .onClick(() => {
            this.toggleTableExpanded(key);
          })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderOneboxBlock(block: RichBlockNode) {
    if (this.specialSpecForOnebox(block) !== null) {
      ForumSpecialEmbedCard({
        spec: this.specialSpecForOnebox(block) as ForumSpecialEmbedSpec,
        url: block.oneboxUrl,
        palette: this.palette,
        onOpenLink: (u: string) => {
          this.handleLinkTap(u);
        }
      })
    } else {
      Column({ space: 8 }) {
        if (block.oneboxDomain.length > 0) {
          Text(block.oneboxDomain)
            .fontSize(11.5)
            .fontColor(this.palette.brandGold)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (block.oneboxImageUrl.length > 0) {
          OneboxCoverImage({
            imageUrl: block.oneboxImageUrl,
            palette: this.palette,
            enableAnimations: this.enableAnimations
          })
        }
        Text(block.oneboxTitle)
          .fontSize(14 * this.fontScale)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (block.oneboxDesc.length > 0) {
          Text(block.oneboxDesc)
            .fontSize(12.5 * this.fontScale)
            .lineHeight(18 * this.fontScale)
            .fontColor(this.palette.inkSecondary)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        this.handleLinkTap(block.oneboxUrl);
      })
    }
  }

  @Builder
  private renderLeafBlock(block: RichBlockNode, key: string, allImgs: RichImageItem[], bodyColor: string, inQuote: boolean = false) {
    if (block.kind === 'heading') {
      Column() {
        this.renderSpanText(
          block.spans.length > 0 ? block.spans : [new RichInlineSpan('bold', block.text)],
          (block.level === 1 ? 18 : (block.level === 2 ? 16.5 : 15.5)) * this.fontScale,
          25 * this.fontScale,
          this.palette.inkPrimary,
          allImgs,
          key + '_h',
          true,
          inQuote
        )
      }
      .width('100%')
      .padding({ top: 4 })
    } else if (block.kind === 'paragraph') {
      if (!inQuote && this.standaloneSpecialLink(block.spans) !== null) {
        ForumSpecialEmbedCard({
          spec: (this.standaloneSpecialLink(block.spans) as StandaloneSpecialLink).spec,
          url: (this.standaloneSpecialLink(block.spans) as StandaloneSpecialLink).url,
          palette: this.palette,
          onOpenLink: (u: string) => {
            this.handleLinkTap(u);
          }
        })
      } else {
        Column({ space: 0 }) {
          this.renderRichInlineContent(
            block.spans,
            (inQuote ? 14.5 : 16) * this.fontScale,
            (inQuote ? 22 : 25) * this.fontScale,
            bodyColor,
            allImgs,
            key + '_p',
            false,
            inQuote,
            false
          )
          if (this.hasDetectedBase64InSpans(block.spans)) {
            PostBase64DecodeBar({
              sourceText: this.extractPlainTextForBase64(block.spans),
              palette: this.palette,
              onOpenLink: (u: string) => {
                this.handleLinkTap(u);
              },
              onToast: (msg: string) => {
                this.onToast(msg);
              }
            })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    } else if (block.kind === 'list') {
      Column({ space: 4 }) {
        ForEach(block.listItems, (itemSpans: RichInlineSpan[], idx: number) => {
          Row({ space: 6 }) {
            Text(block.ordered ? (block.listStart + idx).toString() + '.' : '•')
              .fontSize(15.5 * this.fontScale)
              .fontColor(this.palette.inkSecondary)
              .lineHeight(24 * this.fontScale)
            Column() {
              this.renderRichInlineContent(itemSpans, 15.5 * this.fontScale, 24 * this.fontScale, bodyColor, allImgs, key + '_li_' + idx.toString(), false, inQuote, false)
            }
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (_it: RichInlineSpan[], idx: number) => key + '_li_' + idx.toString())
        if (this.hasDetectedBase64InList(block.listItems)) {
          PostBase64DecodeBar({
            sourceText: this.extractListPlainTextForBase64(block.listItems),
            palette: this.palette,
            onOpenLink: (u: string) => {
              this.handleLinkTap(u);
            },
            onToast: (msg: string) => {
              this.onToast(msg);
            }
          })
        }
      }
      .width('100%')
      .padding({ left: 4 })
    } else if (block.kind === 'code') {
      Column({ space: 0 }) {
        this.renderCodeBlock(key, block.lang, block.text)
        if (this.hasDetectedBase64InText(block.text)) {
          PostBase64DecodeBar({
            sourceText: block.text,
            palette: this.palette,
            onOpenLink: (u: string) => {
              this.handleLinkTap(u);
            },
            onToast: (msg: string) => {
              this.onToast(msg);
            }
          })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else if (block.kind === 'math') {
      this.renderMathBlock(key, block.text)
    } else if (block.kind === 'image_gallery' && block.images.length > 0) {
      this.renderGallery(block.images, allImgs)
    } else if (block.kind === 'media') {
      if (block.mediaKind === 'audio') {
        InlineAudioPlayerBar({
          label: block.mediaLabel,
          url: block.mediaUrl,
          palette: this.palette,
          onOpenExternal: (u: string) => {
            this.handleLinkTap(u);
          }
        })
      } else if (block.mediaKind === 'iframe') {
        if (this.specialSpecForIframe(block) !== null) {
          ForumSpecialEmbedCard({
            spec: this.specialSpecForIframe(block) as ForumSpecialEmbedSpec,
            url: block.mediaUrl,
            palette: this.palette,
            onOpenLink: (u: string) => {
              this.handleLinkTap(u);
            }
          })
        } else {
          GenericIframeEmbedCard({
            label: block.mediaLabel,
            url: block.mediaUrl,
            palette: this.palette,
            onOpenLink: (u: string) => {
              this.handleLinkTap(u);
            }
          })
        }
      } else {
        InlineVideoPlayerCard({
          label: block.mediaLabel,
          url: block.mediaUrl,
          posterUrl: block.mediaPosterUrl,
          mediaKind: block.mediaKind,
          mimeType: block.mediaMimeType,
          palette: this.palette,
          onOpenExternal: (u: string) => {
            this.handleLinkTap(u);
          },
          onToast: (msg: string) => {
            this.onToast(msg);
          }
        })
      }
    } else if (block.kind === 'table') {
      this.renderTableBlock(block, key, allImgs)
    } else if (block.kind === 'onebox') {
      this.renderOneboxBlock(block)
    } else if (block.kind === 'poll') {
      if (this.findPoll(block.pollName) !== null) {
        PollCardView({
          postId: this.postId,
          poll: this.findPoll(block.pollName) as PollModel,
          pollTitle: block.pollTitle,
          pollMin: block.pollMin,
          pollMax: block.pollMax,
          pollClosed: block.pollClosed,
          isLoggedIn: this.isLoggedIn,
          palette: this.palette,
          fontScale: this.fontScale,
          enableAnimations: this.enableAnimations,
          onRequireLogin: () => {
            this.onRequireLogin();
          },
          onInspectUser: (username: string) => {
            this.onInspectUser(username);
          },
          onChallengeRequired: () => {
            this.onChallengeRequired();
          },
          onPollUpdated: (updatedPoll: PollModel) => {
            this.onPollUpdated(updatedPoll);
          },
          onToast: (msg: string) => {
            this.onToast(msg);
          }
        })
      } else if (block.pollFallbackOptions.length > 0) {
        Column({ space: 6 }) {
          Text(block.pollTitle.length > 0 ? block.pollTitle : (block.pollMultiple ? '多选投票' : '投票'))
            .fontSize(14 * this.fontScale)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
          ForEach(block.pollFallbackOptions, (optText: string, oi: number) => {
            Row({ space: 8 }) {
              Column()
                .width(14)
                .height(14)
                .borderRadius(block.pollMultiple ? 3 : 7)
                .border({ width: 1, color: this.palette.inkTertiary })
              Text(optText)
                .fontSize(13.5 * this.fontScale)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 4, bottom: 4 })
          }, (optText: string, oi: number) => key + '_pfb_' + oi.toString() + '_' + optText)
        }
        .width('100%')
        .padding(12)
        .borderRadius(10)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .alignItems(HorizontalAlign.Start)
      }
    } else if (block.kind === 'divider') {
      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ top: 4, bottom: 4 })
    }
  }

  @Builder
  private renderNestedBlockList(blocks: RichBlockNode[], keyPrefix: string, allImgs: RichImageItem[], bodyColor: string, inQuote: boolean) {
    ForEach(groupBlocksForContinuousSelection(blocks, inQuote), (run: RichSelectableRun) => {
      if (run.isMergedText) {
        this.renderSpanText(
          run.mergedSpans,
          (inQuote ? 14.5 : 16) * this.fontScale,
          (inQuote ? 22 : 25) * this.fontScale,
          bodyColor,
          allImgs,
          keyPrefix + '_mrun_' + run.firstBlockIndex.toString(),
          false,
          inQuote
        )
      } else if (run.singleBlock !== null) {
        this.renderNestedBlock(run.singleBlock, keyPrefix + '_' + run.firstBlockIndex.toString(), allImgs, bodyColor, inQuote)
      }
    }, (run: RichSelectableRun) => keyPrefix + '_run_' + run.firstBlockIndex.toString() + '_' + run.blockCount.toString())
  }

  @Builder
  private renderNestedBlock(block: RichBlockNode, key: string, allImgs: RichImageItem[], bodyColor: string, inQuote: boolean = false) {
    if (block.kind === 'quote') {
      Column({ space: 6 }) {
        if (block.quoteUser.length > 0 || block.quoteTitle.length > 0 || block.quotePostNumber > 0) {
          Row({ space: 6 }) {
            if (block.quoteAvatar.length > 0) {
              EchImage({
                url: block.quoteAvatar,
                imgWidth: 16,
                imgHeight: 16,
                radiusVp: 8,
                fit: ImageFit.Cover,
                placeholderBg: this.palette.cardSurface
              })
            }
            Text(this.quoteTitleDisplay(block))
              .fontSize(12 * this.fontScale)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (block.quotePostNumber > 0) {
              Text('#' + block.quotePostNumber.toString() + ' 楼 ›')
                .fontSize(11)
                .fontColor(this.palette.brandGold)
                .onClick(() => {
                  this.onOpenTopicFloor(block.quoteTopicId, block.quotePostNumber);
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        this.renderNestedBlockList(block.innerBlocks, key + '_nq', allImgs, this.palette.inkSecondary, true)
      }
      .width('100%')
      .padding({ left: 10, right: 8, top: 7, bottom: 7 })
      .borderRadius({ topRight: 8, bottomRight: 8, topLeft: 2, bottomLeft: 2 })
      .border({ width: { left: 2.5 }, color: withHexAlpha(this.palette.brandGold, '99') })
      .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'B3'))
    } else if (block.kind === 'details') {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          LinDoIcon({
            name: this.expandedDetailsKeys.includes(key) ? 'ChevronDown' : 'ChevronRight',
            sizeVp: 14,
            color: this.isSpoilerDetails(block.summaryTitle) ? this.palette.brandGold : this.palette.inkSecondary
          })
          Text(
            this.isSpoilerDetails(block.summaryTitle)
              ? (this.expandedDetailsKeys.includes(key) ? '收起隐藏内容' : '显示隐藏内容')
              : (block.summaryTitle.length > 0 ? block.summaryTitle : '展开内容')
          )
            .fontSize(13 * this.fontScale)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isSpoilerDetails(block.summaryTitle) ? this.palette.brandGold : this.palette.inkPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .onClick(() => {
          this.toggleDetails(key, block.innerBlocks);
        })

        if (this.expandedDetailsKeys.includes(key)) {
          this.renderNestedBlockList(block.innerBlocks, key + '_nd', allImgs, bodyColor, inQuote)
        }
      }
      .width('100%')
      .padding(8)
      .borderRadius(8)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.5, color: this.palette.hairline })
    } else if (block.kind === 'spoiler_block') {
      Column({ space: 6 }) {
        Text(this.revealedSpoilerBlockKeys.includes(key) ? '收起隐藏内容' : '显示隐藏内容')
          .fontSize(12.5 * this.fontScale)
          .fontWeight(600)
          .fontColor(this.palette.brandGold)
          .onClick(() => {
            this.toggleSpoilerBlock(key, block.innerBlocks);
          })
        if (this.revealedSpoilerBlockKeys.includes(key)) {
          this.renderNestedBlockList(block.innerBlocks, key + '_ns', allImgs, bodyColor, inQuote)
        }
      }
      .width('100%')
      .padding(9)
      .borderRadius(8)
      .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '14' : '0F'))
      .border({ width: 0.5, color: withHexAlpha(this.palette.brandGold, '4D') })
      .alignItems(HorizontalAlign.Start)
    } else if (block.kind === 'callout') {
      Column({ space: 6 }) {
        if (block.calloutTitle.length > 0) {
          Text(block.calloutTitle)
            .fontSize(12.5 * this.fontScale)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.calloutAccentColor(block.calloutKind))
        }
        this.renderNestedBlockList(block.innerBlocks, key + '_nc', allImgs, bodyColor, inQuote)
      }
      .width('100%')
      .padding({ left: 10, right: 8, top: 8, bottom: 8 })
      .borderRadius(8)
      .border({ width: { left: 2.5 }, color: this.calloutAccentColor(block.calloutKind) })
      .backgroundColor(withHexAlpha(this.calloutAccentColor(block.calloutKind), this.palette.isDark ? '18' : '10'))
    } else {
      this.renderLeafBlock(block, key, allImgs, bodyColor, inQuote)
    }
  }

  private computeRichBlocks(): RichBlockNode[] {
    const rawSource: string = this.cookedHtml.length > 0 ? this.cookedHtml : this.markdownRaw;
    const cacheKey: string = this.emojiCatalogVersion.toString() + '|' +
      this.postId.toString() + '|' +
      this.cookedHtml.length.toString() + '|' +
      this.markdownRaw.length.toString() + '|' +
      this.fastContentHash(rawSource).toString(36);
    if (cacheKey === this.memoSourceKey && (this.memoBlocks.length > 0 || (this.cookedHtml.length === 0 && this.markdownRaw.length === 0))) {
      return this.memoBlocks;
    }
    const cached: CachedParsedRichEntry | undefined = ParsedRichContentCache.get(cacheKey);
    if (cached !== undefined) {
      this.memoSourceKey = cacheKey;
      this.memoBlocks = cached.blocks;
      this.memoTopLevelRuns = cached.topLevelRuns;
      this.memoGalleryImages = cached.galleryImages;
      this.memoFootnotes = cached.footnotes;
      return cached.blocks;
    }
    let parsed: RichBlockNode[] = [];
    try {
      if (this.cookedHtml.trim().length > 0) {
        parsed = parseDiscourseCooked(this.cookedHtml);
      } else if (this.markdownRaw.trim().length > 0) {
        parsed = parseMarkdownToRichBlocks(this.markdownRaw);
      }
    } catch (err) {
      DiagnosticLogger.warn('UI', 'PostRichContent', 'Rich parse fallback: ' + String(err));
      const fallbackText: string = stripHtmlToPlainText(this.cookedHtml.length > 0 ? this.cookedHtml : this.markdownRaw, true);
      if (fallbackText.length > 0) {
        const fbNode: RichBlockNode = new RichBlockNode();
        fbNode.kind = 'paragraph';
        fbNode.spans = [new RichInlineSpan('text', fallbackText)];
        parsed = [fbNode];
      }
    }
    const topRuns: RichSelectableRun[] = groupBlocksForContinuousSelection(parsed, false);
    const gallery: RichImageItem[] = extractAllGalleryImages(parsed);
    const footnotes: Map<string, FootnoteDefinition> = this.cookedHtml.trim().length > 0
      ? extractFootnotesFromHtml(this.cookedHtml)
      : new Map<string, FootnoteDefinition>();
    this.memoSourceKey = cacheKey;
    this.memoBlocks = parsed;
    this.memoTopLevelRuns = topRuns;
    this.memoGalleryImages = gallery;
    this.memoFootnotes = footnotes;
    if (rawSource.length > 0) {
      ParsedRichContentCache.put(cacheKey, new CachedParsedRichEntry(parsed, topRuns, gallery, footnotes));
    }
    return parsed;
  }

  private computeTopLevelRuns(): RichSelectableRun[] {
    this.computeRichBlocks();
    return this.memoTopLevelRuns;
  }

  private computeAllGalleryImages(): RichImageItem[] {
    this.computeRichBlocks();
    return this.memoGalleryImages;
  }

  private memoDigestRaw: string = '';
  private memoDigestHash: number = 0;

  private fastContentHash(raw: string): number {
    if (raw === this.memoDigestRaw) {
      return this.memoDigestHash;
    }
    let h: number = 5381;
    for (let i = 0; i < raw.length; i++) {
      h = (((h << 5) + h) ^ raw.charCodeAt(i)) | 0;
    }
    this.memoDigestRaw = raw;
    this.memoDigestHash = h >>> 0;
    return this.memoDigestHash;
  }

  private expandTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -4 }))
      .animation({ duration: 160, curve: Curve.EaseOut });
  }

  private contentKeyDigest(): string {
    const raw: string = this.cookedHtml.length > 0 ? this.cookedHtml : this.markdownRaw;
    return this.postId.toString() + '_' + this.emojiCatalogVersion.toString() + '_' +
      this.cookedHtml.length.toString() + '_' +
      this.markdownRaw.length.toString() + '_' + this.fastContentHash(raw).toString(36) + '_' +
      (this.palette.isDark ? 'd' : 'l') + '_' + this.palette.brandGold + '_' +
      this.fontScale.toFixed(2);
  }

  @Builder
  private renderTopLevelSingleBlock(block: RichBlockNode, idx: number) {
    if (block.kind === 'quote') {
      Column({ space: 6 }) {
        if (block.quoteUser.length > 0 || block.quoteTitle.length > 0 || block.quotePostNumber > 0) {
          Row({ space: 6 }) {
            if (block.quoteAvatar.length > 0) {
              EchImage({
                url: block.quoteAvatar,
                imgWidth: 18,
                imgHeight: 18,
                radiusVp: 9,
                fit: ImageFit.Cover,
                placeholderBg: this.palette.cardSurface
              })
            }
            Text(this.quoteTitleDisplay(block))
              .fontSize(12.5 * this.fontScale)
              .fontWeight(600)
              .fontColor(block.quoteTitleUrl.length > 0 ? this.palette.accent : this.palette.inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .onClick(() => {
                if (block.quoteTitleUrl.length > 0) {
                  this.handleLinkTap(block.quoteTitleUrl);
                } else if (block.quoteUser.length > 0) {
                  this.onInspectUser(block.quoteUser);
                }
              })
            if (!block.quoteIsFull && block.quoteTopicId > 0 && block.quotePostNumber > 0) {
              Row({ space: 2 }) {
                LinDoIcon({
                  name: this.expandedQuoteBlocks.has('q_' + idx.toString()) ? 'ChevronUp' : 'ChevronDown',
                  sizeVp: 13,
                  color: this.palette.accent
                })
                Text(
                  this.loadingQuoteKeys.includes('q_' + idx.toString())
                    ? '加载中…'
                    : (this.expandedQuoteBlocks.has('q_' + idx.toString()) ? '收起引用' : '展开完整引用')
                )
                  .fontSize(11.5)
                  .fontColor(this.palette.accent)
              }
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.toggleFullQuote('q_' + idx.toString(), block.quoteTopicId, block.quotePostNumber);
              })
            }
            if (block.quotePostNumber > 0) {
              Text('#' + block.quotePostNumber.toString() + ' 楼 ›')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.brandGold)
                .onClick(() => {
                  this.onOpenTopicFloor(block.quoteTopicId, block.quotePostNumber);
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        if (this.expandedQuoteBlocks.has('q_' + idx.toString())) {
          Column({ space: 6 }) {
            this.renderNestedBlockList(
              this.expandedQuoteBlocks.get('q_' + idx.toString()) ?? [],
              'qe_' + idx.toString(),
              this.quoteGalleryImages('q_' + idx.toString()),
              this.palette.inkSecondary,
              true
            )
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .transition(this.expandTransition())
        } else {
          this.renderNestedBlockList(
            block.innerBlocks,
            'qi_' + idx.toString(),
            this.computeAllGalleryImages(),
            this.palette.inkSecondary,
            true
          )
        }
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 8, bottom: 8 })
      .borderRadius({ topRight: 8, bottomRight: 8, topLeft: 2, bottomLeft: 2 })
      .border({ width: { left: 2.5 }, color: withHexAlpha(this.palette.brandGold, '9E') })
      .backgroundColor(this.palette.subtleSurface)
    } else if (block.kind === 'callout') {
      Column({ space: 6 }) {
        if (block.calloutTitle.length > 0 || block.calloutCollapsible) {
          Row({ space: 6 }) {
            if (block.calloutCollapsible) {
              LinDoIcon({
                name: this.isCalloutExpanded(block, 'c_' + idx.toString()) ? 'ChevronDown' : 'ChevronRight',
                sizeVp: 14,
                color: this.calloutAccentColor(block.calloutKind)
              })
            }
            Text(block.calloutTitle.length > 0 ? block.calloutTitle : block.calloutKind)
              .fontSize(13 * this.fontScale)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.calloutAccentColor(block.calloutKind))
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            if (block.calloutCollapsible) {
              this.toggleCallout('c_' + idx.toString());
            }
          })
        }

        if (this.isCalloutExpanded(block, 'c_' + idx.toString())) {
          Column({ space: 6 }) {
            this.renderNestedBlockList(
              block.innerBlocks,
              'ci_' + idx.toString(),
              this.computeAllGalleryImages(),
              this.palette.inkBody,
              false
            )
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .transition(block.calloutCollapsible ? this.expandTransition() : TransitionEffect.IDENTITY.animation({ duration: 0 }))
        }
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 9, bottom: 9 })
      .borderRadius(10)
      .border({
        width: { left: 3, top: 0.5, right: 0.5, bottom: 0.5 },
        color: {
          left: this.calloutAccentColor(block.calloutKind),
          top: withHexAlpha(this.calloutAccentColor(block.calloutKind), '55'),
          right: withHexAlpha(this.calloutAccentColor(block.calloutKind), '55'),
          bottom: withHexAlpha(this.calloutAccentColor(block.calloutKind), '55')
        }
      })
      .backgroundColor(withHexAlpha(this.calloutAccentColor(block.calloutKind), this.palette.isDark ? '18' : '10'))
    } else if (block.kind === 'details') {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          LinDoIcon({
            name: this.expandedDetailsKeys.includes('d_' + idx.toString()) ? 'ChevronDown' : 'ChevronRight',
            sizeVp: 14,
            color: this.isSpoilerDetails(block.summaryTitle) ? this.palette.brandGold : this.palette.inkSecondary
          })
          Text(
            this.isSpoilerDetails(block.summaryTitle)
              ? (this.expandedDetailsKeys.includes('d_' + idx.toString()) ? '收起隐藏内容' : '显示隐藏内容')
              : (block.summaryTitle.length > 0 ? block.summaryTitle : '展开内容')
          )
            .fontSize(13.5 * this.fontScale)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isSpoilerDetails(block.summaryTitle) ? this.palette.brandGold : this.palette.inkPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .onClick(() => {
          this.toggleDetails('d_' + idx.toString(), block.innerBlocks);
        })

        if (this.expandedDetailsKeys.includes('d_' + idx.toString())) {
          Column({ space: 6 }) {
            this.renderNestedBlockList(
              block.innerBlocks,
              'di_' + idx.toString(),
              this.computeAllGalleryImages(),
              this.palette.inkBody,
              false
            )
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .transition(this.expandTransition())
        }
      }
      .width('100%')
      .padding(10)
      .borderRadius(8)
      .backgroundColor(this.palette.subtleSurface)
      .border({ width: 0.5, color: this.palette.hairline })
    } else if (block.kind === 'spoiler_block') {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          LinDoIcon({
            name: this.revealedSpoilerBlockKeys.includes('sb_' + idx.toString()) ? 'ChevronDown' : 'ChevronRight',
            sizeVp: 14,
            color: this.palette.brandGold
          })
          Text(this.revealedSpoilerBlockKeys.includes('sb_' + idx.toString()) ? '收起隐藏内容' : '显示隐藏内容')
            .fontSize(13 * this.fontScale)
            .fontWeight(600)
            .fontColor(this.palette.brandGold)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.toggleSpoilerBlock('sb_' + idx.toString(), block.innerBlocks);
        })

        if (this.revealedSpoilerBlockKeys.includes('sb_' + idx.toString())) {
          Column({ space: 6 }) {
            this.renderNestedBlockList(
              block.innerBlocks,
              'sbi_' + idx.toString(),
              this.computeAllGalleryImages(),
              this.palette.inkBody,
              false
            )
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .transition(this.expandTransition())
        }
      }
      .width('100%')
      .padding(10)
      .borderRadius(10)
      .backgroundColor(withHexAlpha(this.palette.brandGold, this.palette.isDark ? '14' : '0F'))
      .border({ width: 0.6, color: withHexAlpha(this.palette.brandGold, '4D') })
    } else if (block.kind === 'poll') {
      if (this.findPoll(block.pollName) !== null) {
        PollCardView({
          postId: this.postId,
          poll: this.findPoll(block.pollName) as PollModel,
          pollTitle: block.pollTitle,
          pollMin: block.pollMin,
          pollMax: block.pollMax,
          pollClosed: block.pollClosed,
          isLoggedIn: this.isLoggedIn,
          palette: this.palette,
          fontScale: this.fontScale,
          enableAnimations: this.enableAnimations,
          onRequireLogin: () => {
            this.onRequireLogin();
          },
          onInspectUser: (username: string) => {
            this.onInspectUser(username);
          },
          onChallengeRequired: () => {
            this.onChallengeRequired();
          },
          onPollUpdated: (updatedPoll: PollModel) => {
            this.onPollUpdated(updatedPoll);
          },
          onToast: (msg: string) => {
            this.onToast(msg);
          }
        })
      } else if (block.pollFallbackOptions.length > 0) {
        Column({ space: 6 }) {
          Text(block.pollTitle.length > 0 ? block.pollTitle : (block.pollMultiple ? '多选投票' : '投票'))
            .fontSize(14 * this.fontScale)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
          ForEach(block.pollFallbackOptions, (optText: string, oi: number) => {
            Row({ space: 8 }) {
              Column()
                .width(14)
                .height(14)
                .borderRadius(block.pollMultiple ? 3 : 7)
                .border({ width: 1, color: this.palette.inkTertiary })
              Text(optText)
                .fontSize(13.5 * this.fontScale)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 4, bottom: 4 })
          }, (optText: string, oi: number) => 'pfb_' + idx.toString() + '_' + oi.toString() + '_' + optText)
        }
        .width('100%')
        .padding(12)
        .borderRadius(10)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .alignItems(HorizontalAlign.Start)
      }
    } else {
      this.renderLeafBlock(block, 'blk_' + idx.toString(), this.computeAllGalleryImages(), this.palette.inkBody, false)
    }
  }

  @Builder
  private renderRichRoot() {
    Column({ space: 9 }) {
      ForEach(this.computeTopLevelRuns(), (run: RichSelectableRun) => {
        if (run.isMergedText) {
          this.renderSpanText(
            run.mergedSpans,
            16 * this.fontScale,
            25 * this.fontScale,
            this.palette.inkBody,
            this.computeAllGalleryImages(),
            'mblk_' + run.firstBlockIndex.toString(),
            false,
            false
          )
        } else if (run.singleBlock !== null) {
          this.renderTopLevelSingleBlock(run.singleBlock, run.firstBlockIndex)
        }
      }, (run: RichSelectableRun) =>
        this.contentKeyDigest() + '_' +
        (run.isMergedText ? 'merged_' : ((run.singleBlock !== null ? run.singleBlock.kind : 'nil') + '_')) +
        run.firstBlockIndex.toString() + '_' + run.blockCount.toString())
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private hasActiveRichDialog(): boolean {
    return this.mermaidPreviewCode.length > 0 ||
      this.academicPreviewCode.length > 0 ||
      this.activeFootnote !== null;
  }

  private clearRichDialogs(): void {
    this.mermaidPreviewCode = '';
    this.academicPreviewCode = '';
    this.activeFootnote = null;
  }

  @Builder
  private richDialogOverlayBuilder() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.mermaidPreviewCode.length > 0) {
        MermaidPreviewDialog({
          title: this.mermaidPreviewTitle,
          sourceCode: this.mermaidPreviewCode,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onCopy: (_code: string) => {
            this.onToast('已复制图表源码');
          },
          onDismiss: () => {
            this.mermaidPreviewCode = '';
          }
        })
      } else if (this.academicPreviewCode.length > 0) {
        AcademicPreviewDialog({
          title: this.academicPreviewTitle,
          latexCode: this.academicPreviewCode,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          onCopy: (_code: string) => {
            this.onToast('已复制公式源码');
          },
          onDismiss: () => {
            this.academicPreviewCode = '';
          }
        })
      } else if (this.activeFootnote !== null) {
        FootnotePopoverDialog({
          footnote: this.activeFootnote,
          palette: this.palette,
          enableAnimations: this.enableAnimations,
          onDismiss: () => {
            this.activeFootnote = null;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  handleEmojiVisibilityChanged(visible: boolean): void {
    if (!visible && this.loadingEmojiUrls.size > 0) {
      this.resumeEmojis = true;
      this.cancelEmojiRequests();
    } else if (visible && this.resumeEmojis && !this.disposed) {
      this.prefetchEmojisFromCurrentBlocks();
      this.expandedQuoteBlocks.forEach((blocks: RichBlockNode[]) => this.scanBlockListForEmojis(blocks));
    }
  }

  build() {
    Column() {
      this.renderRichRoot()
    }
    .width('100%')
    .onVisibleAreaChange([0], (visible: boolean) => {
      this.handleEmojiVisibilityChanged(visible);
    })
    .bindContentCover(this.hasActiveRichDialog(), this.richDialogOverlayBuilder(), {
      modalTransition: ModalTransition.NONE,
      backgroundColor: Color.Transparent,
      onDisappear: () => {
        this.clearRichDialogs();
      }
    })
  }
}
