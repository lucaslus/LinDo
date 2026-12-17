/**
 * 1:1 对齐 Android `TopicExportSheet.kt` (`LD-025`)：
 * 零限流（Zero-429）本地话题导出弹窗：
 * - 支持导出为 `Markdown (.md)` 或独立打印网页 `HTML (.html)`（内置 `@page` 打印 CSS，浏览器可直接打印/另存 PDF）；
 * - 采用 `@kit.CoreFileKit` `picker.DocumentViewPicker.save` 系统保存器，无需在 `module.json5` 申请额外受限权限；
 * - 支持 `仅主帖 (#1)`（若当前跳楼窗口未包含 `#1`，仅按需单次静默补拉 `#1`）、`当前已加载的楼主楼层`、`当前已加载的全部楼层`，以及一键 `复制 Markdown`。
 */
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { pasteboard, print } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import {
  TOPIC_EXPORT_FORMATS,
  TOPIC_EXPORT_SCOPES,
  TopicExportEngine,
  TopicExportFormatKey,
  TopicExportFormatSpec,
  TopicExportScopeKey,
  TopicExportScopeSpec
} from '../core/export/TopicExportEngine';
import { PostItem, TopicDetail } from '../core/model/LinuxDoModels';
import { DiscourseClient } from '../core/network/DiscourseClient';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import { LinDoIcon } from './components/LinDoIcons';

