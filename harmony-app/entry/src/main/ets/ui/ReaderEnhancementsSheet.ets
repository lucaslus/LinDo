import { inputMethod } from '@kit.IMEKit';
import { EchImage } from '../components/EchImage';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import {
  decodeHtmlEntities,
  formatRelativeTime,
  PostItem,
  PostRevisionModel,
  ReactionUserEntry,
  ReactionUserGroup,
  stripHtmlToPlainText
} from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import { parseDiscourseCooked, RichBlockNode } from '../core/render/DiscourseRichParser';
import { LinuxDoEmojiCatalog } from '../core/site/LinuxDoEmojiCatalog';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../state/AppState';
import { LinDoIcon } from './components/LinDoIcons';
import { SmartAvatar } from './components/SmartAvatarAndBadges';
import { LinDoLoadingIndicator } from './LinDoMascot';

export class TocHeadingEntry {
  level: number;
  title: string;
  anchorId: string;
  postNumber: number;

  constructor(level: number, title: string, anchorId: string, postNumber: number = 1) {
    this.level = level;
    this.title = title;
    this.anchorId = anchorId;
    this.postNumber = postNumber;
  }
}

function walkTocBlocks(nodes: RichBlockNode[], postNumber: number, out: TocHeadingEntry[]): void {
  for (let i = 0; i < nodes.length && out.length < 40; i++) {
    const n: RichBlockNode = nodes[i];
    if (n.kind === 'heading') {
      const title: string = n.text.trim();
      if (title.length > 0 && n.level >= 1 && n.level <= 4) {
        out.push(new TocHeadingEntry(
          n.level,
          title,
          'p' + postNumber.toString() + '_h_' + out.length.toString(),
          postNumber
        ));
      }
    } else if (n.kind === 'callout' || n.kind === 'details' || n.kind === 'spoiler_block') {
      if (n.innerBlocks.length > 0) {
        walkTocBlocks(n.innerBlocks, postNumber, out);
      }
    }
  }
}

export function extractTopicTocHeadings(cookedHtml: string, postNumber: number = 1): TocHeadingEntry[] {
  const out: TocHeadingEntry[] = [];
  if (cookedHtml.trim().length === 0) {
    return out;
  }
  try {
    const blocks: RichBlockNode[] = parseDiscourseCooked(cookedHtml);
    walkTocBlocks(blocks, postNumber, out);
  } catch (_err) {
    const re: RegExp = /<h([1-4])(?:\s+[^>]*)?>([\s\S]*?)<\/h\1>/gi;
    let m: RegExpExecArray | null = re.exec(cookedHtml);
    while (m !== null && out.length < 40) {
      const level: number = Number(m[1] ?? '2');
      const cleanText: string = stripHtmlToPlainText(m[2] ?? '').trim();
      if (cleanText.length > 0) {
        out.push(new TocHeadingEntry(
          Number.isFinite(level) ? level : 2,
          cleanText,
          'p' + postNumber.toString() + '_h_' + out.length.toString(),
          postNumber
        ));
      }
      if (re.lastIndex === m.index) {
        re.lastIndex++;
      }
      m = re.exec(cookedHtml);
    }
  }
  return out;
}

export function extractMultiPostTocHeadings(posts: PostItem[]): TocHeadingEntry[] {
  const out: TocHeadingEntry[] = [];
  for (let i = 0; i < posts.length && out.length < 60; i++) {
    const post: PostItem = posts[i];
    const items: TocHeadingEntry[] = extractTopicTocHeadings(post.cookedHtml, post.postNumber);
    for (let j = 0; j < items.length && out.length < 60; j++) {
      out.push(items[j]);
    }
  }
  return out;
}

class RevisionDiffSpan {
  kind: 'same' | 'ins' | 'del' | 'header';
  text: string;

  constructor(kind: 'same' | 'ins' | 'del' | 'header', text: string) {
    this.kind = kind;
    this.text = text;
  }
}

/**
 * 解析编辑历史 HTML 差异（同时支持 `<ins>`/`<del>` 与 `.diff-ins`/`.diff-del` class）。
 */
