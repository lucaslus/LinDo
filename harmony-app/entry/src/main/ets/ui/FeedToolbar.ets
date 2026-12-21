import { RefreshActionIcon } from './RefreshActionIcon';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { FeedSortKey } from '../core/model/LinuxDoModels';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';

export function feedActionWidth(available: number, wide: boolean): number {
  return available < 345 ? 33 : (wide ? 40 : 36);
}

export function feedSortSpacing(available: number, wide: boolean): number {
  return available < 345 ? 8 : (wide ? 16 : 11);
}

class SortTabSpec {
  key: FeedSortKey;
  label: string;

  constructor(key: FeedSortKey, label: string) {
    this.key = key;
    this.label = label;
  }
}
const LOGGED_IN_SORTS: SortTabSpec[] = [
  new SortTabSpec('latest', LinDoCopy.SORT_LATEST),
  new SortTabSpec('hot', LinDoCopy.SORT_HOT),
  new SortTabSpec('top', LinDoCopy.SORT_TOP),
  new SortTabSpec('new', LinDoCopy.SORT_NEW),
  new SortTabSpec('unread', LinDoCopy.SORT_UNREAD),
  new SortTabSpec('follow', LinDoCopy.SORT_FOLLOW)
];

const GUEST_SORTS: SortTabSpec[] = [
  new SortTabSpec('latest', LinDoCopy.SORT_LATEST),
  new SortTabSpec('hot', LinDoCopy.SORT_HOT),
  new SortTabSpec('top', LinDoCopy.SORT_TOP)
];

@Component
export struct FeedToolbar {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop wide: boolean = false;
  @Prop authorized: boolean = false;
  @Prop chromeScale: number = 1;
  @Prop sortKey: FeedSortKey = 'latest';
  @Prop categoryOpen: boolean = false;
  @Prop categorySelected: boolean = false;
  @Prop tagOpen: boolean = false;
  @Prop tagSelected: boolean = false;
  @Prop compact: boolean = false;
  @Prop loading: boolean = false;
  @Prop failed: boolean = false;
  @Prop animate: boolean = true;
  onSort: (key: FeedSortKey) => void = () => {};
  onCategory: () => void = () => {};
  onTag: () => void = () => {};
  onRefresh: () => void = () => {};
  onLayout: () => void = () => {};

  @State private available: number = 345;
  private targetHeight(): number {
    return Math.max(38, 22 * this.chromeScale + 8);
  }

  @Builder
  private control(icon: string, size: number, label: string, active: boolean, action: () => void, id: string) {
    Button() {
      LinDoIcon({ name: icon, sizeVp: size, color: active ? this.palette.activeChipText : this.palette.inkSecondary })
    }
    .type(ButtonType.Normal)
    .padding(0)
    .backgroundColor(Color.Transparent)
    .width(feedActionWidth(this.available, this.wide))
    .height(this.targetHeight())
    .borderRadius(6)
    .id(id)
    .accessibilityText(label)
    .accessibilityDescription(active ? '已选中' : '')
    .onClick(action)
  }

  build() {
    Row() {
      Scroll() {
        Row({ space: feedSortSpacing(this.available, this.wide) }) {
          ForEach(this.authorized ? LOGGED_IN_SORTS : GUEST_SORTS, (spec: SortTabSpec) => {
            Stack({ alignContent: Alignment.Bottom }) {
              Row() {
                Text(spec.label)
                  .fontSize(15.5 * this.chromeScale)
                  .lineHeight(21 * this.chromeScale)
                  .fontWeight(this.sortKey === spec.key ? 600 : FontWeight.Normal)
                  .fontColor(this.sortKey === spec.key ? this.palette.inkPrimary : this.palette.inkSecondary)
                  .maxLines(1)
              }
              .height(this.targetHeight())
              .alignItems(VerticalAlign.Center)

              Row().width(14).height(2.5).borderRadius(1.25).margin({ bottom: 2 })
                .backgroundColor(this.sortKey === spec.key ? this.palette.tabIndicatorColor : Color.Transparent)
            }
            .height(this.targetHeight())
            .id('feed_sort_' + spec.key)
            .accessibilityDescription(this.sortKey === spec.key ? '已选中' : '')
            .onClick(() => this.onSort(spec.key))
          }, (spec: SortTabSpec) => spec.key)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .layoutWeight(1)
      .align(Alignment.Start)
      .margin({ right: 4 })

      this.control('AppsGrid', 22, this.categoryOpen ? '收起分类筛选' : '展开分类筛选',
        this.categoryOpen || this.categorySelected, this.onCategory, 'home_feed_category_filter_btn')
      this.control('FaTag', 17, this.tagOpen ? '收起标签筛选' : '按标签浏览',
        this.tagOpen || this.tagSelected, this.onTag, 'home_feed_tag_filter_btn')
      Stack({ alignContent: Alignment.Center }) {
        RefreshActionIcon({ palette: this.palette, sizeVp: 20, loading: this.loading,
          failed: this.failed, animate: this.animate })
      }
      .width(feedActionWidth(this.available, this.wide))
      .height(this.targetHeight())
      .borderRadius(6)
      .id('home_feed_refresh_btn')
      .enabled(!this.loading)
      .accessibilityText(this.loading ? '刷新中' : '刷新列表')
      .onClick(() => this.onRefresh())
      this.control(this.compact ? 'LayoutCompact' : 'LayoutCards', 19, '切换列表布局', false, this.onLayout, 'home_feed_layout_btn')
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .onAreaChange((_before: Area, area: Area) => {
      const width: number = Number(area.width);
      if (width > 0 && width !== this.available) {
        this.available = width;
      }
    })
  }
}
