/**
 * Unified Desktop thin facade for `crates/lindo-core/src/discourse/` (`LindoDiscourseClient`).
 * Keeps ONLY actively-wired operations + core `call` dispatcher (zero dead wrapper methods).
 */
import { invoke } from "@tauri-apps/api/core";
import type { CloudDraftItem, TopicSummary } from "./types";

export interface DiscourseCallError {
  code: string;
  messageZh: string;
  status: number;
  retryable: boolean;
  isChallenge: boolean;
  isChallenge429?: boolean;
  isUnauthenticated: boolean;
  localCooldown?: boolean;
  rateLimitedMs?: number;
  rawError?: string;
}

export class DiscourseClientError extends Error {
  readonly discourseError: DiscourseCallError;
  readonly status: number;
  readonly isChallenge: boolean;
  readonly isChallenge429: boolean;
  readonly isUnauthenticated: boolean;
  readonly retryable: boolean;
  readonly localCooldown: boolean;
  readonly rateLimitedMs?: number;

  constructor(detail: DiscourseCallError) {
    super(detail.messageZh || "网络请求失败，请稍后重试");
    this.name = "DiscourseClientError";
    this.discourseError = detail;
    this.status = detail.status;
    this.isChallenge = detail.isChallenge;
    this.isChallenge429 = Boolean(detail.isChallenge429);
    this.isUnauthenticated = detail.isUnauthenticated;
    this.retryable = detail.retryable;
    this.localCooldown = Boolean(detail.localCooldown);
    this.rateLimitedMs = detail.rateLimitedMs;
  }
}

export interface DiscourseCallObserver {
  shouldForceRetry?: (background: boolean) => boolean;
  onOutcome?: (info: {
    op: string;
    durationMs: number;
    background: boolean;
    status: number;
    isChallenge: boolean;
    isChallenge429?: boolean;
    isUnauthenticated: boolean;
    localCooldown?: boolean;
    rateLimitedMs?: number;
    errorMessage?: string;
  }) => void;
}

export type CategoryMetaResolver = (id?: number | null) => {
  name?: string;
  displayName?: string;
  colorHex?: string;
} | undefined;

export class LindoDiscourseClient {
  static readonly SCOPE = "desktop";
  private static observer: DiscourseCallObserver | null = null;
  private static readonly inflightReads = new Map<string, Promise<unknown>>();

  static setObserver(observer: DiscourseCallObserver | null): void {
    LindoDiscourseClient.observer = observer;
  }

  static clearInflightReads(): void {
    LindoDiscourseClient.inflightReads.clear();
  }

  private static isCoalesceableReadOp(op: string): boolean {
    return op.startsWith("fetch_") || op.startsWith("search_");
  }

