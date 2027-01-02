import { CategoryMeta, formatRelativeTime, TopicSummary } from '../core/model/LinuxDoModels';
import { DiscourseClient } from '../core/network/DiscourseClient';
import {
  CategoryVisualSpec,
  DEFAULT_LIGHT_PALETTE,
  formatCompactNumber,
  HIDE_AVATARS_ENABLED_KEY,
  LinDoPalette,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { LinDoIcon } from './LinDoIcon';
import { TopicTitleText } from './TopicTitleText';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { TieredFontScale, TypographyScalePolicy } from '../ui/TypographyScalePolicy';
import { APP_STORAGE_FEED_SCROLLING, APP_STORAGE_READER_SCROLLING } from '../ui/layout/LayoutMetrics';

@Component
struct TopicTagBadge {
  @Prop tag: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  private visual(): TagVisualSpec {
    return resolveOfficialTagVisual(this.tag);
  }

  private iconColor(): string {
    const v: TagVisualSpec = this.visual();
    if (!v.isFallback && v.colorHex.length > 0) {
      return v.colorHex;
    }
    return this.palette.inkTertiary;
  }

  build() {
    Row({ space: 3.5 }) {
      LinDoIcon({
        name: this.visual().iconName,
        sizeVp: this.visual().isFallback ? 9 : 10.5,
        color: this.iconColor()
      })
      Text(this.tag)
        .fontSize(11.2)
        .lineHeight(13.5)
        .fontColor(this.palette.isLightweight ? this.palette.inkTertiary : withHexAlpha(this.palette.inkSecondary, 'E6'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 96 })
    }
    .height(20)
    .padding({ left: 5.5, right: 5.5 })
    .borderRadius(this.palette.isLightweight ? 0 : 4)
    .backgroundColor(
      this.palette.isLightweight
        ? Color.Transparent
        : withHexAlpha(this.palette.isDark ? '#2B2D31' : this.palette.tonalPill, this.palette.isDark ? '7A' : '8C')
    )
    .border({ width: this.palette.isLightweight ? 0.75 : 0, color: this.palette.hairline })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 1:1 复刻 Android `CommunityTopicItem`（Compact 紧凑模式 & Comfortable 宽松模式像素级对齐，
 * 完整对齐 `FloorReadState` 未读/已读降暗模型、`LinDoCategoryLabel` 受限锁与 `·` 规范化、CJK 视觉宽度标签裁剪及按压态反馈）。
 */
@Component
export struct TopicRow {
  @Prop topic: TopicSummary = new TopicSummary();
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop selected: boolean = false;
  @Prop isCompact: boolean = true;
  @StorageProp(HIDE_AVATARS_ENABLED_KEY) private hideAvatars: boolean = false;
  @Prop isWideSplit: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop showExcerpt: boolean = false;
  @Prop showCreatedTime: boolean = false;
  @Prop showBookmarkBadge: boolean = false;
  @Prop isVisitedRead: boolean = false;
  @Prop enableAnimations: boolean = true;
  @Prop scrollScope: 'none' | 'feed' | 'reader' = 'feed';
  onOpenTopic: (topic: TopicSummary) => void = () => {};
  onInspectUser: (username: string) => void = () => {};

  @State private rowPressed: boolean = false;
  private pressTimerId: number = -1;
  private lastAvatarTapAtMs: number = 0;
  private touchDownX: number = 0;
  private touchDownY: number = 0;

  aboutToDisappear(): void {
    this.clearPressTimer();
  }

  private clearPressTimer(): void {
    if (this.pressTimerId >= 0) {
      clearTimeout(this.pressTimerId);
      this.pressTimerId = -1;
    }
  }

  private isContainerScrolling(): boolean {
    if (this.scrollScope === 'none') {
      return false;
    }
    const key: string = this.scrollScope === 'reader' ? APP_STORAGE_READER_SCROLLING : APP_STORAGE_FEED_SCROLLING;
    return AppStorage.get<boolean>(key) === true;
  }

  private computeHasVisited(): boolean {
    return this.isVisitedRead || this.topic.lastReadPostNumber >= 1;
  }

  private computeIsUnread(): boolean {
    const hasVisited: boolean = this.computeHasVisited();
    const effectiveUnseen: boolean = this.topic.unseen && !hasVisited;
    if (effectiveUnseen) {
      return true;
    }
    if (this.topic.unreadPosts <= 0) {
      return false;
    }
    const highest: number = Math.max(this.topic.highestPostNumber, this.topic.postsCount, 1);
    const readFloor: number = Math.max(0, this.topic.lastReadPostNumber);
    const remaining: number = Math.min(this.topic.unreadPosts, Math.max(0, highest - readFloor));
    return remaining > 0;
  }

  private computeReadDimmed(): boolean {
    if (this.computeIsUnread()) {
      return false;
    }
    return this.computeHasVisited();
  }

  private scales(): TieredFontScale {
    return TypographyScalePolicy.tiered(this.fontScale);
  }

  private titleOpacity(): number {
    if (!this.computeReadDimmed()) {
      return 1.0;
    }
    return this.palette.isDark ? 0.58 : 0.52;
  }

  private titleLetterSpacing(): number {
    return this.palette.isDark ? 0.14 : 0.08;
  }

  private solvedBadgeBg(): string {
    const base: string = this.palette.isDark ? '#34D399' : '#059669';
    return withHexAlpha(base, this.computeReadDimmed() ? 'A6' : 'EB');
  }

  private cleanTagName(tag: string): string {
    return tag.startsWith('#') ? tag.substring(1) : tag;
  }

  private visualUnits(text: string): number {
    let units: number = 0;
    for (let i = 0; i < text.length; i++) {
      units += text.charCodeAt(i) > 127 ? 2 : 1;
    }
    return units;
  }

  private fitTags(maxCount: number, maxTotalUnits: number): string[] {
    const catName: string = this.normalizedCategoryName();
    const categoryUnits: number = 2 +
      (catName.toLowerCase().includes('lv') ? 2 : 0) +
      this.visualUnits(catName);
    const out: string[] = [];
    let usedUnits: number = categoryUnits;
    for (let i = 0; i < this.topic.tags.length && out.length < maxCount; i++) {
      const t: string = this.cleanTagName(this.topic.tags[i]).trim();
      if (t.length === 0) {
        continue;
      }
      const tagUnits: number = 3 + this.visualUnits(t);
      if (out.length === 0 || (usedUnits + tagUnits <= maxTotalUnits)) {
        out.push(t);
        usedUnits += tagUnits;
      } else {
        break;
      }
    }
    return out;
  }

  private extraTagCount(shownCount: number): number {
    return Math.max(0, this.topic.tags.length - shownCount);
  }

  private compactVisibleTags(): string[] {
    return this.fitTags(2, 28);
  }

  private comfortVisibleTags(): string[] {
    return this.fitTags(3, 36);
  }

  private isPrivateMessageTopic(): boolean {
    return this.topic.archetype === 'private_message';
  }

  private normalizedCategoryName(): string {
    if (this.isPrivateMessageTopic()) {
      return '私信';
    }
    const raw: string = this.topic.categoryName.trim();
    if (raw.length === 0) {
      return '综合';
    }
    return raw.replace(/,\s*/g, ' · ').trim();
  }

  private isCategoryRestricted(): boolean {
    if (this.isPrivateMessageTopic()) {
      return false;
    }
    const cached: CategoryMeta | undefined = this.topic.categoryId > 0
      ? DiscourseClient.getCategoryById(this.topic.categoryId)
      : undefined;
    if (cached !== undefined) {
      return cached.readRestricted;
    }
    const lower: string = this.topic.categoryName.toLowerCase();
    return lower.includes('lv1') || lower.includes('lv2') || lower.includes('lv3') ||
      lower.includes('深海') || lower.includes('幽域');
  }

  private categoryVisual(): CategoryVisualSpec {
    if (this.isPrivateMessageTopic()) {
      return new CategoryVisualSpec('Inbox', '#0EA5E9');
    }
    const cached: CategoryMeta | undefined = this.topic.categoryId > 0
      ? DiscourseClient.getCategoryById(this.topic.categoryId)
      : undefined;
    const slug: string = cached !== undefined ? cached.slug : '';
    const colorHex: string = this.topic.categoryColorHex.length > 0
      ? this.topic.categoryColorHex
      : (cached !== undefined ? cached.colorHex : '0088CC');
    return resolveOfficialCategoryVisual(this.topic.categoryName, slug, colorHex);
  }

  private repliesCount(): number {
    return Math.max(0, this.topic.replyCount, this.topic.postsCount - 1);
  }

  private relativeTimeLabel(): string {
    return formatRelativeTime(this.topic.lastPostedAtIso);
  }

  private createdDateLabel(): string {
    if (!this.showCreatedTime || this.topic.createdAtIso.length < 10) {
      return '';
    }
    return this.topic.createdAtIso.slice(0, 10);
  }

  private handleOpAvatarTap(): void {
    const uname: string = this.topic.originalPoster.username.trim();
    if (uname.length === 0) {
      return;
    }
    this.lastAvatarTapAtMs = Date.now();
    this.clearPressTimer();
    this.rowPressed = false;
    this.onInspectUser(uname);
  }

  private authorDisplayName(): string {
    const nm: string = this.topic.originalPoster.name.trim();
    if (nm.length > 0) {
      return nm;
    }
    const un: string = this.topic.originalPoster.username.trim();
    return un.length > 0 ? un : 'linux.do';
  }

  private rowBackgroundColor(): string {
    if (this.selected && this.isWideSplit) {
      return this.palette.elevatedCardSurface;
    }
    if (this.selected) {
      return this.palette.subtleSurface;
    }
    return this.isWideSplit ? this.palette.feedSurface : this.palette.cardSurface;
  }

  private pressedBackgroundColor(): string {
    return this.palette.isDark ? '#1A1E28' : '#E9ECF1';
  }

  private unreadDotTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    const disappear: TransitionEffect = TransitionEffect.OPACITY
      .animation({ duration: 850, curve: Curve.FastOutSlowIn })
      .combine(TransitionEffect.scale({ x: 0.85, y: 0.85 }));
    return TransitionEffect.asymmetric(TransitionEffect.IDENTITY, disappear).combine(TransitionEffect.IDENTITY);
  }

  @Builder
  private renderCategoryLabelWithSpec(vis: CategoryVisualSpec) {
    Row({ space: 4 }) {
      LinDoIcon({
        name: vis.iconName,
        sizeVp: 13,
        color: vis.colorHex
      })
      if (this.isCategoryRestricted()) {
        LinDoIcon({
          name: 'FaLock',
          sizeVp: 11,
          color: this.palette.inkSecondary
        })
      }
      Text(this.normalizedCategoryName())
        .fontSize(12.5)
        .lineHeight(14)
        .fontColor(this.palette.isLightweight ? this.palette.inkTertiary : this.palette.inkSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: 124 })
    }
    .height(22)
    .flexShrink(0)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderCategoryLabel() {
    this.renderCategoryLabelWithSpec(this.categoryVisual())
  }

  @Builder
  private renderStatusBadges() {
    if (this.topic.hasAcceptedAnswer) {
      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({ name: 'Check', sizeVp: 8.5, color: this.rowBackgroundColor() })
      }
      .width(13)
      .height(13)
      .borderRadius(6.5)
      .backgroundColor(this.solvedBadgeBg())
      .flexShrink(0)
    }
    if (this.showBookmarkBadge && this.topic.bookmarked) {
      LinDoIcon({ name: 'BookmarkFilled', sizeVp: 13, color: this.palette.brandGold })
        .flexShrink(0)
    }
    if (this.computeIsUnread()) {
      Row()
        .width(7.5)
        .height(7.5)
        .borderRadius(this.palette.isLightweight ? 0 : 3.75)
        .backgroundColor(this.palette.brandGold)
        .flexShrink(0)
        .transition(this.unreadDotTransition())
    }
  }

  build() {
    Column() {
      if (this.isCompact) {
        Row({ space: 9 }) {
          if (!this.hideAvatars) {
            Column() {
              SmartAvatar({
                avatarTemplate: this.topic.originalPoster.avatarTemplate,
                animatedAvatar: this.topic.originalPoster.animatedAvatar,
                motionEnabled: false,
                scrollScope: this.scrollScope,
                username: this.topic.originalPoster.username,
                primaryGroupName: this.topic.originalPoster.primaryGroupName,
                flairUrl: '',
                sizeVp: 34,
                palette: this.palette,
                onTap: () => {
                  this.handleOpAvatarTap();
                }
              })
            }
            .padding({ top: 1.5 })
          }

          Column({ space: 3.5 }) {
            Row({ space: 5 }) {
              if (this.topic.closed || this.topic.archived) {
                Row() {
                  LinDoIcon({
                    name: 'Lock',
                    sizeVp: 12.5,
                    color: this.palette.inkTertiary
                  })
                }
                .margin({ top: 3 })
                .flexShrink(0)
              }
              TopicTitleText({
                title: this.topic.title,
                fancyTitle: this.topic.fancyTitle,
                fontSizeVp: 14.6 * this.scales().reading,
                fontWeightVal: FontWeight.Medium,
                lineHeightVp: 19.6 * this.scales().reading,
                letterSpacingVp: this.titleLetterSpacing(),
                fontColorVal: this.palette.inkPrimary,
                textOpacity: this.titleOpacity(),
                maxLinesVal: 2
              })
                .flexShrink(1)

              if (this.topic.hasAcceptedAnswer || (this.showBookmarkBadge && this.topic.bookmarked) || this.computeIsUnread()) {
                Row({ space: 4 }) {
                  this.renderStatusBadges()
                }
                .margin({ top: 3.5 })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)

            Row({ space: 0 }) {
              this.renderCategoryLabel()

              if (this.compactVisibleTags().length > 0) {
                Column().width(8).flexShrink(0)
                Row({ space: 6 }) {
                  ForEach(this.compactVisibleTags(), (t: string) => {
                    TopicTagBadge({ tag: t, palette: this.palette })
                      .flexShrink(1)
                  }, (t: string, tagIdx: number) => 'ct_' + t + '_' + tagIdx.toString())

                  if (this.extraTagCount(this.compactVisibleTags().length) > 0) {
                    Text('+' + this.extraTagCount(this.compactVisibleTags().length).toString())
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkTertiary)
                      .flexShrink(0)
                  }
                }
                .layoutWeight(1)
                .clip(true)
                .alignItems(VerticalAlign.Center)
              } else {
                Blank()
              }

              Column().width(8).flexShrink(0)

              Row({ space: 3 }) {
                LinDoIcon({
                  name: 'MessageCircle',
                  sizeVp: 14,
                  color: this.palette.inkTertiary
                })
                Text(formatCompactNumber(this.repliesCount()))
                  .fontSize(12.5 * this.scales().meta)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
              }
              .flexShrink(0)
              .alignItems(VerticalAlign.Center)

              if (this.createdDateLabel().length > 0) {
                Column().width(6).flexShrink(0)
                Text('发布 ' + this.createdDateLabel())
                  .fontSize(12.2 * this.scales().meta)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
                  .flexShrink(0)
              }

              if (this.relativeTimeLabel().length > 0) {
                Column().width(6).flexShrink(0)
                Text(this.relativeTimeLabel())
                  .fontSize(12.5 * this.scales().meta)
                  .fontColor(this.palette.inkTertiary)
                  .maxLines(1)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 6.5, bottom: 6.5 })
        .alignItems(VerticalAlign.Top)
      } else {
        Row({ space: 12 }) {
          if (!this.hideAvatars) {
            Column() {
              SmartAvatar({
                avatarTemplate: this.topic.originalPoster.avatarTemplate,
                animatedAvatar: this.topic.originalPoster.animatedAvatar,
                motionEnabled: false,
                scrollScope: this.scrollScope,
                username: this.topic.originalPoster.username,
                primaryGroupName: this.topic.originalPoster.primaryGroupName,
                flairUrl: '',
                sizeVp: 46,
                palette: this.palette,
                onTap: () => {
                  this.handleOpAvatarTap();
                }
              })
            }
            .padding({ top: 2 })
          }

          Column({ space: 6 }) {
            Row({ space: 5 }) {
              if (this.topic.closed || this.topic.archived) {
                Row() {
                  LinDoIcon({
                    name: 'Lock',
                    sizeVp: 12.5,
                    color: this.palette.inkTertiary
                  })
                }
                .margin({ top: 4 })
                .flexShrink(0)
              }
              TopicTitleText({
                title: this.topic.title,
                fancyTitle: this.topic.fancyTitle,
                fontSizeVp: 17 * this.scales().reading,
                fontWeightVal: 600,
                lineHeightVp: 24 * this.scales().reading,
                letterSpacingVp: this.titleLetterSpacing(),
                fontColorVal: this.palette.inkPrimary,
                textOpacity: this.titleOpacity(),
                maxLinesVal: 2
              })
                .flexShrink(1)

              if (this.topic.hasAcceptedAnswer || (this.showBookmarkBadge && this.topic.bookmarked) || this.computeIsUnread()) {
                Row({ space: 5 }) {
                  this.renderStatusBadges()
                }
                .margin({ top: 5.5 })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)

            Row({ space: 0 }) {
              this.renderCategoryLabel()

              if (this.comfortVisibleTags().length > 0) {
                Column().width(8).flexShrink(0)
                Row({ space: 6 }) {
                  ForEach(this.comfortVisibleTags(), (t: string) => {
                    TopicTagBadge({ tag: t, palette: this.palette })
                      .flexShrink(1)
                  }, (t: string, tagIdx: number) => 'ft_' + t + '_' + tagIdx.toString())

                  if (this.extraTagCount(this.comfortVisibleTags().length) > 0) {
                    Text('+' + this.extraTagCount(this.comfortVisibleTags().length).toString())
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkTertiary)
                      .flexShrink(0)
                  }
                }
                .layoutWeight(1)
                .clip(true)
                .alignItems(VerticalAlign.Center)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.showExcerpt && this.topic.excerpt.trim().length > 0) {
              Text(this.topic.excerpt.trim())
                .fontSize(13.8 * this.scales().reading)
                .lineHeight(19.5 * this.scales().reading)
                .fontColor(this.palette.inkSecondary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            Row({ space: 0 }) {
              Text() {
                Span(this.authorDisplayName())
                  .fontSize(12.2 * this.scales().meta)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.inkTertiary)
                  .onClick(() => {
                    this.handleOpAvatarTap();
                  })
                if (this.createdDateLabel().length > 0) {
                  Span(' · 发布 ' + this.createdDateLabel())
                    .fontSize(12.2 * this.scales().meta)
                    .fontColor(this.palette.inkTertiary)
                }
                if (this.relativeTimeLabel().length > 0) {
                  Span(' · ' + this.relativeTimeLabel())
                    .fontSize(12.5 * this.scales().meta)
                    .fontColor(this.palette.inkTertiary)
                }
              }
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)

              Blank()

              Row({ space: 12 }) {
                Row({ space: 3 }) {
                  LinDoIcon({ name: 'Heart', sizeVp: 14, color: this.palette.inkTertiary })
                  Text(formatCompactNumber(this.topic.likeCount))
                    .fontSize(12.5 * this.scales().meta)
                    .fontColor(this.palette.inkTertiary)
                }
                .alignItems(VerticalAlign.Center)

                Row({ space: 3 }) {
                  LinDoIcon({ name: 'MessageCircle', sizeVp: 14, color: this.palette.inkTertiary })
                  Text(formatCompactNumber(this.repliesCount()))
                    .fontSize(12.5 * this.scales().meta)
                    .fontColor(this.palette.inkTertiary)
                }
                .alignItems(VerticalAlign.Center)

                if (this.topic.views > 0) {
                  Row({ space: 3 }) {
                    LinDoIcon({ name: 'Eye', sizeVp: 14, color: this.palette.inkTertiary })
                    Text(formatCompactNumber(this.topic.views))
                      .fontSize(12.5 * this.scales().meta)
                      .fontColor(this.palette.inkTertiary)
                  }
                  .alignItems(VerticalAlign.Center)
                }
              }
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
            }
            .width('100%')
            .margin({ top: 2 })
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 13, bottom: 13 })
        .alignItems(VerticalAlign.Top)
      }

      if (this.showDivider) {
        Divider()
          .color(this.palette.hairline)
          .strokeWidth(0.5)
          .margin({ left: 16, right: 16 })
      }
    }
    .width('100%')
    .backgroundColor(this.rowPressed ? this.pressedBackgroundColor() : this.rowBackgroundColor())
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.clearPressTimer();
        if (this.isContainerScrolling()) {
          return;
        }
        if (ev.touches.length > 0) {
          this.touchDownX = ev.touches[0].x;
          this.touchDownY = ev.touches[0].y;
        } else {
          this.touchDownX = 0;
          this.touchDownY = 0;
        }
        this.pressTimerId = setTimeout(() => {
          this.pressTimerId = -1;
          if (!this.isContainerScrolling()) {
            this.rowPressed = true;
          }
        }, 95);
      } else if (ev.type === TouchType.Move) {
        if (ev.touches.length > 0 &&
          (Math.abs(ev.touches[0].x - this.touchDownX) > 6 || Math.abs(ev.touches[0].y - this.touchDownY) > 6)) {
          this.clearPressTimer();
          if (this.rowPressed) {
            this.rowPressed = false;
          }
        }
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.clearPressTimer();
        if (this.rowPressed) {
          this.rowPressed = false;
        }
      }
    })
    .onClick(() => {
      this.clearPressTimer();
      this.rowPressed = false;
      if (Math.abs(Date.now() - this.lastAvatarTapAtMs) < 160) {
        return;
      }
      this.onOpenTopic(this.topic);
    })
  }
}
