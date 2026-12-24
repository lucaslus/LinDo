import { ControlMaterial } from '../core/theme/ImmersiveGlass';
import { LengthMetrics } from '@kit.ArkUI';
import { ChartRowSpec, ForumComposerMarkup, ForumMarkupKind } from '../core/compose/ForumComposerMarkup';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { CategoryMeta, TopicSummary } from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient, FeedPageResult } from '../core/network/DiscourseClient';
import {
  APP_STORAGE_EMOJI_CATALOG_VERSION,
  LinuxDoEmojiCatalog,
  LinuxDoEmojiGroup,
  LinuxDoEmojiItem
} from '../core/site/LinuxDoEmojiCatalog';
import {
  DEFAULT_LIGHT_PALETTE,
  LinDoPalette,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { EchImage } from '../components/EchImage';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';
import { LinDoEmptyState, LinDoLoadingIndicator, LinDoStatusNotice } from './LinDoMascot';

function pickerScrimTransition(enabled: boolean): TransitionEffect {
  if (!enabled) {
    return TransitionEffect.IDENTITY.animation({ duration: 0 });
  }
  return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
}

function pickerSheetTransition(enabled: boolean): TransitionEffect {
  if (!enabled) {
    return TransitionEffect.IDENTITY.animation({ duration: 0 });
  }
  return TransitionEffect.asymmetric(
    TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
      .animation({ duration: 220, curve: Curve.FastOutSlowIn }),
    TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY)
      .animation({ duration: 180, curve: Curve.EaseIn })
  ).combine(TransitionEffect.IDENTITY);
}

class PairItem<T> {
  left: T;
  right: T | null;
  third: T | null;

  constructor(left: T, right: T | null, third: T | null = null) {
    this.third = third;
    this.left = left;
    this.right = right;
  }
}

class CodeLangSpec {
  id: string;
  label: string;

  constructor(id: string, label: string) {
    this.id = id;
    this.label = label;
  }
}

class EditableChartRow {
  uid: number;
  label: string;
  value: string;

  constructor(uid: number, label: string = '', value: string = '') {
    this.uid = uid;
    this.label = label;
    this.value = value;
  }
}

export const COMPOSER_CODE_LANGS: CodeLangSpec[] = [
  new CodeLangSpec('', '通用代码块'),
  new CodeLangSpec('kotlin', 'Kotlin'),
  new CodeLangSpec('python', 'Python'),
  new CodeLangSpec('bash', 'Bash / Shell'),
  new CodeLangSpec('javascript', 'JavaScript'),
  new CodeLangSpec('typescript', 'TypeScript'),
  new CodeLangSpec('json', 'JSON'),
  new CodeLangSpec('yaml', 'YAML'),
  new CodeLangSpec('rust', 'Rust'),
  new CodeLangSpec('go', 'Go'),
  new CodeLangSpec('sql', 'SQL'),
  new CodeLangSpec('html', 'HTML / XML'),
  new CodeLangSpec('dockerfile', 'Dockerfile'),
  new CodeLangSpec('mermaid', 'Mermaid'),
  new CodeLangSpec('java', 'Java'),
  new CodeLangSpec('cpp', 'C / C++')
];

// 会话级最近使用表情记录（最多保留 21 枚）
const RECENT_EMOJI_STORE: LinuxDoEmojiItem[] = [];

function recordRecentEmoji(item: LinuxDoEmojiItem): void {
  for (let i = RECENT_EMOJI_STORE.length - 1; i >= 0; i--) {
    if (RECENT_EMOJI_STORE[i].shortcode === item.shortcode) {
      RECENT_EMOJI_STORE.splice(i, 1);
    }
  }
  RECENT_EMOJI_STORE.unshift(item);
  if (RECENT_EMOJI_STORE.length > 21) {
    RECENT_EMOJI_STORE.length = 21;
  }
}

/**
 * 1:1 复刻 Android `ComposerCategoryPicker`（28vp 顶部圆角底部弹层 + 顶部二级子版块内联栏 + 2 列发丝网格）。
 */
@Component
export struct ComposerCategoryPickerSheet {
  @Prop categories: CategoryMeta[] = [];
  @Prop selectedCategoryId: number = 0;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSelect: (categoryId: number) => void = () => {};
  onDismiss: () => void = () => {};

  @State private focusedParentId: number = 0;

  aboutToAppear(): void {
    this.focusedParentId = this.resolveInitialParentId();
  }

  private resolveInitialParentId(): number {
    for (let i = 0; i < this.categories.length; i++) {
      const cat: CategoryMeta = this.categories[i];
      if (cat.id === this.selectedCategoryId) {
        return cat.id;
      }
      for (let j = 0; j < cat.subcategories.length; j++) {
        if (cat.subcategories[j].id === this.selectedCategoryId) {
          return cat.id;
        }
      }
    }
    return this.categories.length > 0 ? this.categories[0].id : 0;
  }

  private focusedParentCategory(): CategoryMeta | null {
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].id === this.focusedParentId) {
        return this.categories[i];
      }
    }
    return null;
  }

  private focusedSubcategories(): CategoryMeta[] {
    const parent: CategoryMeta | null = this.focusedParentCategory();
    return parent !== null ? parent.subcategories : [];
  }

  private categoryRows(): Array<PairItem<CategoryMeta>> {
    const out: Array<PairItem<CategoryMeta>> = [];
    for (let i = 0; i < this.categories.length; i += 2) {
      out.push(new PairItem<CategoryMeta>(this.categories[i], i + 1 < this.categories.length ? this.categories[i + 1] : null));
    }
    return out;
  }

  private activeSubOf(cat: CategoryMeta): CategoryMeta | null {
    for (let i = 0; i < cat.subcategories.length; i++) {
      if (cat.subcategories[i].id === this.selectedCategoryId) {
        return cat.subcategories[i];
      }
    }
    return null;
  }

  private isCatSelected(cat: CategoryMeta): boolean {
    return cat.id === this.selectedCategoryId || this.activeSubOf(cat) !== null;
  }

  private iconFor(cat: CategoryMeta): string {
    return resolveOfficialCategoryVisual(cat.name, cat.slug, cat.colorHex).iconName;
  }

  private colorFor(cat: CategoryMeta): string {
    return resolveOfficialCategoryVisual(cat.name, cat.slug, cat.colorHex).colorHex;
  }

  private subShortLabel(sub: CategoryMeta): string {
    const parts: string[] = sub.name.split(',');
    return parts.length > 1 ? parts[parts.length - 1].trim() : sub.name.trim();
  }

  @Builder
  private catCell(cat: CategoryMeta) {
    Row({ space: 6 }) {
      LinDoIcon({ name: this.iconFor(cat), sizeVp: 14, color: this.colorFor(cat) })
      if (cat.readRestricted) {
        LinDoIcon({ name: 'FaLock', sizeVp: 11, color: this.palette.inkSecondary })
      }
      Text(cat.name)
        .fontSize(13.5)
        .fontWeight(this.isCatSelected(cat) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isCatSelected(cat) ? this.palette.activeChipText : this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.activeSubOf(cat) !== null) {
        Row({ space: 2 }) {
          if ((this.activeSubOf(cat) as CategoryMeta).readRestricted) {
            LinDoIcon({ name: 'FaLock', sizeVp: 9.5, color: this.palette.activeChipText })
          }
          Text(this.subShortLabel(this.activeSubOf(cat) as CategoryMeta))
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.activeChipText)
            .maxLines(1)
        }
      } else if (cat.subcategories.length > 0) {
        Text('子版块')
          .fontSize(10.5)
          .fontWeight(this.isCatSelected(cat) ? 600 : FontWeight.Normal)
          .fontColor(this.isCatSelected(cat) ? this.palette.activeChipText : this.palette.inkTertiary)
      } else if (this.selectedCategoryId === cat.id) {
        LinDoIcon({ name: 'Check', sizeVp: 15, color: this.palette.activeChipText })
      }
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(this.palette.cardSurface)
    .borderRadius(8)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      if (cat.subcategories.length > 0 && this.focusedParentId !== cat.id) {
        this.focusedParentId = cat.id;
        this.onSelect(cat.id);
      } else {
        this.onSelect(cat.id);
        this.onDismiss();
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73000000')
        .transition(pickerScrimTransition(this.enableAnimations))
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 0 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)
          .margin({ bottom: 10 })

        Row() {
          Text('选择版块')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .padding({ bottom: 10 })

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        // 顶部二级子版块单行内联选择条（对齐 Android ComposerCategoryPickerContent）
        if (this.focusedParentCategory() !== null && this.focusedSubcategories().length > 0) {
          Scroll() {
            Row({ space: 16 }) {
              Text((this.focusedParentCategory() as CategoryMeta).name + '：')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkSecondary)
                .maxLines(1)

              Column({ space: 2 }) {
                Row({ space: 3 }) {
                  if ((this.focusedParentCategory() as CategoryMeta).readRestricted) {
                    LinDoIcon({
                      name: 'FaLock',
                      sizeVp: 10,
                      color: this.selectedCategoryId === (this.focusedParentCategory() as CategoryMeta).id
                        ? this.palette.activeChipText
                        : this.palette.inkTertiary
                    })
                  }
                  Text('主版块')
                    .fontSize(12.5)
                    .fontWeight(this.selectedCategoryId === (this.focusedParentCategory() as CategoryMeta).id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.selectedCategoryId === (this.focusedParentCategory() as CategoryMeta).id ? this.palette.activeChipText : this.palette.inkPrimary)
                }
                Column()
                  .width(14)
                  .height(2)
                  .borderRadius(1)
                  .backgroundColor(this.selectedCategoryId === (this.focusedParentCategory() as CategoryMeta).id ? this.palette.tabIndicatorColor : Color.Transparent)
              }
              .padding({ left: 4, right: 4, top: 2, bottom: 2 })
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                const parent: CategoryMeta | null = this.focusedParentCategory();
                if (parent !== null) {
                  this.onSelect(parent.id);
                  this.onDismiss();
                }
              })

              ForEach(this.focusedSubcategories(), (sub: CategoryMeta) => {
                Column({ space: 2 }) {
                  Row({ space: 3 }) {
                    if (sub.readRestricted) {
                      LinDoIcon({
                        name: 'FaLock',
                        sizeVp: 10,
                        color: sub.id === this.selectedCategoryId ? this.palette.activeChipText : this.palette.inkTertiary
                      })
                    }
                    Text(this.subShortLabel(sub))
                      .fontSize(12.5)
                      .fontWeight(sub.id === this.selectedCategoryId ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(sub.id === this.selectedCategoryId ? this.palette.activeChipText : this.palette.inkPrimary)
                  }
                  Column()
                    .width(14)
                    .height(2)
                    .borderRadius(1)
                    .backgroundColor(sub.id === this.selectedCategoryId ? this.palette.tabIndicatorColor : Color.Transparent)
                }
                .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                .alignItems(HorizontalAlign.Center)
                .onClick(() => {
                  this.onSelect(sub.id);
                  this.onDismiss();
                })
              }, (sub: CategoryMeta) => 'sub_' + sub.id.toString())
            }
            .padding({ left: 2, right: 2, top: 8, bottom: 8 })
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          Divider().color(this.palette.hairline).strokeWidth(0.5)
        }

        Scroll() {
          Column({ space: 0 }) {
            ForEach(this.categoryRows(), (pair: PairItem<CategoryMeta>, rIdx: number) => {
              Column() {
                Row() {
                  this.catCell(pair.left)
                  Column().width(0.5).height(22).backgroundColor(this.palette.hairline)
                  if (pair.right !== null) {
                    this.catCell(pair.right)
                  } else {
                    Blank().layoutWeight(1)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (rIdx < this.categoryRows().length - 1) {
                  Divider().color(this.palette.hairline).strokeWidth(0.5)
                }
              }
            }, (pair: PairItem<CategoryMeta>) => 'cp_' + pair.left.id.toString() + '_' + this.selectedCategoryId.toString() + '_' + this.focusedParentId.toString())
          }
          .width('100%')
        }
        .constraintSize({ minHeight: 160, maxHeight: 420 })
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .width('100%')
      .constraintSize({ maxWidth: 640, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 10, bottom: 20 + this.bottomAvoidVp })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(pickerSheetTransition(this.enableAnimations))
    }
    .width('100%')
    .height('100%')
    .transition(pickerScrimTransition(this.enableAnimations))
  }
}

