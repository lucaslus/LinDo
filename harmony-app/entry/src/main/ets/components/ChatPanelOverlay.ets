// @contract
// Owned state:    chat panel draft/channel scroll state
// Inputs/Events:  DirectChatUnread, DiscourseClient
// Forbidden:      dropping expectedSession on chat sends
// Log tag:        [harmony.chat_panel]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { RefreshActionIcon } from '../ui/RefreshActionIcon';
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import {
  areChatMessagesGrouped,
  ChatAttachment,
  ChatChannel,
  ChatMessage,
  ChatQuote,
  ChatRuntimeStore,
  DirectChatSnapshot,
  formatChatTime
} from '../core/network/DirectChatUnread';
import { blendSurface, DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_APP_IN_FOREGROUND } from '../entryability/EntryAbility';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  chatBottomInsetVp,
  BackNavigationBridge,
  HARMONY_LIST_CACHED_COUNT,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_REFRESH_OFFSET_VP,
  HARMONY_REFRESH_PULL_DOWN_RATIO
} from '../ui/layout/LayoutMetrics';
import {
  ChatDisplaySpan,
  ChatFormatBar,
  ChatToolMode,
  ChatToolSheet,
  parseChatDisplaySpans
} from '../ui/ChatComposerToolsSheet';
import { APP_STORAGE_EMOJI_CATALOG_VERSION } from '../core/site/LinuxDoEmojiCatalog';
import { EchImageCache, ImageRequest, ImageLoadOutcome } from '../core/network/EchImageCache';
import { EchImage } from './EchImage';
import { LinDoIcon } from './LinDoIcon';
import { SmartAvatar } from './SmartAvatar';

type ChatRoomTask = 'NONE' | 'OPEN' | 'REFRESH' | 'EARLIER' | 'SEND' | 'READ';

const CHAT_DIRECTORY_FILTERS: string[] = ['全部', '私聊', '频道', '未读'];
const LIVE_POLL_STEPS_MS: number[] = [15000, 20000, 30000, 45000, 60000];

class PendingChatUploadPayload {
  name: string;
  mime: string;
  bytes: Uint8Array;

  constructor(name: string, mime: string, bytes: Uint8Array) {
    this.name = name;
    this.mime = mime;
    this.bytes = bytes;
  }
}

@Component
struct ChatMessageText {
  @Prop @Watch('rebuild') raw: string = '';
  @Prop @Watch('rebuild') rich: boolean = false;
  @Prop textSizeFp: number = 15;
  @Prop lineVp: number = 22;
  @Prop singleLine: boolean = false;
  @Prop medium: boolean = false;
  @Prop color: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) @Watch('onCatalogChange') private version: number = 0;
  @State private spans: ChatDisplaySpan[] = [];
  @State private images: Map<string, string> = new Map<string, string>();
  private emojiRequests: Set<ImageRequest> = new Set<ImageRequest>();
  private resumeEmojis: boolean = false;

  private cancelEmojiRequests(): void {
    for (const ticket of this.emojiRequests) {
      ticket.cancel();
    }
    this.emojiRequests.clear();
  }

  private generation: number = 0;
  onOpenUrl: (url: string) => void = () => {};

  aboutToAppear(): void {
    this.rebuild();
  }

  aboutToDisappear(): void {
    this.generation += 1;
    this.cancelEmojiRequests();
  }

  private onCatalogChange(): void {
    if (this.raw.includes(':')) {
      this.rebuild();
    }
  }

  private rebuild(): void {
    this.cancelEmojiRequests();
    this.generation++;
    this.spans = parseChatDisplaySpans(this.raw, this.rich);
    this.images = new Map<string, string>();
    this.loadEmojis();
  }

  private loadEmojis(): void {
    this.resumeEmojis = false;
    const pending: Set<string> = new Set<string>();
    for (let i = 0; i < this.spans.length; i++) {
      const url: string = this.spans[i].emojiUrl;
      if (url.length === 0 || this.images.has(url) || pending.has(url)) {
        continue;
      }
      pending.add(url);
      const ticket = EchImageCache.request(url);
      this.emojiRequests.add(ticket);
      ticket.result.then((result: ImageLoadOutcome) => {
        if (this.emojiRequests.has(ticket) && result.uri.length > 0) {
          this.images.set(url, result.uri);
        }
      }).catch(() => {
        // Preserve the original shortcode when an image cannot be loaded.
      }).finally(() => {
        this.emojiRequests.delete(ticket);
      });
    }
  }

  handleEmojiVisibilityChanged(visible: boolean): void {
    if (!visible && this.emojiRequests.size > 0) {
      this.resumeEmojis = true;
      this.cancelEmojiRequests();
    } else if (visible && this.resumeEmojis) {
      this.loadEmojis();
    }
  }

  build() {
    Text() {
      ForEach(this.spans, (sp: ChatDisplaySpan) => {
        if (sp.emojiUrl.length > 0 && this.images.has(sp.emojiUrl)) {
          ImageSpan(this.images.get(sp.emojiUrl) ?? '')
            .width(1.25 * this.textSizeFp)
            .height(1.25 * this.textSizeFp)
            .verticalAlign(ImageSpanAlignment.CENTER)
        } else if (sp.linkUrl.length > 0) {
          Span(sp.text)
            .fontSize(this.textSizeFp)
            .fontColor(this.palette.accent)
            .decoration({ type: TextDecorationType.Underline, color: this.palette.accent })
            .onClick(() => { this.onOpenUrl(sp.linkUrl); })
        } else if (sp.code) {
          Span(' ' + sp.text + ' ')
            .fontSize(this.textSizeFp * 0.92)
            .fontFamily('monospace')
            .fontColor(this.palette.inkPrimary)
            .textBackgroundStyle({ color: withHexAlpha(this.palette.inkPrimary, this.palette.isDark ? '22' : '12'), radius: 4 })
        } else {
          Span(sp.text)
            .fontSize(this.textSizeFp)
            .fontWeight(sp.bold ? FontWeight.Bold : (this.medium ? FontWeight.Medium : FontWeight.Normal))
            .fontStyle(sp.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontColor(sp.strikethrough ? this.palette.inkSecondary : this.color)
            .decoration({
              type: sp.strikethrough ? TextDecorationType.LineThrough : TextDecorationType.None,
              color: this.palette.inkSecondary
            })
        }
      }, (_sp: ChatDisplaySpan, idx: number) => this.generation.toString() + '_' + idx.toString())
    }
    .onVisibleAreaChange([0], (visible: boolean) => {
      this.handleEmojiVisibilityChanged(visible);
    })
    .lineHeight(this.lineVp)
    .maxLines(this.singleLine ? 1 : undefined)
    .textOverflow({ overflow: this.singleLine ? TextOverflow.Ellipsis : TextOverflow.Clip })
  }
}

@Component
struct ChatMarkBadge {
  @Prop title: string = '';
  @Prop isPublicChannel: boolean = false;
  @Prop avatarTemplate: string = '';
  @Prop sizeVp: number = 40;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  private resolvedAvatar(): string {
    if (this.isPublicChannel) {
      return '';
    }
    if (this.avatarTemplate.trim().length > 0) {
      return this.avatarTemplate.trim();
    }
    return DiscourseClient.getCachedUserAvatar(this.title);
  }

  private fallbackLetter(): string {
    const clean: string = this.title.trim().replace(/^[@＠]+/, '').trim();
    if (clean.length === 0) {
      return '?';
    }
    return clean.charAt(0).toUpperCase();
  }

  build() {
    if (!this.isPublicChannel && this.resolvedAvatar().length > 0) {
      SmartAvatar({
        avatarTemplate: this.resolvedAvatar(),
        username: this.title,
        sizeVp: this.sizeVp,
        palette: this.palette
      })
    } else {
      Stack({ alignContent: Alignment.Center }) {
        if (this.isPublicChannel) {
          LinDoIcon({
            name: 'MessageCircle',
            sizeVp: Math.round(this.sizeVp * 0.50),
            color: this.palette.inkSecondary
          })
        } else {
          Text(this.fallbackLetter())
            .fontSize(Math.round(this.sizeVp * 0.40))
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .maxLines(1)
        }
      }
      .width(this.sizeVp)
      .height(this.sizeVp)
      .borderRadius(this.sizeVp / 2)
      .backgroundColor(this.isPublicChannel ? this.palette.subtleSurface : this.palette.activeChipBg)
    }
  }
}

@Component
struct ChatQuoteInlineCard {
  @Prop quoteAuthor: string = '';
  @Prop quoteText: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop clickable: boolean = false;
  onJump: () => void = () => {};

  build() {
    Row({ space: 0 }) {
      Column()
        .width(2)
        .height(46)
        .borderRadius(1.5)
        .backgroundColor(this.palette.brandGold)

      Column() {
        Text(this.quoteAuthor)
          .fontSize(13)
          .fontWeight(600)
          .lineHeight(18)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        ChatMessageText({
          raw: this.quoteText,
          textSizeFp: 13,
          lineVp: 18,
          singleLine: true,
          color: this.palette.inkSecondary,
          palette: this.palette
        })
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
      .constraintSize({ maxWidth: 280 })
    }
    .borderRadius(4)
    .backgroundColor(withHexAlpha(this.palette.inkPrimary, '0B'))
    .onClick(() => {
      if (this.clickable) {
        this.onJump();
      }
    })
  }
}

// 内容区已扣除列表边距，预留另一侧头像及间距。分栏时不使用整屏宽度。
export function chatBubbleLimit(listWidth: number): number {
  const content: number = Math.max(0, listWidth - 14 - 16);
  return Math.max(0, Math.min(520, content * 0.82, content - 45));
}

@Component
struct ChatMessageBubbleItem {
  @Prop message: ChatMessage = new ChatMessage(0, '', '', '');
  @Prop isSelf: boolean = false;
  @Prop grouped: boolean = false;
  @Prop showTimeGroupMarker: boolean = false;
  @Prop timeGroupLabel: string = '';
  @Prop showAuthorHeader: boolean = false;
  @Prop peerFallbackAvatar: string = '';
  @Prop highlighted: boolean = false;
  @Prop chatRich: boolean = true;
  @Prop maxBubbleVp: number = 300;
  @Prop fontScale: number = 1.0;
  @Prop enableAnimations: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop canJumpToQuote: boolean = false;

  onReply: () => void = () => {};
  onOpenMessageMenu: () => void = () => {};
  onTapAuthor: (username: string, avatar: string) => void = () => {};
  onJumpQuote: (quoteId: number) => void = () => {};
  onOpenImageLightbox: (imageUrl: string) => void = () => {};
  onOpenUrl: (url: string) => void = () => {};

  @State private swipeOffsetVp: number = 0;

  private bubbleFillColor(): string {
    if (this.isSelf) {
      if (this.palette.isLightweight) {
        return this.palette.tonalPill;
      }
      return this.palette.isDark
        ? blendSurface(this.palette.tonalPill, this.palette.activeChipBg, 0.16)
        : blendSurface(this.palette.subtleSurface, this.palette.activeChipBg, 0.24);
    }
    return this.palette.isDark || this.palette.isLightweight ? this.palette.subtleSurface : this.palette.elevatedCardSurface;
  }

  private resolvedAuthorAvatar(): string {
    if (this.message.avatar.length > 0) {
      return this.message.avatar;
    }
    return this.peerFallbackAvatar;
  }

  build() {
    Column({ space: 0 }) {
      if (this.showTimeGroupMarker && this.timeGroupLabel.length > 0) {
        Row() {
          Text(this.timeGroupLabel)
            .fontSize(11.5)
            .lineHeight(16)
            .fontColor(this.palette.inkTertiary)
            .padding({ left: 10, right: 10, top: 2.5, bottom: 2.5 })
            .borderRadius(10)
            .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'B8'))
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 14, bottom: 2 })
        .alignItems(VerticalAlign.Center)
      }

