import { LinDoCopy } from '../core/copy/LinDoCopy';
import { TopicDetail, TopicSummary } from '../core/model/LinuxDoModels';
import { TopicBackStackEntry, TopicReaderBackStack } from '../core/site/TopicReaderBackStack';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';
import { ExpandableSettingRow, SettingsToggleRow } from './SettingsControls';

export { TopicBackStackEntry, TopicReaderBackStack };

export type NavigationItemKey = 'HOME' | 'DISCOVER' | 'PUBLISH' | 'MESSAGES' | 'PROFILE';

export const DEFAULT_NAV_ORDER: NavigationItemKey[] = [
  'HOME',
  'DISCOVER',
  'PUBLISH',
  'MESSAGES',
  'PROFILE'
];

export function navItemDisplayLabel(item: NavigationItemKey): string {
  switch (item) {
    case 'HOME':
      return LinDoCopy.TAB_HOME;
    case 'DISCOVER':
      return LinDoCopy.TAB_DISCOVER;
    case 'PUBLISH':
      return LinDoCopy.TAB_PUBLISH;
    case 'MESSAGES':
      return LinDoCopy.TAB_MESSAGES;
    case 'PROFILE':
      return LinDoCopy.TAB_PROFILE;
  }
}

export function navItemIconName(item: NavigationItemKey): string {
  switch (item) {
    case 'HOME':
      return 'Home';
    case 'DISCOVER':
      return 'Compass';
    case 'PUBLISH':
      return 'Plus';
    case 'MESSAGES':
      return 'Bell';
    case 'PROFILE':
      return 'User';
  }
}

export function parseNavOrder(csv: string): NavigationItemKey[] {
  const seen: Set<NavigationItemKey> = new Set<NavigationItemKey>();
  const out: NavigationItemKey[] = [];
  const parts: string[] = csv.split(',');
  for (let i = 0; i < parts.length; i++) {
    const token: string = parts[i].trim().toUpperCase();
    if (
      (token === 'HOME' || token === 'DISCOVER' || token === 'PUBLISH' || token === 'MESSAGES' || token === 'PROFILE') &&
      !seen.has(token as NavigationItemKey)
    ) {
      const k: NavigationItemKey = token as NavigationItemKey;
      seen.add(k);
      out.push(k);
    }
  }
  for (let i = 0; i < DEFAULT_NAV_ORDER.length; i++) {
    const defKey: NavigationItemKey = DEFAULT_NAV_ORDER[i];
    if (!seen.has(defKey)) {
      out.push(defKey);
    }
  }
  return out;
}

export function serializeNavOrder(order: NavigationItemKey[]): string {
  return order.join(',');
}

export function moveNavOrderItem(order: NavigationItemKey[], fromIndex: number, toIndex: number): NavigationItemKey[] {
  if (fromIndex < 0 || fromIndex >= order.length || toIndex < 0 || toIndex >= order.length || fromIndex === toIndex) {
    return order.slice();
  }
  const next: NavigationItemKey[] = order.slice();
  const item: NavigationItemKey = next.splice(fromIndex, 1)[0];
  next.splice(toIndex, 0, item);
  return next;
}

export type DiscoverSectionKey = 'HOT_TOPICS' | 'CATEGORIES' | 'TAGS' | 'ECOSYSTEM';

export const DEFAULT_DISCOVER_SECTION_ORDER: DiscoverSectionKey[] = [
  'HOT_TOPICS',
  'CATEGORIES',
  'TAGS',
  'ECOSYSTEM'
];

export function discoverSectionDisplayLabel(sec: DiscoverSectionKey): string {
  switch (sec) {
    case 'HOT_TOPICS':
      return LinDoCopy.SECTION_HOT_TOPICS;
    case 'CATEGORIES':
      return LinDoCopy.SECTION_COMMUNITY_CATEGORIES;
    case 'TAGS':
      return LinDoCopy.SECTION_HOT_TAGS;
    case 'ECOSYSTEM':
      return LinDoCopy.SECTION_OFFICIAL_ECOSYSTEM;
  }
}

export function discoverSectionIconName(sec: DiscoverSectionKey): string {
  switch (sec) {
    case 'HOT_TOPICS':
      return 'Flame';
    case 'CATEGORIES':
      return 'LayoutCards';
    case 'TAGS':
      return 'Tag';
    case 'ECOSYSTEM':
      return 'Globe';
  }
}

