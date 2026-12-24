import { ControlMaterial } from '../core/theme/ImmersiveGlass';
import { LinuxDoEmojiCatalog } from '../core/site/LinuxDoEmojiCatalog';
import { FeatureLinks, NATIVE_FEATURES, NativeFeature } from '../core/links/FeatureLinks';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import {
  ChatRuntimeStore,
  expandChatDateTags,
  expandChatTemplate,
  ForumChatTemplate
} from '../core/network/DirectChatUnread';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette } from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  chatBottomInsetVp,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

export type ChatToolMode = 'none' | 'menu' | 'date' | 'feature' | 'template';

export class ChatDisplaySpan {
  text: string;
  bold: boolean;
  italic: boolean;
  strikethrough: boolean;
  code: boolean;
  linkUrl: string;
  emojiUrl: string = '';

  constructor(
    text: string,
    bold: boolean = false,
    italic: boolean = false,
    strikethrough: boolean = false,
    code: boolean = false,
    linkUrl: string = ''
  ) {
    this.text = text;
    this.bold = bold;
    this.italic = italic;
    this.strikethrough = strikethrough;
    this.code = code;
    this.linkUrl = linkUrl;
  }
}

const CHAT_INLINE_TOKEN_RE: RegExp =
  /\*\*([^*\n]+)\*\*|~~([^~\n]+)~~|`([^`\n]+)`|\*([^*\n]+)\*|\[([^\]\n]+)\]\(((?:https?:\/\/|#lindo-go-|lindo:\/\/go\/)[^\s()]+)\)|(lindo:\/\/go\/[a-z]+)|(https?:\/\/[^\s<>()]+)/g;

/**
 * 解析聊天消息内联富文本（`[date=...]`、加粗、斜体、删除线、行内代码、Markdown 链接与 `lindo://go/` 功能链接，
 * 1:1 对齐 Android `ChatComposerTools.kt` `chatDisplay` + `ChatRichText`；绝不从正文解析图片 URL）。
 */
function parseChatMarkup(raw: string): ChatDisplaySpan[] {
  const expanded: string = expandChatDateTags(raw);
  if (expanded.length === 0) {
    return [];
  }
  const spans: ChatDisplaySpan[] = [];
  CHAT_INLINE_TOKEN_RE.lastIndex = 0;
  let cursor: number = 0;
  let match: RegExpExecArray | null = CHAT_INLINE_TOKEN_RE.exec(expanded);
  while (match !== null) {
    const startIdx: number = match.index;
    const token: string = match[0] ?? '';
    if (startIdx > cursor) {
      spans.push(new ChatDisplaySpan(expanded.slice(cursor, startIdx)));
    }
    const boldBody: string = match[1] ?? '';
    const strikeBody: string = match[2] ?? '';
    const codeBody: string = match[3] ?? '';
    const italicBody: string = match[4] ?? '';
    const mdLabel: string = match[5] ?? '';
    const mdHref: string = match[6] ?? '';
    const bareFeature: string = match[7] ?? '';
    const bareHttp: string = match[8] ?? '';

    if (boldBody.length > 0) {
      spans.push(new ChatDisplaySpan(boldBody, true, false, false, false, ''));
    } else if (strikeBody.length > 0) {
      spans.push(new ChatDisplaySpan(strikeBody, false, false, true, false, ''));
    } else if (codeBody.length > 0) {
      spans.push(new ChatDisplaySpan(codeBody, false, false, false, true, ''));
    } else if (italicBody.length > 0) {
      spans.push(new ChatDisplaySpan(italicBody, false, true, false, false, ''));
    } else if (mdLabel.length > 0 && mdHref.length > 0) {
      const resolvedFeature: NativeFeature | null = FeatureLinks.resolveFeature(mdHref);
      const validHref: string = resolvedFeature !== null
        ? resolvedFeature.url
        : ((mdHref.startsWith('https://') || mdHref.startsWith('http://')) ? mdHref : '');
      if (validHref.length > 0) {
        spans.push(new ChatDisplaySpan(mdLabel, false, false, false, false, validHref));
      } else {
        spans.push(new ChatDisplaySpan(token));
      }
    } else if (bareFeature.length > 0) {
      const resolvedBare: NativeFeature | null = FeatureLinks.resolveFeature(bareFeature);
      if (resolvedBare !== null) {
        spans.push(new ChatDisplaySpan(resolvedBare.pathLabel, false, false, false, false, resolvedBare.url));
      } else {
        spans.push(new ChatDisplaySpan(token));
      }
    } else if (bareHttp.length > 0) {
      // Strip trailing punctuation from bare URLs
      let cleanUrl: string = bareHttp;
      let trailing: string = '';
      while (cleanUrl.length > 8 && /[.,;:!?，。；：！？、]$/.test(cleanUrl)) {
        trailing = cleanUrl.slice(cleanUrl.length - 1) + trailing;
        cleanUrl = cleanUrl.slice(0, cleanUrl.length - 1);
      }
      spans.push(new ChatDisplaySpan(cleanUrl, false, false, false, false, cleanUrl));
      if (trailing.length > 0) {
        spans.push(new ChatDisplaySpan(trailing));
      }
    } else {
      spans.push(new ChatDisplaySpan(token));
    }

    cursor = startIdx + token.length;
    match = CHAT_INLINE_TOKEN_RE.exec(expanded);
  }
  if (cursor < expanded.length) {
    spans.push(new ChatDisplaySpan(expanded.slice(cursor)));
  }
  return spans;
}