@Component
export struct TopicExportSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop @Watch('onDetailChanged') detail: TopicDetail = new TopicDetail();
  @Prop opUsernameFallback: string = '';

  onDismiss: () => void = () => {};
  onExportFeedback: (message: string) => void = () => {};

  @State private selectedScope: TopicExportScopeKey = 'all_loaded_posts';
  @State private selectedFormat: TopicExportFormatKey = 'markdown';
  @State private fetchedFirstPost: PostItem | null = null;
  @State private fetchedForTopicId: number = 0;
  @State private busy: boolean = false;
  @State private statusText: string = '';

  @State private printMarkup: string = '';
  private printController: webview.WebviewController = new webview.WebviewController();
  private printStage: number = 0;
  private printEpoch: number = 0;
  private printTimer: number = -1;

  aboutToDisappear(): void {
    this.clearPrint();
  }

  private clearPrint(): void {
    this.printEpoch += 1;
    this.printStage = 0;
    this.printMarkup = '';
    this.busy = false;
    if (this.printTimer >= 0) {
      clearTimeout(this.printTimer);
      this.printTimer = -1;
    }
  }

  private async preparePrint(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (!canIUse('SystemCapability.Print.PrintFramework')) {
      this.statusText = '此设备不支持系统打印，请保存 HTML 后打开';
      return;
    }
    this.busy = true;
    this.statusText = '正在准备打印…';
    const epoch = ++this.printEpoch;
    try {
      const posts = await this.resolvePostsForCurrentScope();
      if (epoch !== this.printEpoch) {
        return;
      }
      if (posts.length === 0) {
        this.clearPrint();
        this.statusText = '当前范围暂无可打印的楼层';
        return;
      }
      const html = TopicExportEngine.buildStandalonePrintHtml(this.detail, this.selectedScope, posts);
      // 仅向本地渲染器提供已转义的文档，禁止脚本、远程子资源和文件读取。
      this.printMarkup = html.replace('<head>', '<head><meta http-equiv="Content-Security-Policy" ' +
        'content="default-src \'none\'; style-src \'unsafe-inline\'; img-src data:">');
      this.printTimer = setTimeout(() => {
        if (epoch === this.printEpoch) {
          this.clearPrint();
          this.statusText = '准备超时，请尝试保存 HTML';
        }
      }, 15000);
    } catch (_) {
      if (epoch === this.printEpoch) {
        this.clearPrint();
        this.statusText = '暂时无法打印，请尝试保存 HTML';
      }
    }
  }

  private async printPageReady(): Promise<void> {
    if (!this.printMarkup || this.printStage >= 2) {
      return;
    }
    const epoch = this.printEpoch;
    try {
      if (this.printStage === 0) {
        this.printStage = 1;
        this.printController.loadData(this.printMarkup, 'text/html', 'UTF-8', 'https://export.invalid/', 'about:blank');
        return;
      }
      this.printStage = 2;
      const name = 'Lindo-' + this.detail.id.toString() + '.pdf';
      const adapter = this.printController.createWebPrintDocumentAdapter(name);
      const attrs: print.PrintAttributes = {};
      const task = await print.print(name, adapter, attrs, this.getUIContext().getHostContext() as common.UIAbilityContext);
      if (epoch !== this.printEpoch) {
        return;
      }
      clearTimeout(this.printTimer);
      this.printTimer = -1;
      this.statusText = '请在系统打印界面选择打印机或保存为 PDF';
      this.busy = false;
      task.on('cancel', () => this.finishPrint(epoch, '已取消打印'));
      task.on('fail', () => this.finishPrint(epoch, '打印失败，可改为保存 HTML'));
      task.on('succeed', () => this.finishPrint(epoch, '打印完成'));
    } catch (_) {
      this.finishPrint(epoch, '系统打印不可用，请尝试保存 HTML');
    }
  }

  private finishPrint(epoch: number, message: string): void {
    if (epoch === this.printEpoch) {
      this.clearPrint();
      this.statusText = message;
    }
  }

  private onDetailChanged(): void {
    if (this.detail.id !== this.fetchedForTopicId) {
      this.clearPrint();
      this.fetchedFirstPost = null;
      this.fetchedForTopicId = this.detail.id;
      this.statusText = '';
    }
  }

  private currentSelectedPosts(): PostItem[] {
    const firstFallback: PostItem | null = this.fetchedForTopicId === this.detail.id ? this.fetchedFirstPost : null;
    return TopicExportEngine.selectPostsForExport(
      this.detail,
      this.selectedScope,
      firstFallback,
      this.opUsernameFallback
    );
  }

  private currentRangePreview(): string {
    const posts: PostItem[] = this.currentSelectedPosts();
    return TopicExportEngine.buildExportRangeHeader(this.detail, this.selectedScope, posts);
  }

  private hasFirstPostInLoaded(): boolean {
    for (let i = 0; i < this.detail.posts.length; i++) {
      if (this.detail.posts[i].postNumber === 1) {
        return true;
      }
    }
    return false;
  }

  private async resolvePostsForCurrentScope(): Promise<PostItem[]> {
    if (
      this.selectedScope === 'first_post_only' &&
      !this.hasFirstPostInLoaded() &&
      (this.fetchedFirstPost === null || this.fetchedForTopicId !== this.detail.id)
    ) {
      const post1: PostItem | null = await DiscourseClient.fetchSinglePostByNumber(
        this.detail.id,
        1,
        this.detail.streamIds
      );
      this.fetchedFirstPost = post1;
      this.fetchedForTopicId = this.detail.id;
    }
    return this.currentSelectedPosts();
  }

  private async copyTextToClipboard(content: string): Promise<boolean> {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content);
      await pasteboard.getSystemPasteboard().setData(data);
      return true;
    } catch (_err) {
      return false;
    }
  }

  private async saveDocumentViaSystemPicker(fileName: string, content: string): Promise<string> {
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [fileName];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (uris.length === 0) {
        return 'cancelled';
      }
      const destFile: fileIo.File = fileIo.openSync(
        uris[0],
        fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      try {
        fileIo.writeSync(destFile.fd, content);
      } finally {
        fileIo.closeSync(destFile);
      }
      return 'saved';
    } catch (_err) {
      return 'failed';
    }
  }

  private async handleCopyMarkdown(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusText = '';
    try {
      const postsToExport: PostItem[] = await this.resolvePostsForCurrentScope();
      if (postsToExport.length === 0) {
        this.statusText = '当前所选范围暂无可导出的楼层';
        return;
      }
      const md: string = TopicExportEngine.buildTopicMarkdown(this.detail, this.selectedScope, postsToExport);
      const ok: boolean = await this.copyTextToClipboard(md);
      if (ok) {
        this.onExportFeedback('已复制 Markdown 到剪贴板');
        this.onDismiss();
      } else {
        this.statusText = '复制到剪贴板失败';
      }
    } finally {
      this.busy = false;
    }
  }

  private async handleConfirmExport(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusText = '';
    try {
      const postsToExport: PostItem[] = await this.resolvePostsForCurrentScope();
      if (postsToExport.length === 0) {
        this.statusText = '当前所选范围暂无可导出的楼层';
        return;
      }
      if (this.selectedFormat === 'markdown') {
        const fileName: string = TopicExportEngine.buildSafeExportFilename(this.detail.title, this.detail.id, 'md');
        const md: string = TopicExportEngine.buildTopicMarkdown(this.detail, this.selectedScope, postsToExport);
        const res: string = await this.saveDocumentViaSystemPicker(fileName, md);
        if (res === 'saved') {
          this.onExportFeedback('已导出 ' + fileName);
          this.onDismiss();
        } else if (res === 'cancelled') {
          this.statusText = '已取消保存';
        } else {
          const copied: boolean = await this.copyTextToClipboard(md);
          if (copied) {
            this.onExportFeedback('已生成并复制 Markdown (' + fileName + ')');
            this.onDismiss();
          } else {
            this.statusText = '保存文件失败，请重试';
          }
        }
      } else {
        const fileName: string = TopicExportEngine.buildSafeExportFilename(this.detail.title, this.detail.id, 'html');
        const html: string = TopicExportEngine.buildStandalonePrintHtml(this.detail, this.selectedScope, postsToExport);
        const res: string = await this.saveDocumentViaSystemPicker(fileName, html);
        if (res === 'saved') {
          this.onExportFeedback('已导出打印网页 ' + fileName + '（浏览器打开可直接打印/另存 PDF）');
          this.onDismiss();
        } else if (res === 'cancelled') {
          this.statusText = '已取消保存';
        } else {
          this.statusText = '保存打印网页失败，请重试';
        }
      }
    } finally {
      this.busy = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.printMarkup.length > 0) {
        Web({ src: 'about:blank', controller: this.printController })
          .width('100%').height('100%').opacity(0).hitTestBehavior(HitTestMode.None)
          .javaScriptAccess(false).blockNetwork(true).fileAccess(false).domStorageAccess(false)
          .onPageEnd(() => this.printPageReady())
      }
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          if (!this.busy) {
            this.onDismiss();
          }
        })

      Column({ space: 12 }) {
        // Header
        Row({ space: 8 }) {
          LinDoIcon({ name: 'Download', sizeVp: 18, color: this.palette.brandGold })
          Text('导出话题（零限流本地生成）')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
            .maxLines(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .onClick(() => {
            if (!this.busy) {
              this.onDismiss();
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.detail.title)
          .fontSize(13)
          .fontColor(this.palette.inkSecondary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        // Format selector
        Text('导出格式')
          .fontSize(12.2)
          .fontWeight(600)
          .fontColor(this.palette.inkSecondary)
          .width('100%')

        Row({ space: 8 }) {
          ForEach(TOPIC_EXPORT_FORMATS, (fmt: TopicExportFormatSpec) => {
            Row() {
              Text(fmt.label)
                .fontSize(12.2)
                .fontWeight(this.selectedFormat === fmt.key ? 600 : FontWeight.Medium)
                .fontColor(this.selectedFormat === fmt.key ? this.palette.activeChipText : this.palette.inkPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ left: 10, right: 10, top: 9, bottom: 9 })
            .borderRadius(10)
            .backgroundColor(this.selectedFormat === fmt.key ? this.palette.activeChipBg : this.palette.subtleSurface)
            .border({
              width: this.selectedFormat === fmt.key ? 1 : 0.6,
              color: this.selectedFormat === fmt.key ? withHexAlpha(this.palette.brandGold, 'A6') : this.palette.hairline
            })
            .onClick(() => {
              if (!this.busy) {
                this.selectedFormat = fmt.key;
                this.statusText = '';
              }
            })
          }, (fmt: TopicExportFormatSpec) => fmt.key)
        }
        .width('100%')

        // Scope selector
        Text('导出楼层范围')
          .fontSize(12.2)
          .fontWeight(600)
          .fontColor(this.palette.inkSecondary)
          .width('100%')

        Column({ space: 7 }) {
          ForEach(TOPIC_EXPORT_SCOPES, (scopeOpt: TopicExportScopeSpec) => {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text(scopeOpt.label)
                  .fontSize(13)
                  .fontWeight(this.selectedScope === scopeOpt.key ? 600 : FontWeight.Medium)
                  .fontColor(this.selectedScope === scopeOpt.key ? this.palette.activeChipText : this.palette.inkPrimary)
                Text(scopeOpt.subtitle)
                  .fontSize(11.2)
                  .fontColor(this.palette.inkTertiary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.selectedScope === scopeOpt.key) {
                LinDoIcon({ name: 'Check', sizeVp: 15, color: this.palette.brandGold })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(10)
            .backgroundColor(this.selectedScope === scopeOpt.key ? this.palette.activeChipBg : this.palette.subtleSurface)
            .border({
              width: this.selectedScope === scopeOpt.key ? 1 : 0.6,
              color: this.selectedScope === scopeOpt.key ? withHexAlpha(this.palette.brandGold, 'A6') : this.palette.hairline
            })
            .onClick(() => {
              if (!this.busy) {
                this.selectedScope = scopeOpt.key;
                this.statusText = '';
              }
            })
          }, (scopeOpt: TopicExportScopeSpec) => scopeOpt.key)
        }
        .width('100%')

        // Range preview summary
        Row() {
          Text(this.currentRangePreview())
            .fontSize(11.8)
            .lineHeight(16.5)
            .fontColor(this.palette.inkSecondary)
        }
        .width('100%')
        .padding({ left: 11, right: 11, top: 8, bottom: 8 })
        .borderRadius(10)
        .backgroundColor(withHexAlpha(this.palette.subtleSurface, 'B8'))
        .border({ width: 0.5, color: this.palette.hairline })

        if (this.statusText.length > 0) {
          Text(this.statusText)
            .fontSize(12)
            .fontColor(this.palette.brandGold)
            .width('100%')
        }

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        // Footer buttons
        Row({ space: 6 }) {
          Row().layoutWeight(1)

          if (this.selectedFormat === 'markdown') {
            Text('复制 Markdown')
              .fontSize(12.8)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(999)
              .onClick(() => {
                this.handleCopyMarkdown();
              })
          } else {
            Text('打印 / PDF')
              .fontSize(13).fontColor(this.palette.activeChipText)
              .padding({ left: 8, right: 8, top: 10, bottom: 10 })
              .enabled(!this.busy && !this.printMarkup)
              .onClick(() => this.preparePrint())
          }

          Text('取消')
            .fontSize(12.8)
            .fontColor(this.palette.inkTertiary)
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(999)
            .onClick(() => {
              if (!this.busy) {
                this.onDismiss();
              }
            })

          Row() {
            Text(
              this.busy
                ? '处理中…'
                : (this.selectedFormat === 'markdown' ? '保存 .md' : '保存 HTML')
            )
              .fontSize(12.8)
              .fontWeight(600)
              .fontColor(this.palette.publishBtnContent)
              .maxLines(1)
          }
          .height(36)
          .padding({ left: 16, right: 16 })
          .borderRadius(18)
          .backgroundColor(this.palette.publishBtnBg)
          .alignItems(VerticalAlign.Center)
          .justifyContent(FlexAlign.Center)
          .opacity(this.busy ? 0.65 : 1.0)
          .onClick(() => {
            this.handleConfirmExport();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('90%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 16, bottom: 16 })
      .borderRadius(16)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.7, color: this.palette.hairline })
      .shadow({
        radius: 28,
        color: this.palette.isDark ? '#66000000' : '#260F172A',
        offsetX: 0,
        offsetY: 8
      })
    }
    .width('100%')
    .height('100%')
  }
}
