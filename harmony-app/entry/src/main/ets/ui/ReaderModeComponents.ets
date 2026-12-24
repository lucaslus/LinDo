/**
 * 1:1 对齐 Android `ReaderModeComponents.kt` (`LD-023` / `LD-072`)：
 * - `ImmersiveReaderStyle` + `applyImmersivePaperPalette` + `computeImmersiveHorizontalInsetVp`；
 * - `LindoImmersiveReaderActiveBar`（沉浸阅读顶部提示条）与 `LindoImmersiveTypographySheet`（字体 / 字号 `-2..+6` / 版心宽度 / 护眼纸色面板）；
 * - `LindoTopicMapCard`（`#1` 主帖下方零额外请求话题概览卡：6 项统计、Top-12 参与者头像徽标、可折叠热门链接列表）；
 * - `LinearParentPostExpanderSection`（线性平铺流 `↩ @username #N` 原地向上展开父楼预览卡，优先复用已加载楼层，未加载时按需单楼静默补拉）；
 * - `JumpToFirstCommentPill`（`↓ 直达评论`）与宽屏 `LindoReaderMiniTimelinePill`（`>= 820vp` 迷你时间轴）。
 */
import { TitleGlass } from '../core/theme/ImmersiveGlass';
import { PostRichContent } from '../components/PostRichContent';
import {
  PostItem,
  TopicDetail,
  TopicMapInfo,
  TopicMapLink,
  TopicMapParticipant
} from '../core/model/LinuxDoModels';
import { DiscourseClient } from '../core/network/DiscourseClient';
import { RichImageItem } from '../core/render/DiscourseRichParser';
import { LinuxDoInternalRoute, LinuxDoSiteRules } from '../core/site/LinuxDoSiteRules';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';
import { SmartAvatar } from './components/SmartAvatarAndBadges';

export class ImmersiveOptionSpec {
  readonly key: string;
  readonly label: string;

  constructor(key: string, label: string) {
    this.key = key;
    this.label = label;
  }
}

export const READER_FONT_FAMILY_OPTIONS: ImmersiveOptionSpec[] = [
  new ImmersiveOptionSpec('sans', '无衬线'),
  new ImmersiveOptionSpec('serif', '衬线阅读'),
  new ImmersiveOptionSpec('mono', '等宽')
];

export const READER_WIDTH_OPTIONS: ImmersiveOptionSpec[] = [
  new ImmersiveOptionSpec('narrow', '专注窄版'),
  new ImmersiveOptionSpec('standard', '标准'),
  new ImmersiveOptionSpec('wide', '宽版'),
  new ImmersiveOptionSpec('full', '全宽')
];

export const READER_PAPER_OPTIONS: ImmersiveOptionSpec[] = [
  new ImmersiveOptionSpec('theme', '跟随主题'),
  new ImmersiveOptionSpec('light', '浅白纸'),
  new ImmersiveOptionSpec('sepia', '暖黄羊皮纸'),
  new ImmersiveOptionSpec('dark', '深灰夜间')
];

export function resolveImmersiveFontFamilyName(active: boolean, fontFamilyKey: string): string {
  if (!active) {
    return '';
  }
  if (fontFamilyKey === 'serif') {
    return 'serif';
  }
  if (fontFamilyKey === 'mono') {
    return 'monospace';
  }
  return 'HarmonyOS Sans';
}

export function resolveImmersiveFontDeltaFp(active: boolean, fontStep: number): number {
  if (!active) {
    return 0;
  }
  const clamped: number = Math.max(-2, Math.min(6, Math.round(fontStep)));
  return clamped * 1.25;
}

