import { ControlMaterial } from '../core/theme/ImmersiveGlass';
import {
  AppearanceMode,
  BRAND_THEMES,
  BrandThemeKey,
  BrandThemeSpec,
  DEFAULT_LIGHT_PALETTE,
  FONT_SCALE_LABELS,
  FONT_SCALE_PRESETS,
  LinDoPalette,
  withHexAlpha
} from '../core/theme/LinDoPalette';
import { LinDoIcon } from '../components/LinDoIcon';

export class SettingsChoiceItem {
  key: string;
  label: string;
  iconName: string;

  constructor(key: string, label: string, iconName: string = '') {
    this.key = key;
    this.label = label;
    this.iconName = iconName;
  }
}

function isLightHexColor(hex: string): boolean {
  const clean: string = hex.replace('#', '');
  if (clean.length < 6) {
    return false;
  }
  const offset: number = clean.length === 8 ? 2 : 0;
  const r: number = parseInt(clean.slice(offset, offset + 2), 16) / 255;
  const g: number = parseInt(clean.slice(offset + 2, offset + 4), 16) / 255;
  const b: number = parseInt(clean.slice(offset + 4, offset + 6), 16) / 255;
  const lum: number = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return lum > 0.40;
}

/**
 * 1:1 对齐 Android `SettingsControls.kt` 基础行组件与设置控件。
 */
@Component
export struct SettingsGroupHeader {
  @Prop title: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  build() {
    Text(this.title)
      .fontSize(12.5)
      .fontWeight(600)
      .fontColor(this.palette.inkTertiary)
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 6 })
  }
}

@Component
export struct SettingsActionRow {
  @Prop iconName: string = 'Settings';
  @Prop title: string = '';
  @Prop valueText: string = '';
  @Prop iconColorHex: string = '';
  @Prop showDot: boolean = false;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};
  @State private pressed: boolean = false;

  build() {
    Row({ space: 14 }) {
      LinDoIcon({
        name: this.iconName,
        sizeVp: 20,
        color: this.iconColorHex.length > 0 ? this.iconColorHex : this.palette.inkSecondary
      })
      Text(this.title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.inkPrimary)
        .layoutWeight(1)

      if (this.showDot) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.palette.brandGold)
      }

      if (this.valueText.length > 0) {
        Text(this.valueText)
          .fontSize(13)
          .fontColor(this.palette.inkTertiary)
          .maxLines(1)
          .constraintSize({ maxWidth: 136 })
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
    }
    .width('100%')
    .constraintSize({ minHeight: 50 })
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.pressed ? this.palette.subtleSurface : Color.Transparent)
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onTap();
    })
  }
}

@Component
export struct SettingsToggleRow {
  @Prop iconName: string = 'Sliders';
  @Prop title: string = '';
  @Prop hint: string = '';
  @Prop info: string = '';
  @Prop checked: boolean = false;
  @Prop enabledRow: boolean = true;
  @Prop indentNoIcon: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onChange: (val: boolean) => void = () => {};
  @State private pressed: boolean = false;
  @State private infoOpen: boolean = false;

  private explanationText(): string {
    const primary: string = this.info.trim();
    if (primary.length > 0) {
      return primary;
    }
    return this.hint.trim();
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        if (this.iconName.length > 0) {
          LinDoIcon({ name: this.iconName, sizeVp: 20, color: this.palette.inkSecondary })
            .margin({ right: 4 })
        }
        Text(this.title)
          .fontSize(15)
          .fontColor(this.enabledRow ? this.palette.inkPrimary : this.palette.inkSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.explanationText().length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: 'InfoCircle',
              sizeVp: 14,
              color: this.infoOpen ? this.palette.activeChipText : this.palette.inkTertiary
            })
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .backgroundColor(this.infoOpen ? this.palette.activeChipBg : Color.Transparent)
          .accessibilityText('查看「' + this.title + '」说明')
          .onClick(() => {
            this.infoOpen = !this.infoOpen;
          })
        }

        Toggle({ type: ToggleType.Switch, isOn: this.checked })
          .selectedColor(this.palette.brandGold)
          .switchPointColor(this.palette.onAccent)
          .enabled(this.enabledRow)
          .attributeModifier(new ControlMaterial(this.palette.isLightweight))
          .onChange((v: boolean) => {
            if (this.enabledRow && v !== this.checked) {
              this.onChange(v);
            }
          })
      }
      .width('100%')
      .constraintSize({ minHeight: 50 })
      .opacity(this.enabledRow ? 1.0 : 0.65)
      .padding({
        left: this.iconName.length === 0 && !this.indentNoIcon ? 0 : 16,
        right: this.iconName.length === 0 && !this.indentNoIcon ? 0 : 16,
        top: 8,
        bottom: 8
      })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.pressed && this.enabledRow ? this.palette.subtleSurface : Color.Transparent)
      .onTouch((ev: TouchEvent) => {
        if (!this.enabledRow) {
          this.pressed = false;
          return;
        }
        if (ev.type === TouchType.Down) {
          this.pressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.pressed = false;
        }
      })
      .onClick(() => {
        if (this.enabledRow) {
          this.onChange(!this.checked);
        }
      })

      if (this.infoOpen && this.explanationText().length > 0) {
        Text(this.explanationText())
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.palette.inkSecondary)
          .width('100%')
          .padding({
            left: this.iconName.length === 0 ? 0 : 50,
            right: this.iconName.length === 0 && !this.indentNoIcon ? 0 : 16,
            bottom: 10
          })
      }

      if (this.showDivider) {
        Divider()
          .color(this.palette.hairline)
          .strokeWidth(0.5)
          .margin({
            left: this.iconName.length === 0 ? 0 : 50,
            right: this.iconName.length === 0 && !this.indentNoIcon ? 0 : 16
          })
      }
    }
    .width('100%')
  }
}

