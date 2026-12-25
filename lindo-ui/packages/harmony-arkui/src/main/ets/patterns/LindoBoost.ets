// Lindo UI HarmonyOS NEXT — L5 Patterns: LindoBoostPill, LindoBoostStrip, LindoBoostComposer (1:1 parity with Android Compose)
import {
  LINDO_BOOST_QUICK_EMOJIS,
  LINDO_BOOST_QUICK_PHRASES
} from '../tokens/LindoCommunityTokens';
import { LindoMetrics } from '../tokens/LindoTokens';
import {
  computeLindoBoostStats,
  LindoBoostStats
} from '../foundations/LindoExtensibility';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoAvatar } from '../primitives/LindoAvatar';
import { LindoChip } from '../primitives/LindoBadge';
import { LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptyBoostSlot(): void {
}

export interface LindoBoostItem {
  readonly id: string;
  readonly username: string;
  readonly content: string;
  readonly avatarSrc?: string;
  readonly canDelete?: boolean;
}

/**
 * LD-BOOST-PILL: Single LINUX DO floor Boost capsule (16vp avatar or custom `avatarSlot` + short text + tap to reveal `@username` & semantic danger delete).
 */
@Component
export struct LindoBoostPill {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop item: LindoBoostItem = { id: '', username: '', content: '' };
  @Prop expanded: boolean = false;
  @Prop hasAvatarSlot: boolean = false;
  @Prop testId: string = '';
  @BuilderParam avatarSlot: () => void = emptyBoostSlot;
  onToggleExpand?: () => void = undefined;
  onInspectUser?: (username: string) => void = undefined;
  onDelete?: (id: string) => void = undefined;

  build() {
    Row({ space: 5 }) {
      Row({ space: 5 }) {
        if (this.hasAvatarSlot) {
          this.avatarSlot();
        } else {
          LindoAvatar({
            name: this.item.username,
            username: this.item.username,
            imageSrc: this.item.avatarSrc ?? '',
            sizeVp: 16,
            useDefaultsAutoRules: false,
            autoSiteRules: false
          })
        }
        Text(this.item.content)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .fontSize(lindoMetaFp(12, this.theme))
          .maxLines(1)
      }
      .alignItems(VerticalAlign.Center)
      .responseRegion({ x: 0, y: -6, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityText(`${this.item.username} 的短评：${this.item.content}`)
      .onClick(() => {
        if (this.onToggleExpand !== undefined) {
          this.onToggleExpand();
        }
      })

      if (this.expanded && this.onInspectUser !== undefined) {
        Text(`@${this.item.username}`)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoMetaFp(11.5, this.theme))
          .fontWeight(FontWeight.Medium)
          .responseRegion({ x: 0, y: -10, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(`查看用户 ${this.item.username}`)
          .onClick(() => {
            if (this.onInspectUser !== undefined) {
              this.onInspectUser(this.item.username);
            }
          })
      }
      if (this.item.canDelete === true && this.onDelete !== undefined) {
        Row({ space: 2 }) {
          LindoIcon({
            name: 'Trash',
            sizeVp: 12,
            color: this.theme.palette.semantic.danger
          })
          if (this.expanded) {
            Text('删除')
              .fontColor(this.theme.palette.semantic.danger)
              .fontSize(lindoMetaFp(11.5, this.theme))
          }
        }
        .constraintSize({ minWidth: 32, minHeight: 28 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .borderRadius(lindoRadiusVp('pill', this.theme))
        .responseRegion({ x: 0, y: -8, width: 36, height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText('删除短评')
        .onClick(() => {
          if (this.onDelete !== undefined) {
            this.onDelete(this.item.id);
          }
        })
      }
    }
    .constraintSize({ minHeight: 32 })
    .alignItems(VerticalAlign.Center)
    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
    .borderRadius(lindoRadiusVp('pill', this.theme))
    .backgroundColor(this.theme.palette.surface.subtleSurface)
    .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}

/**
 * Wrapping strip of floor Boost capsules with shared single-expanded coordination.
 */
@Component
export struct LindoBoostStrip {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop items: LindoBoostItem[] = [];
  @Prop addLabel: string = '发短评';
  onInspectUser?: (username: string) => void = undefined;
  onDelete?: (id: string) => void = undefined;
  onAddBoost?: () => void = undefined;

  @State private expandedId: string = '';

  build() {
    if (this.items.length > 0 || this.onAddBoost !== undefined) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        ForEach(this.items, (item: LindoBoostItem) => {
          Row() {
            LindoBoostPill({
              item: item,
              expanded: this.expandedId === item.id,
              onToggleExpand: () => {
                this.expandedId = this.expandedId === item.id ? '' : item.id;
              },
              onInspectUser: this.onInspectUser,
              onDelete: this.onDelete
            })
          }
          .margin({ right: 6, bottom: 6 })
        }, (item: LindoBoostItem) => item.id)

        if (this.onAddBoost !== undefined) {
          Row({ space: 4 }) {
            LindoIcon({
              name: 'BoostRocket',
              sizeVp: 12.5,
              color: this.theme.palette.surface.inkTertiary
            })
            Text(this.addLabel)
              .fontColor(this.theme.palette.surface.inkTertiary)
              .fontSize(lindoMetaFp(11.5, this.theme))
          }
          .constraintSize({ minHeight: 32 })
          .alignItems(VerticalAlign.Center)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .margin({ right: 6, bottom: 6 })
          .borderRadius(lindoRadiusVp('pill', this.theme))
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
          .responseRegion({ x: 0, y: -6, width: '100%', height: LindoMetrics.MOBILE_MIN_HIT_TARGET })
          .accessibilityRole(AccessibilityRoleType.BUTTON)
          .accessibilityText(this.addLabel)
          .onClick(() => {
            if (this.onAddBoost !== undefined) {
              this.onAddBoost();
            }
          })
        }
      }
      .width('100%')
    }
  }
}

/**
 * LD-BOOST-COMPOSER: Single-line "小火箭 Boost" inline composer (1:1 parity with Android Compose):
 * - Live `16` grapheme / `5` emoji validator synced from SSOT `LindoCommunityTokens`
 * - Expandable quick-phrase & emoji tray
 */
@Component
export struct LindoBoostComposer {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop controlledValue: string = '';
  @Prop isControlled: boolean = false;
  @Prop submitting: boolean = false;
  @Prop placeholder: string = '发一条短评（最多 16 字）…';
  @Prop quickEmojis: string[] = LINDO_BOOST_QUICK_EMOJIS;
  @Prop quickPhrases: string[] = LINDO_BOOST_QUICK_PHRASES;
  onValueChange?: (next: string) => void = undefined;
  onSubmit?: (text: string) => void = undefined;
  onClose?: () => void = undefined;

  @State private innerText: string = '';
  @State private trayOpen: boolean = false;

  private currentText(): string {
    return this.isControlled ? this.controlledValue : this.innerText;
  }

  private updateText(next: string): void {
    if (!this.isControlled) {
      this.innerText = next;
    }
    if (this.onValueChange !== undefined) {
      this.onValueChange(next);
    }
  }

  private stats(): LindoBoostStats {
    return computeLindoBoostStats(this.currentText());
  }

  private isOverLimit(): boolean {
    const s: LindoBoostStats = this.stats();
    return s.exceedsLength || s.exceedsEmojiLimit;
  }

  private canSend(): boolean {
    return this.stats().canSubmit && !this.submitting;
  }

  private submitNow(raw: string): void {
    const s: LindoBoostStats = computeLindoBoostStats(raw);
    if (s.canSubmit && !this.submitting && this.onSubmit !== undefined) {
      this.onSubmit(raw.trim());
      if (!this.isControlled) {
        this.innerText = '';
      }
      this.trayOpen = false;
    }
  }

  build() {
    Column({ space: 6 }) {
      if (this.isOverLimit()) {
        Text(
          this.stats().exceedsEmojiLimit
            ? `最多添加 ${this.stats().maxEmojiCount} 个表情`
            : `最多输入 ${this.stats().maxVisibleLength} 个字符`
        )
          .fontColor(this.theme.palette.semantic.danger)
          .fontSize(lindoMetaFp(12, this.theme))
          .fontWeight(FontWeight.Medium)
      }

      Row({ space: 4 }) {
        LindoIconButton({
          iconName: 'Smile',
          label: this.trayOpen ? '收起快捷短语与表情' : '展开快捷短语与表情',
          buttonSize: 'sm',
          active: this.trayOpen,
          onAction: () => {
            this.trayOpen = !this.trayOpen;
          }
        })

        TextInput({ text: this.currentText(), placeholder: this.placeholder })
          .layoutWeight(1)
          .fontColor(this.theme.palette.surface.inkPrimary)
          .placeholderColor(this.theme.palette.surface.inkTertiary)
          .fontSize(lindoReadingFp(14, this.theme))
          .placeholderFont({ size: lindoReadingFp(14, this.theme) })
          .caretColor(this.theme.palette.accent)
          .backgroundColor(Color.Transparent)
          .padding(0)
          .enabled(!this.submitting)
          .enterKeyType(EnterKeyType.Send)
          .onChange((next: string) => {
            this.updateText(next);
          })
          .onSubmit(() => {
            this.submitNow(this.currentText());
          })

        Text(`${this.stats().visibleLength}/${this.stats().maxVisibleLength}`)
          .fontColor(this.isOverLimit() ? this.theme.palette.semantic.danger : this.theme.palette.surface.inkTertiary)
          .fontSize(lindoMetaFp(12, this.theme))

        LindoIconButton({
          iconName: 'Send',
          label: '发送短评',
          buttonSize: 'sm',
          tone: this.canSend() ? 'accent' : 'default',
          isEnabled: this.canSend(),
          onAction: () => {
            this.submitNow(this.currentText());
          }
        })

        if (this.onClose !== undefined) {
          LindoIconButton({
            iconName: 'Close',
            label: '关闭短评输入',
            buttonSize: 'sm',
            onAction: this.onClose
          })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET })
      .alignItems(VerticalAlign.Center)
      .padding({ left: 4, right: 4 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(this.theme.palette.surface.subtleSurface)
      .border({
        width: LindoMetrics.HAIRLINE,
        color: this.isOverLimit() ? this.theme.palette.semantic.dangerBorder : this.theme.palette.surface.hairline
      })

      if (this.trayOpen) {
        Column({ space: 8 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.quickPhrases, (phrase: string) => {
              Row() {
                LindoChip({
                  label: phrase,
                  onAction: () => {
                    this.submitNow(phrase);
                  }
                })
              }
              .margin({ right: 6, bottom: 6 })
            }, (phrase: string) => phrase)
          }
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.quickEmojis, (em: string) => {
              Row() {
                Text(em)
                  .fontSize(lindoReadingFp(15, this.theme))
              }
              .width(LindoMetrics.MOBILE_MIN_HIT_TARGET)
              .height(LindoMetrics.MOBILE_MIN_HIT_TARGET)
              .margin({ right: 4, bottom: 4 })
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(lindoRadiusVp('xs', this.theme))
              .opacity(this.stats().canAddEmoji ? 1.0 : 0.35)
              .enabled(this.stats().canAddEmoji)
              .accessibilityRole(AccessibilityRoleType.BUTTON)
              .accessibilityText(`插入表情 ${em}`)
              .onClick(() => {
                if (this.stats().canAddEmoji) {
                  this.updateText(`${this.currentText()}${em}`);
                }
              })
            }, (em: string) => em)
          }
          .width('100%')
        }
        .width('100%')
        .padding(10)
        .borderRadius(lindoRadiusVp('sm', this.theme))
        .backgroundColor(this.theme.palette.surface.elevatedSurface)
        .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