function parseRevisionHtmlSpans(rawHtml: string): RevisionDiffSpan[] {
  const spans: RevisionDiffSpan[] = [];
  if (rawHtml.trim().length === 0) {
    return spans;
  }
  const prepared: string = rawHtml
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(p|div|li|tr|blockquote|h[1-6])>/gi, '\n');

  const tagRe: RegExp = /<(\/?)([a-zA-Z][a-zA-Z0-9-]*)([^>]*)>/g;
  const modeStack: Array<'same' | 'ins' | 'del'> = ['same'];
  let cursor: number = 0;
  let m: RegExpExecArray | null = null;
  while ((m = tagRe.exec(prepared)) !== null) {
    if (m.index > cursor) {
      const text: string = decodeHtmlEntities(prepared.slice(cursor, m.index));
      if (text.length > 0) {
        spans.push(new RevisionDiffSpan(modeStack[modeStack.length - 1], text));
      }
    }
    const isClose: boolean = (m[1] ?? '') === '/';
    const tag: string = (m[2] ?? '').toLowerCase();
    const attrs: string = (m[3] ?? '').toLowerCase();
    const selfClosing: boolean = attrs.trim().endsWith('/') || tag === 'br' || tag === 'hr' || tag === 'img';
    if (!selfClosing) {
      if (isClose) {
        if (modeStack.length > 1) {
          modeStack.pop();
        }
      } else {
        const curMode: 'same' | 'ins' | 'del' = modeStack[modeStack.length - 1];
        let nextMode: 'same' | 'ins' | 'del' = curMode;
        if (tag === 'ins' || /\bdiff-ins\b/.test(attrs)) {
          nextMode = 'ins';
        } else if (tag === 'del' || /\bdiff-del\b/.test(attrs)) {
          nextMode = 'del';
        }
        modeStack.push(nextMode);
      }
    }
    cursor = m.index + m[0].length;
  }
  if (cursor < prepared.length) {
    const tailText: string = decodeHtmlEntities(prepared.slice(cursor));
    if (tailText.length > 0) {
      spans.push(new RevisionDiffSpan(modeStack[modeStack.length - 1], tailText));
    }
  }
  return spans;
}

/**
 * 1:1 复刻 Android `PostRevisionsDialog`（编辑历史对比与版本切换）。
 */
