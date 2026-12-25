// @contract
// Owned state:    composer draft/preview/image/mention state
// Inputs/Events:  ComposerOverlay props
// Forbidden:      auto-retrying unconfirmed post submissions
// Log tag:        [harmony.composer]
// Targeted test:  node scripts/test-harmony-static-gates.mjs

import { KeyboardAvoidMode } from '@kit.ArkUI';
import { ChatToolSheet } from '../ui/ChatComposerToolsSheet';
import { fileIo } from '@kit.CoreFileKit';
import { inputMethod } from '@kit.IMEKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import {
  hasUnfinishedUploadPlaceholder,
  MarkdownUploadController,
  stripUnfinishedUploadPlaceholders,
  UPLOAD_ABORT_CONFIRM_BUTTON,
  UPLOAD_ABORT_CONFIRM_DETAIL,
  UPLOAD_ABORT_CONFIRM_TITLE,
  UPLOAD_ABORT_WAIT_BUTTON,
  UPLOAD_IN_PROGRESS_SUBMIT_BLOCK_HINT
} from '../core/compose/ComposerUploadGuard';
import { ForumComposerMarkup } from '../core/compose/ForumComposerMarkup';
import { LinDoCopy } from '../core/copy/LinDoCopy';
import { DiagnosticLogger } from '../core/diagnostics/DiagnosticLogger';
import { LindoCoreBridge } from '../core/network/LindoCoreBridge';
import {
  CategoryMeta,
  CloudDraftItem,
  PostItem,
  stripHtmlToPlainText,
  TopicUser
} from '../core/model/LinuxDoModels';
import { ArkWebApiBridge } from '../core/network/ArkWebApiBridge';
import { ApiResult, DiscourseClient, TagChoices, DraftLookup, RawPostEditSnapshot, UploadMediaResult } from '../core/network/DiscourseClient';
import { buildDiscourseQuote } from '../core/render/PostPreviewText';
import { LinuxDoEmojiCatalog, LinuxDoEmojiItem } from '../core/site/LinuxDoEmojiCatalog';
import { LinuxDoSiteRules } from '../core/site/LinuxDoSiteRules';
import { LocalDraftEntry, SessionStore } from '../core/storage/SessionStore';
import {
  APP_STORAGE_KEYBOARD_HEIGHT_VP,
  BackNavigationBridge,
  HARMONY_LIST_FLING_SPEED_LIMIT,
  HARMONY_LIST_FRICTION
} from '../ui/layout/LayoutMetrics';
import {
  DEFAULT_LIGHT_PALETTE,
  LinDoPalette,
  normalizeAbsoluteLinuxDoUrl,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
  TagVisualSpec
} from '../core/theme/LinDoPalette';
import {
  ComposerCategoryPickerSheet,
  ComposerCodeLangSheet,
  ComposerEmojiPickerSheet,
  ComposerLinkPickerSheet,
  ComposerTagPickerSheet,
  ComposerToolsSheet
} from '../ui/ComposerPickers';
import { LinDoIcon } from './LinDoIcon';
import { SmartAvatar } from '../ui/components/SmartAvatarAndBadges';
import { LinDoEmptyState, LinDoLoadingIndicator, LinDoMascot } from '../ui/LinDoMascot';
import { EchImage } from './EchImage';
import { PostRichContent } from './PostRichContent';

export type ComposerMode = 'new_topic' | 'reply' | 'edit' | 'new_pm';

class UploadedImageEntry {
  shortUrl: string;
  previewUrl: string;
  alt: string;
  width: number;
  height: number;
  scalePct: number;

  constructor(shortUrl: string, previewUrl: string, alt: string, width: number, height: number, scalePct: number = 100) {
    this.shortUrl = shortUrl;
    this.previewUrl = previewUrl;
    this.alt = alt;
    this.width = width;
    this.height = height;
    this.scalePct = scalePct;
  }

  buildMarkdownTag(): string {
    const cleanAlt: string = this.alt.trim().length > 0 ? this.alt.trim() : 'image';
    const hasDims: boolean = this.width > 0 && this.height > 0;
    let meta: string = '';
    if (hasDims && this.scalePct < 100) {
      meta = this.width.toString() + 'x' + this.height.toString() + ', ' + this.scalePct.toString() + '%';
    } else if (hasDims) {
      meta = this.width.toString() + 'x' + this.height.toString();
    } else if (this.scalePct < 100) {
      meta = this.scalePct.toString() + '%';
    }
    return '![' + cleanAlt + (meta.length > 0 ? ('|' + meta) : '') + '](' + this.shortUrl + ')';
  }
}

/**
 * 1:1 复刻 Android `ComposerSheet.kt` + `LinDoMarkdownWorkbench`：
 * - 0vp 圆角全屏工作区 + `52vp` 顶栏（`ArrowLeft` 草稿/修改挽留弹窗、`Eye`/`Edit` 预览切换、仅图标 `Send`/`Check`）；
 * - 发帖字段区：无边框版块选择（含受限锁标识） + `0.5×15vp` 发丝竖线 + 官方标签图标行 + `17.5fp Bold` 无边框标题框 + 提交校验高亮；
 * - 行内 `@提及` & `:emoji:` 自动补全条 + 私信收件人 Chips + 抽奖发帖积分确认 + 8 键工作台 + 6 枚原生子工作表（含站内帖/外链选择器）。
 */
@Component
export struct ComposerOverlay {
  @Prop canUseTemplates: boolean = false;
  @State private showTemplates: boolean = false;
  @Prop mode: ComposerMode = 'reply';
  @Prop palette: LinDoPalette = DEFAULT_LIGHT_PALETTE;
  @Prop fontScale: number = 1.0;
  @Prop topAvoidVp: number = 0;
  @Prop bottomAvoidVp: number = 0;
  @Prop currentUsername: string = '';
  @Prop categories: CategoryMeta[] = [];
  @Prop topicId: number = 0;
  @Prop replyToPostNumber: number = 0;
  @Prop replyToUsername: string = '';
  @Prop initialQuote: string = '';
  @Prop editPostId: number = 0;
  @Prop initialRaw: string = '';
  @Prop initialTitle: string = '';
  @Prop initialCategoryId: number = 0;
  @Prop initialTags: string[] = [];
  @Prop initialRecipients: string = '';
  @Prop initialDraftKey: string = '';
  @Prop opUsername: string = '';
  @Prop opCookedHtml: string = '';
  @Prop enableAnimations: boolean = true;

  onClose: () => void = () => {};
  onSubmittedTopic: (newTopicId: number) => void = () => {};
  onSubmittedReplyOrEdit: (topicId: number, postNumber: number, submittedPost?: PostItem | null) => void = () => {};
  onChallengeRequired: () => void = () => {};
  onToast: (msg: string) => void = () => {};

  @StorageProp(APP_STORAGE_KEYBOARD_HEIGHT_VP) private keyboardHeightVp: number = 0;

  @State private titleText: string = '';
  @State private rawText: string = '';
  @State private editReason: string = '';
  @State private selectedCategoryId: number = 0;
  @State private selectedTags: string[] = [];
  @State private recipientsText: string = '';
  @State private uploadedImages: UploadedImageEntry[] = [];

  @State private previewMode: boolean = false;
  @State private loadingInitial: boolean = false;
  @State private uploadingImage: boolean = false;
  @State private submitting: boolean = false;
  @State private submitAttempted: boolean = false;
  @State private replyContextExpanded: boolean = false;
  @State private errorBanner: string = '';

  // 子面板与搜索建议
  @State private showCategorySheet: boolean = false;
  @State private showTagSheet: boolean = false;
  @State private tagSearchText: string = '';
  @State private tagRules: TagChoices | null = null;
  @State private tagHint: string = '';
  @State private canCreateTag: boolean = false;
  @State private tagMax: number = 5;
  @State private tagSuggestions: string[] = [];
  @State private tagLoading: boolean = false;

  @State private showMentionPanel: boolean = false;
  @State private mentionSearchText: string = '';
  @State private mentionUsers: TopicUser[] = [];
  @State private mentionTargetRecipients: boolean = false;

  // 行内 @提及 与 :emoji 自动补全状态
  @State private inlineMentionQuery: string = '';
  @State private inlineMentionUsers: TopicUser[] = [];
  @State private inlineEmojiQuery: string = '';
  @State private inlineEmojiMatches: LinuxDoEmojiItem[] = [];

  @State private showLinkSheet: boolean = false;
  @State private showEmojiSheet: boolean = false;
  @State private showCodeLangSheet: boolean = false;
  @State private showToolsSheet: boolean = false;
  @State private showDiscardDraftDialog: boolean = false;
  @State private showDiscardEditDialog: boolean = false;
  @State private showUploadAbortDialog: boolean = false;
  @State private showLotteryCostDialog: boolean = false;
  @State private canUndo: boolean = false;
  @State private canRedo: boolean = false;
  @State private storedAnimationsEnabled: boolean = true;
  @State private resolvedEditPostNumber: number = 0;

  private rawUndoStack: string[] = [];
  private rawRedoStack: string[] = [];
  private suppressUndoPush: boolean = false;
  private draftTimerId: number = -1;
  private lastCoreTypingNotifyMs: number = 0;
  private mentionTimerId: number = -1;
  private inlineMentionTimerId: number = -1;
  private tagSearchTimerId: number = -1;
  private activeDraftKey: string = '';
  private baselineRaw: string = '';
  private baselineTitle: string = '';
  private baselineCategoryId: number = 0;
  private baselineTags: string[] = [];
  private previousAutoTemplate: string = '';
  private backInterceptorId: number = -1;
  private disposed: boolean = false;
  private draftSuppressed: boolean = false;
  private editMetaSavedPartially: boolean = false;
  private mentionSearchSeq: number = 0;
  private inlineMentionSearchSeq: number = 0;
  private tagSearchSeq: number = 0;
  private editorGeneration: number = -1;
  private cloudTimer: number = -1;
  private cloudSequence: number = -1;
  private cloudMatches: boolean = false;
  private cloudDirty: boolean = false;
  private cloudBusy: boolean = false;
  private cloudSaveInFlight: Promise<ApiResult<number>> | null = null;
  private cloudLocalOnly: boolean = false;
  private draftOwner: string = '';
  private cloudRevision: number = 0;
  @State private cloudConflict: CloudDraftItem | null = null;
  private selectionStart: number = -1;
  private selectionEnd: number = -1;
  private uploadController: MarkdownUploadController = new MarkdownUploadController();