  /**
   * Execute any unified Discourse operation natively inside Rust `BridgeEngine` (`LindoHttpTransport`).
   * Automatically links Desktop manual force-retry (foreground-only consumption), in-flight GET coalescing,
   * traffic diagnostics ring, and recoveryEpoch, and decodes structured Rust `DiscourseError` JSON.
   */
  static async call<T = unknown>(op: string, params: Record<string, unknown> = {}): Promise<T> {
    const background = Boolean(params.background);
    const isReadOp = LindoDiscourseClient.isCoalesceableReadOp(op);
    const forceRetry = Boolean(
      params.forceRetry ??
        (!background && isReadOp ? LindoDiscourseClient.observer?.shouldForceRetry?.(background) : false)
    );
    const payload: Record<string, unknown> = {
      scope: LindoDiscourseClient.SCOPE,
      ...params,
      ...(forceRetry ? { forceRetry: true } : {}),
    };

    const coalesceKey =
      !forceRetry && LindoDiscourseClient.isCoalesceableReadOp(op)
        ? `${op}:${JSON.stringify(payload)}`
        : null;
    if (coalesceKey) {
      const existing = LindoDiscourseClient.inflightReads.get(coalesceKey);
      if (existing) {
        return existing as Promise<T>;
      }
    }

    const t0 = typeof performance !== "undefined" ? performance.now() : Date.now();
    const run = (async () => {
      try {
        const result = await invoke<T>("discourse_call", { op, params: payload });
        const durationMs = Math.max(
          0,
          Math.round((typeof performance !== "undefined" ? performance.now() : Date.now()) - t0)
        );
        LindoDiscourseClient.observer?.onOutcome?.({
          op,
          durationMs,
          background,
          status: 200,
          isChallenge: false,
          isChallenge429: false,
          isUnauthenticated: false,
        });
        return result;
      } catch (err) {
        const durationMs = Math.max(
          0,
          Math.round((typeof performance !== "undefined" ? performance.now() : Date.now()) - t0)
        );
        const parsed = LindoDiscourseClient.parseDiscourseError(err);
        if (parsed) {
          LindoDiscourseClient.observer?.onOutcome?.({
            op,
            durationMs,
            background,
            status: parsed.status,
            isChallenge: parsed.isChallenge,
            isChallenge429: Boolean(parsed.isChallenge429),
            isUnauthenticated: parsed.isUnauthenticated,
            localCooldown: parsed.localCooldown,
            rateLimitedMs: parsed.rateLimitedMs,
            errorMessage: parsed.messageZh,
          });
          throw new DiscourseClientError(parsed);
        }
        LindoDiscourseClient.observer?.onOutcome?.({
          op,
          durationMs,
          background,
          status: 0,
          isChallenge: false,
          isChallenge429: false,
          isUnauthenticated: false,
          errorMessage: err instanceof Error ? err.message : String(err || ""),
        });
        throw err;
      }
    })();

    if (coalesceKey) {
      LindoDiscourseClient.inflightReads.set(coalesceKey, run);
      run.finally(() => {
        if (LindoDiscourseClient.inflightReads.get(coalesceKey) === run) {
          LindoDiscourseClient.inflightReads.delete(coalesceKey);
        }
      }).catch(() => {});
    }
    return run;
  }

  static toDesktopCloudDraft(raw: Record<string, unknown>): CloudDraftItem {
    const actionRaw = String(raw.actionCode || raw.action || "NEW_TOPIC");
    const action: CloudDraftItem["action"] =
      actionRaw === "PRIVATE_MESSAGE" || actionRaw === "privateMessage"
        ? "PRIVATE_MESSAGE"
        : actionRaw === "EDIT" || actionRaw === "edit"
          ? "EDIT"
          : actionRaw === "REPLY" || actionRaw === "reply"
            ? "REPLY"
            : "NEW_TOPIC";
    return {
      draftKey: String(raw.draftKey || ""),
      sequence: Number(raw.sequence ?? 0),
      action,
      topicId: raw.topicId != null && Number(raw.topicId) > 0 ? Number(raw.topicId) : null,
      postId: raw.postId != null && Number(raw.postId) > 0 ? Number(raw.postId) : null,
      replyToPostNumber:
        raw.replyToPostNumber != null && Number(raw.replyToPostNumber) > 0
          ? Number(raw.replyToPostNumber)
          : null,
      categoryId: raw.categoryId != null && Number(raw.categoryId) > 0 ? Number(raw.categoryId) : null,
      title: String(raw.title ?? ""),
      raw: String(raw.raw ?? ""),
      tags: Array.isArray(raw.tags) ? raw.tags.map((t) => String(t)).filter(Boolean) : [],
      recipients: raw.recipients ? String(raw.recipients) : undefined,
      createdAt: raw.createdAt ? String(raw.createdAt) : undefined,
    };
  }

