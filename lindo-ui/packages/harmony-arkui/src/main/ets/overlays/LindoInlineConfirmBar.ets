// Lindo UI HarmonyOS NEXT — L4 Overlay: LindoInlineConfirmBar (LD-INLINE-CONFIRM, 1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoButton } from '../primitives/LindoButton';

/**
 * LD-INLINE-CONFIRM: Inline confirmation strip preventing modal-over-modal stacking.
 * Uses `dangerBg`/`dangerBorder` when `destructive = true`, wraps cleanly at 1.28× max font scale,
 * and disables cancel while `busy = true`.
 */
@Component
export struct LindoInlineConfirmBar {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop open: boolean = true;
  @Prop message: string = '';
  @Prop description: string = '';
  @Prop confirmLabel: string = '确认';
  @Prop cancelLabel: string = '取消';
  @Prop destructive: boolean = true;
  @Prop busy: boolean = false;
  @Prop testId: string = '';
  onConfirm?: () => void = undefined;
  onCancel?: () => void = undefined;

  build() {
    if (this.open) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        Row({ space: 8 }) {
          LindoIcon({
            name: 'AlertTriangle',
            sizeVp: 16,
            color: this.destructive
              ? this.theme.palette.semantic.danger
              : this.theme.palette.accent
          })
          Column({ space: this.description.length > 0 ? 2 : 0 }) {
            if (this.message.length > 0) {
              Text(this.message)
                .fontColor(
                  this.destructive
                    ? this.theme.palette.semantic.danger
                    : this.theme.palette.surface.inkPrimary
                )
                .fontSize(lindoReadingFp(13.5, this.theme))
                .fontWeight(FontWeight.Medium)
            }
            if (this.description.length > 0) {
              Text(this.description)
                .fontColor(this.theme.palette.surface.inkSecondary)
                .fontSize(lindoMetaFp(12, this.theme))
            }
          }
          .alignItems(HorizontalAlign.Start)
          .flexShrink(1)
        }
        .alignItems(this.description.length > 0 ? VerticalAlign.Top : VerticalAlign.Center)
        .margin({ right: 8, top: 4, bottom: 4 })
        .flexShrink(1)

        Row({ space: 6 }) {
          LindoButton({
            text: this.cancelLabel,
            variant: 'tonal',
            buttonSize: 'sm',
            isEnabled: !this.busy,
            onAction: () => {
              if (!this.busy && this.onCancel !== undefined) {
                this.onCancel();
              }
            }
          })
          LindoButton({
            text: this.confirmLabel,
            variant: this.destructive ? 'danger_solid' : 'primary',
            buttonSize: 'sm',
            loading: this.busy,
            onAction: () => {
              if (!this.busy && this.onConfirm !== undefined) {
                this.onConfirm();
              }
            }
          })
        }
        .alignItems(VerticalAlign.Center)
        .margin({ top: 4, bottom: 4 })
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 6, bottom: 6 })
      .borderRadius(lindoRadiusVp('sm', this.theme))
      .backgroundColor(
        this.destructive
          ? this.theme.palette.semantic.dangerBg
          : this.theme.palette.surface.subtleSurface
      )
      .border({
        width: LindoMetrics.HAIRLINE,
        color: this.destructive
          ? this.theme.palette.semantic.dangerBorder
          : this.theme.palette.surface.hairline
      })
      .id(this.testId.length > 0 ? this.testId : undefined)
    }
  }
}
