import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type {
  GrantedBadge,
  NotificationItem,
  UserPreferences,
  UserProfile,
} from "../lib/types";

const invokeMock = vi.fn();
const openUrlMock = vi.fn();

vi.mock("@tauri-apps/api/core", () => ({
  invoke: (...args: any[]) => invokeMock(...args),
}));

vi.mock("@tauri-apps/api/webview", () => ({
  getCurrentWebview: () => ({
    onDragDropEvent: vi.fn().mockResolvedValue(() => {}),
  }),
}));

vi.mock("@tauri-apps/api/window", () => ({
  getCurrentWindow: () => ({
    startDragging: vi.fn(),
    toggleMaximize: vi.fn(),
  }),
}));

vi.mock("@tauri-apps/plugin-opener", () => ({
  openUrl: (...args: any[]) => openUrlMock(...args),
}));

import { clearLocalCachesInRust } from "../lib/bootstrap";
import { fetchChatHistory } from "../lib/chat/api";
import { channelRows } from "../lib/communityTools";
import { publishForumBadges, subscribeForumBadges } from "../lib/notifications/forumBadges";
import { fetchUserBadges } from "../lib/topics/api";
import { ProfileSettingsView } from "../screens/ProfileScreen";
import { ProfileBadgesTwoRow, pickTwoRowBadges } from "../screens/profile/ProfileBadgesTwoRow";
import { PublicUserCardModal } from "../screens/UserAndMediaModals";
import { SiteBadgesModal } from "../screens/UpdateNotice";
import { classifyNotificationCategory, notificationFallbackVerb, resolveNotificationCornerIcon } from "../screens/sharedUi";
import { LinDoIcons } from "../components/LinDoIcons";

(globalThis as any).IS_REACT_ACT_ENVIRONMENT = true;

let activeRoot: Root | null = null;
let activeContainer: HTMLDivElement | null = null;

function unmountActive(): void {
  if (activeRoot) {
    act(() => {
      activeRoot!.unmount();
    });
    activeRoot = null;
  }
  if (activeContainer) {
    activeContainer.remove();
    activeContainer = null;
  }
}

function mountElement(node: React.ReactElement): HTMLDivElement {
  unmountActive();
  activeContainer = document.createElement("div");
  document.body.appendChild(activeContainer);
  activeRoot = createRoot(activeContainer);
  act(() => {
    activeRoot!.render(node);
  });
  return activeContainer;
}

async function flushPromises(ticks = 6): Promise<void> {
  for (let i = 0; i < ticks; i += 1) {
    await act(async () => {
      await Promise.resolve();
    });
  }
}

function findButtonByText(container: HTMLElement, text: string): HTMLButtonElement | undefined {
  return Array.from(container.querySelectorAll("button")).find((btn) =>
    (btn.textContent || "").includes(text)
  );
}

function jsonResponse(body: any, status = 200) {
  return {
    status,
    body: JSON.stringify(body),
    isChallenge: false,
    isUnauthenticated: false,
  };
}

const DEFAULT_PREFS: UserPreferences = {
  appearance: "dark",
  themeOption: "gold",
  fontScale: 1.0,
  splitFraction: 0.42,
  compactFeed: false,
  defaultSearchExpanded: false,
  enableAnimations: true,
  echRoutingMode: "smart_auto",
};

const CURRENT_USER: UserProfile = {
  userId: 101,
  username: "lucas",
  displayName: "Lucas",
  avatarTemplate: "/user_avatar/linux.do/lucas/{size}/1.png",
  trustLevel: 3,
  userTitle: "社区贡献者",
};

beforeEach(() => {
  invokeMock.mockReset();
  openUrlMock.mockReset();
  localStorage.clear();
});

afterEach(() => {
  if (activeRoot) {
    act(() => {
      activeRoot!.unmount();
    });
    activeRoot = null;
  }
  if (activeContainer) {
    activeContainer.remove();
    activeContainer = null;
  }
});

