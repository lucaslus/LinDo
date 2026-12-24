// @contract
// Owned state:    none (pure markdown/table/poll snippets, inline trigger parser, preview DOM reconciler)
// Inputs/Events:  buildMarkdownTableSnippet, buildDiscoursePollSnippet, detectInlineComposerTrigger, reconcileCookedPreviewChildren
// Forbidden:      network I/O or mutating global drafts directly
// Log tag:        [desktop.composer.sections]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/composerExperienceFix.test.ts

import { pastedFeature } from "../../lib/guestAndLinks";
import React, { useCallback, useDeferredValue, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { MentionSuggestions } from "../MentionSuggestions";
import { ForumComposerTools } from "../ForumComposerTools";
import { expandForumTemplate } from "../../lib/composerTemplates";
import { getCurrentWebview } from "@tauri-apps/api/webview";
import { isImeComposingEvent, matchesShortcutCode, matchesShortcutKey } from "../../lib/imeGuard";
import { useImeSearchInput } from "../../lib/imeSearch";
import { setModalMotionPaused } from "../../lib/scrollActivity";
import {
  LinDoIcons,
  resolveOfficialCategoryVisual,
  resolveOfficialTagVisual,
} from "../LinDoIcons";
import type {
  CategoryMeta,
  CloudDraftItem,
  ComposerLaunchRequest,
  CustomEmojiItem,
  LocalDraftRecord,
  MentionUserCandidate,
  PostItemModel,
  TagChoiceOption,
  TagChoiceResult,
  UserProfile,
} from "../../lib/types";
import {
  type CommunitySearchHit,
  deleteCloudDraft,
  deleteLocalDraftInRust,
  fetchCategoryAllowedTags,
  fetchPostRawMarkdown,
  recordForumTemplateUse,
  fetchRecentTopicsForLinkPicker,
  fetchSingleCloudDraft,
  fetchSiteCustomEmojis,
  fetchTopicDetail,
  getCachedTopicDetail,
  hasViewerParticipatedInTopic,
  isLotteryTopicTags,
  lookupUploadShortUrls,
  publishReply,
  publishTopic,
  saveCloudDraft,
  saveLocalDraftInRust,
  searchTopicsForLinkPicker,
  searchUsersForMention,
  SiteError,
  updateExistingPost,
  updateTopicMetadata,
  uploadMediaToSite,
  cancelSiteUploadInRust,
} from "../../lib/api";
import { forumRecoveryAction } from "../../lib/verificationStatus";
import {
  buildUploadPlaceholder,
  extractSyncClipboardFiles,
  fileToPreparedUpload,
  formatUploadedMarkdown,
  handleComposerTextareaPaste,
  hasUnfinishedUploadPlaceholder,
  isImageMimeOrName,
  prepareDroppedPaths,
  stripUploadPlaceholders,
  type PreparedUploadFile,
} from "../../lib/composerMedia";
import { optimizePanguSpacing, prepareCookedHtml } from "../../lib/cooked";
import { renderDiscourseMarkdownPreview } from "../../lib/markdownPreview";
import { getCachedUploadShortUrl, observeCookedForumImages, useForumImageSrc } from "../../lib/forumMedia";
import { observeCookedRichContent } from "../../lib/richDecorators";
import { formatCompactCount, resolveCategoryVisual, resolveForumAssetUrl } from "../../lib/palette";
import { AvatarWithFlair, ConfirmDialog, isValidSearchQuery } from "../SecondaryScreens";


export interface ComposerModalProps {
  request: ComposerLaunchRequest;
  categories: CategoryMeta[];
  currentUser?: UserProfile | null;
  savedDraft?: LocalDraftRecord;
  localDraftKey?: string;
  presentation?: "modal" | "drawer";
  onTogglePresentation?: () => void;
  appendQuote?: { text: string; nonce: number } | null;
  exitGuardRef?: React.MutableRefObject<((proceed: () => void) => void) | null>;
  onClose: () => void;
  onTopicEdited: (topicId: number, changes: { title?: string; categoryId?: number; tags?: string[] }) => void;
  onPublished: (result: {
    topicId?: number;
    post?: PostItemModel | null;
    pendingReview?: boolean;
  }) => void;
  lastVerifiedAtMs?: number | null;
  onTriggerVerify: () => void;
}

export function normalizeDraftText(text: string): string {
  return (text || "").replace(/\r\n?/g, "\n").trim();
}

export function normalizeDraftTagsKey(tags: string[]): string {
  return [...tags]
    .map((t) => t.trim().toLowerCase())
    .filter(Boolean)
    .sort()
    .join(",");
}

export function matchesCloudDraft(remote: CloudDraftItem, request: ComposerLaunchRequest, value: Pick<LocalDraftRecord, "raw" | "title" | "tags" | "categoryId">) {
  if (remote.action !== request.action || normalizeDraftText(value.raw) !== normalizeDraftText(remote.raw)) return false;
  if (request.action === "REPLY") return (remote.replyToPostNumber ?? null) === (request.replyToPostNumber ?? null);
  return normalizeDraftText(value.title) === normalizeDraftText(remote.title) &&
    (remote.categoryId == null || remote.categoryId <= 0 || remote.categoryId === value.categoryId) &&
    normalizeDraftTagsKey(remote.tags) === normalizeDraftTagsKey(value.tags);
}

export const DEFAULT_SHEET_HEIGHT_RATIO = 0.76;
export const MIN_SHEET_HEIGHT_RATIO = 0.45;
export const MAX_SHEET_HEIGHT_RATIO = 0.94;
export const SHEET_HEIGHT_STORAGE_KEY = "lindo_composer_sheet_ratio";
export const COMPOSER_VIEW_MODE_STORAGE_KEY = "lindo_composer_view_mode";
export const RECENT_MENTIONS_STORAGE_KEY = "lindo.recent_mentions.v1";

export function loadRecentMentionCandidates(): MentionUserCandidate[] {
  try {
    if (typeof localStorage === "undefined") return [];
    const raw = localStorage.getItem(RECENT_MENTIONS_STORAGE_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter((u): u is MentionUserCandidate => Boolean(u && typeof u.username === "string" && u.username.trim()))
      .slice(0, 8);
  } catch {
    return [];
  }
}

export function rememberRecentMentionCandidate(user: MentionUserCandidate): void {
  if (!user.username.trim()) return;
  try {
    if (typeof localStorage === "undefined") return;
    const prev = loadRecentMentionCandidates().filter(
      (u) => u.username.toLowerCase() !== user.username.toLowerCase()
    );
    const next = [
      {
        username: user.username,
        name: user.name,
        avatarTemplate: user.avatarTemplate || "",
        isGroup: Boolean(user.isGroup),
      },
      ...prev,
    ].slice(0, 8);
    localStorage.setItem(RECENT_MENTIONS_STORAGE_KEY, JSON.stringify(next));
  } catch {
    // ignore storage quota errors
  }
}

export const QUICK_EMOJIS = [
  "😀", "😂", "🤣", "😊", "😍", "🤔", "😎", "🥳",
  "👍", "👏", "🙏", "🎉", "🔥", "❤️", "🚀", "💯",
  "😭", "😅", "🫡", "🤝", "✨", "💡", "⚠️", "✅",
  "🎉", "🙌", "💪", "🎯", "🧠", "⚡", "🐳", "🐧",
];

export const SITE_SHORTCODE_EMOJIS: Array<{ code: string; label: string }> = [
  { code: ":tieba_087:", label: "滑稽赞" },
  { code: ":distorted_face:", label: "融化" },
  { code: ":tada:", label: "庆祝" },
  { code: ":rocket:", label: "火箭" },
  { code: ":fire:", label: "火热" },
  { code: ":eyes:", label: "围观" },
  { code: ":thinking:", label: "思考" },
  { code: ":saluting_face:", label: "致敬" },
  { code: ":partying_face:", label: "撒花" },
  { code: ":100:", label: "满分" },
  { code: ":heart:", label: "爱心" },
  { code: ":pray:", label: "感谢" },
];

export const COMPOSER_CODE_LANGUAGES = [
  "bash",
  "python",
  "typescript",
  "javascript",
  "rust",
  "kotlin",
  "java",
  "go",
  "cpp",
  "sql",
  "json",
  "yaml",
  "html",
  "css",
  "dockerfile",
  "diff",
] as const;

export const COMPOSER_CALLOUT_KINDS: Array<{
  kind: "note" | "tip" | "info" | "warning" | "danger";
  label: string;
  color: string;
}> = [
  { kind: "note", label: "笔记", color: "#3B82F6" },
  { kind: "tip", label: "技巧", color: "#10B981" },
  { kind: "info", label: "信息", color: "#0EA5E9" },
  { kind: "warning", label: "警告", color: "#F59E0B" },
  { kind: "danger", label: "危险", color: "#EF4444" },
];

export function buildMarkdownTableSnippet(rows: number, cols: number): string {
  const safeCols = Math.max(2, Math.min(6, cols));
  const safeRows = Math.max(2, Math.min(8, rows));
  const headers = Array.from({ length: safeCols }, (_, i) => `列 ${i + 1}`);
  const sep = Array.from({ length: safeCols }, () => "---");
  const bodyLines = Array.from({ length: safeRows - 1 }, (_, r) =>
    `| ${Array.from({ length: safeCols }, (_c, c) => `行${r + 1}列${c + 1}`).join(" | ")} |`
  );
  return `| ${headers.join(" | ")} |\n| ${sep.join(" | ")} |\n${bodyLines.join("\n")}`;
}

export function buildDiscoursePollSnippet(params: {
  type: "regular" | "multiple" | "number";
  results: "always" | "on_vote" | "on_close";
  publicVoters: boolean;
  options: string[];
  min?: number;
  max?: number;
}): string {
  const attrs: string[] = [
    `type=${params.type}`,
    `results=${params.results}`,
    `public=${params.publicVoters ? "true" : "false"}`,
    "chartType=bar",
  ];
  if (params.type === "multiple") {
    const cleanOpts = params.options.map((o) => o.trim()).filter(Boolean);
    const minVal = Math.max(1, params.min ?? 1);
    const maxVal = Math.max(minVal, Math.min(cleanOpts.length || 2, params.max ?? Math.max(2, cleanOpts.length)));
    attrs.push(`min=${minVal}`, `max=${maxVal}`);
  } else if (params.type === "number") {
    const minVal = params.min ?? 1;
    const maxVal = Math.max(minVal + 1, params.max ?? 10);
    attrs.push(`min=${minVal}`, `max=${maxVal}`, "step=1");
  }
  const openTag = `[poll ${attrs.join(" ")}]`;
  if (params.type === "number") {
    return `${openTag}\n[/poll]`;
  }
  const lines = params.options
    .map((o) => o.trim())
    .filter(Boolean)
    .map((o) => `* ${o}`);
  const finalLines = lines.length >= 2 ? lines : ["* 选项一", "* 选项二"];
  return `${openTag}\n${finalLines.join("\n")}\n[/poll]`;
}

export const MIN_TITLE_LEN = 5;
export const MIN_BODY_LEN = 5;
export const MAX_TAGS = 5;
export const COMPOSER_PREVIEW_DEBOUNCE_MS = 240;
export const COMPOSER_LOCAL_DRAFT_DEBOUNCE_MS = 450;
export const COMPOSER_UPLOAD_LOOKUP_SETTLE_MS = 100;
export const INLINE_TRIGGER_LOOKBACK_CHARS = 64;

export function computeComposerPreviewDebounceMs(textLength: number): number {
  if (textLength > 10_000) return 440;
  if (textLength > 2_500) return 340;
  return COMPOSER_PREVIEW_DEBOUNCE_MS;
}

export const RE_WHITESPACE_CHAR = /\s/;
export const RE_MENTION_PREV_BLOCK = /[A-Za-z0-9._%+-@＠]/;
export const RE_MENTION_TERMINATOR = /[\s@＠,，。！？!?；;：:、()（）【】[\]「」『』"'<>`]/;
export const RE_EMOJI_PREV_ALLOW = /[\s(（【]/;
export const RE_EMOJI_QUERY = /^[a-z0-9_+-]{2,20}$/i;

export function isTrimWhitespace(ch: string, code: number): boolean {
  if (code <= 32) return code === 32 || code === 9 || code === 10 || code === 13 || code === 11 || code === 12;
  if (code < 160) return false;
  return RE_WHITESPACE_CHAR.test(ch);
}

/** Zero-allocation code-point count over trimmed text (matches `Array.from(text.trim()).length`). */
export function countTrimmedCodePoints(text: string): number {
  let start = 0;
  let end = text.length;
  while (start < end && isTrimWhitespace(text[start], text.charCodeAt(start))) start += 1;
  while (end > start && isTrimWhitespace(text[end - 1], text.charCodeAt(end - 1))) end -= 1;
  let count = 0;
  for (let i = start; i < end; i += 1) {
    const code = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < end) {
      const next = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) i += 1;
    }
    count += 1;
  }
  return count;
}

/** O(minCount) trimmed remaining code-point check; stops scanning as soon as `minCount` is reached. */
export function remainingTrimmedCodePoints(text: string, minCount: number): number {
  let start = 0;
  let end = text.length;
  while (start < end && isTrimWhitespace(text[start], text.charCodeAt(start))) start += 1;
  while (end > start && isTrimWhitespace(text[end - 1], text.charCodeAt(end - 1))) end -= 1;
  if (start === end) return minCount;
  // Fast path: every UTF-16 code point takes at most 2 code units
  if (end - start >= minCount * 2) return 0;
  let count = 0;
  for (let i = start; i < end && count < minCount; i += 1) {
    const code = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < end) {
      const next = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) i += 1;
    }
    count += 1;
  }
  return Math.max(0, minCount - count);
}

