// Lindo UI HarmonyOS NEXT — L5 Patterns: LindoCommandSearch (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  LindoSegmentOption,
  LindoSegmentedControl
} from '../forms/LindoChoiceControls';
import { LindoSearchInput } from '../forms/LindoInput';
import { detectLindoTopicLink } from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoListRow } from '../layout/LindoListRow';
import { LindoModalShell } from '../overlays/LindoModalShell';
import { LindoEmptyState } from '../overlays/LindoStatusFeedback';
import { LindoChip } from '../primitives/LindoBadge';
import { LindoButton } from '../primitives/LindoButton';

export type LindoSearchScope = 'all' | 'users';
export type LindoSearchSort = 'relevance' | 'latest' | 'likes' | 'views';

export interface LindoSearchResultItem {
  readonly id: string;
  readonly title: string;
  readonly meta?: string;
  readonly category?: string;
}

const SEARCH_SCOPE_OPTIONS: LindoSegmentOption[] = [
  { value: 'all', label: '综合' },
  { value: 'users', label: '用户' }
];

interface SortEntry {
  readonly value: LindoSearchSort;
  readonly label: string;
}

const SEARCH_SORT_ENTRIES: SortEntry[] = [
  { value: 'relevance', label: '相关性' },
  { value: 'latest', label: '最新发帖' },
  { value: 'likes', label: '最多获赞' },
  { value: 'views', label: '最多浏览' }
];

/**
 * LD-COMMAND-SEARCH: Global Command Search Panel (1:1 parity with Android Compose):
 * - Built on `LindoModalShell('search')` with elastic height (zero 620vp empty void)
 * - Collapses recent searches to `<= 6` chips by default with expand chip
 * - Instant `linux.do/t/...` direct URL detection & jump row
 */
@Component
export struct LindoCommandSearch {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop open: boolean = false;
  @Prop query: string = '';
  @Prop recentSearches: string[] = [];
  @Prop hotKeywords: string[] = [];
  @Prop hasResults: boolean = false;
  @Prop results: LindoSearchResultItem[] = [];
  @Prop showScopeBar: boolean = true;
  @Prop showSortBar: boolean = true;
  @Prop maxCollapsedRecent: number = 6;
  @Prop hideCloseButton: boolean = true;
  @Prop ariaLabel: string = '全站搜索';
  @Prop testId: string = '';
  onDismiss?: () => void = undefined;
  onQueryChange?: (next: string) => void = undefined;
  onSubmitSearch?: (query: string, scope: LindoSearchScope, sort: LindoSearchSort) => void = undefined;
  onRemoveRecent?: (keyword: string) => void = undefined;
  onClearRecent?: () => void = undefined;
  onSelectResult?: (item: LindoSearchResultItem) => void = undefined;
  onOpenDirectUrl?: (url: string) => void = undefined;

  @State private scope: LindoSearchScope = 'all';
  @State private sort: LindoSearchSort = 'relevance';
  @State private showAllRecent: boolean = false;

  private trimmedQuery(): string {
    return this.query.trim();
  }

  private isDirectUrl(): boolean {
    return detectLindoTopicLink(this.trimmedQuery()) !== undefined;
  }

  private visibleRecent(): string[] {
    if (this.showAllRecent) {
      return this.recentSearches;
    }
    return this.recentSearches.slice(0, this.maxCollapsedRecent);
  }

  private hiddenRecentCount(): number {
    return Math.max(0, this.recentSearches.length - this.visibleRecent().length);
  }

  private triggerSearch(q: string): void {
    const t: string = q.trim();
    if (detectLindoTopicLink(t) !== undefined && this.onOpenDirectUrl !== undefined) {
      this.onOpenDirectUrl(t);
      return;
    }
    if (this.onSubmitSearch !== undefined) {
      this.onSubmitSearch(t, this.scope, this.sort);
    }
  }

  @Builder
  private directLinkLeading(): void {
    LindoIcon({ name: 'Link', sizeVp: 16, color: this.theme.palette.accent })
  }

  @Builder
  private directLinkTrailing(): void {
    LindoIcon({ name: 'ArrowRight', sizeVp: 14, color: this.theme.palette.surface.inkTertiary })
  }

  @Builder
  private categoryChipSlot(cat: string): void {
    LindoChip({ label: cat })
  }