export function parseDiscoverSectionOrder(csv: string): DiscoverSectionKey[] {
  const seen: Set<DiscoverSectionKey> = new Set<DiscoverSectionKey>();
  const out: DiscoverSectionKey[] = [];
  const parts: string[] = csv.split(',');
  for (let i = 0; i < parts.length; i++) {
    const token: string = parts[i].trim().toUpperCase();
    if (
      (token === 'HOT_TOPICS' || token === 'CATEGORIES' || token === 'TAGS' || token === 'ECOSYSTEM') &&
      !seen.has(token as DiscoverSectionKey)
    ) {
      const k: DiscoverSectionKey = token as DiscoverSectionKey;
      seen.add(k);
      out.push(k);
    }
  }
  for (let i = 0; i < DEFAULT_DISCOVER_SECTION_ORDER.length; i++) {
    const defKey: DiscoverSectionKey = DEFAULT_DISCOVER_SECTION_ORDER[i];
    if (!seen.has(defKey)) {
      out.push(defKey);
    }
  }
  return out;
}

export function serializeDiscoverSectionOrder(order: DiscoverSectionKey[]): string {
  return order.join(',');
}

export function moveDiscoverSectionItem(order: DiscoverSectionKey[], fromIndex: number, toIndex: number): DiscoverSectionKey[] {
  if (fromIndex < 0 || fromIndex >= order.length || toIndex < 0 || toIndex >= order.length || fromIndex === toIndex) {
    return order.slice();
  }
  const next: DiscoverSectionKey[] = order.slice();
  const item: DiscoverSectionKey = next.splice(fromIndex, 1)[0];
  next.splice(toIndex, 0, item);
  return next;
}

export type OpenTopicFilterMode = 'all' | 'summary' | 'only_op' | 'op_only' | 'only_me';

export function normalizeOpenTopicFilterMode(mode: string): OpenTopicFilterMode {
  if (mode === 'summary') {
    return 'summary';
  }
  if (mode === 'only_op' || mode === 'op_only') {
    return 'only_op';
  }
  if (mode === 'only_me') {
    return 'only_me';
  }
  return 'all';
}

export type ReaderFontFamilyKey = 'sans' | 'serif' | 'mono';
export type ReaderWidthModeKey = 'narrow' | 'standard' | 'wide' | 'full';
export type ReaderPaperModeKey = 'theme' | 'light' | 'sepia' | 'dark';

export function normalizeReaderFontFamily(raw: string): ReaderFontFamilyKey {
  const clean: string = raw.trim().toLowerCase();
  if (clean === 'serif') {
    return 'serif';
  }
  if (clean === 'mono') {
    return 'mono';
  }
  return 'sans';
}

export function normalizeReaderFontStep(step: number): number {
  if (!Number.isFinite(step)) {
    return 0;
  }
  return Math.max(-2, Math.min(6, Math.round(step)));
}

export function normalizeReaderWidthMode(raw: string): ReaderWidthModeKey {
  const clean: string = raw.trim().toLowerCase();
  if (clean === 'narrow' || clean === 'wide' || clean === 'full') {
    return clean as ReaderWidthModeKey;
  }
  return 'standard';
}

export function normalizeReaderPaperMode(raw: string): ReaderPaperModeKey {
  const clean: string = raw.trim().toLowerCase();
  if (clean === 'light' || clean === 'sepia' || clean === 'dark') {
    return clean as ReaderPaperModeKey;
  }
  return 'theme';
}

export class OpenTopicScrollState {
  scrollIndex: number = 0;
  scrollOffset: number = 0;
  filterMode: string = 'all';

  constructor(scrollIndex: number = 0, scrollOffset: number = 0, filterMode: string = 'all') {
    this.scrollIndex = Math.max(0, scrollIndex);
    this.scrollOffset = Math.max(0, scrollOffset);
    this.filterMode = normalizeOpenTopicFilterMode(filterMode);
  }
}

export class OpenTopicTabEntry {
  id: number = 0;
  title: string = '';
  topic: TopicSummary;
  cachedDetail: TopicDetail | null = null;
  filterMode: OpenTopicFilterMode = 'all';
  scrollIndex: number = 0;
  scrollOffset: number = 0;
  lastViewedFloor: number = 0;

  constructor(topic: TopicSummary) {
    this.id = topic.id;
    this.title = topic.title;
    this.topic = topic;
  }

  toScrollState(): OpenTopicScrollState {
    return new OpenTopicScrollState(this.scrollIndex, this.scrollOffset, this.filterMode);
  }
}

export function upsertOpenTopicTab(tabs: OpenTopicTabEntry[], topic: TopicSummary): OpenTopicTabEntry[] {
  const next: OpenTopicTabEntry[] = [];
  let updated: boolean = false;
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id === topic.id) {
      const existing: OpenTopicTabEntry = tabs[i];
      existing.title = topic.title;
      existing.topic = topic;
      next.push(existing);
      updated = true;
    } else {
      next.push(tabs[i]);
    }
  }
  if (!updated) {
    next.push(new OpenTopicTabEntry(topic));
  }
  return next;
}

export function cacheOpenTopicView(
  tabs: OpenTopicTabEntry[],
  detail: TopicDetail,
  filterMode?: OpenTopicFilterMode
): void {
  if (detail.posts.length === 0) {
    return;
  }
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id === detail.id) {
      tabs[i].cachedDetail = detail;
      if (filterMode !== undefined) {
        tabs[i].filterMode = normalizeOpenTopicFilterMode(filterMode);
      }
      tabs[i].title = detail.title;
      return;
    }
  }
}

