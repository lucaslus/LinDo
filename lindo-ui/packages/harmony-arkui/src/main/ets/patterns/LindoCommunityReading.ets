// Lindo UI HarmonyOS NEXT — L5 Community Reading: FloorActionBar, TopicRow, ImageLightbox (1:1 parity with Android Compose)
import { LindoMetrics, LindoTokens } from '../tokens/LindoTokens';
import { clampLindoLightboxIndex } from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState,
  lindoWithAlpha
} from '../foundations/LindoTheme';
import { LindoListRow } from '../layout/LindoListRow';
import {
  LindoAvatar,
  LindoAvatarFlair,
  LindoAvatarSizes
} from '../primitives/LindoAvatar';
import { LindoBadge } from '../primitives/LindoBadge';
import { LindoButton, LindoIconButton } from '../primitives/LindoButton';
import {
  LindoCategoryBadge,
  LindoTagChip
} from '../primitives/LindoCommunityPrimitives';

@Builder
function emptyReadingSlot(): void {
}

@Builder
function emptyReactionGlyphSlot(_reaction: LindoFloorReaction): void {
}

export type LindoFloorBarSize = 'default' | 'compact';

export interface LindoFloorReaction {
  readonly emoji: string;
  readonly count: number;
  readonly active?: boolean;
  readonly imageUrl?: string;
}

/**
 * LD-FLOOR-BAR: Floor footer action bar (1:1 parity with Android Compose `LindoFloorActionBar`):
 * Supports `barSize: 'default' | 'compact'`, reaction picker `+`/`Smile` trigger, custom reaction glyphs,
 * `copyMenuSlot`, `extraActions`, and enforces >= 44vp mobile hit targets.
 */
