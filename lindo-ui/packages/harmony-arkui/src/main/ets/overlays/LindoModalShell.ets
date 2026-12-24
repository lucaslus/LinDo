// Lindo UI HarmonyOS NEXT — L4 Overlays: LindoModalShell & LindoConfirmDialog (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider, LindoIcon } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoButton, LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptyModalSlot(): void {
}

export type LindoModalSize = 'compact' | 'standard' | 'wide' | 'search';

function resolveModalMaxWidthVp(size: LindoModalSize): number {
  switch (size) {
    case 'compact':
      return LindoMetrics.MODAL_COMPACT_MAX_WIDTH;
    case 'wide':
      return 720;
    case 'search':
      return LindoMetrics.MODAL_SEARCH_MAX_WIDTH;
    case 'standard':
    default:
      return LindoMetrics.MODAL_STANDARD_MAX_WIDTH;
  }
}

/**
 * LD-MODAL: The ONE canonical centered modal shell (1:1 parity with Android Compose `LindoModalShell`):
 * - Uses HarmonyOS `bindContentCover` for root-level portal presentation (never clipped by split panes)
 * - `md(14vp)` / lightweight `6vp` radius, `elevatedSurface`, `0.5vp` hairline, elastic height up to 640vp
 */
@Component
export struct LindoModalShell {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('syncOpen') open: boolean = false;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop iconName: string = '';
  @Prop modalSize: LindoModalSize = 'standard';
  @Prop closeOnScrim: boolean = true;
  @Prop useDefaultCloseOnScrim: boolean = true;
  @Prop hideCloseButton: boolean = false;
  @Prop showHeaderDivider: boolean = true;
  @Prop showFooterDivider: boolean = true;
  @Prop hasHeaderActions: boolean = false;
  @Prop hasFooterLeading: boolean = false;
  @Prop hasFooter: boolean = false;
  @BuilderParam headerActions: () => void = emptyModalSlot;
  @BuilderParam footerLeading: () => void = emptyModalSlot;
  @BuilderParam footer: () => void = emptyModalSlot;
  @BuilderParam content: () => void = emptyModalSlot;
  onDismiss?: () => void = undefined;

  @State private coverOpen: boolean = false;

  aboutToAppear(): void {
    this.coverOpen = this.open;
  }

  private syncOpen(): void {
    this.coverOpen = this.open;
  }

  private canCloseOnScrim(): boolean {
    return this.useDefaultCloseOnScrim ? this.theme.defaults.modalCloseOnScrim : this.closeOnScrim;
  }

  private hasHeader(): boolean {
    return this.title.length > 0 || this.subtitle.length > 0 || this.hasHeaderActions || !this.hideCloseButton;
  }

  private handleDismiss(): void {
    this.coverOpen = false;
    if (this.onDismiss !== undefined) {
      this.onDismiss();
    }
  }