export function cacheOpenTopicScrollPosition(
  tabs: OpenTopicTabEntry[],
  topicId: number,
  index: number,
  offset: number,
  filterMode?: string
): void {
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id === topicId) {
      tabs[i].scrollIndex = Math.max(0, index);
      tabs[i].scrollOffset = Math.max(0, offset);
      if (filterMode !== undefined && filterMode.length > 0) {
        tabs[i].filterMode = normalizeOpenTopicFilterMode(filterMode);
      }
      return;
    }
  }
}

export function saveOpenTopicState(
  tabs: OpenTopicTabEntry[],
  topicId: number,
  scrollIndex: number,
  scrollOffset: number,
  filterMode: string
): void {
  cacheOpenTopicScrollPosition(tabs, topicId, scrollIndex, scrollOffset, filterMode);
}

export function getOpenTopicScrollState(tabs: OpenTopicTabEntry[], topicId: number): OpenTopicScrollState | null {
  const tab: OpenTopicTabEntry | null = findOpenTopicTab(tabs, topicId);
  return tab !== null ? tab.toScrollState() : null;
}

export function findOpenTopicTab(tabs: OpenTopicTabEntry[], topicId: number): OpenTopicTabEntry | null {
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id === topicId) {
      return tabs[i];
    }
  }
  return null;
}

export function removeOpenTopicTab(tabs: OpenTopicTabEntry[], topicId: number): OpenTopicTabEntry[] {
  const next: OpenTopicTabEntry[] = [];
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id !== topicId) {
      next.push(tabs[i]);
    }
  }
  return next;
}

/**
 * 1:1 对齐 Android `CommunityCustomization.kt` 中的 `OpenTopicBar`（48vp 悬浮玻璃多帖标签胶囊 + 激活态自动滚动居中/入视）。
 */
@Component
export struct OpenTopicBar {
  @Prop @Watch('onActiveTabStateChanged') tabs: OpenTopicTabEntry[] = [];
  @Prop @Watch('onActiveTabStateChanged') activeTopicId: number = 0;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  @Prop showCloseAll: boolean = false;
  onSelectTopic: (entry: OpenTopicTabEntry) => void = () => {};
  onCloseTopic: (topicId: number) => void = () => {};
  onCloseAllTopics: () => void = () => {};

  private barScroller: Scroller = new Scroller();
  private disposed: boolean = false;
  private scrollTimerId: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
    this.scheduleScrollActiveIntoView();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.scrollTimerId >= 0) {
      clearTimeout(this.scrollTimerId);
      this.scrollTimerId = -1;
    }
  }

  private onActiveTabStateChanged(): void {
    this.scheduleScrollActiveIntoView();
  }

  private scheduleScrollActiveIntoView(): void {
    if (this.disposed || this.tabs.length === 0 || this.activeTopicId <= 0) {
      return;
    }
    if (this.scrollTimerId >= 0) {
      clearTimeout(this.scrollTimerId);
      this.scrollTimerId = -1;
    }
    const targetTopicId: number = this.activeTopicId;
    this.scrollTimerId = setTimeout(() => {
      this.scrollTimerId = -1;
      if (this.disposed || this.activeTopicId !== targetTopicId) {
        return;
      }
      let targetIdx: number = -1;
      for (let i = 0; i < this.tabs.length; i++) {
        if (this.tabs[i].id === targetTopicId) {
          targetIdx = i;
          break;
        }
      }
      if (targetIdx < 0) {
        return;
      }
      try {
        this.barScroller.scrollToIndex(targetIdx, this.enableAnimations, ScrollAlign.AUTO);
      } catch (_err) {
        // ignore if horizontal List scroller is not yet bound
      }
    }, 32);
  }

  private isActive(entry: OpenTopicTabEntry): boolean {
    return entry.id === this.activeTopicId;
  }

  private pillBg(active: boolean): string {
    if (this.palette.isDark) {
      return active ? withHexAlpha('#1A1D24', 'EB') : withHexAlpha('#101217', 'D6');
    }
    return active ? withHexAlpha('#FFFFFF', 'F5') : withHexAlpha('#FAFBFD', 'DE');
  }

  private pillBorder(active: boolean): string {
    if (active) {
      return withHexAlpha(this.palette.brandGold, '8C');
    }
    return this.palette.isDark ? '#2EFFFFFF' : '#E0E4EC';
  }

  build() {
    if (this.tabs.length > 0) {
      List({ space: 6, scroller: this.barScroller }) {
        ForEach(this.tabs, (entry: OpenTopicTabEntry) => {
          ListItem() {
            Row({ space: 0 }) {
              Row() {
                Text(entry.title.trim().length > 0 ? entry.title : '话题 #' + entry.id.toString())
                  .fontSize(12)
                  .fontWeight(this.isActive(entry) ? 600 : FontWeight.Normal)
                  .fontColor(this.isActive(entry) ? this.palette.brandGold : this.palette.inkPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .constraintSize({ maxWidth: 164, minHeight: 48 })
              .padding({ left: 12, right: 2 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                if (!this.isActive(entry)) {
                  this.onSelectTopic(entry);
                }
              })

              Row() {
                LinDoIcon({
                  name: 'Close',
                  sizeVp: 17,
                  color: this.isActive(entry) ? this.palette.brandGold : this.palette.inkSecondary
                })
              }
              .width(48)
              .height(48)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.onCloseTopic(entry.id);
              })
            }
            .height(48)
            .borderRadius(24)
            .backgroundColor(this.pillBg(this.isActive(entry)))
            .border({ width: this.isActive(entry) ? 1 : 0.6, color: this.pillBorder(this.isActive(entry)) })
            .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
            .shadow({
              radius: 8,
              color: this.palette.isDark ? '#33000000' : '#140F172A',
              offsetX: 0,
              offsetY: 2
            })
            .alignItems(VerticalAlign.Center)
          }
        }, (entry: OpenTopicTabEntry) => entry.id.toString() + '_' + entry.title)

        if (this.showCloseAll && this.tabs.length >= 2) {
          ListItem() {
            Row() {
              Text('关闭全部')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkSecondary)
                .maxLines(1)
            }
            .height(48)
            .padding({ left: 13, right: 13 })
            .borderRadius(24)
            .backgroundColor(this.pillBg(false))
            .border({ width: 0.6, color: this.pillBorder(false) })
            .shadow({
              radius: 8,
              color: this.palette.isDark ? '#33000000' : '#140F172A',
              offsetX: 0,
              offsetY: 2
            })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.onCloseAllTopics();
            })
          }
        }
      }
      .listDirection(Axis.Horizontal)
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .contentStartOffset(8)
      .contentEndOffset(8)
      .height(56)
      .width('100%')
    }
  }
}