/**
 * 1:1 复刻 Android `ComposerTagPicker`（28vp 圆角底部弹层 + 已选置顶 + 官方标签图标 + 搜索清空 + 加载/空态 + 创建标签）。
 */
@Component
export struct ComposerTagPickerSheet {
  @Prop browseMode: boolean = false;
  @Prop fontScale: number = 1;
  @State private optionsWidth: number = 0;
  @Prop maxTags: number = 5;
  @Prop ruleHint: string = '';
  @Prop disabledTags: string[] = [];
  @Prop allowCreate: boolean = false;
  @Prop selectedTags: string[] = [];
  @Prop tagSearchText: string = '';
  @Prop suggestions: string[] = [];
  @Prop loading: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onChangeSearch: (q: string) => void = () => {};
  onToggleTag: (tag: string) => void = () => {};
  onDismiss: () => void = () => {};

  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;

  private mergedTags(): string[] {
    const cleanQ: string = this.cleanQueryTag().toLowerCase();
    const seen: Set<string> = new Set<string>();
    const combined: string[] = [];
    for (let i = 0; i < this.selectedTags.length; i++) {
      const t: string = this.selectedTags[i];
      const lower: string = t.toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        if (cleanQ.length === 0 || lower.includes(cleanQ)) {
          combined.push(t);
        }
      }
    }
    for (let i = 0; i < this.suggestions.length; i++) {
      const t: string = this.suggestions[i];
      const lower: string = t.toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        if (cleanQ.length === 0 || lower.includes(cleanQ)) {
          combined.push(t);
        }
      }
    }
    return combined;
  }

  private tagColumnCount(): number {
    return this.optionsWidth >= 3 * 148 * Math.max(1, this.fontScale) ? 3 : 2;
  }

  private tagRows(): Array<PairItem<string>> {
    const list: string[] = this.mergedTags();
    const out: Array<PairItem<string>> = [];
    const step = this.tagColumnCount();
    for (let i = 0; i < list.length; i += step) {
      out.push(new PairItem<string>(list[i], i + 1 < list.length ? list[i + 1] : null,
        step === 3 && i + 2 < list.length ? list[i + 2] : null));
    }
    return out;
  }

  private canOfferCreate(): boolean {
    const clean: string = this.cleanQueryTag();
    if (this.browseMode || !this.allowCreate || clean.length === 0 || this.selectedTags.length >= this.maxTags) {
      return false;
    }
    const lower: string = clean.toLowerCase();
    for (let i = 0; i < this.selectedTags.length; i++) {
      if (this.selectedTags[i].toLowerCase() === lower) {
        return false;
      }
    }
    for (let i = 0; i < this.suggestions.length; i++) {
      if (this.suggestions[i].toLowerCase() === lower) {
        return false;
      }
    }
    return true;
  }

  private cleanQueryTag(): string {
    return this.tagSearchText.trim().replace(/^#/, '').trim();
  }

  private isTagSelected(tag: string): boolean {
    return this.selectedTags.indexOf(tag) >= 0;
  }

  private tagIconName(tag: string): string {
    return resolveOfficialTagVisual(tag).iconName;
  }

  private tagIconColor(tag: string): string {
    const spec: TagVisualSpec = resolveOfficialTagVisual(tag);
    if (!spec.isFallback && spec.colorHex.length > 0) {
      return spec.colorHex;
    }
    return this.isTagSelected(tag) ? this.palette.brandGold : this.palette.inkTertiary;
  }

  @Builder
  private tagCell(tag: string) {
    Row({ space: 6 }) {
      LinDoIcon({
        name: this.tagIconName(tag),
        sizeVp: 12.5,
        color: this.tagIconColor(tag)
      })
      Text(tag)
        .fontSize(13.5)
        .fontWeight(this.isTagSelected(tag) ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isTagSelected(tag) ? this.palette.brandGold : this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.isTagSelected(tag)) {
        LinDoIcon({ name: 'Check', sizeVp: 14.5, color: this.palette.brandGold })
      }
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(8)
    .opacity(this.disabledTags.indexOf(tag) >= 0 && !this.isTagSelected(tag) ? 0.55 : 1)
    .backgroundColor(this.isTagSelected(tag) ? withHexAlpha(this.palette.brandGold, '1A') : this.palette.cardSurface)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onToggleTag(tag);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73000000')
        .transition(pickerScrimTransition(this.enableAnimations))
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 10 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)

        Row({ space: 8 }) {
          Text(this.browseMode ? '浏览标签' : '选择话题标签')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
          Text(this.browseMode ? '' : '已选 ' + this.selectedTags.length.toString() + '/' + this.maxTags.toString())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.inkSecondary)
          Blank()
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Row({ space: 8 }) {
          LinDoIcon({ name: 'Search', sizeVp: 15, color: this.palette.inkTertiary })
          TextInput({ placeholder: '搜索标签…', text: this.tagSearchText })
            .fontSize(13.5)
            .fontColor(this.palette.inkPrimary)
            .placeholderColor(this.palette.inkSecondary)
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.onChangeSearch(v);
            })
          if (this.tagSearchText.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
            }
            .width(22)
            .height(22)
            .borderRadius(11)
            .onClick(() => {
              this.onChangeSearch('');
            })
          }
        }
        .width('100%')
        .height(38)
        .padding({ left: 10, right: 10 })
        .borderRadius(8)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.5, color: this.palette.hairline })
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (this.ruleHint.length > 0) {
          Text(this.ruleHint).fontSize(13).fontColor(this.palette.dangerText).width('100%')
        }
        if (this.loading && this.mergedTags().length === 0) {
          Column() {
            LinDoLoadingIndicator({
              label: '正在加载可选标签',
              palette: this.palette,
              compact: true,
              enableAnimations: this.enableAnimations
            })
          }
          .width('100%')
          .height(this.keyboardHeightVp > 0 ? 120 : 220)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Column({ space: 0 }) {
              if (this.canOfferCreate()) {
                Row({ space: 8 }) {
                  LinDoIcon({ name: 'Plus', sizeVp: 15, color: this.palette.brandGold })
                  Text('创建标签 #' + this.cleanQueryTag().slice(0, 20))
                    .fontSize(13.5)
                    .fontWeight(600)
                    .fontColor(this.palette.brandGold)
                    .layoutWeight(1)
                }
                .width('100%')
                .constraintSize({ minHeight: 46 })
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .borderRadius(8)
                .backgroundColor(withHexAlpha(this.palette.brandGold, '14'))
                .onClick(() => {
                  this.onToggleTag(this.cleanQueryTag().slice(0, 20));
                  this.onChangeSearch('');
                })

                Divider().color(this.palette.hairline).strokeWidth(0.5)
              }

              if (this.tagRows().length === 0 && !this.canOfferCreate()) {
                Column() {
                  LinDoEmptyState({
                    message: this.cleanQueryTag().length === 0 ? (this.browseMode ? '暂无标签' : '该版块暂无可选标签') : ('未找到包含 "' + this.cleanQueryTag() + '" 的标签'),
                    actionLabel: '',
                    palette: this.palette,
                    enableAnimations: this.enableAnimations
                  })
                }
                .width('100%')
                .padding({ top: 18, bottom: 18 })
                .alignItems(HorizontalAlign.Center)
              } else {
                ForEach(this.tagRows(), (pair: PairItem<string>, idx: number) => {
                  Column() {
                    Row() {
                      this.tagCell(pair.left)
                      Column().width(0.5).height(22).backgroundColor(this.palette.hairline)
                      if (pair.right !== null) {
                        this.tagCell(pair.right)
                      } else {
                        Blank().layoutWeight(1)
                      }
                      if (this.tagColumnCount() === 3) {
                        Column().width(0.5).height(22).backgroundColor(this.palette.hairline)
                        if (pair.third !== null) {
                          this.tagCell(pair.third)
                        } else {
                          Blank().layoutWeight(1)
                        }
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (idx < this.tagRows().length - 1) {
                      Divider().color(this.palette.hairline).strokeWidth(0.5)
                    }
                  }
                }, (pair: PairItem<string>, idx: number) => 'tg_' + this.tagColumnCount().toString() + '_' + pair.left + '_' + (pair.right ?? '') + '_' + (pair.third ?? '') + '_' + this.selectedTags.join(',') + '_' + (idx === this.tagRows().length - 1 ? 'l' : 'm'))
              }
            }
            .width('100%')
          }
          .onAreaChange((_old: Area, area: Area) => {
            this.optionsWidth = Number(area.width);
          })
          .constraintSize({
            minHeight: this.keyboardHeightVp > 0 ? 120 : 160,
            maxHeight: this.keyboardHeightVp > 0 ? 200 : 360
          })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 640, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 10, bottom: this.keyboardHeightVp > 0 ? 12 : (20 + this.bottomAvoidVp) })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(pickerSheetTransition(this.enableAnimations))
    }
    .width('100%')
    .height('100%')
    .transition(pickerScrimTransition(this.enableAnimations))
  }
}