export type InlineTriggerMatch =
  | { kind: "MENTION"; query: string; startIdx: number; endIdx: number }
  | { kind: "EMOJI"; query: string; startIdx: number; endIdx: number }
  | null;

/**
 * O(1) bounded-window trigger detector for inline `@mention` and `:emoji:` suggestions.
 * Slices at most `INLINE_TRIGGER_LOOKBACK_CHARS` before the caret and short-circuits immediately
 * when no trigger glyph (`@`, `＠`, `:`) exists near the cursor.
 */
export function detectInlineComposerTrigger(val: string, caret: number): InlineTriggerMatch {
  const safeCaret = Math.max(0, Math.min(caret, val.length));
  if (safeCaret === 0) return null;
  const windowStart = Math.max(0, safeCaret - INLINE_TRIGGER_LOOKBACK_CHARS);
  const tail = val.slice(windowStart, safeCaret);

  const lastAt = Math.max(tail.lastIndexOf("@"), tail.lastIndexOf("＠"));
  if (lastAt >= 0 && tail.length - lastAt <= 25) {
    const boundaryOk =
      (lastAt === 0 && windowStart === 0) ||
      (lastAt > 0 && !RE_MENTION_PREV_BLOCK.test(tail[lastAt - 1]));
    if (boundaryOk) {
      const query = tail.slice(lastAt + 1);
      if (!RE_MENTION_TERMINATOR.test(query)) {
        return {
          kind: "MENTION",
          query,
          startIdx: windowStart + lastAt,
          endIdx: safeCaret,
        };
      }
    }
  }

  const lastColon = tail.lastIndexOf(":");
  if (lastColon >= 0) {
    const qLen = tail.length - lastColon - 1;
    if (qLen >= 2 && qLen <= 20) {
      const boundaryOk =
        (lastColon === 0 && windowStart === 0) ||
        (lastColon > 0 && RE_EMOJI_PREV_ALLOW.test(tail[lastColon - 1]));
      if (boundaryOk) {
        const q = tail.slice(lastColon + 1);
        if (RE_EMOJI_QUERY.test(q)) {
          return {
            kind: "EMOJI",
            query: q.toLowerCase(),
            startIdx: windowStart + lastColon,
            endIdx: safeCaret,
          };
        }
      }
    }
  }

  return null;
}

