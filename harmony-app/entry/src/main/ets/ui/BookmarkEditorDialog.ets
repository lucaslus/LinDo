import { inputMethod } from '@kit.IMEKit';
import { BookmarkRowItem, PostItem, TopicDetail } from '../core/model/LinuxDoModels';
import { ApiResult, DiscourseClient } from '../core/network/DiscourseClient';
import {
  BookmarkTagHistoryStore,
  MAX_BOOKMARK_TAGS,
  parseBookmarkName,
  ParsedBookmarkName,
  serializeBookmarkName,
  splitBookmarkTagTokens
} from '../core/site/BookmarkTagStore';
import { DEFAULT_LIGHT_PALETTE, LinDoPalette, withHexAlpha } from '../core/theme/LinDoPalette';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from './layout/LayoutMetrics';
import { LinDoIcon } from '../components/LinDoIcon';

export class BookmarkEditorTarget {
  bookmarkableId: number = 0;
  bookmarkableType: string = 'Post';
  postNumber: number = 1;
  topicId: number = 0;
  isTopicLevel: boolean = false;
  isCurrentlyBookmarked: boolean = false;
  existingBookmarkId: number = 0;
  initialName: string = '';
  initialReminderAtIso: string = '';

  static fromPost(post: PostItem, topicId: number = 0): BookmarkEditorTarget {
    const t: BookmarkEditorTarget = new BookmarkEditorTarget();
    t.bookmarkableId = post.id;
    t.bookmarkableType = 'Post';
    t.postNumber = post.postNumber;
    t.topicId = topicId > 0 ? topicId : post.topicId;
    t.isTopicLevel = post.postNumber <= 1;
    t.isCurrentlyBookmarked = post.bookmarked || post.bookmarkId > 0;
    t.existingBookmarkId = post.bookmarkId;
    t.initialName = post.bookmarkName;
    t.initialReminderAtIso = post.bookmarkReminderAtIso;
    return t;
  }

  static fromTopicHeader(
    topicId: number,
    detail: TopicDetail | null,
    isBookmarked: boolean,
    existingBookmarkId: number,
    fallbackName: string = '',
    fallbackReminderAtIso: string = ''
  ): BookmarkEditorTarget {
    let opPost: PostItem | null = null;
    if (detail !== null) {
      for (let i = 0; i < detail.posts.length; i++) {
        if (detail.posts[i].postNumber === 1) {
          opPost = detail.posts[i];
          break;
        }
      }
    }
    const streamFirstId: number = (detail !== null && detail.streamIds.length > 0) ? detail.streamIds[0] : 0;
    const resolvedPostId: number = (opPost !== null && opPost.id > 0) ? opPost.id : streamFirstId;
    const usePost: boolean = resolvedPostId > 0;

    const t: BookmarkEditorTarget = new BookmarkEditorTarget();
    t.bookmarkableId = usePost ? resolvedPostId : topicId;
    t.bookmarkableType = usePost ? 'Post' : 'Topic';
    t.postNumber = 1;
    t.topicId = topicId;
    t.isTopicLevel = true;
    t.isCurrentlyBookmarked = isBookmarked || existingBookmarkId > 0 || (opPost !== null && opPost.bookmarked);
    t.existingBookmarkId = existingBookmarkId > 0
      ? existingBookmarkId
      : (opPost !== null && opPost.bookmarkId > 0 ? opPost.bookmarkId : (detail !== null ? detail.bookmarkId : 0));

    let initName: string = '';
    if (opPost !== null && opPost.bookmarkName.trim().length > 0) {
      initName = opPost.bookmarkName.trim();
    } else if (detail !== null && detail.bookmarkName.trim().length > 0) {
      initName = detail.bookmarkName.trim();
    } else {
      initName = fallbackName.trim();
    }
    t.initialName = initName;

    let initRem: string = '';
    if (opPost !== null && opPost.bookmarkReminderAtIso.trim().length > 0) {
      initRem = opPost.bookmarkReminderAtIso.trim();
    } else if (detail !== null && detail.bookmarkReminderAtIso.trim().length > 0) {
      initRem = detail.bookmarkReminderAtIso.trim();
    } else {
      initRem = fallbackReminderAtIso.trim();
    }
    t.initialReminderAtIso = initRem;
    return t;
  }