describe("P1-1: Notification Type 38 & DiscourseNotificationKind classifier alignment", () => {
  it("classifies type 38 (FOLLOWING_REPLIED) & type 3 (QUOTED) as REPLY, never Boost/Reaction", () => {
    expect(classifyNotificationCategory({ notificationType: 38 })).toBe("REPLY");
    expect(classifyNotificationCategory({ notificationType: 802 })).toBe("REPLY");
    expect(classifyNotificationCategory({ notificationType: 3 })).toBe("REPLY");
    expect(classifyNotificationCategory({ notificationType: 11 })).toBe("REPLY");
    expect(
      classifyNotificationCategory({ notificationType: 5, isConsolidatedReplies: true })
    ).toBe("REPLY");

    expect(notificationFallbackVerb(38)).toBe("发表了新回复");
    expect(notificationFallbackVerb(802)).toBe("发表了新回复");
    expect(notificationFallbackVerb(40)).toBe("给你的帖子发了短评");
    expect(notificationFallbackVerb(43)).toBe("给你的帖子发了短评");
    expect(notificationFallbackVerb(803)).toBe("给你的帖子发了短评");

    const n38: NotificationItem = {
      id: 1,
      notificationType: 38,
      read: false,
      createdAt: "2026-11-26T00:00:00Z",
      actorUsername: "alice",
      title: "某话题",
      excerpt: "",
    };
    const icon38 = resolveNotificationCornerIcon(n38) as React.ReactElement;
    expect(icon38.type).toBe(LinDoIcons.Reply);
    expect(icon38.type).not.toBe(LinDoIcons.BoostRocket);

    const n43: NotificationItem = { ...n38, id: 2, notificationType: 43 };
    const icon43 = resolveNotificationCornerIcon(n43) as React.ReactElement;
    expect(icon43.type).toBe(LinDoIcons.BoostRocket);
  });

  it("aligns SYSTEM, REACTION, MENTION buckets and extended verbs 1:1 with Android", () => {
    for (const t of [17, 37, 801, 24, 27, 34, 12, 36, 800]) {
      expect(classifyNotificationCategory({ notificationType: t })).toBe("SYSTEM");
    }
    for (const t of [5, 19, 25, 39, 40, 43, 803, 900]) {
      expect(classifyNotificationCategory({ notificationType: t })).toBe("REACTION");
    }
    for (const t of [1, 15, 29, 32, 33]) {
      expect(classifyNotificationCategory({ notificationType: t })).toBe("MENTION");
    }

    expect(notificationFallbackVerb(11)).toBe("关联了你的帖子");
    expect(notificationFallbackVerb(17)).toBe("发布了新话题");
    expect(notificationFallbackVerb(37)).toBe("发布了新话题");
    expect(notificationFallbackVerb(801)).toBe("发布了新话题");
    expect(notificationFallbackVerb(24)).toBe("书签提醒");
    expect(notificationFallbackVerb(27)).toBe("活动提醒");
    expect(notificationFallbackVerb(34)).toBe("分配了任务给你");
    expect(notificationFallbackVerb(39)).toBe("赞同了你的帖子");
    expect(notificationFallbackVerb(900)).toBe("赞同了你的帖子");
  });
});

describe("SiteBadgesModal typed GrantedBadge rendering and inspection", () => {
  it("renders Rust-typed site badges with grant counts and passes camelCase GrantedBadge to onInspectBadge", async () => {
    const typedBadges = [
      {
        id: 77,
        name: "金徽章测试",
        description: "累计获得 50 次精选赞同",
        longDescription: "完整长说明：社区杰出贡献",
        badgeTypeId: 1,
        icon: "fa-certificate",
        imageUrl: "/uploads/badge_gold.png",
        grantCount: 1520,
        allowTitle: true,
        slug: "gold-tester",
        isEarned: false,
      },
    ];

    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "discourse_call" && args?.op === "fetch_all_site_badges") {
        return { badges: typedBadges, rawBadges: [] };
      }
      return jsonResponse({});
    });

    const onInspectBadge = vi.fn();
    const el = mountElement(
      React.createElement(SiteBadgesModal, {
        onInspectBadge,
        onClose: vi.fn(),
      })
    );
    await flushPromises();

    expect(el.textContent).toContain("金徽章测试");
    expect(el.textContent).toContain("1.5k 人已获得");

    const badgeBtn = findButtonByText(el, "金徽章测试");
    expect(badgeBtn).toBeTruthy();
    act(() => {
      badgeBtn!.click();
    });

    expect(onInspectBadge).toHaveBeenCalledTimes(1);
    const passed: GrantedBadge = onInspectBadge.mock.calls[0][0];
    expect(passed.badgeTypeId).toBe(1);
    expect(passed.grantCount).toBe(1520);
    expect(passed.imageUrl).toBe("/uploads/badge_gold.png");
    expect(passed.longDescription).toBe("完整长说明：社区杰出贡献");
    expect(passed.allowTitle).toBe(true);
    expect(passed.isEarned).toBe(false);
  });
});