export const PREVIEW_NODE_SIG_SYMBOL = Symbol.for("lindo.previewNodeSig");

export function getStoredPreviewSignature(node: Node): string | undefined {
  return (node as unknown as Record<symbol, string | undefined>)[PREVIEW_NODE_SIG_SYMBOL];
}

export function setStoredPreviewSignature(node: Node, sig: string): void {
  (node as unknown as Record<symbol, string | undefined>)[PREVIEW_NODE_SIG_SYMBOL] = sig;
}

export function transferPreviewNodeSignature(from: Node, to: Node): void {
  const sig = getStoredPreviewSignature(from);
  if (sig !== undefined) {
    setStoredPreviewSignature(to, sig);
  }
}

export function getPreviewNodeHtmlSignature(node: Node): string {
  if (node.nodeType === Node.ELEMENT_NODE) {
    return (node as Element).outerHTML;
  }
  return `#text:${node.nodeValue ?? ""}`;
}

/**
 * Incrementally reconciles top-level children of the `.lindo-cooked` preview root using prefix/suffix
 * matching keyed by pre-decorated HTML signatures. Untouched paragraphs, decoded `<img>` elements,
 * highlighted `<pre><code>` blocks, KaTeX math, and Mermaid diagrams stay mounted with zero flicker.
 */
