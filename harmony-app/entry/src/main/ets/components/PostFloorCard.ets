// @contract
// Owned state:    none (presentational post floor card)
// Inputs/Events:  PostItem props
// Forbidden:      using @Prop for mutable shared state
// Log tag:        [harmony.post_floor]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { image } from '@kit.ImageKit';
import { immersiveMaterial, useImmersiveGlass } from '../core/theme/ImmersiveGlass';
import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { inputMethod } from '@kit.IMEKit';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  BoostInputStats,
  formatRelativeTime,
  GrantedBadgeItem,
  PollModel,
  PostBoostChip,
  PostItem,
  PostReactionChip,
  stripHtmlToPlainText
} from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { LindoDiscourseClient } from '../core/network/LindoDiscourseClient';
import { EchImageCache, ImageLoadOutcome, ImageRequest } from '../core/network/EchImageCache';
import { RichImageItem } from '../core/render/DiscourseRichParser';
import { buildDiscourseQuote, buildDiscourseQuoteFromSelection, postPreviewText } from '../core/render/PostPreviewText';
import {
  APP_STORAGE_EMOJI_CATALOG_VERSION,
  LinuxDoEmojiCatalog,
  LinuxDoEmojiGroup,
  LinuxDoEmojiItem
} from '../core/site/LinuxDoEmojiCatalog';
import { LinuxDoInternalRoute } from '../core/site/LinuxDoSiteRules';
import { DEFAULT_LIGHT_PALETTE, HIDE_AVATARS_ENABLED_KEY, isSquareAvatarUser, LinDoPalette, resolveAvatarUrl, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_READER_DWELL_TICK, HARMONY_LIST_FLING_SPEED_LIMIT, HARMONY_LIST_FRICTION, ReaderDwellReadTracker } from '../ui/layout/LayoutMetrics';
import { LinDoIcon } from './LinDoIcon';
import { PostGrantedBadgeIcon, SmartAvatar, UserTitleTag } from '../ui/components/SmartAvatarAndBadges';
import { LinDoWaveDots } from '../ui/LinDoMascot';
import { EchImage } from './EchImage';
import { TopicExportEngine } from '../core/export/TopicExportEngine';
import { extractInlineReplyImageUrls, formatExactPostTime } from '../ui/InlineReplyHelpers';
import { PostRichContent } from './PostRichContent';
import { PostSignatureView } from './PostSignatureView';
import { LinearParentPostExpanderSection } from '../ui/ReaderModeComponents';

/**
 * 统一表态图形：核心表态使用矢量图标（HeartFilled/Rocket/ThumbUp/Flame），
 * 站内自定义表情使用 EchImage，其他回退 Unicode 字符。
 */
@Component
struct PostReactionGlyph {
  @Prop reactionId: string = 'heart';
  @Prop sizeVp: number = 16;
  @Prop active: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) private emojiCatalogVersion: number = 0;

  private vectorIconName(): string {
    const k: string = this.reactionId.trim().toLowerCase();
    if (k === 'heart') {
      return 'HeartFilled';
    }
    if (k === 'rocket') {
      return 'Rocket';
    }
    if (k === '+1' || k === 'thumbsup') {
      return 'ThumbUp';
    }
    if (k === 'fire' || k === 'flame') {
      return 'Flame';
    }
    return '';
  }

  private vectorIconColor(): string {
    const k: string = this.reactionId.trim().toLowerCase();
    if (k === 'heart') {
      return '#E5484D';
    }
    if (k === 'rocket') {
      return '#F59E0B';
    }
    if (k === '+1' || k === 'thumbsup') {
      return '#3B82F6';
    }
    if (k === 'fire' || k === 'flame') {
      return '#F97316';
    }
    return this.active ? this.palette.activeChipText : this.palette.inkSecondary;
  }

  private unicodeGlyph(): string {
    return LinuxDoEmojiCatalog.shortcodeToUnicode(this.reactionId);
  }

  private customImageUrl(): string {
    const _v: number = this.emojiCatalogVersion;
    return _v >= 0 ? LinuxDoEmojiCatalog.resolveReactionImageUrl(this.reactionId) : '';
  }

  build() {
    if (this.vectorIconName().length > 0) {
      LinDoIcon({
        name: this.vectorIconName(),
        sizeVp: this.sizeVp,
        color: this.vectorIconColor()
      })
    } else if (this.customImageUrl().length > 0 && LinuxDoEmojiCatalog.isCustomImageEmoji(this.reactionId)) {
      EchImage({
        url: this.customImageUrl(),
        imgWidth: this.sizeVp + 1,
        imgHeight: this.sizeVp + 1,
        radiusVp: 2,
        fit: ImageFit.Contain,
        placeholderBg: '#00000000'
      })
    } else if (this.unicodeGlyph().length > 0) {
      Text(this.unicodeGlyph())
        .fontSize(this.sizeVp)
    } else if (this.customImageUrl().length > 0) {
      EchImage({
        url: this.customImageUrl(),
        imgWidth: this.sizeVp + 1,
        imgHeight: this.sizeVp + 1,
        radiusVp: 2,
        fit: ImageFit.Contain,
        placeholderBg: '#00000000'
      })
    } else {
      Text(':' + this.reactionId + ':')
        .fontSize(11)
        .fontColor(this.palette.inkSecondary)
    }
  }
}

class BoostTextToken {
  isImage: boolean;
  text: string;
  imageUrl: string;

  constructor(isImage: boolean, text: string, imageUrl: string = '') {
    this.isImage = isImage;
    this.text = text;
    this.imageUrl = imageUrl;
  }
}

function tokenizeBoostRaw(raw: string): BoostTextToken[] {
  const tokens: BoostTextToken[] = [];
  const re: RegExp = /:([a-zA-Z0-9_+-]{2,36}(?::t[2-6])?):/g;
  let cursor: number = 0;
  let m: RegExpExecArray | null = null;
  while ((m = re.exec(raw)) !== null) {
    if (m.index > cursor) {
      tokens.push(new BoostTextToken(false, raw.slice(cursor, m.index)));
    }
    const code: string = m[1] ?? '';
    const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(code);
    const customUrl: string = LinuxDoEmojiCatalog.isCustomImageEmoji(code)
      ? LinuxDoEmojiCatalog.resolveReactionImageUrl(code)
      : '';
    if (customUrl.length > 0) {
      tokens.push(new BoostTextToken(true, m[0], customUrl));
    } else if (uni.length > 0) {
      tokens.push(new BoostTextToken(false, uni));
    } else {
      const fallbackUrl: string = LinuxDoEmojiCatalog.resolveReactionImageUrl(code);
      if (fallbackUrl.length > 0) {
        tokens.push(new BoostTextToken(true, m[0], fallbackUrl));
      } else {
        tokens.push(new BoostTextToken(false, m[0]));
      }
    }
    cursor = m.index + m[0].length;
  }
  if (cursor < raw.length) {
    tokens.push(new BoostTextToken(false, raw.slice(cursor)));
  }
  return tokens;
}

class MemoizedBoostTokens {
  readonly tokens: BoostTextToken[];
  readonly hasImage: boolean;
  readonly plainText: string;

  constructor(tokens: BoostTextToken[], hasImage: boolean, plainText: string) {
    this.tokens = tokens;
    this.hasImage = hasImage;
    this.plainText = plainText;
  }
}

class BoostTokenMemoCache {
  private static readonly MAX_ENTRIES: number = 256;
  private static readonly cache: Map<string, MemoizedBoostTokens> = new Map<string, MemoizedBoostTokens>();

  static get(raw: string, catalogVersion: number): MemoizedBoostTokens {
    const trimmed: string = raw.trim();
    const key: string = catalogVersion.toString() + '|' + trimmed;
    const hit: MemoizedBoostTokens | undefined = BoostTokenMemoCache.cache.get(key);
    if (hit !== undefined) {
      return hit;
    }
    const tokens: BoostTextToken[] = tokenizeBoostRaw(trimmed);
    let hasImage: boolean = false;
    let plainText: string = '';
    for (let i = 0; i < tokens.length; i++) {
      if (tokens[i].isImage) {
        hasImage = true;
        break;
      }
      plainText += tokens[i].text;
    }
    const entry: MemoizedBoostTokens = new MemoizedBoostTokens(tokens, hasImage, hasImage ? '' : plainText);
    if (BoostTokenMemoCache.cache.size >= BoostTokenMemoCache.MAX_ENTRIES) {
      const oldest: string | undefined = BoostTokenMemoCache.cache.keys().next().value;
      if (oldest !== undefined) {
        BoostTokenMemoCache.cache.delete(oldest);
      }
    }
    BoostTokenMemoCache.cache.set(key, entry);
    return entry;
  }
}

@Component
struct BoostChipAvatar {
  @Prop @Watch('loadAvatar') avatarTemplate: string = '';
  @Prop @Watch('loadAvatar') username: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  @State private pixelOrUri: image.PixelMap | string = '';
  @State private decoded: boolean = false;
  private req: ImageRequest | undefined = undefined;
  private reqSeq: number = 0;

  aboutToAppear(): void {
    this.loadAvatar();
  }

  aboutToDisappear(): void {
    this.reqSeq += 1;
    this.req?.cancel();
    this.req = undefined;
  }

  private resolvedUrl(): string {
    const tpl: string = this.avatarTemplate.trim() || DiscourseClient.getCachedUserAvatar(this.username);
    return resolveAvatarUrl(tpl, 48);
  }

  private avatarRadius(): number {
    return isSquareAvatarUser(this.username) ? 2 : 8.25;
  }

  private initialChar(): string {
    const clean: string = this.username.trim();
    return clean.length > 0 ? clean.slice(0, 1).toUpperCase() : '?';
  }

  private loadAvatar(): void {
    const seq: number = ++this.reqSeq;
    this.req?.cancel();
    this.req = undefined;
    const url: string = this.resolvedUrl();
    if (url.length === 0) {
      this.pixelOrUri = '';
      this.decoded = false;
      return;
    }
    const hot = EchImageCache.peekAvatar(url);
    if (hot !== undefined && hot.uri.length > 0) {
      this.pixelOrUri = hot.pixels !== undefined ? hot.pixels : hot.uri;
      this.decoded = true;
      return;
    }
    this.decoded = false;
    this.pixelOrUri = '';
    const ticket = EchImageCache.request(url, true);
    this.req = ticket;
    ticket.result.then((outcome: ImageLoadOutcome) => {
      if (seq !== this.reqSeq || this.req !== ticket) {
        return;
      }
      this.req = undefined;
      if (outcome.uri.length > 0) {
        this.pixelOrUri = outcome.pixels !== undefined ? outcome.pixels : outcome.uri;
        this.decoded = true;
      }
    }).catch(() => {
      if (seq === this.reqSeq && this.req === ticket) {
        this.req = undefined;
      }
    });
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.decoded) {
        Text(this.initialChar())
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkSecondary)
          .maxLines(1)
      }
      if (this.pixelOrUri !== '') {
        Image(this.pixelOrUri)
          .width(16.5)
          .height(16.5)
          .borderRadius(this.avatarRadius())
          .objectFit(ImageFit.Cover)
      }
    }
    .width(16.5)
    .height(16.5)
    .borderRadius(this.avatarRadius())
    .backgroundColor(this.palette.isDark ? '#242A36' : '#E7ECF2')
    .clip(true)
  }
}

/**
 * 复用全站分组表情选择器（用于 Boost 短评表情选择）。
 */
@Component
struct PostSiteEmojiPicker {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop maxGridHeightVp: number = 180;
  onSelectEmoji: (emo: LinuxDoEmojiItem) => void = () => {};