@Component
export struct ExpandableSettingRow {
  @Prop iconName: string = 'Settings';
  @Prop title: string = '';
  @Prop valueText: string = '';
  @Prop info: string = '';
  @Prop swatchHex: string = '';
  @Prop appearanceModeValue: string = '';
  @Prop fontBadgeLabel: string = '';
  @Prop fontPreviewScale: number = 1.0;
  @Prop fullWidth: boolean = false;
  @Prop showDivider: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;

  @BuilderParam contentBuilder: () => void = this.defaultEmptyBuilder;
  @State private expanded: boolean = false;
  @State private pressed: boolean = false;
  @State private infoOpen: boolean = false;

  private expandTransition(): TransitionEffect {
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

  @Builder
  private defaultEmptyBuilder() {
  }

  build() {
    Column() {
      Row({ space: 0 }) {
        LinDoIcon({ name: this.iconName, sizeVp: 20, color: this.palette.inkSecondary })
        Column().width(14)
        Text(this.title)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.inkPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (!this.expanded) {
          Row({ space: 7 }) {
            if (this.swatchHex.length > 0) {
              Row()
                .width(18)
                .height(18)
                .borderRadius(9)
                .backgroundColor(this.swatchHex)
                .border({ width: 0.5, color: this.palette.hairline })
            } else if (this.appearanceModeValue === 'light' || this.appearanceModeValue === 'dark') {
              LinDoIcon({
                name: this.appearanceModeValue === 'light' ? 'Sun' : 'Moon',
                sizeVp: 16,
                color: this.palette.inkTertiary
              })
            } else if (this.appearanceModeValue === 'system') {
              Row() {
                Column().width(8).height(16).backgroundColor('#F4F6F8')
                Column().width(8).height(16).backgroundColor('#17191E')
              }
              .width(16)
              .height(16)
              .borderRadius(8)
              .clip(true)
              .border({ width: 0.8, color: this.palette.inkTertiary })
            } else if (this.fontBadgeLabel.length > 0) {
              Text('Aa')
                .fontSize(14 * this.fontPreviewScale)
                .lineHeight(20)
                .fontColor(this.palette.inkTertiary)
            }

            if (this.valueText.length > 0) {
              Text(this.valueText)
                .fontSize(13)
                .fontColor(this.palette.inkTertiary)
                .maxLines(1)
                .constraintSize({ maxWidth: 120 })
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .margin({ left: 8 })
          .alignItems(VerticalAlign.Center)
        }

        if (this.info.trim().length > 0) {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({
              name: 'InfoCircle',
              sizeVp: 14,
              color: this.infoOpen ? this.palette.activeChipText : this.palette.inkTertiary
            })
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .margin({ left: 6 })
          .backgroundColor(this.infoOpen ? this.palette.activeChipBg : Color.Transparent)
          .accessibilityText('查看「' + this.title + '」说明')
          .onClick(() => {
            this.infoOpen = !this.infoOpen;
          })
        }

        Column().width(6)
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({
            name: 'ChevronDown',
            sizeVp: 14,
            color: this.palette.inkTertiary
          })
        }
        .width(16)
        .height(16)
        .rotate({ angle: this.expanded ? 180 : 0 })
        .animation(this.enableAnimations ? { duration: 180, curve: Curve.FastOutSlowIn } : { duration: 0 })
      }
      .width('100%')
      .constraintSize({ minHeight: 50 })
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.pressed ? this.palette.subtleSurface : Color.Transparent)
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.pressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.pressed = false;
        }
      })
      .onClick(() => {
        this.expanded = !this.expanded;
      })