describe("P0-2: Real clear_local_caches command & ProfileSettingsView UI wiring", () => {
  it("invokes Rust clear_local_caches and displays freed size notice after confirmation", async () => {
    invokeMock.mockImplementation(async (cmd: string) => {
      if (cmd === "clear_local_caches") {
        return { freedBytes: 2 * 1024 * 1024, clearedEntries: 14 };
      }
      return jsonResponse({});
    });

    const direct = await clearLocalCachesInRust();
    expect(direct).toEqual({ freedBytes: 2 * 1024 * 1024, clearedEntries: 14 });
    expect(invokeMock).toHaveBeenCalledWith("clear_local_caches");

    invokeMock.mockClear();
    const el = mountElement(
      React.createElement(ProfileSettingsView, {
        isAuthorized: true,
        isDark: true,
        currentUser: CURRENT_USER,
        savedAccounts: [],
        preferences: DEFAULT_PREFS,
        readFloors: {},
        drafts: {},
        knownTopics: [],
        onUpdatePreferences: vi.fn(),
        onToggleDark: vi.fn(),
        onRequestLogin: vi.fn(),
        onOpenAuthSheet: vi.fn(),
        onOpenQrLoginSheet: vi.fn(),
        onRequestGuestLogin: vi.fn(),
        onOpenInAppUrl: vi.fn(),
        onRequestLogout: vi.fn(),
        onOpenTopicById: vi.fn(),
        onResumeComposerDraft: vi.fn(),
        onInspectUser: vi.fn(),
        onHistoryCleared: vi.fn(),
        onDraftsChanged: vi.fn(),
        onProfileUpdated: vi.fn(),
      })
    );

    act(() => {
      el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-network"]')!.click();
    });
    const rowBtn = findButtonByText(el, "清理本地缓存");
    expect(rowBtn).toBeTruthy();
    act(() => {
      rowBtn!.click();
    });
    const clearDialog = document.querySelector<HTMLDialogElement>('dialog[aria-label="清理缓存？"]')!;
    expect(clearDialog.textContent).toContain("清理缓存？");

    const confirmBtn = Array.from(clearDialog.querySelectorAll("button")).find(
      (btn) => (btn.textContent || "").trim() === "清理"
    );
    expect(confirmBtn).toBeTruthy();
    await act(async () => {
      confirmBtn!.click();
      await Promise.resolve();
    });
    await flushPromises();

    expect(invokeMock).toHaveBeenCalledWith("clear_local_caches");
    expect(el.textContent).toContain("已清理 2.0 MB");
  });
});