export function reconcileCookedPreviewChildren(container: HTMLElement, nextHtml: string): void {
  const tpl = document.createElement("template");
  tpl.innerHTML = nextHtml;
  const nextNodes = Array.from(tpl.content.childNodes);
  const nextSigs = nextNodes.map(getPreviewNodeHtmlSignature);

  const curNodes = Array.from(container.childNodes);
  const curSigs = curNodes.map((n) => getStoredPreviewSignature(n) ?? getPreviewNodeHtmlSignature(n));

  if (curNodes.length === nextNodes.length && curSigs.every((sig, i) => sig === nextSigs[i])) {
    return;
  }

  let prefix = 0;
  const minLen = Math.min(curNodes.length, nextNodes.length);
  while (prefix < minLen && curSigs[prefix] === nextSigs[prefix]) {
    prefix += 1;
  }

  let curEnd = curNodes.length - 1;
  let nextEnd = nextNodes.length - 1;
  while (curEnd >= prefix && nextEnd >= prefix && curSigs[curEnd] === nextSigs[nextEnd]) {
    curEnd -= 1;
    nextEnd -= 1;
  }

  for (let i = curEnd; i >= prefix; i -= 1) {
    container.removeChild(curNodes[i]);
  }

  const anchor = curEnd + 1 < curNodes.length ? curNodes[curEnd + 1] : null;
  const frag = document.createDocumentFragment();
  for (let i = prefix; i <= nextEnd; i += 1) {
    const node = nextNodes[i];
    setStoredPreviewSignature(node, nextSigs[i]);
    frag.appendChild(node);
  }
  container.insertBefore(frag, anchor);
}

export const ComposerPreviewPane = React.memo<{
  previewHtml: string;
  viewMode: "SPLIT" | "PREVIEW";
  isDrawer: boolean;
  containerRef: React.RefObject<HTMLDivElement | null>;
}>(function ComposerPreviewPane({ previewHtml, viewMode, isDrawer, containerRef }) {
  const cookedRef = useRef<HTMLDivElement | null>(null);

  useLayoutEffect(() => {
    const cookedEl = cookedRef.current;
    if (!cookedEl || !previewHtml) return;
    reconcileCookedPreviewChildren(cookedEl, previewHtml);
  }, [previewHtml]);

  useEffect(() => {
    if (!previewHtml) return;
    const cleanupImgs = observeCookedForumImages(containerRef.current);
    const cleanupRich = observeCookedRichContent(containerRef.current);
    return () => {
      cleanupImgs();
      cleanupRich();
    };
  }, [previewHtml, containerRef]);

  return (
    <div
      ref={containerRef}
      onClick={(e) => {
        const target = e.target as HTMLElement;
        const spoiled = target.closest<HTMLElement>(".spoiled");
        if (spoiled) {
          spoiled.classList.toggle("revealed");
          return;
        }
        if (target.closest("a")) {
          e.preventDefault();
        }
      }}
      className={`lindo-scroll h-full ${
        viewMode === "SPLIT" ? "w-1/2" : "w-full"
      } ${isDrawer ? "px-4 py-3 pb-10" : "px-6 py-5 pb-20"}`}
      style={
        viewMode === "SPLIT"
          ? {
              backgroundColor: "color-mix(in srgb, var(--subtle-surface) 38%, transparent)",
              contain: "layout style paint",
            }
          : { contain: "layout style paint" }
      }
    >
      {previewHtml ? (
        <div ref={cookedRef} className="lindo-cooked" />
      ) : (
        <p className="text-[13px]" style={{ color: "var(--ink-tertiary)" }}>
          {viewMode === "SPLIT"
            ? "右侧将实时渲染 Markdown 预览..."
            : "暂无内容可预览"}
        </p>
      )}
    </div>
  );
});

export const COMPOSER_VIEW_MODES = [
  { key: "SOURCE", label: "编辑", icon: LinDoIcons.Edit },
  { key: "SPLIT", label: "分栏", icon: LinDoIcons.ColumnsSplit },
  { key: "PREVIEW", label: "预览", icon: LinDoIcons.Eye },
] as const;

export type ComposerPickerKind =
  | "NONE"
  | "CATEGORY"
  | "TAG"
  | "EMOJI"
  | "MENTION"
  | "LINK"
  | "HEADING"
  | "CODE"
  | "CALLOUT"
  | "TABLE"
  | "POLL"
  | "MORE"
  | "FORUM_TEMPLATE"
  | "FORUM_DATE";