  aboutToAppear(): void {
    this.disposed = false;
    this.draftSuppressed = false;
    this.editMetaSavedPartially = false;
    const openPayload: Record<string, Object> = {};
    openPayload['composerOpen'] = true;
    LindoCoreBridge.notifyCoreUiActivity(JSON.stringify(openPayload));
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_kbModeErr) {
      // ignore in headless previewer/test contexts
    }
    this.resolvedEditPostNumber = this.replyToPostNumber;
    this.storedAnimationsEnabled = SessionStore.loadPreferences().enableAnimations;
    this.uploadController.onStripAndReset = () => {
      const cleaned: string = stripUnfinishedUploadPlaceholders(this.rawText);
      if (cleaned !== this.rawText) {
        this.rawText = cleaned;
      }
      this.uploadingImage = false;
    };
    this.editorGeneration = ArkWebApiBridge.shared().getSessionGen();
    this.draftOwner = this.currentUsername;
    this.initComposerState();
    if (this.canSyncDraft()) {
      this.syncCloudDraft();
    }
    this.backInterceptorId = BackNavigationBridge.register(() => {
      return this.handleSystemBackPress();
    }, 70);
  }

  private animEnabled(): boolean {
    return this.enableAnimations && this.storedAnimationsEnabled;
  }

  private barRevealTransition(fromTop: boolean): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    const offsetY: number = fromTop ? -8 : 8;
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: offsetY }))
        .animation({ duration: 170, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: offsetY }))
        .animation({ duration: 120, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  private scrimTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut });
  }

  private dialogCardTransition(): TransitionEffect {
    if (!this.animEnabled()) {
      return TransitionEffect.IDENTITY.animation({ duration: 0 });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: 180, curve: Curve.FastOutSlowIn }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
        .animation({ duration: 140, curve: Curve.EaseIn })
    ).combine(TransitionEffect.IDENTITY);
  }

  aboutToDisappear(): void {
    const closePayload: Record<string, Object> = {};
    closePayload['composerOpen'] = false;
    closePayload['typingActive'] = false;
    closePayload['imeComposing'] = false;
    LindoCoreBridge.notifyCoreUiActivity(JSON.stringify(closePayload));
    if (this.draftTimerId >= 0 && !this.draftSuppressed) {
      this.writeDraftNow();
    }
    this.disposed = true;
    this.cancelCloudTimer();
    this.uploadController.onStripAndReset = null;
    this.uploadController.abortAll();
    this.mentionSearchSeq += 1;
    this.inlineMentionSearchSeq += 1;
    this.tagSearchSeq += 1;
    BackNavigationBridge.unregister(this.backInterceptorId);
    this.backInterceptorId = -1;
    this.dismissKeyboard();
    if (this.draftTimerId >= 0) {
      clearTimeout(this.draftTimerId);
      this.draftTimerId = -1;
    }
    if (this.mentionTimerId >= 0) {
      clearTimeout(this.mentionTimerId);
      this.mentionTimerId = -1;
    }
    if (this.inlineMentionTimerId >= 0) {
      clearTimeout(this.inlineMentionTimerId);
      this.inlineMentionTimerId = -1;
    }
    if (this.tagSearchTimerId >= 0) {
      clearTimeout(this.tagSearchTimerId);
      this.tagSearchTimerId = -1;
    }
  }

  private cancelPendingDraftWrite(suppress: boolean = false): void {
    if (this.draftTimerId >= 0) {
      clearTimeout(this.draftTimerId);
      this.draftTimerId = -1;
    }
    if (suppress) {
      this.draftSuppressed = true;
    }
  }

  private deleteActiveDrafts(): void {
    if (this.activeDraftKey.length > 0) {
      SessionStore.deleteDraft(this.draftOwner, this.activeDraftKey);
    }
    if (this.mode === 'reply' && this.topicId > 0 && this.replyToPostNumber > 0) {
      const legacyKey: string = 'topic_' + this.topicId.toString() + '_r_' + this.replyToPostNumber.toString();
      if (legacyKey !== this.activeDraftKey) {
        SessionStore.deleteDraft(this.draftOwner, legacyKey);
      }
    }
  }

  private applyRawWithHistory(nextVal: string, recordUndo: boolean = true): void {
    if (recordUndo && !this.suppressUndoPush && nextVal !== this.rawText) {
      this.rawUndoStack.push(this.rawText);
      if (this.rawUndoStack.length > 40) {
        this.rawUndoStack.shift();
      }
      this.rawRedoStack = [];
    }
    this.rawText = nextVal;
    this.canUndo = this.rawUndoStack.length > 0;
    this.canRedo = this.rawRedoStack.length > 0;
    this.detectInlineCompletions(nextVal);
    this.scheduleSaveDraft();
    this.notifyTypingActivityThrottled();
  }

  private notifyTypingActivityThrottled(): void {
    const nowTypingMs: number = Date.now();
    if (nowTypingMs - this.lastCoreTypingNotifyMs >= 500) {
      this.lastCoreTypingNotifyMs = nowTypingMs;
      const actPayload: Record<string, Object> = {};
      actPayload['composerOpen'] = true;
      actPayload['typingActive'] = true;
      actPayload['typingAtMs'] = nowTypingMs;
      LindoCoreBridge.notifyCoreUiActivity(JSON.stringify(actPayload));
    }
  }

  private detectInlineCompletions(text: string): void {
    // 1. 行内 @username 自动补全检测
    const mentionMatch: RegExpExecArray | null = /(?:^|[^A-Za-z0-9._%+-@＠])[@＠]([A-Za-z0-9_.\u4e00-\u9fa5-]{1,24})$/.exec(text);
    if (mentionMatch !== null) {
      const q: string = (mentionMatch[1] ?? '').trim();
      if (q !== this.inlineMentionQuery) {
        this.inlineMentionQuery = q;
        this.triggerInlineMentionSearch(q);
      }
    } else if (this.inlineMentionQuery.length > 0 || this.inlineMentionUsers.length > 0) {
      this.inlineMentionQuery = '';
      this.inlineMentionUsers = [];
      if (this.inlineMentionTimerId >= 0) {
        clearTimeout(this.inlineMentionTimerId);
        this.inlineMentionTimerId = -1;
      }
    }

    // 2. 行内 :emoji 自动补全检测（兼容紧跟中文标点或汉字后输入 :emoji）
    const emojiMatch: RegExpExecArray | null = /(?:^|[\s\u4e00-\u9fa5，。！？、；：（【“”‘’]):([a-zA-Z0-9_+\-]{1,24})$/.exec(text);
    if (emojiMatch !== null) {
      const eq: string = (emojiMatch[1] ?? '').trim();
      if (eq !== this.inlineEmojiQuery) {
        this.inlineEmojiQuery = eq;
        this.inlineEmojiMatches = eq.length > 0 ? LinuxDoEmojiCatalog.searchEmojis(eq).slice(0, 10) : [];
      }
    } else if (this.inlineEmojiQuery.length > 0 || this.inlineEmojiMatches.length > 0) {
      this.inlineEmojiQuery = '';
      this.inlineEmojiMatches = [];
    }
  }

  private triggerInlineMentionSearch(term: string): void {
    if (this.inlineMentionTimerId >= 0) {
      clearTimeout(this.inlineMentionTimerId);
    }
    const reqSeq: number = ++this.inlineMentionSearchSeq;
    if (term.length === 0) {
      this.inlineMentionUsers = [];
      return;
    }
    this.inlineMentionTimerId = setTimeout(async () => {
      this.inlineMentionTimerId = -1;
      const list: TopicUser[] = await DiscourseClient.searchMentionUsers(term);
      if (!this.disposed && reqSeq === this.inlineMentionSearchSeq && this.inlineMentionQuery === term) {
        this.inlineMentionUsers = list.slice(0, 8);
      }
    }, 200);
  }

  private applyInlineMentionSelection(username: string): void {
    const replaced: string = this.rawText.replace(/([@＠])[A-Za-z0-9_.\u4e00-\u9fa5-]{1,24}$/, '@' + username + ' ');
    this.inlineMentionQuery = '';
    this.inlineMentionUsers = [];
    this.applyRawWithHistory(replaced);
  }

  private applyInlineEmojiSelection(item: LinuxDoEmojiItem): void {
    const useUni: boolean = item.unicode.length > 0 && !LinuxDoEmojiCatalog.isCustomImageEmoji(item.shortcode);
    const token: string = (useUni ? item.unicode : item.markdownCode()) + ' ';
    const replaced: string = this.rawText.replace(/:[a-zA-Z0-9_+\-]{1,24}$/, token);
    this.inlineEmojiQuery = '';
    this.inlineEmojiMatches = [];
    this.applyRawWithHistory(replaced);
  }

  private performUndo(): void {
    if (this.rawUndoStack.length === 0) {
      return;
    }
    this.rawRedoStack.push(this.rawText);
    const prev: string = this.rawUndoStack.pop() as string;
    this.suppressUndoPush = true;
    this.rawText = prev;
    this.suppressUndoPush = false;
    this.canUndo = this.rawUndoStack.length > 0;
    this.canRedo = this.rawRedoStack.length > 0;
    this.detectInlineCompletions(prev);
    this.scheduleSaveDraft();
  }

  private performRedo(): void {
    if (this.rawRedoStack.length === 0) {
      return;
    }
    this.rawUndoStack.push(this.rawText);
    const next: string = this.rawRedoStack.pop() as string;
    this.suppressUndoPush = true;
    this.rawText = next;
    this.suppressUndoPush = false;
    this.canUndo = this.rawUndoStack.length > 0;
    this.canRedo = this.rawRedoStack.length > 0;
    this.detectInlineCompletions(next);
    this.scheduleSaveDraft();
  }

  private initComposerState(): void {
    this.titleText = this.initialTitle;
    this.baselineTitle = this.initialTitle;
    this.selectedCategoryId = this.initialCategoryId;
    this.selectedTags = this.initialTags.slice();
    this.recipientsText = this.initialRecipients;
    this.baselineCategoryId = this.initialCategoryId;
    this.baselineTags = this.initialTags.slice();

    if (this.mode === 'edit' && this.editPostId > 0) {
      this.resolvedEditPostNumber = this.replyToPostNumber;
      const hasDraftRaw: boolean = this.initialRaw.length > 0;
      if (hasDraftRaw) {
        this.rawText = this.initialRaw;
        this.baselineRaw = '';
      }
      this.loadEditRaw(hasDraftRaw);
      return;
    }

    if (this.initialDraftKey.trim().length > 0) {
      this.activeDraftKey = this.initialDraftKey.trim();
    } else if (this.mode === 'new_topic') {
      this.activeDraftKey = 'new_topic';
    } else if (this.mode === 'new_pm') {
      this.activeDraftKey = 'new_pm';
    } else {
      this.activeDraftKey = 'topic_' + this.topicId.toString();
    }

    if (this.initialRaw.length > 0) {
      this.rawText = this.initialRaw;
    }

    let existing: LocalDraftEntry | null = SessionStore.getDraft(this.draftOwner, this.activeDraftKey);
    if (existing === null && this.mode === 'reply' && this.topicId > 0 && this.replyToPostNumber > 0) {
      existing = SessionStore.getDraft(
        this.draftOwner,
        'topic_' + this.topicId.toString() + '_r_' + this.replyToPostNumber.toString()
      );
    }
    if (existing !== null) {
      if (this.titleText.length === 0 && existing.title.length > 0) {
        this.titleText = existing.title;
      }
      if (this.rawText.length === 0 && existing.raw.length > 0) {
        this.rawText = stripUnfinishedUploadPlaceholders(existing.raw);
      }
      if (this.selectedCategoryId <= 0 && existing.categoryId > 0) {
        this.selectedCategoryId = existing.categoryId;
      }
      if (this.selectedTags.length === 0 && existing.tags.length > 0) {
        this.selectedTags = existing.tags.slice();
      }
      if (this.recipientsText.length === 0 && existing.recipients.length > 0) {
        this.recipientsText = existing.recipients;
      }
    }

    const qTrim: string = this.initialQuote.trim();
    if (qTrim.length > 0 && !this.rawText.includes(qTrim)) {
      const alreadyQuoted: boolean = /^\[quote(?:=|\])/i.test(qTrim);
      if (alreadyQuoted) {
        this.rawText = qTrim + '\n\n' + this.rawText;
      } else {
        const authorLabel: string = this.replyToUsername.length > 0 ? this.replyToUsername : 'user';
        const quoteBlock: string = '[quote="' + authorLabel + ', post:' + this.replyToPostNumber.toString() +
          ', topic:' + this.topicId.toString() + '"]\n' + qTrim + '\n[/quote]\n\n';
        this.rawText = quoteBlock + this.rawText;
      }
    }

    if (this.mode === 'new_topic' && this.selectedCategoryId <= 0 && this.categories.length > 0) {
      for (let i = 0; i < this.categories.length; i++) {
        if (!this.categories[i].readRestricted) {
          this.selectedCategoryId = this.categories[i].id;
          break;
        }
      }
    }
    if (this.mode === 'new_topic' && this.selectedCategoryId > 0) {
      this.applyCategoryTemplateIfEligible(this.selectedCategoryId);
    }

    this.baselineRaw = this.rawText;
    this.baselineTitle = this.titleText;
  }

  private findCategoryById(catId: number): CategoryMeta | null {
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].id === catId) {
        return this.categories[i];
      }
      for (let j = 0; j < this.categories[i].subcategories.length; j++) {
        if (this.categories[i].subcategories[j].id === catId) {
          return this.categories[i].subcategories[j];
        }
      }
    }
    return DiscourseClient.getCategoryById(catId) ?? null;
  }

  private applyCategoryTemplateIfEligible(catId: number): void {
    if (this.mode !== 'new_topic') {
      return;
    }
    const cat: CategoryMeta | null = this.findCategoryById(catId);
    const tpl: string = cat !== null ? cat.topicTemplate.trim() : '';
    const curTrim: string = this.rawText.trim();
    if (curTrim.length === 0 || (this.previousAutoTemplate.length > 0 && curTrim === this.previousAutoTemplate.trim())) {
      this.rawText = tpl.length > 0 ? (tpl + '\n') : '';
      this.previousAutoTemplate = tpl;
    }
  }

  private async loadEditRaw(preserveDraftRaw: boolean = false): Promise<void> {
    this.loadingInitial = true;
    const res: ApiResult<RawPostEditSnapshot> = await DiscourseClient.fetchRawPostForEdit(
      this.editPostId,
      this.topicId,
      this.replyToPostNumber
    );
    if (this.disposed) {
      return;
    }
    this.loadingInitial = false;
    if (res.ok && res.data !== null) {
      if (res.data.postNumber > 0) {
        this.resolvedEditPostNumber = res.data.postNumber;
      }
      this.baselineRaw = res.data.raw;
      if (!preserveDraftRaw) {
        this.rawText = res.data.raw;
      }
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorBanner = res.errorMessage.length > 0 ? res.errorMessage : '无法拉取原帖内容';
    }
  }

  private cloudKey(): string {
    return this.activeDraftKey === 'new_pm' ? 'new_private_message' : this.activeDraftKey;
  }

  private canSyncDraft(): boolean {
    return !this.cloudLocalOnly && !this.disposed && !this.draftSuppressed && this.mode !== 'edit' && this.draftOwner.length > 0 &&
      this.activeDraftKey.length > 0 && this.editorGeneration === ArkWebApiBridge.shared().getSessionGen();
  }

  private cancelCloudTimer(): void {
    if (this.cloudTimer >= 0) {
      clearTimeout(this.cloudTimer);
      this.cloudTimer = -1;
    }
  }

  private scheduleCloudSync(delayMs: number = 5000): void {
    this.cancelCloudTimer();
    if (!this.canSyncDraft() || this.cloudConflict !== null) {
      return;
    }
    this.cloudTimer = setTimeout(() => {
      this.cloudTimer = -1;
      this.syncCloudDraft();
    }, delayMs);
  }

  private resolveCloudConflict(useCloud: boolean): void {
    const item: CloudDraftItem | null = this.cloudConflict;
    if (item === null || !this.canSyncDraft()) {
      return;
    }
    this.cloudConflict = null;
    if (useCloud) {
      this.cancelPendingDraftWrite();
      this.rawText = item.raw;
      if (this.mode !== 'reply') {
        this.titleText = item.title;
        this.selectedTags = item.tags.slice();
        this.selectedCategoryId = item.categoryId;
        this.recipientsText = item.recipients;
      }
      this.writeDraftNow();
      this.cloudDirty = false;
      this.cloudMatches = true;
    } else {
      this.writeDraftNow();
      this.cloudDirty = true;
      this.scheduleCloudSync();
    }
  }

  private normalizeDraftText(text: string | undefined | null): string {
    if (text === undefined || text === null || text.length === 0) {
      return '';
    }
    return text.replace(/\r\n?/g, '\n').trim();
  }

  private async syncCloudDraft(): Promise<void> {
    if (!this.canSyncDraft() || this.cloudBusy || this.cloudConflict !== null || this.submitting) {
      return;
    }
    if (this.uploadingImage || DiscourseClient.isDirectChatSnapshotLocallyDeferred()) {
      this.scheduleCloudSync(20000);
      return;
    }
    this.cloudBusy = true;
    const key: string = this.cloudKey();
    const revision: number = this.cloudRevision;
    try {
      if (this.cloudSequence < 0) {
        const remote: ApiResult<DraftLookup> = await DiscourseClient.fetchCloudDraft(key);
        if (!this.canSyncDraft() || this.submitting) {
          return;
        }
        if (!remote.ok || remote.data === null) {
          if (this.cloudDirty) {
            this.scheduleCloudSync(60000);
          }
          return;
        }
        this.cloudSequence = remote.data.sequence;
        const item: CloudDraftItem | null = remote.data.item;
        if (item !== null) {
          const sameTarget: boolean = this.mode !== 'reply' || item.replyToPostNumber === this.replyToPostNumber;
          if (!sameTarget) {
            // Preserve another floor's cloud draft silently without interrupting the user.
            this.cloudLocalOnly = true;
            return;
          }
          if (SessionStore.isCloudDraftSuppressedByDiscard(this.draftOwner, key, remote.data.sequence, item.replyToPostNumber)) {
            const ownerForClear: string = this.draftOwner;
            DiscourseClient.deleteCloudDraft(key, remote.data.sequence, true).then((delRes: ApiResult<boolean>) => {
              if (delRes.ok) {
                SessionStore.clearCloudDraftDiscarded(ownerForClear, key);
              }
            }).catch(() => {});
            return;
          }
          const normCurRaw: string = this.normalizeDraftText(this.rawText);
          const normRemoteRaw: string = this.normalizeDraftText(item.raw);
          const normCurTitle: string = this.normalizeDraftText(this.titleText);
          const normRemoteTitle: string = this.normalizeDraftText(item.title);
          if (normCurRaw.length === 0 && (this.mode === 'reply' || normCurTitle.length === 0)) {
            this.rawText = item.raw;
            if (this.mode !== 'reply') {
              this.titleText = item.title;
              this.selectedTags = item.tags.slice();
              this.selectedCategoryId = item.categoryId;
              this.recipientsText = item.recipients;
            }
            this.cloudMatches = true;
            this.cloudDirty = false;
            return;
          }
          const sameMeta: boolean = this.mode === 'reply' || (normRemoteTitle === normCurTitle &&
            item.categoryId === this.selectedCategoryId && item.recipients === this.recipientsText &&
            JSON.stringify(item.tags) === JSON.stringify(this.selectedTags));
          const isStrictContinuation: boolean = normRemoteRaw.length > 0 &&
            normCurRaw.length > normRemoteRaw.length &&
            normCurRaw.startsWith(normRemoteRaw) &&
            (this.mode === 'reply' || normRemoteTitle.length === 0 || normCurTitle === normRemoteTitle ||
              normCurTitle.startsWith(normRemoteTitle));
          if (isStrictContinuation) {
            this.cloudMatches = true;
            this.cloudDirty = true;
          } else if (normRemoteRaw !== normCurRaw || !sameMeta) {
            this.cloudConflict = item;
            return;
          } else {
            this.cloudMatches = true;
            this.cloudDirty = false;
          }
        }
      }
      if (!this.cloudDirty || revision !== this.cloudRevision || this.draftTimerId >= 0 ||
        this.rawText.trim().length === 0 || hasUnfinishedUploadPlaceholder(this.rawText)) {
        return;
      }
      const action: string = this.mode === 'new_pm' ? 'privateMessage' : (this.mode === 'new_topic' ? 'createTopic' : 'reply');
      const savePromise = DiscourseClient.saveCloudDraft(key, this.cloudSequence,
        this.rawText, action, this.mode === 'reply' ? '' : this.titleText, this.selectedCategoryId,
        this.selectedTags, this.topicId, this.replyToPostNumber, this.recipientsText);
      this.cloudSaveInFlight = savePromise;
      const saved = await savePromise;
      if (!this.canSyncDraft()) {
        return;
      }
      if (saved.ok && saved.data !== null) {
        SessionStore.clearCloudDraftDiscarded(this.draftOwner, key);
        this.cloudSequence = saved.data;
        this.cloudMatches = true;
        this.cloudDirty = revision !== this.cloudRevision;
      } else {
        this.cloudSequence = -1;
        this.cloudMatches = false;
        this.scheduleCloudSync(saved.status === 409 ? 1000 : 60000);
      }
    } catch (_) {
      this.cloudSequence = -1;
      this.cloudMatches = false;
      this.scheduleCloudSync(60000);
    } finally {
      this.cloudSaveInFlight = null;
      this.cloudBusy = false;
      if (this.cloudDirty && this.cloudTimer < 0 && this.rawText.trim().length > 0 && !this.submitting) {
        this.scheduleCloudSync();
      }
    }
  }

  private discardCurrentDraftDetached(): void {
    this.cancelCloudTimer();
    const targetOwner: string = this.draftOwner;
    const targetKey: string = this.cloudKey();
    const targetFloor: number = this.mode === 'reply' ? this.replyToPostNumber : 0;
    const knownSeq: number = this.cloudSequence;
    const shouldDeleteCloud: boolean = this.canSyncDraft() && this.cloudConflict === null &&
      (this.cloudMatches || this.cloudSaveInFlight !== null || knownSeq >= 0);
    const pendingSave: Promise<ApiResult<number>> | null = this.cloudSaveInFlight;
    const token: number = SessionStore.markCloudDraftDiscarded(targetOwner, targetKey, knownSeq, targetFloor);
    this.cancelPendingDraftWrite(true);
    this.deleteActiveDrafts();
    this.cloudMatches = false;
    this.cloudDirty = false;
    if (shouldDeleteCloud) {
      const runDelete = async (): Promise<void> => {
        let seqToDelete: number = knownSeq;
        if (pendingSave !== null) {
          const savedRes = await pendingSave.catch(() => null);
          if (savedRes !== null && savedRes.ok && savedRes.data !== null) {
            seqToDelete = savedRes.data;
          }
        }
        if (seqToDelete >= 0) {
          SessionStore.markCloudDraftDiscarded(targetOwner, targetKey, seqToDelete, targetFloor);
          const delRes: ApiResult<boolean> = await DiscourseClient.deleteCloudDraft(targetKey, seqToDelete, true);
          if (delRes.ok) {
            SessionStore.clearCloudDraftDiscarded(targetOwner, targetKey, token);
          }
        } else {
          SessionStore.clearCloudDraftDiscarded(targetOwner, targetKey, token);
        }
      };
      runDelete().catch(() => {});
    } else {
      SessionStore.clearCloudDraftDiscarded(targetOwner, targetKey, token);
    }
  }

  private flushCloudDraftOnClose(): void {
    if (!this.canSyncDraft() || this.cloudConflict !== null || !this.cloudDirty) {
      return;
    }
    const trimmedRaw: string = stripUnfinishedUploadPlaceholders(this.rawText).trim();
    if (trimmedRaw.length === 0 || hasUnfinishedUploadPlaceholder(this.rawText)) {
      return;
    }
    const targetOwner: string = this.draftOwner;
    const key: string = this.cloudKey();
    const action: string = this.mode === 'new_pm' ? 'privateMessage' : (this.mode === 'new_topic' ? 'createTopic' : 'reply');
    const titleSnap: string = this.mode === 'reply' ? '' : this.titleText;
    const catSnap: number = this.selectedCategoryId;
    const tagsSnap: string[] = this.selectedTags.slice();
    const topicSnap: number = this.topicId;
    const floorSnap: number = this.replyToPostNumber;
    const recipSnap: string = this.recipientsText;
    const seqSnap: number = this.cloudSequence;
    const pendingSave: Promise<ApiResult<number>> | null = this.cloudSaveInFlight;
    const expectedGen: number = this.editorGeneration;
    this.cancelCloudTimer();
    const runFlush = async (): Promise<void> => {
      let useSeq: number = seqSnap;
      if (pendingSave !== null) {
        const prev = await pendingSave.catch(() => null);
        if (prev !== null && prev.ok && prev.data !== null) {
          useSeq = prev.data;
        }
      }
      if (expectedGen !== ArkWebApiBridge.shared().getSessionGen()) {
        return;
      }
      if (useSeq < 0) {
        const lookup: ApiResult<DraftLookup> = await DiscourseClient.fetchCloudDraft(key);
        if (!lookup.ok || lookup.data === null || expectedGen !== ArkWebApiBridge.shared().getSessionGen()) {
          return;
        }
        if (lookup.data.item !== null) {
          const sameTarget: boolean = action !== 'reply' || lookup.data.item.replyToPostNumber === floorSnap;
          if (!sameTarget) {
            return;
          }
        }
        useSeq = lookup.data.sequence;
      }
      const res: ApiResult<number> = await DiscourseClient.saveCloudDraft(
        key, useSeq, trimmedRaw, action, titleSnap, catSnap, tagsSnap, topicSnap, floorSnap, recipSnap
      );
      if (res.ok) {
        SessionStore.clearCloudDraftDiscarded(targetOwner, key);
      }
    };
    runFlush().catch(() => {});
  }

  private finishSubmittedDraft(): void {
    this.discardCurrentDraftDetached();
  }

  private writeDraftNow(): void {
    if (this.disposed || this.draftSuppressed || this.mode === 'edit' || this.activeDraftKey.length === 0) {
      return;
    }
    const cleanDraftRaw: string = stripUnfinishedUploadPlaceholders(this.rawText);
    const trimmedRaw: string = cleanDraftRaw.trim();
    const trimmedTitle: string = this.titleText.trim();
    const hasPmRecipients: boolean = this.mode === 'new_pm' && this.recipientsText.trim().length > 0;
    if (trimmedRaw.length === 0 && trimmedTitle.length === 0 && !hasPmRecipients) {
      this.deleteActiveDrafts();
      return;
    }
    const entry: LocalDraftEntry = new LocalDraftEntry();
    entry.draftKey = this.activeDraftKey;
    entry.owner = this.draftOwner;
    entry.action = this.mode;
    entry.title = this.titleText;
    entry.raw = cleanDraftRaw;
    entry.categoryId = this.selectedCategoryId;
    entry.tags = this.selectedTags.slice();
    entry.topicId = this.topicId;
    entry.replyToPostNumber = this.replyToPostNumber;
    entry.recipients = this.recipientsText;
    entry.updatedAtMs = Date.now();
    if (!SessionStore.saveDraft(entry)) {
      this.errorBanner = '草稿暂时无法安全保存，请在离开前复制内容';
    }
    this.cloudRevision += 1;
    this.cloudDirty = true;
    this.scheduleCloudSync();
  }

  private scheduleSaveDraft(): void {
    if (this.disposed || this.draftSuppressed || this.mode === 'edit' || this.activeDraftKey.length === 0) {
      return;
    }
    if (this.draftTimerId >= 0) {
      clearTimeout(this.draftTimerId);
    }
    this.draftTimerId = setTimeout(() => {
      this.draftTimerId = -1;
      if (!this.disposed && !this.draftSuppressed) {
        this.writeDraftNow();
      }
    }, 400);
  }

  private hasUnsavedEdits(): boolean {
    if (this.mode === 'edit') {
      return this.rawText.trim() !== this.baselineRaw.trim() || (this.isEditingTopicOpHeader() && this.hasTopicMetaEdits());
    }
    const rawTrim: string = this.rawText.trim();
    const titleTrim: string = this.titleText.trim();
    const hasPmRecipients: boolean = this.mode === 'new_pm' && this.recipientsText.trim().length > 0;
    if (rawTrim.length === 0 && titleTrim.length === 0 && !hasPmRecipients) {
      return false;
    }
    if (this.mode === 'new_topic' && this.previousAutoTemplate.length > 0 &&
      rawTrim === this.previousAutoTemplate.trim() && titleTrim.length === 0 && this.selectedTags.length === 0) {
      return false;
    }
    return this.rawText !== this.baselineRaw ||
      this.titleText !== this.baselineTitle ||
      (this.mode === 'new_pm' && this.recipientsText.trim() !== this.initialRecipients.trim());
  }

  private handleSystemBackPress(): boolean {
    if (this.submitting) {
      return true;
    }
    if (this.showUploadAbortDialog) {
      this.showUploadAbortDialog = false;
      return true;
    }
    if (this.showLotteryCostDialog) {
      this.showLotteryCostDialog = false;
      return true;
    }
    if (this.showDiscardEditDialog) {
      this.showDiscardEditDialog = false;
      return true;
    }
    if (this.showDiscardDraftDialog) {
      this.showDiscardDraftDialog = false;
      return true;
    }
    if (this.showTemplates) {
      this.showTemplates = false;
      return true;
    }
    if (this.showToolsSheet) {
      this.showToolsSheet = false;
      return true;
    }
    if (this.showCodeLangSheet) {
      this.showCodeLangSheet = false;
      return true;
    }
    if (this.showEmojiSheet) {
      this.showEmojiSheet = false;
      return true;
    }
    if (this.showLinkSheet) {
      this.showLinkSheet = false;
      return true;
    }
    if (this.showTagSheet) {
      this.dismissTagSheet();
      return true;
    }
    if (this.showCategorySheet) {
      this.showCategorySheet = false;
      return true;
    }
    if (this.showMentionPanel) {
      this.showMentionPanel = false;
      return true;
    }
    this.handleBackTap();
    return true;
  }

  private dismissKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_err) {
      // ignore
    }
    try {
      inputMethod.getController().stopInputSession().catch(() => {
        // ignore if IME already hidden
      });
    } catch (_err) {
      // ignore
    }
  }

  private closeComposerRespectingPartialEdit(): void {
    if (this.mode === 'edit' && this.editMetaSavedPartially) {
      const floor: number = this.resolvedEditPostNumber > 0 ? this.resolvedEditPostNumber : 1;
      this.onSubmittedReplyOrEdit(this.topicId, floor, null);
      return;
    }
    this.onClose();
  }

  private handleBackTap(): void {
    if (this.submitting) {
      return;
    }
    if (this.previewMode) {
      this.previewMode = false;
      return;
    }
    this.dismissKeyboard();
    if (this.uploadingImage) {
      this.showUploadAbortDialog = true;
      return;
    }
    if (this.hasUnsavedEdits()) {
      if (this.mode === 'edit') {
        this.showDiscardEditDialog = true;
        return;
      }
      // Seamless auto-save on close (0ms, zero modal dialog) + detached background cloud flush
      this.writeDraftNow();
      this.flushCloudDraftOnClose();
      this.closeComposerRespectingPartialEdit();
      return;
    }
    if (this.mode !== 'edit' && (this.cloudMatches || this.cloudSaveInFlight !== null)) {
      this.discardCurrentDraftDetached();
    }
    this.closeComposerRespectingPartialEdit();
  }

  private resolveSelectedCategory(): CategoryMeta | null {
    if (this.selectedCategoryId <= 0) {
      return null;
    }
    for (let i = 0; i < this.categories.length; i++) {
      if (this.categories[i].id === this.selectedCategoryId) {
        return this.categories[i];
      }
      for (let j = 0; j < this.categories[i].subcategories.length; j++) {
        if (this.categories[i].subcategories[j].id === this.selectedCategoryId) {
          return this.categories[i].subcategories[j];
        }
      }
    }
    return DiscourseClient.getCategoryById(this.selectedCategoryId) ?? null;
  }

  private selectedCategoryName(): string {
    const c: CategoryMeta | null = this.resolveSelectedCategory();
    return c !== null ? c.name : '选择版块';
  }

  private selectedCategoryRestricted(): boolean {
    const c: CategoryMeta | null = this.resolveSelectedCategory();
    return c !== null && c.readRestricted;
  }

  private selectedCategoryIcon(): string {
    const c: CategoryMeta | null = this.resolveSelectedCategory();
    if (c === null) {
      return 'AppsGrid';
    }
    return resolveOfficialCategoryVisual(c.name, c.slug, c.colorHex).iconName;
  }

  private selectedCategoryColor(): string {
    const c: CategoryMeta | null = this.resolveSelectedCategory();
    if (c === null) {
      return this.palette.inkSecondary;
    }
    return resolveOfficialCategoryVisual(c.name, c.slug, c.colorHex).colorHex;
  }

  private tagVisualIcon(tag: string): string {
    return resolveOfficialTagVisual(tag).iconName;
  }

  private tagVisualColor(tag: string): string {
    const spec: TagVisualSpec = resolveOfficialTagVisual(tag);
    return (!spec.isFallback && spec.colorHex.length > 0) ? spec.colorHex : this.palette.brandGold;
  }

  private tagActionLabel(): string {
    if (this.selectedTags.length === 0) {
      return '选择标签';
    }
    return '管理标签 (' + this.selectedTags.length.toString() + '/' + this.tagMax.toString() + ')';
  }

  private parsedRecipients(): string[] {
    const out: string[] = [];
    const parts: string[] = this.recipientsText.replace(/，/g, ',').split(',');
    for (let i = 0; i < parts.length; i++) {
      const cleanUser: string = parts[i].trim().replace(/^@/, '');
      if (cleanUser.length > 0 && out.indexOf(cleanUser) < 0) {
        out.push(cleanUser);
      }
    }
    return out;
  }

  private removeRecipientChip(target: string): void {
    const remaining: string[] = this.parsedRecipients().filter((u: string) => u !== target);
    this.recipientsText = remaining.join(', ');
    this.scheduleSaveDraft();
  }

  private getHeaderTitle(): string {
    if (this.mode === 'new_topic') {
      return LinDoCopy.COMPOSER_NEW_TOPIC;
    }
    if (this.mode === 'new_pm') {
      return LinDoCopy.COMPOSER_NEW_PM;
    }
    if (this.mode === 'edit') {
      if (this.resolvedEditPostNumber === 1) {
        return LinDoCopy.COMPOSER_EDIT_TOPIC;
      }
      if (this.resolvedEditPostNumber > 1) {
        return '编辑回复 · ' + this.resolvedEditPostNumber.toString() + ' 楼';
      }
      return '编辑帖子';
    }
    return this.replyToPostNumber > 0 ? '回复' : LinDoCopy.COMPOSER_REPLY_TOPIC;
  }

  private minEditTitleLength(): number {
    return this.initialCategoryId > 0 ? LinuxDoSiteRules.MIN_TOPIC_TITLE_LENGTH : 2;
  }

  private titleValidationHint(): string {
    if (this.mode === 'new_topic' || (this.isEditingTopicOpHeader() && this.titleText.trim() !== this.baselineTitle.trim())) {
      const len: number = this.titleText.trim().length;
      if (len === 0) {
        return '请输入标题';
      }
      const minLen: number = this.mode === 'edit' ? this.minEditTitleLength() : LinuxDoSiteRules.MIN_TOPIC_TITLE_LENGTH;
      const rem: number = minLen - len;
      if (rem > 0) {
        return '标题还差 ' + rem.toString() + ' 字';
      }
    }
    return '';
  }

  private bodyValidationHint(): string {
    if (this.mode === 'edit' && this.rawText.trim() === this.baselineRaw.trim() && this.isEditingTopicOpHeader() && this.hasTopicMetaEdits()) {
      return '';
    }
    const len: number = this.rawText.trim().length;
    if (len === 0) {
      return this.mode === 'reply' ? '请输入回复内容' : '请输入正文内容';
    }
    const rem: number = LinuxDoSiteRules.MIN_POST_RAW_LENGTH - len;
    if (rem > 0) {
      return '还差 ' + rem.toString() + ' 字';
    }
    return '';
  }

  private canSubmit(): boolean {
    if (this.submitting || this.loadingInitial || this.uploadingImage || hasUnfinishedUploadPlaceholder(this.rawText)) {
      return false;
    }
    if (this.mode === 'edit') {
      if (!this.hasUnsavedEdits()) {
        return false;
      }
      const minTitleLen: number = this.minEditTitleLength();
      if (this.isEditingTopicOpHeader() && this.rawText.trim() === this.baselineRaw.trim() && this.hasTopicMetaEdits()) {
        return this.titleText.trim().length >= minTitleLen;
      }
      if (this.isEditingTopicOpHeader() && this.titleText.trim().length < minTitleLen) {
        return false;
      }
      return this.rawText.trim().length >= LinuxDoSiteRules.MIN_POST_RAW_LENGTH;
    }
    const rawOk: boolean = this.rawText.trim().length >= LinuxDoSiteRules.MIN_POST_RAW_LENGTH;
    if (!rawOk) {
      return false;
    }
    if (this.mode === 'new_topic') {
      return this.titleText.trim().length >= LinuxDoSiteRules.MIN_TOPIC_TITLE_LENGTH && this.selectedCategoryId > 0;
    }
    if (this.mode === 'new_pm') {
      return this.parsedRecipients().length > 0 && this.titleText.trim().length >= 2;
    }
    return true;
  }

  private lengthHintText(): string {
    const rLen: number = this.rawText.trim().length;
    if (this.mode === 'new_topic') {
      const tLen: number = this.titleText.trim().length;
      if (tLen === 0 && rLen === 0) {
        return '';
      }
      return tLen.toString() + ' / ' + rLen.toString();
    }
    if (rLen === 0) {
      return '';
    }
    return rLen.toString() + ' 字';
  }

  private replyContextLabel(): string {
    const cleanUser: string = this.replyToUsername.trim();
    if (this.replyToPostNumber > 0 && cleanUser.length > 0) {
      return '回复 @' + cleanUser + ' · #' + this.replyToPostNumber.toString();
    }
    if (this.replyToPostNumber === 1) {
      return '回复楼主';
    }
    if (this.replyToPostNumber > 0) {
      return '回复第 ' + this.replyToPostNumber.toString() + ' 楼';
    }
    if (cleanUser.length > 0) {
      return '回复话题 · @' + cleanUser;
    }
    return '回复话题';
  }

  private replyContextSnippet(): string {
    if (this.replyToPostNumber === 1 && this.opCookedHtml.trim().length > 0) {
      return stripHtmlToPlainText(this.opCookedHtml, false).slice(0, 260);
    }
    if (this.initialTitle.trim().length > 0) {
      return this.initialTitle.trim();
    }
    return '';
  }

  private hasReplyBanner(): boolean {
    return this.mode === 'reply' &&
      (this.replyToPostNumber > 0 || this.replyToUsername.trim().length > 0 || this.initialTitle.trim().length > 0);
  }

  private appendText(text: string): void {
    const needLeadingSpace: boolean = this.rawText.length > 0 &&
      !this.rawText.endsWith('\n') &&
      !this.rawText.endsWith(' ');
    this.applyRawWithHistory(this.rawText + (needLeadingSpace ? ' ' : '') + text);
  }

  private insertTemplate(snippet: string): void {
    if (this.selectionStart < 0 || this.selectionStart > this.rawText.length ||
      this.selectionEnd < this.selectionStart || this.selectionEnd > this.rawText.length) {
      this.appendBlockSnippet(snippet);
      return;
    }
    const next = this.rawText.slice(0, this.selectionStart) + snippet + this.rawText.slice(this.selectionEnd);
    this.applyRawWithHistory(next);
    this.selectionStart += snippet.length;
    this.selectionEnd = this.selectionStart;
  }

  private appendBlockSnippet(snippet: string): void {
    const prefixNewline: string = (this.rawText.length > 0 && !this.rawText.endsWith('\n')) ? '\n\n' : '';
    this.applyRawWithHistory(this.rawText + prefixNewline + snippet + '\n');
  }

  private hasMarkdownImage(): boolean {
    return /!\[[^\]]*\]\([^)]+\)/.test(this.rawText);
  }

  private latestImageScalePct(): number {
    const matches: RegExpMatchArray | null = this.rawText.match(/!\[[^\]]*\]\([^)]+\)/g);
    if (matches === null || matches.length === 0) {
      return 100;
    }
    const last: string = matches[matches.length - 1];
    if (/\|50%\]/.test(last) || /,\s*50%\]/.test(last)) {
      return 50;
    }
    if (/\|75%\]/.test(last) || /,\s*75%\]/.test(last)) {
      return 75;
    }
    return 100;
  }

  private applyUploadedImageScale(entry: UploadedImageEntry, pct: number): void {
    const nextList: UploadedImageEntry[] = [];
    let updatedTag: string = '';
    for (let i = 0; i < this.uploadedImages.length; i++) {
      const item: UploadedImageEntry = this.uploadedImages[i];
      if (item.shortUrl === entry.shortUrl) {
        const nextItem: UploadedImageEntry = new UploadedImageEntry(
          item.shortUrl,
          item.previewUrl,
          item.alt,
          item.width,
          item.height,
          pct
        );
        updatedTag = nextItem.buildMarkdownTag();
        nextList.push(nextItem);
      } else {
        nextList.push(item);
      }
    }
    this.uploadedImages = nextList;
    if (updatedTag.length === 0) {
      return;
    }
    const escaped: string = entry.shortUrl.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const tagRe: RegExp = new RegExp('!\\[[^\\]]*\\]\\(' + escaped + '\\)');
    if (tagRe.test(this.rawText)) {
      this.applyRawWithHistory(this.rawText.replace(tagRe, updatedTag));
    }
  }

  private removeUploadedImage(entry: UploadedImageEntry): void {
    this.uploadedImages = this.uploadedImages.filter((item: UploadedImageEntry) => item.shortUrl !== entry.shortUrl);
    const escaped: string = entry.shortUrl.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const tagRe: RegExp = new RegExp('!\\[[^\\]]*\\]\\(' + escaped + '\\)\\n?', 'g');
    if (tagRe.test(this.rawText)) {
      this.applyRawWithHistory(this.rawText.replace(tagRe, ''));
    }
  }

  private hasTopicMetaEdits(): boolean {
    if (this.titleText.trim() !== this.baselineTitle.trim()) {
      return true;
    }
    if (this.selectedCategoryId !== this.baselineCategoryId && this.selectedCategoryId > 0) {
      return true;
    }
    if (this.selectedTags.length !== this.baselineTags.length) {
      return true;
    }
    for (let i = 0; i < this.selectedTags.length; i++) {
      if (this.selectedTags[i] !== this.baselineTags[i]) {
        return true;
      }
    }
    return false;
  }

  private isEditingTopicOpHeader(): boolean {
    return this.mode === 'edit' && this.resolvedEditPostNumber === 1 && this.topicId > 0;
  }

  private showCategoryAndTagsRow(): boolean {
    return this.mode === 'new_topic' || (this.isEditingTopicOpHeader() && this.initialCategoryId > 0);
  }

  private applyLatestImageScale(pct: number): void {
    const re: RegExp = /!\[([^\]]*)\]\(([^)]+)\)/g;
    let lastMatch: RegExpExecArray | null = null;
    let m: RegExpExecArray | null = re.exec(this.rawText);
    while (m !== null) {
      lastMatch = m;
      m = re.exec(this.rawText);
    }
    if (lastMatch === null) {
      return;
    }
    const rawAlt: string = lastMatch[1] ?? '';
    const urlPart: string = lastMatch[2] ?? '';
    const pipeIdx: number = rawAlt.indexOf('|');
    const cleanAlt: string = (pipeIdx >= 0 ? rawAlt.slice(0, pipeIdx) : rawAlt).trim();
    const effectiveAlt: string = cleanAlt.length > 0 ? cleanAlt : 'image';
    const metaPart: string = pipeIdx >= 0 ? rawAlt.slice(pipeIdx + 1) : '';
    const dimsMatch: RegExpExecArray | null = /(\d+\s*[x×]\s*\d+)/i.exec(metaPart);
    let nextMeta: string = '';
    if (dimsMatch !== null) {
      const dimsStr: string = (dimsMatch[1] ?? '').replace(/\s+/g, '');
      nextMeta = pct < 100 ? (dimsStr + ', ' + pct.toString() + '%') : dimsStr;
    } else if (pct < 100) {
      nextMeta = pct.toString() + '%';
    }
    const nextTag: string = '![' + effectiveAlt + (nextMeta.length > 0 ? ('|' + nextMeta) : '') + '](' + urlPart + ')';
    const startIdx: number = lastMatch.index;
    const endIdx: number = startIdx + lastMatch[0].length;
    const nextRaw: string = this.rawText.slice(0, startIdx) + nextTag + this.rawText.slice(endIdx);
    this.applyRawWithHistory(nextRaw);
  }

  private triggerMentionSearch(term: string): void {
    if (this.mentionTimerId >= 0) {
      clearTimeout(this.mentionTimerId);
    }
    const reqSeq: number = ++this.mentionSearchSeq;
    this.mentionTimerId = setTimeout(async () => {
      this.mentionTimerId = -1;
      const list: TopicUser[] = await DiscourseClient.searchMentionUsers(term.trim());
      if (!this.disposed && reqSeq === this.mentionSearchSeq) {
        this.mentionUsers = list;
      }
    }, 240);
  }

  private dismissTagSheet(): void {
    this.showTagSheet = false;
    this.tagSearchText = '';
    this.tagSuggestions = [];
    this.tagLoading = false;
    this.tagSearchSeq += 1;
    if (this.tagSearchTimerId >= 0) {
      clearTimeout(this.tagSearchTimerId);
      this.tagSearchTimerId = -1;
    }
  }

  private scheduleTagSearch(q: string): void {
    this.tagSearchSeq += 1;
    this.tagLoading = true;
    this.tagRules = null;
    this.tagSuggestions = [];
    if (this.tagSearchTimerId >= 0) {
      clearTimeout(this.tagSearchTimerId);
      this.tagSearchTimerId = -1;
    }
    this.tagSearchTimerId = setTimeout(() => {
      this.tagSearchTimerId = -1;
      if (!this.disposed && this.showTagSheet) {
        this.triggerTagSearch(q);
      }
    }, 220);
  }

  private async triggerTagSearch(q: string): Promise<void> {
    if (this.tagSearchTimerId >= 0) {
      clearTimeout(this.tagSearchTimerId);
      this.tagSearchTimerId = -1;
    }
    const reqSeq: number = ++this.tagSearchSeq;
    this.tagLoading = true;
    const choices = await DiscourseClient.searchTags(q.trim(), this.selectedCategoryId, this.selectedTags);
    if (this.disposed || reqSeq !== this.tagSearchSeq || this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen()) {
      return;
    }
    this.canCreateTag = false;
    this.tagLoading = false;
    this.tagRules = choices;
    this.tagHint = choices ? choices.ruleHint() : '暂时无法获取标签，请稍后重试';
    this.tagSuggestions = choices ? choices.tags : [];
    if (choices) {
      this.tagMax = choices.maxTags;
      const term = q.trim().replace(/^#/, '').trim().toLowerCase();
      if (term.length > 0 && choices.ruleHint().length === 0 && this.selectedTags.length < choices.maxTags &&
        !choices.tags.some((tag: string) => tag.toLowerCase() === term)) {
        const allowed = await DiscourseClient.canCreateTag();
        if (!this.disposed && reqSeq === this.tagSearchSeq && this.editorGeneration === ArkWebApiBridge.shared().getSessionGen()) {
          this.canCreateTag = allowed;
        }
      }
    }
  }

  private toggleTagSelection(tag: string): void {
    const idx: number = this.selectedTags.indexOf(tag);
    if (idx < 0 && (!this.tagRules || this.tagLoading)) {
      return;
    }
    if (idx < 0 && this.tagRules !== null) {
      const disabledIndex = this.tagRules.disabled.indexOf(tag);
      if (disabledIndex >= 0 || this.tagRules.forbiddenMessage.length > 0) {
        this.onToast(disabledIndex >= 0 ? this.tagRules.disabledReasons[disabledIndex] : this.tagRules.forbiddenMessage);
        return;
      }
    }
    if (idx >= 0) {
      const next: string[] = [];
      for (let i = 0; i < this.selectedTags.length; i++) {
        if (i !== idx) {
          next.push(this.selectedTags[i]);
        }
      }
      this.selectedTags = next;
    } else if (this.selectedTags.length < this.tagMax) {
      const next: string[] = this.selectedTags.slice();
      next.push(tag);
      this.selectedTags = next;
    } else {
      this.onToast('最多选择 ' + this.tagMax.toString() + ' 个标签');
      return;
    }
    this.tagHint = '';
    if (this.showTagSheet) {
      this.scheduleTagSearch(this.tagSearchText);
    }
    this.scheduleSaveDraft();
  }

  private inferImageMeta(uri: string, index: number): string[] {
    const clean: string = uri.split('?')[0].split('#')[0].toLowerCase();
    if (clean.endsWith('.png')) {
      return ['image_' + index.toString() + '.png', 'image/png'];
    }
    if (clean.endsWith('.webp')) {
      return ['image_' + index.toString() + '.webp', 'image/webp'];
    }
    if (clean.endsWith('.gif')) {
      return ['image_' + index.toString() + '.gif', 'image/gif'];
    }
    return ['image_' + index.toString() + '.jpg', 'image/jpeg'];
  }

  private async pickAndUploadImages(): Promise<void> {
    if (this.uploadingImage) {
      return;
    }
    try {
      const epochSnap: number = this.uploadController.currentEpoch();
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 4;
      const result: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      const uris: string[] = result.photoUris;
      if (uris.length === 0) {
        return;
      }
      if (this.disposed || this.uploadController.currentEpoch() !== epochSnap ||
        this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen()) {
        return;
      }
      this.uploadingImage = true;
      let uploadedCount: number = 0;
      for (let i = 0; i < uris.length; i++) {
        if (this.disposed || this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen() || this.uploadController.currentEpoch() !== epochSnap) {
          return;
        }
        const uri: string = uris[i];
        let opened: fileIo.File | null = null;
        let insertedPlaceholder: string = '';
        try {
          opened = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
          const stat: fileIo.Stat = fileIo.statSync(opened.fd);
          if (stat.size <= 0 || stat.size > 20 * 1024 * 1024) {
            this.onToast('单张图片需在 20MB 以内');
            fileIo.closeSync(opened);
            opened = null;
            continue;
          }
          const buf: ArrayBuffer = new ArrayBuffer(stat.size);
          const readLen: number = fileIo.readSync(opened.fd, buf);
          fileIo.closeSync(opened);
          opened = null;
          if (readLen <= 0) {
            continue;
          }
          const bytes: Uint8Array = new Uint8Array(buf.slice(0, readLen));
          const meta: string[] = this.inferImageMeta(uri, i + 1);
          insertedPlaceholder = '![正在上传 ' + meta[0] + '...](uploading-' + epochSnap.toString() + '-' + i.toString() + ')';
          const prefixBefore: string = (this.rawText.length > 0 && !this.rawText.endsWith('\n')) ? '\n' : '';
          this.rawText = this.rawText + prefixBefore + insertedPlaceholder + '\n';
          const upRes: ApiResult<UploadMediaResult> = await DiscourseClient.uploadMediaBytes(meta[0], meta[1], bytes, 'composer', this.uploadController);
          if (this.disposed || this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen() || this.uploadController.currentEpoch() !== epochSnap) {
            return;
          }
          if (upRes.ok && upRes.data !== null) {
            const targetUrl: string = upRes.data.shortUrl.length > 0 ? upRes.data.shortUrl : upRes.data.url;
            const alt: string = upRes.data.originalFilename.length > 0 ? upRes.data.originalFilename : 'image';
            const entry: UploadedImageEntry = new UploadedImageEntry(
              targetUrl,
              normalizeAbsoluteLinuxDoUrl(upRes.data.url.length > 0 ? upRes.data.url : targetUrl),
              alt,
              upRes.data.width,
              upRes.data.height,
              100
            );
            this.uploadedImages = this.uploadedImages.concat([entry]);
            const finalTag: string = entry.buildMarkdownTag();
            let replacedRaw: string;
            if (this.rawText.includes(insertedPlaceholder)) {
              replacedRaw = this.rawText.replace(insertedPlaceholder, finalTag);
            } else {
              const prefix: string = (this.rawText.length > 0 && !this.rawText.endsWith('\n')) ? '\n' : '';
              replacedRaw = this.rawText + prefix + finalTag + '\n';
            }
            this.applyRawWithHistory(replacedRaw);
            uploadedCount += 1;
          } else {
            if (insertedPlaceholder.length > 0 && this.rawText.includes(insertedPlaceholder)) {
              this.rawText = this.rawText
                .replace('\n' + insertedPlaceholder + '\n', '\n')
                .replace(insertedPlaceholder + '\n', '')
                .replace(insertedPlaceholder, '');
            }
            if (upRes.challengeRequired) {
              this.uploadingImage = false;
              this.onChallengeRequired();
              return;
            }
            this.onToast(upRes.errorMessage.length > 0 ? upRes.errorMessage : '图片上传失败');
          }
        } catch (err) {
          if (opened !== null) {
            try {
              fileIo.closeSync(opened);
            } catch (_closeErr) {
              // ignore
            }
          }
          if (insertedPlaceholder.length > 0 && this.rawText.includes(insertedPlaceholder)) {
            this.rawText = this.rawText
              .replace('\n' + insertedPlaceholder + '\n', '\n')
              .replace(insertedPlaceholder + '\n', '')
              .replace(insertedPlaceholder, '');
          }
          DiagnosticLogger.warn('SYSTEM', 'Composer', 'Image read/upload error: ' + JSON.stringify(err));
        }
      }
      if (!this.disposed && this.uploadController.currentEpoch() === epochSnap) {
        this.uploadingImage = false;
        if (uploadedCount > 0) {
          this.scheduleSaveDraft();
          this.onToast('已插入 ' + uploadedCount.toString() + ' 张图片');
        }
      }
    } catch (err) {
      this.uploadingImage = false;
      DiagnosticLogger.warn('SYSTEM', 'Composer', 'PhotoViewPicker aborted/failed: ' + JSON.stringify(err));
    }
  }

  private submitActionLabel(): string {
    if (this.mode === 'edit') {
      return LinDoCopy.SAVE;
    }
    if (this.mode === 'new_topic') {
      return LinDoCopy.PUBLISH;
    }
    return LinDoCopy.SEND;
  }

  private topDraftStatusText(): string {
    if (!this.hasUnsavedEdits()) {
      return '';
    }
    return this.mode === 'edit' ? '有未保存修改' : '已自动保存';
  }

  private requestSubmitComposer(): void {
    if (this.submitting || this.loadingInitial) {
      return;
    }
    if (this.uploadingImage || hasUnfinishedUploadPlaceholder(this.rawText)) {
      this.errorBanner = UPLOAD_IN_PROGRESS_SUBMIT_BLOCK_HINT;
      return;
    }
    this.submitAttempted = true;
    this.errorBanner = '';
    const trimmedRaw: string = this.rawText.trim();
    const trimmedTitle: string = this.titleText.trim();

    if (this.mode === 'new_topic') {
      if (trimmedTitle.length < LinuxDoSiteRules.MIN_TOPIC_TITLE_LENGTH) {
        this.previewMode = false;
        this.errorBanner = '话题标题至少需要 ' + LinuxDoSiteRules.MIN_TOPIC_TITLE_LENGTH.toString() + ' 个字符';
        return;
      }
      if (this.selectedCategoryId <= 0) {
        this.previewMode = false;
        this.errorBanner = '请选择发布版块';
        return;
      }
    }
    if (this.mode === 'new_pm') {
      if (this.parsedRecipients().length === 0) {
        this.previewMode = false;
        this.errorBanner = '请输入收件人用户名';
        return;
      }
      if (trimmedTitle.length < 2) {
        this.previewMode = false;
        this.errorBanner = '私信标题至少需要 2 个字符';
        return;
      }
    }
    if (this.mode === 'edit' && this.isEditingTopicOpHeader() && trimmedTitle.length < this.minEditTitleLength()) {
      this.previewMode = false;
      const minLen: number = this.minEditTitleLength();
      this.errorBanner = (this.initialCategoryId > 0 ? '话题标题至少需要 ' : '私信标题至少需要 ') + minLen.toString() + ' 个字符';
      return;
    }
    const skipBodyLenCheck: boolean = this.mode === 'edit' && this.isEditingTopicOpHeader() &&
      trimmedRaw === this.baselineRaw.trim() && this.hasTopicMetaEdits();
    if (!skipBodyLenCheck && trimmedRaw.length < LinuxDoSiteRules.MIN_POST_RAW_LENGTH) {
      this.previewMode = false;
      this.errorBanner = '正文内容至少需要 ' + LinuxDoSiteRules.MIN_POST_RAW_LENGTH.toString() + ' 个字符';
      return;
    }
    if (this.mode === 'edit' && !this.hasUnsavedEdits()) {
      this.onToast('内容尚未修改');
      return;
    }

    if (this.mode === 'new_topic' && LinuxDoSiteRules.requiresTopicCostConfirmation(this.selectedTags)) {
      this.dismissKeyboard();
      this.showLotteryCostDialog = true;
      return;
    }
    this.submitComposerConfirmed();
  }

  private staleSubmit(): boolean {
    if (this.disposed || this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen()) {
      this.submitting = false;
      return true;
    }
    return false;
  }

  private async submitComposerConfirmed(): Promise<void> {
    if (this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen()) {
      this.errorBanner = '账号已切换，请回到原账号继续编辑';
      return;
    }
    if (this.submitting) {
      return;
    }
    if (this.cloudConflict !== null) {
      this.cloudSequence = Math.max(this.cloudSequence, this.cloudConflict.sequence);
      this.cloudMatches = this.mode !== 'reply' || this.cloudConflict.replyToPostNumber === this.replyToPostNumber;
      this.cloudConflict = null;
    }
    this.dismissKeyboard();
    this.errorBanner = '';
    const trimmedRaw: string = this.rawText.trim();
    const trimmedTitle: string = this.titleText.trim();

    this.writeDraftNow();
    this.submitting = true;
    if (this.cloudSaveInFlight !== null) {
      const pending = this.cloudSaveInFlight;
      const saved = await pending.catch(() => null);
      if (this.staleSubmit()) {
        return;
      }
      if (saved !== null && saved.status === 409) {
        this.submitting = false;
        this.errorBanner = '云端版本已变化，请核对草稿后再提交';
        this.scheduleCloudSync(0);
        return;
      }
    }
    const editedTags: boolean = this.mode === 'edit' && this.isEditingTopicOpHeader() &&
      this.initialCategoryId > 0 && (this.selectedCategoryId !== this.baselineCategoryId ||
        JSON.stringify(this.selectedTags) !== JSON.stringify(this.baselineTags));
    if (this.mode === 'new_topic' || editedTags) {
      const category = this.selectedCategoryId;
      const tags = this.selectedTags.slice();
      const choices = await DiscourseClient.searchTags('', category, tags);
      if (this.disposed || this.editorGeneration !== ArkWebApiBridge.shared().getSessionGen() ||
        this.selectedCategoryId !== category ||
        JSON.stringify(tags) !== JSON.stringify(this.selectedTags) || this.rawText.trim() !== trimmedRaw ||
        this.titleText.trim() !== trimmedTitle) {
        this.submitting = false;
        this.errorBanner = '内容或账号已变更，请重新确认';
        return;
      }
      const hint = choices === null ? '暂时无法核对分类标签，草稿已保留，请稍后重试' :
        (tags.length > choices.maxTags ? '此分类最多可选 ' + choices.maxTags.toString() + ' 个标签' : choices.ruleHint());
      if (hint.length > 0) {
        this.errorBanner = hint;
        this.submitting = false;
        this.previewMode = false;
        return;
      }
    }
    if (this.mode === 'new_topic') {
      const res: ApiResult<number> = await DiscourseClient.createTopic(
        trimmedTitle,
        trimmedRaw,
        this.selectedCategoryId,
        this.selectedTags
      );
      if (this.staleSubmit()) {
        return;
      }
      this.submitting = false;
      if (res.ok && res.data !== null && res.data >= 0) {
        this.finishSubmittedDraft();
        this.dismissKeyboard();
        this.onSubmittedTopic(res.data);
      } else if (res.challengeRequired) {
        this.onChallengeRequired();
      } else {
        this.errorBanner = res.errorMessage.length > 0 ? res.errorMessage : '发布失败，请检查标题和内容长度';
      }
      return;
    }

    if (this.mode === 'new_pm') {
      const recipients: string[] = this.parsedRecipients();
      const res: ApiResult<number> = await DiscourseClient.createPrivateMessage(trimmedTitle, trimmedRaw, recipients);
      if (this.staleSubmit()) {
        return;
      }
      this.submitting = false;
      if (res.ok && res.data !== null && res.data >= 0) {
        this.finishSubmittedDraft();
        this.dismissKeyboard();
        if (res.data === 0) {
          this.onToast('私信已提交审核，通过后将发送');
          this.onClose();
        } else {
          this.onSubmittedTopic(res.data);
        }
      } else if (res.challengeRequired) {
        this.onChallengeRequired();
      } else {
        this.errorBanner = res.errorMessage.length > 0 ? res.errorMessage : '发送私信失败';
      }
      return;
    }

    if (this.mode === 'edit') {
      const editingOp: boolean = this.isEditingTopicOpHeader();
      const metaChanged: boolean = editingOp && this.hasTopicMetaEdits();
      const bodyChanged: boolean = !editingOp || trimmedRaw !== this.baselineRaw.trim();

      if (metaChanged) {
        const isRegularTopic: boolean = this.initialCategoryId > 0;
        const metaRes: ApiResult<boolean> = await DiscourseClient.editTopicMeta(
          this.topicId,
          trimmedTitle,
          isRegularTopic ? this.selectedCategoryId : 0,
          isRegularTopic ? this.selectedTags : []
        );
        if (this.staleSubmit()) {
          return;
        }
        if (!metaRes.ok) {
          this.submitting = false;
          if (metaRes.challengeRequired) {
            this.onChallengeRequired();
          } else {
            this.errorBanner = metaRes.errorMessage.length > 0 ? metaRes.errorMessage : '标题/分类/标签修改失败';
          }
          return;
        }
        this.baselineTitle = trimmedTitle;
        this.baselineCategoryId = this.selectedCategoryId;
        this.baselineTags = this.selectedTags.slice();
        this.editMetaSavedPartially = true;
      }

      if (bodyChanged) {
        const res: ApiResult<PostItem> = await DiscourseClient.editPost(
          this.editPostId,
          trimmedRaw,
          this.editReason.trim()
        );
        if (this.staleSubmit()) {
          return;
        }
        this.submitting = false;
        if (!res.ok) {
          if (res.challengeRequired) {
            this.onChallengeRequired();
          } else {
            this.errorBanner = res.errorMessage.length > 0 ? res.errorMessage : '保存编辑失败';
          }
          return;
        }
        const floor: number = res.data !== null
          ? res.data.postNumber
          : (this.resolvedEditPostNumber > 0 ? this.resolvedEditPostNumber : this.replyToPostNumber);
        this.dismissKeyboard();
        this.onSubmittedReplyOrEdit(this.topicId, floor, res.data);
      } else {
        this.submitting = false;
        this.dismissKeyboard();
        const floor: number = this.resolvedEditPostNumber > 0
          ? this.resolvedEditPostNumber
          : (this.replyToPostNumber > 0 ? this.replyToPostNumber : 1);
        this.onSubmittedReplyOrEdit(this.topicId, floor, null);
      }
      return;
    }

    const res: ApiResult<PostItem> = await DiscourseClient.createReply(
      this.topicId,
      trimmedRaw,
      this.replyToPostNumber
    );
    if (this.staleSubmit()) {
      return;
    }
    this.submitting = false;
    if (res.ok) {
      this.finishSubmittedDraft();
      this.dismissKeyboard();
      if (res.data === null || (res.data.id <= 0 && res.data.postNumber <= 0)) {
        this.onToast('回复已提交审核，通过后将自动显示');
        this.onClose();
        return;
      }
      const floor: number = res.data.postNumber;
      this.onSubmittedReplyOrEdit(this.topicId, floor, res.data);
    } else if (res.challengeRequired) {
      this.onChallengeRequired();
    } else {
      this.errorBanner = res.errorMessage.length > 0 ? res.errorMessage : '发送回复失败';
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        Column() {
        // 50vp 极简顶栏（v1.1.58 Plan A：主操作下沉至贴键盘底栏，右上角展示草稿/未保存状态与字数）
        Row() {
          Stack({ alignContent: Alignment.Center }) {
            LinDoIcon({ name: 'ArrowLeft', sizeVp: 20, color: this.palette.inkPrimary })
          }
          .width(48)
          .height(48)
          .enabled(!this.submitting)
          .onClick(() => {
            this.handleBackTap();
          })

          Text(this.getHeaderTitle())
            .layoutWeight(1)
            .fontSize(16)
            .fontWeight(600)
            .fontColor(this.palette.inkPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.topDraftStatusText().length > 0) {
            Row({ space: 5 }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.palette.brandGold)
              Text(this.topDraftStatusText())
                .fontSize(11.5)
                .fontColor(this.palette.inkSecondary)
                .maxLines(1)
            }
            .alignItems(VerticalAlign.Center)
            .margin({ right: 4 })
          }

          if (this.lengthHintText().length > 0) {
            Text(this.lengthHintText())
              .fontSize(11)
              .fontColor(this.palette.inkTertiary)
              .margin({ right: 2 })
          }

          if (this.mode !== 'edit' && (this.hasUnsavedEdits() || this.cloudMatches || this.cloudConflict !== null)) {
            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Trash', sizeVp: 16, color: this.palette.inkTertiary })
            }
            .width(34)
            .height(34)
            .enabled(!this.submitting)
            .onClick(() => {
              this.dismissKeyboard();
              this.showDiscardDraftDialog = true;
            })
          }
        }
        .width('100%')
        .height(50 + this.topAvoidVp)
        .padding({ left: 0, right: 14, top: this.topAvoidVp })
        .backgroundColor(this.palette.cardSurface)
        .alignItems(VerticalAlign.Center)

        Divider().color(this.palette.hairline).strokeWidth(0.5)

        if (this.cloudConflict !== null) {
          Row({ space: 8 }) {
            Text('其他设备有更新的草稿版本')
              .layoutWeight(1)
              .fontColor(this.palette.inkPrimary)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Button('恢复该版本')
              .type(ButtonType.Capsule)
              .height(28)
              .fontSize(12)
              .fontWeight(600)
              .backgroundColor(this.palette.publishBtnBg)
              .fontColor(this.palette.publishBtnContent)
              .onClick(() => this.resolveCloudConflict(true))
            Button('忽略')
              .type(ButtonType.Capsule)
              .height(28)
              .fontSize(12)
              .backgroundColor(this.palette.cardSurface)
              .fontColor(this.palette.inkSecondary)
              .border({ width: 0.5, color: this.palette.hairline })
              .onClick(() => this.resolveCloudConflict(false))
          }
          .width('100%')
          .padding({ left: 16, right: 14, top: 7, bottom: 7 })
          .backgroundColor(this.palette.subtleSurface)
          .alignItems(VerticalAlign.Center)
          Divider().color(this.palette.hairline).strokeWidth(0.5)
        }
        if (this.errorBanner.length > 0) {
          Row({ space: 8 }) {
            LinDoIcon({ name: 'AlertTriangle', sizeVp: 15, color: this.palette.dangerText })
            Text(this.errorBanner)
              .layoutWeight(1)
              .fontSize(12.5)
              .fontColor(this.palette.dangerText)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(this.palette.dangerBg)
          .transition(this.barRevealTransition(true))
        }

        // 头部字段区：无边框版块 | 0.5×15vp 发丝竖线 | 官方图标标签行 + 17.5fp Bold 无边框标题（私信主贴编辑隐藏版块与标签行）
        if (this.mode === 'new_topic' || this.isEditingTopicOpHeader()) {
          Column({ space: 6 }) {
            if (this.showCategoryAndTagsRow()) {
              Row({ space: 10 }) {
                Row({ space: 5 }) {
                  LinDoIcon({
                    name: this.selectedCategoryIcon(),
                    sizeVp: 14,
                    color: this.selectedCategoryColor()
                  })
                  if (this.selectedCategoryRestricted()) {
                    LinDoIcon({ name: 'FaLock', sizeVp: 11, color: this.palette.inkSecondary })
                  }
                  Text(this.selectedCategoryName())
                    .fontSize(13.5)
                    .fontWeight(600)
                    .fontColor(this.resolveSelectedCategory() !== null ? this.palette.inkPrimary : this.palette.inkSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  LinDoIcon({ name: 'ChevronDown', sizeVp: 12.5, color: this.palette.inkTertiary })
                }
                .padding({ top: 6, bottom: 6 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.dismissKeyboard();
                  this.showCategorySheet = true;
                })

                Column()
                  .width(0.5)
                  .height(15)
                  .backgroundColor(this.palette.hairline)

                Scroll() {
                  Row({ space: 10 }) {
                    ForEach(this.selectedTags, (tag: string) => {
                      Row({ space: 4 }) {
                        LinDoIcon({
                          name: this.tagVisualIcon(tag),
                          sizeVp: 11.5,
                          color: this.tagVisualColor(tag)
                        })
                        Text(tag)
                          .fontSize(13)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.inkPrimary)
                        LinDoIcon({ name: 'Close', sizeVp: 11, color: this.palette.inkTertiary })
                      }
                      .padding({ top: 5, bottom: 5 })
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => {
                        this.toggleTagSelection(tag);
                      })
                    }, (tag: string) => 'sel_tag_' + tag)

                    Row({ space: 4 }) {
                      LinDoIcon({ name: 'Plus', sizeVp: 13, color: this.palette.inkSecondary })
                      Text(this.tagActionLabel())
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.inkSecondary)
                    }
                    .padding({ top: 5, bottom: 5 })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.dismissKeyboard();
                      this.showTagSheet = true;
                      if (this.tagSuggestions.length === 0) {
                        this.triggerTagSearch('');
                      }
                    })
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Divider().color(this.palette.hairline).strokeWidth(0.5)
            }

            Row({ space: 8 }) {
              TextInput({ text: this.titleText, placeholder: '输入话题标题…' })
                .layoutWeight(1)
                .height(44)
                .fontSize(17.5 * this.fontScale)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.submitAttempted && this.titleValidationHint().length > 0 ? this.palette.dangerText : this.palette.inkTertiary)
                .backgroundColor(Color.Transparent)
                .padding({ left: 0, right: 0 })
                .onChange((val: string) => {
                  this.titleText = val.replace(/[\r\n]+/g, ' ');
                  this.notifyTypingActivityThrottled();
                  this.scheduleSaveDraft();
                })

              if (this.submitAttempted && this.titleValidationHint().length > 0) {
                Text(this.titleValidationHint())
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.dangerText)
                  .maxLines(1)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.isEditingTopicOpHeader()) {
              Row({ space: 4 }) {
                Text('编辑原因：')
                  .fontSize(12)
                  .fontColor(this.palette.inkTertiary)
                TextInput({ text: this.editReason, placeholder: '选填（例如：修正错别字 / 补充配置说明）' })
                  .layoutWeight(1)
                  .height(34)
                  .maxLength(120)
                  .fontSize(12.5)
                  .fontColor(this.palette.inkPrimary)
                  .placeholderColor(this.palette.inkTertiary)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .onChange((val: string) => {
                    this.editReason = val;
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 4 })
          .backgroundColor(this.palette.cardSurface)

          Divider()
            .color(this.submitAttempted && this.titleValidationHint().length > 0 ? this.palette.dangerText : this.palette.hairline)
            .strokeWidth(this.submitAttempted && this.titleValidationHint().length > 0 ? 0.9 : 0.5)
        } else if (this.hasReplyBanner()) {
          // 1:1 对齐 Android 回复目标折叠卡片（2vp 金线 + 头像 + 可展开摘录；软键盘弹起且未展开时自动收紧单行，预留充足输入视野 LD-116）
          Column() {
            Row({ space: 0 }) {
              Column()
                .width(2)
                .height(this.replyContextSnippet().length > 0 ? (this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 24 : 36) : 20)
                .backgroundColor(this.palette.brandGold)
                .margin({
                  top: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 5 : 8,
                  bottom: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 5 : 8
                })

              Column({ space: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 2 : 4 }) {
                Row({ space: 6 }) {
                  if (this.replyToUsername.trim().length > 0) {
                    SmartAvatar({
                      avatarTemplate: '',
                      username: this.replyToUsername.trim(),
                      sizeVp: 19,
                      palette: this.palette
                    })
                  }
                  Text(this.replyContextLabel())
                    .layoutWeight(1)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (this.replyContextSnippet().length > 0) {
                    Stack({ alignContent: Alignment.Center }) {
                      LinDoIcon({
                        name: 'ChevronDown',
                        sizeVp: 14,
                        color: this.palette.inkTertiary
                      })
                    }
                    .width(16)
                    .height(16)
                    .rotate({ angle: this.replyContextExpanded ? 180 : 0 })
                    .animation(this.animEnabled() ? { duration: 180, curve: Curve.FastOutSlowIn } : { duration: 0 })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.replyContextSnippet().length > 0) {
                  Text(this.replyContextSnippet())
                    .fontSize(this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 12.2 : 13)
                    .lineHeight(this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 16.5 : 18.5)
                    .fontColor(this.palette.inkPrimary)
                    .opacity(0.84)
                    .maxLines(this.replyContextExpanded ? 6 : (this.keyboardHeightVp > 0 ? 1 : 2))
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .layoutWeight(1)
              .padding({
                left: 11,
                right: 11,
                top: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 5 : 8,
                bottom: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 5 : 8
              })
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .borderRadius({ topRight: 10, bottomRight: 10 })
            .backgroundColor(this.palette.subtleSurface)
            .alignItems(VerticalAlign.Top)
            .onClick(() => {
              if (this.replyContextSnippet().length > 0) {
                this.replyContextExpanded = !this.replyContextExpanded;
              }
            })
          }
          .width('100%')
          .padding({
            left: 16,
            right: 16,
            top: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 4 : 8,
            bottom: this.keyboardHeightVp > 0 && !this.replyContextExpanded ? 4 : 8
          })
          .backgroundColor(this.palette.cardSurface)
          .border({ width: { bottom: 0.5 }, color: this.palette.hairline })
        } else if (this.mode === 'new_pm') {
          Column({ space: 6 }) {
            if (this.parsedRecipients().length > 0) {
              Scroll() {
                Row({ space: 6 }) {
                  ForEach(this.parsedRecipients(), (uname: string) => {
                    Row({ space: 5 }) {
                      Text('@' + uname)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.activeChipText)
                      LinDoIcon({ name: 'Close', sizeVp: 10.5, color: this.palette.activeChipText })
                    }
                    .padding({ left: 9, right: 8, top: 4, bottom: 4 })
                    .borderRadius(12)
                    .backgroundColor(this.palette.activeChipBg)
                    .onClick(() => {
                      this.removeRecipientChip(uname);
                    })
                  }, (uname: string) => 'pm_rec_' + uname)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }

            Row({ space: 8 }) {
              TextInput({ text: this.recipientsText, placeholder: '收件人用户名（多个用逗号分隔）' })
                .layoutWeight(1)
                .height(38)
                .fontSize(14)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.palette.inkTertiary)
                .backgroundColor(this.palette.subtleSurface)
                .borderRadius(10)
                .padding({ left: 12, right: 12 })
                .onChange((val: string) => {
                  this.recipientsText = val;
                  this.notifyTypingActivityThrottled();
                  this.scheduleSaveDraft();
                })

              Row({ space: 4 }) {
                LinDoIcon({ name: 'AtSign', sizeVp: 14, color: this.palette.inkPrimary })
                Text('找人')
                  .fontSize(12.5)
                  .fontColor(this.palette.inkPrimary)
              }
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(10)
              .backgroundColor(this.palette.subtleSurface)
              .onClick(() => {
                this.mentionTargetRecipients = true;
                this.showMentionPanel = !this.showMentionPanel;
                if (this.showMentionPanel && this.mentionUsers.length === 0) {
                  this.triggerMentionSearch('');
                }
              })
            }
            .width('100%')

            TextInput({ text: this.titleText, placeholder: '私信主题…' })
              .width('100%')
              .height(42)
              .fontSize(17.5 * this.fontScale)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.palette.inkTertiary)
              .backgroundColor(Color.Transparent)
              .padding({ left: 0, right: 0 })
              .onChange((val: string) => {
                this.titleText = val.replace(/[\r\n]+/g, ' ');
                this.notifyTypingActivityThrottled();
                this.scheduleSaveDraft();
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 10, bottom: 4 })
          .backgroundColor(this.palette.cardSurface)

          Divider().color(this.palette.hairline).strokeWidth(0.5)
        } else if (this.mode === 'edit') {
          Column({ space: 4 }) {
            if (this.resolvedEditPostNumber === 1 && this.initialTitle.trim().length > 0) {
              Text(this.initialTitle)
                .width('100%')
                .fontSize(17.5 * this.fontScale)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.inkPrimary)
                .maxLines(2)
            }
            Row({ space: 4 }) {
              Text('编辑原因：')
                .fontSize(12)
                .fontColor(this.palette.inkTertiary)
              TextInput({ text: this.editReason, placeholder: '选填（例如：修正错别字 / 补充配置说明）' })
                .layoutWeight(1)
                .height(34)
                .maxLength(120)
                .fontSize(12.5)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.palette.inkTertiary)
                .backgroundColor(Color.Transparent)
                .padding({ left: 0, right: 0 })
                .onChange((val: string) => {
                  this.editReason = val;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: 4 })
          .backgroundColor(this.palette.cardSurface)

          Divider().color(this.palette.hairline).strokeWidth(0.5)
        }

        // 正文编辑区 / Markdown 预览区
        if (this.loadingInitial) {
          Column() {
            LinDoLoadingIndicator({
              label: '正在加载原文',
              palette: this.palette,
              enableAnimations: this.animEnabled()
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.previewMode) {
          Scroll() {
            Column({ space: 10 }) {
              if (this.rawText.trim().length === 0) {
                LinDoEmptyState({
                  message: '正文为空，点击下方「继续编辑」返回书写…',
                  actionLabel: '',
                  palette: this.palette,
                  enableAnimations: this.animEnabled()
                })
              } else {
                PostRichContent({
                  postId: 0,
                  cookedHtml: '',
                  markdownRaw: this.rawText,
                  polls: [],
                  palette: this.palette,
                  fontScale: this.fontScale,
                  bottomAvoidVp: this.bottomAvoidVp,
                  enableAnimations: this.animEnabled(),
                  onToast: (msg: string) => {
                    this.onToast(msg);
                  }
                })
              }
            }
            .width('100%')
            .padding({
              left: 16,
              right: 16,
              top: 14,
              bottom: 24 + (this.keyboardHeightVp > 0 ? 0 : this.bottomAvoidVp)
            })
          }
          .layoutWeight(1)
          .width('100%')
          .friction(HARMONY_LIST_FRICTION)
          .flingSpeedLimit(HARMONY_LIST_FLING_SPEED_LIMIT)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .backgroundColor(this.palette.cardSurface)
        } else {
          Column() {
            TextArea({
              text: this.rawText,
              placeholder: this.mode === 'reply' ? '写下你的回复… 支持 Markdown、代码块与贴图' : '说点什么… 支持 Markdown、代码块、引用与贴图'
            })
              .width('100%')
              .layoutWeight(1)
              .fontSize(15.5 * this.fontScale)
              .lineHeight(23.5 * this.fontScale)
              .fontColor(this.palette.inkPrimary)
              .placeholderColor(this.submitAttempted && this.bodyValidationHint().length > 0 ? this.palette.dangerText : this.palette.inkTertiary)
              .backgroundColor(Color.Transparent)
              .padding({ left: 16, right: 16, top: 12, bottom: 12 })
              .onTextSelectionChange((start: number, end: number) => {
                this.selectionStart = start;
                this.selectionEnd = end;
              })
              .onChange((val: string) => {
                this.applyRawWithHistory(val);
              })
          }
          .layoutWeight(1)
          .width('100%')
          .backgroundColor(this.palette.cardSurface)
        }

        // 行内输入 `@xxx` 实时头像自动补全条
        if (!this.previewMode && !this.showMentionPanel && this.inlineMentionUsers.length > 0) {
          Scroll() {
            Row({ space: 6 }) {
              LinDoIcon({ name: 'AtSign', sizeVp: 13.5, color: this.palette.brandGold })
              ForEach(this.inlineMentionUsers, (u: TopicUser) => {
                Row({ space: 5 }) {
                  SmartAvatar({
                    avatarTemplate: u.avatarTemplate,
                    username: u.username,
                    primaryGroupName: u.primaryGroupName,
                    flairUrl: u.flairUrl,
                    sizeVp: 18,
                    palette: this.palette
                  })
                  Text('@' + u.username + (u.name.trim().length > 0 && u.name.trim() !== u.username ? (' (' + u.name.trim() + ')') : ''))
                    .fontSize(12)
                    .fontColor(this.palette.inkPrimary)
                    .maxLines(1)
                }
                .padding({ left: 5, right: 9, top: 4, bottom: 4 })
                .borderRadius(14)
                .backgroundColor(this.palette.cardSurface)
                .border({ width: 0.6, color: this.palette.hairline })
                .onClick(() => {
                  this.applyInlineMentionSelection(u.username);
                })
              }, (u: TopicUser) => 'inl_m_' + u.username)
            }
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
          .transition(this.barRevealTransition(false))
        }

        // 行内输入 `:emoji` 实时表情自动补全条
        if (!this.previewMode && this.inlineEmojiMatches.length > 0) {
          Scroll() {
            Row({ space: 6 }) {
              LinDoIcon({ name: 'Smile', sizeVp: 13.5, color: this.palette.brandGold })
              ForEach(this.inlineEmojiMatches, (emo: LinuxDoEmojiItem) => {
                Row({ space: 4 }) {
                  if (emo.unicode.length > 0 && !LinuxDoEmojiCatalog.isCustomImageEmoji(emo.shortcode)) {
                    Text(emo.unicode).fontSize(14)
                  } else {
                    EchImage({
                      url: emo.resolvedImageUrl(),
                      imgWidth: 16,
                      imgHeight: 16,
                      radiusVp: 3,
                      fit: ImageFit.Contain,
                      placeholderBg: '#00000000'
                    })
                  }
                  Text(':' + emo.shortcode + ':')
                    .fontSize(11.5)
                    .fontColor(this.palette.inkSecondary)
                    .maxLines(1)
                }
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(14)
                .backgroundColor(this.palette.cardSurface)
                .border({ width: 0.6, color: this.palette.hairline })
                .onClick(() => {
                  this.applyInlineEmojiSelection(emo);
                })
              }, (emo: LinuxDoEmojiItem) => 'inl_e_' + emo.shortcode)
            }
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
          .transition(this.barRevealTransition(false))
        }

        // 已上传图片缩略图条 + 比例快捷调节（100% / 75% / 50%）
        if (!this.previewMode && this.uploadedImages.length > 0) {
          Scroll() {
            Row({ space: 10 }) {
              ForEach(this.uploadedImages, (imgItem: UploadedImageEntry) => {
                Row({ space: 8 }) {
                  EchImage({
                    url: imgItem.previewUrl,
                    imgWidth: 50,
                    imgHeight: 50,
                    radiusVp: 8,
                    fit: ImageFit.Cover,
                    placeholderBg: this.palette.subtleSurface
                  })
                  Column({ space: 4 }) {
                    Row({ space: 4 }) {
                      Text('100%')
                        .fontSize(10.5)
                        .fontWeight(imgItem.scalePct === 100 ? 600 : FontWeight.Normal)
                        .fontColor(imgItem.scalePct === 100 ? this.palette.activeChipText : this.palette.inkSecondary)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(8)
                        .backgroundColor(imgItem.scalePct === 100 ? this.palette.activeChipBg : this.palette.subtleSurface)
                        .onClick(() => {
                          this.applyUploadedImageScale(imgItem, 100);
                        })
                      Text('75%')
                        .fontSize(10.5)
                        .fontWeight(imgItem.scalePct === 75 ? 600 : FontWeight.Normal)
                        .fontColor(imgItem.scalePct === 75 ? this.palette.activeChipText : this.palette.inkSecondary)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(8)
                        .backgroundColor(imgItem.scalePct === 75 ? this.palette.activeChipBg : this.palette.subtleSurface)
                        .onClick(() => {
                          this.applyUploadedImageScale(imgItem, 75);
                        })
                      Text('50%')
                        .fontSize(10.5)
                        .fontWeight(imgItem.scalePct === 50 ? 600 : FontWeight.Normal)
                        .fontColor(imgItem.scalePct === 50 ? this.palette.activeChipText : this.palette.inkSecondary)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(8)
                        .backgroundColor(imgItem.scalePct === 50 ? this.palette.activeChipBg : this.palette.subtleSurface)
                        .onClick(() => {
                          this.applyUploadedImageScale(imgItem, 50);
                        })
                    }
                    Text(imgItem.width > 0 ? (imgItem.width.toString() + '×' + imgItem.height.toString()) : '已插图')
                      .fontSize(10.5)
                      .fontColor(this.palette.inkTertiary)
                  }
                  .alignItems(HorizontalAlign.Start)

                  Stack({ alignContent: Alignment.Center }) {
                    LinDoIcon({ name: 'Close', sizeVp: 13, color: this.palette.inkTertiary })
                  }
                  .width(24)
                  .height(24)
                  .onClick(() => {
                    this.removeUploadedImage(imgItem);
                  })
                }
                .padding(6)
                .borderRadius(10)
                .backgroundColor(this.palette.subtleSurface)
                .border({ width: 0.5, color: this.palette.hairline })
                .alignItems(VerticalAlign.Center)
              }, (imgItem: UploadedImageEntry) => imgItem.shortUrl + '_' + imgItem.scalePct.toString())
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(this.palette.cardSurface)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
        } else if (!this.previewMode && this.hasMarkdownImage()) {
          Row({ space: 8 }) {
            Text('插图比例')
              .fontSize(11.5)
              .fontColor(this.palette.inkTertiary)
            Text('100%')
              .fontSize(11.5)
              .fontWeight(this.latestImageScalePct() === 100 ? 600 : FontWeight.Normal)
              .fontColor(this.latestImageScalePct() === 100 ? this.palette.activeChipText : this.palette.inkSecondary)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor(this.latestImageScalePct() === 100 ? this.palette.activeChipBg : this.palette.subtleSurface)
              .onClick(() => {
                this.applyLatestImageScale(100);
              })
            Text('75%')
              .fontSize(11.5)
              .fontWeight(this.latestImageScalePct() === 75 ? 600 : FontWeight.Normal)
              .fontColor(this.latestImageScalePct() === 75 ? this.palette.activeChipText : this.palette.inkSecondary)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor(this.latestImageScalePct() === 75 ? this.palette.activeChipBg : this.palette.subtleSurface)
              .onClick(() => {
                this.applyLatestImageScale(75);
              })
            Text('50%')
              .fontSize(11.5)
              .fontWeight(this.latestImageScalePct() === 50 ? 600 : FontWeight.Normal)
              .fontColor(this.latestImageScalePct() === 50 ? this.palette.activeChipText : this.palette.inkSecondary)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor(this.latestImageScalePct() === 50 ? this.palette.activeChipBg : this.palette.subtleSurface)
              .onClick(() => {
                this.applyLatestImageScale(50);
              })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: 6 })
          .backgroundColor(this.palette.cardSurface)
          .alignItems(VerticalAlign.Center)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
        }

        // @提及快速搜索条
        if (!this.previewMode && this.showMentionPanel) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              TextInput({ text: this.mentionSearchText, placeholder: '输入用户名搜索社区成员…' })
                .layoutWeight(1)
                .height(34)
                .fontSize(13)
                .fontColor(this.palette.inkPrimary)
                .placeholderColor(this.palette.inkTertiary)
                .backgroundColor(this.palette.cardSurface)
                .borderRadius(8)
                .padding({ left: 10, right: 10 })
                .onChange((val: string) => {
                  this.mentionSearchText = val;
                  this.triggerMentionSearch(val);
                })

              Text(LinDoCopy.CLOSE)
                .fontSize(12.5)
                .fontColor(this.palette.inkSecondary)
                .padding(6)
                .onClick(() => {
                  this.showMentionPanel = false;
                })
            }
            .width('100%')

            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.mentionUsers, (u: TopicUser) => {
                  Row({ space: 6 }) {
                    SmartAvatar({
                      avatarTemplate: u.avatarTemplate,
                      username: u.username,
                      primaryGroupName: u.primaryGroupName,
                      flairUrl: u.flairUrl,
                      sizeVp: 22,
                      palette: this.palette
                    })
                    Text('@' + u.username)
                      .fontSize(12.5)
                      .fontColor(this.palette.inkPrimary)
                  }
                  .padding({ left: 8, right: 10, top: 5, bottom: 5 })
                  .borderRadius(14)
                  .backgroundColor(this.palette.cardSurface)
                  .onClick(() => {
                    if (this.mentionTargetRecipients) {
                      const prev: string = this.recipientsText.trim();
                      this.recipientsText = prev.length > 0 ? (prev + ', ' + u.username) : u.username;
                    } else {
                      this.appendText('@' + u.username + ' ');
                    }
                    this.showMentionPanel = false;
                    this.scheduleSaveDraft();
                  })
                }, (u: TopicUser) => 'mention_' + u.username)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor(this.palette.subtleSurface)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
          .transition(this.barRevealTransition(false))
        }

        // 底部 46vp 创作工具栏：左侧 8 按钮 + 内联校验提示 + 右侧「工具」按钮
        if (!this.previewMode) {
          Row({ space: 6 }) {
            Scroll() {
              Row({ space: 2 }) {
                Stack({ alignContent: Alignment.Center }) {
                  if (this.uploadingImage) {
                    LoadingProgress().width(16).height(16).color(this.palette.brandGold)
                  } else {
                    LinDoIcon({ name: 'Image', sizeVp: 18, color: this.palette.inkSecondary })
                  }
                }
                .width(38)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.dismissKeyboard();
                  this.pickAndUploadImages();
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Smile', sizeVp: 18, color: this.showEmojiSheet ? this.palette.brandGold : this.palette.inkSecondary })
                }
                .width(38)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.dismissKeyboard();
                  this.showEmojiSheet = true;
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'AtSign', sizeVp: 18, color: this.showMentionPanel ? this.palette.brandGold : this.palette.inkSecondary })
                }
                .width(38)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.mentionTargetRecipients = false;
                  this.showMentionPanel = !this.showMentionPanel;
                  if (this.showMentionPanel && this.mentionUsers.length === 0) {
                    this.triggerMentionSearch('');
                  }
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Link', sizeVp: 18, color: this.showLinkSheet ? this.palette.brandGold : this.palette.inkSecondary })
                }
                .width(38)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.dismissKeyboard();
                  this.showLinkSheet = true;
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Bold', sizeVp: 18, color: this.palette.inkSecondary })
                }
                .width(38)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.appendText('**加粗文字**');
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Code', sizeVp: 18, color: this.showCodeLangSheet ? this.palette.brandGold : this.palette.inkSecondary })
                }
                .width(38)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.dismissKeyboard();
                  this.showCodeLangSheet = true;
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Undo', sizeVp: 17, color: this.canUndo ? this.palette.inkPrimary : this.palette.inkTertiary })
                }
                .width(36)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.performUndo();
                })

                Stack({ alignContent: Alignment.Center }) {
                  LinDoIcon({ name: 'Redo', sizeVp: 17, color: this.canRedo ? this.palette.inkPrimary : this.palette.inkTertiary })
                }
                .width(36)
                .height(40)
                .borderRadius(8)
                .onClick(() => {
                  this.performRedo();
                })
              }
              .alignItems(VerticalAlign.Center)
            }
            .layoutWeight(1)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'AppsGrid', sizeVp: 18, color: this.showToolsSheet ? this.palette.brandGold : this.palette.inkSecondary })
            }
            .width(36)
            .height(38)
            .borderRadius(8)
            .backgroundColor(this.showToolsSheet ? this.palette.activeChipBg : Color.Transparent)
            .onClick(() => {
              this.dismissKeyboard();
              this.showToolsSheet = true;
            })

            Column()
              .width(0.6)
              .height(20)
              .backgroundColor(this.palette.hairline)

            Stack({ alignContent: Alignment.Center }) {
              LinDoIcon({ name: 'Eye', sizeVp: 18, color: this.palette.inkSecondary })
            }
            .width(36)
            .height(38)
            .borderRadius(8)
            .onClick(() => {
              this.dismissKeyboard();
              this.previewMode = true;
            })

            Row({ space: 5 }) {
              if (this.submitting) {
                LinDoMascot({
                  state: 'loading',
                  compact: true,
                  sizeVp: 17,
                  animate: true,
                  enableAnimations: this.animEnabled()
                })
              } else {
                Text(this.submitActionLabel())
                  .fontSize(13)
                  .fontWeight(600)
                  .fontColor(this.canSubmit() ? this.palette.publishBtnContent : this.palette.inkTertiary)
                  .maxLines(1)
              }
            }
            .height(34)
            .constraintSize({ minWidth: 54 })
            .padding({ left: 13, right: 13 })
            .borderRadius(17)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.canSubmit() ? this.palette.publishBtnBg : this.palette.subtleSurface)
            .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
            .onClick(() => {
              this.requestSubmitComposer();
            })
          }
          .width('100%')
          .constraintSize({ minHeight: 50 })
          .padding({ left: 6, right: 10, top: 5, bottom: 5 + (this.keyboardHeightVp > 0 ? 0 : this.bottomAvoidVp) })
          .backgroundColor(this.palette.cardSurface)
          .alignItems(VerticalAlign.Center)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
        } else {
          // 预览态贴底操作栏（v1.1.58 Plan A：左侧「继续编辑」胶囊 + 右侧主提交胶囊）
          Row({ space: 10 }) {
            Row({ space: 6 }) {
              LinDoIcon({ name: 'Edit', sizeVp: 15, color: this.palette.inkPrimary })
              Text('继续编辑')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.inkPrimary)
            }
            .height(38)
            .padding({ left: 14, right: 14 })
            .borderRadius(19)
            .backgroundColor(this.palette.subtleSurface)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.previewMode = false;
            })

            Blank()

            Row({ space: 6 }) {
              if (this.submitting) {
                LinDoMascot({
                  state: 'loading',
                  compact: true,
                  sizeVp: 18,
                  animate: true,
                  enableAnimations: this.animEnabled()
                })
              } else {
                Text(this.submitActionLabel())
                  .fontSize(13.5)
                  .fontWeight(600)
                  .fontColor(this.canSubmit() ? this.palette.publishBtnContent : this.palette.inkTertiary)
              }
            }
            .height(38)
            .constraintSize({ minWidth: 76 })
            .padding({ left: 18, right: 18 })
            .borderRadius(19)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.canSubmit() ? this.palette.publishBtnBg : this.palette.subtleSurface)
            .animation(this.animEnabled() ? { duration: 160, curve: Curve.EaseOut } : { duration: 0 })
            .onClick(() => {
              this.requestSubmitComposer();
            })
          }
          .width('100%')
          .constraintSize({ minHeight: 54 })
          .padding({ left: 14, right: 14, top: 8, bottom: 8 + (this.keyboardHeightVp > 0 ? 0 : this.bottomAvoidVp) })
          .backgroundColor(this.palette.cardSurface)
          .alignItems(VerticalAlign.Center)
          .border({ width: { top: 0.5 }, color: this.palette.hairline })
        }
        }
        .width('100%')
        .constraintSize({ maxWidth: 820 })
        .enabled(!this.submitting)
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Center)
      .backgroundColor(this.palette.cardSurface)

      if (this.showCategorySheet) {
        ComposerCategoryPickerSheet({
          categories: this.categories,
          selectedCategoryId: this.selectedCategoryId,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.animEnabled(),
          onSelect: (categoryId: number) => {
            if (this.selectedCategoryId !== categoryId) {
              this.selectedCategoryId = categoryId;
              this.selectedTags = [];
              this.tagSuggestions = [];
              this.tagRules = null;
              this.tagHint = '';
              this.tagMax = 5;
              this.submitAttempted = false;
              this.applyCategoryTemplateIfEligible(categoryId);
              this.scheduleSaveDraft();
            }
          },
          onDismiss: () => {
            this.showCategorySheet = false;
          }
        })
      }

      if (this.showTagSheet) {
        ComposerTagPickerSheet({
          selectedTags: this.selectedTags,
          ruleHint: this.tagHint,
          maxTags: this.tagMax,
          disabledTags: this.tagRules ? this.tagRules.disabled : [],
          allowCreate: this.canCreateTag && this.tagRules !== null && !this.tagHint && !this.tagLoading,
          fontScale: this.fontScale,
          tagSearchText: this.tagSearchText,
          suggestions: this.tagSuggestions,
          loading: this.tagLoading,
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.animEnabled(),
          onChangeSearch: (q: string) => {
            this.tagSearchText = q;
            this.scheduleTagSearch(q);
          },
          onToggleTag: (tag: string) => {
            this.toggleTagSelection(tag);
          },
          onDismiss: () => {
            this.dismissTagSheet();
          }
        })
      }

      if (this.showLinkSheet) {
        ComposerLinkPickerSheet({
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.animEnabled(),
          onInsertLink: (markdownLink: string) => {
            this.appendText(markdownLink);
            this.showLinkSheet = false;
          },
          onDismiss: () => {
            this.showLinkSheet = false;
          }
        })
      }

      if (this.showCodeLangSheet) {
        ComposerCodeLangSheet({
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.animEnabled(),
          onSelectLang: (langId: string) => {
            this.showCodeLangSheet = false;
            this.appendBlockSnippet('```' + langId + '\n\n```');
          },
          onDismiss: () => {
            this.showCodeLangSheet = false;
          }
        })
      }

      if (this.showEmojiSheet) {
        ComposerEmojiPickerSheet({
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.animEnabled(),
          onSelectEmoji: (shortcodeMarkdown: string) => {
            this.appendText(shortcodeMarkdown + ' ');
          },
          onDismiss: () => {
            this.showEmojiSheet = false;
          }
        })
      }

      if (this.showTemplates) {
        ChatToolSheet({
          mode: 'template', palette: this.palette, bottomAvoidVp: this.bottomAvoidVp,
          enableAnimations: this.animEnabled(), forumTopicId: this.topicId,
          channelTitle: this.titleText || this.initialTitle, replyUsername: this.replyToUsername,
          currentUsername: this.currentUsername,
          onInsertText: (snippet: string) => {
            this.insertTemplate(snippet);
            this.showTemplates = false;
          },
          onDismiss: () => { this.showTemplates = false; },
          onChangeMode: () => { this.showTemplates = false; },
          onChallengeRequired: () => { this.onChallengeRequired(); }
        })
      }

      if (this.showToolsSheet) {
        ComposerToolsSheet({
          canUseTemplates: this.canUseTemplates,
          onOpenTemplates: () => {
            this.showToolsSheet = false;
            this.showTemplates = true;
          },
          palette: this.palette,
          bottomAvoidVp: this.bottomAvoidVp,
          canQuoteOp: this.mode === 'reply' && this.opCookedHtml.trim().length > 0,
          isFirstPost: this.mode === 'new_topic' || this.isEditingTopicOpHeader(),
          enableAnimations: this.animEnabled(),
          onInsertSnippet: (snippet: string) => {
            this.appendBlockSnippet(snippet);
            this.showToolsSheet = false;
          },
          onInsertInline: (snippet: string) => {
            this.appendText(snippet);
            this.showToolsSheet = false;
          },
          onOpenCodeLang: () => {
            this.showToolsSheet = false;
            this.showCodeLangSheet = true;
          },
          onQuoteOp: () => {
            const q: string = buildDiscourseQuote(
              this.opUsername.trim().length > 0 ? this.opUsername : '楼主',
              1,
              this.topicId,
              this.opCookedHtml
            );
            this.appendBlockSnippet(q.trim());
            this.showToolsSheet = false;
          },
          onFormatPangu: () => {
            const nextRaw: string = ForumComposerMarkup.formatPanguSpacing(this.rawText);
            if (nextRaw !== this.rawText) {
              this.applyRawWithHistory(nextRaw);
              this.onToast('已优化中英文混排间距');
            } else {
              this.onToast('排版已符合中英文间距规范');
            }
            this.showToolsSheet = false;
          },
          onDismiss: () => {
            this.showToolsSheet = false;
          }
        })
      }

      if (this.showUploadAbortDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showUploadAbortDialog = false;
            })

          Column({ space: 12 }) {
            Text(UPLOAD_ABORT_CONFIRM_TITLE)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text(UPLOAD_ABORT_CONFIRM_DETAIL)
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(UPLOAD_ABORT_WAIT_BUTTON)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.showUploadAbortDialog = false;
                })

              Button(UPLOAD_ABORT_CONFIRM_BUTTON)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.showUploadAbortDialog = false;
                  this.dismissKeyboard();
                  this.uploadController.abortAll();
                  if (this.mode !== 'edit') {
                    const cleanRaw: string = stripUnfinishedUploadPlaceholders(this.rawText);
                    if (cleanRaw.trim().length > 0 || this.titleText.trim().length > 0 || (this.mode === 'new_pm' && this.recipientsText.trim().length > 0)) {
                      this.writeDraftNow();
                    } else {
                      this.deleteActiveDrafts();
                    }
                  }
                  this.closeComposerRespectingPartialEdit();
                })
            }
            .width('100%')
          }
          .width('86%')
          .constraintSize({ maxWidth: 370 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showDiscardDraftDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showDiscardDraftDialog = false;
            })

          Column({ space: 12 }) {
            Text('放弃当前草稿？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('放弃后将清除当前未发布草稿，此操作不可撤销。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.showDiscardDraftDialog = false;
                })

              Button('放弃草稿')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.showDiscardDraftDialog = false;
                  this.discardCurrentDraftDetached();
                  this.dismissKeyboard();
                  this.onClose();
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showDiscardEditDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showDiscardEditDialog = false;
            })

          Column({ space: 12 }) {
            Text('放弃当前修改？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('已编辑的内容尚未保存，返回后将丢弃本次改动。')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button('继续编辑')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.showDiscardEditDialog = false;
                })

              Button('放弃修改')
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.dangerBg)
                .fontColor(this.palette.dangerText)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.showDiscardEditDialog = false;
                  this.dismissKeyboard();
                  this.closeComposerRespectingPartialEdit();
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }

      if (this.showLotteryCostDialog) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .transition(this.scrimTransition())
            .onClick(() => {
              this.showLotteryCostDialog = false;
            })

          Column({ space: 12 }) {
            Text('确认发布抽奖话题？')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.inkPrimary)
              .width('100%')
            Text('发布包含「抽奖」标签的话题预计需消耗 ' + LinuxDoSiteRules.LOTTERY_TOPIC_COST_POINTS.toString() + ' 积分，确认继续发布吗？')
              .fontSize(13.5)
              .lineHeight(19)
              .fontColor(this.palette.inkSecondary)
              .width('100%')

            Row({ space: 10 }) {
              Button(LinDoCopy.CANCEL)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.subtleSurface)
                .fontColor(this.palette.inkPrimary)
                .fontSize(13.5)
                .onClick(() => {
                  this.showLotteryCostDialog = false;
                })

              Button(LinDoCopy.PUBLISH)
                .type(ButtonType.Capsule)
                .layoutWeight(1)
                .height(40)
                .backgroundColor(this.palette.publishBtnBg)
                .fontColor(this.palette.publishBtnContent)
                .fontSize(13.5)
                .fontWeight(600)
                .onClick(() => {
                  this.showLotteryCostDialog = false;
                  this.submitComposerConfirmed();
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(18)
          .borderRadius(20)
          .backgroundColor(this.palette.elevatedCardSurface)
          .transition(this.dialogCardTransition())
        }
        .width('100%')
        .height('100%')
        .transition(this.scrimTransition())
      }
    }
    .width('100%')
    .height('100%')
  }
}
