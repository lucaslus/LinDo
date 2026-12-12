import fs from "node:fs";
import path from "node:path";
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import { clearMocks, mockIPC, mockWindows } from "@tauri-apps/api/mocks";

import {
  buildMarkdownExportFileName,
  buildTopicMarkdownDocument,
  cookedHtmlToMarkdownFallback,
} from "../lib/topicMarkdownExport";
import {
  needsSameOriginMediaBridge,
  setDesktopEchActiveForMedia,
} from "../lib/forumMedia";
import { isCompactForumPanelUrl } from "../lib/cooked";
import type { TopicDetailModel, TopicSummary } from "../lib/types";
import { normalizeUserPreferences } from "../App";
import { KeyboardShortcutsModal, buildDesktopShortcutSections } from "../components/KeyboardShortcutsModal";
import { OfficialTimelineRail } from "../components/OfficialTimelineRail";
import { TopicMarkdownExportModal } from "../components/TopicMarkdownExportModal";
import { SideRail } from "../components/SideRail";
import { DiscoverView, ProfileSettingsView } from "../components/SecondaryScreens";
import { HomeFeedPane } from "../components/HomeFeedPane";

(globalThis as any).IS_REACT_ACT_ENVIRONMENT = true;

let activeRoot: Root | null = null;
let activeContainer: HTMLDivElement | null = null;

function mountElement(node: React.ReactElement): HTMLDivElement {
  activeContainer = document.createElement("div");
  document.body.appendChild(activeContainer);
  activeRoot = createRoot(activeContainer);
  act(() => {
    activeRoot!.render(node);
  });
  return activeContainer;
}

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
  setDesktopEchActiveForMedia(false);
  clearMocks();
});

const SAMPLE_TOPIC: TopicSummary = {
  id: 3338770,
  title: "LinDo 用户反馈与功能建议汇总",
  slug: "lindo-feedback",
  postsCount: 2,
  highestPostNumber: 2,
  replyCount: 1,
  views: 512,
  likeCount: 42,
  categoryId: 4,
  categoryName: "开发调优",
  categoryColorHex: "3AB54A",
  tags: ["lindo", "feedback"],
  pinned: false,
  closed: false,
  archived: false,
  bookmarked: false,
  unseen: false,
  unreadPosts: 0,
  createdAt: "2026-04-01T00:00:00Z",
  lastPostedAt: "2026-04-01T02:00:00Z",
  originalPoster: {
    userId: 1,
    username: "lucas",
    name: "Lucas",
    avatarTemplate: "/user_avatar/linux.do/lucas/{size}/1.png",
  },
};

const SAMPLE_DETAIL: TopicDetailModel = {
  id: 3338770,
  title: "LinDo 用户反馈与功能建议汇总",
  categoryId: 4,
  categoryName: "开发调优",
  categoryColorHex: "3AB54A",
  tags: ["lindo", "feedback"],
  views: 512,
  likeCount: 42,
  postsCount: 2,
  highestPostNumber: 2,
  bookmarked: false,
  closed: false,
  archived: false,
  notificationLevel: 1,
  opUsername: "lucas",
  hasSummary: false,
  posts: [
    {
      id: 9001,
      topicId: 3338770,
      postNumber: 1,
      userId: 1,
      username: "lucas",
      displayName: "Lucas",
      avatarTemplate: "/user_avatar/linux.do/lucas/{size}/1.png",
      trustLevel: 3,
      isModerator: false,
      isAdmin: false,
      cookedHtml:
        '<h2>功能清单</h2><p>支持 <strong>Markdown</strong> 导出与 <a href="https://linux.do/apps">微应用</a></p><pre><code class="lang-ts">const x = 1;</code></pre>',
      createdAt: "2026-04-01 08:00",
      likeCount: 20,
      replyCount: 1,
      liked: false,
      reactions: [],
      boosts: [],
      polls: [],
      bookmarked: false,
      isSmallAction: false,
      canEdit: false,
      canDelete: false,
      canLike: true,
      acceptedAnswer: false,
      canAcceptAnswer: false,
    },
    {
      id: 9002,
      topicId: 3338770,
      postNumber: 2,
      userId: 2,
      username: "alice",
      displayName: "Alice",
      avatarTemplate: "/user_avatar/linux.do/alice/{size}/1.png",
      trustLevel: 2,
      isModerator: false,
      isAdmin: false,
      cookedHtml: "<p>感谢作者，这个功能太实用了！</p>",
      createdAt: "2026-04-01 09:00",
      replyToPostNumber: 1,
      replyToUsername: "lucas",
      likeCount: 5,
      replyCount: 0,
      liked: false,
      reactions: [],
      boosts: [],
      polls: [],
      bookmarked: false,
      isSmallAction: false,
      canEdit: false,
      canDelete: false,
      canLike: true,
      acceptedAnswer: false,
      canAcceptAnswer: false,
    },
  ],
  streamIds: [9001, 9002],
};