/**
 * 16 种语言代码块快速插入弹窗（对齐 Android 2 列发丝网格）。
 */
@Component
export struct ComposerCodeLangSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSelectLang: (langId: string) => void = () => {};
  onDismiss: () => void = () => {};

  private langRows(): Array<PairItem<CodeLangSpec>> {
    const out: Array<PairItem<CodeLangSpec>> = [];
    for (let i = 0; i < COMPOSER_CODE_LANGS.length; i += 2) {
      out.push(new PairItem<CodeLangSpec>(
        COMPOSER_CODE_LANGS[i],
        i + 1 < COMPOSER_CODE_LANGS.length ? COMPOSER_CODE_LANGS[i + 1] : null
      ));
    }
    return out;
  }

  @Builder
  private langCell(spec: CodeLangSpec) {
    Row({ space: 8 }) {
      LinDoIcon({
        name: spec.id.length === 0 ? 'Code' : 'Terminal',
        sizeVp: 15.5,
        color: this.palette.inkSecondary
      })
      Text(spec.label)
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(8)
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onSelectLang(spec.id);
      this.onDismiss();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73000000')
        .transition(pickerScrimTransition(this.enableAnimations))
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 10 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)

        Row() {
          Text('插入代码块')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Scroll() {
          Column({ space: 0 }) {
            ForEach(this.langRows(), (pair: PairItem<CodeLangSpec>, idx: number) => {
              Column() {
                Row() {
                  this.langCell(pair.left)
                  Column().width(0.5).height(22).backgroundColor(this.palette.hairline)
                  if (pair.right !== null) {
                    this.langCell(pair.right)
                  } else {
                    Blank().layoutWeight(1)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (idx < this.langRows().length - 1) {
                  Divider().color(this.palette.hairline).strokeWidth(0.5)
                }
              }
            }, (pair: PairItem<CodeLangSpec>) => 'cl_' + pair.left.id + '_' + pair.left.label)
          }
          .width('100%')
        }
        .constraintSize({ maxHeight: 380 })
        .width('100%')
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .width('100%')
      .constraintSize({ maxWidth: 600, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 10, bottom: 20 + this.bottomAvoidVp })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(pickerSheetTransition(this.enableAnimations))
    }
    .width('100%')
    .height('100%')
    .transition(pickerScrimTransition(this.enableAnimations))
  }
}

/**
 * 1:1 复刻 Android `WorkbenchSubPanel.LINK`（双 Tab：引用站内帖搜索 + 外部链接校验插入）。
 */
@Component
export struct ComposerLinkPickerSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onInsertLink: (markdownLink: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private activeTab: 'quote_post' | 'external' = 'quote_post';
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @State private topicQuery: string = '';
  @State private topicResults: TopicSummary[] = [];
  @State private defaultLatestPool: TopicSummary[] = [];
  @State private searchingTopics: boolean = false;
  @State private searchError: string = '';

  @State private externalUrl: string = '';
  @State private externalTitle: string = '';
  @State private externalUrlError: boolean = false;

  private searchTimerId: number = -1;
  private disposed: boolean = false;
  private searchReqSeq: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    this.loadDefaultLatestTopics();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.searchReqSeq += 1;
    if (this.searchTimerId >= 0) {
      clearTimeout(this.searchTimerId);
      this.searchTimerId = -1;
    }
  }

  private async loadDefaultLatestTopics(): Promise<void> {
    const reqSeq: number = ++this.searchReqSeq;
    this.searchingTopics = true;
    this.searchError = '';
    const res: ApiResult<FeedPageResult> = await DiscourseClient.fetchTopicFeed('latest', 'daily', 0, '', 0, '');
    if (this.disposed || reqSeq !== this.searchReqSeq) {
      return;
    }
    this.searchingTopics = false;
    if (res.ok && res.data !== null) {
      this.defaultLatestPool = res.data.topics.slice(0, 15);
      if (this.topicQuery.trim().length === 0) {
        this.topicResults = this.defaultLatestPool;
      }
    } else {
      this.searchError = res.errorMessage.length > 0 ? res.errorMessage : '最近话题加载失败';
    }
  }

  private triggerTopicSearch(q: string): void {
    if (this.searchTimerId >= 0) {
      clearTimeout(this.searchTimerId);
      this.searchTimerId = -1;
    }
    const reqSeq: number = ++this.searchReqSeq;
    const clean: string = q.trim();
    if (clean.length === 0) {
      this.searchingTopics = false;
      this.searchError = '';
      this.topicResults = this.defaultLatestPool;
      return;
    }
    this.searchTimerId = setTimeout(async () => {
      this.searchTimerId = -1;
      if (this.disposed || reqSeq !== this.searchReqSeq || this.topicQuery.trim() !== clean) {
        return;
      }
      this.searchingTopics = true;
      this.searchError = '';
      const res: ApiResult<TopicSummary[]> = await DiscourseClient.searchTopics(clean);
      if (this.disposed || reqSeq !== this.searchReqSeq || this.topicQuery.trim() !== clean) {
        return;
      }
      this.searchingTopics = false;
      if (res.ok && res.data !== null && res.data.length > 0) {
        this.topicResults = res.data.slice(0, 15);
      } else {
        const lower: string = clean.toLowerCase();
        const local: TopicSummary[] = this.defaultLatestPool.filter((t: TopicSummary) =>
          t.title.toLowerCase().includes(lower) || t.originalPoster.username.toLowerCase().includes(lower)
        );
        if (local.length > 0) {
          this.topicResults = local;
        } else {
          this.topicResults = [];
          if (!res.ok) {
            this.searchError = res.errorMessage.length > 0 ? res.errorMessage : '搜索失败，请稍后重试';
          }
        }
      }
    }, 280);
  }

  private submitExternalLink(): void {
    const raw: string = this.externalUrl.trim();
    if (raw.length === 0) {
      this.externalUrlError = true;
      return;
    }
    const normalized: string = (/^https?:\/\//i.test(raw)) ? raw : ('https://' + raw);
    const validHost: boolean = /^https?:\/\/[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}(?:[:/?#].*)?$/i.test(normalized);
    if (!validHost) {
      this.externalUrlError = true;
      return;
    }
    const labelSource: string = this.externalTitle.trim().length > 0 ? this.externalTitle.trim() : normalized;
    const safeTitle: string = labelSource.replace(/\[/g, '\\[').replace(/\]/g, '\\]');
    this.onInsertLink('[' + safeTitle + '](<' + normalized + '>) ');
    this.onDismiss();
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73000000')
        .transition(pickerScrimTransition(this.enableAnimations))
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 10 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)

        Row() {
          Text('插入链接')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')

        // 顶部双 Tab 栏：引用站内帖 / 外部链接
        Row({ space: 20 }) {
          Column({ space: 4 }) {
            Text('引用站内帖')
              .fontSize(14)
              .fontWeight(this.activeTab === 'quote_post' ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeTab === 'quote_post' ? this.palette.inkPrimary : this.palette.inkSecondary)
            Column()
              .width(24)
              .height(2.5)
              .borderRadius(2)
              .backgroundColor(this.activeTab === 'quote_post' ? this.palette.tabIndicatorColor : Color.Transparent)
              .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
          }
          .alignItems(HorizontalAlign.Center)
          .onClick(() => {
            this.activeTab = 'quote_post';
          })

          Column({ space: 4 }) {
            Text('外部链接')
              .fontSize(14)
              .fontWeight(this.activeTab === 'external' ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeTab === 'external' ? this.palette.inkPrimary : this.palette.inkSecondary)
            Column()
              .width(24)
              .height(2.5)
              .borderRadius(2)
              .backgroundColor(this.activeTab === 'external' ? this.palette.tabIndicatorColor : Color.Transparent)
              .animation(this.enableAnimations ? { duration: 180, curve: Curve.EaseOut } : { duration: 0 })
          }
          .alignItems(HorizontalAlign.Center)
          .onClick(() => {
            this.activeTab = 'external';
          })
        }
        .width('100%')

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (this.activeTab === 'quote_post') {
          Row({ space: 8 }) {
            LinDoIcon({ name: 'Search', sizeVp: 15, color: this.palette.inkTertiary })
            TextInput({ text: this.topicQuery, placeholder: '搜索站内话题标题或关键词…' })
              .layoutWeight(1)
              .fontSize(13.5)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(Color.Transparent)
              .onChange((val: string) => {
                this.topicQuery = val;
                this.triggerTopicSearch(val);
              })
            if (this.topicQuery.length > 0) {
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
              }
              .width(22)
              .height(22)
              .onClick(() => {
                this.topicQuery = '';
                this.triggerTopicSearch('');
              })
            }
          }
          .width('100%')
          .height(38)
          .padding({ left: 10, right: 10 })
          .borderRadius(10)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .alignItems(VerticalAlign.Center)

          if (this.searchingTopics) {
            Column() {
              LinDoLoadingIndicator({
                label: '搜索中',
                palette: this.palette,
                compact: true,
                enableAnimations: this.enableAnimations
              })
            }
            .width('100%')
            .height(this.keyboardHeightVp > 0 ? 120 : 240)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else if (this.searchError.length > 0 && this.topicResults.length === 0) {
            Column() {
              LinDoStatusNotice({
                message: this.searchError,
                iconName: 'InfoCircle',
                actionLabel: LinDoCopy.RETRY,
                actionIconName: 'Refresh',
                emphasizeAction: false,
                showAction: true,
                palette: this.palette,
                compact: true,
                onAction: () => {
                  if (this.topicQuery.trim().length > 0) {
                    this.triggerTopicSearch(this.topicQuery);
                  } else {
                    this.loadDefaultLatestTopics();
                  }
                }
              })
            }
            .width('100%')
            .height(240)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else if (this.topicResults.length === 0) {
            Column() {
              LinDoEmptyState({
                message: '未找到匹配的站内帖子',
                actionLabel: '',
                palette: this.palette,
                enableAnimations: this.enableAnimations
              })
            }
            .width('100%')
            .height(240)
            .justifyContent(FlexAlign.Center)
          } else {
            Scroll() {
              Column({ space: 0 }) {
                ForEach(this.topicResults, (item: TopicSummary, idx: number) => {
                  Column() {
                    Row({ space: 10 }) {
                      LinDoIcon({ name: 'Link', sizeVp: 16, color: this.palette.brandGold })
                      Column({ space: 3 }) {
                        Text(item.title)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.inkPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Row({ space: 6 }) {
                          if (item.categoryName.length > 0) {
                            Text(item.categoryName)
                              .fontSize(11.5)
                              .fontColor(this.palette.inkSecondary)
                              .maxLines(1)
                          }
                          if (item.originalPoster.username.length > 0) {
                            Text('@' + item.originalPoster.username)
                              .fontSize(11.5)
                              .fontColor(this.palette.inkTertiary)
                              .maxLines(1)
                          }
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      LinDoIcon({ name: 'Plus', sizeVp: 15, color: this.palette.inkTertiary })
                    }
                    .width('100%')
                    .padding({ left: 6, right: 6, top: 11, bottom: 11 })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      const url: string = 'https://linux.do/t/topic/' + item.id.toString();
                      const safeTitle: string = item.title.replace(/\[/g, '\\[').replace(/\]/g, '\\]');
                      this.onInsertLink('[' + safeTitle + '](' + url + ') ');
                      this.onDismiss();
                    })

                    if (idx < this.topicResults.length - 1) {
                      Divider().color(this.palette.hairline).strokeWidth(0.5)
                    }
                  }
                }, (item: TopicSummary, idx: number) => 'lnk_t_' + item.id.toString() + '_' + (idx === this.topicResults.length - 1 ? 'l' : 'm'))
              }
              .width('100%')
            }
            .constraintSize({
              minHeight: this.keyboardHeightVp > 0 ? 120 : 220,
              maxHeight: this.keyboardHeightVp > 0 ? 180 : 320
            })
            .width('100%')
            .friction(HARMONY_LIST_FRICTION)
            .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          }
        } else {
          Column({ space: 12 }) {
            Column({ space: 6 }) {
              Row() {
                Text('链接地址')
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(this.externalUrlError ? this.palette.dangerText : this.palette.inkSecondary)
                  .layoutWeight(1)
                if (this.externalUrlError) {
                  Text('请输入有效的 http/https 网址')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.dangerText)
                }
              }
              .width('100%')

              Row({ space: 8 }) {
                LinDoIcon({ name: 'Globe', sizeVp: 15, color: this.palette.inkTertiary })
                TextInput({ text: this.externalUrl, placeholder: 'https://...' })
                  .layoutWeight(1)
                  .fontSize(13.5)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(Color.Transparent)
                  .onChange((val: string) => {
                    this.externalUrl = val;
                    this.externalUrlError = false;
                  })
              }
              .width('100%')
              .height(40)
              .padding({ left: 10, right: 10 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: this.externalUrlError ? 1 : 0.5, color: this.externalUrlError ? this.palette.dangerText : this.palette.hairline })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('显示文字（选填）')
                .fontSize(12.5)
                .fontWeight(600)
                .fontColor(this.palette.inkSecondary)
                .width('100%')

              Row({ space: 8 }) {
                LinDoIcon({ name: 'Edit', sizeVp: 15, color: this.palette.inkTertiary })
                TextInput({ text: this.externalTitle, placeholder: '留空则默认展示网址' })
                  .layoutWeight(1)
                  .fontSize(13.5)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(Color.Transparent)
                  .onChange((val: string) => {
                    this.externalTitle = val;
                  })
              }
              .width('100%')
              .height(40)
              .padding({ left: 10, right: 10 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: 0.5, color: this.palette.hairline })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')

            Button('插入链接')
              .type(ButtonType.Capsule)
              .width('100%')
              .height(42)
              .backgroundColor(this.palette.accent)
              .fontColor(this.palette.onAccent)
              .fontWeight(FontWeight.Bold)
              .fontSize(14)
              .margin({ top: 4 })
              .onClick(() => {
                this.submitExternalLink();
              })
          }
          .width('100%')
          .constraintSize({ minHeight: this.keyboardHeightVp > 0 ? 120 : 160 })
          .padding({ top: 6 })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 600, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 10, bottom: this.keyboardHeightVp > 0 ? 12 : (20 + this.bottomAvoidVp) })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(pickerSheetTransition(this.enableAnimations))
    }
    .width('100%')
    .height('100%')
    .transition(pickerScrimTransition(this.enableAnimations))
  }
}

/**
 * 1:1 复刻 Android `ComposerEmojiPickerSheet`（最近使用 + 官方表态 + 服务器表情包 + 内置分组 + 搜索 + 连续点选）。
 */
@Component
export struct ComposerEmojiPickerSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSelectEmoji: (shortcodeMarkdown: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private selectedGroupIndex: number = 0;
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @StorageProp(APP_STORAGE_EMOJI_CATALOG_VERSION) private emojiCatalogVersion: number = 0;
  @State private searchQuery: string = '';
  @State private recentVersion: number = 0;

  private groups(): LinuxDoEmojiGroup[] {
    const _v: number = this.emojiCatalogVersion;
    const base: LinuxDoEmojiGroup[] = _v >= 0 ? LinuxDoEmojiCatalog.getPickerGroups() : [];
    if (RECENT_EMOJI_STORE.length > 0 && this.recentVersion >= 0) {
      const recentGrp: LinuxDoEmojiGroup = new LinuxDoEmojiGroup(
        'recent',
        '最近',
        RECENT_EMOJI_STORE.slice(),
        'recent',
        '🕒',
        ''
      );
      return [recentGrp].concat(base);
    }
    return base;
  }

  private visibleItems(): LinuxDoEmojiItem[] {
    if (this.searchQuery.trim().length > 0) {
      return LinuxDoEmojiCatalog.searchEmojis(this.searchQuery);
    }
    const g: LinuxDoEmojiGroup[] = this.groups();
    if (g.length === 0) {
      return LinuxDoEmojiCatalog.officialReactions;
    }
    const safeIdx: number = Math.max(0, Math.min(g.length - 1, this.selectedGroupIndex));
    return g[safeIdx].items;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73000000')
        .transition(pickerScrimTransition(this.enableAnimations))
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 10 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)

        Row({ space: 8 }) {
          Text('选择表情')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Text('完成')
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(12)
            .backgroundColor(this.palette.activeChipBg)
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          LinDoIcon({ name: 'Search', sizeVp: 15, color: this.palette.inkTertiary })
          TextInput({ placeholder: '搜索表情中英文关键词…', text: this.searchQuery })
            .fontSize(13.5)
            .fontColor(this.palette.inkPrimary)
            .placeholderColor(this.palette.inkTertiary)
            .backgroundColor(Color.Transparent)
            .layoutWeight(1)
            .onChange((v: string) => {
              this.searchQuery = v;
            })
          if (this.searchQuery.length > 0) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 12, color: this.palette.inkTertiary })
            }
            .width(22)
            .height(22)
            .onClick(() => {
              this.searchQuery = '';
            })
          }
        }
        .width('100%')
        .height(38)
        .padding({ left: 12, right: 12 })
        .borderRadius(19)
        .backgroundColor(this.palette.subtleSurface)
        .border({ width: 0.6, color: this.palette.hairline })
        .alignItems(VerticalAlign.Center)

        if (this.searchQuery.trim().length === 0) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.groups(), (grp: LinuxDoEmojiGroup, gIdx: number) => {
                Row({ space: 4 }) {
                  if (grp.iconUnicode.length > 0) {
                    Text(grp.iconUnicode).fontSize(13)
                  }
                  Text(grp.labelZh)
                    .fontSize(12)
                    .fontWeight(this.selectedGroupIndex === gIdx ? 600 : FontWeight.Normal)
                    .fontColor(this.selectedGroupIndex === gIdx ? this.palette.activeChipText : this.palette.inkSecondary)
                }
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(14)
                .backgroundColor(this.selectedGroupIndex === gIdx ? this.palette.activeChipBg : this.palette.subtleSurface)
                .animation(this.enableAnimations ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
                .onClick(() => {
                  this.selectedGroupIndex = gIdx;
                })
              }, (grp: LinuxDoEmojiGroup) => grp.id + '_' + this.recentVersion.toString() + '_' + this.emojiCatalogVersion.toString())
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }

        if (this.visibleItems().length === 0) {
          Column() {
            LinDoEmptyState({
              message: '未找到匹配表情',
              actionLabel: '',
              palette: this.palette,
              enableAnimations: this.enableAnimations
            })
          }
          .width('100%')
          .height(220)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll() {
            Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
              ForEach(this.visibleItems(), (emo: LinuxDoEmojiItem) => {
                Stack({ alignContent: Alignment.Center }) {
                  if (emo.unicode.length > 0 && !LinuxDoEmojiCatalog.isCustomImageEmoji(emo.shortcode)) {
                    Text(emo.unicode).fontSize(22)
                  } else {
                    EchImage({
                      url: emo.resolvedImageUrl(),
                      imgWidth: 26,
                      imgHeight: 26,
                      radiusVp: 4,
                      fit: ImageFit.Contain,
                      placeholderBg: '#00000000'
                    })
                  }
                }
                .width(42)
                .height(42)
                .borderRadius(10)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  const hadRecent: boolean = RECENT_EMOJI_STORE.length > 0;
                  recordRecentEmoji(emo);
                  if (!hadRecent) {
                    this.selectedGroupIndex = this.selectedGroupIndex + 1;
                  }
                  this.recentVersion += 1;
                  this.onSelectEmoji(emo.markdownCode());
                })
              }, (emo: LinuxDoEmojiItem) => emo.group + '_' + emo.shortcode + '_' + this.emojiCatalogVersion.toString())
            }
            .width('100%')
          }
          .constraintSize({
            minHeight: this.keyboardHeightVp > 0 ? 120 : 160,
            maxHeight: this.keyboardHeightVp > 0 ? 180 : 280
          })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 600, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 10, bottom: this.keyboardHeightVp > 0 ? 12 : (20 + this.bottomAvoidVp) })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(pickerSheetTransition(this.enableAnimations))
    }
    .width('100%')
    .height('100%')
    .transition(pickerScrimTransition(this.enableAnimations))
  }
}