      if (this.infoOpen && this.info.trim().length > 0) {
        Text(this.info.trim())
          .fontSize(12)
          .lineHeight(18)
          .fontColor(this.palette.inkSecondary)
          .width('100%')
          .padding({ left: 50, right: 16, bottom: 10 })
      }

      if (this.expanded) {
        Column() {
          this.contentBuilder()
        }
        .width('100%')
        .constraintSize({ maxWidth: this.fullWidth ? 1200 : 600 })
        .padding({ left: 16, right: 16, top: 4, bottom: 12 })
        .transition(this.expandTransition())
      }

      if (this.showDivider) {
        Divider()
          .color(this.palette.hairline)
          .strokeWidth(0.5)
          .margin({ left: 50, right: 16 })
      }
    }
    .width('100%')
  }
}

@Component
export struct SettingsChoices {
  @Prop options: SettingsChoiceItem[] = [];
  @Prop selectedKey: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onSelect: (key: string) => void = () => {};

  build() {
    Row({ space: 4 }) {
      ForEach(this.options, (opt: SettingsChoiceItem) => {
        Row() {
          Row({ space: 5 }) {
            if (opt.iconName === 'SystemSplit') {
              Row() {
                Column().width(7.5).height(15).backgroundColor('#F4F6F8')
                Column().width(7.5).height(15).backgroundColor('#17191E')
              }
              .width(15)
              .height(15)
              .borderRadius(7.5)
              .clip(true)
              .border({
                width: 0.8,
                color: withHexAlpha(
                  this.selectedKey === opt.key ? this.palette.activeChipText : this.palette.inkSecondary,
                  '99'
                )
              })
            } else if (opt.iconName.length > 0) {
              LinDoIcon({
                name: opt.iconName,
                sizeVp: 15,
                color: this.selectedKey === opt.key ? this.palette.activeChipText : this.palette.inkSecondary
              })
            }
            Text(opt.label)
              .fontSize(13)
              .lineHeight(18)
              .fontWeight(this.selectedKey === opt.key ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.selectedKey === opt.key ? this.palette.activeChipText : this.palette.inkSecondary)
              .maxLines(1)
          }
          .width('100%')
          .height(36)
          .padding({ left: 6, right: 6 })
          .borderRadius(7)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .backgroundColor(
            this.selectedKey === opt.key
              ? this.palette.activeChipBg
              : withHexAlpha(this.palette.subtleSurface, 'A6')
          )
          .animation(this.enableAnimations ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
        }
        .layoutWeight(1)
        .height(48)
        .padding({ top: 6, bottom: 6 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onSelect(opt.key);
        })
      }, (opt: SettingsChoiceItem) => opt.key)
    }
    .width('100%')
  }
}

@Component
export struct SettingsAppearanceChoices {
  @Prop selected: AppearanceMode = 'system';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop enableAnimations: boolean = true;
  onSelect: (mode: AppearanceMode) => void = () => {};

  private choices(): SettingsChoiceItem[] {
    return [
      new SettingsChoiceItem('light', '浅色', 'Sun'),
      new SettingsChoiceItem('dark', '深色', 'Moon'),
      new SettingsChoiceItem('system', '跟随系统', 'SystemSplit')
    ];
  }

  build() {
    SettingsChoices({
      options: this.choices(),
      selectedKey: this.selected,
      palette: this.palette,
      enableAnimations: this.enableAnimations,
      onSelect: (k: string) => {
        if (k === 'light' || k === 'dark' || k === 'system') {
          this.onSelect(k);
        }
      }
    })
  }
}

@Component
export struct SettingsThemeChoices {
  @Prop selected: BrandThemeKey = 'WARM_ORANGE';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onSelect: (key: BrandThemeKey) => void = () => {};

  build() {
    Scroll() {
      Row({ space: 0 }) {
        ForEach(BRAND_THEMES, (theme: BrandThemeSpec) => {
          Stack({ alignContent: Alignment.Center }) {
            Stack({ alignContent: Alignment.Center }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.selected === theme.key) {
                  LinDoIcon({
                    name: 'Check',
                    sizeVp: 13,
                    color: isLightHexColor(theme.swatchColor) ? '#101217' : '#FFFFFF'
                  })
                }
              }
              .width(22)
              .height(22)
              .borderRadius(11)
              .backgroundColor(theme.swatchColor)
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .border({
              width: this.selected === theme.key ? 1 : 0,
              color: this.selected === theme.key ? this.palette.activeChipText : Color.Transparent
            })
          }
          .width(48)
          .height(48)
          .borderRadius(24)
          .onClick(() => {
            this.onSelect(theme.key);
          })
        }, (theme: BrandThemeSpec) => theme.key)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }
}

@Component
export struct SettingsFontSlider {
  @Prop @Watch('onFontScalePropChanged') fontScaleIndex: number = 2;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onSelectIndex: (idx: number) => void = () => {};

