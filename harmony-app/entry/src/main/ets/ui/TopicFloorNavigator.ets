import { ControlMaterial } from '../core/theme/ImmersiveGlass';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { inputMethod } from '@kit.IMEKit';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_KEYBOARD_HEIGHT_VP } from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

const QUICK_JUMP_TOP_PATH: string = 'M5.5 4.75 L18.5 4.75 M12 8.75 L12 19.5 M7.5 13.25 L12 8.75 L16.5 13.25';
const QUICK_JUMP_BOTTOM_PATH: string = 'M5.5 19.25 L18.5 19.25 M12 4.5 L12 15.25 M7.5 10.75 L12 15.25 L16.5 10.75';

@Component
struct QuickJumpWingIcon {
  @Prop @Watch('redraw') isTop: boolean = true;
  @Prop @Watch('redraw') sizeVp: number = 16;
  @Prop @Watch('redraw') colorHex: string = '#161A22';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings, LengthMetricsUnit.PX);
  private canvasReady: boolean = false;

  private fallbackToPx(vp: number): number {
    try {
      return this.getUIContext().vp2px(vp);
    } catch (_err) {
      return vp * 3;
    }
  }

  private redraw(): void {
    if (!this.canvasReady) {
      return;
    }
    const size: number = this.sizeVp > 0 ? this.sizeVp : 16;
    const wPx: number = this.ctx.width > 0 ? this.ctx.width : this.fallbackToPx(size);
    const hPx: number = this.ctx.height > 0 ? this.ctx.height : this.fallbackToPx(size);
    this.ctx.clearRect(0, 0, wPx, hPx);
    const p: Path2D = new Path2D(this.isTop ? QUICK_JUMP_TOP_PATH : QUICK_JUMP_BOTTOM_PATH, LengthMetricsUnit.PX);
    this.ctx.save();
    this.ctx.scale(wPx / 24, hPx / 24);
    this.ctx.strokeStyle = this.colorHex;
    this.ctx.lineWidth = 2.0;
    this.ctx.lineCap = 'round';
    this.ctx.lineJoin = 'round';
    this.ctx.stroke(p);
    this.ctx.restore();
  }

  build() {
    Canvas(this.ctx)
      .width(this.sizeVp)
      .height(this.sizeVp)
      .hitTestBehavior(HitTestMode.None)
      .onReady(() => {
        this.canvasReady = true;
        this.redraw();
      })
  }
}

/**
 * 1:1 复刻 Android `ReaderQuickNav.kt` (`fe86726`) 一体化三段式首末楼与楼层导航胶囊 (`[ ⤒ | 当前 / 总楼 | ⤓ ]`)：
 * - 左翼一键回首楼顶部，右翼一键达末楼底部，中段轻点打开精确跳楼面板、按住上下拖拽单手快刷楼层；
 * - 浮动态采用 `48vp` 高度与右侧 `48vp` 圆形回复按钮平齐。
 */
@Component
export struct TopicFloorCounterCapsule {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop capsuleEnabled: boolean = true;
  @Prop fetchingJumpWindow: boolean = false;
  @Prop currentFloor: number = 1;
  @Prop totalFloorCount: number = 1;

  onOpenNavigator: () => void = () => {};
  onQuickJumpFloor: (targetFloor: number) => void = () => {};
  onJumpToTop: () => void = () => {};
  onJumpToBottom: () => void = () => {};

  @State private scrubPreviewFloor: number = 0;
  private dragStartFloor: number = 1;

  private safeCurrent(): number {
    return Math.max(1, this.currentFloor);
  }

  private safeTotal(): number {
    return Math.max(1, this.totalFloorCount);
  }

  private showQuickWings(): boolean {
    return this.safeTotal() > 1 && this.scrubPreviewFloor <= 0;
  }

  private canJumpTop(): boolean {
    return this.capsuleEnabled && !this.fetchingJumpWindow && this.safeCurrent() > 1;
  }

  private canJumpBottom(): boolean {
    return this.capsuleEnabled && !this.fetchingJumpWindow && this.safeCurrent() < this.safeTotal();
  }

  private centerLabel(): string {
    if (this.scrubPreviewFloor > 0) {
      return '跳至 #' + this.scrubPreviewFloor.toString() + ' / ' + this.safeTotal().toString() + ' 楼';
    }
    if (this.fetchingJumpWindow) {
      return '跳转中…';
    }
    return this.safeCurrent().toString() + ' / ' + this.safeTotal().toString() + ' 楼';
  }