describe("P0-1: PublicUserCardModal full tabbed profile, safety guards, follow rollback & retry", () => {
  function mockFullAliceEndpoints(options?: {
    followingList?: Array<{ username: string }>;
    failToggleFollow?: boolean;
    topicPageCount?: number;
  }) {
    const topicPageCount = options?.topicPageCount ?? 20;
    const topicPage0 = Array.from({ length: topicPageCount }, (_, idx) => ({
      id: 50000 + idx,
      topicId: 5000 + idx,
      postNumber: 1,
      title: `主题标题 #${idx + 1}`,
      excerpt: `主题摘要 ${idx + 1}`,
      actionType: 4,
      createdAt: "2026-11-25T10:00:00Z",
      categoryId: 4,
    }));
    const topicPage1 = [
      {
        id: 60010,
        topicId: 6001,
        postNumber: 1,
        title: "第二页加载的主题",
        excerpt: "分页摘要",
        actionType: 4,
        createdAt: "2026-11-20T10:00:00Z",
        categoryId: 4,
      },
    ];

    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "discourse_call") {
        const p = args?.params ?? {};
        if (args?.op === "fetch_public_user_profile" && p.username === "alice") {
          return {
            id: 42,
            username: "alice",
            displayName: "Alice Lin",
            avatarTemplate: "/user_avatar/linux.do/alice/{size}/1.png",
            trustLevel: 3,
            moderator: true,
            title: "核心维护者",
            bioExcerptHtml:
              '欢迎访问 <a href="https://example.org/blog">我的博客</a> 和 <a href="https://linux.do/t/topic/8888/3">精华帖</a>',
            primaryGroupName: "devs",
            createdAt: "2024-03-15T08:00:00Z",
            lastSeenAt: "2026-11-25T12:00:00Z",
            location: "上海",
            websiteUrl: "https://alice.dev",
            websiteName: "alice.dev",
            likesReceived: 1280,
            likesGiven: 340,
            daysVisited: 265,
            timeReadSeconds: 72000,
            topicsEntered: 980,
            postsReadCount: 15400,
            topicCount: 12,
            postCount: 45,
            solvedCount: 18,
            badgeCount: 2,
            canFollow: true,
            status: { emoji: "☕", description: "写代码中" },
            badges: [
              {
                id: 10,
                name: "精选徽章",
                description: "简介",
                badgeTypeId: 2,
                grantCount: 88,
              },
            ],
          };
        }
        if (args?.op === "fetch_user_actions") {
          if (String(p.filter || "") === "4" && Number(p.offset || 0) === 20) {
            return { items: topicPage1, rawActions: [] };
          }
          if (String(p.filter || "") === "4") {
            return { items: topicPage0, rawActions: [] };
          }
          return {
            items: [
              {
                id: 70015,
                topicId: 7001,
                postNumber: 5,
                title: "最新一条回复动态",
                excerpt: "动态正文摘录",
                actionType: 5,
                createdAt: "2026-11-26T01:00:00Z",
                categoryId: 4,
              },
            ],
            rawActions: [],
          };
        }
        if (args?.op === "fetch_user_badges") {
          return {
            badges: [
              {
                id: 10,
                name: "精选徽章",
                description: "优质回复获得",
                badgeTypeId: 2,
                grantCount: 88,
                count: 3,
                grantedAt: "2025-08-01",
                isEarned: true,
              },
              {
                id: 20,
                name: "常驻老友",
                description: "连续活跃",
                badgeTypeId: 1,
                grantCount: 15,
                count: 1,
                grantedAt: "2025-09-12",
                isEarned: true,
              },
            ],
            rawBadges: [],
            rawUserBadges: [],
          };
        }
        if (args?.op === "fetch_user_follow_list") {
          return {
            users: (options?.followingList ?? []).map((u) => ({
              username: u.username,
              displayName: u.username,
              avatarTemplate: "",
              isFollowing: true,
            })),
          };
        }
        if (args?.op === "toggle_follow_user") {
          if (options?.failToggleFollow) {
            throw JSON.stringify({
              code: "rate_limited",
              messageZh: "操作过于频繁，请稍后再试",
              status: 429,
              retryable: true,
              isChallenge: false,
              isUnauthenticated: false,
            });
          }
          return { ok: true, following: Boolean(p.follow) };
        }
      }
      return jsonResponse({});
    });
  }

  it("renders full 540px profile with status emoji+text, 6 metadata items, 3+5 stats, bio link guards, pagination & lazy badges", async () => {
    mockFullAliceEndpoints();
    const onOpenTopic = vi.fn();
    const onOpenSiteBadges = vi.fn();
    const onInspectBadge = vi.fn();
    const onClose = vi.fn();

    const el = mountElement(
      React.createElement(PublicUserCardModal, {
        username: "alice",
        isAuthorized: true,
        currentUsername: "lucas",
        onStartPm: vi.fn(),
        onOpenTopic,
        onInspectBadge,
        onOpenSiteBadges,
        onClose,
      })
    );
    await flushPromises();

    // 540px modal shell + identity header + moderator shield + inline status emoji & description
    expect(el.innerHTML).toContain("w-[540px]");
    expect(el.textContent).toContain("Alice Lin");
    expect(el.textContent).toContain("@alice · Lv.3 活跃用户");
    expect(el.querySelector('[aria-label="版主"]')).toBeTruthy();
    expect(el.textContent).toContain("☕");
    expect(el.textContent).toContain("写代码中");

    // 6 metadata items
    expect(el.textContent).toContain("加入于 2024-03-15");
    expect(el.textContent).toContain("最近活跃");
    expect(el.textContent).toContain("主用户组 devs");
    expect(el.textContent).toContain("所在地 上海");
    expect(el.textContent).toContain("alice.dev");
    expect(el.textContent).toContain("已解答 18");

    // 3+5 community stats toggle
    expect(el.textContent).toContain("获赞");
    expect(el.textContent).toContain("访问天数");
    expect(el.textContent).toContain("阅读时长");
    expect(el.textContent).not.toContain("浏览话题");
    const expandStatsBtn = findButtonByText(el, "社区数据");
    expect(expandStatsBtn).toBeTruthy();
    act(() => {
      expandStatsBtn!.click();
    });
    expect(el.textContent).toContain("浏览话题");
    expect(el.textContent).toContain("阅读帖子");
    expect(el.textContent).toContain("送出赞");
    expect(el.textContent).toContain("发表主题");
    expect(el.textContent).toContain("发表回复");

    // Bio external link -> opens 5-tier ExternalLinkSafetyModal
    const blogAnchor = Array.from(el.querySelectorAll("a")).find((a) =>
      (a.textContent || "").includes("我的博客")
    );
    expect(blogAnchor).toBeTruthy();
    act(() => {
      blogAnchor!.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
    });
    expect(el.textContent).toContain("即将离开 LINUX DO");
    expect(el.textContent).toContain("example.org");
    const cancelExtBtn = findButtonByText(el, "取消");
    act(() => {
      cancelExtBtn!.click();
    });

    // Website metadata button -> opens ExternalLinkSafetyModal for alice.dev
    const siteBtn = findButtonByText(el, "alice.dev");
    act(() => {
      siteBtn!.click();
    });
    expect(el.textContent).toContain("alice.dev");
    expect(el.textContent).toContain("即将离开 LINUX DO");
    act(() => {
      findButtonByText(el, "取消")!.click();
    });

    // Bio internal forum topic link -> routes directly to onOpenTopic
    const internalAnchor = Array.from(el.querySelectorAll("a")).find((a) =>
      (a.textContent || "").includes("精华帖")
    );
    act(() => {
      internalAnchor!.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
    });
    expect(onOpenTopic).toHaveBeenCalledWith(8888, "社区话题", 3);

    // 4 sticky tabs + topic tab offset pagination
    const topicsTab = findButtonByText(el, "主题 (12)");
    expect(topicsTab).toBeTruthy();
    await act(async () => {
      topicsTab!.click();
      await Promise.resolve();
    });
    await flushPromises();
    expect(el.textContent).toContain("主题标题 #1");

    const loadMoreBtn = findButtonByText(el, "加载更多");
    expect(loadMoreBtn).toBeTruthy();
    await act(async () => {
      loadMoreBtn!.click();
      await Promise.resolve();
    });
    await flushPromises();
    expect(el.textContent).toContain("第二页加载的主题");

    // Badges tab lazily calls /user-badges/alice.json, shows ×3 + grant date + site badges CTA
    const badgesTab = findButtonByText(el, "徽章 (");
    expect(badgesTab).toBeTruthy();
    await act(async () => {
      badgesTab!.click();
      await Promise.resolve();
    });
    await flushPromises();
    expect(el.textContent).toContain("常驻老友");
    expect(el.textContent).toContain("×3");
    expect(el.textContent).toContain("2025-08-01");

    const siteWallBtn = findButtonByText(el, "查看全站徽章墙");
    expect(siteWallBtn).toBeTruthy();
    act(() => {
      siteWallBtn!.click();
    });
    expect(onOpenSiteBadges).toHaveBeenCalledTimes(1);
  });

  it("gates guest Follow/PM to onRequestGuestLogin, cross-checks following list, rolls back on follow error, and offers Retry on load failure", async () => {
    mockFullAliceEndpoints();
    const onRequestGuestLogin = vi.fn();
    const onStartPm = vi.fn();

    // 1) Guest gating
    const guestEl = mountElement(
      React.createElement(PublicUserCardModal, {
        username: "alice",
        isAuthorized: false,
        onStartPm,
        onOpenTopic: vi.fn(),
        onRequestGuestLogin,
        onClose: vi.fn(),
      })
    );
    await flushPromises();

    act(() => {
      findButtonByText(guestEl, "+ 关注")!.click();
      findButtonByText(guestEl, "发私信")!.click();
    });
    expect(onRequestGuestLogin).toHaveBeenCalledTimes(2);
    expect(onRequestGuestLogin).toHaveBeenLastCalledWith("登录后发送私信", expect.any(String), {kind:"pm",recipient:"alice"});
    expect(onStartPm).not.toHaveBeenCalled();
    unmountActive();

    // 2) Authorized follow authoritative state + rollback on error
    mockFullAliceEndpoints({ followingList: [{ username: "alice" }], failToggleFollow: true });
    const authEl = mountElement(
      React.createElement(PublicUserCardModal, {
        username: "alice",
        isAuthorized: true,
        currentUsername: "lucas",
        onStartPm: vi.fn(),
        onOpenTopic: vi.fn(),
        onClose: vi.fn(),
      })
    );
    await flushPromises();
    expect(findButtonByText(authEl, "已关注")).toBeTruthy();

    await act(async () => {
      findButtonByText(authEl, "已关注")!.click();
      await Promise.resolve();
    });
    await flushPromises();

    expect(findButtonByText(authEl, "已关注")).toBeTruthy();
    expect(authEl.querySelector('[role="alert"]')?.textContent).toContain("操作过于频繁");
    unmountActive();

    // 3) Load failure -> error + Retry button recovers cleanly
    let shouldFail = true;
    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd !== "discourse_call") return {};
      if (args?.op === "fetch_public_user_profile" && args.params?.username === "broken") {
        if (shouldFail) {
          throw JSON.stringify({
            code: "transient",
            messageZh: "暂时无法访问",
            status: 500,
            retryable: true,
            isChallenge: false,
            isUnauthenticated: false,
            rawError: "暂时无法访问",
          });
        }
        return {
          id: 9,
          username: "broken",
          displayName: "Recovered User",
          trustLevel: 2,
          avatarTemplate: "",
          badges: [],
        };
      }
      if (args?.op === "fetch_user_actions") {
        return { items: [], rawActions: [] };
      }
      return {};
    });

    const errEl = mountElement(
      React.createElement(PublicUserCardModal, {
        username: "broken",
        isAuthorized: false,
        onStartPm: vi.fn(),
        onOpenTopic: vi.fn(),
        onClose: vi.fn(),
      })
    );
    await flushPromises();
    expect(errEl.textContent).toContain("重试");
    expect(errEl.textContent).not.toContain("Recovered User");

    shouldFail = false;
    await act(async () => {
      findButtonByText(errEl, "重试")!.click();
      await Promise.resolve();
    });
    await flushPromises();
    expect(errEl.textContent).toContain("Recovered User");
  });
});