describe("Plan A Batch 1: Network ECH media bridge & Windows reading floor CSS/prefs", () => {
  it("routes ldstatic.com CDN assets through media bridge only while Desktop ECH is active", () => {
    const cdnUrl = "https://cdn.ldstatic.com/optimized/4X/a/b/c.webp";
    setDesktopEchActiveForMedia(false);
    expect(needsSameOriginMediaBridge(cdnUrl)).toBe(false);

    setDesktopEchActiveForMedia(true);
    expect(needsSameOriginMediaBridge(cdnUrl)).toBe(true);

    setDesktopEchActiveForMedia(false);
    expect(needsSameOriginMediaBridge(cdnUrl)).toBe(false);
  });

  it("normalizes all new Plan A preferences with safe defaults", () => {
    const prefs = normalizeUserPreferences({});
    expect(prefs.rememberReadingFloor).toBe(true);
    expect(prefs.expandInlineReplies).toBe(true);
    expect(prefs.topicLayout).toBe("lindo");
    expect(prefs.directGuestBrowse).toBe(true);
    expect(prefs.customDohUrl).toBe("");

    const custom = normalizeUserPreferences({
      rememberReadingFloor: false,
      expandInlineReplies: false,
      topicLayout: "official",
      directGuestBrowse: false,
      customDohUrl: "https://dns.alidns.com/dns-query",
    });
    expect(custom.rememberReadingFloor).toBe(false);
    expect(custom.expandInlineReplies).toBe(false);
    expect(custom.topicLayout).toBe("official");
    expect(custom.directGuestBrowse).toBe(false);
    expect(custom.customDohUrl).toBe("https://dns.alidns.com/dns-query");
  });

  it("never sets permanent content-visibility: auto on idle Windows reader floors (#312)", () => {
    const cssPath = path.resolve(__dirname, "../styles/app.css");
    const css = fs.readFileSync(cssPath, "utf-8");
    expect(css).not.toMatch(
      /html\[data-platform="windows"\]\s+\.lindo-offscreen-floor\s*\{[^}]*content-visibility\s*:\s*auto/
    );
  });
});