  @State private previewIdx: number = 2;

  aboutToAppear(): void {
    this.syncPreviewFromProp();
  }

  private onFontScalePropChanged(): void {
    this.syncPreviewFromProp();
  }

  private syncPreviewFromProp(): void {
    this.previewIdx = Math.max(0, Math.min(FONT_SCALE_PRESETS.length - 1, this.fontScaleIndex));
  }

  private clampedIdx(): number {
    return Math.max(0, Math.min(FONT_SCALE_PRESETS.length - 1, Math.round(this.previewIdx)));
  }

  private previewScale(): number {
    return FONT_SCALE_PRESETS[this.clampedIdx()] ?? 1.0;
  }

  private previewLabel(): string {
    return FONT_SCALE_LABELS[this.clampedIdx()] ?? '标准';
  }

  build() {
    Column({ space: 6 }) {
      Row() {
        Text('最小')
          .fontSize(12)
          .fontColor(this.palette.inkSecondary)
        Blank()
        Text(this.previewLabel())
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.activeChipText)
        Blank()
        Text('最大')
          .fontSize(12)
          .fontColor(this.palette.inkSecondary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Slider({
        value: this.previewIdx,
        min: 0,
        max: FONT_SCALE_PRESETS.length - 1,
        step: 1,
        style: SliderStyle.OutSet
      })
        .blockColor(this.palette.brandGold)
        .trackColor(this.palette.hairline)
        .selectedColor(this.palette.brandGold)
        .showSteps(true)
        .width('100%')
        .attributeModifier(new ControlMaterial(this.palette.isLightweight))
        .onChange((val: number, mode: SliderChangeMode) => {
          const idx: number = Math.max(0, Math.min(FONT_SCALE_PRESETS.length - 1, Math.round(val)));
          this.previewIdx = idx;
          if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            if (idx !== this.fontScaleIndex) {
              this.onSelectIndex(idx);
            }
          }
        })

      Text('恰好的字号，让阅读更舒服。')
        .fontSize(16 * this.previewScale())
        .lineHeight(24 * this.previewScale())
        .fontColor(this.palette.inkSecondary)
        .width('100%')
    }
    .width('100%')
  }
}

/**
 * Top-level settings group navigation row on Profile main screen (iOS / WeChat / Telegram pattern).
 * Tapping pushes a dedicated secondary settings sub-page so Level-1 and Level-2 menus never mix.
 */
@Component
export struct SettingsGroupEntryRow {
  @Prop groupKey: string = '';
  @Prop iconName: string = 'Settings';
  @Prop title: string = '';
  @Prop summary: string = '';
  @Prop showDivider: boolean = true;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onTap: () => void = () => {};
  @State private pressed: boolean = false;

  build() {
    Column({ space: 0 }) {
      Row({ space: 0 }) {
        Stack({ alignContent: Alignment.Center }) {
          LinDoIcon({ name: this.iconName, sizeVp: 18, color: this.palette.inkSecondary })
        }
        .width(32)
        .height(32)
        .borderRadius(this.palette.isLightweight ? 0 : 8)
        .backgroundColor(this.palette.subtleSurface)

        Column().width(12)
        Text(this.title)
          .fontSize(15.5)
          .fontWeight(600)
          .fontColor(this.palette.inkPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.summary.trim().length > 0) {
          Text(this.summary)
            .fontSize(12.5)
            .fontColor(this.palette.inkTertiary)
            .maxLines(1)
            .constraintSize({ maxWidth: 136 })
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 10 })
        }

        Column().width(6)
        Stack() {
          LinDoIcon({
            name: 'ChevronRight',
            sizeVp: 14.5,
            color: this.palette.inkTertiary
          })
        }
        .translate({ x: !this.palette.isLightweight && this.pressed ? 3 : 0 })
        .animation(this.palette.isLightweight ? { duration: 0 } : { duration: 140, curve: Curve.EaseOut })
      }
      .id('settings_group_' + this.groupKey)
      .width('100%')
      .constraintSize({ minHeight: 54 })
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.pressed ? this.palette.subtleSurface : this.palette.cardSurface)
      .scale(
        !this.palette.isLightweight && this.pressed
          ? { x: 0.992, y: 0.992 }
          : { x: 1, y: 1 }
      )
      .animation(this.palette.isLightweight ? { duration: 0 } : { duration: 120, curve: Curve.EaseOut })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.pressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.pressed = false;
        }
      })
      .onClick(() => {
        this.onTap();
      })

      if (this.showDivider) {
        Divider()
          .color(this.palette.hairline)
          .strokeWidth(0.5)
          .margin({ left: 60, right: 16 })
      }
    }
    .width('100%')
  }
}