// Never rewrite the outgoing message, literal code or URL targets. Image URLs
// must come from the site's registered catalog, never from arbitrary chat input.
export function parseChatDisplaySpans(raw: string, rich: boolean = true): ChatDisplaySpan[] {
  const source: ChatDisplaySpan[] = rich ? parseChatMarkup(raw) : [new ChatDisplaySpan(raw)];
  const rendered: ChatDisplaySpan[] = [];
  const token: RegExp = /`[^`\n]*`|(?:https?:\/\/|lindo:\/\/)[^\s<>()]+|:([a-z0-9_+-]{1,64}(?::t[2-6])?):/ig;
  for (let i = 0; i < source.length; i++) {
    const span: ChatDisplaySpan = source[i];
    if (span.code || !span.text.includes(':')) {
      rendered.push(span);
      continue;
    }
    token.lastIndex = 0;
    let start: number = 0;
    let plain: string = '';
    let match: RegExpExecArray | null = token.exec(span.text);
    while (match !== null) {
      const code: string = match[1] ?? '';
      const unicode: string = code.length > 0 ? LinuxDoEmojiCatalog.shortcodeToUnicode(code) : '';
      const url: string = code.length > 0 && unicode.length === 0 ? LinuxDoEmojiCatalog.registeredImageUrl(code) : '';
      plain += span.text.slice(start, match.index);
      if (url.startsWith('https://') && span.linkUrl.length === 0) {
        if (plain.length > 0) {
          rendered.push(new ChatDisplaySpan(plain, span.bold, span.italic, span.strikethrough));
          plain = '';
        }
        const emoji: ChatDisplaySpan = new ChatDisplaySpan(match[0]);
        emoji.emojiUrl = url;
        rendered.push(emoji);
      } else {
        plain += unicode.length > 0 ? unicode : match[0];
      }
      start = match.index + match[0].length;
      match = token.exec(span.text);
    }
    plain += span.text.slice(start);
    if (plain.length > 0) {
      rendered.push(new ChatDisplaySpan(plain, span.bold, span.italic, span.strikethrough, false, span.linkUrl));
    }
  }
  return rendered;
}

/**
 * 在草稿末尾或选区位置插入聊天 Markdown 标记（1:1 对齐 Android `TextFieldValue.chatInsert`）。
 */
export function applyChatFormatInsert(
  currentDraft: string,
  prefix: string,
  suffix: string = '',
  placeholder: string = ''
): string {
  if (suffix.length === 0) {
    return currentDraft + prefix;
  }
  const inner: string = placeholder.length > 0 ? placeholder : '文字';
  return currentDraft + prefix + inner + suffix;
}

@Component
export struct ChatFormatBar {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop currentDraft: string = '';
  @Prop barEnabled: boolean = true;
  onApplyDraft: (nextDraft: string) => void = () => {};

  @Builder
  private formatIconBtn(iconName: string, onTap: () => void) {
    Stack({ alignContent: Alignment.Center }) {
      LinDoIcon({
        name: iconName,
        sizeVp: 18,
        color: this.barEnabled ? this.palette.inkSecondary : this.palette.inkTertiary
      })
    }
    .width(42)
    .height(40)
    .borderRadius(10)
    .enabled(this.barEnabled)
    .onClick(() => {
      if (this.barEnabled) {
        onTap();
      }
    })
  }

  build() {
    Scroll() {
      Row({ space: 2 }) {
        this.formatIconBtn('Bold', () => {
          this.onApplyDraft(applyChatFormatInsert(this.currentDraft, '**', '**', '加粗文字'));
        })
        this.formatIconBtn('Italic', () => {
          this.onApplyDraft(applyChatFormatInsert(this.currentDraft, '*', '*', '斜体文字'));
        })
        Stack({ alignContent: Alignment.Center }) {
          Text('S')
            .fontSize(15)
            .fontWeight(600)
            .fontColor(this.barEnabled ? this.palette.inkSecondary : this.palette.inkTertiary)
            .decoration({
              type: TextDecorationType.LineThrough,
              color: this.barEnabled ? this.palette.inkSecondary : this.palette.inkTertiary
            })
        }
        .width(42)
        .height(40)
        .borderRadius(10)
        .enabled(this.barEnabled)
        .onClick(() => {
          if (this.barEnabled) {
            this.onApplyDraft(applyChatFormatInsert(this.currentDraft, '~~', '~~', '删除文字'));
          }
        })
        this.formatIconBtn('Code', () => {
          this.onApplyDraft(applyChatFormatInsert(this.currentDraft, '`', '`', 'code'));
        })
        this.formatIconBtn('Link', () => {
          this.onApplyDraft(applyChatFormatInsert(this.currentDraft, '[', '](https://)', '链接文字'));
        })
        this.formatIconBtn('Quote', () => {
          const lead: string = (this.currentDraft.length === 0 || this.currentDraft.endsWith('\n')) ? '> ' : '\n> ';
          this.onApplyDraft(applyChatFormatInsert(this.currentDraft, lead, '\n', '引用内容'));
        })
        this.formatIconBtn('ListBullet', () => {
          const lead: string = (this.currentDraft.length === 0 || this.currentDraft.endsWith('\n')) ? '- ' : '\n- ';
          this.onApplyDraft(applyChatFormatInsert(this.currentDraft, lead, '\n', '列表项'));
        })
      }
      .padding({ left: 8, right: 8 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }
}

@Component
export struct ChatToolSheet {
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  @Prop mode: ChatToolMode = 'menu';
  @Prop channelId: number = 0;
  @Prop forumTopicId: number = -1;
  @Prop channelTitle: string = '';
  @Prop replyUsername: string = '';
  @Prop currentUsername: string = '';
  @Prop canPickAttachment: boolean = true;
  @Prop chatRich: boolean = true;
  @Prop chatBar: boolean = false;

  onChangeMode: (next: ChatToolMode) => void = () => {};
  onPickImage: () => void = () => {};
  onPickDocument: () => void = () => {};
  onInsertText: (snippet: string) => void = () => {};
  onToggleChatRich: (enabled: boolean) => void = () => {};
  onToggleChatBar: (enabled: boolean) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onDismiss: () => void = () => {};

  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  @State private dateInput: string = '';
  @State private timeInput: string = '';
  @State private timezoneInput: string = 'Asia/Shanghai';
  @State private featureQuery: string = '';
  @State private templateQuery: string = '';
  @State private templatesLoading: boolean = false;
  @State private templatesError: string = '';
  @State private templatesChallenge: boolean = false;
  @State private templates: ForumChatTemplate[] = [];

  aboutToAppear(): void {
    this.fillTodayDate(0, false);
    if (ChatRuntimeStore.chatTemplates !== null) {
      this.templates = ChatRuntimeStore.chatTemplates;
    }
    if (this.mode === 'template' && this.templates.length === 0) {
      this.loadTemplates();
    }
  }

  private fillTodayDate(offsetDays: number, includeNowTime: boolean): void {
    const d: Date = new Date(Date.now() + offsetDays * 86400 * 1000);
    const y: string = d.getFullYear().toString();
    const mNum: number = d.getMonth() + 1;
    const dayNum: number = d.getDate();
    const mm: string = mNum < 10 ? ('0' + mNum.toString()) : mNum.toString();
    const dd: string = dayNum < 10 ? ('0' + dayNum.toString()) : dayNum.toString();
    this.dateInput = y + '-' + mm + '-' + dd;
    if (includeNowTime) {
      const hh: string = d.getHours() < 10 ? ('0' + d.getHours().toString()) : d.getHours().toString();
      const mi: string = d.getMinutes() < 10 ? ('0' + d.getMinutes().toString()) : d.getMinutes().toString();
      this.timeInput = hh + ':' + mi;
    }
  }

  private buildDateTagMarkup(): string {
    const d: string = this.dateInput.trim();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(d)) {
      return '';
    }
    const t: string = this.timeInput.trim();
    const tz: string = this.timezoneInput.trim().length > 0 ? this.timezoneInput.trim() : 'Asia/Shanghai';
    let out: string = '[date=' + d;
    if (/^\d{2}:\d{2}$/.test(t)) {
      out += ' time=' + t + ':00';
    }
    if (/^[\w/+-]+$/.test(tz)) {
      out += ' timezone="' + tz + '"';
    }
    out += ']';
    return out;
  }

  private async loadTemplates(): Promise<void> {
    if (this.templatesLoading) {
      return;
    }
    if (ChatRuntimeStore.chatTemplates !== null) {
      this.templates = ChatRuntimeStore.chatTemplates;
      this.templatesError = '';
      this.templatesChallenge = false;
      return;
    }
    this.templatesLoading = true;
    this.templatesError = '';
    this.templatesChallenge = false;
    const res: ApiResult<ForumChatTemplate[]> = await DiscourseClient.fetchForumTemplates();
    this.templatesLoading = false;
    if (res.ok && res.data !== null) {
      ChatRuntimeStore.chatTemplates = res.data;
      this.templates = res.data;
    } else {
      this.templatesChallenge = res.challengeRequired;
      this.templatesError = res.errorMessage.length > 0 ? res.errorMessage : '无法加载社区模板';
    }
  }

  private sheetTitle(): string {
    if (this.mode === 'date') {
      return '插入日期/时间';
    }
    if (this.mode === 'feature') {
      return '插入功能链接';
    }
    if (this.mode === 'template') {
      return '插入模板';
    }
    return '聊天工具';
  }

  private filteredFeatures(): NativeFeature[] {
    const q: string = this.featureQuery.trim().toLowerCase();
    if (q.length === 0) {
      return NATIVE_FEATURES;
    }
    const out: NativeFeature[] = [];
    for (let i = 0; i < NATIVE_FEATURES.length; i++) {
      const f: NativeFeature = NATIVE_FEATURES[i];
      if (
        f.pathLabel.toLowerCase().includes(q) ||
        f.terms.toLowerCase().includes(q) ||
        f.slug.toLowerCase().includes(q)
      ) {
        out.push(f);
      }
    }
    return out;
  }

  private filteredTemplates(): ForumChatTemplate[] {
    const q: string = this.templateQuery.trim().toLowerCase();
    if (q.length === 0) {
      return this.templates;
    }
    const out: ForumChatTemplate[] = [];
    for (let i = 0; i < this.templates.length; i++) {
      const tpl: ForumChatTemplate = this.templates[i];
      if (
        tpl.title.toLowerCase().includes(q) ||
        tpl.content.toLowerCase().includes(q) ||
        tpl.tags.join(' ').toLowerCase().includes(q)
      ) {
        out.push(tpl);
      }
    }
    return out;
  }

  private handleTemplateSelect(tpl: ForumChatTemplate): void {
    const channelUrl: string = this.forumTopicId < 0 ? 'https://linux.do/chat/c/-/' + this.channelId.toString() :
      (this.forumTopicId > 0 ? 'https://linux.do/t/' + this.forumTopicId.toString() : '');
    const vars: Map<string, string> = new Map<string, string>();
    vars.set('my_username', this.currentUsername);
    vars.set('chat_channel_name', this.channelTitle);
    vars.set('chat_channel_url', channelUrl);
    vars.set('context_url', channelUrl);
    vars.set('topic_title', this.channelTitle);
    vars.set('reply_username', this.replyUsername);
    const expanded: string = expandChatTemplate(tpl.content, vars);
    DiscourseClient.recordForumTemplateUse(tpl.id);
    this.onInsertText(expanded);
  }

  @Builder
  private menuEntryRow(title: string, subtitle: string, iconName: string, enabled: boolean, onTap: () => void) {
    Row({ space: 14 }) {
      LinDoIcon({
        name: iconName,
        sizeVp: 19,
        color: enabled ? this.palette.inkPrimary : this.palette.inkTertiary
      })
      Column({ space: 2 }) {
        Text(title)
          .fontSize(15)
          .fontColor(enabled ? this.palette.inkPrimary : this.palette.inkTertiary)
          .maxLines(1)
        if (subtitle.length > 0) {
          Text(subtitle)
            .fontSize(12)
            .fontColor(this.palette.inkTertiary)
            .maxLines(1)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .constraintSize({ minHeight: 50 })
    .padding({ left: 18, right: 18, top: 8, bottom: 8 })
    .alignItems(VerticalAlign.Center)
    .enabled(enabled)
    .onClick(() => {
      if (enabled) {
        onTap();
      }
    })
  }

  @Builder
  private toggleEntryRow(title: string, iconName: string, checked: boolean, onToggle: (val: boolean) => void) {
    Row({ space: 14 }) {
      LinDoIcon({
        name: iconName,
        sizeVp: 19,
        color: this.palette.inkPrimary
      })
      Text(title)
        .fontSize(15)
        .fontColor(this.palette.inkPrimary)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: checked })
        .selectedColor(this.palette.brandGold)
        .attributeModifier(new ControlMaterial(this.palette.isLightweight))
        .onChange((isOn: boolean) => {
          onToggle(isOn);
        })
    }
    .width('100%')
    .constraintSize({ minHeight: 50 })
    .padding({ left: 18, right: 18, top: 6, bottom: 6 })
    .alignItems(VerticalAlign.Center)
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

      Column({ space: 0 }) {
        Row()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.palette.hairline)
          .margin({ top: 10, bottom: 6 })

        Row({ space: 8 }) {
          if (this.mode !== 'menu') {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'ArrowLeft', sizeVp: 18, color: this.palette.inkPrimary })
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .onClick(() => {
              this.onChangeMode('menu');
            })
          }
          Text(this.sheetTitle())
            .fontSize(16)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .padding({ left: 18, right: 10, bottom: 8 })
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (this.mode === 'menu') {
          Scroll() {
            Column({ space: 0 }) {
              this.menuEntryRow('附加图片', '从系统相册选择图片发送', 'Image', this.canPickAttachment, () => {
                this.onDismiss();
                this.onPickImage();
              })
              this.menuEntryRow('附加文件', '从系统文件管理器选择附件', 'Paperclip', this.canPickAttachment, () => {
                this.onDismiss();
                this.onPickDocument();
              })
              this.menuEntryRow('插入日期/时间', '生成跨时区 [date=...] 标签', 'Calendar', true, () => {
                this.onChangeMode('date');
              })
              this.menuEntryRow('插入功能链接', '插入 Lindo 原生页面快捷入口', 'Link', true, () => {
                this.onChangeMode('feature');
              })
              this.menuEntryRow('插入模板', '使用社区预设回复模板', 'FileText', true, () => {
                this.onChangeMode('template');
                if (this.templates.length === 0) {
                  this.loadTemplates();
                }
              })
              Divider()
                .color(this.palette.hairline)
                .strokeWidth(0.5)
                .margin({ left: 16, right: 16, top: 6, bottom: 6 })
              this.toggleEntryRow('消息富文本渲染', 'Edit', this.chatRich, (val: boolean) => {
                this.onToggleChatRich(val);
              })
              this.toggleEntryRow('格式工具栏', 'Sliders', this.chatBar, (val: boolean) => {
                this.onToggleChatBar(val);
              })
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: 420 })
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        } else if (this.mode === 'date') {
          Column({ space: 12 }) {
            Row({ space: 8 }) {
              Button('今天')
                .type(ButtonType.Normal)
                .height(32)
                .borderRadius(16)
                .fontSize(12.5)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.fillTodayDate(0, false);
                  this.timeInput = '';
                })
              Button('明天')
                .type(ButtonType.Normal)
                .height(32)
                .borderRadius(16)
                .fontSize(12.5)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.fillTodayDate(1, false);
                  this.timeInput = '';
                })
              Button('当前时刻')
                .type(ButtonType.Normal)
                .height(32)
                .borderRadius(16)
                .fontSize(12.5)
                .fontColor(this.palette.inkPrimary)
                .backgroundColor(this.palette.subtleSurface)
                .onClick(() => {
                  this.fillTodayDate(0, true);
                })
            }
            .width('100%')

            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Text('日期 (YYYY-MM-DD)')
                  .fontSize(12)
                  .fontColor(this.palette.inkSecondary)
                TextInput({ text: this.dateInput, placeholder: '2026-12-16' })
                  .fontSize(14)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(this.palette.subtleSurface)
                  .borderRadius(10)
                  .height(40)
                  .onChange((v: string) => {
                    this.dateInput = v;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Column({ space: 4 }) {
                Text('时间 (可选 HH:mm)')
                  .fontSize(12)
                  .fontColor(this.palette.inkSecondary)
                TextInput({ text: this.timeInput, placeholder: '14:30' })
                  .fontSize(14)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(this.palette.subtleSurface)
                  .borderRadius(10)
                  .height(40)
                  .onChange((v: string) => {
                    this.timeInput = v;
                  })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')

            Button('插入日期标签')
              .type(ButtonType.Normal)
              .width('100%')
              .height(42)
              .borderRadius(12)
              .fontSize(14.5)
              .fontWeight(600)
              .fontColor('#161A22')
              .backgroundColor(this.palette.brandGold)
              .enabled(this.buildDateTagMarkup().length > 0)
              .opacity(this.buildDateTagMarkup().length > 0 ? 1.0 : 0.45)
              .onClick(() => {
                const tag: string = this.buildDateTagMarkup();
                if (tag.length > 0) {
                  this.onInsertText(tag);
                }
              })
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 14, bottom: 10 })
        } else if (this.mode === 'feature') {
          Column({ space: 10 }) {
            TextInput({ text: this.featureQuery, placeholder: '搜索功能入口…' })
              .fontSize(14)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(this.palette.subtleSurface)
              .borderRadius(18)
              .height(38)
              .margin({ left: 18, right: 18, top: 10 })
              .onChange((v: string) => {
                this.featureQuery = v;
              })

            Scroll() {
              Column({ space: 0 }) {
                ForEach(this.filteredFeatures(), (feat: NativeFeature) => {
                  Column({ space: 0 }) {
                    Row({ space: 10 }) {
                      LinDoIcon({ name: 'Link', sizeVp: 16, color: this.palette.accent })
                      Column({ space: 2 }) {
                        Text(feat.pathLabel)
                          .fontSize(14.5)
                          .fontWeight(600)
                          .fontColor(this.palette.inkPrimary)
                        Text(feat.url)
                          .fontSize(12)
                          .fontColor(this.palette.inkTertiary)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .padding({ left: 18, right: 18, top: 11, bottom: 11 })
                    .onClick(() => {
                      this.onInsertText('[' + feat.pathLabel + '](' + feat.url + ')');
                    })
                    Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 18, right: 18 })
                  }
                }, (feat: NativeFeature) => feat.slug)
              }
              .width('100%')
            }
            .constraintSize({ maxHeight: 320 })
            .friction(HARMONY_LIST_FRICTION)
            .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          }
          .width('100%')
        } else if (this.mode === 'template') {
          Column({ space: 10 }) {
            TextInput({ text: this.templateQuery, placeholder: '搜索社区模板…' })
              .fontSize(14)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(this.palette.subtleSurface)
              .borderRadius(18)
              .height(38)
              .margin({ left: 18, right: 18, top: 10 })
              .onChange((v: string) => {
                this.templateQuery = v;
              })

            if (this.templatesLoading) {
              Row({ space: 8 }) {
                LoadingProgress().width(18).height(18).color(this.palette.brandGold)
                Text('正在加载模板…')
                  .fontSize(13.5)
                  .fontColor(this.palette.inkSecondary)
              }
              .padding({ top: 24, bottom: 24 })
              .justifyContent(FlexAlign.Center)
              .width('100%')
            } else if (this.templatesError.length > 0) {
              Column({ space: 10 }) {
                Text(this.templatesError)
                  .fontSize(13.5)
                  .fontColor(this.palette.inkSecondary)
                  .textAlign(TextAlign.Center)
                Row({ space: 12 }) {
                  if (this.templatesChallenge) {
                    Text('去验证')
                      .fontSize(14)
                      .fontWeight(600)
                      .fontColor(this.palette.accent)
                      .onClick(() => {
                        this.onDismiss();
                        this.onChallengeRequired();
                      })
                  }
                  Text('重试')
                    .fontSize(14)
                    .fontWeight(600)
                    .fontColor(this.palette.accent)
                    .onClick(() => {
                      this.loadTemplates();
                    })
                }
              }
              .width('100%')
              .padding({ left: 20, right: 20, top: 20, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            } else if (this.filteredTemplates().length === 0) {
              Text(this.templates.length === 0 ? '暂无可用模板' : '没有匹配的模板')
                .fontSize(13.5)
                .fontColor(this.palette.inkSecondary)
                .padding({ top: 24, bottom: 24 })
            } else {
              Scroll() {
                Column({ space: 0 }) {
                  ForEach(this.filteredTemplates(), (tpl: ForumChatTemplate) => {
                    Column({ space: 0 }) {
                      Column({ space: 4 }) {
                        Row({ space: 8 }) {
                          Text(tpl.title)
                            .fontSize(14.5)
                            .fontWeight(600)
                            .fontColor(this.palette.inkPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .layoutWeight(1)
                          if (tpl.usages > 0) {
                            Text(tpl.usages.toString() + ' 次')
                              .fontSize(11.5)
                              .fontColor(this.palette.inkTertiary)
                          }
                        }
                        .width('100%')

                        Text(tpl.content.replace(/\r?\n/g, ' ').trim())
                          .fontSize(12.5)
                          .fontColor(this.palette.inkSecondary)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                      .padding({ left: 18, right: 18, top: 11, bottom: 11 })
                      .backgroundColor(this.palette.cardSurface)
                      .onClick(() => {
                        this.handleTemplateSelect(tpl);
                      })

                      Divider().color(this.palette.hairline).strokeWidth(0.5).margin({ left: 18, right: 18 })
                    }
                  }, (tpl: ForumChatTemplate) => tpl.id.toString())
                }
                .width('100%')
              }
              .constraintSize({ maxHeight: 340 })
              .friction(HARMONY_LIST_FRICTION)
              .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
            }
          }
          .width('100%')
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 600 })
      .padding({ bottom: chatBottomInsetVp(this.keyboardHeightVp, this.bottomAvoidVp, 12) })
      .borderRadius({ topLeft: 24, topRight: 24 })
      .backgroundColor(this.palette.cardSurface)
    }
    .width('100%')
    .height('100%')
  }
}