/**
 * v1.1.57 个人中心「定制」分组内的 `佬友定制` 设置项（1:1 对齐 Android `CustomizationSetting`）：
 * - 头部使用 `Wrench` 图标 + 无摘要文字；
 * - 展开区 `padding(start = 34vp)`，3 枚无图标纯文本开关常驻展示；
 * - 「导航顺序」行显示 `"首页 · 发现 · 发布 · 消息 · 我的"` / `"拖动排序"`，下方无边框 `10vp` 圆角拖拽槽与 2×3 圆点抓手。
 */
@Component
struct GripDotsIcon {
  @Prop active: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  build() {
    Column({ space: 2.4 }) {
      ForEach([0, 1, 2], (_r: number) => {
        Row({ space: 2.4 }) {
          Row().width(2.6).height(2.6).borderRadius(1.3).backgroundColor(this.active ? this.palette.brandGold : this.palette.inkSecondary)
          Row().width(2.6).height(2.6).borderRadius(1.3).backgroundColor(this.active ? this.palette.brandGold : this.palette.inkSecondary)
        }
      }, (r: number) => r.toString())
    }
  }
}

@Component
export struct CustomizationSetting {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop showHomeMotto: boolean = false;
  @Prop autoOpenFirstTopic: boolean = false;
  @Prop keepOpenTopics: boolean = false;
  @Prop rememberReadingFloor: boolean = true;
  @Prop flatPostStreamLayout: boolean = false;
  @Prop expandFloorRepliesByDefault: boolean = false;
  @Prop quickSilentBookmark: boolean = false;
  @Prop showPostSignatures: boolean = true;
  @Prop playAnimatedSignatures: boolean = true;
  @Prop pendingFeedNewTopicsOnly: boolean = false;
  @Prop lockPhonePortrait: boolean = false;
  @Prop navOrder: NavigationItemKey[] = DEFAULT_NAV_ORDER;
  @Prop discoverSectionOrder: DiscoverSectionKey[] = DEFAULT_DISCOVER_SECTION_ORDER;
  @Prop isWideSplit: boolean = false;
  @Prop enableAnimations: boolean = true;
  @Prop showDivider: boolean = false;
  @Prop orderOnly: boolean = false;

  onToggleShowHomeMotto: (val: boolean) => void = () => {};
  onToggleAutoOpenFirstTopic: (val: boolean) => void = () => {};
  onToggleKeepOpenTopics: (val: boolean) => void = () => {};
  onToggleRememberReadingFloor: (val: boolean) => void = () => {};
  onToggleFlatPostStreamLayout: (val: boolean) => void = () => {};
  onToggleExpandFloorRepliesByDefault: (val: boolean) => void = () => {};
  onToggleQuickSilentBookmark: (val: boolean) => void = () => {};
  onToggleShowPostSignatures: (val: boolean) => void = () => {};
  onTogglePlayAnimatedSignatures: (val: boolean) => void = () => {};
  onTogglePendingFeedNewTopicsOnly: (val: boolean) => void = () => {};
  onToggleLockPhonePortrait: (val: boolean) => void = () => {};
  onUpdateNavOrder: (next: NavigationItemKey[]) => void = () => {};
  onUpdateDiscoverSectionOrder: (next: DiscoverSectionKey[]) => void = () => {};