      Stack({ alignContent: Alignment.End }) {
        if (this.swipeOffsetVp < -12) {
          Row() {
            LinDoIcon({ name: 'Reply', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .padding({ right: 8 })
        }

        Row({ space: 0 }) {
          if (!this.isSelf) {
            if (!this.grouped) {
              Stack() {
                ChatMarkBadge({
                  title: this.message.author,
                  isPublicChannel: false,
                  avatarTemplate: this.resolvedAuthorAvatar(),
                  sizeVp: 34,
                  palette: this.palette
                })
              }
              .width(34)
              .height(34)
              .onClick(() => {
                this.onTapAuthor(this.message.author, this.resolvedAuthorAvatar());
              })
            } else {
              Column().width(34).height(1)
            }
            Column().width(8).height(1)
          }

          Column({ space: 4 }) {
            if (!this.isSelf && !this.grouped && this.showAuthorHeader) {
              Text(this.message.author)
                .fontSize(13 * this.fontScale)
                .fontWeight(600)
                .lineHeight(18 * this.fontScale)
                .fontColor(this.palette.inkPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }

            if (this.message.quote !== null) {
              ChatQuoteInlineCard({
                quoteAuthor: this.message.quote.author,
                quoteText: this.message.quote.text,
                palette: this.palette,
                clickable: this.canJumpToQuote,
                onJump: () => {
                  if (this.message.quote !== null) {
                    this.onJumpQuote(this.message.quote.id);
                  }
                }
              })
            }

            if (this.message.attachments.length > 0) {
              Column({ space: 6 }) {
                ForEach(this.message.attachments, (att: ChatAttachment) => {
                  if (att.isImage()) {
                    Column({ space: 0 }) {
                      EchImage({
                        url: att.previewUrl(),
                        fallbackUrl: att.url,
                        imgWidth: Math.max(1, Math.min(196, this.maxBubbleVp - 24)),
                        imgHeight: 142,
                        radiusVp: 8,
                        fit: ImageFit.Contain,
                        placeholderBg: this.palette.subtleSurface,
                        showLoadingIcon: true,
                        enableAnimations: this.enableAnimations,
                        isDarkSurface: this.palette.isDark
                      })
                      Row({ space: 5 }) {
                        LinDoIcon({ name: 'Paperclip', sizeVp: 12.5, color: this.palette.inkSecondary })
                        Text(att.name)
                          .fontSize(11.5)
                          .fontColor(this.palette.inkSecondary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: Math.max(1, Math.min(168, this.maxBubbleVp - 58)) })
                      }
                      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                      .alignItems(VerticalAlign.Center)
                    }
                    .borderRadius(8)
                    .backgroundColor(this.palette.subtleSurface)
                    .border({ width: 0.5, color: this.palette.hairline })
                    .clip(true)
                    .onClick(() => {
                      this.onOpenImageLightbox(att.url);
                    })
                  } else {
                    Row({ space: 6 }) {
                      LinDoIcon({ name: 'Paperclip', sizeVp: 14.5, color: this.palette.accent })
                      Text(att.name)
                        .fontSize(13)
                        .fontColor(this.palette.inkPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: Math.max(1, this.maxBubbleVp - 62) })
                    }
                    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                    .borderRadius(8)
                    .backgroundColor(withHexAlpha(this.palette.inkPrimary, '0D'))
                    .border({ width: 0.5, color: this.palette.hairline })
                    .onClick(() => {
                      this.onOpenUrl(att.url);
                    })
                  }
                }, (att: ChatAttachment) => att.id.toString())
              }
              .alignItems(HorizontalAlign.Start)
            }

            if (this.message.text.trim().length > 0) {
              Row() {
                ChatMessageText({
                  raw: this.message.text,
                  rich: this.chatRich,
                  textSizeFp: 15 * this.fontScale,
                  lineVp: 22 * this.fontScale,
                  color: this.palette.inkBody,
                  palette: this.palette,
                  onOpenUrl: (url: string) => { this.onOpenUrl(url); }
                })
                  .flexShrink(1)
              }
              .alignItems(VerticalAlign.Bottom)
              .constraintSize({ maxWidth: Math.max(0, this.maxBubbleVp - 24) })
            }
          }
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ maxWidth: this.maxBubbleVp })
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius({
            topLeft: this.isSelf ? (this.palette.isLightweight ? 4 : 13) : (this.palette.isLightweight ? 2 : 4),
            topRight: this.isSelf ? (this.palette.isLightweight ? 2 : 4) : (this.palette.isLightweight ? 4 : 13),
            bottomLeft: this.palette.isLightweight ? 4 : 13,
            bottomRight: this.palette.isLightweight ? 4 : 13
          })
          .backgroundColor(this.bubbleFillColor())
          .border({
            width: this.highlighted ? 1.5 : 0,
            color: this.highlighted ? this.palette.accent : (this.isSelf ? Color.Transparent : this.palette.hairline)
          })
          .gesture(
            GestureGroup(
              GestureMode.Exclusive,
              TapGesture({ count: 2 }).onAction(() => {
                this.onReply();
              }),
              LongPressGesture({ repeat: false, duration: 420 }).onAction(() => {
                this.onOpenMessageMenu();
              }),
              PanGesture({ direction: PanDirection.Horizontal, distance: 8 })
                .onActionUpdate((event: GestureEvent) => {
                  const clamped: number = Math.max(-60, Math.min(0, event.offsetX));
                  this.swipeOffsetVp = clamped;
                })
                .onActionEnd(() => {
                  const shouldReply: boolean = this.swipeOffsetVp <= -48;
                  this.swipeOffsetVp = 0;
                  if (shouldReply) {
                    this.onReply();
                  }
                })
                .onActionCancel(() => {
                  this.swipeOffsetVp = 0;
                })
            )
          )
        }
        .width('100%')
        .justifyContent(this.isSelf ? FlexAlign.End : FlexAlign.Start)
        .alignItems(VerticalAlign.Top)
        .translate({ x: this.swipeOffsetVp, y: 0 })
      }
      .width('100%')
      .padding({ top: this.grouped ? 4 : 13 })
    }
    .width('100%')
  }
}

/**
 * 1:1 复刻 Android `ChatPanel.kt` + `CommunityPanelState` 原生聊天全屏页面：
 * - 目录视图（`社区聊天`）：搜索私聊/频道、`全部 / 私聊 / 频道 / 未读` 分段、骨架占位、草稿标记、未读计数徽章与顶部「网页版」直达；
 * - 房间视图：消息时间线、加载更早消息、日期分隔条、5 分钟同作者分组、引用跳转高亮、图片/文件上传与灯箱预览、左滑/双击/长按回复复制、
 *   后台 `15s..60s` 退避静默同步、`450ms` 可见自动已读上报，以及完整聊天工具栏与底部扩展面板。
 */
@Component
export struct ChatPanelOverlay {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop windowWidthVp: number = 390;
  @State private roomListWidth: number = 0;
  @Prop @Watch('onRoomVisibilityChanged') covered: boolean = false;
  @Prop @Watch('onAccountContextChanged') currentUserId: number = 0;
  @Prop @Watch('onAccountContextChanged') currentUsername: string = '';
  @Prop @Watch('onActiveChannelIdChanged') activeChannelId: number = 0;
  @Prop peerHintUsername: string = '';
  @Prop @Watch('onVerifyRestoreChanged') verifyRestoreSignal: number = 0;
  @Prop @Watch('onNudgeSignalChanged') nudgeSignal: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop embeddedDirectoryMode: boolean = false;
  @Prop @Watch('onExternalFilterChanged') externalFilter: string = '';
  @Prop @Watch('onDirectoryRefreshSignalChanged') directoryRefreshSignal: number = 0;