  static fromBookmarkRow(row: BookmarkRowItem): BookmarkEditorTarget {
    const resolvedType: string = row.bookmarkableType.trim().toLowerCase() === 'topic' ? 'Topic' : 'Post';
    const resolvedTargetId: number = row.bookmarkableId > 0 ? row.bookmarkableId : row.topicId;
    const t: BookmarkEditorTarget = new BookmarkEditorTarget();
    t.bookmarkableId = resolvedTargetId;
    t.bookmarkableType = resolvedType;
    t.postNumber = row.postNumber > 0 ? row.postNumber : 1;
    t.topicId = row.topicId;
    t.isTopicLevel = resolvedType === 'Topic' || t.postNumber <= 1;
    t.isCurrentlyBookmarked = true;
    t.existingBookmarkId = row.id;
    t.initialName = row.name;
    t.initialReminderAtIso = row.reminderAtIso;
    return t;
  }
}

class BookmarkPresetDef {
  key: string;
  label: string;

  constructor(key: string, label: string) {
    this.key = key;
    this.label = label;
  }
}

const BOOKMARK_REMINDER_PRESETS: BookmarkPresetDef[] = [
  new BookmarkPresetDef('none', '不提醒'),
  new BookmarkPresetDef('2h', '2 小时后'),
  new BookmarkPresetDef('tomorrow_9', '明天 09:00'),
  new BookmarkPresetDef('3d_9', '3 天后'),
  new BookmarkPresetDef('next_mon_9', '下周一 09:00'),
  new BookmarkPresetDef('custom', '自定义时间')
];

function pad2(n: number): string {
  return Math.max(0, Math.floor(n)).toString().padStart(2, '0');
}

export function formatBookmarkReminderDisplay(iso: string): string {
  const clean: string = iso.trim();
  if (clean.length === 0) {
    return '';
  }
  const ts: number = Date.parse(clean);
  if (!Number.isNaN(ts) && ts > 0) {
    const dt: Date = new Date(ts);
    return dt.getFullYear().toString() + '-' +
      pad2(dt.getMonth() + 1) + '-' +
      pad2(dt.getDate()) + ' ' +
      pad2(dt.getHours()) + ':' +
      pad2(dt.getMinutes());
  }
  return clean.replace('T', ' ').split('.')[0].split('Z')[0].slice(0, 16);
}

function computePresetTimestampMs(key: string, baseNowMs: number = Date.now()): number {
  if (key === 'none') {
    return 0;
  }
  const now: Date = new Date(baseNowMs);
  if (key === '2h') {
    const d2h: Date = new Date(baseNowMs + 2 * 3_600_000);
    d2h.setSeconds(0, 0);
    return d2h.getTime();
  }
  if (key === 'tomorrow_9') {
    const dt: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 9, 0, 0, 0);
    return dt.getTime();
  }
  if (key === '3d_9') {
    const dt: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 3, 9, 0, 0, 0);
    return dt.getTime();
  }
  if (key === 'next_mon_9') {
    const dayOfWeek: number = now.getDay(); // 0=Sun, 1=Mon...6=Sat
    const daysUntilMon: number = dayOfWeek === 1 ? 7 : ((8 - dayOfWeek) % 7);
    const dt: Date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + daysUntilMon, 9, 0, 0, 0);
    return dt.getTime();
  }
  const dc: Date = new Date(baseNowMs + 4 * 3_600_000);
  dc.setMinutes(0, 0, 0);
  return dc.getTime();
}

/**
 * 书签卡片/列表中统一展示 `#标签` + 备注徽章 + 提醒时间徽章（对齐 Android `BookmarkParsedMetaBadges`）。
 */
@Component
export struct BookmarkParsedMetaBadges {
  @Prop rawBookmarkName: string = '';
  @Prop rawReminderIso: string = '';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;

  private parsedTags(): string[] {
    return parseBookmarkName(this.rawBookmarkName).tags;
  }