export const ComposerHeader = React.memo<{
  isDrawer: boolean;
  headerTitle: string;
  drawerSubtitle: string;
  thumbnail?: string;
  showDrawerAvatar: boolean;
  effectiveReplyUsername: string;
  effectiveAvatarTemplate: string;
  effectiveAnimatedAvatar: string | null;
  viewMode: "SOURCE" | "SPLIT" | "PREVIEW";
  sheetHeightRatio: number;
  submitting: boolean;
  publishDisabled: boolean;
  publishTitle: string;
  publishAriaBusy: boolean;
  actionLabel: string;
  requestAction: ComposerLaunchRequest["action"];
  onCloseClick: () => void;
  onSelectViewMode: (mode: "SOURCE" | "SPLIT" | "PREVIEW") => void;
  onToggleSheetExpanded: () => void;
  onTogglePresentation?: () => void;
  onPublishClick: () => void;
}>(function ComposerHeader({
  isDrawer,
  headerTitle,
  drawerSubtitle,
  thumbnail,
  showDrawerAvatar,
  effectiveReplyUsername,
  effectiveAvatarTemplate,
  effectiveAnimatedAvatar,
  viewMode,
  sheetHeightRatio,
  submitting,
  publishDisabled,
  publishTitle,
  publishAriaBusy,
  actionLabel,
  requestAction,
  onCloseClick,
  onSelectViewMode,
  onToggleSheetExpanded,
  onTogglePresentation,
  onPublishClick,
}) {
  return (
    <header
      className={`flex shrink-0 items-center justify-between gap-3 ${
        isDrawer ? "lindo-hairline-b h-[44px] px-4" : "h-[50px] px-5"
      }`}
    >
      <div className="flex min-w-0 items-center gap-2">
        {!isDrawer && (
          <button
            type="button"
            onClick={onCloseClick}
            disabled={submitting}
            title="关闭"
            className="lindo-interactive flex h-7 w-7 shrink-0 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={16} />
          </button>
        )}
        {showDrawerAvatar && (
          <AvatarWithFlair
            username={effectiveReplyUsername}
            avatarTemplate={effectiveAvatarTemplate}
            animatedAvatar={effectiveAnimatedAvatar}
            sizePx={18}
            className="shrink-0"
          />
        )}
        <span
          className={`truncate font-semibold ${isDrawer ? "text-[14px]" : "text-[15px]"}`}
          style={{ color: "var(--ink-primary)" }}
        >
          {headerTitle}
        </span>
        {isDrawer && thumbnail && <img src={thumbnail} className="size-7 shrink-0 rounded object-cover object-top" alt="原楼缩略图" />}
        {isDrawer && drawerSubtitle && (
          <span
            className="hidden sm:inline-block max-w-[260px] truncate text-[12px]"
            style={{ color: "var(--ink-tertiary)" }}
          >
            · {drawerSubtitle}
          </span>
        )}
      </div>

      <div className="flex shrink-0 items-center gap-1.5">
        <div
          className="flex items-center rounded-lg p-0.5 text-[12px]"
          style={{
            backgroundColor: "var(--subtle-surface)",
            border: "0.5px solid var(--hairline)",
          }}
        >
          {COMPOSER_VIEW_MODES.map((mode) => {
            const active = viewMode === mode.key;
            return (
              <button
                key={mode.key}
                type="button"
                onClick={() => onSelectViewMode(mode.key)}
                title={mode.label}
                aria-label={mode.label}
                aria-pressed={active}
                className="flex h-7 w-8 items-center justify-center rounded-md transition-colors cursor-pointer"
                style={{
                  backgroundColor: active ? "var(--card-surface)" : "transparent",
                  color: active ? "var(--ink-primary)" : "var(--ink-tertiary)",
                }}
              >
                <mode.icon size={16} aria-hidden="true" />
              </button>
            );
          })}
        </div>

        {!isDrawer && (
          <button
            type="button"
            onClick={onToggleSheetExpanded}
            title={sheetHeightRatio >= 0.88 ? "恢复 3/4 屏高度" : "展开至大屏编辑"}
            aria-label={sheetHeightRatio >= 0.88 ? "恢复 3/4 屏高度" : "展开至大屏编辑"}
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            {sheetHeightRatio >= 0.88 ? <LinDoIcons.Minimize size={15} /> : <LinDoIcons.Maximize size={15} />}
          </button>
        )}

        {onTogglePresentation && (
          <button
            type="button"
            onClick={onTogglePresentation}
            title={isDrawer ? "展开为居中弹窗" : "停靠为底部半屏抽屉"}
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            {isDrawer ? <LinDoIcons.Maximize size={15} /> : <LinDoIcons.Minimize size={15} />}
          </button>
        )}

        {isDrawer && (
          <button
            type="button"
            onClick={onCloseClick}
            disabled={submitting}
            title="收起并保留草稿"
            className="lindo-interactive flex h-7 w-7 items-center justify-center rounded-full"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={15} />
          </button>
        )}

        <button
          type="button"
          disabled={publishDisabled}
          onClick={onPublishClick}
          title={publishTitle}
          aria-label={submitting ? "提交中" : actionLabel}
          aria-busy={publishAriaBusy}
          className="ml-0.5 flex h-8 w-8 items-center justify-center rounded-full transition-opacity hover:opacity-90 cursor-pointer disabled:opacity-45"
          style={{
            backgroundColor: "var(--publish-btn-bg)",
            color: "var(--publish-btn-fg)",
          }}
        >
          {submitting ? (
            <LinDoIcons.Refresh size={16} className="motion-safe:animate-spin" aria-hidden="true" />
          ) : requestAction === "EDIT" ? (
            <LinDoIcons.Check size={17} aria-hidden="true" />
          ) : (
            <LinDoIcons.Send size={16} aria-hidden="true" />
          )}
        </button>
      </div>
    </header>
  );
});

