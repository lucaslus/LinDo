// @contract
// Owned state:    local user-card/lightbox zoom state
// Inputs/Events:  PublicUserCardModal, ImageLightboxModal
// Forbidden:      permanent transform/contain on modal overlay wrappers
// Log tag:        [desktop.screens.user_media_modals]
// Targeted test:  cd desktop-tauri && npx vitest run src/__tests__/userProfileBioMedia.test.ts

import { openUrl } from "@tauri-apps/plugin-opener";
import React,{ useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AutoLoadMoreSentinel } from "../components/AutoLoadMoreSentinel";
import { LinDoToastPill } from "../components/overlays/ReadingSyncVerifyPill";
import {
LinDoCategoryBadge,
LinDoIcons
} from "../components/LinDoIcons";
import { MascotIllustration } from "../components/MascotIllustration";
import { fetchPublicUserProfile, fetchUserActivityItems, fetchUserBadges, toggleFollowUser } from "../lib/topics/api";
import { saveBinaryFileInRust } from "../lib/bootstrap";
import { copyTextSafely } from "../lib/clipboard";
import {
classifyExternalUrl,
parseInternalForumLink,
rememberTrustedExternalHost,
type ExternalUrlAssessment
} from "../lib/cooked";
import {
discardFailedBlob,
reloadDirectImageCache,
useForumImageSrc
} from "../lib/forumMedia";
import { type GuestTarget } from "../lib/guestAndLinks";
import { isImeComposingEvent, matchesShortcutCode } from "../lib/imeGuard";
import {
badgeTierMeta,
formatCompactCount,
formatRelativeTime,
isHolographicTitle,
resolveCategoryVisual
} from "../lib/palette";
import type {
GrantedBadge,
PublicUserProfile,
UserActivityItem
} from "../lib/types";
import { useUiVisualMode } from "../lib/uiVisualMode";

import {
  classifyVerifyRecoveryError,
  resolveVerifyRecoveryLabel,
  type SubLoadErrorState,
} from "./screenSharedPrimitives";
import { formatProfileReadTime, userActionTypeLabel } from "./SearchScreen";
import { AvatarWithFlair, OfficialBadgeIcon, SafeForumExcerptHtml, StatusEmojiIcon, trustLevelLabel } from "./sharedUi";
import { ExternalLinkSafetyModal } from "./UpdateNotice";

