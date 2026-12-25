// Lindo UI HarmonyOS NEXT — L2 Form: LindoTagMultiInput (LD-TAG-MULTI-INPUT, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  addLindoTag,
  filterLindoTagSuggestions,
  normalizeLindoTagCandidate,
  removeLastLindoTag
} from '../foundations/LindoExtensibility';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoTagChip } from '../primitives/LindoCommunityPrimitives';

/**
 * LD-TAG-MULTI-INPUT: Multi-tag editor supporting Enter/Comma commit, Backspace-remove-last,
 * `maxTags` limit, `LindoTagChip` selected pills, and filtered suggestion row.
 */
@Component
export struct LindoTagMultiInput {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop tags: string[] = [];
  @Prop suggestions: string[] = [];
  @Prop maxTags: number = 5;
  @Prop label: string = '';
  @Prop placeholder: string = '输入标签后回车添加…';
  @Prop helperText: string = '';
  @Prop errorText: string = '';
  @Prop allowCustom: boolean = true;
  @Prop isEnabled: boolean = true;
  @Prop testId: string = '';
  onChange?: (nextTags: string[]) => void = undefined;

  @State private draft: string = '';
  @State private focused: boolean = false;

  private hasError(): boolean {
    return this.errorText.length > 0;
  }

  private isAtLimit(): boolean {
    return this.tags.length >= Math.max(1, Math.floor(this.maxTags));
  }

  private filteredSuggestions(): string[] {
    return filterLindoTagSuggestions(this.suggestions, this.tags, this.draft);
  }

  private isAllowedSuggestion(candidate: string): boolean {
    const clean: string = normalizeLindoTagCandidate(candidate).toLowerCase();
    for (let i: number = 0; i < this.suggestions.length; i++) {
      if (normalizeLindoTagCandidate(this.suggestions[i]).toLowerCase() === clean) {
        return true;
      }
    }
    return false;
  }

  private commitCandidate(raw: string): void {
    if (!this.isEnabled || this.onChange === undefined) {
      return;
    }
    const clean: string = normalizeLindoTagCandidate(raw);
    if (clean.length === 0) {
      return;
    }
    if (!this.allowCustom && !this.isAllowedSuggestion(clean)) {
      return;
    }
    const next: string[] = addLindoTag(this.tags, clean, this.maxTags);
    if (next.length !== this.tags.length) {
      this.onChange(next);
    }
  }

  private removeTag(target: string): void {
    if (!this.isEnabled || this.onChange === undefined) {
      return;
    }
    const next: string[] = [];
    for (let i: number = 0; i < this.tags.length; i++) {
      if (this.tags[i] !== target) {
        next.push(this.tags[i]);
      }
    }
    this.onChange(next);
  }

  private handleDraftChange(nextRaw: string): void {
    if (nextRaw.indexOf(',') >= 0 || nextRaw.indexOf('，') >= 0) {
      const normalized: string = nextRaw.replace(/，/g, ',');
      const parts: string[] = normalized.split(',');
      let current: string[] = this.tags.slice();
      for (let i: number = 0; i < parts.length - 1; i++) {
        const clean: string = normalizeLindoTagCandidate(parts[i]);
        if (clean.length > 0 && (this.allowCustom || this.isAllowedSuggestion(clean))) {
          current = addLindoTag(current, clean, this.maxTags);
        }
      }
      if (current.length !== this.tags.length && this.onChange !== undefined) {
        this.onChange(current);
      }
      this.draft = parts[parts.length - 1];
      return;
    }
    this.draft = nextRaw;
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
        Row() {
          Text(this.label)
            .fontColor(this.theme.palette.surface.inkSecondary)
            .fontSize(lindoMetaFp(12.5, this.theme))
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Text(`${this.tags.length}/${Math.max(1, Math.floor(this.maxTags))}`)
            .fontColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoMetaFp(12, this.theme))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      Column({ space: 6 }) {
        if (this.tags.length > 0) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            ForEach(this.tags, (tag: string) => {
              Row() {
                LindoTagChip({
                  tag: tag,
                  selected: true,
                  onRemove: this.isEnabled
                    ? () => {
                      this.removeTag(tag);
                    }
                    : undefined
                })
              }
              .margin({ right: 6, bottom: 6 })
            }, (tag: string) => tag)
          }
          .width('100%')
        }

        if (!this.isAtLimit()) {
          TextInput({ text: this.draft, placeholder: this.placeholder })
            .width('100%')
            .constraintSize({ minHeight: 36 })
            .fontColor(this.theme.palette.surface.inkPrimary)
            .placeholderColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoReadingFp(14, this.theme))
            .placeholderFont({ size: lindoReadingFp(14, this.theme) })
            .caretColor(this.theme.palette.accent)
            .backgroundColor(Color.Transparent)
            .padding(0)
            .enabled(this.isEnabled)
            .enterKeyType(EnterKeyType.Done)
            .onFocus(() => {
              this.focused = true;
            })
            .onBlur(() => {
              this.focused = false;
            })
            .onChange((next: string) => {
              this.handleDraftChange(next);
            })
            .onSubmit(() => {
              this.commitCandidate(this.draft);
              this.draft = '';
            })
            .onKeyEvent((event: KeyEvent) => {
              if (
                this.isEnabled &&
                event.type === KeyType.Down &&
                event.keyCode === 2055 &&
                this.draft.length === 0 &&
                this.tags.length > 0 &&
                this.onChange !== undefined
              ) {
                this.onChange(removeLastLindoTag(this.tags));
              }
            })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .padding({ left: 10, right: 10, top: 8, bottom: 6 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: this.focused || this.hasError() ? 1 : LindoMetrics.HAIRLINE,
        color: this.resolveBorderColor()
      })

      if (!this.isAtLimit() && this.filteredSuggestions().length > 0) {
        Scroll() {
          Row({ space: 6 }) {
            ForEach(this.filteredSuggestions(), (sug: string) => {
              LindoTagChip({
                tag: sug,
                compact: true,
                onAction: this.isEnabled
                  ? () => {
                    this.commitCandidate(sug);
                    this.draft = '';
                  }
                  : undefined
              })
            }, (sug: string) => sug)
          }
          .alignItems(VerticalAlign.Center)
          .padding({ top: 2, bottom: 2 })
        }
        .width('100%')
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
      }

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