  @State private query: string = '';
  @State private activeGroupIdx: number = 0;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) private emojiCatalogVersion: number = 0;

  private groups(): LinuxDoEmojiGroup[] {
    const _v: number = this.emojiCatalogVersion;
    return _v >= 0 ? LinuxDoEmojiCatalog.getPickerGroups() : [];
  }

  private displayItems(): LinuxDoEmojiItem[] {
    const q: string = this.query.trim();
    if (q.length > 0) {
      return LinuxDoEmojiCatalog.searchEmojis(q).slice(0, 48);
    }
    const allGroups: LinuxDoEmojiGroup[] = this.groups();
    if (allGroups.length === 0) {
      return [];
    }
    const safeIdx: number = Math.max(0, Math.min(allGroups.length - 1, this.activeGroupIdx));
    return allGroups[safeIdx].items.slice(0, 60);
  }

  build() {
    Column({ space: 8 }) {
      TextInput({ placeholder: '搜索全站表情关键词…', text: this.query })
        .fontSize(12.5)
        .fontColor(this.palette.inkPrimary)
        .placeholderColor(this.palette.inkTertiary)
        .backgroundColor(this.palette.cardSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .borderRadius(8)
        .height(34)
        .padding({ left: 10, right: 10 })
        .onChange((v: string) => {
          this.query = v;
        })

      if (this.query.trim().length === 0 && this.groups().length > 1) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.groups(), (grp: LinuxDoEmojiGroup, gi: number) => {
              Text(grp.labelZh)
                .fontSize(11.5)
                .fontWeight(this.activeGroupIdx === gi ? 600 : FontWeight.Normal)
                .fontColor(this.activeGroupIdx === gi ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .borderRadius(999)
                .backgroundColor(this.activeGroupIdx === gi ? this.palette.activeChipBg : this.palette.cardSurface)
                .onClick(() => {
                  this.activeGroupIdx = gi;
                })
            }, (grp: LinuxDoEmojiGroup, gi: number) => grp.id + '_' + gi.toString() + '_' + (this.activeGroupIdx === gi ? '1' : '0'))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .width('100%')
      }

      Scroll() {
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
          ForEach(this.displayItems(), (emo: LinuxDoEmojiItem) => {
            Stack({ alignContent: Alignment.Center }) {
              if (emo.unicode.length > 0 && !LinuxDoEmojiCatalog.isCustomImageEmoji(emo.shortcode)) {
                Text(emo.unicode).fontSize(19)
              } else {
                EchImage({
                  url: emo.resolvedImageUrl(),
                  imgWidth: 22,
                  imgHeight: 22,
                  radiusVp: 2,
                  fit: ImageFit.Contain,
                  placeholderBg: '#00000000'
                })
              }
            }
            .width(36)
            .height(36)
            .borderRadius(8)
            .onClick(() => {
              this.onSelectEmoji(emo);
            })
          }, (emo: LinuxDoEmojiItem) => 'spk_' + emo.shortcode + '_' + this.emojiCatalogVersion.toString())
        }
        .width('100%')
      }
      .constraintSize({ maxHeight: this.maxGridHeightVp })
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .width('100%')
    }
    .width('100%')
    .padding(10)
    .borderRadius(12)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.6, color: this.palette.hairline })
  }
}

/**
 * 1:1 复刻 Android `PostFloorViews.kt` 单楼层卡片：
 * - 支持 `postType === 3` 小动作时间线条、软删除与 `deletedAtIso` 已删除墓碑条；
 * - 头部 `42vp` 头像 + Bold 作者名 + 管理员/版主盾牌 + `authorBadges` 13vp + `"楼主"` + `"最佳解答"` + 可点 `✎ {version-1}` + 登录态未读金点；
 * - 智能回复父楼预览条（自动抑制重复同楼引用，懒加载父楼摘要与缩略图）；
 * - 富文本正文 + Boost 小火箭气泡（点击展开作者/@与删除确认、支持自定义表情与 `BoostInputStats` 16字/5表情校验）；
 * - 单行统一底栏（左侧表态胶囊 + `·` + `N 条回复`；右侧 `♡ / 🚀 / ⋯ / ↩`）+ 10 官方表态条 + 分组全站表情面板 + 合并本地与远端子回复抽屉。
 */
@Component
struct FloorUnreadDot {
  @Prop isLoggedIn: boolean = false;
  @Prop topicId: number = 0;
  @Prop postNumber: number = 0;
  @Prop postRead: boolean = false;
  @Prop @Watch('onReadInputsChanged') lastReadPostNumber: number = 0;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  @StorageProp(APP_STORAGE_READER_DWELL_TICK) @Watch('onReadInputsChanged') private dwellTick: number = 0;

  @State private wasUnread: boolean = false;
  private lastTrackedKey: string = '';

  private isUnreadNow(): boolean {
    if (this.dwellTick < 0) {
      return false;
    }
    return this.isLoggedIn &&
      !this.postRead &&
      this.postNumber > Math.max(0, this.lastReadPostNumber) &&
      !ReaderDwellReadTracker.isFloorRead(this.topicId, this.postNumber);
  }

  aboutToAppear(): void {
    this.syncKeyAndState();
  }

  private onReadInputsChanged(): void {
    this.syncKeyAndState();
  }

  private syncKeyAndState(): void {
    const key: string = this.topicId.toString() + '_' + this.postNumber.toString();
    if (key !== this.lastTrackedKey) {
      this.lastTrackedKey = key;
      this.wasUnread = this.isUnreadNow();
    } else if (this.isUnreadNow()) {
      this.wasUnread = true;
    }
  }

  build() {
    if (this.isUnreadNow() || this.wasUnread) {
      Row()
        .width(5.5)
        .height(5.5)
        .borderRadius(2.75)
        .backgroundColor(this.palette.brandGold)
        .opacity(this.isUnreadNow() ? 0.58 : 0.0)
        .animation({
          duration: this.enableAnimations ? 2600 : 0,
          delay: this.enableAnimations && !this.isUnreadNow() ? 250 : 0,
          curve: Curve.EaseOut
        })
    }
  }
}

@Component
export struct PostFloorCard {
  @Prop @Watch('onPostPropChanged') post: PostItem = new PostItem();
  @Prop topicId: number = 0;
  @Prop opUsername: string = '';
  @Prop lastReadPostNumber: number = 0;
  @Prop topicArchived: boolean = false;
  @Prop topicClosedForReply: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop highlighted: boolean = false;
  @Prop isLoggedIn: boolean = false;
  @Prop currentUserId: number = 0;
  @Prop currentUsername: string = '';
  @Prop searchKeyword: string = '';
  @Prop repliedPost: PostItem | null = null;
  @Prop localChildReplies: PostItem[] = [];
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop @Watch('onDisplayModeChanged') flatPostStreamLayout: boolean = false;
  @Prop @Watch('onExpandDefaultChanged') expandFloorRepliesByDefault: boolean = false;
  @Prop showPostSignatures: boolean = true;
  @Prop playAnimatedSignatures: boolean = true;
  @Prop immersiveReaderActive: boolean = false;
  @Prop bodyFontFamily: string = '';
  @Prop bodyFontDeltaFp: number = 0;
  @Prop paneWidthVp: number = 390;
  @Prop showExactPostTime: boolean = false;
  @Prop compactAdjacentReplyQuote: boolean = true;
  @Prop previousPostNumber: number = 0;
  @Prop @Watch('onExternalExpandChanged') externalChildRepliesExpanded: boolean = false;

