import { TitleGlass } from '../core/theme/ImmersiveGlass';
import { GlassTitleBar } from '../ui/GlassTitleBar';
import { RefreshActionIcon } from '../ui/RefreshActionIcon';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  CategoryMeta,
  DISCOVER_HOT_TAGS,
  EcosystemPortal,
  OFFICIAL_PORTALS,
  TopicSummary
} from '../core/model/LinuxDoModels';
import { DiscourseClient } from '../core/network/DiscourseClient';
import {
  CategoryVisualSpec,
  DEFAULT_LIGHT_PALETTE,
  formatCompactNumber,
  LinDoPalette,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import {
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION,
  HARMONY_REFRESH_OFFSET_VP,
  HARMONY_REFRESH_PULL_DOWN_RATIO
} from '../state/AppState';
import { DEFAULT_DISCOVER_SECTION_ORDER, DiscoverSectionKey } from '../ui/CommunityCustomization';
import { LinDoIcon } from '../ui/components/LinDoIcons';
import { LinDoLoadingIndicator, LinDoMascot, LinDoStatusNotice, LinDoWaveDots } from '../ui/LinDoMascot';
import { TieredFontScale, TypographyScalePolicy } from '../ui/TypographyScalePolicy';

class PairRow<T> {
  left: T;
  right: T | null;

  constructor(left: T, right: T | null) {
    this.left = left;
    this.right = right;
  }
}

@Component
struct DiscoverCategoryCell {
  @Prop cat: CategoryMeta = new CategoryMeta();
  @Prop expanded: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop metaScale: number = 1.0;
  onSelect: () => void = () => {};
  onToggleSub: () => void = () => {};

  private visual(): CategoryVisualSpec {
    return resolveOfficialCategoryVisual(this.cat.name, this.cat.slug, this.cat.colorHex);
  }

  private computeSubHintText(): string {
    const subs: CategoryMeta[] = this.cat.subcategories;
    if (subs.length === 0) {
      return '';
    }
    const lvs: number[] = [];
    let hasCloud: boolean = false;
    for (let i = 0; i < subs.length; i++) {
      const nm: string = subs[i].name;
      if (nm.includes('网盘')) {
        hasCloud = true;
      }
      const m: RegExpMatchArray | null = nm.match(/lv\s*(\d+)/i);
      if (m !== null) {
        const parsed: number = Number(m[1] ?? '');
        if (Number.isFinite(parsed) && parsed > 0 && lvs.indexOf(parsed) < 0) {
          lvs.push(parsed);
        }
      }
    }
    lvs.sort((a: number, b: number) => a - b);
    if (hasCloud && lvs.length > 0) {
      return '网盘/Lv' + lvs[0].toString() + '-' + lvs[lvs.length - 1].toString();
    }
    if (lvs.length >= 2) {
      return 'Lv' + lvs[0].toString() + '-' + lvs[lvs.length - 1].toString();
    }
    if (lvs.length === 1) {
      return 'Lv' + lvs[0].toString();
    }
    return subs.length.toString() + ' 子项';
  }

  build() {
    Row({ space: 6 }) {
      Row({ space: 4 }) {
        LinDoIcon({
          name: this.visual().iconName,
          sizeVp: 14,
          color: this.visual().colorHex
        })
        if (this.cat.readRestricted) {
          LinDoIcon({ name: 'FaLock', sizeVp: 11, color: this.palette.inkSecondary })
        }
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)

      Text(this.cat.name)
        .fontSize(13.5 * this.metaScale)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.cat.subcategories.length > 0) {
        Row({ space: 2 }) {
          Text(this.computeSubHintText())
            .fontSize(11)
            .fontWeight(this.expanded ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.expanded ? this.palette.activeChipText : this.palette.inkTertiary)
            .maxLines(1)
          LinDoIcon({
            name: this.expanded ? 'ChevronUp' : 'ChevronDown',
            sizeVp: 10,
            color: this.expanded ? this.palette.activeChipText : this.palette.inkTertiary
          })
        }
        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
        .borderRadius(4)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .onClick(() => {
          this.onToggleSub();
        })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(10)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Color.Transparent)
    .stateStyles({
      normal: {
        .opacity(1.0)
      },
      pressed: {
        .opacity(0.62)
      }
    })
    .onClick(() => {
      this.onSelect();
    })
  }
}

@Component
struct DiscoverTagCell {
  @Prop tag: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop metaScale: number = 1.0;
  onSelect: () => void = () => {};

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
    Row({ space: 8 }) {
      LinDoIcon({
        name: this.visual().iconName,
        sizeVp: this.visual().isFallback ? 12 : 13.5,
        color: this.iconColor()
      })
      Text(this.tag)
        .fontSize(13.5 * this.metaScale)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(10)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Color.Transparent)
    .stateStyles({
      normal: {
        .opacity(1.0)
      },
      pressed: {
        .opacity(0.62)
      }
    })
    .onClick(() => {
      this.onSelect();
    })
  }
}

