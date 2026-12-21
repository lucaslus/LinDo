/**
 * 1:1 对齐 Android `CustomTopRangeComponents.kt` (`LD-091` / `#19`)：
 * 热榜「自定义」日期区间与排序面板：
 * - 编辑起止日期、快捷预设（近7天 / 近30天 / 近90天）或排序胶囊（按赞数 / 按浏览量 / 按回复数）期间发送 0 次请求；
 * - 仅在用户显式点击「应用」按钮时校验并触发 `onApply`。
 */
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';

export type CustomTopOrderKey = 'likes' | 'views' | 'posts';

export class CustomTopSortSpec {
  readonly key: CustomTopOrderKey;
  readonly label: string;

  constructor(key: CustomTopOrderKey, label: string) {
    this.key = key;
    this.label = label;
  }
}

export class CustomTopPresetSpec {
  readonly days: number;
  readonly label: string;

  constructor(days: number, label: string) {
    this.days = days;
    this.label = label;
  }
}

export const CUSTOM_TOP_SORT_SPECS: CustomTopSortSpec[] = [
  new CustomTopSortSpec('likes', '按赞数'),
  new CustomTopSortSpec('views', '按浏览量'),
  new CustomTopSortSpec('posts', '按回复数')
];

export const CUSTOM_TOP_PRESET_SPECS: CustomTopPresetSpec[] = [
  new CustomTopPresetSpec(7, '近7天'),
  new CustomTopPresetSpec(30, '近30天'),
  new CustomTopPresetSpec(90, '近90天')
];

export class CustomTopRangeConfig {
  afterDate: string;
  beforeDate: string;
  orderBy: CustomTopOrderKey;

  constructor(afterDate: string, beforeDate: string, orderBy: CustomTopOrderKey = 'likes') {
    this.afterDate = afterDate;
    this.beforeDate = beforeDate;
    this.orderBy = orderBy;
  }

  static defaultLast30Days(nowMs: number = Date.now()): CustomTopRangeConfig {
    const todayIso: string = formatIsoLocalDateFromMs(nowMs);
    const afterIso: string = stepIsoDateString(todayIso, -30);
    return new CustomTopRangeConfig(afterIso, todayIso, 'likes');
  }
}

const ISO_DATE_RE: RegExp = /^(\d{4})-(\d{2})-(\d{2})$/;
const MS_PER_DAY: number = 86_400_000;

function pad2Digits(n: number): string {
  return n < 10 ? ('0' + n.toString()) : n.toString();
}

export function formatIsoLocalDateFromMs(ms: number): string {
  const d: Date = new Date(ms);
  return d.getFullYear().toString() + '-' + pad2Digits(d.getMonth() + 1) + '-' + pad2Digits(d.getDate());
}