  @Builder
  private searchBody(): void {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column() {
          LindoSearchInput({
            value: this.query,
            onValueChange: this.onQueryChange,
            onSubmit: (v: string) => {
              this.triggerSearch(v);
            }
          })
        }
        .layoutWeight(1)

        LindoButton({
          text: '搜索',
          variant: 'primary',
          buttonSize: 'sm',
          onAction: () => {
            this.triggerSearch(this.query);
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.showScopeBar || this.showSortBar) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          if (this.showScopeBar) {
            Row() {
              LindoSegmentedControl({
                options: SEARCH_SCOPE_OPTIONS,
                selected: this.scope,
                onSelect: (val: string) => {
                  this.scope = val === 'users' ? 'users' : 'all';
                }
              })
            }
            .margin({ right: 8, bottom: 8 })
          }
          if (this.showSortBar) {
            ForEach(SEARCH_SORT_ENTRIES, (s: SortEntry) => {
              Row() {
                LindoChip({
                  label: s.label,
                  selected: this.sort === s.value,
                  onAction: () => {
                    this.sort = s.value;
                  }
                })
              }
              .margin({ right: 6, bottom: 8 })
            }, (s: SortEntry) => s.value)
          }
        }
        .width('100%')
      }

      LindoDivider({ soft: true })

      if (this.isDirectUrl() && this.onOpenDirectUrl !== undefined) {
        LindoListRow({
          title: '直达帖子链接',
          description: this.trimmedQuery(),
          hasLeading: true,
          hasTrailing: true,
          leading: () => {
            this.directLinkLeading();
          },
          trailing: () => {
            this.directLinkTrailing();
          },
          onAction: () => {
            if (this.onOpenDirectUrl !== undefined) {
              this.onOpenDirectUrl(this.trimmedQuery());
            }
          }
        })
      }

      if (this.hasResults && this.trimmedQuery().length > 0) {
        if (this.results.length === 0) {
          LindoEmptyState({
            title: '没有找到匹配内容',
            description: '换个关键词，或直接粘贴 LINUX DO 帖子链接直达。',
            iconName: 'Search',
            compact: true
          })
        } else {
          Column() {
            ForEach(this.results, (item: LindoSearchResultItem, idx: number) => {
              LindoListRow({
                title: item.title,
                description: item.meta ?? '',
                showDivider: idx < this.results.length - 1,
                hasTrailing: item.category !== undefined && item.category.length > 0,
                trailing: () => {
                  if (item.category !== undefined && item.category.length > 0) {
                    this.categoryChipSlot(item.category);
                  }
                },
                onAction: () => {
                  if (this.onSelectResult !== undefined) {
                    this.onSelectResult(item);
                  }
                }
              })
            }, (item: LindoSearchResultItem) => item.id)
          }
          .width('100%')
        }
      } else {
        Column({ space: 12 }) {
          if (this.visibleRecent().length > 0) {
            Column({ space: 8 }) {
              Row() {
                Text('最近搜索')
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(12, this.theme))
                if (this.onClearRecent !== undefined) {
                  Row() {
                    Text('清空记录')
                      .fontColor(this.theme.palette.surface.inkSecondary)
                      .fontSize(lindoMetaFp(12, this.theme))
                      .fontWeight(FontWeight.Medium)
                  }
                  .constraintSize({
                    minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
                    minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
                  })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                  .accessibilityRole(AccessibilityRoleType.BUTTON)
                  .accessibilityText('清空搜索记录')
                  .onClick(() => {
                    if (this.onClearRecent !== undefined) {
                      this.onClearRecent();
                    }
                  })
                }
              }
              .width('100%')
              .justifyContent(FlexAlign.SpaceBetween)
              .alignItems(VerticalAlign.Center)

              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.visibleRecent(), (kw: string) => {
                  Row() {
                    LindoChip({
                      label: kw,
                      onAction: () => {
                        if (this.onQueryChange !== undefined) {
                          this.onQueryChange(kw);
                        }
                        this.triggerSearch(kw);
                      },
                      onRemove: this.onRemoveRecent !== undefined
                        ? () => {
                          if (this.onRemoveRecent !== undefined) {
                            this.onRemoveRecent(kw);
                          }
                        }
                        : undefined
                    })
                  }
                  .margin({ right: 6, bottom: 6 })
                }, (kw: string) => kw)

                if (this.hiddenRecentCount() > 0) {
                  Row() {
                    LindoChip({
                      label: `展开其余 ${this.hiddenRecentCount()} 条`,
                      onAction: () => {
                        this.showAllRecent = true;
                      }
                    })
                  }
                  .margin({ right: 6, bottom: 6 })
                }
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          if (this.hotKeywords.length > 0) {
            Column({ space: 8 }) {
              Text('热门关键词')
                .fontColor(this.theme.palette.surface.inkTertiary)
                .fontSize(lindoMetaFp(12, this.theme))
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.hotKeywords, (kw: string) => {
                  Row() {
                    LindoChip({
                      label: kw,
                      onAction: () => {
                        if (this.onQueryChange !== undefined) {
                          this.onQueryChange(kw);
                        }
                        this.triggerSearch(kw);
                      }
                    })
                  }
                  .margin({ right: 6, bottom: 6 })
                }, (kw: string) => kw)
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
      }
    }
    .width('100%')
  }

  build() {
    LindoModalShell({
      open: this.open,
      modalSize: 'search',
      hideCloseButton: this.hideCloseButton,
      showHeaderDivider: false,
      ariaLabel: this.ariaLabel,
      testId: this.testId,
      content: () => {
        this.searchBody();
      },
      onDismiss: this.onDismiss
    })
  }
}
