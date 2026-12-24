import { pinnedDrawerWidthVp } from './layout/LayoutMetrics';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { CategoryMeta, TopicSummary } from '../core/model/LinuxDoModels';
import { PinnedTopicEntry, PinnedTopicsStore } from '../core/site/PinnedTopicsStore';
import {
  DEFAULT_LIGHT_PALETTE,
  LinDoPalette,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';
import { SmartAvatar } from './components/SmartAvatarAndBadges';

function normalizeCategoryDotHex(rawHex: string): string {
  const clean: string = rawHex.trim().replace(/^#/, '');
  if (/^[0-9a-fA-F]{6}$/.test(clean)) {
    return '#' + clean.toUpperCase();
  }
  if (/^[0-9a-fA-F]{3}$/.test(clean)) {
    return '#' +
      clean.charAt(0) + clean.charAt(0) +
      clean.charAt(1) + clean.charAt(1) +
      clean.charAt(2) + clean.charAt(2);
  }
  return '#64748B';
}

/**
 * 标品「固定帖子」底部半屏抽屉（1:1 对齐 Android `PinnedTopicsDrawer.kt`）：
 * - 移动端底部半屏全宽，折叠屏/平板宽屏锚定左侧列表底部半屏且不压暗右侧阅读区；
 * - 展示当前账号固定的常用帖子（最多 20 条，零网络请求）；
 * - 每条卡片统一展示作者头像、2 行标题、分类圆点与最多 4 个官方标签芯片；
 * - 支持点击跳转、上下排序与一键取消固定。
 */
@Component
export struct PinnedTopicsSheet {
  @Prop entries: PinnedTopicEntry[] = [];
  @Prop knownTopics: TopicSummary[] = [];
  @Prop categories: CategoryMeta[] = [];
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop isWideSplit: boolean = false;
  @Prop isReaderPaneCollapsed: boolean = false;
  @Prop leftPaneWidthVp: number = 360;
  @Prop windowWidthVp: number = 360;
  @Prop windowHeightVp: number = 720;

  onDismiss: () => void = () => {};
  onSelectTopic: (entry: PinnedTopicEntry) => void = () => {};
  onMoveTopic: (topicId: number, moveUp: boolean) => void = () => {};
  onUnpinTopic: (topicId: number) => void = () => {};

  aboutToAppear(): void {
    DiagnosticLogger.recordBreadcrumb('UI', 'sheet=PinnedTopics');
  }

  private drawerWidthVp(): number {
    return pinnedDrawerWidthVp(this.windowWidthVp, this.leftPaneWidthVp, this.isReaderPaneCollapsed);
  }

  private drawerStartOffsetVp(): number {
    return this.isWideSplit && this.isReaderPaneCollapsed ? (this.windowWidthVp - this.drawerWidthVp()) / 2 : 0;
  }

  private drawerHeightVp(): number {
    const target: number = Math.round(Math.max(480, this.windowHeightVp) * 0.55);
    return Math.min(this.windowHeightVp, Math.max(280, Math.min(560, target)));
  }

  private findKnownTopic(topicId: number): TopicSummary | null {
    for (let i = 0; i < this.knownTopics.length; i++) {
      if (this.knownTopics[i].id === topicId) {
        return this.knownTopics[i];
      }
    }
    return null;
  }

  private findCategoryByName(name: string): CategoryMeta | null {
    const clean: string = name.trim().toLowerCase();
    if (clean.length === 0) {
      return null;
    }
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].name.trim().toLowerCase() === clean) {
        return this.categories[i];
      }
    }
    return null;
  }

  private resolvedTitle(entry: PinnedTopicEntry, live: TopicSummary | null): string {
    if (entry.title.trim().length > 0) {
      return entry.title.trim();
    }
    if (live !== null && live.title.trim().length > 0) {
      return live.title.trim();
    }
    return '话题 #' + entry.topicId.toString();
  }

  private resolvedCategoryName(entry: PinnedTopicEntry, live: TopicSummary | null): string {
    if (entry.categoryName.trim().length > 0) {
      return entry.categoryName.trim();
    }
    if (live !== null && live.categoryName.trim().length > 0) {
      return live.categoryName.trim();
    }
    return '';
  }

  private resolvedCategoryColor(entry: PinnedTopicEntry, live: TopicSummary | null, catName: string): string {
    if (entry.categoryColorHex.trim().length > 0) {
      return normalizeCategoryDotHex(entry.categoryColorHex);
    }
    if (live !== null && live.categoryColorHex.trim().length > 0) {
      return normalizeCategoryDotHex(live.categoryColorHex);
    }
    const matched: CategoryMeta | null = this.findCategoryByName(catName);
    if (matched !== null && matched.colorHex.trim().length > 0) {
      return normalizeCategoryDotHex(matched.colorHex);
    }
    return '#64748B';
  }

  private resolvedTags(entry: PinnedTopicEntry, live: TopicSummary | null): string[] {
    const src: string[] = entry.tags.length > 0
      ? entry.tags
      : (live !== null ? live.tags : []);
    return src.length > 4 ? src.slice(0, 4) : src;
  }

  private resolvedAuthorUsername(entry: PinnedTopicEntry, live: TopicSummary | null): string {
    if (entry.authorUsername.trim().length > 0) {
      return entry.authorUsername.trim();
    }
    if (live !== null && live.originalPoster.username.trim().length > 0) {
      return live.originalPoster.username.trim();
    }
    return '';
  }

  private resolvedAvatarTemplate(entry: PinnedTopicEntry, live: TopicSummary | null): string {
    if (entry.authorAvatarTemplate.trim().length > 0) {
      return entry.authorAvatarTemplate.trim();
    }
    const author: string = this.resolvedAuthorUsername(entry, live).toLowerCase();
    if (live !== null && author.length > 0 && live.originalPoster.username.trim().toLowerCase() === author) {
      return live.originalPoster.avatarTemplate.trim();
    }
    return '';
  }

  @Builder
  private renderRow(entry: PinnedTopicEntry, index: number) {
    Row({ space: 10 }) {
      if (
        this.resolvedAuthorUsername(entry, this.findKnownTopic(entry.topicId)).length > 0 ||
        this.resolvedAvatarTemplate(entry, this.findKnownTopic(entry.topicId)).length > 0
      ) {
        SmartAvatar({
          username: this.resolvedAuthorUsername(entry, this.findKnownTopic(entry.topicId)).length > 0
            ? this.resolvedAuthorUsername(entry, this.findKnownTopic(entry.topicId))
            : 'L',
          avatarTemplate: this.resolvedAvatarTemplate(entry, this.findKnownTopic(entry.topicId)),
          sizeVp: 36,
          palette: this.palette
        })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: 'PinFilled', sizeVp: 16, color: this.palette.brandGold })
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(withHexAlpha(this.palette.brandGold, '24'))
      }

      Column({ space: 5 }) {
        Text(this.resolvedTitle(entry, this.findKnownTopic(entry.topicId)))
          .fontSize(14)
          .lineHeight(19)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (
          this.resolvedCategoryName(entry, this.findKnownTopic(entry.topicId)).length > 0 ||
          this.resolvedTags(entry, this.findKnownTopic(entry.topicId)).length > 0
        ) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            if (this.resolvedCategoryName(entry, this.findKnownTopic(entry.topicId)).length > 0) {
              Row({ space: 4 }) {
                Row()
                  .width(7.5)
                  .height(7.5)
                  .borderRadius(3.75)
                  .backgroundColor(
                    this.resolvedCategoryColor(
                      entry,
                      this.findKnownTopic(entry.topicId),
                      this.resolvedCategoryName(entry, this.findKnownTopic(entry.topicId))
                    )
                  )
                Text(this.resolvedCategoryName(entry, this.findKnownTopic(entry.topicId)))
                  .fontSize(11.5)
                  .fontColor(this.palette.inkSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .margin({ right: 6, bottom: 4 })
            }

            ForEach(
              this.resolvedTags(entry, this.findKnownTopic(entry.topicId)),
              (tag: string) => {
                this.renderTagChip(tag)
              },
              (tag: string) => tag
            )
          }
          .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 0 }) {
        if (this.entries.length > 1) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: 'ChevronUp',
              sizeVp: 15,
              color: index > 0 ? this.palette.inkSecondary : withHexAlpha(this.palette.inkTertiary, '59')
            })
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .enabled(index > 0)
          .onClick(() => {
            if (index > 0) {
              this.onMoveTopic(entry.topicId, true);
            }
          })

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: 'ChevronDown',
              sizeVp: 15,
              color: index < this.entries.length - 1 ? this.palette.inkSecondary : withHexAlpha(this.palette.inkTertiary, '59')
            })
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .enabled(index < this.entries.length - 1)
          .onClick(() => {
            if (index < this.entries.length - 1) {
              this.onMoveTopic(entry.topicId, false);
            }
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'Close',
            sizeVp: 15,
            color: this.palette.inkSecondary
          })
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .onClick(() => {
          this.onUnpinTopic(entry.topicId);
        })
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ left: 11, right: 6, top: 10, bottom: 10 })
    .borderRadius(12)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
    .onClick(() => {
      this.onSelectTopic(entry);
    })
  }

  @Builder
  private renderTagChip(tag: string) {
    Row({ space: 3 }) {
      LinDoIcon({
        name: this.tagIconName(tag),
        sizeVp: 10,
        color: this.tagTintColor(tag)
      })
      Text(tag)
        .fontSize(11)
        .fontColor(this.palette.inkSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .padding({ left: 5.5, right: 5.5, top: 2, bottom: 2 })
    .borderRadius(5)
    .backgroundColor(this.palette.tonalPill)
    .margin({ right: 6, bottom: 4 })
  }

  private tagIconName(tag: string): string {
    const spec: TagVisualSpec = resolveOfficialTagVisual(tag);
    return spec.isFallback ? 'FaTag' : spec.iconName;
  }

  private tagTintColor(tag: string): string {
    const spec: TagVisualSpec = resolveOfficialTagVisual(tag);
    return spec.isFallback ? this.palette.inkTertiary : spec.colorHex;
  }

  build() {
    Stack({ alignContent: this.isWideSplit ? Alignment.BottomStart : Alignment.Bottom }) {
      // 点击遮罩或右侧空白处关闭抽屉；宽屏仅在左侧列表列铺设轻柔暗化遮罩，不压暗右侧阅读区
      Stack({ alignContent: Alignment.TopStart }) {
        Column()
          .width(this.isWideSplit ? this.drawerWidthVp() : '100%')
          .height('100%')
          .margin({ left: this.drawerStartOffsetVp() })
          .backgroundColor(this.palette.isDark ? '#7A000000' : '#3D000000')
      }
      .width('100%')
      .height('100%')
      .onClick(() => {
        this.onDismiss();
      })

      // 底部半屏抽屉卡片
      Column({ space: 0 }) {
        // 顶部拖拽指示横条
        Row() {
          Row()
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.palette.hairline)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 8, bottom: 2 })

        // 顶栏：📌 固定帖子 N/20 + 关闭按钮
        Row() {
          Row({ space: 7 }) {
            LinDoIcon({ name: 'PinFilled', sizeVp: 16, color: this.palette.brandGold })
            Text('固定帖子')
              .fontSize(15)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
            Row() {
              Text(this.entries.length.toString() + '/' + PinnedTopicsStore.MAX_ITEMS.toString())
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkSecondary)
            }
            .padding({ left: 7, right: 7, top: 1.5, bottom: 1.5 })
            .borderRadius(99)
            .backgroundColor(this.palette.tonalPill)
          }
          .alignItems(VerticalAlign.Center)

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 8, top: 6, bottom: 8 })

        Divider()
          .strokeWidth(0.5)
          .color(this.palette.hairline)

        if (this.entries.length === 0) {
          Column({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Pin', sizeVp: 22, color: this.palette.inkTertiary })
            }
            .width(46)
            .height(46)
            .borderRadius(23)
            .backgroundColor(this.palette.subtleSurface)

            Text('暂无固定帖子')
              .fontSize(15)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)

            Text('点击帖子右上角图钉即可固定常看话题')
              .fontSize(12.8)
              .fontColor(this.palette.inkSecondary)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 28, right: 28 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          List({ space: 8 }) {
            ForEach(
              this.entries,
              (entry: PinnedTopicEntry, idx: number) => {
                ListItem() {
                  this.renderRow(entry, idx)
                }
              },
              (entry: PinnedTopicEntry, idx: number) =>
                entry.topicId.toString() + '_' + idx.toString() + '_' + this.entries.length.toString() + '_' +
                entry.title + '_' + entry.categoryName + '_' + entry.tags.join(',')
            )
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .scrollBar(BarState.Off)
        }
      }
      .width(this.isWideSplit ? this.drawerWidthVp() : '100%')
      .height(this.drawerHeightVp())
      .margin({ left: this.drawerStartOffsetVp() })
      .padding({ bottom: this.bottomAvoidVp })
      .borderRadius({ topLeft: 20, topRight: 20 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({
        radius: 22,
        color: this.palette.isDark ? '#66000000' : '#260F172A',
        offsetX: 0,
        offsetY: -4
      })
      .onClick(() => {
        // swallow clicks inside drawer card
      })
    }
    .width('100%')
    .height('100%')
  }
}