export function parseValidIsoLocalDateUtcMs(raw: string): number | null {
  const clean: string = raw.trim();
  const m: RegExpExecArray | null = ISO_DATE_RE.exec(clean);
  if (m === null) {
    return null;
  }
  const year: number = Number(m[1] ?? '0');
  const month: number = Number(m[2] ?? '0');
  const day: number = Number(m[3] ?? '0');
  if (!Number.isFinite(year) || !Number.isFinite(month) || !Number.isFinite(day)) {
    return null;
  }
  if (year < 1970 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  const utcMs: number = Date.UTC(year, month - 1, day);
  const check: Date = new Date(utcMs);
  if (
    check.getUTCFullYear() !== year ||
    check.getUTCMonth() !== month - 1 ||
    check.getUTCDate() !== day
  ) {
    return null;
  }
  return utcMs;
}

export function isValidIsoLocalDate(raw: string): boolean {
  return parseValidIsoLocalDateUtcMs(raw) !== null;
}

export function stepIsoDateString(raw: string, deltaDays: number): string {
  const parsedMs: number | null = parseValidIsoLocalDateUtcMs(raw);
  const baseUtcMs: number = parsedMs !== null
    ? parsedMs
    : (parseValidIsoLocalDateUtcMs(formatIsoLocalDateFromMs(Date.now())) ?? Date.now());
  const shifted: Date = new Date(baseUtcMs + Math.round(deltaDays) * MS_PER_DAY);
  return shifted.getUTCFullYear().toString() + '-' +
    pad2Digits(shifted.getUTCMonth() + 1) + '-' +
    pad2Digits(shifted.getUTCDate());
}

@Component
export struct CustomTopRangeBar {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop @Watch('onCommittedConfigChanged') committedConfig: CustomTopRangeConfig | null = null;
  @Prop isLoggedIn: boolean = false;
  @Prop isLoading: boolean = false;

  onApply: (config: CustomTopRangeConfig) => void = () => {};
  onRequireLogin: () => void = () => {};

  @State private draftAfter: string = '';
  @State private draftBefore: string = '';
  @State private draftOrder: CustomTopOrderKey = 'likes';
  @State private validationError: string = '';

  aboutToAppear(): void {
    this.syncFromCommitted();
  }

  private onCommittedConfigChanged(): void {
    if (this.committedConfig !== null) {
      this.draftAfter = this.committedConfig.afterDate;
      this.draftBefore = this.committedConfig.beforeDate;
      this.draftOrder = this.committedConfig.orderBy;
      this.validationError = '';
    }
  }

  private syncFromCommitted(): void {
    const init: CustomTopRangeConfig = this.committedConfig !== null
      ? this.committedConfig
      : CustomTopRangeConfig.defaultLast30Days();
    this.draftAfter = init.afterDate;
    this.draftBefore = init.beforeDate;
    this.draftOrder = init.orderBy;
  }

  private sanitizeDateDraft(next: string): string {
    let out: string = '';
    for (let i = 0; i < next.length && out.length < 10; i++) {
      const ch: string = next.charAt(i);
      if ((ch >= '0' && ch <= '9') || ch === '-') {
        out += ch;
      }
    }
    return out;
  }

  private handleApplyClick(): void {
    if (this.isLoading) {
      return;
    }
    const afterMs: number | null = parseValidIsoLocalDateUtcMs(this.draftAfter);
    const beforeMs: number | null = parseValidIsoLocalDateUtcMs(this.draftBefore);
    if (afterMs === null || beforeMs === null) {
      this.validationError = '请输入有效日期（格式 YYYY-MM-DD）';
      return;
    }
    const cleanAfter: string = this.draftAfter.trim();
    const cleanBefore: string = this.draftBefore.trim();
    let normAfter: string = cleanAfter;
    let normBefore: string = cleanBefore;
    if (afterMs > beforeMs) {
      normAfter = cleanBefore;
      normBefore = cleanAfter;
    }
    this.draftAfter = normAfter;
    this.draftBefore = normBefore;
    this.validationError = '';
    this.onApply(new CustomTopRangeConfig(normAfter, normBefore, this.draftOrder));
  }

  @Builder
  private renderDateInputChip(isAfterField: boolean) {
    Row({ space: 3 }) {
      Text(isAfterField ? '起' : '止')
        .fontSize(11)
        .fontColor(this.palette.inkTertiary)

      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({ name: 'Minus', sizeVp: 11, color: this.palette.inkSecondary })
      }
      .width(20)
      .height(20)
      .borderRadius(10)
      .onClick(() => {
        if (isAfterField) {
          this.draftAfter = stepIsoDateString(this.draftAfter, -1);
        } else {
          this.draftBefore = stepIsoDateString(this.draftBefore, -1);
        }
        this.validationError = '';
      })

      TextInput({ text: isAfterField ? this.draftAfter : this.draftBefore })
        .width(92)
        .height(24)
        .padding({ left: 2, right: 2, top: 0, bottom: 0 })
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .caretColor(this.palette.brandGold)
        .backgroundColor(Color.Transparent)
        .maxLength(10)
        .onChange((val: string) => {
          const clean: string = this.sanitizeDateDraft(val);
          if (isAfterField) {
            if (clean !== this.draftAfter) {
              this.draftAfter = clean;
              this.validationError = '';
            }
          } else {
            if (clean !== this.draftBefore) {
              this.draftBefore = clean;
              this.validationError = '';
            }
          }
        })

      Stack({ alignContent: Alignment.Center }) {
        LinDoIcon({ name: 'Plus', sizeVp: 11, color: this.palette.inkSecondary })
      }
      .width(20)
      .height(20)
      .borderRadius(10)
      .onClick(() => {
        if (isAfterField) {
          this.draftAfter = stepIsoDateString(this.draftAfter, 1);
        } else {
          this.draftBefore = stepIsoDateString(this.draftBefore, 1);
        }
        this.validationError = '';
      })
    }
    .padding({ left: 6, right: 6, top: 2.5, bottom: 2.5 })
    .borderRadius(7)
    .backgroundColor(this.palette.cardSurface)
    .border({ width: 0.5, color: this.palette.hairline })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 8 }) {
      if (!this.isLoggedIn) {
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Lock', sizeVp: 14, color: this.palette.inkTertiary })
          Text('自定义日期区间热榜需登录社区账号后查询')
            .fontSize(12.2)
            .fontColor(this.palette.inkSecondary)
            .layoutWeight(1)
          Text('去登录')
            .fontSize(11.8)
            .fontWeight(600)
            .fontColor(this.palette.publishBtnContent)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(999)
            .backgroundColor(this.palette.publishBtnBg)
            .onClick(() => {
              this.onRequireLogin();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        // Row 1: Date range inputs + quick presets
        Scroll() {
          Row({ space: 6 }) {
            LinDoIcon({ name: 'Calendar', sizeVp: 13.5, color: this.palette.inkSecondary })
            this.renderDateInputChip(true)
            Text('—')
              .fontSize(11.5)
              .fontColor(this.palette.inkTertiary)
            this.renderDateInputChip(false)

            ForEach(CUSTOM_TOP_PRESET_SPECS, (preset: CustomTopPresetSpec) => {
              Text(preset.label)
                .fontSize(11.2)
                .fontColor(this.palette.inkSecondary)
                .maxLines(1)
                .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                .borderRadius(7)
                .backgroundColor(this.palette.cardSurface)
                .border({ width: 0.5, color: this.palette.hairline })
                .onClick(() => {
                  const todayIso: string = formatIsoLocalDateFromMs(Date.now());
                  this.draftAfter = stepIsoDateString(todayIso, -preset.days);
                  this.draftBefore = todayIso;
                  this.validationError = '';
                })
            }, (preset: CustomTopPresetSpec) => preset.days.toString())
          }
          .alignItems(VerticalAlign.Center)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        // Row 2: 3 sort pills + explicit 应用 button
        Row({ space: 6 }) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(CUSTOM_TOP_SORT_SPECS, (orderSpec: CustomTopSortSpec) => {
                Text(orderSpec.label)
                  .fontSize(11.8)
                  .fontWeight(this.draftOrder === orderSpec.key ? 600 : FontWeight.Normal)
                  .fontColor(this.draftOrder === orderSpec.key ? this.palette.activeChipText : this.palette.inkSecondary)
                  .maxLines(1)
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .borderRadius(7)
                  .backgroundColor(this.draftOrder === orderSpec.key ? this.palette.activeChipBg : this.palette.cardSurface)
                  .border({
                    width: this.draftOrder === orderSpec.key ? 0.9 : 0.5,
                    color: this.draftOrder === orderSpec.key
                      ? withHexAlpha(this.palette.brandGold, '99')
                      : this.palette.hairline
                  })
                  .onClick(() => {
                    this.draftOrder = orderSpec.key;
                  })
              }, (orderSpec: CustomTopSortSpec) => orderSpec.key)
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)

          Row() {
            Text(this.isLoading ? '查询中…' : '应用')
              .fontSize(12)
              .fontWeight(600)
              .fontColor(this.palette.publishBtnContent)
              .maxLines(1)
          }
          .padding({ left: 13, right: 13, top: 5, bottom: 5 })
          .borderRadius(999)
          .backgroundColor(this.palette.publishBtnBg)
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
          .opacity(this.isLoading ? 0.68 : 1.0)
          .onClick(() => {
            this.handleApplyClick();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.validationError.length > 0) {
          Text(this.validationError)
            .fontSize(11.5)
            .fontColor(this.palette.brandGold)
            .width('100%')
        }
      }
    }
    .width('100%')
    .margin({ top: 8 })
    .padding({ left: 11, right: 11, top: 9, bottom: 9 })
    .borderRadius(12)
    .backgroundColor(this.palette.subtleSurface)
    .border({ width: 0.6, color: this.palette.hairline })
  }
}