@Component
export struct LindoFloorActionBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop likeCount: number = 0;
  @Prop liked: boolean = false;
  @Prop replyCount: number = 0;
  @Prop childReplyCount: number = 0;
  @Prop childRepliesExpanded: boolean = false;
  @Prop bookmarked: boolean = false;
  @Prop solved: boolean = false;
  @Prop barSize: LindoFloorBarSize = 'default';
  @Prop reactions: LindoFloorReaction[] = [];
  @Prop hasCopyMenuSlot: boolean = false;
  @Prop hasExtraActions: boolean = false;
  @Prop hasReactionGlyph: boolean = false;
  @Prop testId: string = '';
  @BuilderParam copyMenuSlot: () => void = emptyReadingSlot;
  @BuilderParam extraActions: () => void = emptyReadingSlot;
  @BuilderParam reactionGlyphContent: (reaction: LindoFloorReaction) => void = emptyReactionGlyphSlot;
  onToggleLike?: () => void = undefined;
  onReply?: () => void = undefined;
  onToggleChildReplies?: () => void = undefined;
  onToggleBookmark?: () => void = undefined;
  onCopy?: () => void = undefined;
  onMore?: () => void = undefined;
  onToggleReaction?: (emoji: string) => void = undefined;
  onOpenReactionPicker?: () => void = undefined;

  private isCompactBar(): boolean {
    return this.barSize === 'compact';
  }

  build() {
    Row({ space: 4 }) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        if (this.solved) {
          Row() {
            LindoBadge({ tone: 'success', text: '已解答', iconName: 'CheckCircle' })
          }
          .margin({ right: 6, bottom: 4 })
        }

        ForEach(this.reactions, (r: LindoFloorReaction) => {
          Row({ space: 4 }) {
            if (this.hasReactionGlyph) {
              this.reactionGlyphContent(r);
            } else if (r.imageUrl !== undefined && r.imageUrl.length > 0) {
              Image(r.imageUrl)
                .width(this.isCompactBar() ? 14 : 16)
                .height(this.isCompactBar() ? 14 : 16)
                .objectFit(ImageFit.Contain)
            } else {
              Text(r.emoji)
                .fontSize(lindoMetaFp(this.isCompactBar() ? 11.5 : 12, this.theme))
            }
            Text(`${r.count}`)
              .fontColor(r.active === true ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(this.isCompactBar() ? 11.5 : 12, this.theme))
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 8, right: 8, top: this.isCompactBar() ? 2 : 3, bottom: this.isCompactBar() ? 2 : 3 })
          .margin({ right: 6, bottom: 4 })
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .backgroundColor(r.active === true ? this.theme.palette.activeChipBg : this.theme.palette.surface.subtleSurface)
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
          .responseRegion({ x: 0, y: -8, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`${r.emoji} ${r.count}`)
          .onClick(() => {
            if (this.onToggleReaction !== undefined) {
              this.onToggleReaction(r.emoji);
            }
          })
        }, (r: LindoFloorReaction) => r.emoji)

        if (this.onOpenReactionPicker !== undefined) {
          Row() {
            LindoIconButton({
              iconName: 'Smile',
              label: '添加表态',
              buttonSize: 'sm',
              onAction: this.onOpenReactionPicker
            })
          }
          .margin({ right: 4, bottom: 4 })
        }

        if (this.childReplyCount > 0 && this.onToggleChildReplies !== undefined) {
          Row({ space: 3 }) {
            Text(`${this.childReplyCount} 条回复`)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12.5, this.theme))
            LindoIcon({
              name: this.childRepliesExpanded ? 'ChevronUp' : 'ChevronDown',
              sizeVp: 13,
              color: this.theme.palette.surface.inkSecondary
            })
          }
          .constraintSize({ minHeight: 36 })
          .alignItems(VerticalAlign.Center)
          .padding({ left: 6, right: 6 })
          .margin({ right: 6, bottom: 4 })
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .responseRegion({ x: 0, y: -4, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`${this.childReplyCount} 条回复`)
          .onClick(() => {
            if (this.onToggleChildReplies !== undefined) {
              this.onToggleChildReplies();
            }
          })
        }
      }
      .layoutWeight(1)

      Row({ space: 2 }) {
        if (this.onToggleLike !== undefined) {
          Row({ space: 4 }) {
            LindoIcon({
              name: this.liked ? 'HeartFilled' : 'Heart',
              sizeVp: this.isCompactBar() ? 15 : 16,
              color: this.liked ? this.theme.palette.semantic.likeFg : this.theme.palette.surface.inkSecondary
            })
            if (this.likeCount > 0) {
              Text(`${this.likeCount}`)
                .fontColor(this.liked ? this.theme.palette.semantic.likeFg : this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(this.isCompactBar() ? 12 : 12.5, this.theme))
            }
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 8, right: 8 })
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.liked ? '取消点赞' : '点赞')
          .onClick(() => {
            if (this.onToggleLike !== undefined) {
              this.onToggleLike();
            }
          })
        }

        if (this.onToggleBookmark !== undefined) {
          LindoIconButton({
            iconName: this.bookmarked ? 'BookmarkFilled' : 'Bookmark',
            label: this.bookmarked ? '取消书签' : '收藏书签',
            buttonSize: 'sm',
            active: this.bookmarked,
            onAction: this.onToggleBookmark
          })
        }

        if (this.hasCopyMenuSlot) {
          this.copyMenuSlot();
        } else if (this.onCopy !== undefined) {
          LindoIconButton({
            iconName: 'Copy',
            label: '复制本楼',
            buttonSize: 'sm',
            onAction: this.onCopy
          })
        }

        if (this.onReply !== undefined) {
          Row({ space: 4 }) {
            LindoIcon({
              name: 'Reply',
              sizeVp: this.isCompactBar() ? 15 : 16,
              color: this.theme.palette.surface.inkSecondary
            })
            Text(this.replyCount > 0 ? `${this.replyCount}` : '回复')
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(this.isCompactBar() ? 12 : 12.5, this.theme))
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ left: 8, right: 8 })
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('回复')
          .onClick(() => {
            if (this.onReply !== undefined) {
              this.onReply();
            }
          })
        }

        if (this.hasExtraActions) {
          this.extraActions();
        }

        if (this.onMore !== undefined) {
          LindoIconButton({
            iconName: 'MoreHoriz',
            label: '更多操作',
            buttonSize: 'sm',
            onAction: this.onMore
          })
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ top: this.isCompactBar() ? 2 : 6 })
    .alignItems(VerticalAlign.Center)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

export type LindoTopicWatchingLevel = 'normal' | 'tracking' | 'watching' | 'muted';

/**
 * LD-TOPIC-ROW: Editorial flat topic row integrating `LindoAvatar`, clickable `LindoCategoryBadge`/`LindoTagChip`,
 * `readDimmed` title treatment, bookmark/watch indicators, and optional `statusSlot`.
 */