@Component
export struct PostRevisionsDialog {
  @Prop postId: number = 0;
  @Prop initialVersion: number = 2;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onInspectUser: (username: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private loading: boolean = true;
  @State private errorMsg: string = '';
  @State private rev: PostRevisionModel | null = null;
  private disposed: boolean = false;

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

  aboutToAppear(): void {
    this.disposed = false;
    this.loadRevision(this.initialVersion);
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private async loadRevision(version: number): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    const res: ApiResult<PostRevisionModel> = await DiscourseClient.fetchPostRevisions(this.postId, version);
    if (this.disposed) {
      return;
    }
    this.loading = false;
    if (!res.ok || res.data === null) {
      this.errorMsg = res.errorMessage.length > 0 ? res.errorMessage : '无法加载该楼层编辑记录（可能无查看权限或网络异常）';
      return;
    }
    this.rev = res.data;
  }

  private titleHeaderText(): string {
    if (this.rev !== null) {
      return '编辑历史 · v' + this.rev.currentRevision.toString() + ' / ' + this.rev.versionCount.toString();
    }
    return '编辑历史';
  }

  private buildDiffSpans(): RevisionDiffSpan[] {
    if (this.rev === null) {
      return [];
    }
    const out: RevisionDiffSpan[] = [];
    const titleSpans: RevisionDiffSpan[] = parseRevisionHtmlSpans(this.rev.titleChangesHtml);
    const bodySpans: RevisionDiffSpan[] = parseRevisionHtmlSpans(this.rev.bodyChangesHtml);
    if (titleSpans.length > 0) {
      out.push(new RevisionDiffSpan('header', '标题变更\n'));
      for (let i = 0; i < titleSpans.length; i++) {
        out.push(titleSpans[i]);
      }
      if (bodySpans.length > 0) {
        out.push(new RevisionDiffSpan('same', '\n'));
      }
    }
    if (bodySpans.length > 0) {
      out.push(new RevisionDiffSpan('header', '正文变更\n'));
      for (let i = 0; i < bodySpans.length; i++) {
        out.push(bodySpans[i]);
      }
    }
    if (out.length === 0) {
      out.push(new RevisionDiffSpan('header', '无正文变更详情'));
    }
    return out;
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

      Column({ space: 10 }) {
        Row() {
          Text(this.titleHeaderText())
            .fontSize(15.5)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.loading) {
          Row() {
            LinDoLoadingIndicator({
              label: LinDoCopy.LOADING,
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              compact: true
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 24, bottom: 24 })
        } else if (this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontSize(13)
            .fontColor(this.palette.inkSecondary)
            .padding({ top: 16, bottom: 16 })
        } else if (this.rev !== null) {
          Row({ space: 8 }) {
            SmartAvatar({
              avatarTemplate: this.rev.avatarTemplate,
              username: this.rev.username,
              sizeVp: 28,
              palette: this.palette,
              onTap: () => {
                if (this.rev !== null && this.rev.username.length > 0) {
                  this.onInspectUser(this.rev.username);
                }
              }
            })
            Column({ space: 1 }) {
              Text(this.rev.displayName.length > 0 ? this.rev.displayName : this.rev.username)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
              Text(formatRelativeTime(this.rev.createdAtIso))
                .fontSize(11.5)
                .fontColor(this.palette.inkTertiary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Row({ space: 4 }) {
              Text('上一版')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.rev.previousRevision > 0 ? this.palette.activeChipText : this.palette.inkTertiary)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .onClick(() => {
                  if (this.rev !== null && this.rev.previousRevision > 0) {
                    this.loadRevision(this.rev.previousRevision);
                  }
                })
              Text('下一版')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.rev.nextRevision > 0 ? this.palette.activeChipText : this.palette.inkTertiary)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .onClick(() => {
                  if (this.rev !== null && this.rev.nextRevision > 0) {
                    this.loadRevision(this.rev.nextRevision);
                  }
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.rev.editReason.length > 0) {
            Text('编辑原因：' + this.rev.editReason)
              .fontSize(12.5)
              .fontColor(this.palette.activeChipText)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(8)
              .backgroundColor(this.palette.subtleSurface)
              .width('100%')
          }

          Scroll() {
            Text() {
              ForEach(this.buildDiffSpans(), (sp: RevisionDiffSpan, idx: number) => {
                if (sp.kind === 'header') {
                  Span(sp.text)
                    .fontSize(11.5)
                    .fontWeight(600)
                    .fontColor(withHexAlpha(this.palette.inkPrimary, 'B3'))
                } else if (sp.kind === 'ins') {
                  Span(sp.text)
                    .fontColor(this.palette.isDark ? '#34D399' : '#047857')
                    .fontWeight(FontWeight.Medium)
                    .textBackgroundStyle({ color: withHexAlpha(this.palette.isDark ? '#34D399' : '#047857', this.palette.isDark ? '38' : '24'), radius: 3 })
                } else if (sp.kind === 'del') {
                  Span(sp.text)
                    .fontColor(this.palette.isDark ? '#F87171' : '#DC2626')
                    .decoration({ type: TextDecorationType.LineThrough, color: this.palette.isDark ? '#F87171' : '#DC2626' })
                    .textBackgroundStyle({ color: withHexAlpha(this.palette.isDark ? '#F87171' : '#DC2626', this.palette.isDark ? '38' : '24'), radius: 3 })
                } else {
                  Span(sp.text)
                    .fontColor(this.palette.inkPrimary)
                }
              }, (_sp: RevisionDiffSpan, idx: number) => 'rev_sp_' + idx.toString())
            }
            .fontSize(13)
            .lineHeight(20)
            .width('100%')
            .copyOption(CopyOptions.LocalDevice)
          }
          .constraintSize({ maxHeight: 320 })
          .padding(12)
          .borderRadius(10)
          .backgroundColor(this.palette.subtleSurface)
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 600, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 20 + this.bottomAvoidVp })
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

/**
 * 1:1 复刻 Android `ReactionUsersDialog`（查看楼层表态成员明细，支持矢量图标与站内自定义表情）。
 */
@Component
export struct ReactionUsersDialog {
  @Prop postId: number = 0;
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onInspectUser: (username: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private loading: boolean = true;
  @State private groups: ReactionUserGroup[] = [];
  @State private selectedReactionId: string = '';
  private disposed: boolean = false;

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

  aboutToAppear(): void {
    this.disposed = false;
    this.loadUsers();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private async loadUsers(): Promise<void> {
    this.loading = true;
    const res: ApiResult<ReactionUserGroup[]> = await DiscourseClient.fetchReactionUsers(this.postId);
    if (this.disposed) {
      return;
    }
    this.loading = false;
    if (res.ok && res.data !== null) {
      this.groups = res.data;
      if (res.data.length > 0) {
        this.selectedReactionId = res.data[0].id;
      }
    }
  }

  private activeUsers(): ReactionUserEntry[] {
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].id === this.selectedReactionId) {
        return this.groups[i].users;
      }
    }
    return this.groups.length > 0 ? this.groups[0].users : [];
  }

  private vectorReactionIcon(id: string): string {
    const clean: string = id.trim().toLowerCase();
    if (clean === 'heart') {
      return 'HeartFilled';
    }
    if (clean === 'rocket') {
      return 'Rocket';
    }
    if (clean === '+1' || clean === 'thumbsup') {
      return 'ThumbUp';
    }
    if (clean === 'fire' || clean === 'flame') {
      return 'Flame';
    }
    return '';
  }

  private vectorReactionColor(id: string): string {
    const clean: string = id.trim().toLowerCase();
    if (clean === 'heart') {
      return '#E5484D';
    }
    if (clean === 'rocket') {
      return '#F59E0B';
    }
    if (clean === '+1' || clean === 'thumbsup') {
      return '#3B82F6';
    }
    if (clean === 'fire' || clean === 'flame') {
      return '#F97316';
    }
    return this.palette.inkPrimary;
  }

  private reactionFallbackText(id: string): string {
    const uni: string = LinuxDoEmojiCatalog.shortcodeToUnicode(id);
    return uni.length > 0 ? uni : id;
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

      Column({ space: 10 }) {
        Row() {
          Text('表态成员')
            .fontSize(15.5)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.loading) {
          Row() {
            LinDoLoadingIndicator({
              label: LinDoCopy.LOADING,
              palette: this.palette,
              enableAnimations: this.enableAnimations,
              compact: true
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 20, bottom: 20 })
        } else if (this.groups.length === 0) {
          Text('暂无可展示的表态成员')
            .fontSize(13)
            .fontColor(this.palette.inkTertiary)
            .padding({ top: 16, bottom: 16 })
        } else {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.groups, (grp: ReactionUserGroup) => {
                Row({ space: 5 }) {
                  if (this.vectorReactionIcon(grp.id).length > 0) {
                    LinDoIcon({
                      name: this.vectorReactionIcon(grp.id),
                      sizeVp: 14,
                      color: this.vectorReactionColor(grp.id)
                    })
                  } else if (LinuxDoEmojiCatalog.resolveReactionImageUrl(grp.id).length > 0) {
                    EchImage({
                      url: LinuxDoEmojiCatalog.resolveReactionImageUrl(grp.id),
                      imgWidth: 16,
                      imgHeight: 16,
                      fit: ImageFit.Contain,
                      placeholderBg: '#00000000'
                    })
                  } else {
                    Text(this.reactionFallbackText(grp.id))
                      .fontSize(13.5)
                      .fontColor(this.selectedReactionId === grp.id ? this.palette.activeChipText : this.palette.inkPrimary)
                  }
                  Text('· ' + grp.users.length.toString())
                    .fontSize(12)
                    .fontWeight(this.selectedReactionId === grp.id ? 600 : FontWeight.Normal)
                    .fontColor(this.selectedReactionId === grp.id ? this.palette.activeChipText : this.palette.inkSecondary)
                }
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(999)
                .backgroundColor(this.selectedReactionId === grp.id ? this.palette.activeChipBg : this.palette.subtleSurface)
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.selectedReactionId = grp.id;
                })
              }, (grp: ReactionUserGroup) => grp.id + '_' + (this.selectedReactionId === grp.id ? '1' : '0'))
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .width('100%')

          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.activeUsers(), (u: ReactionUserEntry) => {
                Row({ space: 10 }) {
                  SmartAvatar({
                    avatarTemplate: u.avatarTemplate,
                    username: u.username,
                    sizeVp: 32,
                    palette: this.palette
                  })
                  Column({ space: 2 }) {
                    Text(u.name.trim().length > 0 ? u.name : u.username)
                      .fontSize(13.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.inkPrimary)
                    Text('@' + u.username)
                      .fontSize(11.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  LinDoIcon({ name: 'ChevronRight', sizeVp: 14, color: this.palette.inkTertiary })
                }
                .width('100%')
                .padding({ top: 4, bottom: 4, left: 4, right: 4 })
                .borderRadius(8)
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.onDismiss();
                  this.onInspectUser(u.username);
                })
              }, (u: ReactionUserEntry) => this.selectedReactionId + '_' + u.username)
            }
          }
          .constraintSize({ maxHeight: 280 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 520, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 20 + this.bottomAvoidVp })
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

class ReminderPresetOption {
  id: string;
  label: string;

  constructor(id: string, label: string) {
    this.id = id;
    this.label = label;
  }
}

const REMINDER_PRESETS: ReminderPresetOption[] = [
  new ReminderPresetOption('none', '不提醒'),
  new ReminderPresetOption('1h', '1 小时后'),
  new ReminderPresetOption('24h', '明天此时'),
  new ReminderPresetOption('3d', '3 天后')
];

/**
 * 1:1 复刻 Android `BookmarkReminderDialog`（收藏并设置提醒）。
 */
@Component
export struct BookmarkReminderDialog {
  @Prop postId: number = 0;
  @Prop postNumber: number = 0;
  @Prop existingBookmarkId: number = 0;
  @Prop existingNote: string = '';
  @Prop existingReminderAtIso: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSaved: (bookmarkId: number, reminderIso: string, savedNote: string) => void = () => {};
  onRemoved: () => void = () => {};
  onChallengeRequired: () => void = () => {};
  onToast: (msg: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private noteText: string = '';
  @State private selectedPreset: string = 'none';
  @State private busy: boolean = false;
  @State private errorMsg: string = '';
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  private disposed: boolean = false;
  private reminderChangedByUser: boolean = false;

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

  aboutToAppear(): void {
    this.disposed = false;
    this.noteText = this.existingNote;
    this.reminderChangedByUser = false;
    this.selectedPreset = this.existingReminderAtIso.trim().length > 0 ? 'keep' : 'none';
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private dialogTitle(): string {
    const floorSuffix: string = this.postNumber > 0 ? (' (#' + this.postNumber.toString() + ' 楼)') : '';
    return (this.existingBookmarkId > 0 ? '编辑书签提醒' : '收藏并设置提醒') + floorSuffix;
  }

  private computeReminderIso(preset: string): string {
    if (preset === 'keep' && !this.reminderChangedByUser && this.existingReminderAtIso.trim().length > 0) {
      return this.existingReminderAtIso.trim();
    }
    if (preset === 'none') {
      return '';
    }
    const nowMs: number = Date.now();
    if (preset === '1h') {
      return new Date(nowMs + 3600000).toISOString();
    }
    if (preset === '24h') {
      return new Date(nowMs + 86400000).toISOString();
    }
    if (preset === '3d') {
      return new Date(nowMs + 3 * 86400000).toISOString();
    }
    return '';
  }

  private async handleSave(): Promise<void> {
    if (this.busy) {
      return;
    }
    inputMethod.getController().stopInputSession().catch(() => {});
    this.busy = true;
    this.errorMsg = '';
    const trimmedNote: string = this.noteText.trim();
    const reminderIso: string = this.computeReminderIso(this.selectedPreset);
    const res: ApiResult<number> = await DiscourseClient.saveBookmarkWithReminder(
      this.postId,
      trimmedNote,
      reminderIso,
      this.existingBookmarkId
    );
    if (this.disposed) {
      return;
    }
    this.busy = false;
    if (res.ok && res.data !== null) {
      this.onToast(reminderIso.length > 0 ? '已保存书签与提醒' : '已加入书签');
      this.onSaved(res.data, reminderIso, trimmedNote);
      this.onDismiss();
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorMsg = res.errorMessage.length > 0 ? res.errorMessage : '保存书签失败，请稍后重试';
    }
  }

  private async handleRemove(): Promise<void> {
    if (this.busy || this.existingBookmarkId <= 0) {
      return;
    }
    this.busy = true;
    this.errorMsg = '';
    const res: ApiResult<number> = await DiscourseClient.togglePostBookmark(this.postId, this.existingBookmarkId);
    if (this.disposed) {
      return;
    }
    this.busy = false;
    if (res.ok) {
      this.onToast('已取消该楼层书签');
      this.onRemoved();
      this.onDismiss();
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorMsg = res.errorMessage.length > 0 ? res.errorMessage : '移除书签失败';
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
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
        Row() {
          Text(this.dialogTitle())
            .fontSize(15.5)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            if (!this.busy) {
              this.onDismiss();
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextInput({ placeholder: '书签备注（选填，例如：周末回看部署配置）', text: this.noteText })
          .fontSize(13.5)
          .fontColor(this.palette.inkPrimary)
          .placeholderColor(this.palette.inkTertiary)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .borderRadius(10)
          .height(42)
          .padding({ left: 12, right: 12 })
          .enabled(!this.busy)
          .onChange((v: string) => {
            this.noteText = v;
          })

        if (this.selectedPreset === 'keep' && this.existingReminderAtIso.trim().length > 0) {
          Text('当前已保留原有提醒时间，点击下方选项可修改或清除')
            .fontSize(11.5)
            .fontColor(this.palette.inkSecondary)
            .width('100%')
        }

        Scroll() {
          Row({ space: 8 }) {
            ForEach(REMINDER_PRESETS, (opt: ReminderPresetOption) => {
              Row() {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.selectedPreset === opt.id ? 600 : FontWeight.Normal)
                  .fontColor(this.selectedPreset === opt.id ? this.palette.activeChipText : this.palette.inkSecondary)
                  .maxLines(1)
              }
              .height(32)
              .padding({ left: 12, right: 12 })
              .borderRadius(16)
              .backgroundColor(this.selectedPreset === opt.id ? this.palette.activeChipBg : this.palette.subtleSurface)
              .border({
                width: this.selectedPreset === opt.id ? 0.8 : 0.5,
                color: this.selectedPreset === opt.id ? this.palette.brandGold : this.palette.hairline
              })
              .onClick(() => {
                if (!this.busy) {
                  this.reminderChangedByUser = true;
                  this.selectedPreset = opt.id;
                }
              })
            }, (opt: ReminderPresetOption) => opt.id + '_' + (this.selectedPreset === opt.id ? '1' : '0'))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .friction(HARMONY_LIST_FRICTION)
        .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
        .width('100%')

        if (this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontSize(12)
            .fontColor('#EF4444')
            .width('100%')
        }

        Row({ space: 8 }) {
          if (this.existingBookmarkId > 0) {
            Text('移除书签')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#EF4444')
              .padding({ left: 8, right: 8, top: 8, bottom: 8 })
              .onClick(() => {
                this.handleRemove();
              })
          }
          Blank()
          Text('取消')
            .fontSize(13.5)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => {
              if (!this.busy) {
                this.onDismiss();
              }
            })
          Button(this.busy ? '保存中…' : '保存')
            .type(ButtonType.Capsule)
            .height(38)
            .padding({ left: 18, right: 18 })
            .fontSize(13.5)
            .fontWeight(600)
            .fontColor(this.palette.onAccent)
            .backgroundColor(this.palette.brandGold)
            .enabled(!this.busy)
            .onClick(() => {
              this.handleSave();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ maxWidth: 520, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: this.keyboardHeightVp > 0 ? 14 : (20 + this.bottomAvoidVp) })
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

/**
 * 1:1 复刻 Android `TopicTocDialog`（主贴目录提取跳转）。
 */
@Component
export struct TopicTocDialog {
  @Prop headings: TocHeadingEntry[] = [];
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onSelectHeading: (entry: TocHeadingEntry) => void = () => {};
  onDismiss: () => void = () => {};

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

      Column({ space: 8 }) {
        Row() {
          Text('帖子目录')
            .fontSize(15.5)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .layoutWeight(1)
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.headings.length === 0) {
          Text('主贴未包含章节标题')
            .fontSize(13)
            .fontColor(this.palette.inkTertiary)
            .padding({ top: 12, bottom: 12 })
        } else {
          Scroll() {
            Column({ space: 4 }) {
              ForEach(this.headings, (item: TocHeadingEntry) => {
                Row({ space: 8 }) {
                  Text(item.title)
                    .fontSize(item.level <= 2 ? 13.5 : 12.5)
                    .fontWeight(item.level <= 2 ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (item.postNumber > 1) {
                    Text('#' + item.postNumber.toString())
                      .fontSize(11)
                      .fontColor(this.palette.inkTertiary)
                  }
                }
                .width('100%')
                .padding({ left: 6 + Math.max(0, Math.min(3, item.level - 1)) * 14, right: 6, top: 7, bottom: 7 })
                .borderRadius(8)
                .onClick(() => {
                  this.onSelectHeading(item);
                  this.onDismiss();
                })
              }, (item: TocHeadingEntry) => item.anchorId + '_' + item.title)
            }
          }
          .constraintSize({ maxHeight: 340 })
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 520, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: 20 + this.bottomAvoidVp })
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

class FlagTypeOption {
  id: number;
  label: string;
  desc: string;

  constructor(id: number, label: string, desc: string) {
    this.id = id;
    this.label = label;
    this.desc = desc;
  }
}

const FLAG_OPTIONS: FlagTypeOption[] = [
  new FlagTypeOption(8, '垃圾广告', '包含推广引流、刷屏、重复灌水或恶意营销内容'),
  new FlagTypeOption(4, '不当内容', '包含辱骂、人身攻击、涉政违规或严重违反社区准则'),
  new FlagTypeOption(3, '偏离主题', '与当前话题讨论内容或所属版块主题无关'),
  new FlagTypeOption(7, '其他问题', '需要向社区版主补充说明的其他情况（至少 10 个字）')
];

/**
 * 1:1 复刻 Android `FlagPostDialog`（举报此楼）。
 */
@Component
export struct FlagPostDialog {
  @Prop postId: number = 0;
  @Prop postNumber: number = 0;
  @Prop authorUsername: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;
  onChallengeRequired: () => void = () => {};
  onToast: (msg: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private selectedTypeId: number = 4;
  @State private reasonNote: string = '';
  @State private busy: boolean = false;
  @State private errorMsg: string = '';
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
  }

  aboutToDisappear(): void {
    this.disposed = true;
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

  private needsDetail(): boolean {
    return this.selectedTypeId === 7;
  }

  private canSubmit(): boolean {
    if (this.busy) {
      return false;
    }
    if (this.needsDetail()) {
      return this.reasonNote.trim().length >= 10;
    }
    return true;
  }

  private async submitFlag(): Promise<void> {
    if (!this.canSubmit()) {
      return;
    }
    inputMethod.getController().stopInputSession().catch(() => {});
    this.busy = true;
    this.errorMsg = '';
    const msg: string = this.needsDetail() ? this.reasonNote.trim() : '';
    const res: ApiResult<boolean> = await DiscourseClient.flagPost(this.postId, this.selectedTypeId, msg);
    if (this.disposed) {
      return;
    }
    this.busy = false;
    if (res.ok) {
      this.onToast('已提交举报，感谢共同维护社区环境');
      this.onDismiss();
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorMsg = res.errorMessage.length > 0 ? res.errorMessage : '提交失败，请稍后重试';
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          if (!this.busy) {
            this.onDismiss();
          }
        })

      Column({ space: 10 }) {
        Row() {
          Column({ space: 3 }) {
            Text(this.postNumber > 0 ? ('举报 #' + this.postNumber.toString() + ' 楼') : '举报此楼')
              .fontSize(16.5)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
            if (this.authorUsername.trim().length > 0) {
              Text('发言人 @' + this.authorUsername.trim() + ' · 举报将匿名提交至社区版主审核')
                .fontSize(12)
                .fontColor(this.palette.inkTertiary)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'Close', sizeVp: 18, color: this.palette.inkSecondary })
          }
          .width(32)
          .height(32)
          .onClick(() => {
            if (!this.busy) {
              this.onDismiss();
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Column({ space: 8 }) {
          ForEach(FLAG_OPTIONS, (opt: FlagTypeOption) => {
            Row({ space: 9 }) {
              Column()
                .width(16)
                .height(16)
                .borderRadius(8)
                .margin({ top: 2 })
                .border({
                  width: this.selectedTypeId === opt.id ? 4.5 : 1.4,
                  color: this.selectedTypeId === opt.id ? this.palette.brandGold : this.palette.inkTertiary
                })
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor(this.palette.inkPrimary)
                Text(opt.desc)
                  .fontSize(11.8)
                  .lineHeight(16.5)
                  .fontColor(this.palette.inkSecondary)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(12)
            .backgroundColor(this.selectedTypeId === opt.id ? this.palette.activeChipBg : this.palette.subtleSurface)
            .border({
              width: 0.6,
              color: this.selectedTypeId === opt.id ? this.palette.brandGold : this.palette.hairline
            })
            .alignItems(VerticalAlign.Top)
            .onClick(() => {
              if (!this.busy) {
                this.selectedTypeId = opt.id;
                this.errorMsg = '';
              }
            })
          }, (opt: FlagTypeOption) => opt.id.toString() + '_' + (this.selectedTypeId === opt.id ? '1' : '0'))
        }
        .width('100%')

        if (this.needsDetail()) {
          TextArea({ placeholder: '请详细说明举报原因（至少 10 个字）', text: this.reasonNote })
            .fontSize(13)
            .fontColor(this.palette.inkPrimary)
            .placeholderColor(this.palette.inkTertiary)
            .backgroundColor(this.palette.subtleSurface)
            .border({ width: 0.6, color: this.palette.hairline })
            .borderRadius(12)
            .height(84)
            .padding(10)
            .enabled(!this.busy)
            .onChange((v: string) => {
              this.reasonNote = v;
              this.errorMsg = '';
            })
        }

        if (this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontSize(12)
            .fontColor('#EF4444')
            .width('100%')
        }

        Row({ space: 8 }) {
          Blank()
          Text('取消')
            .fontSize(13.5)
            .fontColor(this.palette.inkSecondary)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .onClick(() => {
              if (!this.busy) {
                this.onDismiss();
              }
            })
          Button(this.busy ? '提交中…' : '提交举报')
            .type(ButtonType.Capsule)
            .height(38)
            .padding({ left: 18, right: 18 })
            .fontSize(13)
            .fontWeight(600)
            .fontColor(this.palette.publishBtnContent)
            .backgroundColor(this.palette.publishBtnBg)
            .enabled(this.canSubmit())
            .opacity(this.canSubmit() ? 1 : 0.45)
            .onClick(() => {
              this.submitFlag();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ maxWidth: 540, maxHeight: '88%' })
      .padding({ left: 16, right: 16, top: 16, bottom: this.keyboardHeightVp > 0 ? 14 : (20 + this.bottomAvoidVp) })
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