  resolveStreamIds: () => number[] = () => [];
  onToggleChildRepliesExpanded: ((postId: number, expanded: boolean) => void) | null = null;
  onToggleLike: (post: PostItem, reactionId: string) => void = () => {};
  onToggleBookmark: (post: PostItem) => void = () => {};
  onOpenBookmarkReminder: (post: PostItem) => void = () => {};
  onToggleAcceptAnswer: (post: PostItem) => void = () => {};
  onBoostChanged: (postId: number, deletedBoostId: number) => void = () => {};
  onPollsUpdated: (postId: number, polls: PollModel[]) => void = () => {};
  onInspectRevisions: (post: PostItem) => void = () => {};
  onInspectReactionUsers: (post: PostItem) => void = () => {};
  onFlagPost: (post: PostItem) => void = () => {};
  onReplyFloor: (post: PostItem, quotedText: string) => void = () => {};
  onEditPost: (post: PostItem) => void = () => {};
  onDeletePost: (post: PostItem) => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onInspectBadge: (badge: GrantedBadgeItem) => void = () => {};
  onJumpToFloor: (postNumber: number, returnToFloor: number) => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onOpenInternalRoute: (route: LinuxDoInternalRoute) => void = () => {};
  onOpenExternalUrl: (url: string) => void = () => {};
  onOpenImages: (images: RichImageItem[], index: number) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private showReactionPicker: boolean = false;
  @State private showMoreActions: boolean = false;
  @State private showCopyContentMenu: boolean = false;
  @State private copiedContentFeedback: boolean = false;
  @State private openChildMoreMenuId: number = 0;
  @State private copiedFloorLink: boolean = false;
  @State private showBoostComposer: boolean = false;
  @State private showBoostEmojiBar: boolean = false;
  @State private boostText: string = '';
  @State private boostSubmitting: boolean = false;
  @State private expandedBoostId: number = 0;
  @State private confirmDeleteBoostId: number = 0;
  @State private childRepliesExpanded: boolean = false;
  @State private remoteChildReplies: PostItem[] = [];
  @State private childRepliesLoading: boolean = false;
  @State private childRepliesError: string = '';
  @State private childLikeOverrides: Map<number, boolean> = new Map<number, boolean>();
  @State private childLikeCountOverrides: Map<number, number> = new Map<number, number>();
  @State private childLikeTick: number = 0;
  @State private fetchedReplyParent: PostItem | null = null;
  @State private boostsExpandedAll: boolean = false;
  @StorageProp(HIDE_AVATARS_ENABLED_KEY) private hideAvatars: boolean = false;
  @State private likeBounceScale: number = 1.0;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) private emojiCatalogVersion: number = 0;
  private parentFetchRequestedFor: number = 0;
  private lastPostId: number = 0;
  private likeBounceTimerId: number = -1;
  private copyLinkTimerId: number = -1;
  private copyContentTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.lastPostId = this.post.id;
    this.maybeFetchReplyParent();
    this.applyDefaultExpandIfNeeded();
    if (this.externalChildRepliesExpanded && !this.childRepliesExpanded) {
      this.childRepliesExpanded = true;
      if (this.localChildReplies.length < this.post.replyCount && this.remoteChildReplies.length === 0 && !this.childRepliesLoading) {
        this.fetchRemoteChildReplies(true);
      }
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.likeBounceTimerId >= 0) {
      clearTimeout(this.likeBounceTimerId);
      this.likeBounceTimerId = -1;
    }
    if (this.copyLinkTimerId >= 0) {
      clearTimeout(this.copyLinkTimerId);
      this.copyLinkTimerId = -1;
    }
    if (this.copyContentTimerId >= 0) {
      clearTimeout(this.copyContentTimerId);
      this.copyContentTimerId = -1;
    }
  }

  private onExternalExpandChanged(): void {
    if (this.externalChildRepliesExpanded) {
      if (!this.childRepliesExpanded) {
        this.childRepliesExpanded = true;
      }
      if (this.localChildReplies.length < this.post.replyCount && this.remoteChildReplies.length === 0 && !this.childRepliesLoading) {
        this.fetchRemoteChildReplies(true);
      }
    }
  }

  private canReplyInTopic(): boolean {
    return !this.topicArchived && !this.topicClosedForReply;
  }

  private copyQuoteSelectionToClipboard(selectedText: string): void {
    const quoteMd: string = buildDiscourseQuoteFromSelection(
      this.post.username,
      this.post.postNumber,
      this.topicId,
      selectedText
    ).trim();
    if (quoteMd.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, quoteMd);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (!this.disposed) {
          this.onToast('已复制引用内容');
        }
      }).catch(() => {
        if (!this.disposed) {
          this.onToast('复制引用失败');
        }
      });
    } catch (_err) {
      this.onToast('复制引用失败');
    }
  }

  private onDisplayModeChanged(): void {
    if (this.flatPostStreamLayout) {
      this.childRepliesExpanded = false;
      return;
    }
    this.applyDefaultExpandIfNeeded();
  }

  private onExpandDefaultChanged(): void {
    if (!this.expandFloorRepliesByDefault) {
      this.childRepliesExpanded = false;
      return;
    }
    this.applyDefaultExpandIfNeeded();
  }

  private applyDefaultExpandIfNeeded(): void {
    if (!this.expandFloorRepliesByDefault || this.flatPostStreamLayout) {
      return;
    }
    if (Math.max(this.post.replyCount, this.localChildReplies.length) <= 0) {
      return;
    }
    if (!this.childRepliesExpanded) {
      this.childRepliesExpanded = true;
    }
    if (this.localChildReplies.length < this.post.replyCount && this.remoteChildReplies.length === 0 && !this.childRepliesLoading) {
      this.fetchRemoteChildReplies(true);
    }
  }

  private onPostPropChanged(): void {
    if (this.post.id !== this.lastPostId) {
      this.lastPostId = this.post.id;
      this.fetchedReplyParent = null;
      this.parentFetchRequestedFor = 0;
      this.expandedBoostId = 0;
      this.confirmDeleteBoostId = 0;
      this.boostsExpandedAll = false;
      this.showReactionPicker = false;
      this.showMoreActions = false;
      this.showCopyContentMenu = false;
      this.copiedContentFeedback = false;
      this.openChildMoreMenuId = 0;
      this.showBoostComposer = false;
      this.showBoostEmojiBar = false;
      this.boostText = '';
      this.boostSubmitting = false;
      this.remoteChildReplies = [];
      this.childRepliesExpanded = this.externalChildRepliesExpanded;
      this.childRepliesLoading = false;
      this.childRepliesError = '';
      this.childLikeOverrides = new Map<number, boolean>();
      this.childLikeCountOverrides = new Map<number, number>();
      this.copiedFloorLink = false;
      this.likeBounceScale = 1.0;
      this.maybeFetchReplyParent();
      this.applyDefaultExpandIfNeeded();
      if (this.externalChildRepliesExpanded && this.localChildReplies.length < this.post.replyCount && !this.childRepliesLoading) {
        this.fetchRemoteChildReplies(true);
      }
    }
  }

  private triggerLikeBounce(): void {
    if (!this.enableAnimations) {
      return;
    }
    if (this.likeBounceTimerId >= 0) {
      clearTimeout(this.likeBounceTimerId);
      this.likeBounceTimerId = -1;
    }
    try {
      this.getUIContext().animateTo({ duration: 110, curve: Curve.EaseOut }, () => {
        this.likeBounceScale = 1.24;
      });
    } catch (_err) {
      this.likeBounceScale = 1.0;
      return;
    }
    this.likeBounceTimerId = setTimeout(() => {
      this.likeBounceTimerId = -1;
      try {
        this.getUIContext().animateTo({ duration: 150, curve: Curve.EaseOut }, () => {
          this.likeBounceScale = 1.0;
        });
      } catch (_err) {
        this.likeBounceScale = 1.0;
      }
    }, 115);
  }

  private panelTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .combine(TransitionEffect.translate({ y: -6 }))
      .animation({ duration: 180, curve: Curve.EaseOut });
  }

  private maybeFetchReplyParent(): void {
    if (this.flatPostStreamLayout || this.repliedPost !== null || this.post.replyToPostNumber <= 0 || this.topicId <= 0) {
      return;
    }
    if (!this.shouldShowReplyBanner()) {
      return;
    }
    if (this.parentFetchRequestedFor === this.post.replyToPostNumber) {
      return;
    }
    this.parentFetchRequestedFor = this.post.replyToPostNumber;
    const targetPnum: number = this.post.replyToPostNumber;
    DiscourseClient.fetchPostByNumber(this.topicId, targetPnum).then((res: ApiResult<PostItem>) => {
      if (res.ok && res.data !== null && this.post.replyToPostNumber === targetPnum) {
        this.fetchedReplyParent = res.data;
      }
    }).catch(() => {
      // ignore optional preview enrichment failure
    });
  }

  // 表态列表重复读取可操作状态，避免对相同长正文反复做 HTML 清理。
  private deletedBodyCache: string | undefined = undefined;
  private deletedBodyMatch: boolean = false;

  private isDeletedPost(): boolean {
    if (this.post.deletedAtIso.trim().length > 0) {
      return true;
    }
    const body: string = this.post.cookedHtml;
    if (body !== this.deletedBodyCache) {
      this.deletedBodyCache = body;
      this.deletedBodyMatch = this.matchesDeletedText(stripHtmlToPlainText(body, false).trim());
    }
    return this.deletedBodyMatch;
  }

  private matchesDeletedText(plain: string): boolean {
    if (plain.length === 0 || plain.length > 80) {
      return false;
    }
    return /^\(?帖子已被作者删除\)?$/.test(plain) ||
      /^\(?post deleted by author\)?$/i.test(plain) ||
      /^\(?post withdrawn by author/i.test(plain);
  }

  private visibleBoostsList(): PostBoostChip[] {
    const all: PostBoostChip[] = this.post.boosts;
    if (all.length <= 18 || this.boostsExpandedAll) {
      return all;
    }
    const out: PostBoostChip[] = all.slice(0, 18);
    const includedIds: Set<number> = new Set<number>();
    for (let i = 0; i < out.length; i++) {
      includedIds.add(out[i].id);
    }
    for (let i = 18; i < all.length; i++) {
      const candidate: PostBoostChip = all[i];
      if ((this.isOwnBoost(candidate) || candidate.id === this.expandedBoostId) && !includedIds.has(candidate.id)) {
        out.push(candidate);
        includedIds.add(candidate.id);
      }
    }
    return out;
  }

  private boostHasImage(raw: string): boolean {
    return BoostTokenMemoCache.get(raw, this.emojiCatalogVersion).hasImage;
  }

  private boostPlainText(raw: string): string {
    return BoostTokenMemoCache.get(raw, this.emojiCatalogVersion).plainText;
  }

  private boostTokensList(raw: string): BoostTextToken[] {
    return BoostTokenMemoCache.get(raw, this.emojiCatalogVersion).tokens;
  }

  private smallActionIcon(): string {
    const code: string = this.post.actionCode;
    if (code.startsWith('closed') || code.startsWith('archived') || code.startsWith('autoclosed') || code === 'private_topic') {
      return 'Lock';
    }
    if (code.startsWith('pinned')) {
      return 'BookmarkFilled';
    }
    if (code.startsWith('invited') || code === 'removed_user' || code === 'user_left') {
      return 'Users';
    }
    return 'InfoCircle';
  }

  private smallActionLabel(): string {
    const code: string = this.post.actionCode;
    const base: string = code.length > 0 ? LindoDiscourseClient.localizeSmallActionCode(code) : '话题状态更新';
    const extra: string = postPreviewText(this.post.cookedHtml, 90);
    return extra.length > 0 ? base + ' · ' + extra : base;
  }

  private startsWithSameFloorQuote(): boolean {
    if (this.post.replyToPostNumber <= 0) {
      return false;
    }
    const trimmed: string = this.post.cookedHtml.trim();
    const quoteHead: RegExpExecArray | null = /^<aside\b([^>]*)>/i.exec(trimmed);
    if (quoteHead === null) {
      return false;
    }
    const attrs: string = quoteHead[1] ?? '';
    if (!/class\s*=\s*(?:"[^"]*\bquote\b[^"]*"|'[^']*\bquote\b[^']*')/i.test(attrs)) {
      return false;
    }
    const pnumMatch: RegExpExecArray | null = /data-post\s*=\s*(?:"(\d+)"|'(\d+)'|(\d+))/i.exec(attrs);
    const pnum: number = Number(pnumMatch !== null ? (pnumMatch[1] ?? pnumMatch[2] ?? pnumMatch[3] ?? '0') : '0');
    return pnum === this.post.replyToPostNumber;
  }

  private shouldShowReplyBanner(): boolean {
    return this.post.replyToPostNumber > 0 && !this.startsWithSameFloorQuote();
  }

  private resolvedReplyParent(): PostItem | null {
    return this.repliedPost !== null ? this.repliedPost : this.fetchedReplyParent;
  }

  private replyBannerAvatar(): string {
    const parent: PostItem | null = this.resolvedReplyParent();
    if (parent !== null && parent.avatarTemplate.length > 0) {
      return parent.avatarTemplate;
    }
    return this.post.replyToAvatarTemplate;
  }

  private replyBannerAuthor(): string {
    const parent: PostItem | null = this.resolvedReplyParent();
    if (parent !== null) {
      return parent.displayName.trim().length > 0 ? parent.displayName : parent.username;
    }
    return this.post.replyToUsername;
  }

  private replyBannerSnippet(): string {
    const parent: PostItem | null = this.resolvedReplyParent();
    if (parent === null) {
      return '';
    }
    return postPreviewText(parent.cookedHtml, 110);
  }

  private replyBannerThumbnail(): string {
    const parent: PostItem | null = this.resolvedReplyParent();
    if (parent === null || parent.cookedHtml.length === 0) {
      return '';
    }
    const imgRe: RegExp = /<img\b([^>]*)>/gi;
    let m: RegExpExecArray | null = null;
    while ((m = imgRe.exec(parent.cookedHtml)) !== null) {
      const attrs: string = m[1] ?? '';
      if (/class\s*=\s*(?:"[^"]*(?:emoji|avatar)[^"]*"|'[^']*(?:emoji|avatar)[^']*')/i.test(attrs)) {
        continue;
      }
      const srcM: RegExpExecArray | null = /\bsrc\s*=\s*(?:"([^"]*)"|'([^']*)')/i.exec(attrs);
      const src: string = (srcM !== null ? (srcM[1] ?? srcM[2] ?? '') : '').trim();
      if (src.length > 0 && !src.includes('/images/emoji/')) {
        return src;
      }
    }
    return '';
  }

  private isOwnBoost(chip: PostBoostChip): boolean {
    if (chip.canDelete) {
      return true;
    }
    if (this.currentUsername.trim().length === 0) {
      return false;
    }
    return chip.username.toLowerCase() === this.currentUsername.trim().toLowerCase();
  }

  private hasOwnBoost(): boolean {
    if (this.currentUsername.trim().length === 0) {
      return false;
    }
    const me: string = this.currentUsername.trim().toLowerCase();
    for (let i = 0; i < this.post.boosts.length; i++) {
      if (this.post.boosts[i].username.toLowerCase() === me) {
        return true;
      }
    }
    return false;
  }

  private expandedBoostItem(): PostBoostChip | null {
    if (this.expandedBoostId <= 0) {
      return null;
    }
    for (let i = 0; i < this.post.boosts.length; i++) {
      if (this.post.boosts[i].id === this.expandedBoostId) {
        return this.post.boosts[i];
      }
    }
    return null;
  }

  private visibleAuthorBadges(): GrantedBadgeItem[] {
    return this.post.authorBadges.slice(0, 4);
  }

  private displayReactions(): PostReactionChip[] {
    const out: PostReactionChip[] = [];
    for (let i = 0; i < this.post.reactions.length; i++) {
      if (this.post.reactions[i].count > 0) {
        out.push(this.post.reactions[i]);
      }
    }
    if (out.length === 0 && this.post.likeCount > 0) {
      out.push(new PostReactionChip('heart', this.post.likeCount));
    }
    return out;
  }

  private isReactionMine(reactionId: string): boolean {
    if (this.post.myReactionId.length > 0) {
      return this.post.myReactionId === reactionId;
    }
    return reactionId === 'heart' && this.post.likedByMe;
  }

  private currentBoostStats(): BoostInputStats {
    return BoostInputStats.compute(this.boostText);
  }

  private boostPreviewTokens(): BoostTextToken[] {
    return tokenizeBoostRaw(this.boostText.trim());
  }

  private appendBoostEmoji(emo: LinuxDoEmojiItem): void {
    const token: string = (emo.unicode.length > 0 && !LinuxDoEmojiCatalog.isCustomImageEmoji(emo.shortcode))
      ? emo.unicode
      : emo.markdownCode();
    const candidate: string = this.boostText + token;
    const stats: BoostInputStats = BoostInputStats.compute(candidate);
    if (stats.exceedsEmojiLimit) {
      this.onToast('短评最多包含 5 个表情');
      return;
    }
    if (stats.exceedsLength) {
      this.onToast('短评请控制在 16 字以内');
      return;
    }
    this.boostText = candidate;
  }

  private mergedChildReplies(): PostItem[] {
    const byId: Map<number, PostItem> = new Map<number, PostItem>();
    for (let i = 0; i < this.localChildReplies.length; i++) {
      byId.set(this.localChildReplies[i].id, this.localChildReplies[i]);
    }
    for (let i = 0; i < this.remoteChildReplies.length; i++) {
      byId.set(this.remoteChildReplies[i].id, this.remoteChildReplies[i]);
    }
    const out: PostItem[] = [];
    byId.forEach((p: PostItem) => {
      out.push(p);
    });
    out.sort((a: PostItem, b: PostItem) => a.postNumber - b.postNumber);
    return out;
  }

  private effectiveReplyCount(): number {
    return Math.max(this.post.replyCount, this.localChildReplies.length, this.remoteChildReplies.length);
  }

  private formattedTimestamp(isoRaw: string): string {
    return this.showExactPostTime ? formatExactPostTime(isoRaw) : formatRelativeTime(isoRaw);
  }

  private childMetaLabel(cr: PostItem): string {
    return cr.postNumber.toString() + ' 楼 · ' + this.formattedTimestamp(cr.createdAtIso);
  }

  private copyPostBody(target: PostItem, asMarkdown: boolean, updateButtonState: boolean): void {
    const content: string = asMarkdown
      ? TopicExportEngine.cookedHtmlToMarkdown(target.cookedHtml)
      : TopicExportEngine.cookedHtmlToPlainText(target.cookedHtml);
    if (content.trim().length === 0) {
      this.onToast('该楼层暂无可复制的正文');
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (this.disposed) {
          return;
        }
        this.onToast(asMarkdown ? '已复制本楼 Markdown' : '已复制本楼纯文本');
        if (updateButtonState) {
          this.copiedContentFeedback = true;
          if (this.copyContentTimerId >= 0) {
            clearTimeout(this.copyContentTimerId);
          }
          this.copyContentTimerId = setTimeout(() => {
            this.copyContentTimerId = -1;
            if (!this.disposed) {
              this.copiedContentFeedback = false;
            }
          }, 1500);
        }
      }).catch(() => {
        if (!this.disposed) {
          this.onToast('复制失败');
        }
      });
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private copySpecificFloorLink(postNumber: number): void {
    const url: string = 'https://linux.do/t/topic/' + this.topicId.toString() + '/' + postNumber.toString();
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        if (!this.disposed) {
          this.onToast('已复制楼层链接');
        }
      }).catch(() => {
        if (!this.disposed) {
          this.onToast('复制失败');
        }
      });
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private openInlineChildImages(urls: string[], idx: number): void {
    const items: RichImageItem[] = [];
    for (let i = 0; i < urls.length; i++) {
      items.push(new RichImageItem(urls[i], '', 0, 0, urls[i]));
    }
    if (items.length > 0) {
      this.onOpenImages(items, Math.max(0, Math.min(items.length - 1, idx)));
    }
  }

  private isChildLiked(cr: PostItem): boolean {
    if (this.childLikeTick < 0) {
      return cr.likedByMe;
    }
    const override: boolean | undefined = this.childLikeOverrides.get(cr.id);
    if (override !== undefined) {
      return override;
    }
    return cr.likedByMe;
  }

  private displayChildLikes(cr: PostItem): number {
    if (this.childLikeTick < 0) {
      return cr.likeCount;
    }
    const override: number | undefined = this.childLikeCountOverrides.get(cr.id);
    if (override !== undefined) {
      return override;
    }
    return cr.likeCount;
  }

  private async toggleChildLike(cr: PostItem): Promise<void> {
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    if (!this.canReactToChild(cr)) {
      return;
    }
    const active: boolean = this.isChildLiked(cr);
    const prevCount: number = this.displayChildLikes(cr);
    const parentId: number = this.post.id;
    const res: ApiResult<boolean> | null = await DiscourseClient.toggleReaction(cr.id, 'heart', active);
    if (res === null || this.disposed || this.post.id !== parentId) {
      return;
    }
    if (res.ok && res.data !== null) {
      const nextLiked: boolean = res.data;
      const likedCopy: Map<number, boolean> = new Map<number, boolean>(this.childLikeOverrides);
      likedCopy.set(cr.id, nextLiked);
      this.childLikeOverrides = likedCopy;
      const countCopy: Map<number, number> = new Map<number, number>(this.childLikeCountOverrides);
      countCopy.set(cr.id, Math.max(0, prevCount + (nextLiked === active ? 0 : (nextLiked ? 1 : -1))));
      this.childLikeCountOverrides = countCopy;
      this.childLikeTick += 1;
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else if (res.errorMessage.length > 0) {
      this.onToast(res.errorMessage);
    }
  }

  private async submitBoost(): Promise<void> {
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    const trimmed: string = this.boostText.trim();
    const stats: BoostInputStats = BoostInputStats.compute(trimmed);
    if (!stats.canSubmit || this.boostSubmitting) {
      if (stats.exceedsEmojiLimit) {
        this.onToast('短评最多包含 5 个表情');
      } else if (stats.exceedsLength) {
        this.onToast('短评请控制在 16 字以内');
      }
      return;
    }
    this.boostSubmitting = true;
    inputMethod.getController().stopInputSession().catch(() => {});
    const res: ApiResult<boolean> = await DiscourseClient.createPostBoost(this.post.id, trimmed);
    this.boostSubmitting = false;
    if (res.ok) {
      this.boostText = '';
      this.showBoostComposer = false;
      this.showBoostEmojiBar = false;
      this.onToast('已发送短评');
      this.onBoostChanged(this.post.id, 0);
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.onToast(res.errorMessage);
    }
  }

  private async deleteOwnBoost(boostId: number): Promise<void> {
    const res: ApiResult<boolean> = await DiscourseClient.deletePostBoost(boostId);
    this.confirmDeleteBoostId = 0;
    this.expandedBoostId = 0;
    if (res.ok) {
      this.onToast('已撤回短评');
      this.onBoostChanged(this.post.id, boostId);
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.onToast(res.errorMessage);
    }
  }

  private copyFloorLink(): void {
    const url: string = 'https://linux.do/t/topic/' + this.topicId.toString() + '/' + this.post.postNumber.toString();
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.copiedFloorLink = true;
        this.onToast('已复制楼层链接');
        if (this.copyLinkTimerId >= 0) {
          clearTimeout(this.copyLinkTimerId);
        }
        this.copyLinkTimerId = setTimeout(() => {
          this.copyLinkTimerId = -1;
          if (!this.disposed) {
            this.copiedFloorLink = false;
          }
        }, 1800);
      });
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private async fetchRemoteChildReplies(isBackground: boolean = false): Promise<void> {
    if (this.childRepliesLoading || this.post.id <= 0) {
      return;
    }
    const targetPostId: number = this.post.id;
    this.childRepliesLoading = true;
    this.childRepliesError = '';
    const res: ApiResult<PostItem[]> = await DiscourseClient.fetchPostReplies(targetPostId, isBackground);
    if (this.disposed || this.post.id !== targetPostId) {
      return;
    }
    this.childRepliesLoading = false;
    if (res.ok && res.data !== null) {
      this.remoteChildReplies = res.data;
    } else if (res.challengeRequired && !isBackground) {
      this.onChallengeRequired();
    } else {
      this.childRepliesError = res.errorMessage.length > 0 ? res.errorMessage : '加载子回复失败';
    }
  }

  private async toggleChildReplies(): Promise<void> {
    if (this.childRepliesExpanded) {
      this.childRepliesExpanded = false;
      if (this.onToggleChildRepliesExpanded !== null) {
        this.onToggleChildRepliesExpanded(this.post.id, false);
      }
      return;
    }
    this.childRepliesExpanded = true;
    if (this.onToggleChildRepliesExpanded !== null) {
      this.onToggleChildRepliesExpanded(this.post.id, true);
    }
    if (this.remoteChildReplies.length === 0) {
      await this.fetchRemoteChildReplies();
    }
  }

  private isOpAuthor(): boolean {
    return this.opUsername.length > 0 && this.post.username.toLowerCase() === this.opUsername.toLowerCase();
  }

  private isOwnerAuthor(): boolean {
    return this.ownedByCurrentAccount(this.post);
  }

  private ownedByCurrentAccount(post: PostItem): boolean {
    if (post.yours) {
      return true;
    }
    if (this.currentUserId > 0 && post.userId > 0) {
      return post.userId === this.currentUserId;
    }
    const name: string = this.currentUsername.trim().toLowerCase();
    return name.length > 0 && post.username.trim().toLowerCase() === name;
  }

  private canReactToPost(): boolean {
    // 已表态时接口可能关闭 can_like，仍须允许用户撤销。
    return !this.isOwnerAuthor() && !this.topicArchived && this.post.postType !== 3 &&
      (this.post.canLike || this.post.likedByMe || this.post.myReactionId.length > 0) && !this.isDeletedPost();
  }

  private canReactToChild(child: PostItem): boolean {
    return !this.ownedByCurrentAccount(child) && !this.topicArchived && child.postType !== 3 && child.deletedAtIso.length === 0 &&
      (child.canLike || this.isChildLiked(child));
  }

  private childLikeTint(child: PostItem): string {
    if (!this.canReactToChild(child)) {
      return withHexAlpha(this.palette.inkTertiary, '5C');
    }
    return this.isChildLiked(child) ? '#E11D48' : this.palette.inkTertiary;
  }

  private toggleReactionPicker(): void {
    if (!this.canReactToPost()) {
      this.onToast(this.reactionBlockedToast());
      return;
    }
    if (!this.isLoggedIn) {
      this.onRequireLogin();
      return;
    }
    this.showReactionPicker = !this.showReactionPicker;
    if (this.showReactionPicker) {
      this.showBoostComposer = false;
      this.showBoostEmojiBar = false;
    }
  }

  private reactionBlockedToast(): string {
    if (this.isOwnerAuthor()) {
      return '不能给自己的帖子点赞';
    }
    if (this.topicArchived) {
      return '话题已归档，暂不可表态';
    }
    return '当前楼层暂不可点赞或表态';
  }

  private floorRowBg(): string {
    if (this.highlighted) {
      return withHexAlpha(this.palette.brandGold, '18');
    }
    if (this.post.postType === 4) {
      return withHexAlpha(this.palette.subtleSurface, '8C');
    }
    return this.palette.cardSurface;
  }

  private deletedMetaLabel(): string {
    const timeText: string = formatRelativeTime(this.post.createdAtIso);
    if (this.post.postNumber > 1) {
      return timeText.length > 0
        ? (timeText + ' ' + this.post.postNumber.toString() + ' 楼')
        : (this.post.postNumber.toString() + ' 楼');
    }
    return timeText;
  }

  private primaryAuthorName(): string {
    return this.post.displayName.trim().length > 0 ? this.post.displayName : this.post.username;
  }

  private canShowBoostAction(): boolean {
    return this.isLoggedIn && !this.isOwnerAuthor() && !this.topicArchived && this.post.canBoost && !this.hasOwnBoost();
  }

  private floorTimeMetaLabel(): string {
    const t: string = this.formattedTimestamp(this.post.createdAtIso);
    if (this.post.postNumber > 1) {
      return this.post.postNumber.toString() + ' 楼 · ' + t;
    }
    return t;
  }

  private isCompactAdjacentReplyBanner(): boolean {
    return this.compactAdjacentReplyQuote &&
      this.previousPostNumber > 0 &&
      this.post.replyToPostNumber === this.previousPostNumber;
  }

  private shouldStackFooterReactionsAbove(): boolean {
    const rxCount: number = this.displayReactions().length;
    return rxCount > 0 &&
      this.effectiveReplyCount() > 0 &&
      (this.paneWidthVp < 460 || (this.paneWidthVp < 560 && rxCount >= 3));
  }

  private footerActionButtonWidth(): number {
    return this.paneWidthVp < 360 ? 40 : 44;
  }

  build() {
    if (this.isDeletedPost()) {
      // 已删除楼层墓碑条（兼容 deletedAtIso 与软删除正文）
      Column() {
        Row({ space: 8 }) {
          Stack() {
            SmartAvatar({
              avatarTemplate: this.post.avatarTemplate,
              animatedAvatar: this.post.animatedAvatar,
              motionEnabled: this.enableAnimations,
              scrollScope: 'reader',
              username: this.post.username,
              sizeVp: 20,
              palette: this.palette,
              onTap: () => {
                this.onInspectUser(this.post.username);
              }
            })
          }
          .opacity(0.55)

          Text(this.primaryAuthorName())
            .fontSize(12.2 * this.fontScale)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick(() => {
              this.onInspectUser(this.post.username);
            })

          Text('· 帖子已被作者删除')
            .fontSize(12 * this.fontScale)
            .fontColor(this.palette.inkTertiary)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.isOwnerAuthor() && this.post.canEdit) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Edit', sizeVp: 14, color: this.palette.inkSecondary })
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .onClick(() => {
              this.onEditPost(this.post);
            })
          }

          Text(this.deletedMetaLabel())
            .fontSize(11.2)
            .fontColor(this.palette.inkTertiary)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)
      }
      .width('100%')
      .backgroundColor(this.palette.cardSurface)
    } else if (this.post.postType === 3) {
      // 小动作时间线条（1:1 对齐 Android PostSmallActionTimelineStrip）
      Column() {
        Row({ space: 8 }) {
          LinDoIcon({ name: this.smallActionIcon(), sizeVp: 13.5, color: this.palette.inkTertiary })
          if (!this.hideAvatars) {
            SmartAvatar({
              avatarTemplate: this.post.avatarTemplate,
              animatedAvatar: this.post.animatedAvatar,
              motionEnabled: this.enableAnimations,
              scrollScope: 'reader',
              username: this.post.username,
              sizeVp: 18,
              palette: this.palette,
              onTap: () => {
                this.onInspectUser(this.post.username);
              }
            })
          }
          Text(this.primaryAuthorName())
            .fontSize(11.8 * this.fontScale)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
            .maxLines(1)
            .onClick(() => {
              this.onInspectUser(this.post.username);
            })
          Text(this.smallActionLabel())
            .fontSize(11.8 * this.fontScale)
            .fontColor(this.palette.inkTertiary)
            .layoutWeight(1)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(formatRelativeTime(this.post.createdAtIso))
            .fontSize(11)
            .fontColor(this.palette.inkTertiary)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 7, bottom: 7 })
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)
      }
      .width('100%')
      .backgroundColor(withHexAlpha(this.palette.subtleSurface, '8C'))
    } else {
      Column() {
        Column() {
          // 头部：42vp 头像 + Bold 作者名 + 管理员/版主盾 + 徽章 + 楼主 + 最佳解答 + ✎ version + 楼层时间 + 未读金点
          Row({ space: 11 }) {
            if (!this.hideAvatars) {
              SmartAvatar({
                avatarTemplate: this.post.avatarTemplate,
                animatedAvatar: this.post.animatedAvatar,
                motionEnabled: this.enableAnimations,
                scrollScope: 'reader',
                username: this.post.username,
                primaryGroupName: this.post.primaryGroupName,
                flairUrl: this.post.flairUrl,
                sizeVp: 42,
                palette: this.palette,
                onTap: () => {
                  this.onInspectUser(this.post.username);
                }
              })
            }

            Column({ space: 2 }) {
              Row({ space: 4.5 }) {
                Text(this.primaryAuthorName())
                  .fontSize(14.6 * this.fontScale)
                  .lineHeight(16.5 * this.fontScale)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.inkPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                  .onClick(() => {
                    this.onInspectUser(this.post.username);
                  })

                if (this.post.moderator || this.post.admin) {
                  LinDoIcon({ name: 'FaShieldHalved', sizeVp: 13.5, color: this.palette.inkSecondary })
                }

                ForEach(this.visibleAuthorBadges(), (ab: GrantedBadgeItem) => {
                  Row() {
                    PostGrantedBadgeIcon({ badge: ab, sizeVp: 13 })
                  }
                  .padding({ left: 1, right: 1, top: 2, bottom: 2 })
                  .onClick(() => {
                    this.onInspectBadge(ab);
                  })
                }, (ab: GrantedBadgeItem) => 'ab_' + ab.id.toString())

                if (this.isOpAuthor()) {
                  Text(LinDoCopy.OP_BADGE)
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.brandGold)
                }

                if (this.post.isAcceptedAnswer) {
                  Row({ space: 3 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({ name: 'Check', sizeVp: 8, color: '#FFFFFF' })
                    }
                    .width(12)
                    .height(12)
                    .borderRadius(6)
                    .backgroundColor('#10B981')
                    Text(LinDoCopy.ACCEPTED_ANSWER_BADGE)
                      .fontSize(12)
                      .fontWeight(600)
                      .fontColor(this.palette.isDark ? '#34D399' : '#059669')
                  }
                  .alignItems(VerticalAlign.Center)
                }

                if (this.post.postType === 4) {
                  Text('悄悄话')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkTertiary)
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .borderRadius(4)
                    .backgroundColor(this.palette.subtleSurface)
                }

                Blank()

                if (this.post.version > 1) {
                  Text('✎ ' + (this.post.version - 1).toString())
                    .fontSize(10.5).lineHeight(13).maxLines(1)
                    .fontColor(this.palette.inkSecondary)
                    .accessibilityText('查看编辑历史')
                    .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                    .borderRadius(4)
                    .backgroundColor(this.palette.subtleSurface)
                    .onClick(() => {
                      this.onInspectRevisions(this.post);
                    })
                }

                Text(this.floorTimeMetaLabel())
                  .fontSize(11.2).lineHeight(14).maxLines(1)
                  .fontColor(this.palette.inkTertiary)

                FloorUnreadDot({
                  isLoggedIn: this.isLoggedIn,
                  topicId: this.topicId,
                  postNumber: this.post.postNumber,
                  postRead: this.post.isRead,
                  lastReadPostNumber: this.lastReadPostNumber,
                  palette: this.palette,
                  enableAnimations: this.enableAnimations
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.post.userTitle.trim().length > 0) {
                UserTitleTag({
                  title: this.post.userTitle,
                  primaryGroupName: this.post.primaryGroupName,
                  palette: this.palette,
                  fontSizeFp: 12
                })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .opacity(this.immersiveReaderActive ? 0.62 : 1.0)

          // 回复父楼预览：线性平铺流 (`flatPostStreamLayout`) 支持原地向上展开父楼卡片，经典模式保持跳转预览条
          if (this.shouldShowReplyBanner()) {
            if (this.flatPostStreamLayout) {
              LinearParentPostExpanderSection({
                topicId: this.topicId,
                currentPostNumber: this.post.postNumber,
                targetReplyFloorNum: this.post.replyToPostNumber,
                targetReplyUsername: this.post.replyToUsername,
                targetReplyAvatarTemplate: this.post.replyToAvatarTemplate,
                loadedParentPost: this.repliedPost,
                resolveStreamIds: this.resolveStreamIds,
                palette: this.palette,
                fontScale: this.fontScale,
                bodyFontFamily: this.bodyFontFamily,
                bodyFontDeltaFp: this.bodyFontDeltaFp,
                isLoggedIn: this.isLoggedIn,
                bottomAvoidVp: this.bottomAvoidVp,
                enableAnimations: this.enableAnimations,
                onJumpToFloor: (targetFloor: number, returnToFloor: number) => {
                  this.onJumpToFloor(targetFloor, returnToFloor);
                },
                onOpenTopicFloor: (tid: number, pnum: number) => {
                  this.onOpenTopicFloor(tid, pnum);
                },
                onOpenInternalRoute: (route: LinuxDoInternalRoute) => {
                  this.onOpenInternalRoute(route);
                },
                onOpenExternalUrl: (url: string) => {
                  this.onOpenExternalUrl(url);
                },
                onInspectUser: (u: string) => {
                  this.onInspectUser(u);
                },
                onOpenImages: (imgs: RichImageItem[], idx: number) => {
                  this.onOpenImages(imgs, idx);
                },
                onChallengeRequired: () => {
                  this.onChallengeRequired();
                },
                onRequireLogin: () => {
                  this.onRequireLogin();
                },
                onToast: (msg: string) => {
                  this.onToast(msg);
                }
              })
            } else if (this.isCompactAdjacentReplyBanner()) {
              Row({ space: 6 }) {
                Text('↩ 回复 ' + (this.replyBannerAuthor().length > 0 ? ('@' + this.replyBannerAuthor()) : ('#' + this.post.replyToPostNumber.toString())) + ' · #' + this.post.replyToPostNumber.toString())
                  .fontSize(12 * this.fontScale)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
              }
              .width('100%')
              .margin({ top: 5 })
              .padding({ left: 8, top: 2, bottom: 2 })
              .border({ width: { left: 2 }, color: this.palette.hairline })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.onJumpToFloor(this.post.replyToPostNumber, this.post.postNumber);
              })
            } else {
              Row({ space: 8 }) {
                if (!this.hideAvatars && this.replyBannerAvatar().length > 0) {
                  SmartAvatar({
                    avatarTemplate: this.replyBannerAvatar(),
                    username: this.post.replyToUsername,
                    sizeVp: 24,
                    palette: this.palette
                  })
                }
                Column({ space: 2 }) {
                  Row({ space: 5 }) {
                    Text('回复 ' + (this.replyBannerAuthor().length > 0 ? this.replyBannerAuthor() : ('#' + this.post.replyToPostNumber.toString())))
                      .fontSize(12 * this.fontScale)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                    Text(this.post.replyToPostNumber.toString() + ' 楼')
                      .fontSize(11.2)
                      .fontColor(this.palette.inkTertiary)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.replyBannerSnippet().length > 0) {
                    Text(this.replyBannerSnippet())
                      .fontSize(12 * this.fontScale)
                      .fontColor(this.palette.inkTertiary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.replyBannerThumbnail().length > 0) {
                  EchImage({
                    url: this.replyBannerThumbnail(),
                    imgWidth: 34,
                    imgHeight: 34,
                    radiusVp: 6,
                    fit: ImageFit.Cover,
                    placeholderBg: this.palette.subtleSurface
                  })
                }

                LinDoIcon({ name: 'ChevronRight', sizeVp: 13, color: this.palette.inkTertiary })
              }
              .width('100%')
              .margin({ top: 6 })
              .constraintSize({ minHeight: 50 })
              .padding({ left: 10, top: 4, bottom: 4 })
              .border({ width: { left: 2 }, color: this.palette.hairline })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.onJumpToFloor(this.post.replyToPostNumber, this.post.postNumber);
              })
            }
          }

          Column().height(8)
          // 富文本正文
          PostRichContent({
            postId: this.post.id,
            cookedHtml: this.post.cookedHtml,
            polls: this.post.polls,
            palette: this.palette,
            fontScale: this.fontScale,
            bodyFontFamily: this.bodyFontFamily,
            bodyFontDeltaFp: this.bodyFontDeltaFp,
            searchKeyword: this.searchKeyword,
            isLoggedIn: this.isLoggedIn,
            bottomAvoidVp: this.bottomAvoidVp,
            enableAnimations: this.enableAnimations,
            enableQuoteSelectionMenu: this.topicId > 0 && this.post.postNumber > 0 && this.post.username.trim().length > 0,
            canQuoteReply: this.canReplyInTopic(),
            onQuoteReplySelection: (selectedText: string) => {
              const quoteMd: string = buildDiscourseQuoteFromSelection(
                this.post.username,
                this.post.postNumber,
                this.topicId,
                selectedText
              );
              this.onReplyFloor(this.post, quoteMd);
            },
            onQuoteCopySelection: (selectedText: string) => {
              this.copyQuoteSelectionToClipboard(selectedText);
            },
            onOpenTopicFloor: (tid: number, pnum: number) => {
              this.onOpenTopicFloor(tid, pnum);
            },
            onOpenInternalRoute: (route: LinuxDoInternalRoute) => {
              this.onOpenInternalRoute(route);
            },
            onOpenExternalUrl: (url: string) => {
              this.onOpenExternalUrl(url);
            },
            onInspectUser: (u: string) => {
              this.onInspectUser(u);
            },
            onOpenImages: (imgs: RichImageItem[], idx: number) => {
              this.onOpenImages(imgs, idx);
            },
            onPollUpdated: (updatedPoll: PollModel) => {
              const nextPolls: PollModel[] = [];
              let replaced: boolean = false;
              for (let pi = 0; pi < this.post.polls.length; pi++) {
                if (this.post.polls[pi].name === updatedPoll.name) {
                  nextPolls.push(updatedPoll);
                  replaced = true;
                } else {
                  nextPolls.push(this.post.polls[pi]);
                }
              }
              if (!replaced) {
                nextPolls.push(updatedPoll);
              }
              this.onPollsUpdated(this.post.id, nextPolls);
            },
            onChallengeRequired: () => {
              this.onChallengeRequired();
            },
            onRequireLogin: () => {
              this.onRequireLogin();
            },
            onToast: (msg: string) => {
              this.onToast(msg);
            }
          })

          if (this.showPostSignatures &&
            !this.immersiveReaderActive &&
            this.post.postType !== 3 &&
            this.post.actionCode.trim().length === 0 &&
            this.post.deletedAtIso.trim().length === 0 &&
            this.post.userSignature.trim().length > 0) {
            PostSignatureView({
              postId: this.post.id,
              userSignature: this.post.userSignature,
              isDeletedPostHint: this.post.cookedHtml.includes('帖子已被作者删除') ||
                this.post.cookedHtml.toLowerCase().includes('(post deleted by author)'),
              showPostSignatures: this.showPostSignatures,
              playAnimatedSignatures: this.playAnimatedSignatures,
              enableAnimations: this.enableAnimations,
              immersiveReaderActive: this.immersiveReaderActive,
              palette: this.palette,
              onOpenLink: (url: string) => {
                this.onOpenExternalUrl(url);
              }
            })
          }

          // 小火箭 Boost 气泡流（28vp 高 / 14vp 圆角，超 18 条默认折叠，支持自定义表情与点击详情/@作者/删除）
          if (this.post.boosts.length > 0) {
            Column().height(10)
            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(7) } }) {
              ForEach(this.visibleBoostsList(), (chip: PostBoostChip) => {
                Row({ space: 5 }) {
                  if (!this.hideAvatars) {
                    BoostChipAvatar({
                      avatarTemplate: chip.avatarTemplate,
                      username: chip.username,
                      palette: this.palette
                    })
                  }
                  if (this.boostHasImage(chip.raw)) {
                    ForEach(this.boostTokensList(chip.raw), (tk: BoostTextToken, ti: number) => {
                      if (tk.isImage) {
                        EchImage({
                          url: tk.imageUrl,
                          imgWidth: 15,
                          imgHeight: 15,
                          radiusVp: 2,
                          fit: ImageFit.Contain,
                          placeholderBg: '#00000000'
                        })
                      } else {
                        Text(tk.text)
                          .fontSize(12.4)
                          .fontColor(this.isOwnBoost(chip) ? this.palette.activeChipText : this.palette.inkPrimary)
                          .maxLines(1)
                      }
                    }, (_tk: BoostTextToken, ti: number) => 'btk_' + chip.id.toString() + '_' + ti.toString() + '_' + this.emojiCatalogVersion.toString())
                  } else {
                    Text(this.boostPlainText(chip.raw))
                      .fontSize(12.4)
                      .fontColor(this.isOwnBoost(chip) ? this.palette.activeChipText : this.palette.inkPrimary)
                      .maxLines(1)
                  }
                }
                .height(28)
                .padding({ left: 8.5, right: 8.5 })
                .borderRadius(14)
                .backgroundColor(
                  this.expandedBoostId === chip.id || this.isOwnBoost(chip)
                    ? this.palette.activeChipBg
                    : this.palette.subtleSurface
                )
                .border({
                  width: 0.6,
                  color: this.expandedBoostId === chip.id || this.isOwnBoost(chip)
                    ? this.palette.brandGold
                    : this.palette.hairline
                })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  if (this.expandedBoostId === chip.id) {
                    this.expandedBoostId = 0;
                    this.confirmDeleteBoostId = 0;
                  } else {
                    this.expandedBoostId = chip.id;
                    this.confirmDeleteBoostId = 0;
                  }
                })
              }, (chip: PostBoostChip) => 'bst_' + chip.id.toString() + '_' + (this.expandedBoostId === chip.id ? '1' : '0') + '_' + this.emojiCatalogVersion.toString())

              if (this.post.boosts.length > 18) {
                Row() {
                  Text(
                    this.boostsExpandedAll
                      ? '收起'
                      : ('+ ' + Math.max(1, this.post.boosts.length - this.visibleBoostsList().length).toString() + ' 条')
                  )
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.activeChipText)
                    .maxLines(1)
                }
                .height(28)
                .padding({ left: 10, right: 10 })
                .borderRadius(14)
                .backgroundColor(this.palette.activeChipBg)
                .border({ width: 0.6, color: withHexAlpha(this.palette.brandGold, '55') })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.boostsExpandedAll = !this.boostsExpandedAll;
                })
              }
            }
            .width('100%')

            if (this.expandedBoostItem() !== null) {
              Row({ space: 10 }) {
                Text('@' + (this.expandedBoostItem()!.username.length > 0 ? this.expandedBoostItem()!.username : '匿名'))
                  .fontSize(12.2)
                  .fontWeight(600)
                  .fontColor(this.palette.accent)
                  .onClick(() => {
                    const target: PostBoostChip | null = this.expandedBoostItem();
                    if (target !== null && target.username.length > 0) {
                      this.onInspectUser(target.username);
                    }
                  })
                Blank()
                if (this.isOwnBoost(this.expandedBoostItem()!)) {
                  if (this.confirmDeleteBoostId === this.expandedBoostItem()!.id) {
                    Text('撤回短评？')
                      .fontSize(12)
                      .fontColor(this.palette.inkSecondary)
                    Text('取消')
                      .fontSize(12)
                      .fontColor(this.palette.inkTertiary)
                      .onClick(() => {
                        this.confirmDeleteBoostId = 0;
                      })
                    Text('确认删除')
                      .fontSize(12)
                      .fontWeight(600)
                      .fontColor('#EF4444')
                      .onClick(() => {
                        this.deleteOwnBoost(this.confirmDeleteBoostId);
                      })
                  } else {
                    Text('删除')
                      .fontSize(12)
                      .fontWeight(600)
                      .fontColor('#EF4444')
                      .onClick(() => {
                        const target: PostBoostChip | null = this.expandedBoostItem();
                        if (target !== null) {
                          this.confirmDeleteBoostId = target.id;
                        }
                      })
                  }
                }
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Close', sizeVp: 12.5, color: this.palette.inkTertiary })
                }
                .width(22)
                .height(22)
                .onClick(() => {
                  this.expandedBoostId = 0;
                  this.confirmDeleteBoostId = 0;
                })
              }
              .width('100%')
              .margin({ top: 6 })
              .padding({ left: 10, right: 8, top: 5, bottom: 5 })
              .borderRadius(8)
              .backgroundColor(
                this.confirmDeleteBoostId > 0
                  ? withHexAlpha('#EF4444', '12')
                  : this.palette.subtleSurface
              )
              .alignItems(VerticalAlign.Center)
            }
          }

          Column().height(3)

          // 站点白名单表态快捷条 (42vp 高, 21vp 圆角, 仅展示 activeReactions + 关闭按钮，杜绝发送非白名单表情触发 422)
          if (this.showReactionPicker) {
            Row({ space: 6 }) {
              Scroll() {
                Row({ space: 6 }) {
                  ForEach(LinuxDoEmojiCatalog.activeReactions, (emo: LinuxDoEmojiItem) => {
                    Stack({ alignContent: Alignment.Center }) {
                      PostReactionGlyph({
                        reactionId: emo.shortcode,
                        sizeVp: 19.5,
                        active: this.post.myReactionId === emo.shortcode,
                        palette: this.palette
                      })
                    }
                    .width(32)
                    .height(32)
                    .borderRadius(16)
                    .backgroundColor(this.post.myReactionId === emo.shortcode ? this.palette.activeChipBg : Color.Transparent)
                    .border({ width: 0.6, color: this.post.myReactionId === emo.shortcode
                      ? withHexAlpha(this.palette.brandGold, '73') : Color.Transparent })
                    .accessibilityText(emo.shortcode)
                    .onClick(() => {
                      if (!this.canReactToPost()) {
                        this.showReactionPicker = false;
                        this.onToast(this.reactionBlockedToast());
                        return;
                      }
                      this.triggerLikeBounce();
                      this.showReactionPicker = false;
                      this.onToggleLike(this.post, emo.shortcode);
                    })
                  }, (emo: LinuxDoEmojiItem) => emo.shortcode + '_' + this.emojiCatalogVersion.toString())
                }
                .padding({ left: 10 })
                .alignItems(VerticalAlign.Center)
              }
              .layoutWeight(1)
              .scrollable(ScrollDirection.Horizontal)
              .align(Alignment.Start)
              .scrollBar(BarState.Off)
              .friction(HARMONY_LIST_FRICTION)
              .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
              .height(40)

              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Close', sizeVp: 14, color: this.palette.inkTertiary })
              }
              .width(26)
              .height(26)
              .margin({ right: 10 })
              .borderRadius(13)
              .onClick(() => {
                this.showReactionPicker = false;
              })
            }
            .width('100%')
            .height(42)
            .borderRadius(21)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.6, color: this.palette.hairline })
            .alignItems(VerticalAlign.Center)
            .margin({ bottom: 10 })
            .transition(this.panelTransition())
          }

          // 小火箭 Boost 内联输入框（1:1 对齐 Android：位于底栏上方，表情面板在输入框下方）
          if (this.showBoostComposer) {
            Column({ space: 6 }) {
              Row({ space: 6 }) {
                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({
                    name: 'Smile',
                    sizeVp: 16,
                    color: this.showBoostEmojiBar ? this.palette.accent : this.palette.brandGold
                  })
                }
                .width(28)
                .height(28)
                .borderRadius(8)
                .backgroundColor(this.showBoostEmojiBar ? this.palette.activeChipBg : Color.Transparent)
                .onClick(() => {
                  this.showBoostEmojiBar = !this.showBoostEmojiBar;
                })

                TextInput({ text: this.boostText, placeholder: '发送短评（16 字以内）…' })
                  .layoutWeight(1)
                  .height(34)
                  .fontSize(13)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(Color.Transparent)
                  .maxLength(120)
                  .onChange((v: string) => {
                    this.boostText = v;
                  })
                  .onSubmit(() => {
                    this.submitBoost();
                  })

                Text(this.currentBoostStats().visibleLength.toString() + '/16')
                  .fontSize(11.5)
                  .fontColor(
                    this.currentBoostStats().exceedsLength || this.currentBoostStats().exceedsEmojiLimit
                      ? '#EF4444'
                      : this.palette.inkTertiary
                  )

                Stack({ alignContent: Alignment.Center }) {
                  if (this.boostSubmitting) {
                    LinDoWaveDots({
                      colorHex: this.palette.brandGold,
                      dotSizeVp: 3,
                      enableAnimations: this.enableAnimations
                    })
                  } else {
                    LinDoIcon({
                      name: 'Send',
                      sizeVp: 15.5,
                      color: this.currentBoostStats().canSubmit ? this.palette.brandGold : this.palette.inkTertiary
                    })
                  }
                }
                .width(30)
                .height(30)
                .onClick(() => {
                  this.submitBoost();
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Close', sizeVp: 14, color: this.palette.inkTertiary })
                }
                .width(26)
                .height(30)
                .onClick(() => {
                  inputMethod.getController().stopInputSession().catch(() => {});
                  this.showBoostComposer = false;
                  this.showBoostEmojiBar = false;
                })
              }
              .width('100%')
              .height(40)
              .padding({ left: 6, right: 6 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .border({
                width: 0.6,
                color: this.currentBoostStats().exceedsLength || this.currentBoostStats().exceedsEmojiLimit
                  ? '#EF4444'
                  : this.palette.hairline
              })
              .alignItems(VerticalAlign.Center)

              if (this.currentBoostStats().exceedsEmojiLimit) {
                Text('最多包含 5 个表情（当前 ' + this.currentBoostStats().emojiCount.toString() + ' 个）')
                  .fontSize(11)
                  .fontColor('#EF4444')
                  .padding({ left: 6 })
              }

              if (this.boostText.includes(':')) {
                Row({ space: 3 }) {
                  Text('预览：')
                    .fontSize(11.5)
                    .fontColor(this.palette.inkTertiary)
                  ForEach(this.boostPreviewTokens(), (tk: BoostTextToken, ti: number) => {
                    if (tk.isImage) {
                      EchImage({
                        url: tk.imageUrl,
                        imgWidth: 15,
                        imgHeight: 15,
                        radiusVp: 2,
                        fit: ImageFit.Contain,
                        placeholderBg: '#00000000'
                      })
                    } else {
                      Text(tk.text)
                        .fontSize(12)
                        .fontColor(this.palette.inkPrimary)
                    }
                  }, (_tk: BoostTextToken, ti: number) => 'bpv_' + ti.toString() + '_' + this.boostText + '_' + this.emojiCatalogVersion.toString())
                }
                .width('100%')
                .padding({ left: 8, right: 8 })
                .alignItems(VerticalAlign.Center)
              }

              if (this.showBoostEmojiBar) {
                Column() {
                  PostSiteEmojiPicker({
                    palette: this.palette,
                    maxGridHeightVp: 150,
                    onSelectEmoji: (emo: LinuxDoEmojiItem) => {
                      this.appendBoostEmoji(emo);
                    }
                  })
                }
                .width('100%')
                .transition(this.panelTransition())
              }
            }
            .width('100%')
            .margin({ bottom: 10 })
            .transition(this.panelTransition())
          }

          // 单行/双行自适应底栏（沉浸模式仅留子回复折叠；窄屏 LD-102 表情独占上行 + 右缘渐隐，底行专留 N 条回复 + 互动按钮）
          if (this.immersiveReaderActive) {
            if (this.effectiveReplyCount() > 0) {
              Row() {
                this.renderChildRepliesToggle()
              }
              .width('100%')
              .padding({ top: 4 })
              .alignItems(VerticalAlign.Center)
            }
          } else if (this.shouldStackFooterReactionsAbove()) {
            Column({ space: 2 }) {
              this.renderReactionStrip(true)
              Row() {
                this.renderChildRepliesToggle()
                Blank()
                this.renderFloorActionButtons()
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
          } else {
            Row() {
              Row({ space: 0 }) {
                if (this.displayReactions().length > 0) {
                  Stack({ alignContent: Alignment.End }) {
                    this.renderReactionStrip(false)
                  }
                  .flexShrink(1)
                }
                if (this.effectiveReplyCount() > 0) {
                  if (this.displayReactions().length > 0) {
                    Text('·')
                      .fontSize(13)
                      .fontColor(withHexAlpha(this.palette.inkTertiary, 'A6'))
                      .padding({ left: 5, right: 5 })
                      .flexShrink(0)
                  }
                  this.renderChildRepliesToggle()
                }
                Blank()
              }
              .layoutWeight(1)
              .alignItems(VerticalAlign.Center)

              this.renderFloorActionButtons()
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          // 展开子回复列表（合并本地已加载 + 远端 `/posts/{id}/replies.json`；平铺阅读模式下强制默认折叠，可按需原地展开）
          if (this.childRepliesExpanded) {
            Column({ space: 10 }) {
              if (this.childRepliesLoading && this.mergedChildReplies().length === 0) {
                Row({ space: 8 }) {
                  LinDoWaveDots({
                    colorHex: this.palette.inkSecondary,
                    dotSizeVp: 3.5,
                    enableAnimations: this.enableAnimations
                  })
                  Text('加载子回复…').fontSize(12).fontColor(this.palette.inkTertiary)
                }
                .alignItems(VerticalAlign.Center)
              } else if (this.childRepliesError.length > 0 && this.mergedChildReplies().length === 0) {
                Row({ space: 8 }) {
                  Text(this.childRepliesError)
                    .fontSize(12)
                    .fontColor(this.palette.inkSecondary)
                    .layoutWeight(1)
                  Text('重试')
                    .fontSize(12)
                    .fontWeight(600)
                    .fontColor(this.palette.activeChipText)
                    .onClick(() => {
                      this.fetchRemoteChildReplies();
                    })
                }
                .width('100%')
              } else if (this.mergedChildReplies().length === 0) {
                Text('暂无可见回复')
                  .fontSize(12)
                  .fontColor(this.palette.inkSecondary)
              } else {
                ForEach(this.mergedChildReplies(), (cr: PostItem) => {
                  Column() {
                    Row({ space: 9 }) {
                      if (!this.hideAvatars) {
                        SmartAvatar({
                          avatarTemplate: cr.avatarTemplate,
                          animatedAvatar: cr.animatedAvatar,
                          motionEnabled: this.enableAnimations,
                          scrollScope: 'reader',
                          username: cr.username,
                          primaryGroupName: cr.primaryGroupName,
                          flairUrl: cr.flairUrl,
                          sizeVp: 28,
                          palette: this.palette,
                          onTap: () => {
                            this.onInspectUser(cr.username);
                          }
                        })
                      }
                      Column() {
                        Row({ space: 4.5 }) {
                          Text(cr.displayName.trim().length > 0 ? cr.displayName : cr.username)
                            .fontSize(13 * this.fontScale)
                            .lineHeight(16 * this.fontScale)
                            .fontWeight(600)
                            .fontColor(this.palette.inkPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .flexShrink(1)
                          if (this.opUsername.length > 0 && cr.username.toLowerCase() === this.opUsername.toLowerCase()) {
                            Text(LinDoCopy.OP_BADGE)
                              .fontSize(10.5)
                              .fontWeight(FontWeight.Bold)
                              .fontColor(this.palette.brandGold)
                          }
                          Blank()
                          Text(this.childMetaLabel(cr))
                            .fontSize(12)
                            .lineHeight(14)
                            .fontColor(this.palette.inkTertiary)
                          LinDoIcon({ name: 'ChevronRight', sizeVp: 12.5, color: this.palette.inkTertiary })
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)

                        if (postPreviewText(cr.cookedHtml, 160).length > 0) {
                          Text(postPreviewText(cr.cookedHtml, 160))
                            .margin({ top: 3 })
                            .fontSize(13.8 * this.fontScale)
                            .fontColor(this.palette.inkBody)
                            .lineHeight(20.5 * this.fontScale)
                            .maxLines(3)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .width('100%')
                        }

                        if (extractInlineReplyImageUrls(cr.cookedHtml, 3).length > 0) {
                          Row({ space: 6 }) {
                            ForEach(extractInlineReplyImageUrls(cr.cookedHtml, 3), (imgUrl: string, imgIdx: number) => {
                              Stack() {
                                EchImage({
                                  url: imgUrl,
                                  imgWidth: 54,
                                  imgHeight: 54,
                                  radiusVp: this.palette.isLightweight ? 0 : 8,
                                  fit: ImageFit.Cover,
                                  placeholderBg: this.palette.subtleSurface
                                })
                              }
                              .onClick(() => {
                                this.openInlineChildImages(extractInlineReplyImageUrls(cr.cookedHtml, 3), imgIdx);
                              })
                            }, (imgUrl: string, imgIdx: number) => 'cri_' + cr.id.toString() + '_' + imgIdx.toString() + '_' + imgUrl)
                          }
                          .margin({ top: 5 })
                          .alignItems(VerticalAlign.Center)
                        }

                        Row({ space: 14 }) {
                          Row({ space: 4 }) {
                            LinDoIcon({
                              name: this.isChildLiked(cr) ? 'HeartFilled' : 'Heart',
                              sizeVp: 13,
                              color: this.childLikeTint(cr)
                            })
                            Text(this.displayChildLikes(cr) > 0 ? this.displayChildLikes(cr).toString() : '赞')
                              .fontSize(11.5)
                              .fontColor(this.childLikeTint(cr))
                          }
                          .padding({ left: 3, right: 3, top: 1, bottom: 1 })
                          .enabled(this.canReactToChild(cr))
                          .accessibilityText(this.isChildLiked(cr) ? '取消点赞' : '点赞回复')
                          .onClick(() => {
                            this.toggleChildLike(cr);
                          })

                          if (this.canReplyInTopic()) {
                            Row({ space: 3 }) {
                              LinDoIcon({ name: 'Reply', sizeVp: 12.5, color: this.palette.inkTertiary })
                              Text('回复')
                                .fontSize(11.5)
                                .fontColor(this.palette.inkTertiary)
                            }
                            .padding({ left: 3, right: 3, top: 1, bottom: 1 })
                            .onClick(() => {
                              this.onReplyFloor(cr, '');
                            })
                          }

                          Stack({ alignContent: Alignment.Center }) {
                            LinDoIcon({
                              name: 'MoreHoriz',
                              sizeVp: 14,
                              color: this.openChildMoreMenuId === cr.id ? this.palette.brandGold : this.palette.inkTertiary
                            })
                          }
                          .width(28)
                          .height(24)
                          .accessibilityText('子回复更多操作')
                          .bindPopup(this.openChildMoreMenuId === cr.id, {
                            builder: this.childReplyMoreMenu(cr),
                            placement: Placement.Top,
                            enableArrow: false,
                            popupColor: useImmersiveGlass(this.palette.isLightweight) ? undefined : this.palette.cardSurface,
                            systemMaterial: this.openChildMoreMenuId === cr.id ?
                              immersiveMaterial(this.palette, 'popup') : undefined,
                            onStateChange: (ev) => {
                              if (!ev.isVisible && this.openChildMoreMenuId === cr.id) {
                                this.openChildMoreMenuId = 0;
                              }
                            }
                          })
                          .onClick(() => {
                            this.openChildMoreMenuId = this.openChildMoreMenuId === cr.id ? 0 : cr.id;
                          })
                        }
                        .padding({ top: 5 })
                        .alignItems(VerticalAlign.Center)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)
                  }
                  .width('100%')
                  .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.onJumpToFloor(cr.postNumber, this.post.postNumber);
                  })
                }, (cr: PostItem) => 'cr_' + cr.id.toString())
              }
            }
            .width('calc(100% - 8vp)')
            .padding({ left: 8.5, top: 2, bottom: 6 })
            .margin({ left: 8 })
            .border({ width: { left: 1.5 }, color: this.palette.isDark
              ? withHexAlpha(this.palette.hairline, 'F2') : withHexAlpha(this.palette.inkTertiary, '3D') })
            .transition(this.panelTransition())
          }
        }
        .width('100%')
        .padding({ left: this.post.isAcceptedAnswer ? 13.5 : 16, right: 16, top: 10, bottom: 10 })
        .border({
          width: { left: this.post.isAcceptedAnswer ? 2.5 : 0 },
          color: this.palette.isDark ? '#34D399' : '#10B981'
        })

        Divider().color(this.palette.hairline).strokeWidth(0.5)
      }
      .width('100%')
      .backgroundColor(this.floorRowBg())
      .animation({ duration: this.enableAnimations ? 260 : 0, curve: Curve.EaseOut })
    }
  }

  @Builder
  private renderReactionStrip(expandFullWidth: boolean) {
    Stack({ alignContent: Alignment.End }) {
      Scroll() {
        Row({ space: 10 }) {
          ForEach(this.displayReactions(), (rc: PostReactionChip) => {
            Row({ space: 5 }) {
              PostReactionGlyph({
                reactionId: rc.id,
                sizeVp: 18,
                active: this.isReactionMine(rc.id),
                palette: this.palette
              })
              Text(rc.count.toString())
                .fontSize(13.5)
                .fontWeight(this.isReactionMine(rc.id) ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.isReactionMine(rc.id) ? this.palette.brandGold :
                  (this.canReactToPost() ? this.palette.inkSecondary : withHexAlpha(this.palette.inkSecondary, 'B8')))
            }
            .height(30)
            .padding({ left: this.isReactionMine(rc.id) ? 8 : 2, right: this.isReactionMine(rc.id) ? 8 : 2 })
            .borderRadius(this.palette.isLightweight ? 0 : 15)
            .backgroundColor(this.isReactionMine(rc.id) ? withHexAlpha(this.palette.activeChipBg, 'A6') : Color.Transparent)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              if (!this.canReactToPost()) {
                this.onToast(this.reactionBlockedToast());
                return;
              }
              this.triggerLikeBounce();
              this.onToggleLike(this.post, rc.id);
            })
            .gesture(
              LongPressGesture({ repeat: false })
                .onAction(() => {
                  this.onInspectReactionUsers(this.post);
                })
            )
          }, (rc: PostReactionChip) =>
            rc.id + '_' + rc.count.toString() + '_' + (this.isReactionMine(rc.id) ? '1' : '0') + '_' +
              this.emojiCatalogVersion.toString())
          Column().width(expandFullWidth ? 10 : 4)
        }
        .alignItems(VerticalAlign.Center)
      }
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .width(expandFullWidth ? '100%' : 'auto')

      if (this.displayReactions().length >= 3) {
        Row()
          .width(20)
          .height(30)
          .hitTestBehavior(HitTestMode.None)
          .linearGradient({
            direction: GradientDirection.Right,
            colors: [
              [withHexAlpha(this.floorRowBg(), '00'), 0.0],
              [this.floorRowBg(), 1.0]
            ]
          })
      }
    }
    .width(expandFullWidth ? '100%' : 'auto')
  }

  @Builder
  private renderChildRepliesToggle() {
    Row({ space: 3.5 }) {
      Text(this.effectiveReplyCount().toString() + ' 条回复')
        .fontSize(12.8)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.childRepliesExpanded ? this.palette.brandGold : this.palette.inkSecondary)
        .maxLines(1)
      LinDoIcon({
        name: this.childRepliesExpanded ? 'ChevronUp' : 'ChevronDown',
        sizeVp: 13.5,
        color: this.childRepliesExpanded ? this.palette.brandGold : this.palette.inkTertiary
      })
    }
    .height(32)
    .padding({ left: 4, right: 4 })
    .flexShrink(0)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.toggleChildReplies();
    })
  }

  @Builder
  private floorCopyContentMenu() {
    Column({ space: 2 }) {
      this.floorMenuRow('Copy', '复制纯文本', this.palette.inkPrimary, () => {
        this.showCopyContentMenu = false;
        this.copyPostBody(this.post, false, true);
      })
      this.floorMenuRow('FileText', '复制 Markdown', this.palette.inkPrimary, () => {
        this.showCopyContentMenu = false;
        this.copyPostBody(this.post, true, true);
      })
    }
    .width(154)
    .padding({ top: 6, bottom: 6 })
  }

  @Builder
  private childReplyMoreMenu(cr: PostItem) {
    Column({ space: 2 }) {
      this.floorMenuRow('Copy', '复制纯文本', this.palette.inkPrimary, () => {
        this.openChildMoreMenuId = 0;
        this.copyPostBody(cr, false, false);
      })
      this.floorMenuRow('FileText', '复制 Markdown', this.palette.inkPrimary, () => {
        this.openChildMoreMenuId = 0;
        this.copyPostBody(cr, true, false);
      })
      if (this.canReplyInTopic()) {
        this.floorMenuRow('Quote', '引用此回复', this.palette.inkPrimary, () => {
          this.openChildMoreMenuId = 0;
          const quoteMd: string = buildDiscourseQuote(cr.username, cr.postNumber, this.topicId, cr.cookedHtml);
          this.onReplyFloor(cr, quoteMd);
        })
      }
      if (this.isLoggedIn) {
        this.floorMenuRow(
          cr.bookmarked ? 'BookmarkFilled' : 'Bookmark',
          cr.bookmarked ? '编辑书签' : '收藏回复',
          cr.bookmarked ? this.palette.brandGold : this.palette.inkPrimary,
          () => {
            this.openChildMoreMenuId = 0;
            this.onOpenBookmarkReminder(cr);
          }
        )
      }
      this.floorMenuRow('Link', '复制楼层链接', this.palette.inkPrimary, () => {
        this.openChildMoreMenuId = 0;
        this.copySpecificFloorLink(cr.postNumber);
      })
      if (cr.canEdit) {
        this.floorMenuRow('Edit', '编辑回复', this.palette.inkPrimary, () => {
          this.openChildMoreMenuId = 0;
          this.onEditPost(cr);
        })
      }
      if (cr.canDelete && cr.postNumber > 1) {
        this.floorMenuRow('Trash', '删除回复', '#EF4444', () => {
          this.openChildMoreMenuId = 0;
          this.onDeletePost(cr);
        })
      }
    }
    .width(164)
    .padding({ top: 6, bottom: 6 })
  }

  @Builder
  private renderFloorActionButtons() {
    Row({ space: 0 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.post.myReactionId.length > 0 && this.post.myReactionId !== 'heart') {
          PostReactionGlyph({
            reactionId: this.post.myReactionId,
            sizeVp: 18,
            active: true,
            palette: this.palette
          })
        } else {
          LinDoIcon({
            name: this.post.likedByMe || this.post.myReactionId.length > 0 ? 'HeartFilled' : 'Heart',
            sizeVp: 19,
            color: !this.canReactToPost() ? this.palette.inkTertiary :
              (this.post.likedByMe || this.post.myReactionId.length > 0 ? '#E11D48' :
                (this.showReactionPicker ? this.palette.brandGold : this.palette.inkSecondary))
          })
        }
      }
      .width(this.footerActionButtonWidth())
      .height(44)
      .accessibilityText(!this.canReactToPost() ? this.reactionBlockedToast() :
        (this.post.likedByMe || this.post.myReactionId.length > 0 ? '取消表态' : '点赞，长按选择表情'))
      .opacity(this.canReactToPost() ? 1.0 : 0.36)
      .scale({ x: this.likeBounceScale, y: this.likeBounceScale })
      .onClick(() => {
        if (this.showReactionPicker) {
          this.showReactionPicker = false;
          return;
        }
        if (!this.canReactToPost()) {
          this.onToast(this.reactionBlockedToast());
          return;
        }
        this.triggerLikeBounce();
        this.onToggleLike(this.post, this.post.myReactionId.length > 0 ? this.post.myReactionId : 'heart');
      })
      .gesture(
        LongPressGesture({ repeat: false })
          .onAction(() => {
            this.toggleReactionPicker();
          })
      )

      if (this.canShowBoostAction()) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'BoostRocket',
            sizeVp: 19,
            color: this.showBoostComposer ? this.palette.accent : this.palette.inkSecondary
          })
        }
        .width(this.footerActionButtonWidth())
        .height(44)
        .accessibilityText('小火箭 Boost')
        .onClick(() => {
          this.showBoostComposer = !this.showBoostComposer;
          if (!this.showBoostComposer) {
            this.showBoostEmojiBar = false;
          } else {
            this.showReactionPicker = false;
          }
        })
      }

      if (this.post.bookmarked && this.post.postNumber > 1) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'BookmarkFilled',
            sizeVp: 16,
            color: this.palette.brandGold
          })
        }
        .width(34)
        .height(44)
        .accessibilityText('编辑收藏')
        .onClick(() => {
          this.onOpenBookmarkReminder(this.post);
        })
      }

      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({
          name: this.copiedContentFeedback ? 'Check' : 'Copy',
          sizeVp: 17.5,
          color: this.copiedContentFeedback || this.showCopyContentMenu ? this.palette.brandGold : this.palette.inkSecondary
        })
      }
      .width(this.footerActionButtonWidth())
      .height(44)
      .accessibilityText('复制楼层内容')
      .bindPopup(this.showCopyContentMenu, {
        builder: this.floorCopyContentMenu(),
        placement: Placement.Top,
        enableArrow: false,
        popupColor: useImmersiveGlass(this.palette.isLightweight) ? undefined : this.palette.cardSurface,
        systemMaterial: this.showCopyContentMenu ?
          immersiveMaterial(this.palette, 'popup') : undefined,
        onStateChange: (ev) => {
          if (!ev.isVisible) {
            this.showCopyContentMenu = false;
          }
        }
      })
      .onClick(() => {
        this.showMoreActions = false;
        this.showCopyContentMenu = !this.showCopyContentMenu;
      })

      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({
          name: this.copiedFloorLink ? 'Check' : 'MoreHoriz',
          sizeVp: 19,
          color: this.copiedFloorLink || this.showMoreActions ? this.palette.brandGold : this.palette.inkSecondary
        })
      }
      .width(this.footerActionButtonWidth())
      .height(44)
      .accessibilityText('更多操作')
      .bindPopup(this.showMoreActions, {
        builder: this.floorMoreMenu(),
        placement: Placement.Top,
        enableArrow: false,
        popupColor: useImmersiveGlass(this.palette.isLightweight) ? undefined : this.palette.cardSurface,
        systemMaterial: this.showMoreActions ?
          immersiveMaterial(this.palette, 'popup') : undefined,
        onStateChange: (ev) => {
          if (!ev.isVisible) {
            this.showMoreActions = false;
          }
        }
      })
      .onClick(() => {
        this.showCopyContentMenu = false;
        this.showMoreActions = !this.showMoreActions;
      })

      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({
          name: 'Reply',
          sizeVp: 18.5,
          color: this.palette.inkSecondary
        })
      }
      .width(this.footerActionButtonWidth())
      .height(44)
      .opacity(this.canReplyInTopic() ? 1 : 0.38)
      .enabled(this.canReplyInTopic())
      .accessibilityText(this.canReplyInTopic() ? '回复本楼' : '当前话题不可回复')
      .onClick(() => {
        this.onReplyFloor(this.post, '');
      })
    }
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private floorMenuRow(iconName: string, label: string, color: string, onTap: () => void) {
    Row({ space: 10 }) {
      LinDoIcon({ name: iconName, sizeVp: 15.5, color: color })
      Text(label)
        .fontSize(13.5)
        .fontColor(color)
        .maxLines(1)
    }
    .width('100%')
    .height(38)
    .padding({ left: 12, right: 12 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  private floorMoreMenu() {
    Column({ space: 2 }) {
      if (this.canReactToPost()) {
        this.floorMenuRow('Smile', '表情表态', this.palette.inkPrimary, () => {
          this.showMoreActions = false;
          this.toggleReactionPicker();
        })
      }
      if (this.canReplyInTopic()) {
        this.floorMenuRow('Quote', '引用此楼', this.palette.inkPrimary, () => {
          this.showMoreActions = false;
          const quoteMd: string = buildDiscourseQuote(
            this.post.username,
            this.post.postNumber,
            this.topicId,
            this.post.cookedHtml
          );
          this.onReplyFloor(this.post, quoteMd);
        })
      }
      if (this.isLoggedIn) {
        this.floorMenuRow(
          this.post.bookmarked ? 'BookmarkFilled' : 'Bookmark',
          this.post.bookmarked ? '编辑书签' : '收藏本楼',
          this.post.bookmarked ? this.palette.brandGold : this.palette.inkPrimary,
          () => {
            this.showMoreActions = false;
            this.onOpenBookmarkReminder(this.post);
          }
        )
      }
      if (this.displayReactions().length > 0) {
        this.floorMenuRow('Users', '查看表态成员', this.palette.inkPrimary, () => {
          this.showMoreActions = false;
          this.onInspectReactionUsers(this.post);
        })
      }
      if (this.post.version > 1) {
        this.floorMenuRow('HistoryClock', '编辑历史 (v' + this.post.version.toString() + ')', this.palette.inkPrimary, () => {
          this.showMoreActions = false;
          this.onInspectRevisions(this.post);
        })
      }
      this.floorMenuRow('Copy', '复制纯文本', this.palette.inkPrimary, () => {
        this.showMoreActions = false;
        this.copyPostBody(this.post, false, true);
      })
      this.floorMenuRow('FileText', '复制 Markdown', this.palette.inkPrimary, () => {
        this.showMoreActions = false;
        this.copyPostBody(this.post, true, true);
      })
      this.floorMenuRow('Link', '复制楼层链接', this.palette.inkPrimary, () => {
        this.showMoreActions = false;
        this.copyFloorLink();
      })
      if (this.post.canAcceptAnswer && this.post.postNumber > 1) {
        this.floorMenuRow(
          this.post.isAcceptedAnswer ? 'CheckCircleFilled' : 'CheckCircle',
          this.post.isAcceptedAnswer ? '取消采纳解答' : '采纳最佳解答',
          this.post.isAcceptedAnswer ? '#10B981' : this.palette.inkPrimary,
          () => {
            this.showMoreActions = false;
            this.onToggleAcceptAnswer(this.post);
          }
        )
      }
      if (this.post.canEdit) {
        this.floorMenuRow('Edit', this.post.postNumber === 1 ? '编辑话题' : '编辑评论', this.palette.inkPrimary, () => {
          this.showMoreActions = false;
          this.onEditPost(this.post);
        })
      }
      if (this.isLoggedIn && !this.isOwnerAuthor()) {
        this.floorMenuRow('Flag', '举报此楼', '#D97706', () => {
          this.showMoreActions = false;
          this.onFlagPost(this.post);
        })
      }
      if (this.post.canDelete && this.post.postNumber > 1) {
        this.floorMenuRow('Trash', '删除评论', '#EF4444', () => {
          this.showMoreActions = false;
          this.onDeletePost(this.post);
        })
      }
    }
    .width(176)
    .padding({ top: 6, bottom: 6 })
  }
}