@Component
export struct LindoTopicRow {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop title: string = '';
  @Prop authorName: string = '';
  @Prop authorUsername: string = '';
  @Prop authorPrimaryGroup: string = '';
  @Prop authorAvatarSrc: string = '';
  @Prop showAvatar: boolean = true;
  @Prop useDefaultShowAvatar: boolean = true;
  @Prop excerpt: string = '';
  @Prop category: string = '';
  @Prop tags: string[] = [];
  @Prop likes: number = -1;
  @Prop replies: number = -1;
  @Prop views: string = '';
  @Prop timeAgo: string = '';
  @Prop unread: boolean = false;
  @Prop readDimmed: boolean = false;
  @Prop bookmarked: boolean = false;
  @Prop watchingLevel: LindoTopicWatchingLevel = 'normal';
  @Prop pinned: boolean = false;
  @Prop solved: boolean = false;
  @Prop closed: boolean = false;
  @Prop selected: boolean = false;
  @Prop compact: boolean = false;
  @Prop useDefaultCompact: boolean = true;
  @Prop showDivider: boolean = true;
  @Prop hasStatusSlot: boolean = false;
  @Prop testId: string = '';
  authorFlair?: LindoAvatarFlair = undefined;
  @BuilderParam statusSlot: () => void = emptyReadingSlot;
  onSelectCategory?: () => void = undefined;
  onSelectTag?: (tag: string) => void = undefined;
  onAction?: () => void = undefined;

  private isCompact(): boolean {
    return this.useDefaultCompact ? this.theme.defaults.topicRowCompact : this.compact;
  }

  private effectiveShowAvatar(): boolean {
    const enabled: boolean = this.useDefaultShowAvatar ? this.theme.defaults.topicRowShowAvatar : this.showAvatar;
    return enabled && this.authorName.length > 0;
  }

  private hasFooter(): boolean {
    return this.authorName.length > 0 ||
      this.timeAgo.length > 0 ||
      this.category.length > 0 ||
      this.tags.length > 0 ||
      this.likes >= 0 ||
      this.replies >= 0 ||
      this.views.length > 0;
  }

  private authorMetaLine(): string {
    if (this.authorName.length > 0 && this.timeAgo.length > 0) {
      return `${this.authorName} · ${this.timeAgo}`;
    }
    return this.authorName.length > 0 ? this.authorName : this.timeAgo;
  }

  @Builder
  private avatarSlot(): void {
    LindoAvatar({
      name: this.authorName,
      username: this.authorUsername.length > 0 ? this.authorUsername : this.authorName,
      primaryGroupName: this.authorPrimaryGroup,
      imageSrc: this.authorAvatarSrc,
      flair: this.authorFlair,
      sizeVp: this.isCompact() ? LindoAvatarSizes.SM : LindoAvatarSizes.MD
    })
  }