  static toDesktopTopicSummary(
    raw: Record<string, unknown>,
    resolveCategory?: CategoryMetaResolver
  ): TopicSummary {
    const posterRaw = (raw.originalPoster as Record<string, unknown> | undefined) ?? {};
    const flairRaw = posterRaw.flair as Record<string, unknown> | null | undefined;
    const categoryId = raw.categoryId != null ? Number(raw.categoryId) : undefined;
    const fallbackCat = categoryId != null ? resolveCategory?.(categoryId) : undefined;
    const rawCatName = typeof raw.categoryName === "string" ? raw.categoryName.trim() : "";
    const rawCatColor = typeof raw.categoryColorHex === "string" ? raw.categoryColorHex.trim() : "";
    const categoryName = fallbackCat?.displayName || fallbackCat?.name || rawCatName || undefined;
    const categoryColorHex =
      fallbackCat?.colorHex ||
      (rawCatColor && rawCatColor.toUpperCase() !== "0E76BD" ? rawCatColor : rawCatColor || undefined);
    const postsCount = Number(raw.postsCount ?? 1);
    const rawReplyCount = Number(raw.replyCount ?? 0);
    const replyCount = Math.max(0, postsCount > 0 ? postsCount - 1 : 0, rawReplyCount);
    return {
      id: Number(raw.id || 0),
      title: String(raw.title || ""),
      slug: String(raw.slug || ""),
      excerpt: typeof raw.excerpt === "string" ? raw.excerpt : undefined,
      postsCount,
      replyCount,
      views: Number(raw.views ?? 0),
      likeCount: Number(raw.likeCount ?? 0),
      highestPostNumber: Number(raw.highestPostNumber ?? 1),
      lastReadPostNumber:
        raw.lastReadPostNumber != null ? Number(raw.lastReadPostNumber) : undefined,
      unreadPosts: Number(raw.unreadPosts ?? 0),
      unseen: Boolean(raw.unseen),
      pinned: Boolean(raw.pinned),
      closed: Boolean(raw.closed),
      archived: Boolean(raw.archived),
      bookmarked: Boolean(raw.bookmarked),
      hasAcceptedAnswer: Boolean(raw.hasAcceptedAnswer),
      categoryId,
      categoryName,
      categoryColorHex,
      tags: Array.isArray(raw.tags) ? raw.tags.map((t) => String(t)) : [],
      createdAt: String(raw.createdAt ?? raw.createdAtIso ?? ""),
      lastPostedAt: String(raw.lastPostedAt ?? raw.lastPostedAtIso ?? raw.createdAt ?? ""),
      originalPoster: {
        userId: Number(posterRaw.userId ?? posterRaw.id ?? 0),
        username: String(posterRaw.username || "linuxdo"),
        name: posterRaw.name ? String(posterRaw.name) : undefined,
        avatarTemplate: String(posterRaw.avatarTemplate || ""),
        animatedAvatar: posterRaw.animatedAvatar ? String(posterRaw.animatedAvatar) : null,
        primaryGroupName: posterRaw.primaryGroupName ? String(posterRaw.primaryGroupName) : null,
        flair: flairRaw
          ? {
              url: flairRaw.url ? String(flairRaw.url) : null,
              name: flairRaw.name ? String(flairRaw.name) : null,
              bgColorHex: flairRaw.bgColorHex ? String(flairRaw.bgColorHex) : null,
              fgColorHex: flairRaw.fgColorHex ? String(flairRaw.fgColorHex) : null,
              groupId: flairRaw.groupId != null ? Number(flairRaw.groupId) : null,
            }
          : null,
      },
    };
  }

  static parseDiscourseError(err: unknown): DiscourseCallError | null {
    const text = typeof err === "string" ? err : err instanceof Error ? err.message : "";
    if (!text.trim().startsWith("{")) return null;
    try {
      const parsed = JSON.parse(text) as Partial<DiscourseCallError>;
      if (typeof parsed.code === "string" && typeof parsed.messageZh === "string") {
        return {
          code: parsed.code,
          messageZh: parsed.messageZh,
          status: typeof parsed.status === "number" ? parsed.status : 0,
          retryable: Boolean(parsed.retryable),
          isChallenge: Boolean(parsed.isChallenge),
          isChallenge429: Boolean(parsed.isChallenge429),
          isUnauthenticated: Boolean(parsed.isUnauthenticated),
          localCooldown: Boolean(parsed.localCooldown),
          rateLimitedMs:
            typeof parsed.rateLimitedMs === "number" && Number.isFinite(parsed.rateLimitedMs)
              ? parsed.rateLimitedMs
              : undefined,
          rawError: parsed.rawError,
        };
      }
    } catch {
      // ignore non-JSON errors
    }
    return null;
  }

  // ---- Actively-wired Desktop Discourse operations ----
  static recordTemplateUse(id: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("record_template_use", { id, background: true });
  }