@Component
struct DiscoverPortalCell {
  @Prop portal: EcosystemPortal = OFFICIAL_PORTALS[0];
  @Prop isLoggedIn: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop metaScale: number = 1.0;
  onOpen: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      Row({ space: 4 }) {
        LinDoIcon({
          name: this.portal.iconName,
          sizeVp: 16,
          color: this.portal.iconColorHex
        })
        if (this.portal.requiresAuth && !this.isLoggedIn) {
          LinDoIcon({ name: 'FaLock', sizeVp: 11, color: this.palette.inkSecondary })
        }
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)

      Text(this.portal.title)
        .fontSize(13.5 * this.metaScale)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(10)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Color.Transparent)
    .stateStyles({
      normal: {
        .opacity(1.0)
      },
      pressed: {
        .opacity(0.62)
      }
    })
    .onClick(() => {
      this.onOpen();
    })
  }
}

/**
 * 1:1 复刻 Android `CommunityDiscoverScreen`：
 * - 悬浮毛玻璃 `48vp` 顶栏 (`22fp` Bold `"发现"` + 透明 `34vp` `22vp` `Search`，列表从底滑过)；
 * - 热门话题 Top 10（`Flame` `#F97316` + `今日/本周` 分段 + 顶部对齐排名 + `·` 规范化分类 + 受限锁）；
 * - 三组双列细分割线网格（`0.5×22vp` 竖分线、`minHeight: 46vp`）：社区版块（含 `Lv1-3` / `网盘/Lv` 无边框展开条）、热门标签、单行官方生态入口；
 * - 支持下拉刷新与重按底栏平滑回顶。
 */
@Component
export struct DiscoverTabView {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomClearanceVp: number = 96;
  @Prop isLoggedIn: boolean = false;
  @Prop categories: CategoryMeta[] = [];
  @Prop categoriesLoading: boolean = false;
  @Prop hotTopics: TopicSummary[] = [];
  @Prop @Watch('onHotLoadingChanged') hotLoading: boolean = false;
  @Prop hotInitialized: boolean = false;
  @Prop hotPeriod: 'daily' | 'weekly' = 'daily';
  @Prop hotError: string = '';
  @Prop hotChallenge: boolean = false;
  @Prop discoverSectionOrder: DiscoverSectionKey[] = DEFAULT_DISCOVER_SECTION_ORDER;
  @Prop enableAnimations: boolean = true;
  @Prop @Watch('onScrollToTopSignalChanged') scrollToTopSignal: number = 0;

  onSwitchHotPeriod: (period: 'daily' | 'weekly') => void = () => {};
  onRefreshHot: () => void = () => {};
  onTriggerVerify: () => void = () => {};
  onOpenTopic: (topicId: number) => void = () => {};
  onSelectCategory: (cat: CategoryMeta, parent: CategoryMeta | null) => void = () => {};
  onSelectTag: (tag: string) => void = () => {};
  onOpenMiniApps: () => void = () => {};
  onOpenPortal: (portal: EcosystemPortal) => void = () => {};
  onOpenSearch: () => void = () => {};

  @State private expandedParentCategoryId: number = 0;
  @State private headerHeightVp: number = 48;
  @State private pullRefreshing: boolean = false;
  @State private pullRefreshStatus: RefreshStatus = RefreshStatus.Inactive;
  @State private pullDragPastThreshold: boolean = false;
  private scrollController: Scroller = new Scroller();
  private pullFallbackTimerId: number = -1;
  private pullHardFallbackTimerId: number = -1;

  aboutToAppear(): void {
    this.headerHeightVp = this.topAvoidVp + 48;
  }

  aboutToDisappear(): void {
    this.clearPullTimers();
  }

  private clearPullTimers(): void {
    if (this.pullFallbackTimerId >= 0) {
      clearTimeout(this.pullFallbackTimerId);
      this.pullFallbackTimerId = -1;
    }
    if (this.pullHardFallbackTimerId >= 0) {
      clearTimeout(this.pullHardFallbackTimerId);
      this.pullHardFallbackTimerId = -1;
    }
  }

  private onHotLoadingChanged(): void {
    if (!this.hotLoading) {
      this.pullRefreshing = false;
      this.pullRefreshStatus = RefreshStatus.Inactive;
      this.pullDragPastThreshold = false;
      this.clearPullTimers();
    }
  }