export function computeImmersiveHorizontalInsetVp(
  availableWidthVp: number,
  baseInsetVp: number,
  active: boolean,
  widthMode: string
): number {
  if (!active || availableWidthVp <= 0) {
    return baseInsetVp;
  }
  if (widthMode === 'full') {
    return 0;
  }
  let maxW: number = 780;
  if (widthMode === 'narrow') {
    maxW = 660;
  } else if (widthMode === 'wide') {
    maxW = 940;
  }
  if (availableWidthVp <= maxW) {
    return Math.min(baseInsetVp, 12);
  }
  return Math.max(baseInsetVp, Math.round((availableWidthVp - maxW) / 2));
}

export function applyImmersivePaperPalette(
  base: LinDoPalette,
  active: boolean,
  paperMode: string
): LinDoPalette {
  if (!active) {
    return base;
  }
  if (paperMode === 'light') {
    return new LinDoPalette(
      false,
      base.themeKey,
      '#F3F4F6',
      '#EEEFF2',
      '#FAFAFA',
      '#F3F4F6',
      '#FFFFFF',
      '#EFEFF1',
      '#FAFAFA',
      '#E6E8EC',
      '#2C3034',
      '#2C3034',
      '#2C3034',
      '#5A6068',
      '#7B818A',
      '#1E2C3034',
      base.accent,
      base.onAccent,
      base.brandGold,
      base.logoDoColor,
      base.tabIndicatorColor,
      base.activeChipBg,
      base.activeChipText,
      base.publishBtnBg,
      base.publishBtnContent,
      base.successContainer,
      base.onSuccessContainer,
      base.dangerText,
      base.dangerBg,
      base.isLightweight
    );
  }
  if (paperMode === 'sepia') {
    return new LinDoPalette(
      false,
      base.themeKey,
      '#ECE6D4',
      '#E7E0CC',
      '#F5F1E4',
      '#ECE6D4',
      '#FAF6EA',
      '#EAE3D0',
      '#F5F1E4',
      '#E2DAC4',
      '#3A352F',
      '#3A352F',
      '#3A352F',
      '#6A6258',
      '#887F73',
      '#223A352F',
      base.accent,
      base.onAccent,
      base.brandGold,
      base.logoDoColor,
      base.tabIndicatorColor,
      base.activeChipBg,
      base.activeChipText,
      base.publishBtnBg,
      base.publishBtnContent,
      base.successContainer,
      base.onSuccessContainer,
      base.dangerText,
      base.dangerBg,
      base.isLightweight
    );
  }
  if (paperMode === 'dark') {
    return new LinDoPalette(
      true,
      base.themeKey,
      '#181A1C',
      '#181A1C',
      '#1E2022',
      '#181A1C',
      '#26292C',
      '#26292C',
      '#1E2022',
      '#2E3236',
      '#D5D8DC',
      '#D5D8DC',
      '#D5D8DC',
      '#9AA0A8',
      '#777E87',
      '#24D5D8DC',
      base.accent,
      base.onAccent,
      base.brandGold,
      base.logoDoColor,
      base.tabIndicatorColor,
      base.activeChipBg,
      base.activeChipText,
      base.publishBtnBg,
      base.publishBtnContent,
      base.successContainer,
      base.onSuccessContainer,
      base.dangerText,
      base.dangerBg,
      base.isLightweight
    );
  }
  return base;
}

export function formatTopicMapShortDate(rawIsoOrText: string): string {
  const clean: string = rawIsoOrText.trim();
  if (clean.length === 0) {
    return '—';
  }
  if (clean.length >= 10 && clean.charAt(4) === '-' && clean.charAt(7) === '-') {
    return clean.slice(0, 10);
  }
  return clean;
}

function formatReaderMetric(value: number): string {
  if (value >= 10000) {
    return (value / 10000).toFixed(1) + 'w';
  }
  if (value >= 1000) {
    return (value / 1000).toFixed(1) + 'k';
  }
  return Math.max(0, Math.round(value)).toString();
}

/**
 * 沉浸阅读顶部状态条 (`LindoImmersiveReaderActiveBar`)。
 */