  private displayNote(): string {
    const parsed: ParsedBookmarkName = parseBookmarkName(this.rawBookmarkName);
    if (parsed.note.length > 0) {
      return parsed.note;
    }
    if (parsed.tags.length === 0 && this.rawBookmarkName.trim().length > 0) {
      return this.rawBookmarkName.trim();
    }
    return '';
  }

  build() {
    if (this.rawBookmarkName.trim().length > 0 || this.rawReminderIso.trim().length > 0) {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.parsedTags(), (tag: string) => {
          Row() {
            Text('#' + tag)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.activeChipText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .margin({ right: 6, bottom: 4 })
          .borderRadius(6)
          .backgroundColor(this.palette.activeChipBg)
          .alignItems(VerticalAlign.Center)
        }, (tag: string) => 'bm_tag_' + tag)

        if (this.displayNote().length > 0) {
          Row({ space: 4 }) {
            LinDoIcon({ name: 'Bookmark', sizeVp: 11, color: this.palette.brandGold })
            Text(this.displayNote())
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.brandGold)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .margin({ right: 6, bottom: 4 })
          .borderRadius(6)
          .backgroundColor(withHexAlpha(this.palette.brandGold, '1F'))
          .alignItems(VerticalAlign.Center)
        }

        if (this.rawReminderIso.trim().length > 0) {
          Row({ space: 4 }) {
            LinDoIcon({ name: 'HistoryClock', sizeVp: 11, color: this.palette.inkSecondary })
            Text('提醒 ' + formatBookmarkReminderDisplay(this.rawReminderIso))
              .fontSize(11)
              .fontColor(this.palette.inkSecondary)
              .maxLines(1)
          }
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .margin({ right: 6, bottom: 4 })
          .borderRadius(6)
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: 0.5, color: this.palette.hairline })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
    }
  }
}

/**
 * 1:1 复刻 Android `BookmarkEditorDialog`（`#标签` 联想芯片 + 备注 + 5 档提醒预设/自定义日期时间 + 移除/保存）。
 */
@Component
export struct BookmarkEditorDialog {
  @Prop @Watch('onTargetChanged') target: BookmarkEditorTarget = new BookmarkEditorTarget();
  @Prop accountUsername: string = '';
  @Prop knownBookmarkNames: string[] = [];
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop bottomAvoidVp: number = 0;
  @Prop enableAnimations: boolean = true;

  onSaved: (bookmarkId: number, savedName: string, savedReminderIso: string) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onToast: (msg: string) => void = () => {};
  onDismiss: () => void = () => {};

  @State private tags: string[] = [];
  @State private tagDraft: string = '';
  @State private noteText: string = '';
  @State private selectedPreset: string = 'none';
  @State private reminderTargetMs: number = 0;
  @State private showCustomEditor: boolean = false;
  @State private customDateDraft: string = '';
  @State private customTimeDraft: string = '';
  @State private busy: boolean = false;
  @State private errorMsg: string = '';
  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;

  private disposed: boolean = false;
  private lastHydratedKey: string = '';

