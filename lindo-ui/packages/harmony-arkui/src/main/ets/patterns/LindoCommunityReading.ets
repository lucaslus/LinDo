// Lindo UI HarmonyOS NEXT — L5 Community Reading: FloorActionBar, TopicRow, ImageLightbox (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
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
import { LindoIconButton } from '../primitives/LindoButton';
import {
  LindoCategoryBadge,
  LindoTagChip
} from '../primitives/LindoCommunityPrimitives';

export interface LindoFloorReaction {
  readonly emoji: string;
  readonly count: number;
  readonly active?: boolean;
}

/**
 * LD-FLOOR-BAR: Floor footer action bar (1:1 parity with Android Compose `LindoFloorActionBar`):
 * Every button/reaction/child-replies toggle is optional and enforces >= 44vp mobile hit targets.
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
  @Prop reactions: LindoFloorReaction[] = [];
  onToggleLike?: () => void = undefined;
  onReply?: () => void = undefined;
  onToggleChildReplies?: () => void = undefined;
  onToggleBookmark?: () => void = undefined;
  onCopy?: () => void = undefined;
  onMore?: () => void = undefined;
  onToggleReaction?: (emoji: string) => void = undefined;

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
            Text(r.emoji)
              .fontSize(lindoMetaFp(12, this.theme))
            Text(`${r.count}`)
              .fontColor(r.active === true ? this.theme.palette.activeChipFg : this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
          .alignItems(VerticalAlign.Center)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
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
              sizeVp: 16,
              color: this.liked ? this.theme.palette.semantic.likeFg : this.theme.palette.surface.inkSecondary
            })
            if (this.likeCount > 0) {
              Text(`${this.likeCount}`)
                .fontColor(this.liked ? this.theme.palette.semantic.likeFg : this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(12.5, this.theme))
            }
          }
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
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

        if (this.onCopy !== undefined) {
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
              sizeVp: 16,
              color: this.theme.palette.surface.inkSecondary
            })
            Text(this.replyCount > 0 ? `${this.replyCount}` : '回复')
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12.5, this.theme))
          }
          .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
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
    .padding({ top: 6 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * LD-TOPIC-ROW: Editorial flat topic row integrating `LindoAvatar` + `LindoCategoryBadge` + `LindoTagChip`.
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
  @Prop pinned: boolean = false;
  @Prop solved: boolean = false;
  @Prop closed: boolean = false;
  @Prop selected: boolean = false;
  @Prop compact: boolean = false;
  @Prop useDefaultCompact: boolean = true;
  @Prop showDivider: boolean = true;
  authorFlair?: LindoAvatarFlair = undefined;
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
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoReadingFp(this.isCompact() ? 15 : 16, this.theme))
          .lineHeight(lindoReadingFp(this.isCompact() ? 21 : 23, this.theme))
          .fontWeight(FontWeight.Medium)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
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
                LindoCategoryBadge({ name: this.category, compact: this.isCompact() })
              }
              .margin({ right: 6, bottom: 2 })
            }
            ForEach(this.tags.slice(0, 3), (t: string) => {
              Row() {
                LindoTagChip({ tag: t, compact: this.isCompact() })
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

/**
 * LD-LIGHTBOX: Pure `scrimLightbox` full-screen image viewer with zoom controls & dismiss.
 */
@Component
export struct LindoImageLightbox {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('onOpenChanged') open: boolean = false;
  @Prop imageSrc: string = '';
  @Prop caption: string = '';
  onDismiss?: () => void = undefined;

  @State private coverOpen: boolean = false;
  @State private zoom: number = 1.0;

  aboutToAppear(): void {
    this.coverOpen = this.open;
  }

  private onOpenChanged(): void {
    this.coverOpen = this.open;
    if (this.open) {
      this.zoom = 1.0;
    }
  }

  private closeLightbox(): void {
    this.coverOpen = false;
    if (this.onDismiss !== undefined) {
      this.onDismiss();
    }
  }

  @Builder
  private lightboxBuilder(): void {
    Column() {
      Row({ space: 6 }) {
        LindoIconButton({
          iconName: 'ZoomOut',
          label: '缩小',
          tone: 'on_dark',
          onAction: () => {
            this.zoom = Math.max(0.5, Math.round((this.zoom - 0.25) * 100) / 100);
          }
        })
        Text(`${Math.round(this.zoom * 100)}%`)
          .fontColor(lindoWithAlpha('#FFFFFF', 0.88))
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
      .justifyContent(FlexAlign.End)
      .alignItems(VerticalAlign.Center)
      .padding(12)

      Stack({ alignContent: Alignment.Center }) {
        if (this.imageSrc.length > 0) {
          Image(this.imageSrc)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
            .scale({ x: this.zoom, y: this.zoom })
            .animation(this.theme.reduceMotion ? undefined : { duration: 150, curve: Curve.EaseOut })
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding(16)
      .onClick(() => {
        this.closeLightbox();
      })

      if (this.caption.length > 0) {
        Text(this.caption)
          .fontColor(lindoWithAlpha('#FFFFFF', 0.78))
          .fontSize(lindoMetaFp(12.5, this.theme))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 16, right: 16, bottom: 20 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.theme.palette.semantic.scrimLightbox)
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