  build() {
    Row({ space: 0 }) {
      if (this.showQuickWings()) {
        Stack({ alignContent: Alignment.Center }) {
          QuickJumpWingIcon({
            isTop: true,
            sizeVp: 16,
            colorHex: this.canJumpTop()
              ? this.palette.inkPrimary
              : withHexAlpha(this.palette.inkTertiary, '5C')
          })
        }
        .width(36)
        .height('100%')
        .onClick(() => {
          if (this.canJumpTop()) {
            this.onJumpToTop();
          }
        })

        Column()
          .width(0.5)
          .height(18)
          .backgroundColor(withHexAlpha(this.palette.hairline, this.palette.isDark ? 'B8' : 'D9'))
      }

      Row({ space: 3 }) {
        Text(this.centerLabel())
          .fontSize(12.6)
          .fontWeight(FontWeight.Medium)
          .fontColor(
            this.scrubPreviewFloor > 0
              ? this.palette.brandGold
              : (!this.capsuleEnabled ? this.palette.inkTertiary : this.palette.inkPrimary)
          )
          .maxLines(1)

        if (!this.showQuickWings() && this.scrubPreviewFloor <= 0) {
          LinDoIcon({
            name: 'ChevronUp',
            sizeVp: 14,
            color: this.capsuleEnabled ? this.palette.inkSecondary : this.palette.inkTertiary
          })
        }
      }
      .height('100%')
      .id('reader_floor_jump_button')
      .accessibilityText(this.centerLabel())
      .padding({
        left: this.scrubPreviewFloor > 0 ? 12 : (this.showQuickWings() ? 9 : 12),
        right: this.scrubPreviewFloor > 0 ? 12 : (this.showQuickWings() ? 9 : 12)
      })
      .alignItems(VerticalAlign.Center)
      .gesture(
        PanGesture({ direction: PanDirection.Vertical, distance: 4 })
          .onActionStart(() => {
            if (this.capsuleEnabled && !this.fetchingJumpWindow && this.safeTotal() > 1) {
              const base: number = Math.max(1, Math.min(this.safeTotal(), this.safeCurrent()));
              this.dragStartFloor = base;
              this.scrubPreviewFloor = base;
            }
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.scrubPreviewFloor > 0) {
              const total: number = this.safeTotal();
              const span: number = Math.max(1, total - 1);
              const delta: number = Math.round((event.offsetY / 210) * span);
              this.scrubPreviewFloor = Math.max(1, Math.min(total, this.dragStartFloor + delta));
            }
          })
          .onActionEnd(() => {
            if (this.scrubPreviewFloor > 0) {
              const target: number = this.scrubPreviewFloor;
              this.scrubPreviewFloor = 0;
              this.onQuickJumpFloor(target);
            }
          })
          .onActionCancel(() => {
            this.scrubPreviewFloor = 0;
          })
      )
      .onClick(() => {
        if (this.capsuleEnabled) {
          this.onOpenNavigator();
        }
      })

      if (this.showQuickWings()) {
        Column()
          .width(0.5)
          .height(18)
          .backgroundColor(withHexAlpha(this.palette.hairline, this.palette.isDark ? 'B8' : 'D9'))

        Stack({ alignContent: Alignment.Center }) {
          QuickJumpWingIcon({
            isTop: false,
            sizeVp: 16,
            colorHex: this.canJumpBottom()
              ? this.palette.inkPrimary
              : withHexAlpha(this.palette.inkTertiary, '5C')
          })
        }
        .width(36)
        .height('100%')
        .onClick(() => {
          if (this.canJumpBottom()) {
            this.onJumpToBottom();
          }
        })
      }
    }
    .height(44)
    .borderRadius(22)
    .clip(true)
    .backgroundColor(this.palette.isLightweight ? this.palette.elevatedCardSurface : (this.palette.isDark ? '#8C14171F' : '#94FFFFFF'))
    .backgroundBlurStyle(this.palette.isLightweight ? BlurStyle.NONE : BlurStyle.Thin, { colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
    .border({
      width: this.scrubPreviewFloor > 0 ? 1.0 : 0.65,
      color: this.scrubPreviewFloor > 0
        ? withHexAlpha(this.palette.brandGold, 'BF')
        : (this.palette.isDark ? '#38FFFFFF' : '#260F172A')
    })
    .shadow({ radius: this.palette.isLightweight ? 0 : 12, color: this.palette.isDark ? '#42000000' : '#140F172A', offsetX: 0, offsetY: 3 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 1:1 复刻 Android `TopicFloorNavigator.kt`：
 * - 单楼话题仅展示 `1 / 1 楼` 与关闭按钮；
 * - 多楼话题支持滑块进度 (`SLIDER`) 与精确输入 (`EXACT_INPUT`) 双模式切换、首楼/末楼/跳转/前往。
 */
@Component
export struct TopicFloorNavigator {
  @Prop currentFloor: number = 1;
  @Prop highestFloor: number = 1;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onJumpToFloor: (targetFloor: number) => void = () => {};
  onJumpExact: (targetFloor: number, exact: boolean) => void = () => {};
  onDismiss: () => void = () => {};

  @State private exactMode: boolean = false;
  @State private sliderTarget: number = 1;
  @State private inputText: string = '';
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;

  private dismissKeyboard(): void {
    inputMethod.getController().stopInputSession().catch(() => {});
  }

  aboutToAppear(): void {
    const safeMax: number = this.clampedMax();
    const cur: number = Math.max(1, Math.min(safeMax, this.currentFloor));
    this.sliderTarget = cur;
    this.inputText = cur.toString();
  }

  private clampedMax(): number {
    return Math.max(1, this.highestFloor);
  }

  private parsedExactTarget(): number {
    const trimmed: string = this.inputText.trim();
    if (trimmed.length === 0) {
      return 0;
    }
    const n: number = Math.floor(Number(trimmed));
    if (!Number.isFinite(n) || n < 1) {
      return 0;
    }
    return Math.min(this.clampedMax(), n);
  }

  private sliderTargetClamped(): number {
    return Math.max(1, Math.min(this.clampedMax(), Math.round(this.sliderTarget)));
  }

  private toggleMode(): void {
    const current: number = this.exactMode
      ? (this.parsedExactTarget() > 0 ? this.parsedExactTarget() : this.sliderTargetClamped())
      : this.sliderTargetClamped();
    this.exactMode = !this.exactMode;
    this.sliderTarget = current;
    this.inputText = current.toString();
  }

  private commitJump(targetFloor: number, exact: boolean): void {
    this.dismissKeyboard();
    const clamped: number = Math.max(1, Math.min(this.clampedMax(), targetFloor));
    this.onJumpExact(clamped, exact);
    this.onJumpToFloor(clamped);
    this.onDismiss();
  }

  private scrimTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  private sheetTransition(): TransitionEffect {
    return this.enableAnimations
      ? TransitionEffect.move(TransitionEdge.BOTTOM)
        .combine(TransitionEffect.OPACITY)
        .animation({ duration: 220, curve: Curve.EaseOut })
      : TransitionEffect.IDENTITY.animation({ duration: 0 });
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          this.onDismiss();
        })

      Column({ space: 6 }) {
        if (this.clampedMax() > 1) {
          Row({ space: 2 }) {
            Row({ space: 5 }) {
              Text(this.sliderTargetClamped().toString() + ' / ' + this.clampedMax().toString() + ' 楼')
                .fontSize(15.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
              LinDoIcon({
                name: this.exactMode ? 'Sliders' : 'Edit',
                sizeVp: 13.5,
                color: this.palette.inkSecondary
              })
            }
            .padding({ left: 2, right: 6, top: 4, bottom: 4 })
            .borderRadius(6)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.toggleMode();
            })

            Blank()

            Text('首楼')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .onClick(() => {
                this.commitJump(1, false);
              })

            Text('末楼')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .onClick(() => {
                this.commitJump(this.clampedMax(), false);
              })

            if (!this.exactMode) {
              Text('跳转')
                .fontSize(13.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.activeChipText)
                .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                .onClick(() => {
                  this.commitJump(this.sliderTargetClamped(), false);
                })
            }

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

          if (this.exactMode) {
            Row({ space: 10 }) {
              TextInput({ placeholder: '输入楼层号 (1-' + this.clampedMax().toString() + ')', text: this.inputText })
                .type(InputType.Number)
                .enterKeyType(EnterKeyType.Go)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.palette.inkSecondary)
                .caretColor(this.palette.brandGold)
                .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'B3'))
                .border({ width: 0.5, color: this.palette.hairline })
                .borderRadius(10)
                .height(42)
                .layoutWeight(1)
                .padding({ left: 12, right: 12 })
                .onChange((v: string) => {
                  const digitsOnly: string = v.replace(/[^0-9]/g, '').slice(0, 10);
                  this.inputText = digitsOnly;
                })
                .onSubmit(() => {
                  const target: number = this.parsedExactTarget();
                  if (target > 0) {
                    this.commitJump(target, true);
                  }
                })

              Text('前往')
                .fontSize(14)
                .fontWeight(600)
                .fontColor(this.parsedExactTarget() > 0 ? this.palette.activeChipText : this.palette.inkTertiary)
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .onClick(() => {
                  const target: number = this.parsedExactTarget();
                  if (target > 0) {
                    this.commitJump(target, true);
                  }
                })
            }
            .width('100%')
            .padding({ top: 4, bottom: 4 })
            .alignItems(VerticalAlign.Center)
          } else {
            Slider({
              value: this.sliderTargetClamped(),
              min: 1,
              max: this.clampedMax(),
              step: 1
            })
              .trackThickness(4)
              .blockColor(this.palette.brandGold)
              .selectedColor(this.palette.brandGold)
              .trackColor(withHexAlpha(this.palette.inkTertiary, '59'))
              .width('100%')
              .attributeModifier(new ControlMaterial(this.palette.isLightweight))
              .onChange((val: number) => {
                this.sliderTarget = Math.max(1, Math.min(this.clampedMax(), Math.round(val)));
              })
          }
        } else {
          Row() {
            Text('1 / 1 楼')
              .fontSize(13.5)
              .fontColor(this.palette.inkSecondary)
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
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 560, maxHeight: '88%' })
      .id('reader_floor_navigator')
      .padding({ left: 16, right: 16, top: 14, bottom: this.keyboardHeightVp > 0 ? 14 : (16 + this.bottomAvoidVp) })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.cardSurface)
      .border({ width: { top: 0.6 }, color: this.palette.hairline })
      .transition(this.sheetTransition())
    }
    .width('100%')
    .height('100%')
    .transition(this.scrimTransition())
  }
}
