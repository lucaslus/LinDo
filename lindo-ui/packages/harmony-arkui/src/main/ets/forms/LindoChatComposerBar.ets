// Lindo UI HarmonyOS NEXT — L2 Form: LindoChatComposerBar (LD-CHAT-COMPOSER, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoChatReplyPreview } from '../foundations/LindoExtensibility';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoIconButton } from '../primitives/LindoButton';
import { LindoSpinner } from '../primitives/LindoFeedbackPrimitives';

@Builder
function emptyChatComposerSlot(): void {
}

/**
 * LD-CHAT-COMPOSER: Adaptive chat composer bar hosting optional `+` tools toggle,
 * reply quote preview strip, `uploadStatusSlot` (`LindoUploadStatusBar`), growing input, and round send button.
 */
@Component
export struct LindoChatComposerBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop value: string = '';
  @Prop placeholder: string = '输入消息…';
  @Prop sending: boolean = false;
  @Prop isEnabled: boolean = true;
  @Prop hasCanSendOverride: boolean = false;
  @Prop canSend: boolean = true;
  @Prop submitOnEnter: boolean = true;
  @Prop toolsOpen: boolean = false;
  @Prop maxLines: number = 5;
  @Prop sendLabel: string = '发送';
  @Prop hasUploadStatusSlot: boolean = false;
  @Prop hasToolsSlot: boolean = false;
  @Prop hasLeadingSlot: boolean = false;
  @Prop testId: string = '';
  replyPreview?: LindoChatReplyPreview = undefined;
  @BuilderParam uploadStatusSlot: () => void = emptyChatComposerSlot;
  @BuilderParam toolsSlot: () => void = emptyChatComposerSlot;
  @BuilderParam leadingSlot: () => void = emptyChatComposerSlot;
  onChange?: (next: string) => void = undefined;
  onSend?: () => void = undefined;
  onCancelReply?: () => void = undefined;
  onToggleTools?: () => void = undefined;

  @State private focused: boolean = false;

  private effectiveCanSend(): boolean {
    if (!this.isEnabled || this.sending || !this.canSend) {
      return false;
    }
    if (this.hasCanSendOverride) {
      return this.canSend;
    }
    return this.value.trim().length > 0;
  }

  private isShiftDown(event: KeyEvent): boolean {
    try {
      if (event.getModifierKeyState !== undefined) {
        return event.getModifierKeyState(['Shift']);
      }
    } catch (_err) {
      return false;
    }
    return false;
  }

  private triggerSend(): void {
    if (this.effectiveCanSend() && this.onSend !== undefined) {
      this.onSend();
    }
  }

  build() {
    Column({ space: 0 }) {
      LindoDivider({ soft: true })

      if (this.replyPreview !== undefined) {
        Row({ space: 8 }) {
          Row()
            .width(2.5)
            .height(30)
            .borderRadius(lindoRadiusVp('pill', this.theme))
            .backgroundColor(this.theme.palette.accent)

          Column({ space: 1 }) {
            Text(this.replyPreview.authorName)
              .fontColor(this.theme.palette.surface.inkPrimary)
              .fontSize(lindoMetaFp(12, this.theme))
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.replyPreview.excerpt)
              .fontColor(this.theme.palette.surface.inkSecondary)
              .fontSize(lindoMetaFp(12, this.theme))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.onCancelReply !== undefined) {
            LindoIconButton({
              iconName: 'Close',
              label: '取消引用回复',
              buttonSize: 'sm',
              isEnabled: this.isEnabled && !this.sending,
              onAction: this.onCancelReply
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 12, right: 4, top: 6, bottom: 4 })
        .backgroundColor(this.theme.palette.surface.subtleSurface)
      }

      if (this.hasUploadStatusSlot) {
        Column() {
          this.uploadStatusSlot();
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 6, bottom: 2 })
      }

      Row({ space: 6 }) {
        if (this.onToggleTools !== undefined) {
          LindoIconButton({
            iconName: this.toolsOpen ? 'Close' : 'Plus',
            label: this.toolsOpen ? '收起工具' : '展开工具',
            buttonSize: 'md',
            active: this.toolsOpen,
            isEnabled: this.isEnabled && !this.sending,
            onAction: this.onToggleTools
          })
        }

        if (this.hasLeadingSlot) {
          this.leadingSlot();
        }

        Column() {
          TextArea({ text: this.value, placeholder: this.placeholder })
            .width('100%')
            .constraintSize({
              minHeight: 36,
              maxHeight: Math.max(44, this.maxLines * 22 + 12)
            })
            .fontColor(this.theme.palette.surface.inkPrimary)
            .placeholderColor(this.theme.palette.surface.inkTertiary)
            .fontSize(lindoReadingFp(14.5, this.theme))
            .placeholderFont({ size: lindoReadingFp(14.5, this.theme) })
            .caretColor(this.theme.palette.accent)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0, top: 6, bottom: 6 })
            .enabled(this.isEnabled && !this.sending)
            .onFocus(() => {
              this.focused = true;
            })
            .onBlur(() => {
              this.focused = false;
            })
            .onChange((next: string) => {
              if (this.onChange !== undefined) {
                this.onChange(next);
              }
            })
            .onKeyEvent((event: KeyEvent) => {
              if (
                this.submitOnEnter &&
                event.type === KeyType.Down &&
                event.keyCode === 2054 &&
                !this.isShiftDown(event)
              ) {
                event.stopPropagation();
                this.triggerSend();
              }
            })
        }
        .layoutWeight(1)
        .padding({ left: 14, right: 14, top: 2, bottom: 2 })
        .borderRadius(this.theme.palette.isLightweight ? 4 : 20)
        .backgroundColor(this.theme.palette.surface.subtleSurface)
        .border({
          width: this.focused ? 1 : LindoMetrics.HAIRLINE,
          color: this.focused ? this.theme.palette.accent : this.theme.palette.surface.hairline
        })

        Row() {
          Row() {
            if (this.sending) {
              LindoSpinner({ sizeVp: 14, color: this.theme.palette.accent })
            } else {
              LindoIcon({
                name: 'Send',
                sizeVp: 16,
                color: this.effectiveCanSend()
                  ? this.theme.palette.accent
                  : this.theme.palette.surface.inkTertiary
              })
            }
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(this.theme.palette.isLightweight ? 4 : lindoRadiusVp('pill', this.theme))
          .backgroundColor(
            this.effectiveCanSend() || this.sending
              ? this.theme.palette.activeChipBg
              : this.theme.palette.surface.tonalPill
          )
          .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
        }
        .constraintSize({
          minWidth: LindoMetrics.MOBILE_MIN_HIT_TARGET,
          minHeight: LindoMetrics.MOBILE_MIN_HIT_TARGET
        })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .opacity(this.effectiveCanSend() || this.sending ? 1.0 : 0.5)
        .enabled(this.effectiveCanSend())
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .accessibilityText(this.sending ? '发送中' : this.sendLabel)
        .onClick(() => {
          this.triggerSend();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      .padding({ left: 6, right: 6, top: 6, bottom: 6 })

      if (this.hasToolsSlot && this.toolsOpen) {
        LindoDivider({ soft: true })
        Column() {
          this.toolsSlot();
        }
        .width('100%')
      }
    }
    .width('100%')
    .backgroundColor(this.theme.palette.surface.cardSurface)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }
}