export const PublicUserCardModal: React.FC<{
  username: string;
  isAuthorized: boolean;
  currentUsername?: string | null;
  lastVerifiedAtMs?: number | null;
  onTriggerVerify?: () => void;
  onStartPm: (recipientUsername: string) => void;
  onStartChat?: (recipientUsername: string) => Promise<void>;
  onOpenTopic: (topicId: number, title: string, postNumber?: number) => void;
  onInspectUser?: (username: string) => void;
  onInspectBadge?: (badge: GrantedBadge) => void;
  onOpenSiteBadges?: () => void;
  onOpenInAppUrl?: (url: string, opts?: { compact?: boolean; appTitle?: string; forceInApp?: boolean }) => void;
  openExternalLinksInAppWindow?: boolean;
  onRequestGuestLogin?: (title: string, subtitle: string, target?: GuestTarget) => void;
  onNotify?: (message: string) => void;
  onClose: () => void;
}> = ({
  username,
  isAuthorized,
  currentUsername,
  lastVerifiedAtMs,
  onTriggerVerify,
  onStartPm,
  onStartChat,
  onOpenTopic,
  onInspectUser,
  onInspectBadge,
  onOpenSiteBadges,
  onOpenInAppUrl,
  openExternalLinksInAppWindow = false,
  onRequestGuestLogin,
  onNotify,
  onClose,
}) => {
  const [profile, setProfile] = useState<PublicUserProfile | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<SubLoadErrorState | null>(null);
  const [reloadToken, setReloadToken] = useState(0);

  const [following, setFollowing] = useState(false);
  const [togglingFollow, setTogglingFollow] = useState(false);
  const [startingChat, setStartingChat] = useState(false);
  const [followError, setFollowError] = useState<SubLoadErrorState | null>(null);

  const [showMoreStats, setShowMoreStats] = useState(false);
  const [activeTab, setActiveTab] = useState<"all" | "topics" | "replies" | "badges">("all");

  const [allActions, setAllActions] = useState<UserActivityItem[]>([]);
  const [topicActions, setTopicActions] = useState<UserActivityItem[] | null>(null);
  const [replyActions, setReplyActions] = useState<UserActivityItem[] | null>(null);
  const [hasMoreAll, setHasMoreAll] = useState(false);
  const [hasMoreTopics, setHasMoreTopics] = useState(false);
  const [hasMoreReplies, setHasMoreReplies] = useState(false);
  const [tabLoading, setTabLoading] = useState(false);
  const [loadingMore, setLoadingMore] = useState(false);
  const [loadMoreError, setLoadMoreError] = useState<SubLoadErrorState | null>(null);

  const [allBadges, setAllBadges] = useState<GrantedBadge[] | null>(null);
  const [badgesLoading, setBadgesLoading] = useState(false);
  const [badgesError, setBadgesError] = useState<SubLoadErrorState | null>(null);
  const [badgesRetryNonce, setBadgesRetryNonce] = useState(0);
  const lastHandledVerifyAtRef = useRef<number | null>(lastVerifiedAtMs ?? null);

  const [pendingExternalLink, setPendingExternalLink] = useState<ExternalUrlAssessment | null>(
    null
  );
  const [blockedLinkNotice, setBlockedLinkNotice] = useState<string | null>(null);
  const [localToast, setLocalToast] = useState<string | null>(null);
  const localToastTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (localToastTimerRef.current) clearTimeout(localToastTimerRef.current);
    };
  }, []);

  const handleCopyUserId = useCallback(
    async (rawHandle: string) => {
      const clean = (rawHandle || "").trim().replace(/^@+/, "").trim();
      if (!clean) return;
      const ok = await copyTextSafely(clean);
      if (!ok) return;
      const msg = `已复制 @${clean}`;
      if (onNotify) {
        onNotify(msg);
      } else {
        setLocalToast(msg);
        if (localToastTimerRef.current) clearTimeout(localToastTimerRef.current);
        localToastTimerRef.current = setTimeout(() => {
          setLocalToast(null);
          localToastTimerRef.current = null;
        }, 2200);
      }
    },
    [onNotify]
  );

  const isSelf =
    Boolean(currentUsername) && currentUsername!.toLowerCase() === username.toLowerCase();

  useEffect(() => {
    let alive = true;
    setProfile(null);
    setFollowing(false);
    setLoading(true);
    setLoadError(null);
    setFollowError(null);
    setShowMoreStats(false);
    setActiveTab("all");
    setAllActions([]);
    setTopicActions(null);
    setReplyActions(null);
    setAllBadges(null);
    setBadgesError(null);
    setLoadMoreError(null);

    void (async () => {
      try {
        const [loadedProfile, initialActions] = await Promise.all([
          fetchPublicUserProfile(username),
          fetchUserActivityItems(username, null, 0).catch(() => []),
        ]);
        if (!alive) return;
        setProfile(loadedProfile);
        setAllActions(initialActions);
        setHasMoreAll(initialActions.length >= 20);
        const authoritativeFollow =
          typeof loadedProfile.isFollowing === "boolean"
            ? loadedProfile.isFollowing
            : loadedProfile.isFollowedHint === true;
        setFollowing(Boolean(isAuthorized && !isSelf && authoritativeFollow));
      } catch (err: any) {
        if (!alive) return;
        setLoadError(classifyVerifyRecoveryError(err, "加载用户资料失败，请重试"));
      } finally {
        if (alive) setLoading(false);
      }
    })();

    return () => {
      alive = false;
    };
  }, [username, reloadToken, isAuthorized, isSelf]);

  // Lazy-load secondary tabs on selection
  useEffect(() => {
    if (!profile) return;
    let alive = true;
    setLoadMoreError(null);

    if (activeTab === "topics" && topicActions === null) {
      setTabLoading(true);
      fetchUserActivityItems(username, "4", 0)
        .then((items) => {
          if (!alive) return;
          setTopicActions(items);
          setHasMoreTopics(items.length >= 20);
        })
        .catch(() => {
          if (!alive) return;
          setTopicActions(allActions.filter((a) => a.actionType === 4));
          setHasMoreTopics(false);
        })
        .finally(() => {
          if (alive) setTabLoading(false);
        });
    } else if (activeTab === "replies" && replyActions === null) {
      setTabLoading(true);
      fetchUserActivityItems(username, "5", 0)
        .then((items) => {
          if (!alive) return;
          setReplyActions(items);
          setHasMoreReplies(items.length >= 20);
        })
        .catch(() => {
          if (!alive) return;
          setReplyActions(allActions.filter((a) => a.actionType === 5));
          setHasMoreReplies(false);
        })
        .finally(() => {
          if (alive) setTabLoading(false);
        });
    } else if (activeTab === "badges" && allBadges === null) {
      setBadgesLoading(true);
      setBadgesError(null);
      fetchUserBadges(username, false, false)
        .then((list) => {
          if (!alive) return;
          setAllBadges(list);
        })
        .catch((err: any) => {
          if (!alive) return;
          setBadgesError(classifyVerifyRecoveryError(err, "加载徽章失败，请重试"));
        })
        .finally(() => {
          if (alive) setBadgesLoading(false);
        });
    }
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeTab, profile?.username, badgesRetryNonce]);

  useEffect(() => {
    if (!followError || resolveVerifyRecoveryLabel(followError)) return;
    const t = setTimeout(() => setFollowError(null), 3200);
    return () => clearTimeout(t);
  }, [followError]);

  useEffect(() => {
    if (!blockedLinkNotice) return;
    const t = setTimeout(() => setBlockedLinkNotice(null), 2800);
    return () => clearTimeout(t);
  }, [blockedLinkNotice]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (isImeComposingEvent(e)) return;
      if (e.key === "Escape") {
        e.preventDefault();
        if (pendingExternalLink) setPendingExternalLink(null);
        else onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose, pendingExternalLink]);

  const handleSmartUrlClick = (rawHref: string, anchorEl?: HTMLAnchorElement | null) => {
    const href = (rawHref || "").trim();
    if (!href) return;
    const internal = parseInternalForumLink(href, anchorEl);
    if (internal) {
      if (internal.kind === "topic") {
        onClose();
        onOpenTopic(internal.topicId, "社区话题", internal.postNumber);
        return;
      }
      if (internal.kind === "user" && onInspectUser) {
        onInspectUser(internal.username);
        return;
      }
    }
    const assessment = classifyExternalUrl(href, anchorEl?.textContent);
    if (assessment.tier === "BLOCKED") {
      setBlockedLinkNotice(assessment.riskReason || "已拦截不安全链接");
      return;
    }
    if (assessment.tier === "INTERNAL") {
      if (onOpenInAppUrl) onOpenInAppUrl(assessment.normalizedUrl);
      else openUrl(assessment.normalizedUrl);
      return;
    }
    if (assessment.tier === "TRUSTED") {
      if (openExternalLinksInAppWindow && onOpenInAppUrl && /^https?:\/\//i.test(assessment.normalizedUrl)) {
        onOpenInAppUrl(assessment.normalizedUrl, { forceInApp: true });
      } else {
        openUrl(assessment.normalizedUrl);
      }
      return;
    }
    setPendingExternalLink(assessment);
  };

  const handleFollowClick = async () => {
    if (!isAuthorized) {
      onRequestGuestLogin?.("登录后关注用户", `登录后即可关注 @${username}，订阅对方动态`);
      return;
    }
    if (togglingFollow || !profile) return;
    const prev = following;
    const next = !prev;
    setFollowing(next);
    setTogglingFollow(true);
    setFollowError(null);
    try {
      await toggleFollowUser(profile.username, next);
      setProfile((cur) => (cur ? { ...cur, isFollowing: next, isFollowedHint: next } : cur));
    } catch (err: any) {
      setFollowing(prev);
      setFollowError(
        classifyVerifyRecoveryError(
          err,
          next ? "关注失败，请稍后重试" : "取消关注失败，请稍后重试"
        )
      );
    } finally {
      setTogglingFollow(false);
    }
  };

  const handlePmClick = () => {
    if (!isAuthorized) {
      onRequestGuestLogin?.("登录后发送私信", `登录后即可向 @${username} 发送站内私信`, { kind:"pm", recipient:profile?.username || username });
      return;
    }
    onClose();
    onStartPm(profile?.username || username);
  };

  const handleChatClick = async () => {
    const recipient = profile?.username || username;
    if (!isAuthorized) {
      onRequestGuestLogin?.("登录后发起一对一聊天", `登录后即可与 @${recipient} 实时聊天`, { kind: "chat", recipient });
      return;
    }
    if (!onStartChat || startingChat) return;
    setStartingChat(true);
    setFollowError(null);
    try {
      await onStartChat(recipient);
      onClose();
    } catch (err: any) {
      setFollowError(
        classifyVerifyRecoveryError(err, err?.message || "无法向该用户发起聊天")
      );
    } finally {
      setStartingChat(false);
    }
  };

  const handleLoadMoreActions = async () => {
    if (loadingMore || activeTab === "badges") return;
    const curList =
      activeTab === "topics"
        ? topicActions ?? []
        : activeTab === "replies"
          ? replyActions ?? []
          : allActions;
    const filter = activeTab === "topics" ? "4" : activeTab === "replies" ? "5" : null;
    setLoadingMore(true);
    setLoadMoreError(null);
    try {
      const next = await fetchUserActivityItems(username, filter, curList.length);
      if (activeTab === "topics") {
        setTopicActions([...curList, ...next]);
        setHasMoreTopics(next.length >= 20);
      } else if (activeTab === "replies") {
        setReplyActions([...curList, ...next]);
        setHasMoreReplies(next.length >= 20);
      } else {
        setAllActions([...curList, ...next]);
        setHasMoreAll(next.length >= 20);
      }
    } catch (err: any) {
      setLoadMoreError(classifyVerifyRecoveryError(err, "加载更多失败，请重试"));
    } finally {
      setLoadingMore(false);
    }
  };

  const distinctBadgeCount =
    allBadges?.length ?? Math.max(profile?.badgeCount ?? 0, profile?.badges.length ?? 0);

  const activeActivityList =
    activeTab === "topics"
      ? topicActions ?? []
      : activeTab === "replies"
        ? replyActions ?? []
        : allActions;

  const activeHasMore =
    activeTab === "topics"
      ? hasMoreTopics
      : activeTab === "replies"
        ? hasMoreReplies
        : hasMoreAll;

  useEffect(() => {
    if (!lastVerifiedAtMs || lastVerifiedAtMs === lastHandledVerifyAtRef.current) return;
    lastHandledVerifyAtRef.current = lastVerifiedAtMs;
    if (followError) {
      setFollowError(null);
    }
    if (loadError && !profile) {
      setReloadToken((n) => n + 1);
    } else if (activeTab === "badges" && badgesError) {
      setBadgesRetryNonce((n) => n + 1);
    } else if (loadMoreError && activeHasMore) {
      void handleLoadMoreActions();
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [lastVerifiedAtMs, followError, loadError, profile, activeTab, badgesError, loadMoreError, activeHasMore]);

  // 标记公开用户名片浮层，供增强阅读弹窗判断 Esc 关闭优先级。
  return (
    <div
      data-lindo-public-user-card="true"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/56 p-4"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label="个人主页"
        data-testid="public-user-card-modal"
        className="flex h-[min(640px,84vh)] w-[540px] max-w-full flex-col overflow-hidden rounded-[14px] shadow-2xl"
        style={{
          backgroundColor: "var(--card-surface)",
          border: "0.5px solid var(--hairline)",
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* 极简统一顶栏：仅保留标题与右上角统一关闭图标按钮，绝不在标题栏堆砌业务胶囊 */}
        <div className="lindo-hairline-b flex h-[46px] shrink-0 items-center justify-between gap-2 px-4">
          <div className="flex min-w-0 items-baseline gap-2">
            <span className="truncate text-[14.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
              个人主页
            </span>
            <span className="truncate text-[12px]" style={{ color: "var(--ink-tertiary)" }}>
              @{profile?.username || username}
            </span>
          </div>
          <button
            type="button"
            onClick={onClose}
            title="关闭"
            aria-label="关闭用户主页"
            className="lindo-interactive flex h-7.5 w-7.5 shrink-0 items-center justify-center rounded-lg cursor-pointer"
            style={{ color: "var(--ink-secondary)" }}
          >
            <LinDoIcons.Close size={16} />
          </button>
        </div>

        {(followError || blockedLinkNotice) && (
          <div
            role="alert"
            className="flex shrink-0 items-center justify-between gap-2 px-4 py-1.5 text-[12px]"
            style={{
              backgroundColor: "rgba(239, 68, 68, 0.10)",
              color: "#EF4444",
              borderBottom: "0.5px solid rgba(239, 68, 68, 0.22)",
            }}
          >
            <span>{followError?.message || blockedLinkNotice}</span>
            {followError && resolveVerifyRecoveryLabel(followError) && onTriggerVerify && (
              <button
                type="button"
                onClick={onTriggerVerify}
                className="shrink-0 rounded-md px-2.5 py-0.5 text-[11px] font-semibold cursor-pointer"
                style={{
                  backgroundColor: "var(--publish-btn-bg)",
                  color: "var(--publish-btn-fg)",
                }}
              >
                {resolveVerifyRecoveryLabel(followError)}
              </button>
            )}
          </div>
        )}

        {loading && !profile ? (
          <div data-testid="public-user-card-skeleton" className="flex flex-1 min-h-0 flex-col overflow-hidden">
            {/* 1:1 几何对齐骨架头部：加载完成原地替换，弹窗高度 0 跳变 */}
            <div className="shrink-0 px-5 pt-4 pb-3.5">
              <div className="flex items-start justify-between gap-3">
                <div className="flex min-w-0 flex-1 items-center gap-3.5">
                  <div className="lindo-shimmer h-[54px] w-[54px] shrink-0 rounded-full" />
                  <div className="min-w-0 flex-1 space-y-2">
                    <div className="lindo-shimmer h-[19px] w-32 rounded-md" />
                    <div className="flex items-center gap-2">
                      <span className="text-[12px]" style={{ color: "var(--ink-tertiary)" }}>
                        @{username}
                      </span>
                      <div className="lindo-shimmer h-3.5 w-20 rounded" />
                    </div>
                  </div>
                </div>
                {!isSelf && (
                  <div className="flex shrink-0 items-center gap-1.5 pt-0.5">
                    <div className="lindo-shimmer h-[30px] w-[62px] rounded-lg" />
                    <div className="lindo-shimmer h-[30px] w-[30px] rounded-lg" />
                  </div>
                )}
              </div>

              <div className="mt-3.5 space-y-2">
                <div className="lindo-shimmer h-3.5 w-11/12 rounded" />
                <div className="lindo-shimmer h-3 w-3/5 rounded" />
              </div>

              <div className="mt-3.5 flex items-center gap-6 pt-1">
                <div className="lindo-shimmer h-4 w-16 rounded" />
                <div className="lindo-shimmer h-4 w-20 rounded" />
                <div className="lindo-shimmer h-4 w-20 rounded" />
              </div>
            </div>

            <div
              aria-hidden="true"
              className="lindo-hairline-b lindo-hairline-t flex shrink-0 items-center gap-5 px-5 py-2.5 text-[13px]"
              style={{ color: "var(--ink-tertiary)" }}
            >
              <span className="font-semibold" style={{ color: "var(--ink-secondary)" }}>全部动态</span>
              <span>主题</span>
              <span>回复</span>
              <span>徽章</span>
            </div>

            <div className="flex-1 divide-y divide-[var(--hairline)] overflow-hidden">
              {Array.from({ length: 4 }).map((_, idx) => (
                <div key={idx} className="space-y-2 px-5 py-3.5">
                  <div className="flex items-center justify-between">
                    <div className="lindo-shimmer h-3 w-28 rounded" />
                    <div className="lindo-shimmer h-3 w-10 rounded" />
                  </div>
                  <div className="lindo-shimmer h-4 w-4/5 rounded" />
                  <div className="lindo-shimmer h-3.5 w-3/5 rounded" />
                </div>
              ))}
            </div>
          </div>
        ) : loadError && !profile ? (
          <div className="flex flex-1 flex-col items-center justify-center px-6 text-center">
            <MascotIllustration pose="retry" sizePx={48} className="mb-3" />
            <p className="text-[13px]" style={{ color: "var(--ink-secondary)" }}>
              {loadError.message}
            </p>
            <div className="mt-3.5 flex items-center gap-2">
              {resolveVerifyRecoveryLabel(loadError) && onTriggerVerify && (
                <button
                  type="button"
                  onClick={onTriggerVerify}
                  className="h-8 rounded-lg px-4 text-[12.5px] font-semibold cursor-pointer"
                  style={{
                    backgroundColor: "var(--publish-btn-bg)",
                    color: "var(--publish-btn-fg)",
                  }}
                >
                  {resolveVerifyRecoveryLabel(loadError)}
                </button>
              )}
              <button
                type="button"
                onClick={() => setReloadToken((n) => n + 1)}
                className="h-8 rounded-lg px-4 text-[12.5px] font-semibold cursor-pointer"
                style={
                  resolveVerifyRecoveryLabel(loadError) && onTriggerVerify
                    ? {
                        backgroundColor: "var(--subtle-surface)",
                        color: "var(--ink-primary)",
                        border: "0.5px solid var(--hairline)",
                      }
                    : {
                        backgroundColor: "var(--publish-btn-bg)",
                        color: "var(--publish-btn-fg)",
                      }
                }
              >
                重试
              </button>
            </div>
          </div>
        ) : profile ? (
          <div className="lindo-scroll flex-1 min-h-0">
            {/* 1. 扁平化 Lindo 风格身份区（零框套框，操作按钮自然归位到身份右侧） */}
            <div className="px-5 pt-4 pb-3.5">
              <div className="flex items-start justify-between gap-3">
                <div className="flex min-w-0 flex-1 items-start gap-3.5">
                  <AvatarWithFlair
                    username={profile.username}
                    avatarTemplate={profile.avatarTemplate}
                    animatedAvatar={profile.animatedAvatar}
                    primaryGroupName={profile.primaryGroupName}
                    flair={profile.flair}
                    sizePx={54}
                  />
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span
                        className="truncate text-[17.5px] font-bold leading-snug"
                        style={{ color: "var(--ink-primary)" }}
                      >
                        {profile.displayName}
                      </span>
                      {(profile.moderator || profile.admin) && (
                        <span
                          title={profile.admin ? "社区管理员" : "社区版主"}
                          aria-label={profile.admin ? "管理员" : "版主"}
                          className="inline-flex shrink-0 items-center"
                          style={{ color: "var(--brand-gold)" }}
                        >
                          <LinDoIcons.ShieldCheck size={14} />
                        </span>
                      )}
                      {profile.title && (
                        <span
                          className={
                            isHolographicTitle(profile.title)
                              ? "lindo-title-holo inline-block text-[11.5px]"
                              : "inline-block rounded-md px-1.5 py-0.5 text-[11px] font-medium"
                          }
                          style={
                            isHolographicTitle(profile.title)
                              ? undefined
                              : {
                                  backgroundColor: "var(--active-chip-bg)",
                                  color: "var(--active-chip-text)",
                                }
                          }
                        >
                          {profile.title}
                        </span>
                      )}
                    </div>

                    <div
                      className="mt-0.5 flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-[12.2px]"
                      style={{ color: "var(--ink-secondary)" }}
                    >
                      <button
                        type="button"
                        data-testid="public-user-handle-copy"
                        title="点击复制人员 ID"
                        aria-label={`复制人员 ID @${profile.username}`}
                        onClick={() => void handleCopyUserId(profile.username)}
                        className="lindo-interactive inline-flex max-w-full cursor-pointer items-center rounded px-0.5 -mx-0.5 text-left hover:underline"
                        style={{ color: "var(--ink-secondary)" }}
                      >
                        <span className="truncate">@{profile.username}</span>
                      </button>
                      <span>{" · "}{trustLevelLabel(profile.trustLevel)}</span>
                      {profile.status && (profile.status.emoji || profile.status.description) && (
                        <span
                          className="inline-flex max-w-full items-center gap-1 text-[12px]"
                          style={{ color: "var(--ink-tertiary)" }}
                        >
                          <span>·</span>
                          {profile.status.emoji && (
                            <span className="inline-flex shrink-0 items-center">
                              <StatusEmojiIcon emoji={profile.status.emoji} size={13} />
                            </span>
                          )}
                          {profile.status.description && (
                            <span className="truncate">{profile.status.description}</span>
                          )}
                        </span>
                      )}
                    </div>
                  </div>
                </div>

                {/* 右侧操作组：主操作按钮 + 统一纯图标次操作按钮 */}
                {!isSelf && !profile.isSuspended && (
                  <div className="flex shrink-0 items-center gap-1.5 pt-0.5">
                    {profile.canFollow !== false && (
                      <button
                        type="button"
                        disabled={togglingFollow}
                        onClick={() => void handleFollowClick()}
                        className="inline-flex h-[30px] items-center justify-center rounded-lg px-3 text-[12px] font-semibold cursor-pointer disabled:opacity-55"
                        style={
                          following
                            ? {
                                backgroundColor: "var(--subtle-surface)",
                                color: "var(--ink-secondary)",
                              }
                            : {
                                backgroundColor: "var(--publish-btn-bg)",
                                color: "var(--publish-btn-fg)",
                              }
                        }
                      >
                        {following ? "已关注" : "+ 关注"}
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={handlePmClick}
                      title="发私信"
                      aria-label="发私信"
                      className="lindo-interactive inline-flex h-[30px] w-[30px] items-center justify-center rounded-lg cursor-pointer"
                      style={{
                        backgroundColor: "var(--subtle-surface)",
                        color: "var(--ink-primary)",
                      }}
                    >
                      <LinDoIcons.Mail size={14.5} />
                      <span className="sr-only">发私信</span>
                    </button>
                    {onStartChat && profile.canChatUser !== false && (
                      <button
                        type="button"
                        disabled={startingChat}
                        onClick={() => void handleChatClick()}
                        title={startingChat ? "正在打开聊天…" : "发起聊天"}
                        aria-label="发起聊天"
                        className="lindo-interactive inline-flex h-[30px] w-[30px] items-center justify-center rounded-lg cursor-pointer disabled:opacity-55"
                        style={{
                          backgroundColor: "var(--subtle-surface)",
                          color: "var(--ink-primary)",
                        }}
                      >
                        <LinDoIcons.MessageCircle size={14.5} />
                        <span className="sr-only">{startingChat ? "打开中..." : "发起聊天"}</span>
                      </button>
                    )}
                  </div>
                )}
              </div>

              {/* 1.5 被封禁 / 禁言处理状态与隐藏资料提示 */}
              {(profile.isSuspended || profile.isSilenced) && (
                <div
                  data-testid="public-user-restriction-banner"
                  className="mt-3 rounded-xl px-3 py-2.5 text-[12.2px] leading-relaxed"
                  style={{
                    backgroundColor: profile.isSuspended
                      ? "color-mix(in srgb, #EF4444 11%, var(--subtle-surface))"
                      : "color-mix(in srgb, #F59E0B 12%, var(--subtle-surface))",
                    border: profile.isSuspended
                      ? "0.5px solid color-mix(in srgb, #EF4444 38%, var(--hairline))"
                      : "0.5px solid color-mix(in srgb, #F59E0B 40%, var(--hairline))",
                  }}
                >
                  <div
                    className="flex items-center gap-1.5 font-semibold"
                    style={{ color: profile.isSuspended ? "var(--error-fg)" : "#D97706" }}
                  >
                    <LinDoIcons.AlertTriangle size={13.5} className="shrink-0" />
                    <span>
                      {profile.isSuspended
                        ? profile.isPermanentlySuspended
                          ? "该账号已被永久封禁"
                          : `该账号已被封禁${profile.suspendedTill ? `至 ${profile.suspendedTill.slice(0, 10)}` : ""}`
                        : profile.isPermanentlySilenced
                          ? "该账号已被永久禁言"
                          : `该账号已被禁言${profile.silencedTill ? `至 ${profile.silencedTill.slice(0, 10)}` : ""}`}
                    </span>
                  </div>
                  {(profile.suspendReason || profile.silenceReason) && (
                    <div className="mt-1 text-[11.8px]" style={{ color: "var(--ink-secondary)" }}>
                      原因：{profile.isSuspended ? profile.suspendReason || profile.silenceReason : profile.silenceReason || profile.suspendReason}
                    </div>
                  )}
                </div>
              )}
              {profile.profileHidden && (
                <div
                  data-testid="public-user-hidden-banner"
                  className="mt-2.5 flex items-center gap-1.5 rounded-lg px-2.5 py-1.5 text-[11.8px]"
                  style={{
                    backgroundColor: "var(--subtle-surface)",
                    color: "var(--ink-secondary)",
                  }}
                >
                  <LinDoIcons.Lock size={12.5} className="shrink-0" style={{ color: "var(--ink-tertiary)" }} />
                  <span>该用户已隐藏个人公开资料</span>
                </div>
              )}

              {/* 2. 个人简介（安全拦截 <a> 点击） */}
              {profile.bioExcerptHtml && (
                <SafeForumExcerptHtml
                  html={profile.bioExcerptHtml}
                  dataTestId="user-profile-bio-excerpt"
                  className="lindo-cooked lindo-excerpt-html lindo-scroll mt-3 max-h-[128px] overflow-y-auto pr-1 text-[13px] leading-relaxed"
                  style={{ color: "var(--ink-secondary)" }}
                  onLinkClick={(_resolvedHref, anchor) => {
                    const rawHref = anchor.getAttribute("href") || anchor.href;
                    handleSmartUrlClick(rawHref, anchor);
                  }}
                />
              )}

              {/* 3. 扁平化内联元数据行 */}
              {(profile.createdAtText ||
                profile.lastSeenText ||
                profile.primaryGroupName ||
                profile.location ||
                profile.websiteName ||
                profile.solvedCount > 0) && (
                <div
                  className="mt-2.5 flex flex-wrap items-center gap-x-3 gap-y-1 text-[11.8px]"
                  style={{ color: "var(--ink-tertiary)" }}
                >
                  {profile.createdAtText && <span>加入于 {profile.createdAtText}</span>}
                  {profile.lastSeenText && (
                    <span>最近活跃 {formatRelativeTime(profile.lastSeenText)}</span>
                  )}
                  {profile.primaryGroupName && <span>主用户组 {profile.primaryGroupName}</span>}
                  {profile.location && <span>所在地 {profile.location}</span>}
                  {profile.websiteName && (
                    <button
                      type="button"
                      onClick={() => handleSmartUrlClick(profile.websiteUrl || profile.websiteName)}
                      className="inline-flex max-w-[210px] items-center gap-1 truncate hover:underline cursor-pointer"
                      style={{ color: "var(--active-chip-text)" }}
                    >
                      <LinDoIcons.Globe size={11.5} />
                      <span className="truncate">{profile.websiteName}</span>
                    </button>
                  )}
                  {profile.solvedCount > 0 && (
                    <span className="font-medium" style={{ color: "var(--brand-gold)" }}>
                      已解答 {formatCompactCount(profile.solvedCount)}
                    </span>
                  )}
                </div>
              )}

              {/* 4. 轻量无边框徽章横条 */}
              {profile.badges.length > 0 && (
                <div className="no-scrollbar mt-2.5 flex items-center gap-1.5 overflow-x-auto">
                  {profile.badges.slice(0, 8).map((cb) => (
                    <button
                      key={cb.id}
                      type="button"
                      onClick={() => onInspectBadge?.(cb)}
                      className="lindo-interactive inline-flex shrink-0 items-center gap-1 rounded-md px-2 py-0.5 text-[11px] font-medium cursor-pointer"
                      style={{
                        backgroundColor: "var(--subtle-surface)",
                        color: "var(--ink-secondary)",
                      }}
                    >
                      <OfficialBadgeIcon badge={cb} size={12.5} />
                      <span>{cb.name}</span>
                    </button>
                  ))}
                </div>
              )}

              {/* 5. 扁平化内联数据指标条（彻底去掉粗糙的灰色嵌套大黑框） */}
              <div className="mt-3 pt-2.5" style={{ borderTop: "0.5px solid var(--hairline-soft)" }}>
                <div className="flex flex-wrap items-center justify-between gap-y-2">
                  <div className="flex flex-wrap items-baseline gap-x-5 gap-y-1">
                    {[
                      { value: formatCompactCount(profile.likesReceived), label: "获赞" },
                      { value: String(profile.daysVisited), label: "访问天数" },
                      { value: formatProfileReadTime(profile.timeReadSeconds), label: "阅读时长" },
                    ].map((m) => (
                      <div key={m.label} className="inline-flex items-baseline gap-1.5">
                        <span
                          className="text-[14px] font-semibold tabular-nums"
                          style={{ color: "var(--ink-primary)" }}
                        >
                          {m.value}
                        </span>
                        <span className="text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
                          {m.label}
                        </span>
                      </div>
                    ))}
                  </div>

                  <button
                    type="button"
                    onClick={() => setShowMoreStats((v) => !v)}
                    className="lindo-interactive inline-flex items-center gap-0.5 rounded px-1.5 py-0.5 text-[11.5px] font-medium cursor-pointer"
                    style={{ color: "var(--ink-tertiary)" }}
                  >
                    <span>{showMoreStats ? "收起社区数据" : "社区数据"}</span>
                    {showMoreStats ? (
                      <LinDoIcons.ChevronUp size={12.5} />
                    ) : (
                      <LinDoIcons.ChevronDown size={12.5} />
                    )}
                  </button>
                </div>

                {showMoreStats && (
                  <div className="mt-2 flex flex-wrap items-baseline gap-x-5 gap-y-1.5">
                    {[
                      { value: formatCompactCount(profile.topicsEntered), label: "浏览话题" },
                      { value: formatCompactCount(profile.postsReadCount), label: "阅读帖子" },
                      { value: formatCompactCount(profile.likesGiven), label: "送出赞" },
                      { value: formatCompactCount(profile.topicCount), label: "发表主题" },
                      { value: formatCompactCount(profile.postCount), label: "发表回复" },
                    ].map((m) => (
                      <div key={m.label} className="inline-flex items-baseline gap-1.5">
                        <span
                          className="text-[13px] font-semibold tabular-nums"
                          style={{ color: "var(--ink-primary)" }}
                        >
                          {m.value}
                        </span>
                        <span className="text-[11.5px]" style={{ color: "var(--ink-tertiary)" }}>
                          {m.label}
                        </span>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>

            {/* 6. 吸顶 4 分栏：全部动态 | 主题 (N) | 回复 (N) | 徽章 (N) */}
            <div
              role="tablist"
              aria-label="用户主页分栏"
              className="lindo-hairline-b lindo-hairline-t sticky top-0 z-10 flex items-center gap-5 px-5 text-[13px]"
              style={{ backgroundColor: "var(--card-surface)" }}
            >
              {(
                [
                  { key: "all", label: "全部动态" },
                  { key: "topics", label: `主题 (${profile.topicCount})` },
                  { key: "replies", label: `回复 (${profile.postCount})` },
                  { key: "badges", label: `徽章 (${distinctBadgeCount})` },
                ] as const
              ).map((tab) => {
                const selected = activeTab === tab.key;
                return (
                  <button
                    key={tab.key}
                    type="button"
                    role="tab"
                    aria-selected={selected}
                    onClick={() => setActiveTab(tab.key)}
                    className="relative select-none py-2.5 tabular-nums transition-colors cursor-pointer"
                    style={{
                      color: selected ? "var(--ink-primary)" : "var(--ink-secondary)",
                      fontWeight: selected ? 600 : 400,
                    }}
                  >
                    <span className="lindo-tab-label" data-label={tab.label}>
                      <span>{tab.label}</span>
                    </span>
                    {selected && (
                      <span
                        className="absolute right-0 bottom-0 left-0 h-[2px] rounded-full"
                        style={{ backgroundColor: "var(--tab-indicator)" }}
                      />
                    )}
                  </button>
                );
              })}
            </div>

            {/* 7. 分栏内容区 */}
            {activeTab === "badges" ? (
              badgesLoading && allBadges === null ? (
                <div className="space-y-2.5 p-5">
                  {Array.from({ length: 4 }).map((_, i) => (
                    <div key={i} className="lindo-shimmer h-14 w-full rounded-xl" />
                  ))}
                </div>
              ) : badgesError && allBadges === null ? (
                <div className="px-5 py-10 text-center">
                  <p className="text-[12.5px]" style={{ color: "var(--ink-secondary)" }}>
                    {badgesError.message}
                  </p>
                  <div className="mt-2.5 flex items-center justify-center gap-2">
                    {resolveVerifyRecoveryLabel(badgesError) && onTriggerVerify && (
                      <button
                        type="button"
                        onClick={onTriggerVerify}
                        className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                        style={{
                          backgroundColor: "var(--publish-btn-bg)",
                          color: "var(--publish-btn-fg)",
                        }}
                      >
                        {resolveVerifyRecoveryLabel(badgesError)}
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={() => setBadgesRetryNonce((n) => n + 1)}
                      className="rounded-full px-4 py-1 text-[12px] font-semibold cursor-pointer"
                      style={
                        resolveVerifyRecoveryLabel(badgesError) && onTriggerVerify
                          ? {
                              backgroundColor: "var(--subtle-surface)",
                              color: "var(--ink-primary)",
                              border: "0.5px solid var(--hairline)",
                            }
                          : {
                              backgroundColor: "var(--publish-btn-bg)",
                              color: "var(--publish-btn-fg)",
                            }
                      }
                    >
                      重试
                    </button>
                  </div>
                </div>
              ) : (allBadges ?? []).length === 0 ? (
                <div className="px-5 py-10 text-center text-[12.5px]" style={{ color: "var(--ink-tertiary)" }}>
                  暂无已获徽章
                </div>
              ) : (
                <div className="divide-y divide-[var(--hairline)]">
                  {(allBadges ?? []).map((b) => {
                    const tier = badgeTierMeta(b.badgeTypeId);
                    return (
                      <button
                        key={b.id}
                        type="button"
                        onClick={() => onInspectBadge?.(b)}
                        className="lindo-interactive flex w-full items-center gap-3 px-5 py-3 text-left"
                      >
                        <span className="shrink-0">
                          <OfficialBadgeIcon badge={b} size={22} />
                        </span>
                        <div className="min-w-0 flex-1">
                          <div className="flex items-center gap-1.5">
                            <span
                              className="truncate text-[13.5px] font-semibold"
                              style={{ color: "var(--ink-primary)" }}
                            >
                              {b.name}
                            </span>
                            {b.count && b.count > 1 && (
                              <span
                                className="shrink-0 text-[11px] font-bold tabular-nums"
                                style={{ color: tier.color }}
                              >
                                ×{b.count}
                              </span>
                            )}
                          </div>
                          {(b.description || b.longDescription) && (
                            <div
                              className="mt-0.5 line-clamp-2 text-[12px] leading-snug"
                              style={{ color: "var(--ink-secondary)" }}
                            >
                              {b.description || b.longDescription}
                            </div>
                          )}
                        </div>
                        {b.grantedAt && (
                          <span
                            className="shrink-0 text-[11px] tabular-nums"
                            style={{ color: "var(--ink-tertiary)" }}
                          >
                            {b.grantedAt}
                          </span>
                        )}
                      </button>
                    );
                  })}
                  {onOpenSiteBadges && (
                    <div className="px-5 py-3 text-center">
                      <button
                        type="button"
                        onClick={() => {
                          onClose();
                          onOpenSiteBadges();
                        }}
                        className="lindo-interactive rounded-full px-4 py-1 text-[12px] font-medium"
                        style={{ color: "var(--active-chip-text)" }}
                      >
                        查看全站徽章墙
                      </button>
                    </div>
                  )}
                </div>
              )
            ) : tabLoading && activeActivityList.length === 0 ? (
              <div className="space-y-2.5 p-5">
                {Array.from({ length: 4 }).map((_, i) => (
                  <div key={i} className="lindo-shimmer h-14 w-full rounded-xl" />
                ))}
              </div>
            ) : activeActivityList.length === 0 ? (
              <div className="px-5 py-10 text-center text-[12.5px]" style={{ color: "var(--ink-tertiary)" }}>
                暂无公开动态
              </div>
            ) : (
              <div className="divide-y divide-[var(--hairline)]">
                {activeActivityList.map((act, i) => {
                  const cv = act.categoryName
                    ? resolveCategoryVisual(act.categoryName, act.categoryColorHex)
                    : null;
                  return (
                    <button
                      key={`${act.topicId}_${act.postNumber}_${act.actionType}_${i}`}
                      type="button"
                      onClick={() => {
                        onClose();
                        onOpenTopic(act.topicId, act.title, act.postNumber);
                      }}
                      className="lindo-interactive flex w-full flex-col gap-1 px-5 py-3 text-left"
                    >
                      <div
                        className="flex w-full items-center gap-1.5 text-[11.5px]"
                        style={{ color: "var(--ink-tertiary)" }}
                      >
                        {act.categoryName && cv && (
                          <LinDoCategoryBadge
                            name={act.categoryName}
                            fallbackColor={cv.dotColor}
                            iconSize={11}
                            className="text-[11.5px]"
                          />
                        )}
                        {activeTab === "all" && (
                          <span>
                            {act.categoryName ? "· " : ""}
                            {userActionTypeLabel(act.actionType)}
                          </span>
                        )}
                        {act.postNumber > 1 && <span>· #{act.postNumber} 楼</span>}
                        <span className="ml-auto shrink-0 tabular-nums">
                          {act.createdAt ? formatRelativeTime(act.createdAt) : ""}
                        </span>
                      </div>
                      <div
                        className="line-clamp-2 text-[13.6px] font-semibold leading-snug"
                        style={{ color: "var(--ink-primary)" }}
                      >
                        {act.title}
                      </div>
                      {act.excerpt && act.excerpt !== act.title && (() => {
                        const plainExcerpt = String(act.excerpt)
                          .replace(/<[^>]+>/g, " ")
                          .replace(/\s+/g, " ")
                          .trim();
                        if (!plainExcerpt || plainExcerpt === act.title) return null;
                        return (
                          <div
                            className="line-clamp-2 text-[12px] leading-relaxed"
                            style={{ color: "var(--ink-secondary)" }}
                          >
                            {plainExcerpt}
                          </div>
                        );
                      })()}
                    </button>
                  );
                })}

                <AutoLoadMoreSentinel
                  hasMore={activeHasMore}
                  loading={loadingMore}
                  hasError={Boolean(loadMoreError)}
                  itemCount={activeActivityList.length}
                  onLoadMore={handleLoadMoreActions}
                  idleLabel="加载更多"
                  loadingLabel="正在加载…"
                  retryLabel="重试加载更多"
                  errorNode={
                    loadMoreError ? (
                      <div
                        className="mb-1.5 flex items-center justify-center gap-2 text-[11.5px]"
                        style={{ color: "#EF4444" }}
                      >
                        <span>{loadMoreError.message}</span>
                        {resolveVerifyRecoveryLabel(loadMoreError) && onTriggerVerify && (
                          <button
                            type="button"
                            onClick={onTriggerVerify}
                            className="rounded-full px-2.5 py-0.5 text-[11px] font-semibold cursor-pointer"
                            style={{
                              backgroundColor: "var(--publish-btn-bg)",
                              color: "var(--publish-btn-fg)",
                            }}
                          >
                            {resolveVerifyRecoveryLabel(loadMoreError)}
                          </button>
                        )}
                      </div>
                    ) : null
                  }
                />
              </div>
            )}
          </div>
        ) : null}
      </div>

      {pendingExternalLink && (
        <ExternalLinkSafetyModal
          assessment={pendingExternalLink}
          preferInApp={openExternalLinksInAppWindow}
          onCancel={() => setPendingExternalLink(null)}
          onConfirmInApp={
            onOpenInAppUrl
              ? (remember) => {
                  const target = pendingExternalLink;
                  setPendingExternalLink(null);
                  if (remember && target.canRememberHost && target.hostname) {
                    rememberTrustedExternalHost(target.hostname);
                  }
                  onOpenInAppUrl(target.normalizedUrl, { forceInApp: true });
                }
              : undefined
          }
          onConfirm={(remember) => {
            const target = pendingExternalLink;
            setPendingExternalLink(null);
            if (remember && target.canRememberHost && target.hostname) {
              rememberTrustedExternalHost(target.hostname);
            }
            openUrl(target.normalizedUrl);
          }}
        />
      )}
      <LinDoToastPill message={localToast} />
    </div>
  );
};

const LightboxThumbnailItem: React.FC<{
  src: string;
  index: number;
  active: boolean;
  onSelect: (index: number) => void;
}> = React.memo(({ src, index, active, onSelect }) => {
  const thumbSrc = useForumImageSrc(src, "", 0);
  return (
    <button
      type="button"
      data-testid={`lightbox-thumb-${index}`}
      onClick={(e) => {
        e.stopPropagation();
        onSelect(index);
      }}
      title={`第 ${index + 1} 张`}
      aria-label={`切换到第 ${index + 1} 张图片`}
      aria-current={active ? "true" : undefined}
      className="relative h-10 w-10 shrink-0 overflow-hidden rounded-md transition-all cursor-pointer"
      style={{
        border: active
          ? "1.5px solid var(--brand-gold, #F5C451)"
          : "1px solid rgba(255,255,255,0.18)",
        opacity: active ? 1 : 0.62,
        backgroundColor: "rgba(255,255,255,0.06)",
      }}
    >
      {thumbSrc ? (
        <img
          src={thumbSrc}
          alt=""
          draggable={false}
          className="h-full w-full object-cover"
        />
      ) : (
        <span className="flex h-full w-full items-center justify-center text-[10px] tabular-nums text-white/60">
          {index + 1}
        </span>
      )}
    </button>
  );
});

/* ==================== 9. 增强型多图大图灯箱（支持左右切图 / 触控板滑动 / 滚轮缩放 / 拖拽平移 / 复制图片 / 本地保存） ==================== */
export const ImageLightboxModal: React.FC<{
  src: string;
  images?: string[];
  initialIndex?: number;
  onClose: () => void;
}> = ({ src, images, initialIndex = 0, onClose }) => {
  const gallery = useMemo(() => {
    const list = images && images.length > 0 ? images : [src];
    return list;
  }, [images, src]);
  const [idx, setIdx] = useState(() =>
    Math.max(0, Math.min(gallery.length - 1, initialIndex))
  );
  useEffect(() => {
    setIdx(Math.max(0, Math.min(gallery.length - 1, initialIndex)));
  }, [src, gallery, initialIndex]);
  const currentSrc = gallery[idx] || src;
  const { lightweight } = useUiVisualMode();
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [swipeOffsetX, setSwipeOffsetX] = useState(0);
  const [naturalSize, setNaturalSize] = useState<{ w: number; h: number }>({ w: 0, h: 0 });
  const [stageSize, setStageSize] = useState<{ w: number; h: number }>({ w: 0, h: 0 });
  const stageRef = useRef<HTMLDivElement | null>(null);
  const [copiedMode, setCopiedMode] = useState<"none" | "image" | "link" | "saved">("none");
  const dragRef = useRef<{
    active: boolean;
    mode: "pan" | "swipe";
    startX: number;
    startY: number;
    baseX: number;
    baseY: number;
    lastDx: number;
    didSwipe: boolean;
  }>({
    active: false,
    mode: "pan",
    startX: 0,
    startY: 0,
    baseX: 0,
    baseY: 0,
    lastDx: 0,
    didSwipe: false,
  });
  const wheelSwipeRef = useRef<{ accX: number; cooldownUntil: number }>({
    accX: 0,
    cooldownUntil: 0,
  });
  const stepSlide = useCallback(
    (delta: number) => {
      if (gallery.length <= 1) return;
      setIdx((i) => (i + delta + gallery.length) % gallery.length);
    },
    [gallery.length]
  );
  const [failedImage, setFailedImage] = useState("");
  const [attempt, setAttempt] = useState(0);
  const fail = useCallback(() => setFailedImage(currentSrc), [currentSrc]);
  const displaySrc = useForumImageSrc(currentSrc, "", attempt, fail);

  useEffect(() => {
    setFailedImage("");
    setZoom(1);
    setPan({ x: 0, y: 0 });
    setSwipeOffsetX(0);
    setNaturalSize({ w: 0, h: 0 });
  }, [currentSrc]);

  useEffect(() => {
    const el = stageRef.current;
    if (!el) return;
    let rafId = 0;
    const measure = () => {
      const rect = el.getBoundingClientRect();
      const w = Math.round(rect.width);
      const h = Math.round(rect.height);
      if (w > 0 && h > 0) {
        setStageSize((prev) => (prev.w === w && prev.h === h ? prev : { w, h }));
      }
    };
    const update = () => {
      if (rafId !== 0) return;
      rafId = requestAnimationFrame(() => {
        rafId = 0;
        measure();
      });
    };
    measure();
    if (typeof ResizeObserver !== "undefined") {
      const ro = new ResizeObserver(update);
      ro.observe(el);
      return () => {
        if (rafId !== 0) cancelAnimationFrame(rafId);
        ro.disconnect();
      };
    }
    window.addEventListener("resize", update);
    return () => {
      if (rafId !== 0) cancelAnimationFrame(rafId);
      window.removeEventListener("resize", update);
    };
  }, []);

  const fittedBaseSize = useMemo(() => {
    if (naturalSize.w <= 0 || naturalSize.h <= 0 || stageSize.w <= 0 || stageSize.h <= 0) {
      return null;
    }
    const maxW = Math.max(120, stageSize.w - 16);
    const maxH = Math.max(120, stageSize.h - 16);
    const ratio = Math.min(maxW / naturalSize.w, maxH / naturalSize.h, 1);
    return {
      w: Math.max(1, naturalSize.w * ratio),
      h: Math.max(1, naturalSize.h * ratio),
    };
  }, [naturalSize, stageSize]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (isImeComposingEvent(e)) return;
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key === "ArrowLeft" && gallery.length > 1) {
        e.preventDefault();
        setIdx((i) => (i - 1 + gallery.length) % gallery.length);
      } else if (e.key === "ArrowRight" && gallery.length > 1) {
        e.preventDefault();
        setIdx((i) => (i + 1) % gallery.length);
      } else if (matchesShortcutCode(e, ["+", "=", "＋", "＝"], ["Equal", "NumpadAdd"])) {
        e.preventDefault();
        setZoom((z) => Math.min(6, Number((z + 0.25).toFixed(2))));
      } else if (matchesShortcutCode(e, ["-", "－", "—"], ["Minus", "NumpadSubtract"])) {
        e.preventDefault();
        setZoom((z) => {
          const next = Math.max(0.5, Number((z - 0.25).toFixed(2)));
          if (next <= 1) setPan({ x: 0, y: 0 });
          return next;
        });
      } else if (matchesShortcutCode(e, ["0", "０"], ["Digit0", "Numpad0"])) {
        e.preventDefault();
        setZoom(1);
        setPan({ x: 0, y: 0 });
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [gallery.length]);

  const handleCopyImage = async () => {
    try {
      if (!displaySrc || failedImage === currentSrc) return;
      const resp = await fetch(displaySrc);
      const blob = await resp.blob();
      let pngBlob = blob;
      if (blob.type !== "image/png" && typeof createImageBitmap === "function") {
        const bmp = await createImageBitmap(blob);
        const canvas = document.createElement("canvas");
        canvas.width = bmp.width;
        canvas.height = bmp.height;
        const ctx = canvas.getContext("2d");
        ctx?.drawImage(bmp, 0, 0);
        const converted = await new Promise<Blob | null>((resolve) =>
          canvas.toBlob((b) => resolve(b), "image/png")
        );
        if (converted) pngBlob = converted;
      }
      if (typeof ClipboardItem !== "undefined" && navigator.clipboard?.write) {
        await navigator.clipboard.write([new ClipboardItem({ "image/png": pngBlob })]);
        setCopiedMode("image");
        setTimeout(() => setCopiedMode("none"), 1600);
        return;
      }
    } catch {
      // fallback to URL copy below
    }
    await copyTextSafely(currentSrc);
    setCopiedMode("link");
    setTimeout(() => setCopiedMode("none"), 1600);
  };

  const handleSaveImage = async () => {
    try {
      if (!displaySrc || failedImage === currentSrc) return;
      const resp = await fetch(displaySrc);
      const blob = await resp.blob();
      const rawName = currentSrc.split("/").pop()?.split("?")[0] || `lindo-image-${Date.now()}.png`;
      const isTauri = typeof window !== "undefined" && ("__TAURI_INTERNALS__" in window || "__TAURI__" in window);
      if (isTauri) {
        const buf = await blob.arrayBuffer();
        const bytes = new Uint8Array(buf);
        let binary = "";
        const chunk = 0x8000;
        for (let i = 0; i < bytes.length; i += chunk) {
          binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
        }
        const savedPath = await saveBinaryFileInRust(rawName, btoa(binary));
        if (savedPath) {
          setCopiedMode("saved");
          setTimeout(() => setCopiedMode("none"), 1600);
        }
        return;
      }
      const blobUrl = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = blobUrl;
      a.download = rawName;
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(blobUrl), 3000);
      setCopiedMode("saved");
      setTimeout(() => setCopiedMode("none"), 1600);
    } catch {
      // Do not silently auto-open the image in an external browser on failure/cancel.
    }
  };

  const capsuleSurfaceStyle: React.CSSProperties = lightweight
    ? {
        backgroundColor: "rgba(26, 29, 36, 0.90)",
        border: "1px solid rgba(255, 255, 255, 0.28)",
      }
    : {
        background:
          "linear-gradient(180deg, rgba(46, 54, 72, 0.76) 0%, rgba(22, 27, 38, 0.82) 100%)",
        backdropFilter: "blur(24px) saturate(180%)",
        WebkitBackdropFilter: "blur(24px) saturate(180%)",
        border: "0.75px solid rgba(255, 255, 255, 0.28)",
        boxShadow:
          "inset 0 1px 0 rgba(255, 255, 255, 0.20), 0 10px 28px rgba(0, 0, 0, 0.44)",
      };

  // 标记图片灯箱浮层，供增强阅读弹窗判断 Esc 关闭优先级。
  return (
    <div
      data-lindo-lightbox="true"
      className="fixed inset-0 z-50 flex flex-col items-center justify-center bg-black/88 px-3 py-6 sm:p-6 select-none"
      onClick={() => {
        if (dragRef.current.didSwipe) {
          dragRef.current.didSwipe = false;
          return;
        }
        onClose();
      }}
      onWheel={(e) => {
        if (
          zoom <= 1.02 &&
          gallery.length > 1 &&
          Math.abs(e.deltaX) > Math.max(8, Math.abs(e.deltaY) * 1.25)
        ) {
          e.stopPropagation();
          const now = Date.now();
          if (now < wheelSwipeRef.current.cooldownUntil) return;
          wheelSwipeRef.current.accX += e.deltaX;
          if (Math.abs(wheelSwipeRef.current.accX) >= 48) {
            const dir = wheelSwipeRef.current.accX > 0 ? 1 : -1;
            wheelSwipeRef.current.accX = 0;
            wheelSwipeRef.current.cooldownUntil = now + 340;
            stepSlide(dir);
          }
          return;
        }
        if (Math.abs(e.deltaY) < 1) return;
        e.stopPropagation();
        const step = e.deltaY < 0 ? 0.18 : -0.18;
        setZoom((z) => {
          const next = Math.max(0.5, Math.min(6, Number((z + step).toFixed(2))));
          if (next <= 1) setPan({ x: 0, y: 0 });
          return next;
        });
      }}
      onMouseMove={(e) => {
        if (!dragRef.current.active) return;
        const dx = e.clientX - dragRef.current.startX;
        const dy = e.clientY - dragRef.current.startY;
        dragRef.current.lastDx = dx;
        if (dragRef.current.mode === "pan") {
          setPan({
            x: dragRef.current.baseX + dx,
            y: dragRef.current.baseY + dy,
          });
        } else {
          if (Math.abs(dx) > 6) dragRef.current.didSwipe = true;
          setSwipeOffsetX(dx);
        }
      }}
      onMouseUp={() => {
        if (!dragRef.current.active) return;
        const wasSwipe = dragRef.current.mode === "swipe";
        const dx = dragRef.current.lastDx;
        dragRef.current.active = false;
        if (wasSwipe) {
          setSwipeOffsetX(0);
          if (Math.abs(dx) >= 56) {
            stepSlide(dx < 0 ? 1 : -1);
          }
        }
      }}
      onTouchStart={(e) => {
        if (e.touches.length !== 1 || zoom > 1.02 || gallery.length <= 1) return;
        const t = e.touches[0];
        dragRef.current = {
          active: true,
          mode: "swipe",
          startX: t.clientX,
          startY: t.clientY,
          baseX: 0,
          baseY: 0,
          lastDx: 0,
          didSwipe: false,
        };
      }}
      onTouchMove={(e) => {
        if (!dragRef.current.active || dragRef.current.mode !== "swipe" || e.touches.length !== 1) return;
        const dx = e.touches[0].clientX - dragRef.current.startX;
        dragRef.current.lastDx = dx;
        if (Math.abs(dx) > 6) dragRef.current.didSwipe = true;
        setSwipeOffsetX(dx);
      }}
      onTouchEnd={() => {
        if (!dragRef.current.active || dragRef.current.mode !== "swipe") return;
        const dx = dragRef.current.lastDx;
        dragRef.current.active = false;
        setSwipeOffsetX(0);
        if (Math.abs(dx) >= 56) {
          stepSlide(dx < 0 ? 1 : -1);
        }
      }}
    >
      <div
        ref={stageRef}
        className="flex flex-1 items-center justify-center overflow-hidden w-full"
        onClick={onClose}
      >
        {failedImage === currentSrc && <button className="lindo-retry-image" type="button"
          onClick={e => { e.stopPropagation(); discardFailedBlob(currentSrc, displaySrc); reloadDirectImageCache(displaySrc || currentSrc); setFailedImage(""); setAttempt(v => v + 1); }}>重试图片</button>}
        <img
          key={currentSrc + ":" + attempt}
          hidden={failedImage === currentSrc}
          onError={fail}
          src={displaySrc || undefined}
          alt=""
          draggable={false}
          onLoad={(e) => {
            const target = e.currentTarget;
            if (target.naturalWidth > 0 && target.naturalHeight > 0) {
              setNaturalSize({ w: target.naturalWidth, h: target.naturalHeight });
            }
          }}
          onClick={(e) => e.stopPropagation()}
          onDoubleClick={(e) => {
            e.stopPropagation();
            if (zoom > 1.05) {
              setZoom(1);
              setPan({ x: 0, y: 0 });
            } else {
              setZoom(2.5);
            }
          }}
          onMouseDown={(e) => {
            e.stopPropagation();
            if (zoom > 1.02) {
              e.preventDefault();
              dragRef.current = {
                active: true,
                mode: "pan",
                startX: e.clientX,
                startY: e.clientY,
                baseX: pan.x,
                baseY: pan.y,
                lastDx: 0,
                didSwipe: false,
              };
            } else if (gallery.length > 1) {
              e.preventDefault();
              dragRef.current = {
                active: true,
                mode: "swipe",
                startX: e.clientX,
                startY: e.clientY,
                baseX: 0,
                baseY: 0,
                lastDx: 0,
                didSwipe: false,
              };
            }
          }}
          style={
            fittedBaseSize
              ? {
                  width: `${Math.round(fittedBaseSize.w * zoom)}px`,
                  height: `${Math.round(fittedBaseSize.h * zoom)}px`,
                  maxWidth: "none",
                  maxHeight: "none",
                  flexShrink: 0,
                  transform: `translate3d(${Math.round(zoom > 1.02 ? pan.x : swipeOffsetX)}px, ${Math.round(zoom > 1.02 ? pan.y : 0)}px, 0)`,
                  transition: dragRef.current.active
                    ? "none"
                    : "width 120ms ease, height 120ms ease, transform 120ms ease",
                }
              : {
                  transform: `translate3d(${Math.round(zoom > 1.02 ? pan.x : swipeOffsetX)}px, ${Math.round(zoom > 1.02 ? pan.y : 0)}px, 0)`,
                }
          }
          className={
            fittedBaseSize
              ? "rounded-lg object-contain shadow-2xl"
              : "max-h-[84vh] max-w-[90vw] rounded-lg object-contain shadow-2xl"
          }
        />
      </div>

      {gallery.length > 1 && (
        <div
          className="mt-3 flex max-w-[min(86vw,560px)] items-center gap-1.5 overflow-x-auto no-scrollbar rounded-xl px-2 py-1.5"
          style={
            lightweight
              ? {
                  backgroundColor: "rgba(26, 29, 36, 0.90)",
                  border: "1px solid rgba(255, 255, 255, 0.24)",
                }
              : {
                  backgroundColor: "rgba(22, 26, 36, 0.68)",
                  backdropFilter: "blur(18px) saturate(160%)",
                  WebkitBackdropFilter: "blur(18px) saturate(160%)",
                  border: "0.5px solid rgba(255,255,255,0.16)",
                }
          }
          onClick={(e) => e.stopPropagation()}
        >
          {gallery.map((imgUrl, thumbIdx) => (
            <LightboxThumbnailItem
              key={`${imgUrl}:${thumbIdx}`}
              src={imgUrl}
              index={thumbIdx}
              active={thumbIdx === idx}
              onSelect={setIdx}
            />
          ))}
        </div>
      )}

      {/* 底部单行并排液态玻璃双岛：左 [ ‹  N / M  › ] · 右 [ 缩放 + 复制/保存/外开/关闭 ] */}
      <div
        data-testid="lightbox-bottom-dock"
        className="mt-2.5 flex max-w-full flex-wrap items-center justify-center gap-3"
        onClick={(e) => e.stopPropagation()}
      >
        {gallery.length > 1 && (
          <div
            data-testid="lightbox-pager-capsule"
            className="flex h-10 w-max max-w-full items-center whitespace-nowrap rounded-full px-1.5 text-white"
            style={capsuleSurfaceStyle}
          >
            <button
              type="button"
              data-testid="lightbox-prev"
              title="上一张 (←)"
              aria-label="上一张"
              onClick={(e) => {
                e.stopPropagation();
                stepSlide(-1);
              }}
              className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-white/95 transition-colors hover:bg-white/14 active:bg-white/20 cursor-pointer"
            >
              <LinDoIcons.ChevronLeft size={17} />
            </button>
            <span
              data-testid="lightbox-counter"
              className="min-w-[52px] whitespace-nowrap px-2 text-center text-[13px] font-semibold tabular-nums tracking-tight text-white"
            >
              {idx + 1} / {gallery.length}
            </span>
            <button
              type="button"
              data-testid="lightbox-next"
              title="下一张 (→)"
              aria-label="下一张"
              onClick={(e) => {
                e.stopPropagation();
                stepSlide(1);
              }}
              className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-white/95 transition-colors hover:bg-white/14 active:bg-white/20 cursor-pointer"
            >
              <LinDoIcons.ChevronRight size={17} />
            </button>
          </div>
        )}

        <div
          data-testid="lightbox-action-capsule"
          className="flex h-10 w-max max-w-full items-center justify-center gap-1 whitespace-nowrap rounded-full px-3"
          style={{
            ...capsuleSurfaceStyle,
            color: "#F3F4F6",
          }}
        >
          <button
            type="button"
            onClick={() =>
              setZoom((z) => {
                const next = Math.max(0.5, Number((z - 0.25).toFixed(2)));
                if (next <= 1) setPan({ x: 0, y: 0 });
                return next;
              })
            }
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
            title="缩小 (-)"
            aria-label="缩小"
          >
            <LinDoIcons.ZoomOut size={16} />
          </button>
          <button
            type="button"
            onClick={() => {
              setZoom(1);
              setPan({ x: 0, y: 0 });
            }}
            className="flex h-8 shrink-0 items-center px-1.5 text-[12px] font-medium tabular-nums cursor-pointer rounded-full hover:bg-white/12"
            title="重置缩放 (0)"
            aria-label="重置缩放"
          >
            {Math.round(zoom * 100)}%
          </button>
          <button
            type="button"
            onClick={() => setZoom((z) => Math.min(6, Number((z + 0.25).toFixed(2))))}
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
            title="放大 (+)"
            aria-label="放大"
          >
            <LinDoIcons.ZoomIn size={16} />
          </button>
          <span className="mx-0.5 h-3.5 w-[0.5px] shrink-0 bg-white/20" />
          <button
            type="button"
            disabled={!displaySrc || failedImage === currentSrc}
            onClick={() => void handleCopyImage()}
            title={copiedMode === "image" ? "已复制图片" : "复制图片"}
            aria-label="复制图片"
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
            style={copiedMode === "image" ? { color: "var(--brand-gold)" } : undefined}
          >
            {copiedMode === "image" ? <LinDoIcons.Check size={15} /> : <LinDoIcons.Copy size={15} />}
          </button>
          <button
            type="button"
            onClick={() => {
              void copyTextSafely(currentSrc);
              setCopiedMode("link");
              setTimeout(() => setCopiedMode("none"), 1500);
            }}
            title={copiedMode === "link" ? "已复制图片链接" : "复制图片链接"}
            aria-label="复制图片链接"
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
            style={copiedMode === "link" ? { color: "var(--brand-gold)" } : undefined}
          >
            {copiedMode === "link" ? <LinDoIcons.Check size={15} /> : <LinDoIcons.Link size={15} />}
          </button>
          <button
            type="button"
            disabled={!displaySrc || failedImage === currentSrc}
            onClick={() => void handleSaveImage()}
            title={copiedMode === "saved" ? "已保存图片" : "保存图片"}
            aria-label="保存图片"
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
            style={copiedMode === "saved" ? { color: "var(--brand-gold)" } : undefined}
          >
            {copiedMode === "saved" ? <LinDoIcons.Check size={15} /> : <LinDoIcons.Download size={15} />}
          </button>
          <button
            type="button"
            onClick={() => openUrl(currentSrc)}
            title="浏览器打开原图"
            aria-label="浏览器打开原图"
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
          >
            <LinDoIcons.ExternalLink size={15} />
          </button>
          <button
            type="button"
            onClick={onClose}
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full hover:bg-white/12 cursor-pointer"
            title="关闭 (Esc)"
            aria-label="关闭"
          >
            <LinDoIcons.Close size={16} />
          </button>
        </div>
      </div>
    </div>
  );
};

/* ==================== 10. 客户端平滑检查与一键下载升级弹窗 ==================== */
export { sanitizeDesktopUpdateNotes } from "./screenSharedPrimitives";