  @Builder
  private topicBody(): void {
    Column({ space: this.hasFooter() || this.excerpt.length > 0 ? 5 : 0 }) {
      Row({ space: 5 }) {
        if (this.pinned) {
          Column() {
            LindoIcon({ name: 'PinFilled', sizeVp: 13, color: this.theme.palette.accent })
          }
          .margin({ top: 4 })
        }
        if (this.closed) {
          Column() {
            LindoIcon({ name: 'Lock', sizeVp: 13, color: this.theme.palette.surface.inkTertiary })
          }
          .margin({ top: 4 })
        }
        if (this.solved) {
          Column() {
            LindoIcon({ name: 'CheckCircle', sizeVp: 13, color: this.theme.palette.semantic.success })
          }
          .margin({ top: 4 })
        }
        Text(this.title)
          .fontColor(this.readDimmed ? this.theme.palette.surface.inkSecondary : this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(this.isCompact() ? 15 : 16, this.theme))
          .lineHeight(lindoReadingFp(this.isCompact() ? 21 : 23, this.theme))
          .fontWeight(this.readDimmed ? FontWeight.Normal : FontWeight.Medium)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.bookmarked) {
          Column() {
            LindoIcon({ name: 'BookmarkFilled', sizeVp: 13, color: this.theme.palette.accent })
          }
          .margin({ top: 4 })
        }
        if (this.watchingLevel === 'watching' || this.watchingLevel === 'tracking') {
          Column() {
            LindoIcon({
              name: this.watchingLevel === 'watching' ? 'BellSelected' : 'Bell',
              sizeVp: 13,
              color: this.watchingLevel === 'watching' ? this.theme.palette.accent : this.theme.palette.surface.inkTertiary
            })
          }
          .margin({ top: 4 })
        } else if (this.watchingLevel === 'muted') {
          Column() {
            LindoIcon({ name: 'EyeOff', sizeVp: 13, color: this.theme.palette.surface.inkTertiary })
          }
          .margin({ top: 4 })
        }
        if (this.hasStatusSlot) {
          this.statusSlot();
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (this.excerpt.length > 0) {
        Text(this.excerpt)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12.5, this.theme))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (this.hasFooter()) {
        Row({ space: 8 }) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            if (this.category.length > 0) {
              Row() {
                LindoCategoryBadge({
                  name: this.category,
                  compact: this.isCompact(),
                  onAction: this.onSelectCategory
                })
              }
              .margin({ right: 6, bottom: 2 })
            }
            ForEach(this.tags.slice(0, 3), (t: string) => {
              Row() {
                LindoTagChip({
                  tag: t,
                  compact: this.isCompact(),
                  onAction: this.onSelectTag !== undefined
                    ? () => {
                      if (this.onSelectTag !== undefined) {
                        this.onSelectTag(t);
                      }
                    }
                    : undefined
                })
              }
              .margin({ right: 6, bottom: 2 })
            }, (t: string) => t)

            if (this.authorMetaLine().length > 0) {
              Text(this.authorMetaLine())
                .fontColor(this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(12, this.theme))
                .maxLines(1)
            }
          }
          .layoutWeight(1)

          if (this.likes >= 0 || this.replies >= 0 || this.views.length > 0) {
            Row({ space: 8 }) {
              if (this.likes >= 0) {
                Row({ space: 3 }) {
                  LindoIcon({ name: 'Heart', sizeVp: 12.5, color: this.theme.palette.surface.inkTertiary })
                  Text(`${this.likes}`)
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                }
                .alignItems(VerticalAlign.Center)
              }
              if (this.replies >= 0) {
                Row({ space: 3 }) {
                  LindoIcon({ name: 'MessageCircle', sizeVp: 12.5, color: this.theme.palette.surface.inkTertiary })
                  Text(`${this.replies}`)
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                }
                .alignItems(VerticalAlign.Center)
              }
              if (this.views.length > 0) {
                Row({ space: 3 }) {
                  LindoIcon({ name: 'Eye', sizeVp: 12.5, color: this.theme.palette.surface.inkTertiary })
                  Text(this.views)
                    .fontColor(this.theme.palette.surface.inkTertiary)
                    .fontSize(lindoMetaFp(12, this.theme))
                }
                .alignItems(VerticalAlign.Center)
              }
            }
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    LindoListRow({
      dense: this.isCompact(),
      selected: this.selected,
      unread: this.unread,
      showDivider: this.showDivider,
      alignTop: this.hasFooter() || this.excerpt.length > 0,
      hasLeading: this.effectiveShowAvatar(),
      hasCustomContent: true,
      hasInteractiveChildren: this.onSelectCategory !== undefined || this.onSelectTag !== undefined || this.hasStatusSlot,
      testId: this.testId,
      leading: () => {
        if (this.effectiveShowAvatar()) {
          this.avatarSlot();
        }
      },
      content: () => {
        this.topicBody();
      },
      onAction: this.onAction
    })
  }
}

export interface LindoLightboxImage {
  readonly src: string;
  readonly alt?: string;
  readonly caption?: string;
}

/**
 * LD-LIGHTBOX: Pure `scrimLightbox` full-screen multi-image gallery viewer with
 * prev/next navigation (`1 / N`), pinch/double-tap zoom, drag-to-pan, custom `actions` slot & retry state.
 */
@Component
export struct LindoImageLightbox {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('onOpenChanged') open: boolean = false;
  @Prop imageSrc: string = '';
  @Prop caption: string = '';
  @Prop images: LindoLightboxImage[] = [];
  @Prop @Watch('onInitialIndexChanged') initialIndex: number = 0;
  @Prop failed: boolean = false;
  @Prop hasActions: boolean = false;
  @Prop testId: string = '';
  @BuilderParam actions: () => void = emptyReadingSlot;
  onIndexChange?: (index: number) => void = undefined;
  onRetry?: () => void = undefined;
  onDismiss?: () => void = undefined;

  @State private coverOpen: boolean = false;
  @State private activeIndex: number = 0;
  @State private zoom: number = 1.0;
  @State private panX: number = 0;
  @State private panY: number = 0;
  @State private loadErrored: boolean = false;
  @State private retryNonce: number = 0;
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private pinchStartZoom: number = 1.0;

  aboutToAppear(): void {
    this.coverOpen = this.open;
    this.activeIndex = clampLindoLightboxIndex(this.initialIndex, this.resolvedImages().length);
  }

  private resolvedImages(): LindoLightboxImage[] {
    if (this.images.length > 0) {
      return this.images;
    }
    if (this.imageSrc.length > 0) {
      return [{ src: this.imageSrc, caption: this.caption }];
    }
    return [];
  }

  private currentImage(): LindoLightboxImage | undefined {
    const list: LindoLightboxImage[] = this.resolvedImages();
    if (list.length === 0) {
      return undefined;
    }
    const idx: number = clampLindoLightboxIndex(this.activeIndex, list.length);
    return list[idx];
  }

  private onDarkInk(): string {
    return LindoTokens.ON_DARK_INK;
  }

  private resetTransform(): void {
    this.zoom = 1.0;
    this.panX = 0;
    this.panY = 0;
    this.loadErrored = false;
  }

  private onOpenChanged(): void {
    this.coverOpen = this.open;
    if (this.open) {
      this.activeIndex = clampLindoLightboxIndex(this.initialIndex, this.resolvedImages().length);
      this.resetTransform();
    }
  }

  private onInitialIndexChanged(): void {
    if (this.open) {
      this.activeIndex = clampLindoLightboxIndex(this.initialIndex, this.resolvedImages().length);
      this.resetTransform();
    }
  }

  private navigateBy(delta: number): void {
    const total: number = this.resolvedImages().length;
    if (total <= 1) {
      return;
    }
    const nextIdx: number = clampLindoLightboxIndex(this.activeIndex + delta, total);
    if (nextIdx !== this.activeIndex) {
      this.activeIndex = nextIdx;
      this.resetTransform();
      if (this.onIndexChange !== undefined) {
        this.onIndexChange(nextIdx);
      }
    }
  }

  private closeLightbox(): void {
    this.coverOpen = false;
    if (this.onDismiss !== undefined) {
      this.onDismiss();
    }
  }

  private resolvedCaption(): string {
    const cur: LindoLightboxImage | undefined = this.currentImage();
    if (cur !== undefined && cur.caption !== undefined && cur.caption.length > 0) {
      return cur.caption;
    }
    return this.caption;
  }

  @Builder
  private lightboxBuilder(): void {
    Column() {
      Row({ space: 6 }) {
        if (this.resolvedImages().length > 1) {
          Text(`${clampLindoLightboxIndex(this.activeIndex, this.resolvedImages().length) + 1} / ${this.resolvedImages().length}`)
            .fontColor(lindoWithAlpha(this.onDarkInk(), 0.88))
            .fontSize(lindoMetaFp(12.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .padding({ left: 8 })
        }

        Blank()

        if (this.hasActions) {
          Row({ space: 4 }) {
            this.actions();
          }
          .alignItems(VerticalAlign.Center)
        }

        LindoIconButton({
          iconName: 'ZoomOut',
          label: '缩小',
          tone: 'on_dark',
          onAction: () => {
            this.zoom = Math.max(0.5, Math.round((this.zoom - 0.25) * 100) / 100);
            if (this.zoom <= 1.0) {
              this.panX = 0;
              this.panY = 0;
            }
          }
        })
        Text(`${Math.round(this.zoom * 100)}%`)
          .fontColor(lindoWithAlpha(this.onDarkInk(), 0.88))
          .fontSize(lindoMetaFp(12, this.theme))
        LindoIconButton({
          iconName: 'ZoomIn',
          label: '放大',
          tone: 'on_dark',
          onAction: () => {
            this.zoom = Math.min(3.0, Math.round((this.zoom + 0.25) * 100) / 100);
          }
        })
        LindoIconButton({
          iconName: 'Close',
          label: '关闭预览',
          tone: 'on_dark',
          onAction: () => {
            this.closeLightbox();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding(12)

      Stack({ alignContent: Alignment.Center }) {
        // Dedicated scrim backdrop layer behind Image/error box so double-tap zoom & error taps are never swallowed
        Column()
          .width('100%')
          .height('100%')
          .onClick(() => {
            this.closeLightbox();
          })

        if (this.failed || this.loadErrored) {
          Column({ space: 10 }) {
            LindoIcon({
              name: 'AlertTriangle',
              sizeVp: 26,
              color: lindoWithAlpha(this.onDarkInk(), 0.8)
            })
            Text('图片加载失败')
              .fontColor(lindoWithAlpha(this.onDarkInk(), 0.88))
              .fontSize(lindoReadingFp(14, this.theme))
            LindoButton({
              text: '重试加载',
              variant: 'tonal',
              buttonSize: 'sm',
              leadingIcon: 'Refresh',
              onAction: () => {
                this.loadErrored = false;
                this.retryNonce += 1;
                if (this.onRetry !== undefined) {
                  this.onRetry();
                }
              }
            })
          }
          .padding(16)
          .alignItems(HorizontalAlign.Center)
          .onClick(() => {
            // Consume taps on the failure panel so backdrop scrim does not close lightbox
          })
        } else if (this.currentImage() !== undefined) {
          ForEach([`${this.activeIndex}_${this.retryNonce}`], (_remountKey: string) => {
            Image(this.currentImage()?.src ?? '')
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .scale({ x: this.zoom, y: this.zoom })
              .translate({ x: this.panX, y: this.panY })
              .animation(this.theme.reduceMotion ? undefined : { duration: 150, curve: Curve.EaseOut })
              .onError(() => {
                this.loadErrored = true;
              })
              .onClick(() => {
                // Consume single taps on image surface so double-tap zoom gesture is not closed by scrim
              })
              .gesture(
                GestureGroup(GestureMode.Parallel,
                  TapGesture({ count: 2 })
                    .onAction(() => {
                      if (this.zoom > 1.05) {
                        this.zoom = 1.0;
                        this.panX = 0;
                        this.panY = 0;
                      } else {
                        this.zoom = 2.0;
                      }
                    }),
                  PinchGesture()
                    .onActionStart(() => {
                      this.pinchStartZoom = this.zoom;
                    })
                    .onActionUpdate((event: GestureEvent) => {
                      this.zoom = Math.max(0.5, Math.min(3.0, Math.round(this.pinchStartZoom * event.scale * 100) / 100));
                      if (this.zoom <= 1.0) {
                        this.panX = 0;
                        this.panY = 0;
                      }
                    }),
                  PanGesture()
                    .onActionStart(() => {
                      this.dragStartX = this.panX;
                      this.dragStartY = this.panY;
                    })
                    .onActionUpdate((event: GestureEvent) => {
                      if (this.zoom > 1.0) {
                        this.panX = this.dragStartX + event.offsetX;
                        this.panY = this.dragStartY + event.offsetY;
                      }
                    })
                )
              )
          }, (remountKey: string) => remountKey)
        }

        if (this.resolvedImages().length > 1) {
          Row() {
            LindoIconButton({
              iconName: 'ChevronLeft',
              label: '上一张图片',
              tone: 'on_dark',
              isEnabled: this.activeIndex > 0,
              onAction: () => {
                this.navigateBy(-1);
              }
            })
            Blank()
            LindoIconButton({
              iconName: 'ChevronRight',
              label: '下一张图片',
              tone: 'on_dark',
              isEnabled: this.activeIndex < this.resolvedImages().length - 1,
              onAction: () => {
                this.navigateBy(1);
              }
            })
          }
          .width('100%')
          .padding({ left: 8, right: 8 })
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding(16)

      if (this.resolvedCaption().length > 0) {
        Text(this.resolvedCaption())
          .fontColor(lindoWithAlpha(this.onDarkInk(), 0.78))
          .fontSize(lindoMetaFp(12.5, this.theme))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 16, right: 16, bottom: 20 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.theme.palette.semantic.scrimLightbox)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }

  build() {
    Column()
      .width(0)
      .height(0)
      .bindContentCover($$this.coverOpen, this.lightboxBuilder(), {
        modalTransition: this.theme.reduceMotion ? ModalTransition.NONE : ModalTransition.ALPHA,
        backgroundColor: Color.Transparent,
        onDisappear: () => {
          if (this.open && this.onDismiss !== undefined) {
            this.onDismiss();
          }
        }
      })
  }
}