  static fetchReadHistoryTopics(
    page = 0,
    background = false
  ): Promise<{ topics: Array<Record<string, unknown>>; hasMore: boolean }> {
    return LindoDiscourseClient.call("fetch_read_history_topics", { page, background });
  }

  static fetchPostLocationById(postId: number): Promise<{ topicId: number; postNumber: number } | null> {
    return LindoDiscourseClient.call("fetch_post_location_by_id", { postId });
  }

  static fetchPostRaw(postId: number, topicId?: number, postNumber?: number): Promise<{ raw: string | null }> {
    return LindoDiscourseClient.call("fetch_post_raw", {
      postId,
      topicId: topicId ?? 0,
      postNumber: postNumber ?? 0,
    });
  }

  static updateTopicMetadata(params: {
    topicId: number;
    title?: string;
    categoryId?: number | null;
    tags?: string[];
    includeCategoryAndTags?: boolean;
  }): Promise<{ ok: boolean; title?: string }> {
    return LindoDiscourseClient.call("update_topic_metadata", params);
  }

  static deletePost(postId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("delete_post", { postId });
  }

  static deletePostBoost(boostId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("delete_post_boost", { boostId });
  }

  static deleteBookmark(bookmarkId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("delete_bookmark", { bookmarkId });
  }

  static removeTopicBookmarks(topicId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("remove_topic_bookmarks", { topicId });
  }

  static acceptSolution(postId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("accept_solution", { postId });
  }

  static unacceptSolution(postId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("unaccept_solution", { postId });
  }

  static flagPost(postId: number, flagTypeId = 4, message = ""): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("flag_post", { postId, flagTypeId, message });
  }

  static setTopicNotificationLevel(topicId: number, level: number): Promise<{ ok: boolean; level: number }> {
    return LindoDiscourseClient.call("set_topic_notification_level", { topicId, level });
  }

  static sendPrivateMessage(params: {
    targetUsernames: string;
    title: string;
    raw: string;
    draftKey?: string | null;
  }): Promise<{ enqueued: boolean; topicId: number | null }> {
    return LindoDiscourseClient.call("send_private_message", params);
  }

  static archivePrivateMessage(topicId: number, archived = true): Promise<{ ok: boolean; archived: boolean }> {
    return LindoDiscourseClient.call("archive_private_message", { topicId, archived });
  }

  static fetchCloudDrafts(): Promise<{ drafts: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_cloud_drafts");
  }

  static fetchCloudDraftByKey(
    draftKey: string,
    background = true
  ): Promise<{ sequence: number; draft: Record<string, unknown> | null }> {
    return LindoDiscourseClient.call("fetch_cloud_draft_by_key", { draftKey, background });
  }

  static saveCloudDraft(params: {
    draftKey: string;
    sequence: number;
    replyRaw: string;
    title?: string;
    categoryId?: number | null;
    tags?: string[];
    replyToPostNumber?: number | null;
    action?: string;
    topicId?: number | null;
    postId?: number | null;
    recipients?: string;
    archetypeId?: string;
    metaData?: unknown;
    composerTime?: number;
    typingTime?: number;
    originalText?: string;
    background?: boolean;
  }): Promise<{ draftSequence: number }> {
    return LindoDiscourseClient.call("save_cloud_draft", {
      ...params,
      background: params.background ?? true,
    });
  }

  static deleteCloudDraft(
    draftKey: string,
    sequence: number,
    background = false,
    preserveNewerVersion = false,
    verify = false
  ): Promise<{ deleted: boolean; remainingSequence?: number | null }> {
    return LindoDiscourseClient.call("delete_cloud_draft", {
      draftKey,
      sequence,
      background,
      preserveNewerVersion,
      verify,
    });
  }

  static fetchPendingPosts(username: string): Promise<{ items: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_pending_posts", { username });
  }

  static toggleFollowUser(username: string, follow = true): Promise<{ ok: boolean; following: boolean }> {
    return LindoDiscourseClient.call("toggle_follow_user", { username, follow });
  }

  static fetchUserFollowList(
    username: string,
    followers = false,
    myUsername?: string | null
  ): Promise<{ users: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_user_follow_list", {
      username,
      followers,
      myUsername: myUsername ?? null,
    });
  }

  static requestUserArchive(): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("request_user_archive");
  }
}
