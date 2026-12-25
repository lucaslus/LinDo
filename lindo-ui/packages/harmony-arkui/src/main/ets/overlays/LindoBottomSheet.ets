// Lindo UI HarmonyOS NEXT — L4 Overlays: LindoBottomSheet (1:1 parity with Android Compose)
import { LindoMetrics } from '../tokens/LindoTokens';
import { LindoDivider } from '../foundations/LindoFoundations';
import {
  lindoMetaFp,
  lindoRadiusVp,
  lindoReadingFp,
  LindoThemeState
} from '../foundations/LindoTheme';
import { LindoIconButton } from '../primitives/LindoButton';

@Builder
function emptySheetSlot(): void {
}

/**
 * LD-SHEET: Adaptive-height mobile bottom sheet (1:1 parity with Android Compose `LindoBottomSheet`):
 * - Uses native HarmonyOS `bindSheet` (`SheetSize.FIT_CONTENT`, zero blur, solid `elevatedSurface`)
 * - Top corners `md(14vp)` / lightweight `0vp`, subtle centered `32×3.5vp` drag handle, content-adaptive height
 */
@Component
export struct LindoBottomSheet {
  @Consume('lindoTheme') theme: LindoThemeState;
  @Prop @Watch('syncOpen') open: boolean = false;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop showHandle: boolean = true;
  @Prop hideCloseButton: boolean = false;
  @Prop hasHeaderActions: boolean = false;
  @Prop hasFooter: boolean = false;
  @Prop testId: string = '';
  @BuilderParam headerActions: () => void = emptySheetSlot;
  @BuilderParam footer: () => void = emptySheetSlot;
  @BuilderParam content: () => void = emptySheetSlot;
  onDismiss?: () => void = undefined;

  @State private sheetOpen: boolean = false;

  aboutToAppear(): void {
    this.sheetOpen = this.open;
  }

  private syncOpen(): void {
    this.sheetOpen = this.open;
  }

  private hasHeaderMeta(): boolean {
    return this.title.length > 0 || this.subtitle.length > 0 || this.hasHeaderActions;
  }

  private hasHeader(): boolean {
    return this.hasHeaderMeta() || !this.hideCloseButton;
  }

  private handleDismiss(): void {
    this.sheetOpen = false;
    if (this.onDismiss !== undefined) {
      this.onDismiss();
    }
  }

  @Builder
  private sheetContentBuilder(): void {
    Column() {
      if (this.showHandle) {
        Row() {
          Row()
            .width(32)
            .height(3.5)
            .borderRadius(lindoRadiusVp('pill', this.theme))
            .backgroundColor(this.theme.palette.surface.hairline)
        }
        .width('100%')
        .padding({ top: 8, bottom: 4 })
        .justifyContent(FlexAlign.Center)
      }

      if (this.hasHeader()) {
        Row({ space: 8 }) {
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
              label: '关闭抽屉',
              buttonSize: 'sm',
              onAction: () => {
                this.handleDismiss();
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 6, top: 4, bottom: 6 })

        if (this.hasHeaderMeta()) {
          LindoDivider({ soft: true })
        }
      }

      Scroll() {
        Column() {
          this.content();
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .constraintSize({ maxHeight: 540 })
      .scrollBar(BarState.Auto)

      if (this.hasFooter) {
        LindoDivider({ soft: true })
        Row({ space: 8 }) {
          this.footer();
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 16, top: 10, bottom: 16 })
      }
    }
    .width('100%')
    .borderRadius({
      topLeft: this.theme.palette.isLightweight ? this.theme.palette.radius.none : this.theme.palette.radius.md,
      topRight: this.theme.palette.isLightweight ? this.theme.palette.radius.none : this.theme.palette.radius.md
    })
    .backgroundColor(this.theme.palette.surface.elevatedSurface)
    .border({ width: { top: LindoMetrics.HAIRLINE }, color: this.theme.palette.surface.hairline })
    .accessibilityRole(AccessibilityRoleType.DIALOG)
    .id(this.testId.length > 0 ? this.testId : undefined)
  }

  build() {
    Column()
      .width(0)
      .height(0)
      .bindSheet($$this.sheetOpen, this.sheetContentBuilder(), {
        detents: [SheetSize.FIT_CONTENT, SheetSize.MEDIUM, SheetSize.LARGE],
        dragBar: false,
        showClose: false,
        backgroundColor: this.theme.palette.surface.elevatedSurface,
        blurStyle: BlurStyle.NONE,
        maskColor: this.theme.palette.semantic.scrimSheet,
        onDisappear: () => {
          if (this.open && this.onDismiss !== undefined) {
            this.onDismiss();
          }
        }
      })
  }
}