  @State private navOrderExpanded: boolean = false;
  @State private draggingKey: string = '';
  @State private dragStartIndex: number = -1;
  @State private dragOffsetY: number = 0;
  @State private suppressNavDropAnim: boolean = false;

  @State private discoverOrderExpanded: boolean = false;
  @State private draggingDiscoverKey: string = '';
  @State private dragDiscoverStartIndex: number = -1;
  @State private dragDiscoverOffsetY: number = 0;
  @State private suppressDiscoverDropAnim: boolean = false;

  private disposed: boolean = false;
  private navDropAnimTimerId: number = -1;
  private discoverDropAnimTimerId: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.navDropAnimTimerId >= 0) {
      clearTimeout(this.navDropAnimTimerId);
      this.navDropAnimTimerId = -1;
    }
    if (this.discoverDropAnimTimerId >= 0) {
      clearTimeout(this.discoverDropAnimTimerId);
      this.discoverDropAnimTimerId = -1;
    }
  }

  private isNavOrderDefault(): boolean {
    if (this.navOrder.length !== DEFAULT_NAV_ORDER.length) {
      return false;
    }
    for (let i = 0; i < DEFAULT_NAV_ORDER.length; i++) {
      if (this.navOrder[i] !== DEFAULT_NAV_ORDER[i]) {
        return false;
      }
    }
    return true;
  }

  private isDiscoverOrderDefault(): boolean {
    if (this.discoverSectionOrder.length !== DEFAULT_DISCOVER_SECTION_ORDER.length) {
      return false;
    }
    for (let i = 0; i < DEFAULT_DISCOVER_SECTION_ORDER.length; i++) {
      if (this.discoverSectionOrder[i] !== DEFAULT_DISCOVER_SECTION_ORDER[i]) {
        return false;
      }
    }
    return true;
  }

  private discoverOrderSummary(): string {
    const labels: string[] = [];
    for (let i = 0; i < this.discoverSectionOrder.length; i++) {
      labels.push(discoverSectionDisplayLabel(this.discoverSectionOrder[i]));
    }
    return labels.join(' · ');
  }

  private dragDiscoverDestIndex(): number {
    if (this.dragDiscoverStartIndex < 0 || this.discoverSectionOrder.length === 0) {
      return -1;
    }
    const delta: number = Math.round(this.dragDiscoverOffsetY / 48);
    return Math.max(0, Math.min(this.discoverSectionOrder.length - 1, this.dragDiscoverStartIndex + delta));
  }

  private visualDiscoverTranslateY(sec: DiscoverSectionKey): number {
    if (this.draggingDiscoverKey.length === 0 || this.dragDiscoverStartIndex < 0) {
      return 0;
    }
    if (this.draggingDiscoverKey === sec) {
      return this.dragDiscoverOffsetY;
    }
    const idx: number = this.discoverSectionOrder.indexOf(sec);
    if (idx < 0) {
      return 0;
    }
    const dest: number = this.dragDiscoverDestIndex();
    if (dest < 0 || dest === this.dragDiscoverStartIndex) {
      return 0;
    }
    if (this.dragDiscoverStartIndex < dest && idx > this.dragDiscoverStartIndex && idx <= dest) {
      return -48;
    }
    if (this.dragDiscoverStartIndex > dest && idx >= dest && idx < this.dragDiscoverStartIndex) {
      return 48;
    }
    return 0;
  }

  private commitDiscoverDragReorder(): void {
    const from: number = this.dragDiscoverStartIndex;
    const to: number = this.dragDiscoverDestIndex();
    this.suppressDiscoverDropAnim = true;
    this.draggingDiscoverKey = '';
    this.dragDiscoverStartIndex = -1;
    this.dragDiscoverOffsetY = 0;
    if (from >= 0 && to >= 0 && from !== to && from < this.discoverSectionOrder.length && to < this.discoverSectionOrder.length) {
      this.onUpdateDiscoverSectionOrder(moveDiscoverSectionItem(this.discoverSectionOrder, from, to));
    }
    if (this.discoverDropAnimTimerId >= 0) {
      clearTimeout(this.discoverDropAnimTimerId);
      this.discoverDropAnimTimerId = -1;
    }
    this.discoverDropAnimTimerId = setTimeout(() => {
      this.discoverDropAnimTimerId = -1;
      if (!this.disposed) {
        this.suppressDiscoverDropAnim = false;
      }
    }, 60);
  }

  private navOrderSummary(): string {
    const labels: string[] = [];
    for (let i = 0; i < this.navOrder.length; i++) {
      labels.push(navItemDisplayLabel(this.navOrder[i]));
    }
    return labels.join(' · ');
  }

  private dragDestIndex(): number {
    if (this.dragStartIndex < 0 || this.navOrder.length === 0) {
      return -1;
    }
    const delta: number = Math.round(this.dragOffsetY / 48);
    return Math.max(0, Math.min(this.navOrder.length - 1, this.dragStartIndex + delta));
  }

  private visualTranslateY(navItem: NavigationItemKey): number {
    if (this.draggingKey.length === 0 || this.dragStartIndex < 0) {
      return 0;
    }
    if (this.draggingKey === navItem) {
      return this.dragOffsetY;
    }
    const idx: number = this.navOrder.indexOf(navItem);
    if (idx < 0) {
      return 0;
    }
    const dest: number = this.dragDestIndex();
    if (dest < 0 || dest === this.dragStartIndex) {
      return 0;
    }
    if (this.dragStartIndex < dest && idx > this.dragStartIndex && idx <= dest) {
      return -48;
    }
    if (this.dragStartIndex > dest && idx >= dest && idx < this.dragStartIndex) {
      return 48;
    }
    return 0;
  }

  private navOrderPanelTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 }))
        .animation({ duration: 180, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -6 }))
        .animation({ duration: 130, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private commitDragReorder(): void {
    const from: number = this.dragStartIndex;
    const to: number = this.dragDestIndex();
    this.suppressNavDropAnim = true;
    this.draggingKey = '';
    this.dragStartIndex = -1;
    this.dragOffsetY = 0;
    if (from >= 0 && to >= 0 && from !== to && from < this.navOrder.length && to < this.navOrder.length) {
      this.onUpdateNavOrder(moveNavOrderItem(this.navOrder, from, to));
    }
    if (this.navDropAnimTimerId >= 0) {
      clearTimeout(this.navDropAnimTimerId);
      this.navDropAnimTimerId = -1;
    }
    this.navDropAnimTimerId = setTimeout(() => {
      this.navDropAnimTimerId = -1;
      if (!this.disposed) {
        this.suppressNavDropAnim = false;
      }
    }, 60);
  }

  @Builder
  private customizationBody() {
    Column({ space: 0 }) {
      if (!this.orderOnly) {
      SettingsToggleRow({
        iconName: '',
        title: '显示首页标语',
        checked: this.showHomeMotto,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleShowHomeMotto(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '自动打开首页第一帖',
        checked: this.autoOpenFirstTopic,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleAutoOpenFirstTopic(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '记住上次查看楼层',
        checked: this.rememberReadingFloor,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleRememberReadingFloor(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '原站顺序（平铺阅读）',
        hint: '按 #1 → #N 线性展示，可按需原地展开父楼与子回复',
        checked: this.flatPostStreamLayout,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleFlatPostStreamLayout(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '默认展开楼层关联回复',
        hint: this.flatPostStreamLayout ? '平铺阅读模式下默认收起关联回复，避免重复阅读' : '',
        checked: this.expandFloorRepliesByDefault && !this.flatPostStreamLayout,
        enabledRow: !this.flatPostStreamLayout,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleExpandFloorRepliesByDefault(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '单击静默收藏',
        hint: '开启后点击收藏直接添加书签；关闭时点击直出备注与提醒编辑',
        checked: this.quickSilentBookmark,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleQuickSilentBookmark(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '显示帖子与回复个人签名',
        hint: '展示楼层底部的小尾巴签名',
        checked: this.showPostSignatures,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleShowPostSignatures(v);
        }
      })

      if (this.showPostSignatures) {
        SettingsToggleRow({
          iconName: '',
          title: '播放动态签名',
          hint: this.palette.isLightweight ? '轻量主题已自动静态展示' : '视口停滚后按需 GPU 加速播放（离屏自动暂停）',
          checked: this.playAnimatedSignatures && !this.palette.isLightweight,
          enabledRow: !this.palette.isLightweight,
          indentNoIcon: false,
          palette: this.palette,
          onChange: (v: boolean) => {
            this.onTogglePlayAnimatedSignatures(v);
          }
        })
      }

      SettingsToggleRow({
        iconName: '',
        title: '仅提示新建主题',
        hint: '首页「动态」流仅在出现全新话题时提示，忽略旧帖回帖顶起',
        checked: this.pendingFeedNewTopicsOnly,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onTogglePendingFeedNewTopicsOnly(v);
        }
      })

      SettingsToggleRow({
        iconName: '',
        title: '手机端锁定竖屏',
        hint: '避免侧躺刷帖时自动横屏；平板与折叠屏展开态自动豁免',
        checked: this.lockPhonePortrait,
        indentNoIcon: false,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.onToggleLockPhonePortrait(v);
        }
      })
      }

      Row({ space: 8 }) {
        Text('主导航栏排序')
          .fontSize(15)
          .fontColor(this.palette.inkPrimary)
        Text(this.navOrderExpanded ? '拖动排序' : this.navOrderSummary())
          .layoutWeight(1)
          .fontSize(13)
          .maxLines(1)
          .textAlign(TextAlign.End)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor(this.palette.inkTertiary)
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'ChevronDown',
            sizeVp: 14,
            color: this.palette.inkSecondary
          })
        }
        .width(16)
        .height(16)
        .rotate({ angle: this.navOrderExpanded ? 180 : 0 })
        .animation(this.enableAnimations ? { duration: 180, curve: Curve.FastOutSlowIn } : { duration: 0 })
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.navOrderExpanded = !this.navOrderExpanded;
      })

      if (this.navOrderExpanded) {
        Column() {
          this.navOrderEditorContent()
        }
        .width('100%')
        .transition(this.navOrderPanelTransition())
      }

      Row({ space: 8 }) {
        Text('发现页板块排序')
          .fontSize(15)
          .fontColor(this.palette.inkPrimary)
        Text(this.discoverOrderExpanded ? '拖动排序' : this.discoverOrderSummary())
          .layoutWeight(1)
          .fontSize(13)
          .maxLines(1)
          .textAlign(TextAlign.End)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor(this.palette.inkTertiary)
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'ChevronDown',
            sizeVp: 14,
            color: this.palette.inkSecondary
          })
        }
        .width(16)
        .height(16)
        .rotate({ angle: this.discoverOrderExpanded ? 180 : 0 })
        .animation(this.enableAnimations ? { duration: 180, curve: Curve.FastOutSlowIn } : { duration: 0 })
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.discoverOrderExpanded = !this.discoverOrderExpanded;
      })

      if (this.discoverOrderExpanded) {
        Column() {
          this.discoverOrderEditorContent()
        }
        .width('100%')
        .transition(this.navOrderPanelTransition())
      }
    }
    .width('100%')
    .padding({ left: 34 })
  }

  @Builder
  private navOrderEditorContent() {
    Column({ space: 6 }) {
      Column({ space: 0 }) {
        ForEach(this.navOrder, (navItem: NavigationItemKey) => {
          Row({ space: 10 }) {
            LinDoIcon({ name: navItemIconName(navItem), sizeVp: 16, color: this.palette.inkSecondary })
            Text(navItemDisplayLabel(navItem))
              .fontSize(14)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)

            Stack({ alignContent: Alignment.Center }) {
              GripDotsIcon({
                active: this.draggingKey === navItem,
                palette: this.palette
              })
            }
            .width(48)
            .height(48)
            .priorityGesture(
              PanGesture({ direction: PanDirection.Vertical, distance: 3 })
                .onActionStart(() => {
                  const liveIdx: number = this.navOrder.indexOf(navItem);
                  if (liveIdx < 0) {
                    return;
                  }
                  this.suppressNavDropAnim = false;
                  this.draggingKey = navItem;
                  this.dragStartIndex = liveIdx;
                  this.dragOffsetY = 0;
                })
                .onActionUpdate((ev: GestureEvent) => {
                  if (this.draggingKey !== navItem || this.dragStartIndex < 0) {
                    return;
                  }
                  const minDy: number = -this.dragStartIndex * 48;
                  const maxDy: number = (this.navOrder.length - 1 - this.dragStartIndex) * 48;
                  this.dragOffsetY = Math.max(minDy, Math.min(maxDy, ev.offsetY));
                })
                .onActionEnd(() => {
                  this.commitDragReorder();
                })
                .onActionCancel(() => {
                  this.draggingKey = '';
                  this.dragStartIndex = -1;
                  this.dragOffsetY = 0;
                })
            )
          }
          .width('100%')
          .height(48)
          .padding({ left: 14 })
          .borderRadius(10)
          .backgroundColor(this.draggingKey === navItem ? this.palette.cardSurface : Color.Transparent)
          .border({
            width: this.draggingKey === navItem ? 1 : 0,
            color: this.draggingKey === navItem ? withHexAlpha(this.palette.brandGold, 'A6') : Color.Transparent
          })
          .shadow(this.draggingKey === navItem
            ? { radius: 10, color: '#2E000000', offsetX: 0, offsetY: 3 }
            : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
          .translate({ x: 0, y: this.visualTranslateY(navItem) })
          .animation(
            this.enableAnimations && !this.suppressNavDropAnim && this.draggingKey !== navItem
              ? { duration: 155, curve: Curve.EaseOut }
              : { duration: 0 }
          )
          .zIndex(this.draggingKey === navItem ? 10 : 1)
        }, (navItem: NavigationItemKey) => navItem)
      }
      .width('100%')
      .borderRadius(10)
      .backgroundColor(this.palette.subtleSurface)

      if (!this.isNavOrderDefault()) {
        Row() {
          Text('恢复默认导航顺序')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              this.onUpdateNavOrder(DEFAULT_NAV_ORDER.slice());
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
    }
    .width('100%')
  }

  @Builder
  private discoverOrderEditorContent() {
    Column({ space: 6 }) {
      Column({ space: 0 }) {
        ForEach(this.discoverSectionOrder, (sec: DiscoverSectionKey) => {
          Row({ space: 10 }) {
            LinDoIcon({ name: discoverSectionIconName(sec), sizeVp: 16, color: this.palette.inkSecondary })
            Text(discoverSectionDisplayLabel(sec))
              .fontSize(14)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)

            Stack({ alignContent: Alignment.Center }) {
              GripDotsIcon({
                active: this.draggingDiscoverKey === sec,
                palette: this.palette
              })
            }
            .width(48)
            .height(48)
            .priorityGesture(
              PanGesture({ direction: PanDirection.Vertical, distance: 3 })
                .onActionStart(() => {
                  const liveIdx: number = this.discoverSectionOrder.indexOf(sec);
                  if (liveIdx < 0) {
                    return;
                  }
                  this.suppressDiscoverDropAnim = false;
                  this.draggingDiscoverKey = sec;
                  this.dragDiscoverStartIndex = liveIdx;
                  this.dragDiscoverOffsetY = 0;
                })
                .onActionUpdate((ev: GestureEvent) => {
                  if (this.draggingDiscoverKey !== sec || this.dragDiscoverStartIndex < 0) {
                    return;
                  }
                  const minDy: number = -this.dragDiscoverStartIndex * 48;
                  const maxDy: number = (this.discoverSectionOrder.length - 1 - this.dragDiscoverStartIndex) * 48;
                  this.dragDiscoverOffsetY = Math.max(minDy, Math.min(maxDy, ev.offsetY));
                })
                .onActionEnd(() => {
                  this.commitDiscoverDragReorder();
                })
                .onActionCancel(() => {
                  this.draggingDiscoverKey = '';
                  this.dragDiscoverStartIndex = -1;
                  this.dragDiscoverOffsetY = 0;
                })
            )
          }
          .width('100%')
          .height(48)
          .padding({ left: 14 })
          .borderRadius(10)
          .backgroundColor(this.draggingDiscoverKey === sec ? this.palette.cardSurface : Color.Transparent)
          .border({
            width: this.draggingDiscoverKey === sec ? 1 : 0,
            color: this.draggingDiscoverKey === sec ? withHexAlpha(this.palette.brandGold, 'A6') : Color.Transparent
          })
          .shadow(this.draggingDiscoverKey === sec
            ? { radius: 10, color: '#2E000000', offsetX: 0, offsetY: 3 }
            : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 })
          .translate({ x: 0, y: this.visualDiscoverTranslateY(sec) })
          .animation(
            this.enableAnimations && !this.suppressDiscoverDropAnim && this.draggingDiscoverKey !== sec
              ? { duration: 155, curve: Curve.EaseOut }
              : { duration: 0 }
          )
          .zIndex(this.draggingDiscoverKey === sec ? 10 : 1)
        }, (sec: DiscoverSectionKey) => sec)
      }
      .width('100%')
      .borderRadius(10)
      .backgroundColor(this.palette.subtleSurface)

      if (!this.isDiscoverOrderDefault()) {
        Row() {
          Text('恢复默认板块顺序')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .onClick(() => {
              this.onUpdateDiscoverSectionOrder(DEFAULT_DISCOVER_SECTION_ORDER.slice());
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
    }
    .width('100%')
  }

  @Builder
  private orderOnlyRows() {
    Column({ space: 0 }) {
      ExpandableSettingRow({
        iconName: 'Layers',
        title: '主导航栏排序',
        valueText: this.navOrderSummary(),
        expandedValueText: '拖动排序',
        fullWidth: true,
        showDivider: true,
        palette: this.palette,
        enableAnimations: this.enableAnimations,
        contentBuilder: () => {
          this.navOrderEditorContent()
        }
      })

      ExpandableSettingRow({
        iconName: 'Compass',
        title: '发现页板块排序',
        valueText: this.discoverOrderSummary(),
        expandedValueText: '拖动排序',
        fullWidth: true,
        showDivider: this.showDivider,
        palette: this.palette,
        enableAnimations: this.enableAnimations,
        contentBuilder: () => {
          this.discoverOrderEditorContent()
        }
      })
    }
    .width('100%')
  }

  build() {
    if (this.orderOnly) {
      this.orderOnlyRows()
    } else {
      ExpandableSettingRow({
        iconName: 'Wrench',
        title: LinDoCopy.PROFILE_CUSTOMIZATION,
        valueText: '',
        fullWidth: true,
        showDivider: this.showDivider,
        palette: this.palette,
        enableAnimations: this.enableAnimations,
        contentBuilder: () => {
          this.customizationBody()
        }
      })
    }
  }
}