@Component
export struct LindoImmersiveReaderActiveBar {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onOpenSettings: () => void = () => {};
  onExitImmersive: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      LinDoIcon({ name: 'BookOpen', sizeVp: 14, color: this.palette.brandGold })
      Text('沉浸阅读')
        .fontSize(12.2)
        .fontWeight(600)
        .fontColor(this.palette.inkPrimary)
        .layoutWeight(1)

      Row() {
        Text('Aa 排版')
          .fontSize(11.8)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
      }
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(999)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.6, color: this.palette.hairline })
      .onClick(() => {
        this.onOpenSettings();
      })

      Row() {
        Text('退出')
          .fontSize(11.8)
          .fontWeight(600)
          .fontColor(this.palette.activeChipText)
      }
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(999)
      .backgroundColor(this.palette.activeChipBg)
      .onClick(() => {
        this.onExitImmersive();
      })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
    .borderRadius(16)
    .attributeModifier(new TitleGlass(this.palette, this.palette.isLightweight ? this.palette.cardSurface : (this.palette.isDark ? '#D4161922' : '#DEFAFBFD'),
      { width: 0.65, color: this.palette.hairline },
      { radius: 8, color: this.palette.isDark ? '#33000000' : '#0F0F172A', offsetX: 0, offsetY: 2 }, false, false))
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 沉浸阅读排版与护眼纸色面板 (`LindoImmersiveTypographySheet`)。
 */