describe("Plan A Batch 2: Markdown export (#279), official reading mode (#314), created sort (#151)", () => {
  it("converts cooked HTML cleanly to Markdown fallback including fenced code, headings, and links", () => {
    const md = cookedHtmlToMarkdownFallback(
      '<h2>标题</h2><p>包含 <strong>加粗</strong> 与 <a href="https://linux.do/apps">微应用</a></p><pre><code class="lang-ts">const ok = true;</code></pre>'
    );
    expect(md).toContain("## 标题");
    expect(md).toContain("**加粗**");
    expect(md).toContain("[微应用](https://linux.do/apps)");
    expect(md).toContain("```ts\nconst ok = true;\n```");
  });

  it("builds YAML frontmatter Markdown documents for OP, loaded floors, and full_raw scopes", () => {
    const fileName = buildMarkdownExportFileName(3338770, 'Test: "A/B" <Topic>?');
    expect(fileName).toMatch(/-3338770\.md$/);
    expect(fileName).not.toMatch(/[<>:"/\\|?*]/);

    const opDoc = buildTopicMarkdownDocument({
      summary: SAMPLE_TOPIC,
      detail: SAMPLE_DETAIL,
      scope: "op",
    });
    expect(opDoc.markdown).toContain("https://linux.do/t/topic/3338770");
    expect(opDoc.markdown).toContain("## #1");
    expect(opDoc.markdown).not.toContain("## #2");

    const loadedDoc = buildTopicMarkdownDocument({
      summary: SAMPLE_TOPIC,
      detail: SAMPLE_DETAIL,
      scope: "loaded",
    });
    expect(loadedDoc.markdown).toContain("## #1");
    expect(loadedDoc.markdown).toContain("## #2");
    expect(loadedDoc.markdown).toContain("回复 #1");

    const rawDoc = buildTopicMarkdownDocument({
      summary: SAMPLE_TOPIC,
      detail: SAMPLE_DETAIL,
      scope: "full_raw",
      fullRawText: "lucas | 2026-04-01 | #1\n\n原始全文内容",
    });
    expect(rawDoc.markdown).toContain("原始全文内容");
  });

  it("renders TopicMarkdownExportModal and triggers export_topic_markdown IPC", async () => {
    mockWindows("main");
    let exportedArgs: any = null;
    mockIPC((cmd, args: any) => {
      if (cmd === "export_topic_markdown") {
        exportedArgs = args;
        return "C:/Downloads/lindo-3338770.md";
      }
      if (cmd === "site_request") {
        return { status: 200, body: JSON.stringify({ raw: "主楼 Raw 原文" }) };
      }
      return {};
    });

    const onSuccess = vi.fn();
    mountElement(
      React.createElement(TopicMarkdownExportModal, {
        open: true,
        summary: SAMPLE_TOPIC,
        detail: SAMPLE_DETAIL,
        onClose: vi.fn(),
        onExportSuccess: onSuccess,
      })
    );

    const dialog = document.body.querySelector('[data-testid="topic-markdown-export-modal"]');
    expect(dialog).toBeTruthy();

    const saveBtn = dialog!.querySelector('[data-testid="md-export-save-btn"]') as HTMLButtonElement | null;
    expect(saveBtn).toBeTruthy();

    await act(async () => {
      saveBtn!.click();
    });
    expect(exportedArgs).toBeTruthy();
    expect(exportedArgs.fileName).toMatch(/-3338770\.md$/);
    expect(exportedArgs.content).toContain("主楼 Raw 原文");
    expect(onSuccess).toHaveBeenCalledTimes(1);
  });

  it("renders OfficialTimelineRail and jumps to requested floors", () => {
    const onJump = vi.fn();
    const el = mountElement(
      React.createElement(OfficialTimelineRail, {
        currentFloor: 3,
        lastFloor: 20,
        createdAtLabel: "4月1日",
        lastPostedLabel: "刚刚",
        onJumpToFloor: onJump,
      })
    );

    expect(el.textContent).toContain("3 / 20");
    const topBtn = el.querySelector('button[title="回到主楼 (#1)"]') as HTMLButtonElement;
    act(() => {
      topBtn.click();
    });
    expect(onJump).toHaveBeenCalledWith(1);
  });

  it("renders 首发 (created) sort tab alongside existing tabs in HomeFeedPane (#151)", () => {
    const onSelectSort = vi.fn();
    const el = mountElement(
      React.createElement(HomeFeedPane, {
        topics: [SAMPLE_TOPIC],
        categories: [],
        selectedTopicId: null,
        selectedCategoryId: null,
        selectedTag: null,
        currentSort: "latest",
        topPeriod: "daily",
        isLoading: false,
        isLoadingMore: false,
        hasMore: false,
        errorMessage: null,
        loadMoreError: null,
        pendingNewCount: 0,
        isCompact: true,
        isAuthorized: false,
        currentUser: null,
        readFloors: {},
        unreadNotificationCount: 0,
        onSelectTopic: vi.fn(),
        onSelectCategory: vi.fn(),
        onSelectTag: vi.fn(),
        onSelectSort,
        onSelectTopPeriod: vi.fn(),
        onRefresh: vi.fn(),
        onApplyPendingNew: vi.fn(),
        onLoadMore: vi.fn(),
        onToggleCompact: vi.fn(),
        onOpenSearch: vi.fn(),
        onOpenNotifications: vi.fn(),
        onOpenAuth: vi.fn(),
        onTriggerVerify: vi.fn(),
      })
    );

    const scroller = el.querySelector<HTMLElement>(".lindo-scroll");
    if (scroller) scroller.scrollTo = vi.fn();
    const createdBtn = Array.from(el.querySelectorAll("button")).find(
      (b) => b.textContent?.trim() === "首发"
    );
    expect(createdBtn).toBeTruthy();
    act(() => {
      createdBtn!.click();
    });
    expect(onSelectSort).toHaveBeenCalledWith("created");
  });
});

describe("Plan A Batch 3: PC shortcuts (#308), Profile split workspace (#308), Micro-Apps (#12)", () => {
  it("builds platform-aware shortcut sections and renders KeyboardShortcutsModal", () => {
    const macSections = buildDesktopShortcutSections(true);
    const winSections = buildDesktopShortcutSections(false);
    expect(macSections[0].items[0].keys).toEqual(["⌘", "W"]);
    expect(winSections[0].items[0].keys).toEqual(["Ctrl", "W"]);

    const onClose = vi.fn();
    mountElement(
      React.createElement(KeyboardShortcutsModal, {
        isMacos: false,
        onClose,
      })
    );
    const modal = document.body.querySelector('[data-testid="keyboard-shortcuts-modal"]');
    expect(modal).toBeTruthy();
    expect(modal!.textContent).toContain("关闭当前正在阅读的帖子标签页");
    expect(modal!.textContent).toContain("Ctrl");
    expect(modal!.textContent).toContain("Tab");
  });

  it("opens Micro-Apps popover in SideRail and recognizes linux.do/apps & mapp.linux.do as compact panels", () => {
    expect(isCompactForumPanelUrl("https://linux.do/apps")).toBe(true);
    expect(isCompactForumPanelUrl("https://mapp.linux.do/")).toBe(true);
    expect(isCompactForumPanelUrl("https://app.linux.do/demo")).toBe(true);

    const onOpenMicroApp = vi.fn();
    const el = mountElement(
      React.createElement(SideRail, {
        currentTab: "HOME",
        isDark: false,
        unreadCount: 0,
        isMacos: false,
        onSelectTab: vi.fn(),
        onPublishClick: vi.fn(),
        onToggleTheme: vi.fn(),
        onOpenMicroApp,
      })
    );

    const btn = el.querySelector('[data-testid="siderail-microapps-btn"]') as HTMLButtonElement;
    expect(btn).toBeTruthy();
    act(() => {
      btn.click();
    });

    const popover = document.body.querySelector('[data-testid="siderail-microapps-popover"]');
    expect(popover).toBeTruthy();
    const appsBtn = Array.from(popover!.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("微应用广场")
    );
    expect(appsBtn).toBeTruthy();
    act(() => {
      appsBtn!.click();
    });
    expect(onOpenMicroApp).toHaveBeenCalledWith(
      "https://linux.do/apps",
      true,
      expect.any(String),
      expect.any(String)
    );
  });

  it("includes 社区微应用 portal card in DiscoverView", () => {
    mockWindows("main");
    mockIPC(() => ({ status: 200, body: JSON.stringify({ topic_list: { topics: [] } }) }));
    const onOpenPortalUrl = vi.fn();
    const el = mountElement(
      React.createElement(DiscoverView, {
        categories: [],
        isAuthorized: true,
        onSelectTopic: vi.fn(),
        onSelectCategoryInHome: vi.fn(),
        onSelectTagInHome: vi.fn(),
        onOpenGlobalSearch: vi.fn(),
        onOpenPortalUrl,
      })
    );
    const card = Array.from(el.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("社区微应用")
    );
    expect(card).toBeTruthy();
    act(() => {
      card!.click();
    });
    expect(onOpenPortalUrl).toHaveBeenCalledWith(
      "https://linux.do/apps",
      true,
      expect.any(String),
      expect.any(String)
    );
  });

  it("switches wide ProfileSettingsView personal entries into Home-like inline split workspace and opens KeyboardShortcutsModal", async () => {
    mockWindows("main");
    mockIPC((cmd) => {
      if (cmd === "site_request") {
        return {
          status: 200,
          body: JSON.stringify({
            user_bookmark_list: {
              bookmarks: [
                {
                  id: 101,
                  topic_id: 3338770,
                  title: "宽屏收藏内联测试帖",
                  linked_post_number: 5,
                  created_at: "2026-04-01T00:00:00Z",
                },
              ],
            },
          }),
        };
      }
      return {};
    });

    const onWorkspaceActiveChange = vi.fn();
    const onOpenTopicInWorkspace = vi.fn();
    const onOpenTopicById = vi.fn();
    const el = mountElement(
      React.createElement(ProfileSettingsView, {
        isAuthorized: true,
        isDark: false,
        currentUser: {
          userId: 1,
          username: "lucas",
          displayName: "Lucas",
          avatarTemplate: "",
          trustLevel: 3,
        },
        savedAccounts: [],
        preferences: normalizeUserPreferences({}),
        readFloors: {},
        lastViewedFloors: {},
        drafts: {},
        knownTopics: [],
        platform: "windows",
        isWideLayout: true,
        activeWorkspaceTopicId: 3338770,
        onWorkspaceActiveChange,
        onOpenTopicInWorkspace,
        onUpdatePreferences: vi.fn(),
        onToggleDark: vi.fn(),
        onRequestLogin: vi.fn(),
        onOpenAuthSheet: vi.fn(),
        onOpenQrLoginSheet: vi.fn(),
        onRequestGuestLogin: vi.fn(),
        onOpenInAppUrl: vi.fn(),
        onRequestLogout: vi.fn(),
        onOpenTopicById,
        onResumeComposerDraft: vi.fn(),
        onInspectUser: vi.fn(),
        onInspectBadge: vi.fn(),
        onHistoryCleared: vi.fn(),
        onDraftsChanged: vi.fn(),
        onProfileUpdated: vi.fn(),
      })
    );

    // 1. Shortcuts guide row opens KeyboardShortcutsModal
    const shortcutsRow = Array.from(el.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("快捷键说明")
    );
    expect(shortcutsRow).toBeTruthy();
    act(() => {
      shortcutsRow!.click();
    });
    expect(document.body.querySelector('[data-testid="keyboard-shortcuts-modal"]')).toBeTruthy();
    const closeShortcutsBtn = document.body.querySelector(
      'button[aria-label="关闭快捷键说明"]'
    ) as HTMLButtonElement;
    act(() => {
      closeShortcutsBtn.click();
    });

    // 2. Clicking 收藏 on wide desktop enters inline split workspace instead of blocking modal
    const bookmarksBtn = Array.from(el.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("收藏")
    );
    await act(async () => {
      bookmarksBtn!.click();
    });
    expect(onWorkspaceActiveChange).toHaveBeenLastCalledWith(true);
    const workspace = el.querySelector('[data-testid="profile-personal-workspace"]');
    expect(workspace).toBeTruthy();
    expect(workspace!.textContent).toContain("宽屏收藏内联测试帖");

    // 3. Clicking a bookmark topic opens it in-workspace WITHOUT closing the personal list
    const itemBtn = Array.from(workspace!.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("宽屏收藏内联测试帖")
    );
    act(() => {
      itemBtn!.click();
    });
    expect(onOpenTopicInWorkspace).toHaveBeenCalledWith(3338770, "宽屏收藏内联测试帖", 5);
    expect(onOpenTopicById).not.toHaveBeenCalled();
    expect(el.querySelector('[data-testid="profile-personal-workspace"]')).toBeTruthy();
  });
});