  onChangeChannel: (channelId: number) => void = () => {};
  onDirectoryStateChanged: (loading: boolean, failed: boolean) => void = () => {};
  onClose: () => void = () => {};
  onOpenWebChat: (url: string) => void = () => {};
  onTriggerVerify: () => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onOpenLightbox: (urls: string[], index: number) => void = () => {};
  onOpenUrl: (url: string) => void = () => {};
  onUnreadChanged: (count: number) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @StorageProp(APP_STORAGE_APP_IN_FOREGROUND) @Watch('onForegroundChanged') private appInForeground: boolean = true;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) @Watch('onKeyboardHeightChanged') private keyboardHeightVp: number = 0;

  // Directory states
  @State private channels: ChatChannel[] = [];
  @State private channelsInitialized: boolean = false;
  @State @Watch('emitDirectoryState') private directoryLoading: boolean = false;
  @State private directoryPullRefreshing: boolean = false;
  @State @Watch('emitDirectoryState') private directoryFailed: boolean = false;
  @State private directoryChallenge: boolean = false;
  @State private directoryError: string = '';
  @State private searchQuery: string = '';
  @State private activeFilter: string = '全部';
  @State private storeVersionTick: number = 0;

  // Room states
  @State private roomMessages: ChatMessage[] = [];
  @State private roomReady: boolean = false;
  @State private roomHasEarlier: boolean = false;
  @State private roomTask: ChatRoomTask = 'NONE';
  @State private roomNotice: string = '';
  @State private roomLastFailure: ChatRoomTask = 'NONE';
  @State private roomVerifyRequired: boolean = false;
  @State private unseenRemoteId: number = 0;
  @State private atLatestMessage: boolean = true;
  @State private highlightedMessageId: number = 0;
  @State private draftText: string = '';
  @State private replyQuote: ChatQuote | null = null;
  @State private pendingAttachment: ChatAttachment | null = null;
  @State @Watch('onRoomVisibilityChanged') private uploadingFile: boolean = false;
  @State private uploadError: string = '';
  @State private uploadVerifyRequired: boolean = false;
  @State private hasRetryableUpload: boolean = false;
  @State private chatRich: boolean = true;
  @State private chatBar: boolean = false;
  @State @Watch('onRoomVisibilityChanged') private toolMode: ChatToolMode = 'none';
  @State @Watch('onRoomVisibilityChanged') private showRoomMoreMenu: boolean = false;
  @State @Watch('onRoomVisibilityChanged') private activePersonMenuUser: string = '';
  @State private activePersonMenuAvatar: string = '';
  @State @Watch('onRoomVisibilityChanged') private activeMessageMenu: ChatMessage | null = null;

  private roomListScroller: ListScroller = new ListScroller();
  private directoryListScroller: ListScroller = new ListScroller();
  private pendingUploadPayload: PendingChatUploadPayload | null = null;
  private backInterceptorId: number = 0;
  private disposed: boolean = false;
  private roomEpoch: number = 0;
  private directoryReqSeq: number = 0;
  private mutationGen: number = 0;
  private bgSyncInFlight: boolean = false;
  private livePollTimerId: number = -1;
  private autoReadTimerId: number = -1;
  private autoReadKey: string = '';
  private autoReadAttempts: number = 0;
  private autoReadRetryAt: number = 0;
  private roomListHeight: number = 0;
  private roomScrolling: boolean = false;
  private scrollEpoch: number = 0;
  private highlightClearTimerId: number = -1;
  private liveActiveUntilMs: number = 0;
  private liveIdlePolls: number = 0;
  private liveRetryAtMs: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    ChatRuntimeStore.ensureOwner(this.currentUsername);
    this.searchQuery = ChatRuntimeStore.search;
    if (this.externalFilter.length > 0) {
      this.activeFilter = this.externalFilter;
      ChatRuntimeStore.filter = this.externalFilter;
    } else {
      this.activeFilter = ChatRuntimeStore.filter;
    }
    this.chatRich = true;
    this.chatBar = ChatRuntimeStore.chatBar;
    if (ChatRuntimeStore.channels !== null) {
      this.channels = ChatRuntimeStore.channels;
      this.channelsInitialized = true;
    }
    if (!this.embeddedDirectoryMode) {
      this.backInterceptorId = BackNavigationBridge.register((): boolean => this.handleInternalBack(), 52);
    }
    if (!ChatRuntimeStore.hasFreshSnapshot(this.currentUsername, 30000)) {
      this.loadDirectorySnapshot(false);
    } else {
      this.syncChannelsFromStore();
    }
    if (!this.embeddedDirectoryMode && this.activeChannelId > 0) {
      this.enterRoom(this.activeChannelId);
    }
    this.emitDirectoryState();
  }

  private onAccountContextChanged(): void {
    this.directoryReqSeq += 1;
    ChatRuntimeStore.ensureOwner(this.currentUsername);
    this.directoryLoading = false;
    this.directoryPullRefreshing = false;
    this.directoryFailed = false;
    this.directoryChallenge = false;
    this.directoryError = '';
    this.syncChannelsFromStore();
    if (
      !this.disposed &&
      this.currentUserId > 0 &&
      this.currentUsername.trim().length > 0 &&
      !ChatRuntimeStore.hasFreshSnapshot(this.currentUsername, 30000)
    ) {
      this.loadDirectorySnapshot(false);
    }
  }

  private onExternalFilterChanged(): void {
    if (this.externalFilter.length > 0 && this.externalFilter !== this.activeFilter) {
      this.activeFilter = this.externalFilter;
      ChatRuntimeStore.filter = this.externalFilter;
      try {
        this.directoryListScroller.scrollEdge(Edge.Top);
      } catch (_err) {
        // scroller not attached yet
      }
    }
  }

  private onDirectoryRefreshSignalChanged(): void {
    if (this.directoryRefreshSignal > 0 && this.embeddedDirectoryMode) {
      this.loadDirectorySnapshot(true);
    }
  }

  private emitDirectoryState(): void {
    this.onDirectoryStateChanged(this.directoryLoading, this.directoryFailed);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.roomEpoch += 1;
    this.directoryReqSeq += 1;
    this.onDirectoryStateChanged(false, false);
    if (this.backInterceptorId > 0) {
      BackNavigationBridge.unregister(this.backInterceptorId);
      this.backInterceptorId = 0;
    }
    this.clearLivePollTimer();
    this.clearAutoReadTimer();
    this.clearHighlightTimer();
  }

  private handleInternalBack(): boolean {
    if (this.roomTask === 'SEND' || this.roomTask === 'READ') {
      return true;
    }
    if (this.toolMode !== 'none') {
      if (this.toolMode !== 'menu') {
        this.toolMode = 'menu';
      } else {
        this.toolMode = 'none';
      }
      return true;
    }
    if (this.showRoomMoreMenu) {
      this.showRoomMoreMenu = false;
      return true;
    }
    if (this.activePersonMenuUser.length > 0) {
      this.activePersonMenuUser = '';
      return true;
    }
    if (this.activeMessageMenu !== null) {
      this.activeMessageMenu = null;
      return true;
    }
    return false;
  }

  private onForegroundChanged(): void {
    if (!this.appInForeground) {
      this.clearLivePollTimer();
      this.clearAutoReadTimer();
    } else if (this.activeChannelId > 0 && this.roomReady) {
      this.scheduleNextLivePoll();
      this.scheduleAutoMarkReadIfEligible();
    }
  }

  onActiveChannelIdChanged(): void {
    this.clearLivePollTimer();
    this.clearAutoReadTimer();
    this.clearHighlightTimer();
    this.toolMode = 'none';
    this.showRoomMoreMenu = false;
    this.activePersonMenuUser = '';
    this.activeMessageMenu = null;
    if (this.activeChannelId > 0) {
      this.enterRoom(this.activeChannelId);
    } else {
      this.roomEpoch += 1;
      this.roomTask = 'NONE';
      this.syncChannelsFromStore();
    }
  }

  onNudgeSignalChanged(): void {
    if (this.disposed || this.nudgeSignal <= 0 || !this.appInForeground) {
      return;
    }
    if (this.activeChannelId > 0 && this.roomReady) {
      this.liveIdlePolls = 0;
      this.liveActiveUntilMs = Math.max(this.liveActiveUntilMs, Date.now() + 60_000);
      this.scheduleNextLivePoll();
    } else if (this.activeChannelId <= 0 && !this.directoryLoading) {
      this.syncChannelsFromStore();
    }
  }

  onVerifyRestoreChanged(): void {
    if (this.disposed) {
      return;
    }
    if (this.activeChannelId <= 0) {
      if (this.directoryChallenge || !this.channelsInitialized || this.directoryFailed) {
        this.loadDirectorySnapshot(true);
      }
      return;
    }
    if (this.roomVerifyRequired) {
      this.roomVerifyRequired = false;
      if (this.roomReady) {
        this.roomNotice = '';
        this.roomLastFailure = 'NONE';
      } else {
        this.runRoomTask('OPEN');
      }
    }
    if (this.uploadVerifyRequired) {
      this.uploadVerifyRequired = false;
      const pendingName: string = this.pendingUploadPayload !== null
        ? ('「' + this.pendingUploadPayload.name + '」')
        : '';
      this.uploadError = '验证已完成，待传附件' + pendingName + '尚未上传，请点击重试上传或放弃附件';
    }
  }

  private clearLivePollTimer(): void {
    if (this.livePollTimerId >= 0) {
      clearTimeout(this.livePollTimerId);
      this.livePollTimerId = -1;
    }
  }

  private clearAutoReadTimer(): void {
    if (this.autoReadTimerId >= 0) {
      clearTimeout(this.autoReadTimerId);
      this.autoReadTimerId = -1;
    }
  }

  private clearHighlightTimer(): void {
    if (this.highlightClearTimerId >= 0) {
      clearTimeout(this.highlightClearTimerId);
      this.highlightClearTimerId = -1;
    }
  }

  private syncChannelsFromStore(): void {
    if (ChatRuntimeStore.channels !== null) {
      this.channels = ChatRuntimeStore.channels;
      this.channelsInitialized = true;
    } else {
      this.channels = [];
      this.channelsInitialized = false;
    }
    this.storeVersionTick += 1;
    if (!this.disposed && ChatRuntimeStore.getOwner() === this.currentUsername.trim().toLowerCase()) {
      this.onUnreadChanged(ChatRuntimeStore.directUnreadCount());
    }
  }

  private async loadDirectorySnapshot(isManual: boolean): Promise<void> {
    if (this.directoryLoading || this.currentUserId <= 0 || this.currentUsername.trim().length === 0) {
      this.directoryPullRefreshing = false;
      return;
    }
    const reqSeq: number = ++this.directoryReqSeq;
    const reqOwner: string = this.currentUsername.trim().toLowerCase();
    const reqSessionGen: number = ArkWebApiBridge.shared().getSessionGen();
    this.directoryLoading = true;
    if (isManual) {
      this.directoryError = '';
      this.directoryChallenge = false;
    }
    const res: ApiResult<DirectChatSnapshot> = await DiscourseClient.fetchDirectChatSnapshot(
      this.currentUserId,
      this.currentUsername,
      true
    );
    if (
      this.disposed ||
      reqSeq !== this.directoryReqSeq ||
      reqOwner !== this.currentUsername.trim().toLowerCase() ||
      reqSessionGen !== ArkWebApiBridge.shared().getSessionGen()
    ) {
      return;
    }
    this.directoryLoading = false;
    this.directoryPullRefreshing = false;
    if (res.ok && res.data !== null) {
      this.directoryFailed = false;
      this.directoryChallenge = false;
      this.directoryError = '';
      this.syncChannelsFromStore();
    } else {
      this.directoryFailed = true;
      this.directoryChallenge = res.challengeRequired;
      this.directoryError = res.errorMessage.length > 0 ? res.errorMessage : '暂时无法加载会话';
      ChatRuntimeStore.listFailed = true;
    }
  }

  private enterRoom(channelId: number): void {
    this.roomEpoch += 1;
    this.mutationGen += 1;
    this.bgSyncInFlight = false;
    if (this.peerHintUsername.trim().length > 0 && ChatRuntimeStore.findChannel(channelId) === null) {
      ChatRuntimeStore.upsertDirectChannel(
        this.currentUsername,
        channelId,
        this.peerHintUsername,
        DiscourseClient.getCachedUserAvatar(this.peerHintUsername)
      );
      this.syncChannelsFromStore();
    }
    this.roomMessages = [];
    this.roomReady = false;
    this.roomHasEarlier = false;
    this.roomTask = 'NONE';
    this.roomNotice = '';
    this.roomLastFailure = 'NONE';
    this.roomVerifyRequired = false;
    this.unseenRemoteId = 0;
    this.atLatestMessage = true;
    this.roomScrolling = false;
    this.scrollEpoch++;
    this.highlightedMessageId = 0;
    this.draftText = ChatRuntimeStore.drafts.get(channelId) ?? '';
    this.replyQuote = ChatRuntimeStore.replies.get(channelId) ?? null;
    this.pendingAttachment = ChatRuntimeStore.attachments.get(channelId) ?? null;
    this.uploadingFile = false;
    this.uploadError = '';
    this.uploadVerifyRequired = false;
    this.hasRetryableUpload = false;
    this.pendingUploadPayload = null;
    this.liveActiveUntilMs = Date.now() + 90000;
    this.liveIdlePolls = 0;
    this.liveRetryAtMs = 0;
    this.runRoomTask('OPEN');
  }

  private currentRoomChannel(): ChatChannel | null {
    const _tick: number = this.storeVersionTick;
    for (let i = 0; i < this.channels.length; i++) {
      if (this.channels[i].id === this.activeChannelId) {
        return this.channels[i];
      }
    }
    return ChatRuntimeStore.findChannel(this.activeChannelId);
  }

  private totalRoomListItems(): number {
    return (this.roomHasEarlier ? 1 : 0) + this.roomMessages.length;
  }

  private onKeyboardHeightChanged(): void {
    this.clearAutoReadTimer();
    if (this.appInForeground && !this.covered && this.activeChannelId > 0 && this.roomReady &&
      this.atLatestMessage && !this.roomScrolling && this.lastMessageVisible()) {
      this.scrollToLatestMessage(false, true);
    }
    this.scheduleAutoMarkReadIfEligible();
  }

  private scrollToLatestMessage(animated: boolean, follow: boolean = false): void {
    const scrollEpoch = this.scrollEpoch;
    // Appending changes the last index before scrolling. Compare the viewport
    // offset with the pre-layout position so a user scroll wins during the delay.
    let originY = 0;
    if (follow) {
      try {
        originY = this.roomListScroller.currentOffset().yOffset;
      } catch (_) {
        return;
      }
    }
    const total: number = this.totalRoomListItems();
    if (total <= 0) {
      return;
    }
    const epoch: number = this.roomEpoch;
    setTimeout(() => {
      const lastIdx: number = this.totalRoomListItems() - 1;
      if (this.disposed || epoch !== this.roomEpoch || !this.appInForeground || this.activeChannelId <= 0 || lastIdx < 0) {
        return;
      }
      try {
        if (follow && (this.covered || this.roomScrolling || this.scrollEpoch !== scrollEpoch ||
          this.roomListScroller.currentOffset().yOffset < originY)) {
          if (animated && this.roomMessages.length > 0) {
            this.unseenRemoteId = this.roomMessages[this.roomMessages.length - 1].id;
          }
          return;
        }
        this.roomListScroller.scrollToIndex(lastIdx, animated && this.enableAnimations, ScrollAlign.END);
        this.unseenRemoteId = 0;
        this.updateRoomBottom();
      } catch (_err) {
        // Scroller not mounted yet
      }
    }, 24);
  }

  private jumpToMessageById(targetMsgId: number): void {
    let msgIdx: number = -1;
    for (let i = 0; i < this.roomMessages.length; i++) {
      if (this.roomMessages[i].id === targetMsgId) {
        msgIdx = i;
        break;
      }
    }
    if (msgIdx < 0) {
      return;
    }
    const listIdx: number = (this.roomHasEarlier ? 1 : 0) + msgIdx;
    try {
      this.roomListScroller.scrollToIndex(listIdx, this.enableAnimations, ScrollAlign.CENTER);
    } catch (_err) {
      // ignore
    }
    this.highlightedMessageId = targetMsgId;
    this.clearHighlightTimer();
    this.highlightClearTimerId = setTimeout(() => {
      this.highlightClearTimerId = -1;
      this.highlightedMessageId = 0;
    }, 1100);
  }

  private async runRoomTask(action: ChatRoomTask): Promise<void> {
    const chId: number = this.activeChannelId;
    if (chId <= 0 || this.roomTask !== 'NONE') {
      return;
    }
    const isWriting: boolean = action === 'SEND' || action === 'READ';
    const trimmedDraft: string = this.draftText.trim();
    if (isWriting) {
      if (!this.roomReady || this.uploadingFile) {
        return;
      }
      if (
        action === 'SEND' &&
        (this.uploadError.length > 0 || this.hasRetryableUpload || (trimmedDraft.length === 0 && this.pendingAttachment === null))
      ) {
        return;
      }
    }

    const epochSnap: number = this.roomEpoch;
    this.mutationGen += 1;
    this.roomTask = action;
    this.roomNotice = '';
    this.roomLastFailure = 'NONE';
    this.roomVerifyRequired = false;

    try {
      if (action === 'READ') {
        const session: number = ArkWebApiBridge.shared().getSessionGen();
        const owner: string = ChatRuntimeStore.getOwner();
        if (this.roomMessages.length === 0 || ChatRuntimeStore.pendingReads.get(chId) === session) {
          return;
        }
        const latestId: number = this.roomMessages[this.roomMessages.length - 1].id;
        const res: ApiResult<boolean> = await DiscourseClient.markChatChannelRead(chId, latestId);
        if (this.disposed || epochSnap !== this.roomEpoch || owner !== ChatRuntimeStore.getOwner() ||
          session !== ArkWebApiBridge.shared().getSessionGen()) {
          return;
        }
        if (res.ok) {
          ChatRuntimeStore.confirmRead(this.currentRoomChannel(), chId, latestId);
          this.syncChannelsFromStore();
          this.roomNotice = '已标记为已读';
        } else {
          this.roomLastFailure = 'READ';
          this.roomVerifyRequired = res.challengeRequired;
          this.roomNotice = '未能标为已读。' + res.errorMessage;
        }
        return;
      }

      if (action === 'SEND') {
        const quoteSnap: ChatQuote | null = this.replyQuote;
        const fileSnap: ChatAttachment | null = this.pendingAttachment;
        const res: ApiResult<number> = await DiscourseClient.sendChatMessage(
          chId,
          trimmedDraft,
          quoteSnap !== null ? quoteSnap.id : 0,
          fileSnap !== null ? fileSnap.id : 0
        );
        if (this.disposed || epochSnap !== this.roomEpoch) {
          return;
        }
        if (res.ok && res.data !== null && res.data > 0) {
          const sentId: number = res.data;
          ChatRuntimeStore.drafts.delete(chId);
          ChatRuntimeStore.replies.delete(chId);
          ChatRuntimeStore.attachments.delete(chId);
          this.draftText = '';
          this.replyQuote = null;
          this.pendingAttachment = null;
          const localAttachments: ChatAttachment[] = fileSnap !== null ? [fileSnap] : [];
          const localEcho: ChatMessage = new ChatMessage(
            sentId,
            this.currentUsername,
            trimmedDraft,
            new Date().toISOString(),
            DiscourseClient.getCachedUserAvatar(this.currentUsername),
            quoteSnap,
            localAttachments
          );
          ChatRuntimeStore.confirmRead(this.currentRoomChannel(), chId, sentId);
          ChatRuntimeStore.noteRoomLatest(chId, localEcho);
          this.syncChannelsFromStore();
          this.liveIdlePolls = 0;
          this.liveActiveUntilMs = Date.now() + 90000;
          this.unseenRemoteId = 0;
          let exists: boolean = false;
          for (let i = 0; i < this.roomMessages.length; i++) {
            if (this.roomMessages[i].id === sentId) {
              exists = true;
              break;
            }
          }
          if (!exists) {
            const nextMsgs: ChatMessage[] = this.roomMessages.concat([localEcho]);
            nextMsgs.sort((a: ChatMessage, b: ChatMessage): number => a.id - b.id);
            this.roomMessages = nextMsgs;
          }
          this.scrollToLatestMessage(true);
        } else {
          this.roomLastFailure = 'SEND';
          this.roomVerifyRequired = res.challengeRequired;
          this.roomNotice = '未确认发送，草稿已保留。请先刷新核对。' + res.errorMessage;
        }
        return;
      }

      // OPEN / REFRESH / EARLIER
      const previous: ChatMessage[] = this.roomMessages;
      const beforeId: number = (action === 'EARLIER' && previous.length > 0) ? previous[0].id : 0;
      const res: ApiResult<ChatMessage[]> = await DiscourseClient.fetchChatHistory(chId, beforeId, false);
      if (this.disposed || epochSnap !== this.roomEpoch) {
        return;
      }
      if (!res.ok || res.data === null) {
        this.roomLastFailure = action;
        this.roomVerifyRequired = res.challengeRequired;
        this.roomNotice = res.errorMessage.length > 0 ? res.errorMessage : '无法读取聊天记录';
        return;
      }
      const page: ChatMessage[] = res.data;
      const batch: ChatMessage[] = [];
      for (let i = 0; i < page.length; i++) {
        if (beforeId <= 0 || page[i].id < beforeId) {
          batch.push(page[i]);
        }
      }
      if (beforeId <= 0) {
        const firstId: number = batch.length > 0 ? batch[0].id : 0;
        let overlapIdx: number = -1;
        if (firstId > 0) {
          for (let i = 0; i < previous.length; i++) {
            if (previous[i].id === firstId) {
              overlapIdx = i;
              break;
            }
          }
        }
        const next: ChatMessage[] = overlapIdx >= 0
          ? previous.slice(0, overlapIdx).concat(batch)
          : batch;
        this.roomMessages = next;
        if (next.length > 0) {
          ChatRuntimeStore.noteRoomLatest(chId, next[next.length - 1]);
          this.syncChannelsFromStore();
        }
        if (overlapIdx < 0) {
          this.roomHasEarlier = batch.length >= 30;
        }
        this.unseenRemoteId = 0;
        this.liveIdlePolls = 0;
        this.liveActiveUntilMs = Date.now() + 90000;
        this.roomReady = true;
        this.scrollToLatestMessage(false);
        this.scheduleNextLivePoll();
      } else {
        const nextMore: boolean = page.length >= 30 && batch.length > 0;
        const anchorIdx: number = (nextMore ? 1 : 0) + batch.length;
        this.roomHasEarlier = nextMore;
        this.roomMessages = batch.concat(previous);
        this.roomReady = true;
        if (batch.length > 0) {
          setTimeout(() => {
            if (!this.disposed && epochSnap === this.roomEpoch) {
              try {
                this.roomListScroller.scrollToIndex(anchorIdx, false, ScrollAlign.START);
              } catch (_err) {
                // ignore
              }
            }
          }, 16);
        }
      }
    } finally {
      if (!this.disposed && epochSnap === this.roomEpoch) {
        this.roomTask = 'NONE';
        if (action === 'OPEN' || action === 'REFRESH') {
          this.scheduleAutoMarkReadIfEligible();
        }
      }
    }
  }

  private scheduleNextLivePoll(): void {
    this.clearLivePollTimer();
    if (this.disposed || !this.appInForeground || this.activeChannelId <= 0 || !this.roomReady) {
      return;
    }
    const now: number = Date.now();
    const stepIdx: number = Math.max(0, Math.min(LIVE_POLL_STEPS_MS.length - 1, this.liveIdlePolls));
    const baseDelay: number = now < this.liveActiveUntilMs ? 15000 : LIVE_POLL_STEPS_MS[stepIdx];
    const rateWait: number = Math.max(0, DiscourseClient.getServerRateLimitUntilMs() - now);
    const retryWait: number = Math.max(0, this.liveRetryAtMs - now);
    const waitMs: number = Math.max(baseDelay, retryWait, rateWait);
    const epochSnap: number = this.roomEpoch;
    this.livePollTimerId = setTimeout(() => {
      this.livePollTimerId = -1;
      if (this.disposed || epochSnap !== this.roomEpoch || !this.appInForeground || this.activeChannelId <= 0) {
        return;
      }
      this.syncLatestRoomSilently().then(() => {
        if (!this.disposed && epochSnap === this.roomEpoch && this.activeChannelId > 0) {
          this.scheduleNextLivePoll();
          this.scheduleAutoMarkReadIfEligible();
        }
      });
    }, waitMs);
  }

  private async syncLatestRoomSilently(): Promise<void> {
    const chId: number = this.activeChannelId;
    if (
      chId <= 0 ||
      !this.roomReady ||
      this.roomTask !== 'NONE' ||
      this.uploadingFile ||
      this.bgSyncInFlight ||
      this.roomVerifyRequired ||
      !this.appInForeground ||
      ArkWebApiBridge.shared().isBackgroundChallengeCooldownActive() ||
      DiscourseClient.getServerRateLimitUntilMs() > Date.now() ||
      Date.now() < this.liveRetryAtMs
    ) {
      return;
    }
    const epochSnap: number = this.roomEpoch;
    const genBefore: number = this.mutationGen;
    this.bgSyncInFlight = true;
    try {
      const res: ApiResult<ChatMessage[]> = await DiscourseClient.fetchChatHistory(chId, 0, true);
      if (this.disposed || epochSnap !== this.roomEpoch || this.roomTask !== 'NONE' || this.mutationGen !== genBefore) {
        return;
      }
      if (!res.ok || res.data === null) {
        this.liveRetryAtMs = Date.now() + (res.challengeRequired ? 120000 : 45000);
        return;
      }
      this.liveRetryAtMs = 0;
      const page: ChatMessage[] = res.data;
      const curLatest: number = this.roomMessages.length > 0 ? this.roomMessages[this.roomMessages.length - 1].id : 0;
      const pageLatest: number = page.length > 0 ? page[page.length - 1].id : 0;
      if (pageLatest > curLatest) {
        this.liveIdlePolls = 0;
        this.liveActiveUntilMs = Date.now() + 90000;
        ChatRuntimeStore.noteRoomLatest(chId, page[page.length - 1]);
        this.syncChannelsFromStore();
        if (!this.covered && !this.roomScrolling && this.atLatestMessage && this.lastMessageVisible()) {
          const firstId: number = page[0].id;
          let overlapIdx: number = -1;
          for (let i = 0; i < this.roomMessages.length; i++) {
            if (this.roomMessages[i].id === firstId) {
              overlapIdx = i;
              break;
            }
          }
          this.roomMessages = (this.roomMessages.length > 0 && overlapIdx >= 0)
            ? this.roomMessages.slice(0, overlapIdx).concat(page)
            : page;
          this.unseenRemoteId = 0;
          this.scrollToLatestMessage(true, true);
          this.clearAutoReadTimer();
        } else {
          this.atLatestMessage = false;
          this.clearAutoReadTimer();
          this.unseenRemoteId = Math.max(this.unseenRemoteId, pageLatest);
        }
      } else {
        this.liveIdlePolls = Math.min(4, this.liveIdlePolls + 1);
      }
    } finally {
      this.bgSyncInFlight = false;
    }
  }

  private readableLatestId(row: ChatChannel | null): number {
    if (this.disposed || this.covered || this.roomScrolling || !this.appInForeground || this.activeChannelId <= 0 || !row ||
      this.hasIncomingBanner() || this.showRoomMoreMenu || this.toolMode !== 'none' ||
      this.activeMessageMenu !== null || this.activePersonMenuUser.length > 0 || this.uploadingFile ||
      !this.roomReady || !this.atLatestMessage || this.roomTask !== 'NONE' || this.roomLastFailure !== 'NONE' ||
      this.roomMessages.length === 0 || ChatRuntimeStore.remaining(row) <= row.threadUnread) {
      return 0;
    }
    const latest: number = this.roomMessages[this.roomMessages.length - 1].id;
    const read: number = Math.max(row.memberRead, ChatRuntimeStore.readThrough.get(row.id) ?? 0);
    return row.lastId > latest || read >= latest ? 0 : latest;
  }

  private lastMessageVisible(): boolean {
    try {
      const rect: RectResult = this.roomListScroller.getItemRect(this.totalRoomListItems() - 1);
      return this.roomListHeight > 0 && rect.height > 0 && rect.y + rect.height > 0 &&
        rect.y + rect.height <= this.roomListHeight && this.roomListScroller.isAtEnd();
    } catch (_err) {
      return false;
    }
  }

  private onRoomVisibilityChanged(): void {
    this.clearAutoReadTimer();
    if (this.roomReady && this.activeChannelId > 0 && !this.disposed) {
      this.scheduleAutoMarkReadIfEligible();
    }
  }

  private updateRoomBottom(): void {
    this.atLatestMessage = this.lastMessageVisible();
    if (this.atLatestMessage && !this.roomScrolling && this.roomMessages.length > 0 &&
      this.unseenRemoteId <= this.roomMessages[this.roomMessages.length - 1].id) {
      this.unseenRemoteId = 0;
    }
    this.scheduleAutoMarkReadIfEligible();
  }

  private scheduleAutoMarkReadIfEligible(): void {
    this.clearAutoReadTimer();
    const chId: number = this.activeChannelId;
    const latestId: number = this.readableLatestId(this.currentRoomChannel());
    const session: number = ArkWebApiBridge.shared().getSessionGen();
    if (latestId <= 0 || !this.lastMessageVisible() || ChatRuntimeStore.pendingReads.get(chId) === session) {
      return;
    }
    const epochSnap: number = this.roomEpoch;
    const owner: string = ChatRuntimeStore.getOwner();
    const key: string = session + '|' + epochSnap + '|' + chId + '|' + latestId;
    if (key !== this.autoReadKey) {
      this.autoReadKey = key;
      this.autoReadAttempts = 0;
      this.autoReadRetryAt = 0;
    }
    if (this.autoReadAttempts >= 3) {
      return;
    }
    const resumeAt: number = Math.max(this.autoReadRetryAt, DiscourseClient.getServerRateLimitUntilMs() + 350,
      ArkWebApiBridge.shared().getBackgroundChallengeCooldownUntilMs() + 350);
    this.autoReadTimerId = setTimeout(async () => {
      this.autoReadTimerId = -1;
      if (this.disposed || epochSnap !== this.roomEpoch || chId !== this.activeChannelId ||
        owner !== ChatRuntimeStore.getOwner() || session !== ArkWebApiBridge.shared().getSessionGen() ||
        ChatRuntimeStore.pendingReads.get(chId) === session) {
        return;
      }
      const row: ChatChannel | null = this.currentRoomChannel();
      if (latestId !== this.readableLatestId(row) || !this.lastMessageVisible()) {
        return;
      }
      ChatRuntimeStore.pendingReads.set(chId, session);
      this.autoReadAttempts++;
      let transient: boolean = true;
      try {
        const res: ApiResult<boolean> = await DiscourseClient.markChatChannelRead(chId, latestId);
        transient = !res.ok && !res.challengeRequired && !res.authRequired &&
          (res.status === 0 || res.status === 408 || res.status === 429 || res.status >= 500);
        if (res.ok && res.data === true && owner === ChatRuntimeStore.getOwner() &&
          session === ArkWebApiBridge.shared().getSessionGen()) {
          ChatRuntimeStore.confirmRead(row, chId, latestId);
          if (!this.disposed && epochSnap === this.roomEpoch) {
            this.syncChannelsFromStore();
          }
        }
      } catch (_err) {
        // A failed silent receipt must not interrupt the current conversation.
      } finally {
        if (owner === ChatRuntimeStore.getOwner() && ChatRuntimeStore.pendingReads.get(chId) === session) {
          ChatRuntimeStore.pendingReads.delete(chId);
        }
      }
      if (!this.disposed && this.roomEpoch === epochSnap && session === ArkWebApiBridge.shared().getSessionGen() &&
        owner === ChatRuntimeStore.getOwner() && this.autoReadKey === key) {
        if (transient) {
          this.autoReadRetryAt = Date.now() + (this.autoReadAttempts === 1 ? 2500 : 5000);
        } else {
          this.autoReadAttempts = 3;
        }
        this.scheduleAutoMarkReadIfEligible();
      }
    }, Math.max(450, resumeAt - Date.now()));
  }

  private inferAttachmentMeta(uri: string, fallbackPrefix: string): string[] {
    const clean: string = uri.split('?')[0].split('#')[0];
    const slashIdx: number = clean.lastIndexOf('/');
    let rawName: string = slashIdx >= 0 ? clean.slice(slashIdx + 1) : '';
    try {
      rawName = decodeURIComponent(rawName).trim();
    } catch (_err) {
      rawName = rawName.trim();
    }
    const lower: string = (rawName.length > 0 ? rawName : clean).toLowerCase();
    let mime: string = 'application/octet-stream';
    let defaultExt: string = '.bin';
    if (lower.endsWith('.png')) {
      mime = 'image/png';
      defaultExt = '.png';
    } else if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      mime = 'image/jpeg';
      defaultExt = '.jpg';
    } else if (lower.endsWith('.webp')) {
      mime = 'image/webp';
      defaultExt = '.webp';
    } else if (lower.endsWith('.gif')) {
      mime = 'image/gif';
      defaultExt = '.gif';
    } else if (lower.endsWith('.pdf')) {
      mime = 'application/pdf';
      defaultExt = '.pdf';
    } else if (lower.endsWith('.txt') || lower.endsWith('.log') || lower.endsWith('.md')) {
      mime = 'text/plain';
      defaultExt = '.txt';
    } else if (lower.endsWith('.json')) {
      mime = 'application/json';
      defaultExt = '.json';
    } else if (lower.endsWith('.zip')) {
      mime = 'application/zip';
      defaultExt = '.zip';
    } else if (fallbackPrefix === 'image') {
      mime = 'image/jpeg';
      defaultExt = '.jpg';
    }
    const finalName: string = (rawName.length > 0 && rawName.includes('.'))
      ? rawName
      : (fallbackPrefix + '_' + Date.now().toString() + defaultExt);
    return [finalName, mime];
  }

  private async pickAndAttachImage(): Promise<void> {
    if (this.uploadingFile || this.pendingAttachment !== null || this.activeChannelId <= 0) {
      return;
    }
    try {
      const epoch: number = this.roomEpoch;
      const session: number = ArkWebApiBridge.shared().getSessionGen();
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 1;
      const res: photoAccessHelper.PhotoSelectResult = await photoPicker.select(opts);
      if (!this.disposed && epoch === this.roomEpoch && session === ArkWebApiBridge.shared().getSessionGen() &&
        res.photoUris.length > 0) {
        await this.readAndUploadUri(res.photoUris[0], 'image');
      }
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'ChatPanel', 'PhotoViewPicker cancelled/failed: ' + JSON.stringify(err));
    }
  }

  private async pickAndAttachDocument(): Promise<void> {
    if (this.uploadingFile || this.pendingAttachment !== null || this.activeChannelId <= 0) {
      return;
    }
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const epoch: number = this.roomEpoch;
      const session: number = ArkWebApiBridge.shared().getSessionGen();
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const opts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      const uris: Array<string> = await docPicker.select(opts);
      if (!this.disposed && epoch === this.roomEpoch && session === ArkWebApiBridge.shared().getSessionGen() &&
        uris.length > 0) {
        await this.readAndUploadUri(uris[0], 'file');
      }
    } catch (err) {
      DiagnosticLogger.warn('SYSTEM', 'ChatPanel', 'DocumentViewPicker cancelled/failed: ' + JSON.stringify(err));
    }
  }

  private async readAndUploadUri(uri: string, kindPrefix: string): Promise<void> {
    const epoch: number = this.roomEpoch;
    const session: number = ArkWebApiBridge.shared().getSessionGen();
    let opened: fileIo.File | null = null;
    try {
      const meta: string[] = this.inferAttachmentMeta(uri, kindPrefix);
      opened = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      const stat: fileIo.Stat = await fileIo.stat(opened.fd);
      if (this.disposed || epoch !== this.roomEpoch || session !== ArkWebApiBridge.shared().getSessionGen()) {
        return;
      }
      if (stat.size <= 0 || stat.size > 20 * 1024 * 1024) {
        this.pendingUploadPayload = null;
        this.hasRetryableUpload = false;
        this.uploadVerifyRequired = false;
        this.uploadError = '附件「' + meta[0] + '」上传失败：请选择不超过 20 MB 的非空文件';
        return;
      }
      const buf: ArrayBuffer = new ArrayBuffer(stat.size);
      const readLen: number = await fileIo.read(opened.fd, buf);
      fileIo.closeSync(opened);
      opened = null;
      if (this.disposed || epoch !== this.roomEpoch || session !== ArkWebApiBridge.shared().getSessionGen()) {
        return;
      }
      if (readLen !== stat.size) {
        this.uploadError = '附件未读取完整，请重新选择';
        return;
      }
      await this.attachBytesToCurrentRoom(meta[0], meta[1], new Uint8Array(buf));
    } catch (_err) {
      if (!this.disposed && epoch === this.roomEpoch && session === ArkWebApiBridge.shared().getSessionGen()) {
        this.uploadError = '读取所选文件失败，请重新选择';
      }
    } finally {
      if (opened !== null) {
        try {
          fileIo.closeSync(opened);
        } catch (_ignored) {
          // The picker may have revoked the file handle.
        }
      }
    }
  }

  private async attachBytesToCurrentRoom(name: string, mime: string, bytes: Uint8Array): Promise<void> {
    const chId: number = this.activeChannelId;
    if (chId <= 0 || this.uploadingFile || this.roomTask === 'SEND' || this.pendingAttachment !== null) {
      return;
    }
    const epochSnap: number = this.roomEpoch;
    const session: number = ArkWebApiBridge.shared().getSessionGen();
    this.uploadingFile = true;
    this.uploadError = '';
    this.uploadVerifyRequired = false;
    this.pendingUploadPayload = new PendingChatUploadPayload(name, mime, bytes);
    this.hasRetryableUpload = true;

    const upRes: ApiResult<ChatAttachment> = await DiscourseClient.uploadChatFile(chId, name, mime, bytes)
      .catch(() => new ApiResult<ChatAttachment>(false, null, 0, '网络连接中断，请重试'));
    if (this.disposed || epochSnap !== this.roomEpoch || this.activeChannelId !== chId) {
      return;
    }
    this.uploadingFile = false;
    if (session !== ArkWebApiBridge.shared().getSessionGen()) {
      this.pendingUploadPayload = null;
      this.hasRetryableUpload = false;
      return;
    }
    if (upRes.ok && upRes.data !== null) {
      ChatRuntimeStore.attachments.set(chId, upRes.data);
      this.pendingAttachment = upRes.data;
      this.pendingUploadPayload = null;
      this.hasRetryableUpload = false;
      this.uploadError = '';
      this.uploadVerifyRequired = false;
      this.storeVersionTick += 1;
    } else {
      this.uploadVerifyRequired = upRes.challengeRequired;
      const retriable: boolean = upRes.challengeRequired || upRes.status === 429 || upRes.status === 0 || upRes.status >= 500;
      if (!retriable) {
        this.pendingUploadPayload = null;
        this.hasRetryableUpload = false;
      }
      if (upRes.challengeRequired) {
        this.uploadError = '附件「' + name + '」上传失败，需要完成站点验证后重试上传或放弃附件。';
      } else if (upRes.errorMessage.trim().length > 0) {
        this.uploadError = '附件「' + name + '」上传失败：' + upRes.errorMessage.trim();
      } else {
        this.uploadError = '附件「' + name + '」上传失败，请重新选择文件。';
      }
    }
  }

  private async retryPendingAttachmentUpload(): Promise<void> {
    if (this.pendingUploadPayload === null) {
      return;
    }
    const payload: PendingChatUploadPayload = this.pendingUploadPayload;
    await this.attachBytesToCurrentRoom(payload.name, payload.mime, payload.bytes);
  }

  private clearAttachmentOrUploadError(): void {
    const chId: number = this.activeChannelId;
    this.uploadError = '';
    this.uploadVerifyRequired = false;
    this.pendingUploadPayload = null;
    this.hasRetryableUpload = false;
    this.pendingAttachment = null;
    if (chId > 0) {
      ChatRuntimeStore.attachments.delete(chId);
      this.storeVersionTick += 1;
    }
  }

  private updateRoomDraft(nextText: string): void {
    this.draftText = nextText;
    if (this.activeChannelId > 0) {
      if (nextText.length > 0) {
        ChatRuntimeStore.drafts.set(this.activeChannelId, nextText);
      } else {
        ChatRuntimeStore.drafts.delete(this.activeChannelId);
      }
    }
  }

  private selectReplyQuote(msg: ChatMessage): void {
    if (this.roomTask === 'SEND' || this.activeChannelId <= 0) {
      return;
    }
    const quote: ChatQuote = msg.asQuote();
    this.replyQuote = quote;
    ChatRuntimeStore.replies.set(this.activeChannelId, quote);
  }

  private clearReplyQuote(): void {
    this.replyQuote = null;
    if (this.activeChannelId > 0) {
      ChatRuntimeStore.replies.delete(this.activeChannelId);
    }
  }

  private copyTextToClipboard(text: string, okMsg: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.onToast(okMsg);
      });
    } catch (_err) {
      this.onToast('复制失败');
    }
  }

  private filteredDirectoryChannels(): ChatChannel[] {
    const _tick: number = this.storeVersionTick;
    const q: string = this.searchQuery.trim().toLowerCase();
    const out: ChatChannel[] = [];
    for (let i = 0; i < this.channels.length; i++) {
      const row: ChatChannel = this.channels[i];
      const matchesQuery: boolean =
        q.length === 0 ||
        row.title.toLowerCase().includes(q) ||
        row.peer.toLowerCase().includes(q);
      if (!matchesQuery) {
        continue;
      }
      if (this.activeFilter === '未读') {
        if (ChatRuntimeStore.remaining(row) <= 0) {
          continue;
        }
      } else if (this.activeFilter === '私聊') {
        if (!row.direct) {
          continue;
        }
      } else if (this.activeFilter === '频道') {
        if (row.direct) {
          continue;
        }
      }
      out.push(row);
    }
    return out;
  }

  private hasIncomingBanner(): boolean {
    if (!this.roomReady) {
      return false;
    }
    const latestLoaded: number = this.roomMessages.length > 0 ? this.roomMessages[this.roomMessages.length - 1].id : 0;
    const ch: ChatChannel | null = this.currentRoomChannel();
    const roomLast: number = ch !== null ? ch.lastId : 0;
    return this.unseenRemoteId > 0 || (!this.atLatestMessage && roomLast > latestLoaded);
  }

  private hasLoadedMessageId(msgId: number): boolean {
    if (msgId <= 0) {
      return false;
    }
    for (let i = 0; i < this.roomMessages.length; i++) {
      if (this.roomMessages[i].id === msgId) {
        return true;
      }
    }
    return false;
  }

  private canSendNow(): boolean {
    return (
      this.roomReady &&
      !this.uploadingFile &&
      this.uploadError.length === 0 &&
      !this.hasRetryableUpload &&
      this.roomTask === 'NONE' &&
      (this.draftText.trim().length > 0 || this.pendingAttachment !== null)
    );
  }

  private canManualMarkRead(): boolean {
    if (this.roomTask !== 'NONE' || this.roomMessages.length === 0 || ChatRuntimeStore.pendingReads.get(this.activeChannelId) === ArkWebApiBridge.shared().getSessionGen()) {
      return false;
    }
    const latestId: number = this.roomMessages[this.roomMessages.length - 1].id;
    const through: number = ChatRuntimeStore.readThrough.get(this.activeChannelId) ?? 0;
    return latestId > through;
  }

  @Builder
  private chatPlaceholderSkeleton(label: string, isHistory: boolean) {
    Column({ space: 22 }) {
      ForEach(isHistory ? [0, 1, 2, 3] : [0, 1, 2, 3, 4], (idx: number) => {
        Row({ space: 13 }) {
          Column()
            .width(isHistory ? 34 : 42)
            .height(isHistory ? 34 : 42)
            .borderRadius(isHistory ? 17 : 21)
            .backgroundColor(this.palette.subtleSurface)
          Column({ space: 9 }) {
            Column()
              .width(idx % 2 === 0 ? '36%' : '48%')
              .height(12)
              .borderRadius(6)
              .backgroundColor(this.palette.subtleSurface)
            Column()
              .width(idx % 3 === 0 ? '90%' : '68%')
              .height(10)
              .borderRadius(5)
              .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'B0'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }, (idx: number) => idx.toString())

      Row({ space: 8 }) {
        if (this.enableAnimations) {
          LoadingProgress().width(16).height(16).color(this.palette.brandGold)
        }
        Text(label)
          .fontSize(13)
          .fontColor(this.palette.inkSecondary)
      }
      .justifyContent(FlexAlign.Center)
      .width('100%')
    }
    .width('100%')
    .padding(18)
  }

  @Builder
  private chatEmptyView(
    title: string,
    reason: string,
    primaryLabel: string,
    onPrimary: () => void,
    secondaryLabel: string = '',
    onSecondary: () => void = () => {}
  ) {
    Column({ space: 8 }) {
      LinDoIcon({ name: 'MessageCircle', sizeVp: 36, color: this.palette.inkTertiary })
      Text(title)
        .fontSize(17)
        .fontWeight(600)
        .fontColor(this.palette.inkPrimary)
        .margin({ top: 6 })
      Text(reason)
        .fontSize(14)
        .lineHeight(20)
        .fontColor(this.palette.inkSecondary)
        .textAlign(TextAlign.Center)
      if (primaryLabel.length > 0 || secondaryLabel.length > 0) {
        Row({ space: 14 }) {
          if (primaryLabel.length > 0) {
            Text(primaryLabel)
              .fontSize(14.5)
              .fontWeight(600)
              .fontColor(this.palette.accent)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .onClick(() => {
                onPrimary();
              })
          }
          if (secondaryLabel.length > 0) {
            Text(secondaryLabel)
              .fontSize(14.5)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .onClick(() => {
                onSecondary();
              })
          }
        }
        .margin({ top: 4 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 24, right: 24, bottom: this.embeddedDirectoryMode ? this.bottomAvoidVp : 0 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private directoryChannelRow(row: ChatChannel) {
    Column({ space: 0 }) {
      Row({ space: 11 }) {
        ChatMarkBadge({
          title: row.peer.length > 0 ? row.peer : row.title,
          isPublicChannel: !row.direct,
          avatarTemplate: row.avatar,
          sizeVp: 40,
          palette: this.palette
        })

        Column({ space: 2.5 }) {
          Row({ space: 8 }) {
            Text(row.title)
              .fontSize(13.8 * this.fontScale)
              .lineHeight(18.5 * this.fontScale)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (formatChatTime(row.date, false, true).length > 0) {
              Text(formatChatTime(row.date, false, true))
                .fontSize(11.2)
                .fontColor(this.palette.inkTertiary)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 6 }) {
            ChatMessageText({
              raw: this.resolveChannelPreviewText(row),
              textSizeFp: 13.6 * this.fontScale,
              lineVp: 19.5 * this.fontScale,
              singleLine: true,
              medium: ChatRuntimeStore.remaining(row) > 0,
              color: this.resolveChannelPreviewColor(row),
              palette: this.palette
            })
              .layoutWeight(1)

            if (ChatRuntimeStore.remaining(row) > 0) {
              Text(ChatRuntimeStore.remaining(row) > 99 ? '99+' : ChatRuntimeStore.remaining(row).toString())
                .fontSize(11)
                .lineHeight(16)
                .fontWeight(600)
                .fontColor(Color.White)
                .textAlign(TextAlign.Center)
                .constraintSize({ minWidth: 18 })
                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                .borderRadius(this.palette.isLightweight ? 2 : 9)
                .backgroundColor('#D92D3F')
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 14, right: 16, top: 11, bottom: 11 })
      .backgroundColor(
        ChatRuntimeStore.remaining(row) > 0
          ? (this.palette.isDark ? '#380E7490' : '#140EA5E9')
          : Color.Transparent
      )
      .onClick(() => {
        this.onChangeChannel(row.id);
      })

      Divider()
        .color(this.palette.hairline)
        .strokeWidth(0.5)
        .margin({ left: 65, right: 16 })
    }
    .width('100%')
  }

  private resolveChannelPreviewText(row: ChatChannel): string {
    const _tick: number = this.storeVersionTick;
    const savedDraft: string = (ChatRuntimeStore.drafts.get(row.id) ?? '').trim();
    const savedAtt: ChatAttachment | undefined = ChatRuntimeStore.attachments.get(row.id);
    const draftLabel: string = savedDraft.length > 0 ? savedDraft : (savedAtt !== undefined ? savedAtt.name : '');
    if (draftLabel.length > 0) {
      return ('草稿 · ' + draftLabel).replace(/\r?\n/g, ' ');
    }
    const rem: number = ChatRuntimeStore.remaining(row);
    if (rem > 0 && rem === row.threadUnread) {
      return '子讨论有新消息';
    }
    if (row.preview.trim().length > 0) {
      return row.preview.replace(/\r?\n/g, ' ');
    }
    if (row.muted) {
      return '消息已静音';
    }
    return row.direct ? '私聊' : '公开频道';
  }

  private resolveChannelPreviewColor(row: ChatChannel): string {
    const savedDraft: string = (ChatRuntimeStore.drafts.get(row.id) ?? '').trim();
    const hasDraft: boolean = savedDraft.length > 0 || ChatRuntimeStore.attachments.has(row.id);
    if (hasDraft) {
      return this.palette.brandGold;
    }
    if (ChatRuntimeStore.remaining(row) > 0) {
      return this.palette.inkPrimary;
    }
    return this.palette.inkSecondary;
  }

  @Builder
  private directoryView() {
    Column({ space: 0 }) {
      if (!this.embeddedDirectoryMode) {
        // Top Bar
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
          }
          .width(38)
          .height(38)
          .onClick(() => {
            this.onClose();
          })

          Text('社区聊天')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .height(50)
        .padding({ left: 8, right: 10 })
        .alignItems(VerticalAlign.Center)
      }

      // Search Input Pill
      Row() {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Search', sizeVp: 16, color: this.palette.inkTertiary })
          TextInput({ text: this.searchQuery, placeholder: '搜索私聊或频道' })
            .fontSize(14)
            .fontColor(this.palette.inkPrimary)
            .placeholderColor(this.palette.inkTertiary)
            .backgroundColor(Color.Transparent)
            .caretColor(this.palette.accent)
            .padding(0)
            .height(38)
            .layoutWeight(1)
            .onChange((val: string) => {
              this.searchQuery = val;
              ChatRuntimeStore.search = val;
            })
          if (this.searchQuery.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
            }
            .width(34)
            .height(34)
            .onClick(() => {
              this.searchQuery = '';
              ChatRuntimeStore.search = '';
            })
          }
        }
        .width('100%')
        .constraintSize({ minHeight: 38 })
        .padding({ left: 14, right: 4 })
        .borderRadius(20)
        .backgroundColor(this.palette.subtleSurface)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: this.embeddedDirectoryMode ? 6 : 0 })

      if (!this.embeddedDirectoryMode) {
        // 4 Section Filter Tabs: 全部 / 私聊 / 频道 / 未读
        Row({ space: 0 }) {
          ForEach(CHAT_DIRECTORY_FILTERS, (tab: string) => {
            Column({ space: 6 }) {
              Text(tab)
                .fontSize(this.activeFilter === tab ? 14.5 : 14)
                .fontWeight(this.activeFilter === tab ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.activeFilter === tab ? this.palette.inkPrimary : this.palette.inkSecondary)
              Row()
                .width(20)
                .height(2.5)
                .borderRadius(1.25)
                .backgroundColor(this.activeFilter === tab ? this.palette.brandGold : Color.Transparent)
            }
            .layoutWeight(1)
            .padding({ top: 10, bottom: 2 })
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              this.activeFilter = tab;
              ChatRuntimeStore.filter = tab;
            })
          }, (tab: string) => tab)
        }
        .width('100%')
        .padding({ left: 12, right: 12 })

        Divider().color(this.palette.hairline).strokeWidth(0.5)
      }

      if (!this.channelsInitialized && (!this.directoryFailed || this.directoryLoading)) {
        this.chatPlaceholderSkeleton('正在加载会话', false)
      } else if (!this.channelsInitialized) {
        this.chatEmptyView(
          '暂时无法加载会话',
          this.directoryChallenge ? '需要完成站点验证后重新加载' : '连接恢复后可以重新加载',
          this.directoryChallenge ? '去验证' : '重新加载',
          () => {
            if (this.directoryChallenge) {
              this.onTriggerVerify();
            } else {
              this.loadDirectorySnapshot(true);
            }
          },
          this.directoryChallenge ? '重新加载' : '',
          () => {
            if (this.directoryChallenge) {
              this.loadDirectorySnapshot(true);
            }
          }
        )
      } else if (this.channels.length === 0) {
        this.chatEmptyView('暂时没有会话', '有新私聊或加入频道后会显示在这里', '', () => {})
      } else if (this.filteredDirectoryChannels().length === 0 && this.searchQuery.trim().length > 0) {
        this.chatEmptyView('没有匹配的会话', '试试其他名称，或切换筛选条件', '', () => {})
      } else if (this.filteredDirectoryChannels().length === 0 && this.activeFilter === '未读') {
        this.chatEmptyView('没有未读消息', '你已经看完所有会话', '', () => {})
      } else if (this.filteredDirectoryChannels().length === 0) {
        this.chatEmptyView('还没有' + this.activeFilter, '切换其他筛选条件查看已有会话', '', () => {})
      } else {
        Refresh({
          refreshing: $$this.directoryPullRefreshing,
          offset: HARMONY_REFRESH_OFFSET_VP,
          friction: HARMONY_REFRESH_PULL_DOWN_RATIO
        }) {
          List({ scroller: this.directoryListScroller }) {
            if (this.directoryFailed) {
              ListItem() {
                Text('会话暂未更新，显示上次的内容')
                  .fontSize(13)
                  .fontColor(this.palette.inkSecondary)
                  .padding(14)
              }
            }
            ForEach(
              this.filteredDirectoryChannels(),
              (row: ChatChannel) => {
                ListItem() {
                  this.directoryChannelRow(row)
                }
              },
              (row: ChatChannel) =>
                row.id.toString() + '_' +
                ChatRuntimeStore.remaining(row).toString() + '_' +
                row.lastId.toString() + '_' +
                this.storeVersionTick.toString()
            )
            ListItem() {
              Row().height(this.bottomAvoidVp + 16)
            }
          }
          .width('100%')
          .height('100%')
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .layoutWeight(1)
        .onRefreshing(() => {
          this.loadDirectorySnapshot(true);
        })
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: 820 })
    .alignItems(HorizontalAlign.Center)
  }

  private roomTitle(): string {
    const ch: ChatChannel | null = this.currentRoomChannel();
    if (ch !== null && ch.title.trim().length > 0) {
      return ch.title;
    }
    if (this.peerHintUsername.trim().length > 0) {
      return this.peerHintUsername.trim();
    }
    return '会话 ' + this.activeChannelId.toString();
  }

  private roomSubtitle(): string {
    const ch: ChatChannel | null = this.currentRoomChannel();
    if (ch === null) {
      return this.peerHintUsername.trim().length > 0 ? '私聊' : '';
    }
    if (!ch.direct) {
      return '频道';
    }
    if (ch.peer.length > 0 && ch.peer !== ch.title) {
      return '@' + ch.peer;
    }
    return '私聊';
  }

  private roomPeerUsername(): string {
    const ch: ChatChannel | null = this.currentRoomChannel();
    if (ch !== null && ch.peer.length > 0) {
      return ch.peer;
    }
    return this.peerHintUsername.trim();
  }

  private roomPeerAvatar(): string {
    const ch: ChatChannel | null = this.currentRoomChannel();
    if (ch !== null && ch.avatar.length > 0) {
      return ch.avatar;
    }
    const peer: string = this.roomPeerUsername();
    return peer.length > 0 ? DiscourseClient.getCachedUserAvatar(peer) : '';
  }

  @Builder
  private roomView() {
    Column({ space: 0 }) {
      // Room Top Bar
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .enabled(this.roomTask !== 'SEND' && this.roomTask !== 'READ')
        .onClick(() => {
          this.onChangeChannel(0);
        })

        Stack() {
          ChatMarkBadge({
            title: this.roomPeerUsername().length > 0 ? this.roomPeerUsername() : this.roomTitle(),
            isPublicChannel: this.currentRoomChannel() !== null && !this.currentRoomChannel()!.direct,
            avatarTemplate: this.roomPeerAvatar(),
            sizeVp: 34,
            palette: this.palette
          })
        }
        .width(34)
        .height(34)
        .onClick(() => {
          const peer: string = this.roomPeerUsername();
          if (peer.length > 0) {
            this.activePersonMenuUser = peer;
            this.activePersonMenuAvatar = this.roomPeerAvatar();
          }
        })

        Column({ space: 1 }) {
          Text(this.roomTitle())
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.roomSubtitle().length > 0) {
            Text(this.roomSubtitle())
              .fontSize(11.5)
              .fontColor(this.palette.inkSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Stack({ alignContent: Alignment.Center }) {
          RefreshActionIcon({ palette: this.palette, loading: this.roomTask === 'REFRESH',
            failed: this.roomLastFailure === 'REFRESH', animate: this.enableAnimations, resetKey: this.activeChannelId })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .enabled(this.roomTask === 'NONE')
        .onClick(() => {
          this.runRoomTask('REFRESH');
        })

        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'MoreHoriz', sizeVp: 22, color: this.palette.inkPrimary })
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .onClick(() => {
          this.showRoomMoreMenu = true;
        })
      }
      .width('100%')
      .height(52)
      .padding({ left: 8, right: 8 })
      .alignItems(VerticalAlign.Center)

      if (this.roomTask === 'READ') {
        Row()
          .width('100%')
          .height(2)
          .backgroundColor(this.palette.accent)
      } else {
        Divider().color(this.palette.hairline).strokeWidth(0.5)
      }

      // Room Body
      Stack({ alignContent: Alignment.Bottom }) {
        if (!this.roomReady && this.roomLastFailure !== 'NONE') {
          this.chatEmptyView(
            '聊天记录加载失败',
            this.roomNotice.length > 0 ? this.roomNotice : '请检查连接后重试',
            this.roomVerifyRequired ? '去验证' : '重新加载',
            () => {
              if (this.roomVerifyRequired) {
                this.onTriggerVerify();
              } else {
                this.runRoomTask('OPEN');
              }
            },
            this.roomVerifyRequired ? '重新加载' : '',
            () => {
              this.runRoomTask('OPEN');
            }
          )
        } else if (!this.roomReady) {
          Column() {
            this.chatPlaceholderSkeleton('正在加载聊天记录', true)
          }
          .width('100%')
          .height('100%')
        } else if (this.roomMessages.length === 0) {
          this.chatEmptyView('还没有消息', '发一条消息开始聊天', '', () => {})
        } else {
          List({ scroller: this.roomListScroller }) {
            if (this.roomHasEarlier) {
              ListItem() {
                Row() {
                  Text(this.roomTask === 'EARLIER' ? '正在加载…' : '查看更早的消息')
                    .fontSize(13)
                    .fontWeight(600)
                    .fontColor(this.palette.inkSecondary)
                    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .enabled(this.roomTask === 'NONE')
                .onClick(() => {
                  this.runRoomTask('EARLIER');
                })
              }
            }

            ForEach(
              this.roomMessages,
              (msg: ChatMessage, idx: number) => {
                ListItem() {
                  ChatMessageBubbleItem({
                    message: msg,
                    isSelf: msg.author.toLowerCase() === this.currentUsername.trim().toLowerCase(),
                    grouped: this.isMessageGroupedAt(idx),
                    showTimeGroupMarker: this.isMessageTimeGroupBreakAt(idx),
                    timeGroupLabel: this.resolveMessageTimeGroupLabelAt(idx),
                    showAuthorHeader: this.roomPeerUsername().length === 0,
                    peerFallbackAvatar: this.roomPeerAvatar(),
                    highlighted: this.highlightedMessageId === msg.id,
                    chatRich: this.chatRich,
                    maxBubbleVp: chatBubbleLimit(this.roomListWidth || this.windowWidthVp),
                    fontScale: this.fontScale,
                    enableAnimations: this.enableAnimations,
                    palette: this.palette,
                    canJumpToQuote: msg.quote !== null && this.hasLoadedMessageId(msg.quote.id),
                    onReply: () => {
                      this.selectReplyQuote(msg);
                    },
                    onOpenMessageMenu: () => {
                      this.activeMessageMenu = msg;
                    },
                    onTapAuthor: (uname: string, avatar: string) => {
                      this.activePersonMenuUser = uname;
                      this.activePersonMenuAvatar = avatar;
                    },
                    onJumpQuote: (qId: number) => {
                      this.jumpToMessageById(qId);
                    },
                    onOpenImageLightbox: (imgUrl: string) => {
                      this.onOpenLightbox([imgUrl], 0);
                    },
                    onOpenUrl: (url: string) => {
                      this.onOpenUrl(url);
                    }
                  })
                }
                .onAreaChange(() => {
                  if (idx === this.roomMessages.length - 1) {
                    this.updateRoomBottom();
                  }
                })
              },
              (msg: ChatMessage) =>
                msg.id.toString() + '_' +
                (this.highlightedMessageId === msg.id ? '1' : '0') + '_' +
                (this.chatRich ? 'r' : 'p')
            )
          }
          .width('100%')
          .height('100%')
          .padding({ left: 14, right: 16, bottom: 16 })
          .onAreaChange((_before: Area, area: Area) => {
            this.roomListHeight = Number(area.height);
            this.updateRoomBottom();
            const width: number = Number(area.width);
            if (width > 0 && Math.abs(this.roomListWidth - width) > 0.5) {
              this.roomListWidth = width;
            }
          })
          .backgroundColor(this.palette.cardSurface)
          .cachedCount(HARMONY_LIST_CACHED_COUNT)
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onScrollStart(() => {
            this.roomScrolling = true;
            this.scrollEpoch++;
            this.clearAutoReadTimer();
          })
          .onDidScroll(() => { this.updateRoomBottom(); })
          .onScrollStop(() => {
            this.roomScrolling = false;
            this.updateRoomBottom();
          })
          .onScrollIndex(() => { this.updateRoomBottom(); })
        }

        // Floating "有新消息" / "回到最新" pill
        if (this.roomReady && this.roomMessages.length > 0 && (this.hasIncomingBanner() || !this.atLatestMessage)) {
          Row({ space: 4 }) {
            Text(this.hasIncomingBanner() ? '有新消息' : '回到最新')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
            LinDoIcon({ name: 'ChevronDown', sizeVp: 15, color: this.palette.inkPrimary })
          }
          .height(34)
          .padding({ left: 14, right: 12 })
          .margin({ bottom: 12 })
          .borderRadius(17)
          .backgroundColor(this.palette.elevatedCardSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .shadow({ radius: 10, color: '#26000000', offsetX: 0, offsetY: 3 })
          .enabled(this.roomTask === 'NONE')
          .onClick(() => {
            if (this.hasIncomingBanner() && !this.hasLoadedMessageId(this.unseenRemoteId)) {
              this.runRoomTask('REFRESH');
            } else {
              this.scrollToLatestMessage(true);
            }
          })
        }
      }
      .width('100%')
      .layoutWeight(1)

      // Room Notice Banner
      if (this.roomReady && this.roomNotice.length > 0) {
        Row({ space: 8 }) {
          Text(this.roomNotice)
            .fontSize(13)
            .fontColor(this.palette.inkSecondary)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .padding({ top: 9, bottom: 9 })
          if (this.roomVerifyRequired) {
            Text('去验证')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.palette.accent)
              .padding({ left: 6, right: 6, top: 6, bottom: 6 })
              .onClick(() => {
                this.onTriggerVerify();
              })
          }
          if (this.roomLastFailure !== 'NONE') {
            Text(this.roomLastFailure === 'EARLIER' ? '重试' : '刷新')
              .fontSize(13)
              .fontColor(this.palette.accent)
              .padding({ left: 6, right: 6, top: 6, bottom: 6 })
              .onClick(() => {
                this.runRoomTask(this.roomLastFailure === 'EARLIER' ? 'EARLIER' : 'REFRESH');
              })
          }
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 15, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .onClick(() => {
            this.roomNotice = '';
            this.roomVerifyRequired = false;
          })
        }
        .width('100%')
        .padding({ left: 16, right: 10 })
        .backgroundColor(this.palette.subtleSurface)
      }

      // Bottom ChatComposer
      this.chatComposerSection()
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: 820 })
  }

  private isMessageDifferentDayAt(idx: number): boolean {
    if (idx < 0 || idx >= this.roomMessages.length) {
      return false;
    }
    const dayStr: string = formatChatTime(this.roomMessages[idx].date, true, false);
    if (dayStr.length === 0) {
      return false;
    }
    if (idx === 0) {
      return true;
    }
    const prevDayStr: string = formatChatTime(this.roomMessages[idx - 1].date, true, false);
    return prevDayStr !== dayStr;
  }

  private isMessageTimeGroupBreakAt(idx: number): boolean {
    if (idx < 0 || idx >= this.roomMessages.length) {
      return false;
    }
    if (idx === 0 || this.isMessageDifferentDayAt(idx)) {
      return true;
    }
    const prev: ChatMessage = this.roomMessages[idx - 1];
    const cur: ChatMessage = this.roomMessages[idx];
    return !areChatMessagesGrouped(prev.date, cur.date);
  }

  private resolveMessageTimeGroupLabelAt(idx: number): string {
    if (idx < 0 || idx >= this.roomMessages.length) {
      return '';
    }
    const msg: ChatMessage = this.roomMessages[idx];
    const clockPart: string = formatChatTime(msg.date, false, false);
    if (clockPart.length === 0) {
      return '';
    }
    const dayPart: string = formatChatTime(msg.date, true, false);
    if (this.isMessageDifferentDayAt(idx)) {
      if (dayPart === '今天' && idx === 0) {
        return clockPart;
      }
      return dayPart.length > 0 ? (dayPart + ' ' + clockPart) : clockPart;
    }
    return clockPart;
  }

  private isMessageGroupedAt(idx: number): boolean {
    if (idx <= 0 || idx >= this.roomMessages.length) {
      return false;
    }
    if (this.isMessageDifferentDayAt(idx)) {
      return false;
    }
    const prev: ChatMessage = this.roomMessages[idx - 1];
    const cur: ChatMessage = this.roomMessages[idx];
    if (prev.author !== cur.author) {
      return false;
    }
    return areChatMessagesGrouped(prev.date, cur.date);
  }

  @Builder
  private chatComposerSection() {
    Column({ space: 0 }) {
      Divider().color(this.palette.hairline).strokeWidth(0.5)

      // Reply Quote Strip
      if (this.replyQuote !== null) {
        Row({ space: 8 }) {
          Row() {
            ChatQuoteInlineCard({
              quoteAuthor: this.replyQuote.author,
              quoteText: this.replyQuote.text,
              palette: this.palette,
              clickable: false
            })
          }
          .layoutWeight(1)

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .enabled(this.roomTask !== 'SEND')
          .onClick(() => {
            this.clearReplyQuote();
          })
        }
        .width('100%')
        .padding({ left: 12, right: 10, top: 8 })
        .alignItems(VerticalAlign.Center)
      }

      // Upload / Attachment Strip
      if (this.uploadingFile || this.pendingAttachment !== null || this.uploadError.length > 0 || this.hasRetryableUpload) {
        Row({ space: 8 }) {
          if (this.uploadingFile) {
            LoadingProgress().width(17).height(17).color(this.palette.brandGold)
          } else {
            LinDoIcon({ name: 'Paperclip', sizeVp: 16.5, color: this.palette.inkSecondary })
          }

          Text(
            this.uploadError.length > 0
              ? this.uploadError
              : (this.pendingAttachment !== null
                  ? this.pendingAttachment.name
                  : (this.pendingUploadPayload !== null ? this.pendingUploadPayload.name : '正在上传…'))
          )
            .fontSize(13)
            .fontColor(this.palette.inkSecondary)
            .maxLines(this.uploadError.length > 0 ? 4 : 1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .padding({ top: 9, bottom: 9 })

          if (!this.uploadingFile && this.uploadError.length > 0 && this.uploadVerifyRequired) {
            Text('去验证')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.palette.accent)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .onClick(() => {
                this.onTriggerVerify();
              })
          }

          if (!this.uploadingFile && this.hasRetryableUpload && !this.uploadVerifyRequired) {
            Text('重试上传')
              .fontSize(13)
              .fontWeight(600)
              .fontColor(this.palette.accent)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .enabled(this.roomTask !== 'SEND')
              .onClick(() => {
                this.retryPendingAttachmentUpload();
              })
          }

          if (!this.uploadingFile) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .enabled(this.roomTask !== 'SEND')
            .onClick(() => {
              this.clearAttachmentOrUploadError();
            })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 8 })
        .alignItems(VerticalAlign.Center)
      }

      // Optional Markdown Format Bar
      if (this.chatBar) {
        ChatFormatBar({
          palette: this.palette,
          currentDraft: this.draftText,
          barEnabled: this.roomTask !== 'SEND',
          onApplyDraft: (nextDraft: string) => {
            this.updateRoomDraft(nextDraft);
          }
        })
      }

      // Input Row: + Button | TextArea | Send Button
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'Plus', sizeVp: 22, color: this.palette.inkSecondary })
        }
        .width(42)
        .height(42)
        .borderRadius(21)
        .enabled(this.roomTask !== 'SEND')
        .onClick(() => {
          this.toolMode = 'menu';
        })

        Stack({ alignContent: Alignment.Start }) {
          TextArea({ text: this.draftText })
            .fontSize(16).lineHeight(23)
            .fontColor(this.palette.inkPrimary)
            .caretColor(this.palette.accent)
            .backgroundColor(Color.Transparent)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .constraintSize({ minHeight: 42, maxHeight: 133 })
            .width('100%')
            .enabled(this.roomTask !== 'SEND')
            .accessibilityText('输入消息')
            .onChange((val: string) => this.updateRoomDraft(val))
          if (this.draftText.length === 0) {
            Row({ space: 8 }) {
              LinDoIcon({ name: 'Edit', sizeVp: 15, color: this.palette.inkSecondary })
              Text('输入消息').fontSize(14).fontColor(this.palette.inkSecondary).maxLines(1)
            }
            .padding({ left: 14 })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .layoutWeight(1)
        .borderRadius(this.palette.isLightweight ? 4 : 20)
        .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'A6'))
        .border({ width: 0.5, color: this.palette.hairline })

        Stack({ alignContent: Alignment.Center }) {
          if (this.roomTask === 'SEND') {
            LoadingProgress().width(18).height(18).color(this.palette.brandGold)
          } else {
            LinDoIcon({
              name: 'Send',
              sizeVp: 20,
              color: this.canSendNow()
                ? this.palette.brandGold
                : withHexAlpha(this.palette.inkTertiary, '8C')
            })
          }
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .accessibilityText(this.roomTask === 'SEND' ? '发送中' : '发送')
        .enabled(this.canSendNow())
        .onClick(() => {
          this.runRoomTask('SEND');
        })
      }
      .width('100%')
      .padding({
        left: 4,
        right: 10,
        top: this.chatBar ? 0 : 10,
        bottom: chatBottomInsetVp(this.keyboardHeightVp, this.bottomAvoidVp, 10)
      })
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  private roomMoreMenuDialog() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#33000000')
        .onClick(() => {
          this.showRoomMoreMenu = false;
        })

      Column({ space: 0 }) {
        Row({ space: 10 }) {
          LinDoIcon({
            name: 'CheckCircle',
            sizeVp: 17,
            color: this.canManualMarkRead() ? this.palette.inkPrimary : this.palette.inkTertiary
          })
          Text('标为已读')
            .fontSize(14.5)
            .fontColor(this.canManualMarkRead() ? this.palette.inkPrimary : this.palette.inkTertiary)
        }
        .width(164)
        .height(46)
        .padding({ left: 14, right: 14 })
        .enabled(this.canManualMarkRead())
        .onClick(() => {
          this.showRoomMoreMenu = false;
          this.runRoomTask('READ');
        })
      }
      .margin({ top: this.topAvoidVp + 50, right: 12 })
      .borderRadius(14)
      .backgroundColor(this.palette.elevatedCardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 16, color: '#33000000', offsetX: 0, offsetY: 6 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private personActionDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#55000000')
        .onClick(() => {
          this.activePersonMenuUser = '';
        })

      Column({ space: 0 }) {
        Row({ space: 10 }) {
          ChatMarkBadge({
            title: this.activePersonMenuUser,
            isPublicChannel: false,
            avatarTemplate: this.activePersonMenuAvatar,
            sizeVp: 42,
            palette: this.palette
          })
          Text('@' + this.activePersonMenuUser)
            .fontSize(15)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 12 })

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Row({ space: 10 }) {
          LinDoIcon({ name: 'User', sizeVp: 17, color: this.palette.inkPrimary })
          Text('查看用户主页')
            .fontSize(14.5)
            .fontColor(this.palette.inkPrimary)
        }
        .width('100%')
        .height(46)
        .padding({ left: 16, right: 16 })
        .onClick(() => {
          const u: string = this.activePersonMenuUser;
          this.activePersonMenuUser = '';
          this.onInspectUser(u);
        })

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Row({ space: 10 }) {
          LinDoIcon({ name: 'Copy', sizeVp: 17, color: this.palette.inkPrimary })
          Text('复制用户名')
            .fontSize(14.5)
            .fontColor(this.palette.inkPrimary)
        }
        .width('100%')
        .height(46)
        .padding({ left: 16, right: 16 })
        .onClick(() => {
          const u: string = this.activePersonMenuUser;
          this.activePersonMenuUser = '';
          this.copyTextToClipboard(u, '已复制 @' + u);
        })
      }
      .width('78%')
      .constraintSize({ maxWidth: 290 })
      .borderRadius(16)
      .backgroundColor(this.palette.elevatedCardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private messageContextMenuDialog() {
    if (this.activeMessageMenu !== null) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#55000000')
          .onClick(() => {
            this.activeMessageMenu = null;
          })

        Column({ space: 0 }) {
          Row({ space: 10 }) {
            LinDoIcon({ name: 'Reply', sizeVp: 17, color: this.palette.inkPrimary })
            Text('回复')
              .fontSize(15)
              .fontColor(this.palette.inkPrimary)
          }
          .width('100%')
          .height(48)
          .padding({ left: 18, right: 18 })
          .onClick(() => {
            const target: ChatMessage | null = this.activeMessageMenu;
            this.activeMessageMenu = null;
            if (target !== null) {
              this.selectReplyQuote(target);
            }
          })

          Divider().color(this.palette.hairline).strokeWidth(0.5)

          Row({ space: 10 }) {
            LinDoIcon({ name: 'Copy', sizeVp: 17, color: this.palette.inkPrimary })
            Text('复制消息文本')
              .fontSize(15)
              .fontColor(this.palette.inkPrimary)
          }
          .width('100%')
          .height(48)
          .padding({ left: 18, right: 18 })
          .onClick(() => {
            const target: ChatMessage | null = this.activeMessageMenu;
            this.activeMessageMenu = null;
            if (target !== null) {
              const copyBody: string = target.text.trim().length > 0
                ? target.text
                : (target.attachments.length > 0 ? target.attachments[0].url : '');
              if (copyBody.length > 0) {
                this.copyTextToClipboard(copyBody, '已复制消息');
              }
            }
          })
        }
        .width('72%')
        .constraintSize({ maxWidth: 260 })
        .borderRadius(16)
        .backgroundColor(this.palette.elevatedCardSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .shadow({ radius: 18, color: '#33000000', offsetX: 0, offsetY: 6 })
      }
      .width('100%')
      .height('100%')
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        if (this.embeddedDirectoryMode || this.activeChannelId <= 0) {
          this.directoryView()
        } else {
          this.roomView()
        }
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.embeddedDirectoryMode ? 0 : this.topAvoidVp })
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(this.embeddedDirectoryMode ? this.palette.cardSurface : this.palette.canvas)

      if (this.showRoomMoreMenu) {
        this.roomMoreMenuDialog()
      }

      if (this.activePersonMenuUser.length > 0) {
        this.personActionDialog()
      }

      if (this.activeMessageMenu !== null) {
        this.messageContextMenuDialog()
      }

      if (this.toolMode !== 'none') {
        ChatToolSheet({
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.enableAnimations,
          mode: this.toolMode,
          channelId: this.activeChannelId,
          channelTitle: this.roomTitle(),
          replyUsername: this.replyQuote !== null ? this.replyQuote.author : this.roomPeerUsername(),
          currentUsername: this.currentUsername,
          canPickAttachment: !this.uploadingFile && this.pendingAttachment === null && this.roomTask !== 'SEND',
          chatRich: this.chatRich,
          chatBar: this.chatBar,
          onChangeMode: (next: ChatToolMode) => {
            this.toolMode = next;
          },
          onPickImage: () => {
            this.pickAndAttachImage();
          },
          onPickDocument: () => {
            this.pickAndAttachDocument();
          },
          onInsertText: (snippet: string) => {
            const sep: string = (this.draftText.length > 0 && !this.draftText.endsWith(' ') && !this.draftText.endsWith('\n')) ? ' ' : '';
            this.updateRoomDraft(this.draftText + sep + snippet);
            this.toolMode = 'none';
          },
          onToggleChatRich: (val: boolean) => {
            this.chatRich = val;
          },
          onToggleChatBar: (val: boolean) => {
            this.chatBar = val;
            ChatRuntimeStore.chatBar = val;
          },
          onChallengeRequired: () => {
            this.onTriggerVerify();
          },
          onDismiss: () => {
            this.toolMode = 'none';
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