/**
 * 1:1 复刻 Android `WorkbenchDrawerContent`（3 大分组创作工具：互动与扩展 / 格式块与列表 / 文本与排版 + 全套原生子面板）。
 */
@Component
export struct ComposerToolsSheet {
  @Prop canUseTemplates: boolean = false;
  onOpenTemplates: () => void = () => {};
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop canQuoteOp: boolean = false;
  @Prop isFirstPost: boolean = true;
  @Prop enableAnimations: boolean = true;
  onInsertSnippet: (snippet: string) => void = () => {};
  onInsertInline: (snippet: string) => void = () => {};
  onOpenCodeLang: () => void = () => {};
  onFormatPangu: () => void = () => {};
  onQuoteOp: () => void = () => {};
  onDismiss: () => void = () => {};

  @State private subPanel: 'menu' | 'table' | 'poll' | 'details' | 'wrap' | 'headings' | 'callout' | 'ai' | 'chart' | 'date' = 'menu';
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @State private tableCols: number = 3;
  @State private tableRows: number = 3;
  @State private pollType: 'regular' | 'multiple' = 'regular';
  @State private pollResults: 'always' | 'on_vote' | 'on_close' = 'always';
  @State private pollPublic: boolean = true;
  @State private pollMinPick: number = 1;
  @State private pollMaxPick: number = 2;
  @State private pollOptsRaw: string = '方案 A\n方案 B\n方案 C';
  @State private detailsSummaryInput: string = '点击展开详情';
  @State private wrapNameInput: string = '';
  @State private wrapAttrsInput: string = '';
  @State private chartTitleInput: string = '';
  @State private chartAxisInput: string = '';
  @State private chartRows: EditableChartRow[] = [
    new EditableChartRow(1, '选项 A', '60'),
    new EditableChartRow(2, '选项 B', '40')
  ];
  @State private chartNextUid: number = 3;
  @State private dateInput: string = '';
  @State private timeInput: string = '';
  @State private timezoneInput: string = 'Asia/Shanghai';