export const ComposerReplyContext = React.memo<{
  action: ComposerLaunchRequest["action"];
  replyToPostNumber?: number;
  replyToSnippet?: string;
  thumbnail?: string;
  effectiveTopicTitle: string;
  effectiveReplyUsername: string;
  effectiveReplyDisplayName?: string;
  effectiveAvatarTemplate: string;
  effectiveAnimatedAvatar: string | null;
  expanded: boolean;
  onToggleExpand: () => void;
}>(function ComposerReplyContext({
  action,
  replyToPostNumber,
  replyToSnippet,
  thumbnail,
  effectiveTopicTitle,
  effectiveReplyUsername,
  effectiveReplyDisplayName,
  effectiveAvatarTemplate,
  effectiveAnimatedAvatar,
  expanded,
  onToggleExpand,
}) {
  const isFloorReply = action === "REPLY" && Boolean(replyToPostNumber);
  const replyDisplay =
    effectiveReplyDisplayName?.trim() ||
    (effectiveReplyUsername ? `@${effectiveReplyUsername}` : "");
  const hasTargetAvatar = Boolean(effectiveReplyUsername);
  const quoteText = isFloorReply
    ? (replyToSnippet || "").trim() || (thumbnail ? "" : effectiveTopicTitle)
    : effectiveTopicTitle;
  const canExpandQuote = quoteText.length > 68;

  return (
    <div className="lindo-hairline-b shrink-0 px-5 pb-3 pt-0.5">
      <div
        role={canExpandQuote ? "button" : undefined}
        tabIndex={canExpandQuote ? 0 : undefined}
        onClick={() => {
          if (canExpandQuote) onToggleExpand();
        }}
        onKeyDown={(e) => {
          if (canExpandQuote && (e.key === "Enter" || e.key === " ")) {
            e.preventDefault();
            onToggleExpand();
          }
        }}
        aria-expanded={canExpandQuote ? expanded : undefined}
        className={`relative rounded-r-lg px-3 py-2.5 transition-colors before:pointer-events-none before:absolute before:start-0 before:top-2.5 before:h-6 before:w-0.5 before:bg-[var(--brand-gold)] ${
          canExpandQuote ? "cursor-pointer" : ""
        }`}
        style={{
          backgroundColor: "var(--subtle-surface)",
        }}
      >
        <div className="flex items-center justify-between gap-2 text-[12px]">
          <div className="flex min-w-0 items-center gap-1.5">
            {hasTargetAvatar && (
              <AvatarWithFlair
                username={effectiveReplyUsername}
                avatarTemplate={effectiveAvatarTemplate}
                animatedAvatar={effectiveAnimatedAvatar}
                sizePx={19}
                className="shrink-0"
              />
            )}
            {isFloorReply && effectiveReplyUsername ? (
              <>
                <span className="shrink-0" style={{ color: "var(--ink-tertiary)" }}>
                  回复
                </span>
                <span
                  className="truncate font-semibold"
                  style={{ color: "var(--ink-primary)" }}
                >
                  {replyDisplay}
                </span>
                <span
                  className="shrink-0 tabular-nums"
                  style={{ color: "var(--ink-tertiary)" }}
                >
                  · #{replyToPostNumber} 楼
                </span>
              </>
            ) : (
              <>
                <span
                  className="shrink-0 font-medium"
                  style={{ color: "var(--ink-tertiary)" }}
                >
                  {action === "EDIT" ? "所属话题" : "回复话题"}
                </span>
                {replyDisplay && (
                  <>
                    <span className="shrink-0" style={{ color: "var(--ink-tertiary)" }}>
                      ·
                    </span>
                    <span
                      className="truncate font-semibold"
                      style={{ color: "var(--ink-primary)" }}
                    >
                      {replyDisplay}
                    </span>
                  </>
                )}
              </>
            )}
          </div>
          {thumbnail && <img src={thumbnail} className="size-9 shrink-0 rounded-md object-cover object-top" alt="原楼缩略图" />}
          {canExpandQuote && (
            <span
              className="inline-flex shrink-0 items-center gap-0.5 text-[11px]"
              style={{ color: "var(--ink-tertiary)" }}
            >
              {expanded ? <LinDoIcons.ChevronUp size={13} /> : <LinDoIcons.ChevronDown size={13} />}
            </span>
          )}
        </div>
        {quoteText && (
          <p
            className={`mt-1.5 ${hasTargetAvatar ? "pl-[25px]" : ""} text-[12.5px] leading-[1.52] ${
              expanded ? "line-clamp-6" : "line-clamp-2"
            }`}
            style={{ color: "var(--ink-secondary)" }}
          >
            {quoteText}
          </p>
        )}
      </div>
    </div>
  );
});