  private onScrollToTopSignalChanged(): void {
    if (this.scrollToTopSignal <= 0) {
      return;
    }
    try {
      const yOff: number = this.scrollController.currentOffset().yOffset;
      if (yOff > 4) {
        this.scrollController.scrollTo({
          xOffset: 0,
          yOffset: 0,
          animation: this.enableAnimations
        });
      } else if (!this.hotLoading) {
        this.onRefreshHot();
      }
    } catch (_err) {
      this.scrollController.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: this.enableAnimations
      });
    }
  }

  private scales(): TieredFontScale {
    return TypographyScalePolicy.tiered(this.fontScale);
  }

  private chunkCategories(): Array<PairRow<CategoryMeta>> {
    const rows: Array<PairRow<CategoryMeta>> = [];
    for (let i = 0; i < this.categories.length; i += 2) {
      rows.push(new PairRow<CategoryMeta>(this.categories[i], i + 1 < this.categories.length ? this.categories[i + 1] : null));
    }
    return rows;
  }

  private chunkTags(): Array<PairRow<string>> {
    const rows: Array<PairRow<string>> = [];
    for (let i = 0; i < DISCOVER_HOT_TAGS.length; i += 2) {
      rows.push(new PairRow<string>(DISCOVER_HOT_TAGS[i], i + 1 < DISCOVER_HOT_TAGS.length ? DISCOVER_HOT_TAGS[i + 1] : null));
    }
    return rows;
  }

  private chunkPortals(): Array<PairRow<EcosystemPortal>> {
    const rows: Array<PairRow<EcosystemPortal>> = [];
    for (let i = 0; i < OFFICIAL_PORTALS.length; i += 2) {
      rows.push(new PairRow<EcosystemPortal>(OFFICIAL_PORTALS[i], i + 1 < OFFICIAL_PORTALS.length ? OFFICIAL_PORTALS[i + 1] : null));
    }
    return rows;
  }

  private rankColor(rank: number): string {
    if (rank === 1) {
      return '#EF4444';
    }
    if (rank === 2) {
      return '#F97316';
    }
    if (rank === 3) {
      return '#EAB308';
    }
    return this.palette.inkTertiary;
  }

  private hotTop10(): TopicSummary[] {
    return this.hotTopics.slice(0, 10);
  }

  private findExpandedCategoryInRow(pair: PairRow<CategoryMeta>): CategoryMeta | null {
    if (this.expandedParentCategoryId <= 0) {
      return null;
    }
    if (pair.left.id === this.expandedParentCategoryId && pair.left.subcategories.length > 0) {
      return pair.left;
    }
    if (pair.right !== null && pair.right.id === this.expandedParentCategoryId && pair.right.subcategories.length > 0) {
      return pair.right;
    }
    return null;
  }

  private repliesOf(topic: TopicSummary): number {
    return Math.max(0, topic.replyCount > 0 ? topic.replyCount : topic.postsCount - 1);
  }

  private normalizedTopicCatName(topic: TopicSummary): string {
    const raw: string = topic.categoryName.trim();
    if (raw.length === 0) {
      return '综合';
    }
    return raw.replace(/[,，]\s*/g, ' · ').trim();
  }

  private isTopicCatRestricted(topic: TopicSummary): boolean {
    const cached: CategoryMeta | undefined = topic.categoryId > 0
      ? DiscourseClient.getCategoryById(topic.categoryId)
      : undefined;
    if (cached !== undefined) {
      return cached.readRestricted;
    }
    const lower: string = topic.categoryName.toLowerCase();
    return lower.includes('lv1') || lower.includes('lv2') || lower.includes('lv3');
  }

  private topicCategoryIcon(topic: TopicSummary): string {
    return resolveOfficialCategoryVisual(topic.categoryName, '', topic.categoryColorHex).iconName;
  }

  private topicCategoryColor(topic: TopicSummary): string {
    return resolveOfficialCategoryVisual(topic.categoryName, '', topic.categoryColorHex).colorHex;
  }

  private shortSubLabel(name: string): string {
    const commaIdx: number = name.indexOf(',');
    if (commaIdx >= 0 && commaIdx < name.length - 1) {
      return name.slice(commaIdx + 1).trim();
    }
    const cnCommaIdx: number = name.indexOf('，');
    if (cnCommaIdx >= 0 && cnCommaIdx < name.length - 1) {
      return name.slice(cnCommaIdx + 1).trim();
    }
    return name;
  }

  private isHotLast(idx: number): boolean {
    return idx >= this.hotTop10().length - 1;
  }

  private isCatRowLast(idx: number): boolean {
    return idx >= this.chunkCategories().length - 1;
  }

  private isTagRowLast(idx: number): boolean {
    return idx >= this.chunkTags().length - 1;
  }

  private isPortalRowLast(idx: number): boolean {
    return idx >= this.chunkPortals().length - 1;
  }

  private updateHeaderHeight(area: Area): void {
    const h: number = Number(area.height);
    if (h > 40 && Math.abs(h - this.headerHeightVp) > 1) {
      this.headerHeightVp = h;
    }
  }

  private headerFrostedBg(): string {
    if (this.palette.isLightweight) {
      return this.palette.cardSurface;
    }
    return withHexAlpha(this.palette.cardSurface, this.palette.isDark ? 'CC' : 'D4');
  }

  private pressedRowBg(): string {
    return this.palette.isDark ? '#1A1E28' : '#E9ECF1';
  }

  private glassPillBg(): string {
    return this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#C7101217' : '#CCFAFBFD');
  }

  private glassPillBorder(): string {
    return this.palette.isDark ? '#42969CA8' : '#294F5665';
  }

  private runSafeAnimateTo(durationMs: number, updater: () => void): void {
    if (!this.enableAnimations || durationMs <= 0) {
      updater();
      return;
    }
    try {
      this.getUIContext().animateTo({ duration: durationMs, curve: Curve.FastOutSlowIn }, updater);
    } catch (_err) {
      updater();
    }
  }

  private panelTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .animation({ duration: 200, curve: Curve.FastOutSlowIn })
      .combine(TransitionEffect.translate({ y: -8 }));
  }

  private capsuleTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY
      .animation({ duration: 200, curve: Curve.FastOutSlowIn })
      .combine(TransitionEffect.translate({ y: -12 }))
      .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }));
  }

  private isPullOverlayVisible(): boolean {
    if (this.hotTop10().length === 0 && this.hotLoading) {
      return false;
    }
    if (this.pullRefreshStatus === RefreshStatus.OverDrag || this.pullRefreshStatus === RefreshStatus.Refresh) {
      return true;
    }
    if (this.pullRefreshStatus === RefreshStatus.Drag) {
      return this.pullDragPastThreshold;
    }
    return this.pullRefreshing;
  }

  private isActivelyRefreshing(): boolean {
    return this.pullRefreshing || this.pullRefreshStatus === RefreshStatus.Refresh;
  }

  private pullPillLabel(): string {
    if (this.isActivelyRefreshing()) {
      return LinDoCopy.REFRESHING;
    }
    if (this.pullRefreshStatus === RefreshStatus.OverDrag) {
      return '松开刷新';
    }
    return '下拉刷新';
  }

  @Builder
  private emptyRefreshBuilder() {
    Row().width(1).height(1)
  }

  @Builder
  private renderFloatingPullCapsule() {
    if (this.isPullOverlayVisible()) {
      Row({ space: 6 }) {
        LinDoMascot({
          state: 'refreshing',
          sizeVp: 22,
          compact: true,
          animate: true,
          enableAnimations: this.enableAnimations
        })
        Text(this.pullPillLabel())
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
        if (this.isActivelyRefreshing()) {
          LinDoWaveDots({
            colorHex: this.palette.inkSecondary,
            dotSizeVp: 3.5,
            enableAnimations: this.enableAnimations
          })
        }
      }
      .height(38)
      .padding({ left: 14, right: 14 })
      .borderRadius(19)
      .attributeModifier(new TitleGlass(this.palette, this.glassPillBg(),
        { width: 0.65, color: this.glassPillBorder() },
        { radius: 14, color: this.palette.isDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 4 }))
      .alignItems(VerticalAlign.Center)
      .margin({ top: 8 })
      .hitTestBehavior(HitTestMode.None)
      .transition(this.capsuleTransition())
    }
  }

  private activeSectionOrder(): DiscoverSectionKey[] {
    return this.discoverSectionOrder.length > 0 ? this.discoverSectionOrder : DEFAULT_DISCOVER_SECTION_ORDER;
  }

  private isLastSection(idx: number): boolean {
    return idx >= this.activeSectionOrder().length - 1;
  }

  @Builder
  private renderHotTopicsSection() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        LinDoIcon({ name: 'Flame', sizeVp: 16, color: '#F97316' })
        Text(LinDoCopy.SECTION_HOT_TOPICS)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)

        // 今日 / 本周 分段切换
        Row({ space: 2 }) {
          Text(LinDoCopy.PERIOD_DAILY)
            .fontSize(11.5)
            .fontWeight(this.hotPeriod === 'daily' ? 600 : FontWeight.Normal)
            .fontColor(this.hotPeriod === 'daily' ? this.palette.inkPrimary : this.palette.inkSecondary)
            .padding({ left: 9, right: 9, top: 3, bottom: 3 })
            .borderRadius(6)
            .backgroundColor(this.hotPeriod === 'daily' ? this.palette.cardSurface : Color.Transparent)
            .animation({
              duration: this.enableAnimations ? 160 : 0,
              curve: Curve.FastOutSlowIn
            })
            .onClick(() => {
              if (!this.hotLoading && this.hotPeriod !== 'daily') {
                this.onSwitchHotPeriod('daily');
              }
            })

          Text(LinDoCopy.PERIOD_WEEKLY)
            .fontSize(11.5)
            .fontWeight(this.hotPeriod === 'weekly' ? 600 : FontWeight.Normal)
            .fontColor(this.hotPeriod === 'weekly' ? this.palette.inkPrimary : this.palette.inkSecondary)
            .padding({ left: 9, right: 9, top: 3, bottom: 3 })
            .borderRadius(6)
            .backgroundColor(this.hotPeriod === 'weekly' ? this.palette.cardSurface : Color.Transparent)
            .animation({
              duration: this.enableAnimations ? 160 : 0,
              curve: Curve.FastOutSlowIn
            })
            .onClick(() => {
              if (!this.hotLoading && this.hotPeriod !== 'weekly') {
                this.onSwitchHotPeriod('weekly');
              }
            })
        }
        .padding(2)
        .borderRadius(8)
        .backgroundColor(this.palette.subtleSurface)

        Stack({ alignContent: Alignment.Center }) {
          RefreshActionIcon({ palette: this.palette, sizeVp: 15, loading: this.hotLoading,
            failed: this.hotError.length > 0 || this.hotChallenge, animate: this.enableAnimations })
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .enabled(!this.hotLoading)
        .accessibilityText('刷新热门话题')
        .stateStyles({
          normal: {
            .opacity(1.0)
          },
          pressed: {
            .opacity(0.6)
          }
        })
        .onClick(() => {
          if (!this.hotLoading) {
            this.onRefreshHot();
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 10, top: 12, bottom: 6 })
      .alignItems(VerticalAlign.Center)

      if ((this.hotLoading || !this.hotInitialized) && this.hotTop10().length === 0) {
        Row() {
          LinDoLoadingIndicator({
            label: LinDoCopy.LOADING,
            palette: this.palette,
            enableAnimations: this.enableAnimations,
            compact: false
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 12, bottom: 12 })
      } else if ((this.hotChallenge || this.hotError.length > 0) && this.hotTop10().length === 0) {
        LinDoStatusNotice({
          message: this.hotError.length > 0 ? this.hotError : '需要完成站点安全验证',
          iconName: this.hotChallenge ? 'ShieldCheck' : 'InfoCircle',
          actionLabel: this.hotChallenge ? LinDoCopy.GO_VERIFY : LinDoCopy.RETRY,
          actionIconName: this.hotChallenge ? 'ShieldCheck' : 'Refresh',
          emphasizeAction: this.hotChallenge,
          showAction: true,
          secondaryActionLabel: this.hotChallenge ? LinDoCopy.RETRY : '',
          secondaryActionIconName: this.hotChallenge ? 'Refresh' : '',
          palette: this.palette,
          compact: true,
          onAction: () => {
            if (this.hotChallenge) {
              this.onTriggerVerify();
            } else {
              this.onRefreshHot();
            }
          },
          onSecondaryAction: () => {
            this.onRefreshHot();
          }
        })
      } else if (this.hotTop10().length === 0) {
        Text('暂无热门话题，点击右上角刷新试试')
          .fontSize(12.5)
          .fontColor(this.palette.inkTertiary)
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 14 })
      } else {
        Column() {
          ForEach(this.hotTop10(), (hot: TopicSummary, idx: number) => {
            Column() {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Text((idx + 1).toString())
                    .fontSize(idx < 3 ? 13.5 : 12.5)
                    .fontWeight(idx < 3 ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.rankColor(idx + 1))
                }
                .constraintSize({ minWidth: 20 })
                .padding({ top: 2 })

                Column({ space: 3 }) {
                  Text(hot.title)
                    .fontSize(13.8 * this.scales().reading)
                    .lineHeight(19 * this.scales().reading)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  Row({ space: 8 }) {
                    Row({ space: 4 }) {
                      LinDoIcon({
                        name: this.topicCategoryIcon(hot),
                        sizeVp: 10,
                        color: this.topicCategoryColor(hot)
                      })
                      if (this.isTopicCatRestricted(hot)) {
                        LinDoIcon({
                          name: 'FaLock',
                          sizeVp: 8.5,
                          color: this.palette.inkSecondary
                        })
                      }
                      Text(this.normalizedTopicCatName(hot))
                        .fontSize(12.5)
                        .fontColor(this.palette.inkSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: 140 })
                    }
                    .alignItems(VerticalAlign.Center)

                    Text(this.repliesOf(hot).toString() + ' 回复 · ' + formatCompactNumber(hot.views) + ' 浏览')
                      .fontSize(11.2)
                      .fontColor(this.palette.inkTertiary)
                      .maxLines(1)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .alignItems(VerticalAlign.Top)
              .backgroundColor(this.palette.cardSurface)
              .stateStyles({
                normal: {
                  .opacity(1.0)
                },
                pressed: {
                  .opacity(0.65)
                }
              })
              .onClick(() => {
                this.onOpenTopic(hot.id);
              })

              if (!this.isHotLast(idx)) {
                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
              }
            }
          }, (hot: TopicSummary, idx: number) =>
            'hot_' + idx.toString() + '_' + hot.id.toString() + '_' + hot.postsCount.toString() + '_' +
              hot.views.toString() + '_' + (this.isHotLast(idx) ? 'L' : 'M'))
        }
        .width('100%')
        .backgroundColor(this.palette.cardSurface)
      }
    }
    .width('100%')
  }

  @Builder
  private renderCategoriesSection() {
    Column({ space: 0 }) {
      Text(LinDoCopy.SECTION_COMMUNITY_CATEGORIES)
        .fontSize(18 * this.scales().chrome)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.inkPrimary)
        .width('100%')
        .padding({ left: 16, right: 16, top: 18, bottom: 8 })

      if (this.categoriesLoading && this.categories.length === 0) {
        LinDoLoadingIndicator({
          label: LinDoCopy.LOADING,
          palette: this.palette,
          enableAnimations: this.enableAnimations,
          compact: true
        })
      } else if (this.categories.length === 0) {
        Text('暂无社区版块，下拉刷新重试')
          .fontSize(12.5)
          .fontColor(this.palette.inkTertiary)
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 12 })
      } else {
        Column() {
          ForEach(this.chunkCategories(), (pair: PairRow<CategoryMeta>, rowIdx: number) => {
            Column() {
              Row() {
                DiscoverCategoryCell({
                  cat: pair.left,
                  expanded: this.expandedParentCategoryId === pair.left.id,
                  palette: this.palette,
                  metaScale: this.scales().meta,
                  onSelect: () => {
                    this.onSelectCategory(pair.left, pair.left.subcategories.length > 0 ? pair.left : null);
                  },
                  onToggleSub: () => {
                    const nextId: number =
                      this.expandedParentCategoryId === pair.left.id ? 0 : pair.left.id;
                    this.runSafeAnimateTo(200, () => {
                      this.expandedParentCategoryId = nextId;
                    });
                  }
                })
                .layoutWeight(1)

                Column().width(0.5).height(22).backgroundColor(this.palette.hairline)

                if (pair.right !== null) {
                  DiscoverCategoryCell({
                    cat: pair.right,
                    expanded: this.expandedParentCategoryId === pair.right.id,
                    palette: this.palette,
                    metaScale: this.scales().meta,
                    onSelect: () => {
                      if (pair.right !== null) {
                        this.onSelectCategory(pair.right, pair.right.subcategories.length > 0 ? pair.right : null);
                      }
                    },
                    onToggleSub: () => {
                      if (pair.right !== null) {
                        const rightId: number = pair.right.id;
                        const nextId: number =
                          this.expandedParentCategoryId === rightId ? 0 : rightId;
                        this.runSafeAnimateTo(200, () => {
                          this.expandedParentCategoryId = nextId;
                        });
                      }
                    }
                  })
                  .layoutWeight(1)
                } else {
                  Blank().layoutWeight(1)
                }
              }
              .width('100%')
              .padding({ left: 6, right: 6 })
              .alignItems(VerticalAlign.Center)

              if (this.findExpandedCategoryInRow(pair) !== null) {
                Scroll() {
                  Row({ space: 16 }) {
                    Text((this.findExpandedCategoryInRow(pair) as CategoryMeta).name + '：')
                      .fontSize(12)
                      .fontWeight(600)
                      .fontColor(this.palette.inkSecondary)

                    Text(LinDoCopy.ALL_LABEL)
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.activeChipText)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .onClick(() => {
                        const parent: CategoryMeta = this.findExpandedCategoryInRow(pair) as CategoryMeta;
                        this.runSafeAnimateTo(200, () => {
                          this.expandedParentCategoryId = 0;
                        });
                        this.onSelectCategory(parent, parent);
                      })

                    ForEach((this.findExpandedCategoryInRow(pair) as CategoryMeta).subcategories, (sub: CategoryMeta) => {
                      Row({ space: 3 }) {
                        if (sub.readRestricted) {
                          LinDoIcon({ name: 'FaLock', sizeVp: 10, color: this.palette.inkSecondary })
                        }
                        Text(this.shortSubLabel(sub.name))
                          .fontSize(12.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.inkPrimary)
                      }
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => {
                        const parent: CategoryMeta | null = this.findExpandedCategoryInRow(pair);
                        this.runSafeAnimateTo(200, () => {
                          this.expandedParentCategoryId = 0;
                        });
                        this.onSelectCategory(sub, parent);
                      })
                    }, (sub: CategoryMeta) => sub.id.toString())
                  }
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .alignItems(VerticalAlign.Center)
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring)
                .width('100%')
                .transition(this.panelTransition())
              }

              if (!this.isCatRowLast(rowIdx)) {
                Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
              }
            }
          }, (pair: PairRow<CategoryMeta>, rowIdx: number) =>
            'catpair_' + rowIdx.toString() + '_' + pair.left.id.toString() + '_' +
              (pair.right !== null ? pair.right.id.toString() : '0') + '_' + (this.isCatRowLast(rowIdx) ? 'L' : 'M'))
        }
        .width('100%')
        .backgroundColor(this.palette.cardSurface)
      }
    }
    .width('100%')
  }

  @Builder
  private renderTagsSection() {
    Column({ space: 0 }) {
      Text(LinDoCopy.SECTION_HOT_TAGS)
        .fontSize(18 * this.scales().chrome)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.inkPrimary)
        .width('100%')
        .padding({ left: 16, right: 16, top: 18, bottom: 8 })

      Column() {
        ForEach(this.chunkTags(), (pair: PairRow<string>, rowIdx: number) => {
          Column() {
            Row() {
              DiscoverTagCell({
                tag: pair.left,
                palette: this.palette,
                metaScale: this.scales().meta,
                onSelect: () => {
                  this.onSelectTag(pair.left);
                }
              })
              .layoutWeight(1)

              Column().width(0.5).height(22).backgroundColor(this.palette.hairline)

              if (pair.right !== null) {
                DiscoverTagCell({
                  tag: pair.right,
                  palette: this.palette,
                  metaScale: this.scales().meta,
                  onSelect: () => {
                    if (pair.right !== null) {
                      this.onSelectTag(pair.right);
                    }
                  }
                })
                .layoutWeight(1)
              } else {
                Blank().layoutWeight(1)
              }
            }
            .width('100%')
            .padding({ left: 6, right: 6 })
            .alignItems(VerticalAlign.Center)

            if (!this.isTagRowLast(rowIdx)) {
              Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
            }
          }
        }, (pair: PairRow<string>, rowIdx: number) => 'tagpair_' + rowIdx.toString() + '_' + pair.left + '_' + (pair.right ?? '') + '_' + (this.isTagRowLast(rowIdx) ? 'l' : 'm'))
      }
      .width('100%')
      .backgroundColor(this.palette.cardSurface)
    }
    .width('100%')
  }

  @Builder
  private renderEcosystemSection() {
    Column({ space: 0 }) {
      Text(LinDoCopy.SECTION_OFFICIAL_ECOSYSTEM)
        .fontSize(18 * this.scales().chrome)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.inkPrimary)
        .width('100%')
        .padding({ left: 16, right: 16, top: 18, bottom: 8 })

      Column() {
        ForEach(this.chunkPortals(), (pair: PairRow<EcosystemPortal>, rowIdx: number) => {
          Column() {
            Row() {
              DiscoverPortalCell({
                portal: pair.left,
                isLoggedIn: this.isLoggedIn,
                palette: this.palette,
                metaScale: this.scales().meta,
                onOpen: () => {
                  this.onOpenPortal(pair.left);
                }
              })
              .layoutWeight(1)

              Column().width(0.5).height(22).backgroundColor(this.palette.hairline)

              if (pair.right !== null) {
                DiscoverPortalCell({
                  portal: pair.right,
                  isLoggedIn: this.isLoggedIn,
                  palette: this.palette,
                  metaScale: this.scales().meta,
                  onOpen: () => {
                    if (pair.right !== null) {
                      this.onOpenPortal(pair.right);
                    }
                  }
                })
                .layoutWeight(1)
              } else {
                Blank().layoutWeight(1)
              }
            }
            .width('100%')
            .padding({ left: 6, right: 6 })
            .alignItems(VerticalAlign.Center)

            if (!this.isPortalRowLast(rowIdx)) {
              Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 16, right: 16 })
            }
          }
        }, (pair: PairRow<EcosystemPortal>, rowIdx: number) => 'portal_' + rowIdx.toString() + '_' + pair.left.id)
      }
      .width('100%')
      .backgroundColor(this.palette.cardSurface)
    }
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Refresh({ refreshing: $$this.pullRefreshing, builder: this.emptyRefreshBuilder() }) {
        Scroll(this.scrollController) {
          Column() {
            Column({ space: 0 }) {
              Column().height(this.headerHeightVp)

              ForEach(this.activeSectionOrder(), (sec: DiscoverSectionKey, secIdx: number) => {
                Column({ space: 0 }) {
                  if (sec === 'HOT_TOPICS') {
                    this.renderHotTopicsSection()
                  } else if (sec === 'CATEGORIES') {
                    this.renderCategoriesSection()
                  } else if (sec === 'TAGS') {
                    this.renderTagsSection()
                  } else {
                    this.renderEcosystemSection()
                  }
                  if (!this.isLastSection(secIdx)) {
                    Column().height(8)
                    Divider().color(this.palette.hairline).strokeWidth(0.5)
                  }
                }
                .width('100%')
              }, (sec: DiscoverSectionKey, secIdx: number) => 'dsec_' + sec + '_' + secIdx.toString() + '_' + (this.isLastSection(secIdx) ? 'L' : 'M'))

              Column().height(Math.max(128, this.bottomClearanceVp + 32))
            }
            .width('100%')
            .constraintSize({ maxWidth: 960 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .pullDownRatio(HARMONY_REFRESH_PULL_DOWN_RATIO)
      .refreshOffset(HARMONY_REFRESH_OFFSET_VP)
      .pullToRefresh(true)
      .onOffsetChange((offset: number) => {
        const crossed: boolean = offset >= 24;
        if (this.pullDragPastThreshold !== crossed) {
          this.pullDragPastThreshold = crossed;
        }
      })
      .onStateChange((status: RefreshStatus) => {
        this.pullRefreshStatus = status;
        if (status === RefreshStatus.Inactive || status === RefreshStatus.Done) {
          this.pullDragPastThreshold = false;
        }
      })
      .onRefreshing(() => {
        this.pullRefreshing = true;
        this.onRefreshHot();
        this.clearPullTimers();
        this.pullFallbackTimerId = setTimeout(() => {
          this.pullFallbackTimerId = -1;
          if (!this.hotLoading) {
            this.pullRefreshing = false;
            this.pullRefreshStatus = RefreshStatus.Inactive;
            this.pullDragPastThreshold = false;
          }
        }, 3500);
        this.pullHardFallbackTimerId = setTimeout(() => {
          this.pullHardFallbackTimerId = -1;
          this.pullRefreshing = false;
          this.pullRefreshStatus = RefreshStatus.Inactive;
          this.pullDragPastThreshold = false;
        }, 15000);
      })
      .width('100%')
      .height('100%')

      GlassTitleBar({
        palette: this.palette,
        heightVp: this.headerHeightVp,
        surfaceColor: this.headerFrostedBg(),
        surfaceBorder: { width: { bottom: 0.5 }, color: withHexAlpha(this.palette.hairline, this.palette.isDark ? 'C7' : 'D9') },
        surfaceShadow: { radius: 8, color: this.palette.isDark ? '#26000000' : '#0D0F172A', offsetX: 0, offsetY: 2 }
      })

      Column() {
        Column() {
          Row() {
            Text(LinDoCopy.TAB_DISCOVER)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .letterSpacing(-0.4)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)

            Row({ space: 5 }) {
              LinDoIcon({ name: 'AppsGrid', sizeVp: 19, color: this.palette.inkPrimary })
              Text('微应用').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).maxLines(1)
            }
            .height(40).padding({ left: 4, right: 4 })
            .borderRadius(6)
            .id('discover_mini_apps')
            .onClick(() => this.onOpenMiniApps())

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Search', sizeVp: 22, color: this.palette.inkPrimary })
            }
            .margin({ left: 14 })
            .width(34)
            .height(34)
            .borderRadius(17)
            .id('discover_search')
            .accessibilityText('搜索')
            .stateStyles({
              normal: {
                .opacity(1.0)
              },
              pressed: {
                .opacity(0.65)
              }
            })
            .onClick(() => {
              this.onOpenSearch();
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: 960 })
          .height(48)
          .padding({ left: 16, right: 16 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ top: this.topAvoidVp })
        .hitTestBehavior(HitTestMode.Transparent)
        .onAreaChange((_oldA: Area, newA: Area) => {
          this.updateHeaderHeight(newA);
        })
        this.renderFloatingPullCapsule()
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.cardSurface)
  }
}