  aboutToAppear(): void {
    this.disposed = false;
    this.hydrateFromTarget();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private onTargetChanged(): void {
    this.hydrateFromTarget();
  }

  private hydrateFromTarget(): void {
    const key: string = this.target.bookmarkableType + ':' + this.target.bookmarkableId.toString() + ':' +
      this.target.existingBookmarkId.toString() + ':' + this.target.initialName + ':' + this.target.initialReminderAtIso;
    if (key === this.lastHydratedKey) {
      return;
    }
    this.lastHydratedKey = key;
    const parsed: ParsedBookmarkName = parseBookmarkName(this.target.initialName);
    this.tags = parsed.tags.slice();
    this.tagDraft = '';
    this.noteText = parsed.note;
    this.errorMsg = '';
    this.showCustomEditor = false;
    const initRem: string = this.target.initialReminderAtIso.trim();
    const parsedTs: number = initRem.length > 0 ? Date.parse(initRem) : 0;
    if (!Number.isNaN(parsedTs) && parsedTs > 0) {
      this.reminderTargetMs = parsedTs;
      this.selectedPreset = 'custom';
      this.syncCustomDraftsFromTimestamp(parsedTs);
    } else {
      this.reminderTargetMs = 0;
      this.selectedPreset = 'none';
      this.syncCustomDraftsFromTimestamp(computePresetTimestampMs('custom'));
    }
  }

  private syncCustomDraftsFromTimestamp(tsMs: number): void {
    const dt: Date = new Date(tsMs > 0 ? tsMs : computePresetTimestampMs('custom'));
    this.customDateDraft = dt.getFullYear().toString() + '-' + pad2(dt.getMonth() + 1) + '-' + pad2(dt.getDate());
    this.customTimeDraft = pad2(dt.getHours()) + ':' + pad2(dt.getMinutes());
  }

  private applyCustomDateTimeDrafts(): boolean {
    const dateM: RegExpExecArray | null = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(this.customDateDraft.trim());
    const timeM: RegExpExecArray | null = /^(\d{1,2}):(\d{1,2})$/.exec(this.customTimeDraft.trim());
    if (dateM === null || timeM === null) {
      this.errorMsg = '请输入有效日期（YYYY-MM-DD）与时间（HH:mm）';
      return false;
    }
    const year: number = Number(dateM[1]);
    const month: number = Number(dateM[2]);
    const day: number = Number(dateM[3]);
    const hour: number = Number(timeM[1]);
    const minute: number = Number(timeM[2]);
    if (month < 1 || month > 12 || day < 1 || day > 31 || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      this.errorMsg = '自定义提醒日期或时间超出有效范围';
      return false;
    }
    const picked: Date = new Date(year, month - 1, day, hour, minute, 0, 0);
    if (Number.isNaN(picked.getTime())) {
      this.errorMsg = '无法解析自定义提醒时间';
      return false;
    }
    this.errorMsg = '';
    this.reminderTargetMs = picked.getTime();
    this.selectedPreset = 'custom';
    this.syncCustomDraftsFromTimestamp(this.reminderTargetMs);
    this.showCustomEditor = false;
    return true;
  }

  private canRemoveBookmark(): boolean {
    return this.target.existingBookmarkId > 0 || (this.target.isCurrentlyBookmarked && this.target.topicId > 0);
  }

  private dialogTitle(): string {
    const canRemove: boolean = this.canRemoveBookmark();
    if (canRemove && (this.target.isTopicLevel || this.target.postNumber <= 1)) {
      return '编辑书签';
    }
    if (canRemove) {
      return '编辑 #' + this.target.postNumber.toString() + ' 楼书签';
    }
    if (this.target.isTopicLevel || this.target.postNumber <= 1) {
      return '添加书签';
    }
    return '收藏 #' + this.target.postNumber.toString() + ' 楼';
  }

  private suggestedTags(): string[] {
    return BookmarkTagHistoryStore.suggestTags(
      this.accountUsername,
      this.knownBookmarkNames,
      this.tags,
      this.tagDraft,
      10
    );
  }

  private commitTagTokens(raw: string): void {
    const parts: string[] = splitBookmarkTagTokens(raw);
    if (parts.length === 0) {
      this.tagDraft = '';
      return;
    }
    const next: string[] = this.tags.slice();
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < next.length; i++) {
      seen.add(next[i].toLowerCase());
    }
    for (let i = 0; i < parts.length; i++) {
      if (next.length >= MAX_BOOKMARK_TAGS) {
        break;
      }
      const lower: string = parts[i].toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        next.push(parts[i]);
      }
    }
    this.tags = next;
    this.tagDraft = '';
  }

  private removeTag(tag: string): void {
    const next: string[] = [];
    for (let i = 0; i < this.tags.length; i++) {
      if (this.tags[i] !== tag) {
        next.push(this.tags[i]);
      }
    }
    this.tags = next;
  }

  private isPresetSelected(key: string): boolean {
    if (key === 'none') {
      return this.reminderTargetMs <= 0;
    }
    return this.selectedPreset === key && this.reminderTargetMs > 0;
  }

  private async handleSave(): Promise<void> {
    if (this.busy) {
      return;
    }
    if (this.showCustomEditor && !this.applyCustomDateTimeDrafts()) {
      return;
    }
    inputMethod.getController().stopInputSession().catch(() => {});
    this.busy = true;
    this.errorMsg = '';

    const mergedTags: string[] = this.tags.slice();
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < mergedTags.length; i++) {
      seen.add(mergedTags[i].toLowerCase());
    }
    const pending: string[] = splitBookmarkTagTokens(this.tagDraft);
    for (let i = 0; i < pending.length; i++) {
      if (mergedTags.length >= MAX_BOOKMARK_TAGS) {
        break;
      }
      const lower: string = pending[i].toLowerCase();
      if (!seen.has(lower)) {
        seen.add(lower);
        mergedTags.push(pending[i]);
      }
    }

    const fullName: string = serializeBookmarkName(mergedTags, this.noteText);
    const reminderIso: string = this.reminderTargetMs > 0 ? new Date(this.reminderTargetMs).toISOString() : '';
    const res: ApiResult<number> = await DiscourseClient.saveBookmarkWithReminder(
      this.target.bookmarkableId,
      fullName,
      reminderIso,
      this.target.existingBookmarkId,
      this.target.bookmarkableType,
      this.target.isTopicLevel ? this.target.topicId : 0
    );
    if (this.disposed) {
      return;
    }
    this.busy = false;
    if (res.ok && res.data !== null && res.data > 0) {
      if (mergedTags.length > 0) {
        BookmarkTagHistoryStore.recordTags(this.accountUsername, mergedTags);
      }
      this.onToast(reminderIso.length > 0 ? '已保存书签与提醒' : '已保存书签');
      this.onSaved(res.data, fullName, reminderIso);
      this.onDismiss();
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorMsg = res.errorMessage.length > 0 ? res.errorMessage : '保存书签失败，请稍后重试';
    }
  }

  private async handleRemove(): Promise<void> {
    if (this.busy || !this.canRemoveBookmark()) {
      return;
    }
    inputMethod.getController().stopInputSession().catch(() => {});
    this.busy = true;
    this.errorMsg = '';

    let ok: boolean = false;
    let challengeReq: boolean = false;
    let errText: string = '';

    if (this.target.existingBookmarkId > 0) {
      const delRes: ApiResult<number> = await DiscourseClient.togglePostBookmark(
        this.target.bookmarkableId,
        this.target.existingBookmarkId
      );
      ok = delRes.ok;
      challengeReq = delRes.challengeRequired;
      errText = delRes.errorMessage;
    } else if (this.target.topicId > 0) {
      const topRes: ApiResult<boolean> = await DiscourseClient.toggleTopicBookmark(
        this.target.topicId,
        true,
        this.target.bookmarkableType === 'Post' ? this.target.bookmarkableId : 0,
        this.target.existingBookmarkId
      );
      ok = topRes.ok;
      challengeReq = topRes.challengeRequired;
      errText = topRes.errorMessage;
    }

    if (this.disposed) {
      return;
    }
    this.busy = false;
    if (ok) {
      this.onToast('已移除书签');
      this.onSaved(0, '', '');
      this.onDismiss();
    } else if (challengeReq) {
      this.onChallengeRequired();
    } else {
      this.errorMsg = errText.length > 0 ? errText : '移除书签失败';
    }
  }

  private dialogTransition(): TransitionEffect {
    if (!this.enableAnimations) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.95, y: 0.95 }))
        .animation({ duration: 190, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.97, y: 0.97 }))
        .animation({ duration: 140, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#73000000')
        .onClick(() => {
          if (!this.busy) {
            this.onDismiss();
          }
        })

      Scroll() {
        Column({ space: 12 }) {
          Row() {
            Text(this.dialogTitle())
              .fontSize(15.5)
              .fontWeight(600)
              .fontColor(this.palette.inkPrimary)
              .layoutWeight(1)
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Close', sizeVp: 16, color: this.palette.inkSecondary })
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .onClick(() => {
              if (!this.busy) {
                this.onDismiss();
              }
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 1. 标签输入与历史联想区
          Column({ space: 6 }) {
            Text('标签（选填，空格或逗号分隔）')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            if (this.tags.length > 0) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.tags, (tag: string) => {
                  Row({ space: 4 }) {
                    Text('#' + tag)
                      .fontSize(11.8)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.activeChipText)
                    Text('×')
                      .fontSize(12)
                      .fontColor(withHexAlpha(this.palette.activeChipText, 'C7'))
                  }
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(14)
                  .backgroundColor(this.palette.activeChipBg)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    if (!this.busy) {
                      this.removeTag(tag);
                    }
                  })
                }, (tag: string) => 'sel_tag_' + tag)
              }
              .width('100%')
            }

            Row({ space: 8 }) {
              TextInput({ placeholder: '如：配置 教程 待跟进', text: this.tagDraft })
                .fontSize(13)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.palette.inkTertiary)
                .backgroundColor(this.palette.subtleSurface)
                .border({ width: 0.5, color: this.palette.hairline })
                .borderRadius(10)
                .height(38)
                .padding({ left: 11, right: 11 })
                .layoutWeight(1)
                .enabled(!this.busy && this.tags.length < MAX_BOOKMARK_TAGS)
                .onChange((val: string) => {
                  if (val.endsWith(' ') || val.endsWith(',') || val.endsWith('，') || val.endsWith('\n')) {
                    this.commitTagTokens(val);
                  } else {
                    this.tagDraft = val;
                  }
                })
                .onSubmit(() => {
                  this.commitTagTokens(this.tagDraft);
                })

              if (this.tagDraft.trim().length > 0) {
                Text('添加')
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(this.palette.brandGold)
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .onClick(() => {
                    if (!this.busy) {
                      this.commitTagTokens(this.tagDraft);
                    }
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.suggestedTags().length > 0) {
              Flex({ wrap: FlexWrap.Wrap }) {
                Text('常用：')
                  .fontSize(11.5)
                  .fontColor(this.palette.inkTertiary)
                  .margin({ top: 4, right: 4, bottom: 4 })
                ForEach(this.suggestedTags(), (sug: string) => {
                  Row() {
                    Text('#' + sug)
                      .fontSize(11.5)
                      .fontColor(this.palette.inkSecondary)
                  }
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .margin({ right: 6, bottom: 5 })
                  .borderRadius(12)
                  .backgroundColor(this.palette.subtleSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .onClick(() => {
                    if (!this.busy) {
                      this.commitTagTokens(sug);
                    }
                  })
                }, (sug: string) => 'sug_tag_' + sug)
              }
              .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          // 2. 备注输入区
          Column({ space: 6 }) {
            Text('备注（选填）')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            TextInput({ placeholder: '例如：周末复现配置、等作者更新…', text: this.noteText })
              .fontSize(13)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: 0.5, color: this.palette.hairline })
              .borderRadius(10)
              .height(38)
              .padding({ left: 11, right: 11 })
              .enabled(!this.busy)
              .onChange((val: string) => {
                this.noteText = val;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          // 3. 提醒时间预设与自定义时间输入
          Column({ space: 8 }) {
            Text('提醒时间')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(BOOKMARK_REMINDER_PRESETS, (preset: BookmarkPresetDef) => {
                Row() {
                  Text(preset.label)
                    .fontSize(12)
                    .fontWeight(this.isPresetSelected(preset.key) ? 600 : FontWeight.Normal)
                    .fontColor(this.isPresetSelected(preset.key) ? this.palette.activeChipText : this.palette.inkSecondary)
                    .maxLines(1)
                }
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(16)
                .backgroundColor(this.isPresetSelected(preset.key) ? this.palette.activeChipBg : this.palette.subtleSurface)
                .border({
                  width: this.isPresetSelected(preset.key) ? 0.8 : 0.5,
                  color: this.isPresetSelected(preset.key) ? this.palette.brandGold : this.palette.hairline
                })
                .onClick(() => {
                  if (this.busy) {
                    return;
                  }
                  this.selectedPreset = preset.key;
                  if (preset.key === 'none') {
                    this.reminderTargetMs = 0;
                    this.showCustomEditor = false;
                  } else if (preset.key === 'custom') {
                    if (this.reminderTargetMs <= 0) {
                      this.reminderTargetMs = computePresetTimestampMs('custom');
                    }
                    this.syncCustomDraftsFromTimestamp(this.reminderTargetMs);
                    this.showCustomEditor = true;
                  } else {
                    this.reminderTargetMs = computePresetTimestampMs(preset.key);
                    this.syncCustomDraftsFromTimestamp(this.reminderTargetMs);
                    this.showCustomEditor = false;
                  }
                })
              }, (preset: BookmarkPresetDef) => preset.key + '_' + (this.isPresetSelected(preset.key) ? '1' : '0'))
            }
            .width('100%')

            if (this.reminderTargetMs > 0) {
              Row({ space: 8 }) {
                LinDoIcon({ name: 'HistoryClock', sizeVp: 14, color: this.palette.brandGold })
                Text('将于 ' + formatBookmarkReminderDisplay(new Date(this.reminderTargetMs).toISOString()) + ' 提醒')
                  .fontSize(12.5)
                  .fontColor(this.palette.inkPrimary)
                  .layoutWeight(1)
                Text(this.showCustomEditor ? '收起' : '修改')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.brandGold)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .border({ width: 0.5, color: this.palette.hairline })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                if (!this.busy) {
                  this.selectedPreset = 'custom';
                  this.syncCustomDraftsFromTimestamp(this.reminderTargetMs);
                  this.showCustomEditor = !this.showCustomEditor;
                }
              })
            }

            if (this.showCustomEditor) {
              Row({ space: 8 }) {
                TextInput({ placeholder: 'YYYY-MM-DD', text: this.customDateDraft })
                  .fontSize(12.5)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(this.palette.subtleSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .borderRadius(8)
                  .height(36)
                  .padding({ left: 10, right: 10 })
                  .layoutWeight(3)
                  .enabled(!this.busy)
                  .onChange((val: string) => {
                    this.customDateDraft = val;
                  })

                TextInput({ placeholder: 'HH:mm', text: this.customTimeDraft })
                  .fontSize(12.5)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(this.palette.subtleSurface)
                  .border({ width: 0.5, color: this.palette.hairline })
                  .borderRadius(8)
                  .height(36)
                  .padding({ left: 10, right: 10 })
                  .layoutWeight(2)
                  .enabled(!this.busy)
                  .onChange((val: string) => {
                    this.customTimeDraft = val;
                  })

                Text('确定')
                  .fontSize(12.5)
                  .fontWeight(600)
                  .fontColor(this.palette.brandGold)
                  .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.applyCustomDateTimeDrafts();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          if (this.errorMsg.length > 0) {
            Text(this.errorMsg)
              .fontSize(12)
              .fontColor('#EF4444')
              .width('100%')
          }

          Row({ space: 8 }) {
            if (this.canRemoveBookmark()) {
              Text('移除书签')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#EF4444')
                .padding({ left: 6, right: 6, top: 8, bottom: 8 })
                .onClick(() => {
                  this.handleRemove();
                })
            }

            Blank()

            Text('取消')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.inkSecondary)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .onClick(() => {
                if (!this.busy) {
                  this.onDismiss();
                }
              })

            Button(this.busy ? '保存中…' : '保存书签')
              .type(ButtonType.Normal)
              .height(38)
              .padding({ left: 16, right: 16 })
              .borderRadius(10)
              .backgroundColor(this.palette.brandGold)
              .fontColor(this.palette.onAccent)
              .fontSize(13)
              .fontWeight(600)
              .enabled(!this.busy)
              .onClick(() => {
                this.handleSave();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
      }
      .width('92%')
      .constraintSize({ maxWidth: 460, maxHeight: '86%' })
      .padding(16)
      .margin({ bottom: this.keyboardHeightVp > 0 ? 8 : 0 })
      .borderRadius(16)
      .backgroundColor(this.palette.cardSurface)
      .border({ width: 0.5, color: this.palette.hairline })
      .shadow({ radius: 22, color: '#38000000', offsetX: 0, offsetY: 8 })
      .friction(HARMONY_LIST_FRICTION)
      .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
      .transition(this.dialogTransition())
    }
    .width('100%')
    .height('100%')
  }
}
