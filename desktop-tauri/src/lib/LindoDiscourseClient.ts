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
  getWriteExpectedSession?: () => { username: string; generation: number } | undefined;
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
    cfRay?: string;
    cfMitigated?: string;
    contentType?: string;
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

  static clearInflightReadsForOp(op: string): void {
    const prefix = `${op}:`;
    for (const key of LindoDiscourseClient.inflightReads.keys()) {
      if (key.startsWith(prefix)) {
        LindoDiscourseClient.inflightReads.delete(key);
      }
    }
  }

  private static isCoalesceableReadOp(op: string, params?: Record<string, unknown>): boolean {
    if (!op.startsWith("fetch_") && !op.startsWith("search_")) {
      return false;
    }
    if (op === "fetch_upload_short_urls") {
      return false;
    }
    if (op === "fetch_topic_ai_summary" && params?.allowGenerate !== false) {
      return false;
    }
    return true;
  }

  private static stableStringify(value: unknown): string {
    if (value === null || typeof value !== "object") {
      return JSON.stringify(value);
    }
    if (Array.isArray(value)) {
      return `[${value.map((item) => LindoDiscourseClient.stableStringify(item)).join(",")}]`;
    }
    const rec = value as Record<string, unknown>;
    const keys = Object.keys(rec).sort();
    const entries: string[] = [];
    for (const k of keys) {
      if (rec[k] === undefined) continue;
      entries.push(`${JSON.stringify(k)}:${LindoDiscourseClient.stableStringify(rec[k])}`);
    }
    return `{${entries.join(",")}}`;
  }

  private static resolveResolvedOutcome(
    op: string,
    result: unknown
  ): {
    status: number;
    isChallenge: boolean;
    isChallenge429: boolean;
    isUnauthenticated: boolean;
    localCooldown: boolean;
    rateLimitedMs?: number;
    cfRay?: string;
    cfMitigated?: string;
    contentType?: string;
  } {
    if (op === "send_topic_timings" && result && typeof result === "object") {
      const rec = result as Record<string, unknown>;
      const status =
        typeof rec.status === "number" && Number.isFinite(rec.status) ? rec.status : 200;
      const isChallenge = Boolean(rec.isChallenge);
      const localCooldown = Boolean(rec.localCooldown || rec.locallyDeferred);
      const retryAfterMs =
        typeof rec.retryAfterMs === "number" && Number.isFinite(rec.retryAfterMs)
          ? rec.retryAfterMs
          : undefined;
      const cfRay = typeof rec.cfRay === "string" && rec.cfRay.trim() ? rec.cfRay.trim() : undefined;
      const cfMitigated =
        typeof rec.cfMitigated === "string" && rec.cfMitigated.trim()
          ? rec.cfMitigated.trim()
          : undefined;
      const contentType =
        typeof rec.contentType === "string" && rec.contentType.trim()
          ? rec.contentType.trim()
          : undefined;
      return {
        status,
        isChallenge,
        isChallenge429: status === 429 && isChallenge,
        isUnauthenticated: Boolean(rec.isUnauthenticated),
        localCooldown,
        rateLimitedMs: retryAfterMs,
        cfRay,
        cfMitigated,
        contentType,
      };
    }
    return {
      status: 200,
      isChallenge: false,
      isChallenge429: false,
      isUnauthenticated: false,
      localCooldown: false,
    };
  }

  /**
   * Execute any unified Discourse operation natively inside Rust `BridgeEngine` (`LindoHttpTransport`).
   * Automatically links Desktop manual force-retry (foreground-only consumption), in-flight GET coalescing,
   * traffic diagnostics ring, and recoveryEpoch, and decodes structured Rust `DiscourseError` JSON.
   */
  static async call<T = unknown>(op: string, params: Record<string, unknown> = {}): Promise<T> {
    const background = Boolean(params.background);
    const isReadOp = LindoDiscourseClient.isCoalesceableReadOp(op, params);
    const forceRetry = Boolean(
      params.forceRetry ??
        (!background && isReadOp ? LindoDiscourseClient.observer?.shouldForceRetry?.(background) : false)
    );
    const writeSessionPin =
      !isReadOp && !params.expectedSession
        ? LindoDiscourseClient.observer?.getWriteExpectedSession?.()
        : undefined;
    const payload: Record<string, unknown> = {
      scope: LindoDiscourseClient.SCOPE,
      ...params,
      ...(writeSessionPin ? { expectedSession: writeSessionPin } : {}),
      ...(forceRetry ? { forceRetry: true } : {}),
    };

    // Manual retries skip stale caches & auto reads (payload contains `forceRetry: true`),
    // while simultaneous taps still coalesce onto one live request.
    const coalesceKey = isReadOp
      ? `${op}:${LindoDiscourseClient.stableStringify(payload)}`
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
        const resolvedOutcome = LindoDiscourseClient.resolveResolvedOutcome(op, result);
        LindoDiscourseClient.observer?.onOutcome?.({
          op,
          durationMs,
          background,
          status: resolvedOutcome.status,
          isChallenge: resolvedOutcome.isChallenge,
          isChallenge429: resolvedOutcome.isChallenge429,
          isUnauthenticated: resolvedOutcome.isUnauthenticated,
          localCooldown: resolvedOutcome.localCooldown,
          rateLimitedMs: resolvedOutcome.rateLimitedMs,
          cfRay: resolvedOutcome.cfRay,
          cfMitigated: resolvedOutcome.cfMitigated,
          contentType: resolvedOutcome.contentType,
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
      fancyTitle: typeof raw.fancyTitle === "string" && raw.fancyTitle.trim() ? raw.fancyTitle : undefined,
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

  static fetchTopicFeed(params: {
    sort: string;
    page?: number;
    categoryId?: number | null;
    categorySlug?: string | null;
    parentCategorySlug?: string | null;
    tag?: string | null;
    topPeriod?: string | null;
    order?: string | null;
    username?: string | null;
    createdBefore?: string | null;
    background?: boolean;
    allowFollowFallbacks?: boolean;
  }): Promise<{
    topics: Array<Record<string, unknown>>;
    hasMore: boolean;
    nextCursor?: string | null;
    sourceFormat?: string;
    mutedCategoryNewFallback?: boolean;
  }> {
    return LindoDiscourseClient.call("fetch_topic_feed", params);
  }

  static fetchCustomRangeTopTopics(params: {
    afterDate?: string;
    beforeDate?: string;
    orderBy?: string;
    categorySlug?: string | null;
    tag?: string | null;
    page?: number;
    allowPartialDates?: boolean;
  }): Promise<{ topics: Array<Record<string, unknown>>; hasMore: boolean; query?: string }> {
    return LindoDiscourseClient.call("fetch_custom_range_top_topics", {
      ...params,
      background: true,
    });
  }

  static fetchSiteCategories(params: {
    background?: boolean;
    fallbackCategoriesJson?: boolean;
    owner?: string;
  }): Promise<{
    source: string;
    canCreateTag: boolean | null;
    categories: Array<Record<string, unknown>>;
  }> {
    return LindoDiscourseClient.call("fetch_site_categories", params);
  }

  static fetchCurrentSession(background = true): Promise<{
    authenticated: boolean;
    currentUser: {
      id: number;
      username: string;
      name: string;
      avatarTemplate: string;
      animatedAvatar: string | null;
      trustLevel: number;
      canUseTemplates?: boolean | null;
      title: string | null;
      admin: boolean;
      moderator: boolean;
      unreadNotifications?: number | null;
      unreadHighPriorityNotifications?: number | null;
      unreadPrivateMessages?: number | null;
      allUnreadNotificationsCount?: number | null;
      seenNotificationId?: number | null;
    } | null;
  }> {
    return LindoDiscourseClient.call("fetch_current_session", { background });
  }

  static fetchSiteEnabledReactions(): Promise<{ reactions: string[] | null }> {
    return LindoDiscourseClient.call("fetch_site_enabled_reactions", {});
  }

  static pollMessageBus(params: {
    clientId: string;
    channels: Record<string, string | number>;
    foreground?: boolean;
    disableLongPolling?: boolean;
  }): Promise<{
    messages: Array<Record<string, unknown>>;
    deferred?: boolean;
    nextDelayMs?: number;
    liveConfirmed?: boolean;
    fallbackPollingNeeded?: boolean;
    unsupported?: boolean;
    suspended?: boolean;
    disabledReason?: string;
  }> {
    return LindoDiscourseClient.call("poll_message_bus", params);
  }

  static getMessageBusStatus(): Promise<{
    discovered: boolean;
    baseUrl: string;
    crossOrigin: boolean;
    hasSharedKey: boolean;
    enabled: boolean;
    liveConfirmed: boolean;
    fallbackPollingNeeded: boolean;
    endpointUnsupported: boolean;
    challengeSuspended: boolean;
    transportSuspended: boolean;
    authSuspended: boolean;
    disabledReason: string;
    backoffRemainingMs: number;
  }> {
    return LindoDiscourseClient.call("message_bus_status", {});
  }

  static fetchDirectLinkPreview(params: {
    topicId: number;
    postNumber?: number;
  }): Promise<{
    preview: {
      topicId: number;
      postNumber: number;
      visited: boolean;
      title: string;
      blurb: string;
      username: string;
      avatarTemplate: string;
      createdAt: string;
      categoryId?: number | null;
      categoryName?: string | null;
      categoryColorHex?: string | null;
      likeCount: number;
      postsCount: number;
    } | null;
  }> {
    return LindoDiscourseClient.call("fetch_direct_link_preview", params);
  }

  static fetchForumTemplates(owner?: string): Promise<{
    templates: Array<{ id: number; title: string; content: string; tags: string[]; usages: number }>;
  }> {
    return LindoDiscourseClient.call("fetch_forum_templates", owner ? { owner } : {});
  }

  static fetchSiteEmojis(background = true): Promise<{
    entries: Array<{ group: string; name: string; url: string }>;
  }> {
    return LindoDiscourseClient.call("fetch_site_emojis", { background });
  }

  static fetchUploadShortUrls(shortUrls: string[]): Promise<{ resolved: Record<string, string> }> {
    return LindoDiscourseClient.call("fetch_upload_short_urls", {
      shortUrls,
      background: true,
    });
  }

  static fetchPostLocationById(postId: number): Promise<{ topicId: number; postNumber: number } | null> {
    return LindoDiscourseClient.call("fetch_post_location_by_id", { postId });
  }

  static fetchTopicDetail(params: {
    topicId: number;
    targetPostNumber?: number | null;
    onlyOpUsername?: string | null;
    summaryFilter?: boolean;
    trackVisit?: boolean;
    background?: boolean;
    retryTransientWithoutTrack?: boolean;
  }): Promise<Record<string, unknown>> {
    return LindoDiscourseClient.call("fetch_topic_detail", params);
  }

  static fetchPostsByIds(params: {
    topicId: number;
    postIds: number[];
    lastReadPostNumber?: number | null;
    background?: boolean;
  }): Promise<{ posts: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_posts_by_ids", params);
  }

  static fetchNewTopicReplies(params: {
    topicId: number;
    afterPostNumber: number;
    lastReadPostNumber?: number | null;
    background?: boolean;
  }): Promise<{ posts: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_new_topic_replies", params);
  }

  static fetchTopicTailNewPosts(params: {
    topicId: number;
    afterPostNumber: number;
    loadedPostIds: number[];
    maxFetch?: number;
    lastReadPostNumber?: number | null;
  }): Promise<{
    posts: Array<Record<string, unknown>>;
    incomingStreamIds: number[];
    newIds: number[];
  }> {
    return LindoDiscourseClient.call("fetch_topic_tail_new_posts", params);
  }

  static fetchPostByNumber(params: {
    topicId: number;
    postNumber: number;
    background?: boolean;
    fallbackPostId?: number | null;
  }): Promise<{ post: Record<string, unknown> | null }> {
    return LindoDiscourseClient.call("fetch_post_by_number", params);
  }

  static fetchPostReplies(params: {
    postId: number;
    background?: boolean;
  }): Promise<{ replies: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_post_replies", params);
  }

  static fetchNestedTopicTree(
    topicId: number,
    page = 0,
    background = false
  ): Promise<{
    kind: "nested" | "flat";
    meta: {
      title: string;
      categoryId?: number | null;
      categoryName?: string | null;
      tags: string[];
      postsCount: number;
      highestPostNumber: number;
      views?: number | null;
      bookmarked: boolean;
      bookmarkId?: number | null;
      validReactions: string[];
      opUsername?: string | null;
      lastReadPostNumber?: number | null;
    };
    opPost: Record<string, unknown> | null;
    roots: Array<Record<string, unknown>>;
    posts: Array<Record<string, unknown>>;
    streamIds: number[];
    hasMoreRoots: boolean;
    page: number;
  }> {
    return LindoDiscourseClient.call("fetch_nested_topic_tree", { topicId, page, background });
  }

  static fetchNestedTopicChildren(
    topicId: number,
    postNumber: number,
    page = 0,
    background = false
  ): Promise<{
    children: Array<Record<string, unknown>>;
    hasMore: boolean;
    page: number;
  }> {
    return LindoDiscourseClient.call("fetch_nested_topic_children", {
      topicId,
      postNumber,
      page,
      background,
    });
  }

  static fetchPostRevisions(
    postId: number,
    revision?: number
  ): Promise<Record<string, unknown>> {
    return LindoDiscourseClient.call("fetch_post_revisions", {
      postId,
      ...(revision ? { revision } : {}),
    });
  }

  static fetchReactionUsers(
    postId: number,
    reactionId?: string
  ): Promise<{ groups: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_reaction_users", {
      postId,
      ...(reactionId ? { reactionId } : {}),
    });
  }

  static fetchPollVoters(
    postId: number,
    pollName: string,
    optionId: string,
    page = 1
  ): Promise<{ voters: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("fetch_poll_voters", {
      postId,
      pollName,
      optionId,
      page,
    });
  }

  static fetchTopicAiSummary(
    topicId: number,
    allowGenerate = true,
    background = false
  ): Promise<{ summary: string | null; pending?: boolean }> {
    return LindoDiscourseClient.call("fetch_topic_ai_summary", {
      topicId,
      allowGenerate,
      background,
    });
  }

  static sendTopicTimings(params: {
    topicId: number;
    topicTimeMs: number;
    timings: Record<string, number>;
    isPresent?: boolean;
  }): Promise<{
    ok: boolean;
    status: number;
    isChallenge: boolean;
    isRateLimited: boolean;
    isUnauthenticated: boolean;
    localCooldown: boolean;
    locallyDeferred?: boolean;
    transientError?: boolean;
    retryAfterMs?: number | null;
    cfRay?: string;
    cfMitigated?: string;
    contentType?: string;
  }> {
    return LindoDiscourseClient.call("send_topic_timings", {
      ...params,
      background: true,
    });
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
    tagIds?: Record<string, number>;
    includeCategoryAndTags?: boolean;
  }): Promise<{ ok: boolean; title?: string }> {
    return LindoDiscourseClient.call("update_topic_metadata", params);
  }

  static deletePost(postId: number): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("delete_post", { postId });
  }

  static createTopic(params: {
    title: string;
    raw: string;
    categoryId: number;
    tags: string[];
    tagIds?: Record<string, number>;
    archetype?: string;
    isWarning?: boolean;
    draftKey?: string;
    typingDurationMs?: number;
    composerOpenDurationMs?: number;
    referer?: string;
  }): Promise<{ enqueued: boolean; topicId: number }> {
    return LindoDiscourseClient.call("create_topic", params);
  }

  static createReply(params: {
    topicId: number;
    raw: string;
    replyToPostNumber?: number;
    archetype?: string;
    isWarning?: boolean;
    draftKey?: string;
    typingDurationMs?: number;
    composerOpenDurationMs?: number;
    referer?: string;
  }): Promise<{ enqueued: boolean; post: Record<string, unknown> | null }> {
    return LindoDiscourseClient.call("create_reply", params);
  }

  static updatePost(params: {
    postId: number;
    topicId?: number;
    raw: string;
    editReason?: string;
    referer?: string;
  }): Promise<{ post: Record<string, unknown> }> {
    return LindoDiscourseClient.call("update_post", params);
  }

  static togglePostReaction(params: {
    postId: number;
    reactionId?: string;
    currentlyReacted?: boolean;
    allowCoreLikeFallback?: boolean;
    reconcileOnAmbiguous2xx?: boolean;
  }): Promise<{
    ok: boolean;
    reacted: boolean | null;
    reactionId: string;
    hasReactionFields: boolean;
    post: Record<string, unknown> | null;
  }> {
    return LindoDiscourseClient.call("toggle_post_reaction", params);
  }

  static toggleCorePostLike(
    postId: number,
    currentlyLiked: boolean
  ): Promise<{ ok: boolean; reacted: boolean | null; post: Record<string, unknown> | null }> {
    return LindoDiscourseClient.call("toggle_core_post_like", { postId, currentlyLiked });
  }

  static createPostBoost(params: {
    postId: number;
    raw: string;
    referer?: string;
  }): Promise<{ ok: boolean; boost: Record<string, unknown> | null }> {
    return LindoDiscourseClient.call("create_post_boost", params);
  }

  static voteInPoll(
    postId: number,
    pollName: string,
    options: string[]
  ): Promise<{ ok: boolean; poll: Record<string, unknown> | null; vote: string[] }> {
    return LindoDiscourseClient.call("vote_in_poll", { postId, pollName, options });
  }

  static removePollVote(
    postId: number,
    pollName: string
  ): Promise<{ ok: boolean; poll: Record<string, unknown> | null }> {
    return LindoDiscourseClient.call("remove_poll_vote", { postId, pollName });
  }

  static saveBookmark(params: {
    bookmarkableId: number;
    bookmarkableType?: "Post" | "Topic";
    existingBookmarkId?: number | null;
    name?: string;
    reminderAt?: string | null;
    autoDeletePreference?: number;
    includeEmptyName?: boolean;
  }): Promise<{ id: number; name: string | null; reminderAt: string | null }> {
    return LindoDiscourseClient.call("save_bookmark", params);
  }

  static invitePmUser(topicId: number, username: string): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("invite_pm_user", { topicId, username });
  }

  static removePmUser(topicId: number, username: string): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("remove_pm_user", { topicId, username });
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

  static searchCommunity(params: {
    query: string;
    page?: number;
    omitPageOne?: boolean;
    order?: string | null;
    filters?: {
      categorySlug?: string | null;
      tag?: string | null;
      author?: string | null;
      inTitle?: boolean;
      solved?: boolean;
      afterDate?: string | null;
      afterDays?: number | null;
    } | null;
    background?: boolean;
    includeInlineUsers?: boolean;
    inlineUserLimit?: number;
  }): Promise<{
    posts: Array<Record<string, unknown>>;
    topics: Array<Record<string, unknown>>;
    users: Array<Record<string, unknown>>;
    tags: Array<Record<string, unknown>>;
    hasMore: boolean;
  }> {
    return LindoDiscourseClient.call("search_community", params);
  }

  static searchDirectoryUsers(
    term: string,
    limit = 15,
    background = true
  ): Promise<{ users: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("search_directory_users", {
      term,
      limit,
      background,
    });
  }

  static searchMentionUsers(params: {
    term: string;
    topicId?: number | null;
    categoryId?: number | null;
    limit?: number;
    background?: boolean;
  }): Promise<{
    users: Array<Record<string, unknown>>;
    groups: Array<Record<string, unknown>>;
  }> {
    return LindoDiscourseClient.call("search_mention_users", params);
  }

  static searchTopicsForLinkPicker(
    query: string,
    limit = 12,
    background = true
  ): Promise<{ posts: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("search_topics_for_link_picker", {
      query,
      limit,
      background,
    });
  }

  static fetchCategoryAllowedTags(params: {
    categoryId: number;
    query: string;
    selectedTags?: string[];
    selectedTagIds?: number[];
    prioritizeRecentWhenBlank?: boolean;
    allowLimit5Fallback?: boolean;
    background?: boolean;
  }): Promise<{
    options: Array<Record<string, unknown>>;
    requiredGroup: string | null;
    forbiddenMessage: string | null;
    forbidden: boolean;
    maxTagsPerTopic: number;
  }> {
    return LindoDiscourseClient.call("fetch_category_allowed_tags", params);
  }

  static searchBrowseTags(params: {
    query: string;
    maxResults?: number;
    background?: boolean;
  }): Promise<{ tags: Array<Record<string, unknown>> }> {
    return LindoDiscourseClient.call("search_browse_tags", params);
  }

  static fetchNotificationsPage(params: {
    nextPageUrl?: string | null;
    background?: boolean;
    expectedSession?: Record<string, unknown>;
  }): Promise<{
    items: Array<Record<string, unknown>>;
    nextPageUrl: string | null;
    avatarWarmups: Array<{ username: string; avatarTemplate: string }>;
  }> {
    return LindoDiscourseClient.call("fetch_notifications_page", params);
  }

  static markNotificationsRead(params: {
    notificationId?: number | null;
    background?: boolean;
  } = {}): Promise<{ ok: boolean; notificationId: number | null }> {
    return LindoDiscourseClient.call("mark_notifications_read", params);
  }

  static fetchPrivateMessages(params: {
    username: string;
    box?: "inbox" | "sent" | "new" | "unread" | "archive";
    page?: number;
    omitPageZero?: boolean;
    background?: boolean;
  }): Promise<{
    topics: Array<Record<string, unknown>>;
    hasMore: boolean;
    moreTopicsUrl: string | null;
    perPage: number;
    page: number;
  }> {
    return LindoDiscourseClient.call("fetch_private_messages", params);
  }

  static fetchChatChannels(params: {
    background?: boolean;
    expectedSession?: Record<string, unknown>;
  }): Promise<{
    directMessageChannels?: Array<Record<string, unknown>>;
    publicChannels?: Array<Record<string, unknown>>;
    channelTracking?: Record<string, { unreadCount: number; watchedThreadsUnreadCount: number }>;
    messageBusLastIds?: {
      newChannel: number;
      userTrackingState: number;
      bulkUserTrackingState: number;
      userChannelMute: number;
    };
    hasDirectMessageChannels?: boolean;
    hasChannelTracking?: boolean;
  }> {
    return LindoDiscourseClient.call("fetch_chat_channels", params);
  }

  static fetchChatHistory(params: {
    channelId: number;
    beforeMessageId?: number | null;
    pageSize?: number;
    background?: boolean;
    expectedSession?: Record<string, unknown>;
  }): Promise<{
    messages?: Array<Record<string, unknown>>;
  }> {
    return LindoDiscourseClient.call("fetch_chat_history", params);
  }

  static sendChatMessage(params: {
    channelId: number;
    message: string;
    replyToId?: number | null;
    uploadId?: number | null;
    expectedSession?: Record<string, unknown>;
  }): Promise<{ messageId: number }> {
    return LindoDiscourseClient.call("send_chat_message", params);
  }

  static markChatRead(params: {
    channelId: number;
    messageId: number;
    background?: boolean;
  }): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("mark_chat_read", params);
  }

  static openDirectChatChannel(params: {
    targetUsername: string;
    selfUsername?: string;
    expectedSession?: Record<string, unknown>;
  }): Promise<{ id: number; channel: Record<string, unknown> }> {
    return LindoDiscourseClient.call("open_direct_chat_channel", params);
  }

  static fetchPublicUserProfile(params: {
    username: string;
    fallbackCardOnError?: boolean;
    includeSummary?: boolean;
    viewerUsername?: string;
    includeFollowingCheck?: boolean;
  }): Promise<Record<string, unknown>> {
    return LindoDiscourseClient.call("fetch_public_user_profile", params);
  }

  static fetchUserActions(params: {
    username: string;
    filter?: string | null;
    offset?: number;
    background?: boolean;
  }): Promise<{
    items: Array<Record<string, unknown>>;
  }> {
    return LindoDiscourseClient.call("fetch_user_actions", params);
  }

  static fetchUserBookmarks(params: {
    username: string;
    page?: number;
    omitPageZero?: boolean;
  }): Promise<{
    bookmarks: Array<Record<string, unknown>>;
    hasMore: boolean;
  }> {
    return LindoDiscourseClient.call("fetch_user_bookmarks", params);
  }

  static fetchUserBadges(params: {
    username: string;
    background?: boolean;
    allowUnderscoreFallback?: boolean;
    expectedSession?: Record<string, unknown>;
  }): Promise<{
    badges: Array<Record<string, unknown>>;
  }> {
    return LindoDiscourseClient.call("fetch_user_badges", params);
  }

  static fetchAllSiteBadges(params: {
    background?: boolean;
    filterListableEnabled?: boolean;
  } = {}): Promise<{
    badges: Array<Record<string, unknown>>;
  }> {
    return LindoDiscourseClient.call("fetch_all_site_badges", params);
  }

  static fetchBadgeDetail(badgeId: number): Promise<{
    badge: Record<string, unknown> | null;
    rawBadge: Record<string, unknown>;
  }> {
    return LindoDiscourseClient.call("fetch_badge_detail", { badgeId });
  }

  static fetchUserPreferences(params: {
    username: string;
    includeBadgeTitlesEndpoint?: boolean;
    expectedSession?: Record<string, unknown>;
  }): Promise<Record<string, unknown>> {
    return LindoDiscourseClient.call("fetch_user_preferences", params);
  }

  static updateUserProfile(params: {
    username: string;
    displayName?: string;
    bioRaw?: string;
    title?: string;
    location?: string;
    website?: string;
    hidePresence?: boolean;
    allowPrivateMessages?: boolean;
    options?: Record<string, number>;
  }): Promise<{ ok: boolean }> {
    return LindoDiscourseClient.call("update_user_profile", params);
  }
}