  @Builder
  private modalCoverBuilder(): void {
    Stack({ alignContent: Alignment.Center }) {
      // Full-screen scrim
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.theme.palette.semantic.scrimModal)
        .onClick(() => {
          if (this.canCloseOnScrim()) {
            this.handleDismiss();
          }
        })

      // Centered modal card
      Column() {
        if (this.hasHeader()) {
          Row({ space: 8 }) {
            if (this.iconName.length > 0) {
              LindoIcon({
                name: this.iconName,
                sizeVp: 17,
                color: this.theme.palette.accent
              })
            }
            Column({ space: this.subtitle.length > 0 ? 2 : 0 }) {
              if (this.title.length > 0) {
                Text(this.title)
                  .fontColor(this.theme.palette.surface.inkPrimary)
                  .fontSize(lindoReadingFp(17, this.theme))
                  .fontWeight(FontWeight.Medium)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              if (this.subtitle.length > 0) {
                Text(this.subtitle)
                  .fontColor(this.theme.palette.surface.inkTertiary)
                  .fontSize(lindoMetaFp(12, this.theme))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.hasHeaderActions) {
              this.headerActions();
            }

            if (!this.hideCloseButton) {
              LindoIconButton({
                iconName: 'Close',
                label: '关闭弹窗',
                buttonSize: 'sm',
                onAction: () => {
                  this.handleDismiss();
                }
              })
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 48 })
          .alignItems(VerticalAlign.Center)
          .padding({ left: 16, right: 6, top: 6, bottom: 6 })

          if (this.showHeaderDivider) {
            LindoDivider({ soft: true })
          }
        }

        Scroll() {
          Column() {
            this.content();
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        }
        .width('100%')
        .constraintSize({ maxHeight: 520 })
        .scrollBar(BarState.Auto)

        if (this.hasFooter || this.hasFooterLeading) {
          if (this.showFooterDivider) {
            LindoDivider({ soft: true })
          }
          Row({ space: 8 }) {
            Row() {
              if (this.hasFooterLeading) {
                this.footerLeading();
              }
            }
            .layoutWeight(1)
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              if (this.hasFooter) {
                this.footer();
              }
            }
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        }
      }
      .width('92%')
      .constraintSize({ maxWidth: resolveModalMaxWidthVp(this.modalSize), maxHeight: 640 })
      .clip(true)
      .borderRadius(lindoRadiusVp('md', this.theme))
      .backgroundColor(this.theme.palette.surface.elevatedSurface)
      .border({ width: LindoMetrics.HAIRLINE, color: this.theme.palette.surface.hairline })
      .onClick(() => {
        // Consume taps inside the modal container so scrim dismiss does not fire
      })
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column()
      .width(0)
      .height(0)
      .bindContentCover($$this.coverOpen, this.modalCoverBuilder(), {
        modalTransition: this.theme.reduceMotion ? ModalTransition.NONE : ModalTransition.ALPHA,
        backgroundColor: Color.Transparent,
        onDisappear: () => {
          if (this.open && this.onDismiss !== undefined) {
            this.onDismiss();
          }
        }
      })
  }
}

/**
 * LD-CONFIRM: Standard confirmation dialog built on `LindoModalShell(compact)`, distinguishing normal vs destructive actions.
 */
@Component
export struct LindoConfirmDialog {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop open: boolean = false;
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop iconName: string = '';
  @Prop confirmLabel: string = '确认';
  @Prop cancelLabel: string = '取消';
  @Prop hideCancel: boolean = false;
  @Prop destructive: boolean = false;
  @Prop loading: boolean = false;
  @Prop hasExtraContent: boolean = false;
  @BuilderParam extraContent: () => void = emptyModalSlot;
  onDismiss?: () => void = undefined;
  onConfirm?: () => void = undefined;

  @Builder
  private footerButtons(): void {
    if (!this.hideCancel) {
      LindoButton({
        text: this.cancelLabel,
        variant: 'tonal',
        isEnabled: !this.loading,
        onAction: () => {
          if (!this.loading && this.onDismiss !== undefined) {
            this.onDismiss();
          }
        }
      })
    }
    LindoButton({
      text: this.confirmLabel,
      variant: this.destructive ? 'danger_solid' : 'primary',
      loading: this.loading,
      onAction: () => {
        if (!this.loading && this.onConfirm !== undefined) {
          this.onConfirm();
        }
      }
    })
  }

  @Builder
  private dialogBody(): void {
    Column({ space: 12 }) {
      if (this.description.length > 0) {
        Text(this.description)
          .fontColor(this.theme.palette.surface.inkSecondary)
          .fontSize(lindoReadingFp(14, this.theme))
          .lineHeight(lindoReadingFp(21, this.theme))
      }
      if (this.hasExtraContent) {
        this.extraContent();
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    LindoModalShell({
      open: this.open,
      title: this.title,
      iconName: this.iconName,
      modalSize: 'compact',
      hasFooter: true,
      footer: () => {
        this.footerButtons();
      },
      content: () => {
        this.dialogBody();
      },
      onDismiss: () => {
        if (!this.loading && this.onDismiss !== undefined) {
          this.onDismiss();
        }
      }
    })
  }
}
