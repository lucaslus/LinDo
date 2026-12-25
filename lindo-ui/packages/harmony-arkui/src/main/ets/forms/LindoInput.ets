// Lindo UI HarmonyOS NEXT — L2 Forms: LindoInput, LindoSearchInput, LindoTextArea (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoKbd } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyInputSlot(): void {
}

/**
 * LD-INPUT: Canonical single-line input (`minHeight >= 44vp`, themed focus ring, clear button & error state).
 */
@Component
export struct LindoInput {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop value: string = '';
  @Prop label: string = '';
  @Prop placeholder: string = '';
  @Prop helperText: string = '';
  @Prop errorText: string = '';
  @Prop leadingIcon: string = '';
  @Prop clearable: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop searchEnterKey: boolean = false;
  @Prop hasTrailingSlot: boolean = false;
  @Prop testId: string = '';
  @BuilderParam trailingSlot: () => void = emptyInputSlot;
  onValueChange?: (next: string) => void = undefined;
  onClear?: () => void = undefined;
  onSubmit?: (submitted: string) => void = undefined;

  @State private focused: boolean = false;

  private hasError(): boolean {
    return this.errorText.length > 0;
  }

  private resolveBorderColor(): string {
    const p = this.theme.palette;
    if (this.hasError()) {
      return p.semantic.dangerBorder;
    }
    if (this.focused) {
      return p.accent;
    }
    return p.surface.hairline;
  }

  build() {
    Column({ space: 6 }) {
      if (this.label.length > 0) {
        Text(this.label)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12.5, this.theme))
          .fontWeight(FontWeight.Medium)
      }

      Row({ space: 8 }) {
        if (this.leadingIcon.length > 0) {
          LindoIcon({
            name: this.leadingIcon,
            sizeVp: 16,
            color: this.theme.palette.surface.inkTertiary
          })
        }

        TextInput({ text: this.value, placeholder: this.placeholder })
          .layoutWeight(1)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .placeholderColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoReadingFp(14, this.theme))
          .placeholderFont({ size: lindoReadingFp(14, this.theme) })
          .caretColor(this.theme.palette.accent)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .enabled(this.isEnabled)
          .enterKeyType(this.searchEnterKey ? EnterKeyType.Search : EnterKeyType.Done)
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
          })
          .onChange((next: string) => {
            if (this.onValueChange !== undefined) {
              this.onValueChange(next);
            }
          })
          .onSubmit(() => {
            if (this.onSubmit !== undefined) {
              this.onSubmit(this.value);
            }
          })

        if (this.clearable && this.value.length > 0 && this.isEnabled) {
          Row() {
            LindoIcon({
              name: 'Close',
              sizeVp: 14,
              color: this.theme.palette.surface.inkTertiary
            })
          }
          .constraintSize({
            minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
            minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
          })
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(lindoRadiusVp('xs', this.theme))
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText('清空输入')
          .onClick(() => {
            if (this.onClear !== undefined) {
              this.onClear();
            } else if (this.onValueChange !== undefined) {
              this.onValueChange('');
            }
          })
        }

        if (this.hasTrailingSlot) {
          this.trailingSlot();
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: this.focused || this.hasError() ? 1 : LindoMetrics.HAIRLINE,
        color: this.resolveBorderColor()
      })

      if (this.hasError()) {
        Text(this.errorText)
          .fontColor(this.theme.palette.semantic.danger)
          .fontSize(lindoMetaFp(12, this.theme))
      } else if (this.helperText.length > 0) {
        Text(this.helperText)
          .fontColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(12, this.theme))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .opacity(this.isEnabled ? 1.0 : 0.5)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * LD-SEARCH-INPUT: Search input with leading Search icon, clear button & optional shortcut hint.
 */
@Component
export struct LindoSearchInput {
  @Prop value: string = '';
  @Prop label: string = '';
  @Prop placeholder: string = '搜索话题、#标签、@用户 或粘贴帖子链接…';
  @Prop shortcutHint: string = '';
  @Prop clearable: boolean = true;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onValueChange?: (next: string) => void = undefined;
  onClear?: () => void = undefined;
  onSubmit?: (submitted: string) => void = undefined;