export const ComposerToolbar = React.memo<{
  isDrawer: boolean;
  isNonMac: boolean;
  activePicker: ComposerPickerKind;
  moreToolsOpen: boolean;
  uploading: boolean;
  activeUploadKind: "image" | "attachment" | null;
  uploadProgressLabel: string;
  showBodyError: boolean;
  bodyErrorMsg: string | null;
  imageInputRef: React.RefObject<HTMLInputElement | null>;
  attachmentInputRef: React.RefObject<HTMLInputElement | null>;
  onImageFileChange: (e: React.ChangeEvent<HTMLInputElement>) => void;
  onAttachmentFileChange: (e: React.ChangeEvent<HTMLInputElement>) => void;
  onTogglePicker: (picker: ComposerPickerKind) => void;
  onOpenLinkPicker: () => void;
  onInsertAroundSelection: (before: string, after?: string, placeholder?: string) => void;
  onPrefixSelectedLines: (prefix: string, placeholder: string) => void;
  onInsertBlockSnippet: (block: string, selectToken?: string) => void;
  onOptimizePangu: () => void;
  onToggleMoreTools: () => void;
}>(function ComposerToolbar({
  isDrawer,
  isNonMac,
  activePicker,
  moreToolsOpen,
  uploading,
  activeUploadKind,
  uploadProgressLabel,
  showBodyError,
  bodyErrorMsg,
  imageInputRef,
  attachmentInputRef,
  onImageFileChange,
  onAttachmentFileChange,
  onTogglePicker,
  onOpenLinkPicker,
  onInsertAroundSelection,
  onPrefixSelectedLines,
  onInsertBlockSnippet,
  onOptimizePangu,
  onToggleMoreTools,
}) {
  return (
    <div
      className={`flex min-w-0 shrink-0 flex-col transition-colors ${
        isDrawer ? "px-3.5 py-1" : "px-4 py-1.5"
      }`}
      style={{
        borderBottom: showBodyError
          ? "0.5px solid var(--error-border)"
          : "0.5px solid var(--hairline)",
      }}
    >
      <div role="group" aria-label="插入内容" className="lindo-composer-tools no-scrollbar">
        <input
          ref={imageInputRef}
          type="file"
          accept="image/*,.heic,.heif"
          multiple
          aria-label="选择图片文件"
          className="hidden"
          onChange={onImageFileChange}
        />
        <input
          ref={attachmentInputRef}
          type="file"
          multiple
          aria-label="选择附件文件"
          className="hidden"
          onChange={onAttachmentFileChange}
        />
        <button
          type="button"
          disabled={uploading}
          title="上传图片（仅支持图片格式，支持粘贴 / 拖拽）"
          aria-label="上传图片"
          onClick={() => imageInputRef.current?.click()}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{
            color:
              uploading && activeUploadKind === "image"
                ? "var(--brand-gold)"
                : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Image size={17.5} />
        </button>
        <button
          type="button"
          disabled={uploading}
          title="上传附件（文档、压缩包、音视频等，支持拖拽）"
          aria-label="上传附件"
          onClick={() => attachmentInputRef.current?.click()}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{
            color:
              uploading && activeUploadKind === "attachment"
                ? "var(--brand-gold)"
                : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.FileUpload size={17.5} />
        </button>
        <button
          type="button"
          title="插入表情与社区热梗"
          onClick={() => onTogglePicker("EMOJI")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: activePicker === "EMOJI" ? "var(--brand-gold)" : "var(--ink-secondary)" }}
        >
          <LinDoIcons.Smile size={17.5} />
        </button>
        <button
          type="button"
          title="搜索并提及 @用户"
          onClick={() => onTogglePicker("MENTION")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{
            color: activePicker === "MENTION" ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.AtSign size={17.5} />
        </button>
        <button
          type="button"
          title={isNonMac ? "引用社区帖子或插入链接 (Ctrl+K)" : "引用社区帖子或插入链接 (⌘+K)"}
          onClick={onOpenLinkPicker}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: activePicker === "LINK" ? "var(--brand-gold)" : "var(--ink-secondary)" }}
        >
          <LinDoIcons.Link size={17.5} />
        </button>
        <button
          type="button"
          title="可视化插入表格 (行 × 列)"
          onClick={() => onTogglePicker("TABLE")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{
            color: activePicker === "TABLE" ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Table size={17.5} />
        </button>
        <button
          type="button"
          title="可视化投票构造器"
          onClick={() => onTogglePicker("POLL")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{
            color: activePicker === "POLL" ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.BarChartPoll size={17.5} />
        </button>
        <button
          type="button"
          title="折叠详情"
          onClick={() =>
            onInsertBlockSnippet('[details="摘要"]\n详细内容\n[/details]', "摘要")
          }
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.ChevronDown size={16.5} />
        </button>
        <button
          type="button"
          title="剧透模糊"
          onClick={() => onInsertAroundSelection("[spoiler]", "[/spoiler]", "剧透内容")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.EyeOff size={17.5} />
        </button>
        <button
          type="button"
          title="插入提示卡片 (5 种 Callout)"
          onClick={() => onTogglePicker("CALLOUT")}
          className="lindo-interactive flex h-9 shrink-0 items-center justify-center rounded-lg px-2 text-[12px] font-medium"
          style={{
            color: activePicker === "CALLOUT" ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.InfoCircle size={17.5} />
          <span className="sr-only">提示框</span>
        </button>
      </div>
      <div role="group" aria-label="设置格式" className="lindo-composer-tools no-scrollbar">
        <button
          type="button"
          title={isNonMac ? "粗体 (Ctrl+B)" : "粗体 (⌘+B)"}
          onClick={() => onInsertAroundSelection("**", "**", "粗体文字")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.Bold size={17.5} />
        </button>
        <button
          type="button"
          title={isNonMac ? "斜体 (Ctrl+I)" : "斜体 (⌘+I)"}
          onClick={() => onInsertAroundSelection("*", "*", "斜体文字")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.Italic size={17.5} />
        </button>
        <button
          type="button"
          title="删除线"
          onClick={() => onInsertAroundSelection("~~", "~~", "删除文字")}
          className="lindo-interactive flex h-9 shrink-0 items-center justify-center rounded-lg px-2 text-[12.5px] font-medium line-through"
          style={{ color: "var(--ink-secondary)" }}
        >
          S
        </button>
        <button
          type="button"
          title="标题级别 (H1–H4)"
          onClick={() => onTogglePicker("HEADING")}
          className="lindo-interactive flex h-9 shrink-0 items-center justify-center rounded-lg px-2 text-[12px] font-semibold"
          style={{
            color: activePicker === "HEADING" ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Heading size={17.5} />
          <span className="sr-only">H1–4</span>
        </button>
        <button
          type="button"
          title={isNonMac ? "代码 / 16 语言代码块 (Ctrl+E)" : "代码 / 16 语言代码块 (⌘+E)"}
          onClick={() => onTogglePicker("CODE")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{
            color: activePicker === "CODE" ? "var(--brand-gold)" : "var(--ink-secondary)",
          }}
        >
          <LinDoIcons.Code size={17.5} />
        </button>
        <button
          type="button"
          title="引用块"
          onClick={() => onPrefixSelectedLines("> ", "引用内容")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.Quote size={17.5} />
        </button>
        <button
          type="button"
          title="无序列表"
          onClick={() => onPrefixSelectedLines("- ", "列表项")}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.ListBullet size={17.5} />
        </button>
        <button
          type="button"
          title="有序列表"
          onClick={() => onPrefixSelectedLines("1. ", "步骤内容")}
          className="lindo-interactive flex h-9 shrink-0 items-center justify-center rounded-lg px-2 text-[12px] font-medium tabular-nums"
          style={{ color: "var(--ink-secondary)" }}
        >
          1.
        </button>
        <button
          type="button"
          title="任务清单"
          onClick={() => onPrefixSelectedLines("- [ ] ", "待办事项")}
          className="lindo-interactive flex h-9 shrink-0 items-center justify-center rounded-lg px-2 text-[12px] font-medium"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.CheckSquare size={17} />
          <span className="sr-only">任务清单</span>
        </button>
        <button
          type="button"
          title="盘古之白 · 自动优化中英数字空格"
          onClick={onOptimizePangu}
          className="lindo-interactive flex h-9 shrink-0 items-center gap-1 rounded-lg px-2 text-[12px] font-medium"
          style={{ color: "var(--ink-secondary)" }}
        >
          <LinDoIcons.TypeAa size={16} />
          <span className="sr-only">中英空格</span>
        </button>
        <button
          type="button"
          title="更多创作工具"
          aria-label="更多创作工具"
          aria-expanded={moreToolsOpen}
          className="lindo-interactive flex h-9 w-9 shrink-0 items-center justify-center rounded-full"
          style={{ color: moreToolsOpen ? "var(--brand-gold)" : "var(--ink-secondary)" }}
          onClick={onToggleMoreTools}
        >
          <LinDoIcons.AppsGrid size={18} />
        </button>
      </div>
      {(uploading || showBodyError) && (
        <div role="status" className="flex flex-wrap items-center gap-x-2 px-2 pb-1 text-[12px]">
          {uploading && <span className="tabular-nums" style={{ color: "var(--brand-gold)" }}>
            {uploadProgressLabel || "正在上传..."}
          </span>}
          {showBodyError && <span className="font-medium" style={{ color: "var(--error-fg)" }}>
            {bodyErrorMsg}
          </span>}
        </div>
      )}
    </div>
  );
});

export const ComposerMetaRow = React.memo<{
  activeCategory: CategoryMeta | undefined;
  catDotColor: string;
  tags: string[];
  showTagError: boolean;
  tagErrorMsg: string | null;
  onToggleCategoryPicker: () => void;
  onRemoveTag: (tag: string) => void;
  onToggleTagPicker: () => void;
}>(function ComposerMetaRow({
  activeCategory,
  catDotColor,
  tags,
  showTagError,
  tagErrorMsg,
  onToggleCategoryPicker,
  onRemoveTag,
  onToggleTagPicker,
}) {
  const activeOffVis = useMemo(
    () =>
      resolveOfficialCategoryVisual(
        activeCategory?.name || "",
        catDotColor,
        undefined,
        activeCategory?.readRestricted
      ),
    [activeCategory?.name, catDotColor, activeCategory?.readRestricted]
  );
  const ActiveCatIcon = activeOffVis.Icon;

  return (
    <div className="lindo-hairline-b flex shrink-0 flex-wrap items-center gap-2.5 px-5 py-2.5">
      <button
        type="button"
        onClick={onToggleCategoryPicker}
        className="lindo-interactive flex items-center gap-1.5 rounded-md px-2 py-1 text-[13.5px] font-semibold"
        style={{ color: "var(--ink-primary)" }}
      >
        <ActiveCatIcon size={13} style={{ color: activeOffVis.color }} />
        {activeCategory?.readRestricted && (
          <LinDoIcons.FaLock size={10.5} style={{ color: "var(--ink-secondary)" }} />
        )}
        <span>{activeCategory?.displayName || "选择版块"}</span>
        <LinDoIcons.ChevronDown size={12.5} style={{ color: "var(--ink-secondary)" }} />
      </button>

      <span className="h-3.5 w-[0.5px]" style={{ backgroundColor: "var(--hairline)" }} />

      {tags.map((tg) => {
        const tVis = resolveOfficialTagVisual(tg);
        const TagIcon = tVis ? tVis.Icon : LinDoIcons.FaTag;
        return (
          <button
            key={tg}
            type="button"
            onClick={() => onRemoveTag(tg)}
            className="lindo-interactive flex items-center gap-1.5 rounded-md px-2 py-0.5 text-[12px] font-medium"
            style={{
              backgroundColor: "var(--tonal-pill)",
              color: "var(--ink-primary)",
            }}
          >
            <TagIcon
              size={10.5}
              style={{ color: tVis ? tVis.color : "var(--ink-tertiary)" }}
            />
            <span>{tg}</span>
            <LinDoIcons.Close size={11} style={{ color: "var(--ink-tertiary)" }} />
          </button>
        );
      })}

      <button
        type="button"
        onClick={onToggleTagPicker}
        className="lindo-interactive flex items-center gap-1 rounded-md px-2.5 py-1 text-[13px] font-medium"
        style={{
          backgroundColor: showTagError ? "var(--error-bg)" : "transparent",
          border: showTagError ? "0.5px solid var(--error-border)" : "0.5px solid transparent",
          color: showTagError ? "var(--error-fg)" : "var(--ink-secondary)",
        }}
      >
        <LinDoIcons.Plus size={13} />
        <span>
          {showTagError
            ? tagErrorMsg
            : tags.length === 0
              ? "选择标签"
              : `管理标签 (${tags.length}/${MAX_TAGS})`}
        </span>
      </button>
    </div>
  );
});

export const ComposerFooter = React.memo<{
  statusText: string;
  showDiscard: boolean;
  discardDisabled: boolean;
  charCount: number;
  submitShortcutLabel: string;
  actionLabel: string;
  onRequestDiscard: () => void;
}>(function ComposerFooter({
  statusText,
  showDiscard,
  discardDisabled,
  charCount,
  submitShortcutLabel,
  actionLabel,
  onRequestDiscard,
}) {
  return (
    <footer
      className="flex h-[36px] shrink-0 items-center justify-between gap-3 px-6 text-[11.5px] select-none"
      style={{
        borderTop: "0.5px solid var(--hairline-soft)",
        color: "var(--ink-tertiary)",
      }}
    >
      <div className="flex min-w-0 items-center gap-3">
        <span className="truncate">{statusText}</span>
        {showDiscard && (
          <button
            type="button"
            disabled={discardDisabled}
            onClick={onRequestDiscard}
            title="放弃草稿"
            aria-label="放弃草稿"
            className="lindo-interactive inline-flex shrink-0 items-center gap-1 rounded-md px-2 py-0.5 text-[11.5px] font-medium transition-colors hover:opacity-100 disabled:opacity-40"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Trash size={12.5} aria-hidden="true" />
            <span>放弃草稿</span>
          </button>
        )}
      </div>
      <span className="shrink-0 tabular-nums">
        {charCount} 字 · {submitShortcutLabel} {actionLabel}
      </span>
    </footer>
  );
});