  aboutToAppear(): void {
    const now: Date = new Date();
    const y: string = now.getFullYear().toString();
    const mNum: number = now.getMonth() + 1;
    const dNum: number = now.getDate();
    const m: string = mNum < 10 ? ('0' + mNum.toString()) : mNum.toString();
    const d: string = dNum < 10 ? ('0' + dNum.toString()) : dNum.toString();
    this.dateInput = y + '-' + m + '-' + d;
  }

  private buildCustomDateMarkup(): string {
    const d: string = this.dateInput.trim();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(d)) {
      return '';
    }
    const t: string = this.timeInput.trim();
    const tz: string = this.timezoneInput.trim();
    let out: string = '[date=' + d;
    if (/^\d{2}:\d{2}$/.test(t)) {
      out += ' time=' + t;
    }
    if (tz.length > 0 && /^[\w/+-]+$/.test(tz)) {
      out += ' timezone="' + tz + '"';
    }
    out += ']';
    return out;
  }

  private buildCurrentChartMarkup(): string | null {
    const specs: ChartRowSpec[] = [];
    for (let i = 0; i < this.chartRows.length; i++) {
      specs.push(new ChartRowSpec(this.chartRows[i].label, this.chartRows[i].value));
    }
    return ForumComposerMarkup.buildChartMarkup(this.chartTitleInput, this.chartAxisInput, specs);
  }

  private updateChartRow(uid: number, isLabel: boolean, nextText: string): void {
    const nextList: EditableChartRow[] = [];
    for (let i = 0; i < this.chartRows.length; i++) {
      const r: EditableChartRow = this.chartRows[i];
      if (r.uid === uid) {
        nextList.push(new EditableChartRow(r.uid, isLabel ? nextText : r.label, isLabel ? r.value : nextText));
      } else {
        nextList.push(r);
      }
    }
    this.chartRows = nextList;
  }

  private removeChartRow(uid: number): void {
    if (this.chartRows.length <= 1) {
      return;
    }
    this.chartRows = this.chartRows.filter((r: EditableChartRow) => r.uid !== uid);
  }

  private subPanelTitle(): string {
    if (this.subPanel === 'table') {
      return '插入表格';
    }
    if (this.subPanel === 'poll') {
      return '创建投票';
    }
    if (this.subPanel === 'details') {
      return '折叠与剧透';
    }
    if (this.subPanel === 'wrap') {
      return '自定义 Wrap 块';
    }
    if (this.subPanel === 'headings') {
      return '标题层级';
    }
    if (this.subPanel === 'callout') {
      return 'Callout 提示块';
    }
    if (this.subPanel === 'ai') {
      return 'AI 生成内容标注';
    }
    if (this.subPanel === 'chart') {
      return '图表构建器';
    }
    if (this.subPanel === 'date') {
      return '插入日期与时间';
    }
    return '更多创作工具';
  }

  @Builder
  private toolButton(iconName: string, title: string, desc: string, onTap: () => void) {
    Row({ space: 8 }) {
      LinDoIcon({ name: iconName, sizeVp: 16, color: this.palette.inkSecondary })
      Column({ space: 2 }) {
        Text(title)
          .fontSize(13)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
        Text(desc)
          .fontSize(10.5)
          .fontColor(this.palette.inkTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .layoutWeight(1)
    .padding({ left: 10, right: 10, top: 9, bottom: 9 })
    .borderRadius(10)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.5, color: this.palette.hairline })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      onTap();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73000000')
        .transition(pickerScrimTransition(this.enableAnimations))
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 10 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)

        Row({ space: 8 }) {
          if (this.subPanel !== 'menu') {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'ArrowLeft', sizeVp: 16, color: this.palette.inkPrimary })
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .onClick(() => {
              this.subPanel = 'menu';
            })
          }
          Text(this.subPanelTitle())
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (this.subPanel === 'menu') {
          Scroll() {
            Column({ space: 12 }) {
              // 1. 互动与扩展
              Text('互动与扩展')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkSecondary)
                .width('100%')

              if (this.canUseTemplates) {
                Row() {
                  this.toolButton('FileText', '论坛模板', '插入常用内容', () => {
                    this.onOpenTemplates();
                  })
                }.width('100%')
              }
              Row({ space: 8 }) {
                this.toolButton('Table', '插入表格', '自定义行列数', () => {
                  this.subPanel = 'table';
                })
                this.toolButton('BarChartPoll', '创建投票', '单选/多选/票型', () => {
                  this.subPanel = 'poll';
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('Sparkles', 'AI 标注内容', '引用/折叠/代码', () => {
                  this.subPanel = 'ai';
                })
                this.toolButton('BarChartPoll', '构建图表', '横向柱状图', () => {
                  this.subPanel = 'chart';
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('Calendar', '日期时间', '[date=...] 徽标', () => {
                  this.subPanel = 'date';
                })
                this.toolButton('Layers', '自定义 Wrap', '[wrap=...] 容器', () => {
                  this.subPanel = 'wrap';
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('KanbanBoard', 'Mermaid 图表', '流程图/时序图', () => {
                  this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.MERMAID));
                  this.onDismiss();
                })
                this.toolButton('KanbanBoard', 'Graphviz 图表', '有向拓扑图', () => {
                  this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.GRAPHVIZ));
                  this.onDismiss();
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('Bolt', 'LaTeX 公式', '$$ E = mc^2 $$', () => {
                  this.onInsertSnippet(ForumComposerMarkup.buildMathBlockMarkup());
                  this.onDismiss();
                })
                this.toolButton('Edit', '添加脚注', '^[脚注说明]', () => {
                  this.onInsertInline(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.FOOTNOTE));
                  this.onDismiss();
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                if (this.canQuoteOp) {
                  this.toolButton('Quote', '引用主楼', '插入 #1 楼摘录', () => {
                    this.onQuoteOp();
                    this.onDismiss();
                  })
                  this.toolButton('FileText', '滚动容器', '宽表/长文本滚动', () => {
                    this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.SCROLL));
                    this.onDismiss();
                  })
                } else if (this.isFirstPost) {
                  this.toolButton('BookOpen', '文章目录', '自动生成 TOC', () => {
                    this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.TOC));
                    this.onDismiss();
                  })
                  this.toolButton('FileText', '滚动容器', '宽表/长文本滚动', () => {
                    this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.SCROLL));
                    this.onDismiss();
                  })
                } else {
                  this.toolButton('FileText', '滚动容器', '宽表/长文本滚动', () => {
                    this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.SCROLL));
                    this.onDismiss();
                  })
                  Blank().layoutWeight(1)
                }
              }
              .width('100%')

              // 2. 格式块与列表
              Text('格式块与列表')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkSecondary)
                .width('100%')

              Row({ space: 8 }) {
                this.toolButton('Quote', '引用块', '> 引用内容', () => {
                  this.onInsertSnippet('> 引用内容');
                  this.onDismiss();
                })
                this.toolButton('ListBullet', '无序列表', '- 列表条目', () => {
                  this.onInsertSnippet('- 条目一\n- 条目二');
                  this.onDismiss();
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('CheckSquare', '任务列表', '- [ ] 待办项', () => {
                  this.onInsertSnippet('- [ ] 待办事项一\n- [ ] 待办事项二');
                  this.onDismiss();
                })
                this.toolButton('Terminal', '代码块', '选择编程语言', () => {
                  this.onDismiss();
                  this.onOpenCodeLang();
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('InfoCircle', 'Callout 提示', 'NOTE/TIP/WARN', () => {
                  this.subPanel = 'callout';
                })
                this.toolButton('Layers', '折叠面板', '[details] 摘要', () => {
                  this.subPanel = 'details';
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('EyeOff', '剧透遮罩', '[spoiler] 隐藏', () => {
                  this.onInsertInline(ForumComposerMarkup.buildSpoilerMarkup());
                  this.onDismiss();
                })
                this.toolButton('Sliders', '分割线', '--- 章节分隔', () => {
                  this.onInsertSnippet('---');
                  this.onDismiss();
                })
              }
              .width('100%')

              // 3. 文本与排版
              Text('文本与排版')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkSecondary)
                .width('100%')

              Row({ space: 8 }) {
                this.toolButton('Heading', '标题层级', 'H1 / H2 / H3 / H4', () => {
                  this.subPanel = 'headings';
                })
                this.toolButton('Italic', '斜体文字', '*斜体*', () => {
                  this.onInsertInline('*斜体文字*');
                  this.onDismiss();
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('Code', '行内代码', '`code` 片段', () => {
                  this.onInsertInline('`code`');
                  this.onDismiss();
                })
                this.toolButton('Edit', '删除线', '~~删除文字~~', () => {
                  this.onInsertInline('~~删除文字~~');
                  this.onDismiss();
                })
              }
              .width('100%')

              Row({ space: 8 }) {
                this.toolButton('CpuChip', '按键标签', '<kbd>Ctrl</kbd>', () => {
                  this.onInsertInline(ForumComposerMarkup.buildKbdMarkup('Ctrl + Enter'));
                  this.onDismiss();
                })
                this.toolButton('Sparkles', '中英文间距', 'Pangu 自动排版', () => {
                  this.onFormatPangu();
                  this.onDismiss();
                })
              }
              .width('100%')
            }
          }
          .constraintSize({ maxHeight: 420 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        } else if (this.subPanel === 'headings') {
          Column({ space: 0 }) {
            Row() {
              Row({ space: 8 }) {
                Text('#').fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.inkTertiary)
                Text('一级标题').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary)
              }
              .layoutWeight(1)
              .height(46)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                this.onInsertSnippet('# 一级标题');
                this.onDismiss();
              })

              Column().width(0.5).height(22).backgroundColor(this.palette.hairline)

              Row({ space: 8 }) {
                Text('##').fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.inkTertiary)
                Text('二级标题').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary)
              }
              .layoutWeight(1)
              .height(46)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                this.onInsertSnippet('## 二级标题');
                this.onDismiss();
              })
            }
            .width('100%')

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row() {
              Row({ space: 8 }) {
                Text('###').fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.inkTertiary)
                Text('三级标题').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary)
              }
              .layoutWeight(1)
              .height(46)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                this.onInsertSnippet('### 三级标题');
                this.onDismiss();
              })

              Column().width(0.5).height(22).backgroundColor(this.palette.hairline)

              Row({ space: 8 }) {
                Text('####').fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.inkTertiary)
                Text('四级标题').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary)
              }
              .layoutWeight(1)
              .height(46)
              .padding({ left: 10, right: 10 })
              .onClick(() => {
                this.onInsertSnippet('#### 四级标题');
                this.onDismiss();
              })
            }
            .width('100%')
          }
          .width('100%')
        } else if (this.subPanel === 'callout') {
          Column({ space: 0 }) {
            Row({ space: 10 }) {
              LinDoIcon({ name: 'InfoCircle', sizeVp: 16, color: '#3B82F6' })
              Text('NOTE 笔记提示').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildCalloutMarkup('NOTE'));
              this.onDismiss();
            })
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'InfoCircle', sizeVp: 16, color: '#10B981' })
              Text('TIP 实用技巧').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildCalloutMarkup('TIP'));
              this.onDismiss();
            })
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'InfoCircle', sizeVp: 16, color: '#8B5CF6' })
              Text('IMPORTANT 重要提醒').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildCalloutMarkup('IMPORTANT'));
              this.onDismiss();
            })
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'AlertTriangle', sizeVp: 16, color: '#D97706' })
              Text('WARNING 注意事项').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildCalloutMarkup('WARNING'));
              this.onDismiss();
            })
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'AlertTriangle', sizeVp: 16, color: '#EF4444' })
              Text('CAUTION 风险警告').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildCalloutMarkup('CAUTION'));
              this.onDismiss();
            })
          }
          .width('100%')
        } else if (this.subPanel === 'ai') {
          Column({ space: 0 }) {
            Row({ space: 10 }) {
              LinDoIcon({ name: 'Quote', sizeVp: 16, color: this.palette.accent })
              Text('AI 生成内容引用（> [!AI]）').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.AI_QUOTE));
              this.onDismiss();
            })
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'Layers', sizeVp: 16, color: this.palette.accent })
              Text('AI 折叠摘要（[details="摘要" ai]）').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.AI_DETAILS));
              this.onDismiss();
            })
            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'Code', sizeVp: 16, color: this.palette.accent })
              Text('AI 代码块（``` text ai）').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
            }
            .width('100%').height(46).padding({ left: 8, right: 8 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildForumMarkup(ForumMarkupKind.AI_CODE));
              this.onDismiss();
            })
          }
          .width('100%')
        } else if (this.subPanel === 'table') {
          Column({ space: 0 }) {
            Row({ space: 8 }) {
              Text('列数')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Minus', sizeVp: 15, color: this.tableCols > 2 ? this.palette.inkPrimary : this.palette.inkTertiary })
              }
              .width(34).height(34).borderRadius(17).backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                this.tableCols = Math.max(2, this.tableCols - 1);
              })
              Text(this.tableCols.toString())
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .width(28)
                .textAlign(TextAlign.Center)
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Plus', sizeVp: 15, color: this.tableCols < 6 ? this.palette.inkPrimary : this.palette.inkTertiary })
              }
              .width(34).height(34).borderRadius(17).backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                this.tableCols = Math.min(6, this.tableCols + 1);
              })
            }
            .width('100%')
            .height(48)
            .alignItems(VerticalAlign.Center)

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 8 }) {
              Text('数据行数')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .layoutWeight(1)
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Minus', sizeVp: 15, color: this.tableRows > 1 ? this.palette.inkPrimary : this.palette.inkTertiary })
              }
              .width(34).height(34).borderRadius(17).backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                this.tableRows = Math.max(1, this.tableRows - 1);
              })
              Text(this.tableRows.toString())
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .width(28)
                .textAlign(TextAlign.Center)
              Stack({ alignContent: Alignment.Center }) {
                LinDoIcon({ name: 'Plus', sizeVp: 15, color: this.tableRows < 8 ? this.palette.inkPrimary : this.palette.inkTertiary })
              }
              .width(34).height(34).borderRadius(17).backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                this.tableRows = Math.min(8, this.tableRows + 1);
              })
            }
            .width('100%')
            .height(48)
            .alignItems(VerticalAlign.Center)

            Button('插入 ' + this.tableRows.toString() + '×' + this.tableCols.toString() + ' 表格')
              .type(ButtonType.Capsule)
              .width('100%')
              .height(42)
              .backgroundColor(this.palette.accent)
              .fontColor(this.palette.onAccent)
              .fontWeight(FontWeight.Bold)
              .margin({ top: 12 })
              .onClick(() => {
                this.onInsertSnippet(ForumComposerMarkup.buildTableMarkup(this.tableCols, this.tableRows));
                this.onDismiss();
              })
          }
          .width('100%')
        } else if (this.subPanel === 'poll') {
          Scroll() {
            Column({ space: 10 }) {
            Row({ space: 8 }) {
              Text('单选投票')
                .fontSize(13)
                .fontWeight(this.pollType === 'regular' ? 600 : FontWeight.Normal)
                .fontColor(this.pollType === 'regular' ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(10)
                .backgroundColor(this.pollType === 'regular' ? this.palette.activeChipBg : this.palette.subtleSurface)
                .onClick(() => {
                  this.pollType = 'regular';
                })
              Text('多选投票')
                .fontSize(13)
                .fontWeight(this.pollType === 'multiple' ? 600 : FontWeight.Normal)
                .fontColor(this.pollType === 'multiple' ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(10)
                .backgroundColor(this.pollType === 'multiple' ? this.palette.activeChipBg : this.palette.subtleSurface)
                .onClick(() => {
                  this.pollType = 'multiple';
                })
              Blank()
              Text('公开票型')
                .fontSize(12.5)
                .fontColor(this.palette.inkSecondary)
              Toggle({ type: ToggleType.Switch, isOn: this.pollPublic })
                .selectedColor(this.palette.accent)
                .attributeModifier(new ControlMaterial(this.palette.isLightweight))
                .onChange((v: boolean) => {
                  this.pollPublic = v;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 6 }) {
              Text('结果可见')
                .fontSize(12)
                .fontColor(this.palette.inkSecondary)
              Text('始终')
                .fontSize(12)
                .fontWeight(this.pollResults === 'always' ? 600 : FontWeight.Normal)
                .fontColor(this.pollResults === 'always' ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(this.pollResults === 'always' ? this.palette.activeChipBg : this.palette.subtleSurface)
                .onClick(() => {
                  this.pollResults = 'always';
                })
              Text('投票后')
                .fontSize(12)
                .fontWeight(this.pollResults === 'on_vote' ? 600 : FontWeight.Normal)
                .fontColor(this.pollResults === 'on_vote' ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(this.pollResults === 'on_vote' ? this.palette.activeChipBg : this.palette.subtleSurface)
                .onClick(() => {
                  this.pollResults = 'on_vote';
                })
              Text('截止后')
                .fontSize(12)
                .fontWeight(this.pollResults === 'on_close' ? 600 : FontWeight.Normal)
                .fontColor(this.pollResults === 'on_close' ? this.palette.activeChipText : this.palette.inkSecondary)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(8)
                .backgroundColor(this.pollResults === 'on_close' ? this.palette.activeChipBg : this.palette.subtleSurface)
                .onClick(() => {
                  this.pollResults = 'on_close';
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.pollType === 'multiple') {
              Row({ space: 12 }) {
                Row({ space: 6 }) {
                  Text('最少选').fontSize(12).fontColor(this.palette.inkSecondary)
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Minus', sizeVp: 12, color: this.palette.inkPrimary })
                  }
                  .width(26).height(26).borderRadius(13).backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.pollMinPick = Math.max(1, this.pollMinPick - 1);
                  })
                  Text(this.pollMinPick.toString()).fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.inkPrimary)
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Plus', sizeVp: 12, color: this.palette.inkPrimary })
                  }
                  .width(26).height(26).borderRadius(13).backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.pollMinPick = Math.min(this.pollMaxPick, this.pollMinPick + 1);
                  })
                }
                Row({ space: 6 }) {
                  Text('最多选').fontSize(12).fontColor(this.palette.inkSecondary)
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Minus', sizeVp: 12, color: this.palette.inkPrimary })
                  }
                  .width(26).height(26).borderRadius(13).backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.pollMaxPick = Math.max(this.pollMinPick, this.pollMaxPick - 1);
                  })
                  Text(this.pollMaxPick.toString()).fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.inkPrimary)
                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Plus', sizeVp: 12, color: this.palette.inkPrimary })
                  }
                  .width(26).height(26).borderRadius(13).backgroundColor(this.palette.subtleSurface)
                  .onClick(() => {
                    this.pollMaxPick = Math.min(10, this.pollMaxPick + 1);
                  })
                }
              }
              .width('100%')
            }

            TextArea({ placeholder: '每行一个选项…', text: this.pollOptsRaw })
              .height(100)
              .fontSize(13.5)
              .fontColor(this.palette.inkPrimary)
              .backgroundColor(this.palette.subtleSurface)
              .borderRadius(10)
              .onChange((v: string) => {
                this.pollOptsRaw = v;
              })

            Button('插入投票')
              .type(ButtonType.Capsule)
              .width('100%')
              .height(42)
              .backgroundColor(this.palette.accent)
              .fontColor(this.palette.onAccent)
              .fontWeight(FontWeight.Bold)
              .onClick(() => {
                this.onInsertSnippet(
                  ForumComposerMarkup.buildPollMarkup(
                    this.pollType,
                    this.pollResults,
                    this.pollPublic,
                    this.pollOptsRaw.split('\n'),
                    this.pollMinPick,
                    this.pollMaxPick
                  )
                );
                this.onDismiss();
              })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: this.keyboardHeightVp > 0 ? 190 : 380 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        } else if (this.subPanel === 'details') {
          Column({ space: 8 }) {
            TextInput({ placeholder: '输入折叠面板标题…', text: this.detailsSummaryInput })
              .height(42)
              .fontSize(14)
              .fontColor(this.palette.inkPrimary)
              .backgroundColor(this.palette.subtleSurface)
              .borderRadius(10)
              .padding({ left: 12, right: 12 })
              .onChange((v: string) => {
                this.detailsSummaryInput = v;
              })

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'Layers', sizeVp: 16, color: this.palette.activeChipText })
              Text('插入折叠详情块').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
            }
            .width('100%').height(44).padding({ left: 6, right: 6 })
            .onClick(() => {
              this.onInsertSnippet(ForumComposerMarkup.buildDetailsMarkup(this.detailsSummaryInput));
              this.onDismiss();
            })

            Divider().color(this.palette.hairline).strokeWidth(0.5)

            Row({ space: 10 }) {
              LinDoIcon({ name: 'EyeOff', sizeVp: 16, color: this.palette.inkSecondary })
              Text('插入剧透遮罩（[spoiler]）').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.inkPrimary).layoutWeight(1)
              LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
            }
            .width('100%').height(44).padding({ left: 6, right: 6 })
            .onClick(() => {
              this.onInsertInline(ForumComposerMarkup.buildSpoilerMarkup());
              this.onDismiss();
            })
          }
          .width('100%')
        } else if (this.subPanel === 'chart') {
          Scroll() {
            Column({ space: 8 }) {
              TextInput({ placeholder: '图表标题（选填）', text: this.chartTitleInput })
                .height(38).fontSize(13.5).fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface).borderRadius(10).padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  this.chartTitleInput = v;
                })
              TextInput({ placeholder: '横轴标题（选填）', text: this.chartAxisInput })
                .height(38).fontSize(13.5).fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface).borderRadius(10).padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  this.chartAxisInput = v;
                })
              ForEach(this.chartRows, (row: EditableChartRow) => {
                Row({ space: 6 }) {
                  TextInput({ placeholder: '名称', text: row.label })
                    .layoutWeight(3).height(36).fontSize(13).fontColor(this.palette.inkPrimary)
                    .backgroundColor(this.palette.subtleSurface).borderRadius(8).padding({ left: 10, right: 10 })
                    .onChange((v: string) => {
                      this.updateChartRow(row.uid, true, v);
                    })
                  TextInput({ placeholder: '数值', text: row.value })
                    .layoutWeight(2).height(36).fontSize(13).fontColor(this.palette.inkPrimary)
                    .backgroundColor(this.palette.subtleSurface).borderRadius(8).padding({ left: 10, right: 10 })
                    .onChange((v: string) => {
                      this.updateChartRow(row.uid, false, v);
                    })
                  if (this.chartRows.length > 1) {
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({ name: 'Trash', sizeVp: 14, color: this.palette.dangerText })
                    }
                    .width(30).height(36)
                    .onClick(() => {
                      this.removeChartRow(row.uid);
                    })
                  }
                }
                .width('100%')
              }, (row: EditableChartRow) => 'cr_' + row.uid.toString())

              Row({ space: 8 }) {
                Button('＋ 添加一行')
                  .type(ButtonType.Capsule)
                  .height(36)
                  .backgroundColor(this.palette.subtleSurface)
                  .fontColor(this.palette.inkPrimary)
                  .fontSize(12.5)
                  .onClick(() => {
                    const nextId: number = this.chartNextUid;
                    this.chartNextUid += 1;
                    this.chartRows = this.chartRows.concat([new EditableChartRow(nextId, '', '')]);
                  })
                Blank()
                Button('插入图表')
                  .type(ButtonType.Capsule)
                  .height(38)
                  .backgroundColor(this.buildCurrentChartMarkup() !== null ? this.palette.accent : this.palette.subtleSurface)
                  .fontColor(this.buildCurrentChartMarkup() !== null ? this.palette.onAccent : this.palette.inkTertiary)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .onClick(() => {
                    const built: string | null = this.buildCurrentChartMarkup();
                    if (built !== null) {
                      this.onInsertSnippet(built);
                      this.onDismiss();
                    }
                  })
              }
              .width('100%')
              .margin({ top: 4 })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: this.keyboardHeightVp > 0 ? 180 : 360 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        } else if (this.subPanel === 'date') {
          Scroll() {
            Column({ space: 10 }) {
              TextInput({ placeholder: '日期（YYYY-MM-DD）', text: this.dateInput })
                .height(40).fontSize(13.5).fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface).borderRadius(10).padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  this.dateInput = v;
                })
              TextInput({ placeholder: '时间（选填，如 20:00）', text: this.timeInput })
                .height(40).fontSize(13.5).fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface).borderRadius(10).padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  this.timeInput = v;
                })
              TextInput({ placeholder: '时区（如 Asia/Shanghai）', text: this.timezoneInput })
                .height(40).fontSize(13.5).fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface).borderRadius(10).padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  this.timezoneInput = v;
                })

              Button('插入日期时间')
                .type(ButtonType.Capsule)
                .width('100%')
                .height(42)
                .backgroundColor(this.buildCustomDateMarkup().length > 0 ? this.palette.accent : this.palette.subtleSurface)
                .fontColor(this.buildCustomDateMarkup().length > 0 ? this.palette.onAccent : this.palette.inkTertiary)
                .fontWeight(FontWeight.Bold)
                .onClick(() => {
                  const snippet: string = this.buildCustomDateMarkup();
                  if (snippet.length > 0) {
                    this.onInsertInline(snippet);
                    this.onDismiss();
                  }
                })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: this.keyboardHeightVp > 0 ? 190 : 340 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        } else if (this.subPanel === 'wrap') {
          Scroll() {
            Column({ space: 10 }) {
              TextInput({ placeholder: 'Wrap 名称（如 card、badge，可留空）', text: this.wrapNameInput })
                .height(40)
                .fontSize(13.5)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .borderRadius(10)
                .padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  this.wrapNameInput = v;
                })

              TextArea({ placeholder: '可选属性，每行 key=value…', text: this.wrapAttrsInput })
                .height(82)
                .fontSize(13)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .borderRadius(10)
                .onChange((v: string) => {
                  this.wrapAttrsInput = v;
                })

              Button('插入 Wrap 块')
                .type(ButtonType.Capsule)
                .width('100%')
                .height(42)
                .backgroundColor(ForumComposerMarkup.wrapMarkup(this.wrapNameInput, this.wrapAttrsInput) !== null ? this.palette.accent : this.palette.subtleSurface)
                .fontColor(ForumComposerMarkup.wrapMarkup(this.wrapNameInput, this.wrapAttrsInput) !== null ? this.palette.onAccent : this.palette.inkTertiary)
                .fontWeight(FontWeight.Bold)
                .onClick(() => {
                  const snippet: string | null = ForumComposerMarkup.wrapMarkup(this.wrapNameInput, this.wrapAttrsInput);
                  if (snippet !== null) {
                    this.onInsertSnippet(snippet);
                    this.onDismiss();
                  }
                })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: this.keyboardHeightVp > 0 ? 190 : 340 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 640, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 10, bottom: this.keyboardHeightVp > 0 ? 12 : (20 + this.bottomAvoidVp) })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(pickerSheetTransition(this.enableAnimations))
    }
    .width('100%')
    .height('100%')
    .transition(pickerScrimTransition(this.enableAnimations))
  }
}