@Component
export struct LindoImmersiveTypographySheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop readerFontFamily: string = 'sans';
  @Prop readerFontStep: number = 0;
  @Prop readerWidthMode: string = 'standard';
  @Prop readerPaperMode: string = 'theme';

  onChangeFontFamily: (family: string) => void = () => {};
  onChangeFontStep: (step: number) => void = () => {};
  onChangeWidthMode: (mode: string) => void = () => {};
  onChangePaperMode: (mode: string) => void = () => {};
  onDismiss: () => void = () => {};
  onExitImmersive: () => void = () => {};

  private stepLabel(): string {
    if (this.readerFontStep === 0) {
      return '标准 (0)';
    }
    return this.readerFontStep > 0 ? ('+' + this.readerFontStep.toString()) : this.readerFontStep.toString();
  }

  @Builder
  private optionPill(label: string, selected: boolean, pillEnabled: boolean, onTap: () => void) {
    Row() {
      Text(label)
        .fontSize(11.8)
        .fontWeight(selected ? 600 : FontWeight.Normal)
        .fontColor(
          !pillEnabled
            ? withHexAlpha(this.palette.inkTertiary, '73')
            : (selected ? this.palette.activeChipText : this.palette.inkPrimary)
        )
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 6, right: 6, top: 7.5, bottom: 7.5 })
    .borderRadius(9)
    .backgroundColor(selected ? this.palette.activeChipBg : this.palette.subtleSurface)
    .border({
      width: selected ? 1 : 0.5,
      color: selected ? withHexAlpha(this.palette.brandGold, 'A6') : this.palette.hairline
    })
    .onClick(() => {
      if (pillEnabled) {
        onTap();
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 12 }) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'BookOpen', sizeVp: 17, color: this.palette.brandGold })
          Text('沉浸阅读排版')
            .fontSize(15.2)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 15, color: this.palette.inkSecondary })
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 1. 字体
        Text('字体')
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.inkSecondary)
          .width('100%')
        Row({ space: 8 }) {
          ForEach(READER_FONT_FAMILY_OPTIONS, (opt: ImmersiveOptionSpec) => {
            this.optionPill(opt.label, this.readerFontFamily === opt.key, true, () => {
              this.onChangeFontFamily(opt.key);
            })
          }, (opt: ImmersiveOptionSpec) => opt.key)
        }
        .width('100%')

        // 2. 字号 (-2..+6)
        Text('字号')
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.inkSecondary)
          .width('100%')
        Row({ space: 10 }) {
          this.optionPill('A-', false, this.readerFontStep > -2, () => {
            this.onChangeFontStep(Math.max(-2, Math.min(6, this.readerFontStep - 1)));
          })

          Row() {
            Text(this.stepLabel())
              .fontSize(12.8)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
          }
          .layoutWeight(1.2)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 6, bottom: 6 })
          .onClick(() => {
            if (this.readerFontStep !== 0) {
              this.onChangeFontStep(0);
            }
          })

          this.optionPill('A+', false, this.readerFontStep < 6, () => {
            this.onChangeFontStep(Math.max(-2, Math.min(6, this.readerFontStep + 1)));
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 3. 版心宽度
        Text('版心宽度')
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.inkSecondary)
          .width('100%')
        Row({ space: 6 }) {
          ForEach(READER_WIDTH_OPTIONS, (opt: ImmersiveOptionSpec) => {
            this.optionPill(opt.label, this.readerWidthMode === opt.key, true, () => {
              this.onChangeWidthMode(opt.key);
            })
          }, (opt: ImmersiveOptionSpec) => opt.key)
        }
        .width('100%')

        // 4. 护眼纸色
        Text('护眼纸色')
          .fontSize(12)
          .fontWeight(600)
          .fontColor(this.palette.inkSecondary)
          .width('100%')
        Row({ space: 6 }) {
          ForEach(READER_PAPER_OPTIONS, (opt: ImmersiveOptionSpec) => {
            this.optionPill(opt.label, this.readerPaperMode === opt.key, true, () => {
              this.onChangePaperMode(opt.key);
            })
          }, (opt: ImmersiveOptionSpec) => opt.key)
        }
        .width('100%')

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        Row({ space: 8 }) {
          Row().layoutWeight(1)
          Text('退出沉浸阅读')
            .fontSize(12.8)
            .fontColor(this.palette.inkTertiary)
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .onClick(() => {
              this.onDismiss();
              this.onExitImmersive();
            })
          Text('完成')
            .fontSize(12.8)
            .fontWeight(600)
            .fontColor(this.palette.activeChipText)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('90%')
      .constraintSize({ maxWidth: 430 })
      .padding({ left: 18, right: 18, top: 16, bottom: 16 })
      .borderRadius(16)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.7, color: this.palette.hairline })
      .shadow({
        radius: 26,
        color: this.palette.isDark ? '#66000000' : '#240F172A',
        offsetX: 0,
        offsetY: 8
      })
    }
    .width('100%')
    .height('100%')
  }
}

/**
 * `#1` 主帖下方话题概览卡 (`LindoTopicMapCard`)。
 */
@Component
export struct LindoTopicMapCard {
  @Prop @Watch('onDetailChanged') detail: TopicDetail = new TopicDetail();
  @Prop postCount: number = 1;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = false;

  onInspectUser: (username: string) => void = () => {};
  onOpenUrl: (url: string) => void = () => {};

  @State private linksExpanded: boolean = false;
  @State private trackedTopicId: number = 0;

  private onDetailChanged(): void {
    if (this.detail.id !== this.trackedTopicId) {
      this.trackedTopicId = this.detail.id;
      this.linksExpanded = false;
    }
  }

  private participants(): TopicMapParticipant[] {
    const tm: TopicMapInfo | null = this.detail.topicMap;
    return tm !== null ? tm.participants : [];
  }

  private links(): TopicMapLink[] {
    const tm: TopicMapInfo | null = this.detail.topicMap;
    return tm !== null ? tm.links : [];
  }

  private shouldRender(): boolean {
    if (this.detail.archetype === 'private_message') {
      return false;
    }
    return this.postCount > 1 || this.participants().length > 0 || this.links().length > 0;
  }

