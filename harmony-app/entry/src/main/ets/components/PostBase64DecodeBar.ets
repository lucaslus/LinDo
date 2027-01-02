// @contract
// Owned state:    local expand/collapse & copied feedback state per detected Base64 block
// Inputs/Events:  PostBase64DecodeBar
// Forbidden:      network I/O, any/unknown types
// Log tag:        [harmony.ui.base64_decode]
// Targeted test:  bash scripts/run_harmony_tests.sh --local

import { pasteboard } from '@kit.BasicServicesKit';
import { Base64CipherDetector, DetectedBase64Snippet } from '../core/site/Base64CipherDetector';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './LinDoIcon';

@Component
export struct PostBase64DecodeBar {
  @Prop @Watch('onSourceTextChanged') sourceText: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  onOpenLink: (url: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State private expanded: boolean = false;
  @State private copiedIndex: number = -1;
  @State private items: DetectedBase64Snippet[] = [];
  private copyTimerId: number = -1;

  aboutToAppear(): void {
    this.recomputeSnippets();
  }

  aboutToDisappear(): void {
    if (this.copyTimerId >= 0) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
  }

  private onSourceTextChanged(): void {
    this.expanded = false;
    this.copiedIndex = -1;
    this.recomputeSnippets();
  }

  private recomputeSnippets(): void {
    this.items = Base64CipherDetector.detectFromPlainText(this.sourceText);
  }

  private copyDecodedText(text: string, idx: number): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.copiedIndex = idx;
        this.onToast('已复制解码内容');
        if (this.copyTimerId >= 0) {
          clearTimeout(this.copyTimerId);
        }
        this.copyTimerId = setTimeout(() => {
          this.copiedIndex = -1;
          this.copyTimerId = -1;
        }, 1800);
      }).catch(() => {});
    } catch (_err) {
      // ignore pasteboard restrictions in headless test
    }
  }

  private pillLabel(): string {
    const suffix: string = this.items.length > 1 ? (' (' + this.items.length.toString() + ')') : '';
    return '识别到 Base64' + suffix + ' · 一键解码';
  }

  build() {
    if (this.items.length > 0) {
      Column() {
        if (!this.expanded) {
          Row({ space: 5 }) {
            LinDoIcon({ name: 'Code', sizeVp: 12.5, color: this.palette.brandGold })
            Text(this.pillLabel())
              .fontSize(11.8)
              .lineHeight(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .maxLines(1)
          }
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(999)
          .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'C7'))
          .border({ width: 0.5, color: this.palette.hairline })
          .onClick(() => {
            this.expanded = true;
          })
        } else {
          Column({ space: 6 }) {
            Row({ space: 5 }) {
              LinDoIcon({ name: 'Code', sizeVp: 12.5, color: this.palette.brandGold })
              Text('Base64 解码结果')
                .fontSize(11.8)
                .fontWeight(600)
                .fontColor(this.palette.inkSecondary)
                .layoutWeight(1)
              Text('收起')
                .fontSize(11.5)
                .fontColor(this.palette.inkTertiary)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(4)
                .onClick(() => {
                  this.expanded = false;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            ForEach(this.items, (item: DetectedBase64Snippet, idx: number) => {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(item.encoded)
                    .fontSize(10.8)
                    .lineHeight(14)
                    .fontFamily('monospace')
                    .fontColor(this.palette.inkTertiary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(item.decoded)
                    .fontSize(13)
                    .lineHeight(18)
                    .fontColor(item.isUrl ? this.palette.activeChipText : this.palette.inkPrimary)
                    .width('100%')
                    .onClick(() => {
                      if (item.isUrl) {
                        this.onOpenLink(item.decoded);
                      }
                    })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Row({ space: 4 }) {
                  LinDoIcon({
                    name: 'Copy',
                    sizeVp: 12,
                    color: this.copiedIndex === idx ? this.palette.brandGold : this.palette.inkSecondary
                  })
                  Text(this.copiedIndex === idx ? '已复制' : '复制')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.copiedIndex === idx ? this.palette.brandGold : this.palette.inkSecondary)
                    .maxLines(1)
                }
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .borderRadius(6)
                .backgroundColor(this.palette.subtleSurface)
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.copyDecodedText(item.decoded, idx);
                })
              }
              .width('100%')
              .padding({ left: 9, right: 9, top: 7, bottom: 7 })
              .borderRadius(8)
              .backgroundColor(this.palette.cardSurface)
              .border({ width: 0.5, color: this.palette.hairline })
              .alignItems(VerticalAlign.Center)
            }, (item: DetectedBase64Snippet, idx: number) => 'b64_' + idx.toString() + '_' + item.encoded)
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .borderRadius(10)
          .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'B8'))
          .border({ width: 0.5, color: this.palette.hairline })
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .margin({ top: 4 })
      .alignItems(HorizontalAlign.Start)
    }
  }
}