describe("我的页面", () => {
  it("shows one level and title, keeps account management, and groups diagnostics, updates and about", () => {
    const onCheckUpdate = vi.fn();
    const el = mountElement(
      React.createElement(ProfileSettingsView, {
        isAuthorized: true,
        isDark: true,
        currentUser: { ...CURRENT_USER, userTitle: "活跃用户" },
        savedAccounts: [],
        preferences: DEFAULT_PREFS,
        readFloors: {},
        drafts: {},
        knownTopics: [],
        onUpdatePreferences: vi.fn(),
        onToggleDark: vi.fn(),
        onRequestLogin: vi.fn(),
        onOpenAuthSheet: vi.fn(),
        onOpenQrLoginSheet: vi.fn(),
        onRequestGuestLogin: vi.fn(),
        onOpenInAppUrl: vi.fn(),
        onRequestLogout: vi.fn(),
        onOpenTopicById: vi.fn(),
        onResumeComposerDraft: vi.fn(),
        onInspectUser: vi.fn(),
        onHistoryCleared: vi.fn(),
        onDraftsChanged: vi.fn(),
        onProfileUpdated: vi.fn(),
        onCheckUpdate,
      })
    );

    expect(el.textContent?.match(/活跃用户/g)).toHaveLength(1);
    expect(el.querySelector('[title="Lv.3 活跃用户"]')?.textContent).toBe("Lv.3");
    expect(findButtonByText(el, "账号与偏好")).toBeUndefined();
    expect(findButtonByText(el, "网络加速")).toBeUndefined();
    // LD-193: All 5 canonical top-level groups render as navigation entries pushing dedicated secondary views
    for (const key of ["appearance", "reading", "navigation", "account", "network"]) {
      const entry = el.querySelector<HTMLButtonElement>(`[data-testid="settings-group-toggle-${key}"]`);
      expect(entry).toBeTruthy();
    }
    const shortcuts = el.querySelector('[role="group"][aria-label="快捷入口"]');
    expect(Array.from(shortcuts!.querySelectorAll("button"), b => b.textContent))
      .toEqual(["我的帖子", "收藏", "历史", "草稿", "活动"]);

    // Navigate into 账号与社区 secondary page -> hides top-level group entries, shows 账号管理
    act(() => {
      el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-account"]')!.click();
    });
    expect(el.querySelector('[data-settings-subpage="account"]')).toBeTruthy();
    expect(el.querySelector('[data-testid="settings-group-toggle-network"]')).toBeNull();
    expect(findButtonByText(el, "账号管理")).toBeDefined();

    // Return to Profile root via back button, then navigate into 网络与系统 secondary page
    act(() => {
      el.querySelector<HTMLButtonElement>('[data-testid="settings-subpage-back"]')!.click();
    });
    act(() => {
      el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-network"]')!.click();
    });
    expect(el.querySelector('[data-settings-subpage="network"]')).toBeTruthy();
    const rows = ["问题与建议反馈", "导出诊断日志", "检查更新", "Beta 版本", "关于 Lindo"]
      .map(label => findButtonByText(el, label)!);
    const buttons = Array.from(el.querySelectorAll("button"));
    const start = buttons.indexOf(rows[0]);
    expect(buttons.slice(start, start + rows.length)).toEqual(rows);
    act(() => rows[2].click());
    expect(onCheckUpdate).toHaveBeenCalledOnce();
  });

  it("deduplicates user badges by id, validates typed chat DTOs at runtime, guards unsafe cursors, and isolates badge listeners", async () => {
    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd === "discourse_call" && args?.op === "fetch_user_badges") {
        return {
          badges: [
            { id: 42, name: "常客", slug: "regular", badgeTypeId: 2, grantedAt: "2026-01-01" },
            { id: 42, name: "常客", slug: "regular", badgeTypeId: 2, grantedAt: "2026-01-02" },
            { id: 99, name: "热心", slug: "helpful", badgeTypeId: 3, grantedAt: "2026-01-03" },
          ],
        };
      }
      if (cmd === "discourse_call" && args?.op === "fetch_chat_history") {
        return {
          messages: [
            { id: 0, author: "invalid_zero", text: "drop", date: "" },
            { id: "not-a-num", author: "invalid_str", text: "drop", date: "" },
            {
              id: 101,
              author: "peer",
              text: "hello",
              date: "2026-01-01T00:00:00Z",
              attachments: [
                { id: 0, name: "bad", url: "" },
                { id: 7, name: "ok.png", url: "https://linux.do/uploads/ok.png", isImage: true },
              ],
            },
          ],
        };
      }
      if (cmd === "set_unread_badge") return null;
      throw new Error(`Unexpected invoke: ${cmd} ${JSON.stringify(args)}`);
    });

    const badges = await fetchUserBadges("lucas");
    expect(badges.map((b) => b.id)).toEqual([42, 99]);

    const history = await fetchChatHistory("lucas", 8);
    expect(history).toHaveLength(1);
    expect(history[0].id).toBe(101);
    expect(history[0].attachments).toHaveLength(1);
    expect(history[0].attachments?.[0].id).toBe(7);

    const channels = channelRows({
      directMessageChannels: [
        { id: 5, title: "DM", cursor: Number.MAX_SAFE_INTEGER + 10, members: [] },
        { id: 6, title: "DM2", cursor: 12, members: [] },
      ],
      channelTracking: {},
    });
    expect(channels.find((c) => c.id === 5)?.cursor).toBeUndefined();
    expect(channels.find((c) => c.id === 6)?.cursor).toBe(12);

    let siblingNotified = 0;
    const unsubBad = subscribeForumBadges(() => {
      throw new Error("boom");
    });
    const unsubGood = subscribeForumBadges(() => {
      siblingNotified += 1;
    });
    try {
      expect(() => publishForumBadges("test-isolation", false)).not.toThrow();
      expect(siblingNotified).toBe(1);
    } finally {
      unsubBad();
      unsubGood();
    }
  });

  it("ProfileBadgesTwoRow keeps 0-badge fallback, truncates to 2 rows, and fires inspect/open-all callbacks", () => {
    const inspected: GrantedBadge[] = [];
    let openedAll = 0;

    // 1. 0 badges -> single [徽章 >] fallback pill
    let container = mountElement(
      React.createElement(ProfileBadgesTwoRow, {
        badges: [],
        onInspectBadge: (badge: GrantedBadge) => inspected.push(badge),
        onOpenAll: () => {
          openedAll += 1;
        },
      }),
    );
    const emptyAllBtn = container.querySelector(
      '[data-testid="profile-badges-all-btn"]',
    ) as HTMLButtonElement | null;
    expect(emptyAllBtn).not.toBeNull();
    expect(emptyAllBtn?.textContent).toContain("徽章");
    act(() => {
      emptyAllBtn?.click();
    });
    expect(openedAll).toBe(1);
    unmountActive();

    // 2. Pure 2-row budget check across narrow width & large font scale
    const manyBadges: GrantedBadge[] = Array.from({ length: 12 }, (_, idx) => ({
      id: idx + 1,
      name: idx % 2 === 0 ? `社区荣誉徽章编号${idx + 1}` : `Badge ${idx + 1}`,
      description: "",
      icon: "award",
      imageUrl: "",
      badgeTypeId: (idx % 3) + 1,
      badgeGroupingId: 1,
      count: idx === 0 ? 3 : 1,
      grantedAt: "2026-01-01T00:00:00Z",
    }));
    const narrowPicked = pickTwoRowBadges(manyBadges, 240, manyBadges.length, 1.28);
    expect(narrowPicked.length).toBeGreaterThanOrEqual(1);
    expect(narrowPicked.length).toBeLessThan(manyBadges.length);

    // 3. Render with badges -> click badge invokes onInspectBadge, click total pill invokes onOpenAll
    container = mountElement(
      React.createElement(ProfileBadgesTwoRow, {
        badges: manyBadges,
        onInspectBadge: (badge: GrantedBadge) => inspected.push(badge),
        onOpenAll: () => {
          openedAll += 1;
        },
      }),
    );
    const totalBtn = container.querySelector(
      '[data-testid="profile-badges-all-btn"]',
    ) as HTMLButtonElement | null;
    expect(totalBtn).not.toBeNull();
    expect(totalBtn?.textContent).toContain("全部 12 枚");
    expect(totalBtn?.className).toContain("whitespace-nowrap");

    const badgeBtns = Array.from(container.querySelectorAll("button")).filter(
      (btn) => btn !== totalBtn,
    );
    expect(badgeBtns.length).toBeGreaterThanOrEqual(1);
    expect(badgeBtns.length).toBeLessThanOrEqual(manyBadges.length);

    act(() => {
      badgeBtns[0].click();
      totalBtn?.click();
    });
    expect(inspected.map((b) => b.id)).toEqual([1]);
    expect(openedAll).toBe(2);
  });
});