  private createdLabel(): string {
    const tm: TopicMapInfo | null = this.detail.topicMap;
    if (tm !== null && tm.createdAtIso.trim().length > 0) {
      return formatTopicMapShortDate(tm.createdAtIso);
    }
    for (let i = 0; i < this.detail.posts.length; i++) {
      if (this.detail.posts[i].postNumber === 1) {
        return formatTopicMapShortDate(this.detail.posts[i].createdAtIso);
      }
    }
    return '—';
  }

  private lastReplyLabel(): string {
    const tm: TopicMapInfo | null = this.detail.topicMap;
    if (tm !== null && tm.lastPostedAtIso.trim().length > 0) {
      return formatTopicMapShortDate(tm.lastPostedAtIso);
    }
    if (this.detail.posts.length > 0) {
      return formatTopicMapShortDate(this.detail.posts[this.detail.posts.length - 1].createdAtIso);
    }
    return '—';
  }

  private participantTotal(): number {
    const tm: TopicMapInfo | null = this.detail.topicMap;
    const rawCount: number = tm !== null ? tm.participantCount : 0;
    return Math.max(rawCount, this.participants().length);
  }

  @Builder
  private statCell(label: string, value: string) {
    Column({ space: 1 }) {
      Text(value)
        .fontSize(12.2)
        .fontWeight(600)
        .fontColor(this.palette.inkPrimary)
        .maxLines(1)
      Text(label)
        .fontSize(10.6)
        .fontColor(this.palette.inkTertiary)
        .maxLines(1)
    }
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    if (this.shouldRender()) {
      Column() {
        Column({ space: 8 }) {
          // 1. Key topic stats strip
          Scroll() {
            Row({ space: 14 }) {
              this.statCell('创建', this.createdLabel())
              this.statCell('最后回复', this.lastReplyLabel())
              this.statCell('回复', formatReaderMetric(Math.max(0, this.postCount - 1)))
              this.statCell('浏览', formatReaderMetric(this.detail.views))
              this.statCell('获赞', formatReaderMetric(this.detail.likeCount))
              if (this.participantTotal() > 0) {
                this.statCell('参与', formatReaderMetric(this.participantTotal()))
              }
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          // 2. Top participant avatars with post-count badges
          if (this.participants().length > 0) {
            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.participants().slice(0, 12), (p: TopicMapParticipant) => {
                  Row({ space: 4 }) {
                    SmartAvatar({
                      avatarTemplate: p.avatarTemplate,
                      username: p.username,
                      sizeVp: 22,
                      palette: this.palette
                    })
                    Text(p.postCount.toString())
                      .fontSize(10.8)
                      .fontWeight(600)
                      .fontColor(this.palette.inkSecondary)
                      .maxLines(1)
                  }
                  .padding({ left: 3, right: 7, top: 2.5, bottom: 2.5 })
                  .borderRadius(999)
                  .backgroundColor(this.palette.cardSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    this.onInspectUser(p.username);
                  })
                }, (p: TopicMapParticipant) => 'tmp_' + p.username)
              }
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }

          // 3. Collapsible 热门链接 (N)
          if (this.links().length > 0) {
            Row({ space: 5 }) {
              LinDoIcon({ name: 'Link', sizeVp: 12.5, color: this.palette.brandGold })
              Text('热门链接 (' + this.links().length.toString() + ')')
                .fontSize(12)
                .fontWeight(600)
                .fontColor(this.palette.activeChipText)
              LinDoIcon({
                name: this.linksExpanded ? 'ChevronUp' : 'ChevronDown',
                sizeVp: 13,
                color: this.palette.inkTertiary
              })
            }
            .padding({ top: 2, bottom: 2 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.linksExpanded = !this.linksExpanded;
            })

            if (this.linksExpanded) {
              Column({ space: 5 }) {
                ForEach(this.links().slice(0, 15), (link: TopicMapLink, idx: number) => {
                  Row({ space: 7 }) {
                    LinDoIcon({ name: 'ExternalLink', sizeVp: 12, color: this.palette.inkTertiary })
                    Column({ space: 1 }) {
                      Text(link.title.trim().length > 0 ? link.title.trim() : link.url)
                        .fontSize(12.2)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.inkPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                      if (link.domain.trim().length > 0) {
                        Text(link.domain.trim())
                          .fontSize(10.6)
                          .fontColor(this.palette.inkTertiary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (link.clicks > 0) {
                      Text(formatReaderMetric(link.clicks))
                        .fontSize(10.8)
                        .fontColor(this.palette.inkSecondary)
                        .maxLines(1)
                        .padding({ left: 6.5, right: 6.5, top: 1.5, bottom: 1.5 })
                        .borderRadius(999)
                        .backgroundColor(this.palette.subtleSurface)
                    }
                  }
                  .width('100%')
                  .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                  .borderRadius(7)
                  .backgroundColor(this.palette.cardSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    const resolved: string = LinuxDoSiteRules.resolveUrl(link.url);
                    this.onOpenUrl(resolved);
                  })
                }, (link: TopicMapLink, idx: number) => 'tml_' + idx.toString() + '_' + link.url)
              }
              .width('100%')
            }
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(12)
        .backgroundColor(withHexAlpha(this.palette.subtleSurface, this.palette.isDark ? '9E' : 'B8'))
        .border({ width: 0.6, color: this.palette.hairline })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .backgroundColor(this.palette.cardSurface)
    }
  }
}

/**
 * 线性回复流 (`flatPostStreamLayout`) 向上原地展开父楼预览卡 (`↩ @username #N`)。
 */
@Component
export struct LinearParentPostExpanderSection {
  @Prop @Watch('onTargetChanged') topicId: number = 0;
  @Prop @Watch('onTargetChanged') currentPostNumber: number = 0;
  @Prop @Watch('onTargetChanged') targetReplyFloorNum: number = 0;
  @Prop targetReplyUsername: string = '';
  @Prop targetReplyAvatarTemplate: string = '';
  @Prop loadedParentPost: PostItem | null = null;
  @Prop streamIds: number[] = [];
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop bodyFontFamily: string = '';
  @Prop bodyFontDeltaFp: number = 0;
  @Prop isLoggedIn: boolean = false;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = false;

  onJumpToFloor: (targetFloor: number, returnToFloor: number) => void = () => {};
  onOpenTopicFloor: (topicId: number, postNumber: number) => void = () => {};
  onOpenInternalRoute: (route: LinuxDoInternalRoute) => void = () => {};
  onOpenExternalUrl: (url: string) => void = () => {};
  onInspectUser: (username: string) => void = () => {};
  onOpenImages: (images: RichImageItem[], index: number) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onRequireLogin: () => void = () => {};
  onToast: (msg: string) => void = () => {};
  resolveStreamIds: () => number[] = () => this.streamIds;

  @State private expanded: boolean = false;
  @State private fetchedParent: PostItem | null = null;
  @State private loadingRemote: boolean = false;
  private boundKey: string = '';
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.boundKey = this.makeKey();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private makeKey(): string {
    return this.topicId.toString() + '_' + this.currentPostNumber.toString() + '_' + this.targetReplyFloorNum.toString();
  }

  private onTargetChanged(): void {
    const nextKey: string = this.makeKey();
    if (nextKey !== this.boundKey) {
      this.boundKey = nextKey;
      this.expanded = false;
      this.fetchedParent = null;
      this.loadingRemote = false;
    }
  }

  private effectiveParent(): PostItem | null {
    return this.loadedParentPost !== null ? this.loadedParentPost : this.fetchedParent;
  }

  private badgeHandle(): string {
    if (this.targetReplyUsername.trim().length > 0) {
      return this.targetReplyUsername.trim();
    }
    const p: PostItem | null = this.effectiveParent();
    if (p !== null && p.username.trim().length > 0) {
      return p.username.trim();
    }
    return '楼层';
  }

  private parentDisplayLabel(): string {
    const p: PostItem | null = this.effectiveParent();
    if (p !== null) {
      const disp: string = p.displayName.trim();
      return disp.length > 0 ? disp : p.username;
    }
    return this.badgeHandle();
  }

  private parentAvatarTemplate(): string {
    const p: PostItem | null = this.effectiveParent();
    if (p !== null && p.avatarTemplate.trim().length > 0) {
      return p.avatarTemplate;
    }
    return this.targetReplyAvatarTemplate;
  }

  private async toggleExpanded(): Promise<void> {
    if (this.expanded) {
      this.expanded = false;
      return;
    }
    this.expanded = true;
    if (this.effectiveParent() !== null || this.loadingRemote || this.topicId <= 0 || this.targetReplyFloorNum <= 0) {
      return;
    }
    const reqKey: string = this.boundKey;
    this.loadingRemote = true;
    const effectiveStream: number[] = this.streamIds.length > 0 ? this.streamIds : this.resolveStreamIds();
    const remote: PostItem | null = await DiscourseClient.fetchSinglePostByNumber(
      this.topicId,
      this.targetReplyFloorNum,
      effectiveStream
    );
    if (this.disposed || this.boundKey !== reqKey) {
      return;
    }
    this.loadingRemote = false;
    this.fetchedParent = remote;
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 4.5 }) {
        LinDoIcon({
          name: 'Reply',
          sizeVp: 12,
          color: this.expanded ? this.palette.brandGold : this.palette.inkTertiary
        })
        Text('↩ @' + this.badgeHandle() + ' #' + this.targetReplyFloorNum.toString())
          .fontSize(11.8)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.expanded ? this.palette.activeChipText : this.palette.inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        LinDoIcon({
          name: this.expanded ? 'ChevronUp' : 'ChevronDown',
          sizeVp: 12.5,
          color: this.expanded ? this.palette.brandGold : this.palette.inkTertiary
        })
      }
      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
      .borderRadius(999)
      .backgroundColor(this.expanded ? this.palette.activeChipBg : this.palette.subtleSurface)
      .border({
        width: 0.6,
        color: this.expanded ? withHexAlpha(this.palette.brandGold, '8C') : this.palette.hairline
      })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.toggleExpanded();
      })

      if (this.expanded) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            SmartAvatar({
              avatarTemplate: this.parentAvatarTemplate(),
              username: this.badgeHandle(),
              sizeVp: 24,
              palette: this.palette,
              onTap: () => {
                const handle: string = this.badgeHandle();
                if (handle !== '楼层') {
                  this.onInspectUser(handle);
                }
              }
            })
            Text(this.parentDisplayLabel() + ' · #' + this.targetReplyFloorNum.toString())
              .fontSize(12.4)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Row() {
              Text('定位至 #' + this.targetReplyFloorNum.toString() + ' 楼')
                .fontSize(11.2)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.activeChipText)
                .maxLines(1)
            }
            .padding({ left: 8.5, right: 8.5, top: 3.5, bottom: 3.5 })
            .borderRadius(999)
            .backgroundColor(this.palette.cardSurface)
            .border({ width: 0.5, color: this.palette.hairline })
            .onClick(() => {
              this.onJumpToFloor(this.targetReplyFloorNum, this.currentPostNumber);
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.loadingRemote && this.effectiveParent() === null) {
            Text('正在加载父楼内容…')
              .fontSize(12.5)
              .fontColor(this.palette.inkTertiary)
          } else if (this.effectiveParent() !== null && (this.effectiveParent() as PostItem).cookedHtml.trim().length > 0) {
            PostRichContent({
              postId: (this.effectiveParent() as PostItem).id,
              cookedHtml: (this.effectiveParent() as PostItem).cookedHtml,
              polls: (this.effectiveParent() as PostItem).polls,
              palette: this.palette,
              fontScale: this.fontScale,
              bodyFontFamily: this.bodyFontFamily,
              bodyFontDeltaFp: this.bodyFontDeltaFp,
              isLoggedIn: this.isLoggedIn,
              bottomAvoidVp: this.bottomAvoidVp,
              enableAnimations: this.enableAnimations,
              onOpenTopicFloor: (tid: number, pnum: number) => {
                this.onOpenTopicFloor(tid, pnum);
              },
              onOpenInternalRoute: (route: LinuxDoInternalRoute) => {
                this.onOpenInternalRoute(route);
              },
              onOpenExternalUrl: (url: string) => {
                this.onOpenExternalUrl(url);
              },
              onInspectUser: (u: string) => {
                this.onInspectUser(u);
              },
              onOpenImages: (imgs: RichImageItem[], idx: number) => {
                this.onOpenImages(imgs, idx);
              },
              onChallengeRequired: () => {
                this.onChallengeRequired();
              },
              onRequireLogin: () => {
                this.onRequireLogin();
              },
              onToast: (msg: string) => {
                this.onToast(msg);
              }
            })
          } else {
            Text('暂无法获取 #' + this.targetReplyFloorNum.toString() + ' 楼详情，可点击右上角直接跳转')
              .fontSize(12.2)
              .fontColor(this.palette.inkTertiary)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(10)
        .backgroundColor(withHexAlpha(this.palette.subtleSurface, this.palette.isDark ? 'B8' : 'D9'))
        .border({ width: 0.7, color: this.palette.hairline })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * 主楼 `#1` 快捷胶囊 `↓ 直达评论` (`LD-072`)。
 */
@Component
export struct JumpToFirstCommentPill {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop pillEnabled: boolean = true;
  onTap: () => void = () => {};

  build() {
    Row() {
      Text('↓ 直达评论')
        .fontSize(12)
        .fontWeight(600)
        .fontColor(this.palette.activeChipText)
        .maxLines(1)
    }
    .height(34)
    .padding({ left: 10, right: 10 })
    .borderRadius(17)
    .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
    .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
    .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
    .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.pillEnabled ? 1.0 : 0.5)
    .onClick(() => {
      if (this.pillEnabled) {
        this.onTap();
      }
    })
  }
}

/**
 * 宽屏 (`>= 820vp`) + 线性平铺流迷你时间轴胶囊 (`LindoReaderMiniTimelinePill`, `LD-023`)。
 */
@Component
export struct LindoReaderMiniTimelinePill {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop createdAtText: string = '';
  @Prop currentFloor: number = 1;
  @Prop totalFloorCount: number = 1;
  @Prop lastPostedAtText: string = '';
  onTap: () => void = () => {};

  build() {
    Row({ space: 5 }) {
      Text(formatTopicMapShortDate(this.createdAtText))
        .fontSize(11)
        .fontColor(this.palette.inkTertiary)
        .maxLines(1)
      Text('—')
        .fontSize(10.5)
        .fontColor(withHexAlpha(this.palette.inkTertiary, 'A6'))
        .maxLines(1)
      Text(this.currentFloor.toString() + '/' + this.totalFloorCount.toString())
        .fontSize(11.2)
        .fontWeight(600)
        .fontColor(this.palette.inkSecondary)
        .maxLines(1)
      Text('—')
        .fontSize(10.5)
        .fontColor(withHexAlpha(this.palette.inkTertiary, 'A6'))
        .maxLines(1)
      Text(formatTopicMapShortDate(this.lastPostedAtText))
        .fontSize(11)
        .fontColor(this.palette.inkTertiary)
        .maxLines(1)
    }
    .height(34)
    .padding({ left: 10, right: 10 })
    .borderRadius(17)
    .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
    .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
    .border({ width: 0.65, color: this.palette.isDark ? '#38FFFFFF' : '#260F172A' })
    .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => {
      this.onTap();
    })
  }
}
