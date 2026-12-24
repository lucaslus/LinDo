// @contract
// Owned state:    none (stateless Discourse cloud drafts CRUD via LindoDiscourseClient)
// Inputs/Events:  fetchCloudDrafts, fetchSingleCloudDraft, saveCloudDraft, deleteCloudDraft
// Forbidden:      silently discarding sequence numbers on cloud draft mutations
// Log tag:        [desktop.drafts]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/composerDraftClearing.test.ts

import { ForumUnread, forumTotal, isPrivateNotice, splitSessionUnread } from "../messageUnread";
import { clearTopicPositions } from "../topicResume";
import { chatFile, messageRows, optionValues, type Options } from "../communityTools";
import { siteEmojiGroup } from "../siteEmojiPacks";
import { invoke } from "@tauri-apps/api/core";
import { DiscourseClientError, LindoDiscourseClient } from "../LindoDiscourseClient";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { useEffect, useState } from "react";
import type React from "react";
import type {
  BootstrapPayload,
  CategoryMeta,
  ClearLocalCachesResult,
  CloudDraftItem,
  CommunitySearchFilters,
  CommunitySearchTagHit,
  CommunitySearchUserHit,
  ConnectMetricItem,
  ConnectTrustLevelReport,
  CustomEmojiItem,
  CustomTopOrder,
  DesktopUpdateInfo,
  EchDesktopSnapshot,
  VpnBypassScanReport,
  FlairInfo,
  FollowUserEntry,
  GrantedBadge,
  LocalDraftRecord,
  LocalHistoryItem,
  MentionUserCandidate,
  NotificationItem,
  PendingPostItem,
  PinnedTopicRecord,
  PollVoterItem,
  PostBoostItem,
  PostItemModel,
  PostLinkCountItem,
  PostPollModel,
  PostReactionItem,
  PostRevisionDetail,
  PublicUserProfile,
  ReactionUserGroup,
  SiteHttpResponse,
  TagChoiceOption,
  TagChoiceResult,
  TopicDetailModel,
  TopicMapInfo,
  TopicMapLink,
  TopicMapParticipant,
  TopicPoster,
  TopicSummary,
  UserAccountPreferencesSnapshot,
  UserActivityItem,
  UserPreferences,
  UserProfile,
} from "../types";
import { clearCookedMemoryCaches, parseInternalTopicLink } from "../cooked";
import { extractUsernameFromAvatarUrl, resolveAvatarUrl, resolveForumAssetUrl } from "../palette";
import {
  diagLog,
  formatLast10sApiTraffic,
  normalizeApiPathForDiag,
  recordApiTraffic,
  recordDiagBreadcrumb,
  registerDiagMemoryCollector,
} from "../diagnostics";
import { FORUM_CONNECTION_PENDING } from "../verificationStatus";
import { parseForumTemplates } from "../composerTemplates";
import {
  clearForumMediaBlobCache,
  getCachedUploadShortUrl,
  registerShortUrlResolver,
  rememberUploadShortUrl,
} from "../forumMedia";
import { registerCustomSiteEmojis } from "../markdownPreview";
import {
  ScreenTrackController,
  type TimingBatchPayload,
  type TimingSendOutcome,
} from "../screenTrack";
import { buildOwnerExpectedSession, getJsonOrThrow, mutateJsonOrThrow, rethrowDiscourseAsSiteError, SiteError } from "../session/desktopSessionContext";

export async function fetchCloudDrafts(): Promise<CloudDraftItem[]> {
  try {
    const res = await LindoDiscourseClient.fetchCloudDrafts();
    return (res?.drafts ?? [])
      .map((raw) => LindoDiscourseClient.toDesktopCloudDraft(raw))
      .filter(
        (d) =>
          Boolean(d.draftKey) &&
          (Boolean(d.raw.trim()) || Boolean(d.title.trim()) || Boolean(d.recipients?.trim()))
      );
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "加载云端草稿失败");
  }
}

export async function fetchSingleCloudDraft(draftKey: string): Promise<{ draft: CloudDraftItem | null; sequence: number }> {
  try {
    const res = await LindoDiscourseClient.fetchCloudDraftByKey(draftKey.trim());
    const sequence = Number(res?.sequence ?? 0);
    const draft = res?.draft ? LindoDiscourseClient.toDesktopCloudDraft(res.draft) : null;
    return { draft, sequence };
  } catch (err) {
    if (err instanceof DiscourseClientError && err.status === 404) {
      return { draft: null, sequence: 0 };
    }
    rethrowDiscourseAsSiteError(err, "读取云端草稿失败");
  }
}

export async function saveCloudDraft(params: {
  draftKey: string;
  sequence: number;
  data: Record<string, any>;
}): Promise<number> {
  try {
    const d = params.data || {};
    const res = await LindoDiscourseClient.saveCloudDraft({
      draftKey: params.draftKey,
      sequence: Math.max(0, params.sequence),
      replyRaw: String(d.reply ?? d.raw ?? ""),
      title: typeof d.title === "string" ? d.title : undefined,
      categoryId: d.categoryId != null ? Number(d.categoryId) : d.category_id != null ? Number(d.category_id) : null,
      tags: Array.isArray(d.tags) ? d.tags.map((t: any) => (typeof t === "string" ? t : String(t?.name ?? ""))).filter(Boolean) : undefined,
      replyToPostNumber: d.replyToPostNumber != null ? Number(d.replyToPostNumber) : null,
      action: typeof d.action === "string" ? d.action : undefined,
      topicId: d.topicId != null ? Number(d.topicId) : d.topic_id != null ? Number(d.topic_id) : null,
      postId: d.postId != null ? Number(d.postId) : d.post_id != null ? Number(d.post_id) : null,
      recipients: typeof d.recipients === "string" ? d.recipients : Array.isArray(d.recipients) ? d.recipients.join(",") : undefined,
      archetypeId: typeof d.archetypeId === "string" ? d.archetypeId : undefined,
      metaData: "metaData" in d ? d.metaData : undefined,
      composerTime: typeof d.composerTime === "number" && Number.isFinite(d.composerTime) ? Math.max(0, Math.round(d.composerTime)) : undefined,
      typingTime: typeof d.typingTime === "number" && Number.isFinite(d.typingTime) ? Math.max(0, Math.round(d.typingTime)) : undefined,
      originalText: typeof d.originalText === "string" ? d.originalText : undefined,
    });
    const nextSeq = Number(res?.draftSequence ?? params.sequence);
    return Number.isFinite(nextSeq) ? nextSeq : params.sequence;
  } catch (err) {
    rethrowDiscourseAsSiteError(err, "保存云端草稿失败");
  }
}

export async function deleteCloudDraft(draftKey: string, sequence = 0, verify = false): Promise<void> {
  try {
    const res = await LindoDiscourseClient.deleteCloudDraft(draftKey, sequence, false, false, verify);
    if (verify && !res?.deleted) {
      if (typeof res?.remainingSequence === "number" && Number.isFinite(res.remainingSequence)) {
        if (res.remainingSequence <= sequence) {
          throw new Error("云端草稿未清除");
        }
        return;
      }
      const remaining = await fetchSingleCloudDraft(draftKey);
      if (remaining.draft && remaining.sequence <= sequence) {
        throw new Error("云端草稿未清除");
      }
    }
  } catch (err) {
    if (err instanceof Error && err.message === "云端草稿未清除") throw err;
    rethrowDiscourseAsSiteError(err, "删除云端草稿失败");
  }
}

// Reuse successful reads only. A rejected request must not mask a manual retry.