  @Builder
  private shortcutSlot(): void {
    if (this.shortcutHint.length > 0) {
      LindoKbd({ text: this.shortcutHint })
    }
  }

  build() {
    LindoInput({
      value: this.value,
      label: this.label,
      placeholder: this.placeholder,
      leadingIcon: 'Search',
      clearable: this.clearable,
      isEnabled: this.isEnabled,
      searchEnterKey: true,
      hasTrailingSlot: this.shortcutHint.length > 0,
      testId: this.testId,
      trailingSlot: () => {
        this.shortcutSlot();
      },
      onValueChange: this.onValueChange,
      onClear: this.onClear,
      onSubmit: this.onSubmit
    })
  }
}

/**
 * LD-TEXTAREA: Multi-line composer text area with optional counter, Ctrl/Cmd+Enter quick submit & error state.
 */
@Component
export struct LindoTextArea {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop value: string = '';
  @Prop label: string = '';
  @Prop placeholder: string = '';
  @Prop helperText: string = '';
  @Prop errorText: string = '';
  @Prop minLines: number = 3;
  @Prop maxLength: number = 0;
  @Prop showCount: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onValueChange?: (next: string) => void = undefined;
  onQuickSubmit?: (submitted: string) => void = undefined;

  @State private focused: boolean = false;

  private isCtrlModifierDown(event: KeyEvent): boolean {
    try {
      if (event.getModifierKeyState !== undefined) {
        return event.getModifierKeyState(['Ctrl']);
      }
    } catch (_err) {
      return false;
    }
    return false;
  }

  private hasError(): boolean {
    return this.errorText.length > 0;
  }

  private resolveBorderColor(): string {
    const p = this.theme.palette;
    if (this.hasError()) {
      return p.semantic.dangerBorder;
    }
    if (this.focused) {
      return p.accent;
    }
    return p.surface.hairline;
  }

  build() {
    Column({ space: 6 }) {
      if (this.label.length > 0) {
        Text(this.label)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(12.5, this.theme))
          .fontWeight(FontWeight.Medium)
      }

      Column() {
        TextArea({ text: this.value, placeholder: this.placeholder })
          .width('100%')
          .constraintSize({ minHeight: Math.max(76, this.minLines * 24 + 12) })
          .fontColor(this.theme.palette.surface.inkPrimary)
          .placeholderColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoReadingFp(15, this.theme))
          .placeholderFont({ size: lindoReadingFp(15, this.theme) })
          .caretColor(this.theme.palette.accent)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .enabled(this.isEnabled)
          .maxLength(this.maxLength > 0 ? this.maxLength : undefined)
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
          })
          .onChange((next: string) => {
            if (this.onValueChange !== undefined) {
              this.onValueChange(next);
            }
          })
          .onKeyEvent((event: KeyEvent) => {
            if (
              this.onQuickSubmit !== undefined &&
              this.isEnabled &&
              event.type === KeyType.Down &&
              event.keyCode === 2054 &&
              (event.metaKey === 1 || this.isCtrlModifierDown(event))
            ) {
              event.stopPropagation();
              this.onQuickSubmit(this.value);
            }
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: this.focused || this.hasError() ? 1 : LindoMetrics.HAIRLINE,
        color: this.resolveBorderColor()
      })

      if (this.hasError() || this.helperText.length > 0 || this.showCount) {
        Row({ space: 8 }) {
          Text(this.hasError() ? this.errorText : this.helperText)
            .fontColor(this.hasError() ? this.theme.palette.semantic.danger : this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
            .layoutWeight(1)
          if (this.showCount) {
            Text(this.maxLength > 0 ? `${this.value.length} / ${this.maxLength}` : `${this.value.length}`)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(12, this.theme))
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .opacity(this.isEnabled ? 1.0 : 0.5)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
