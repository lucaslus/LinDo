import { inputMethod } from '@kit.IMEKit';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { APP_STORAGE_KEYBOARD_HEIGHT_VP } from '../state/AppState';
import { LinDoIcon } from './components/LinDoIcons';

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
