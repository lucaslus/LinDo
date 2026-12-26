import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { clearMocks, mockIPC, mockWindows } from "@tauri-apps/api/mocks";
import { expect, it, vi } from "vitest";
import { App, normalizeDefaultFeedSort, resolveInitialFeedSort } from "../App";
import { OpenTopicBar } from "../components/OpenTopicBar";
import { clearTopicDetailCache } from "../lib/cache/topicDetailCache";
import { fetchTopicFeed } from "../lib/topics/api";
import { discoverSectionOrder, navigationOrder } from "../lib/customization";
import type { TopicSummary, UserPreferences } from "../lib/types";

it("repairs older orders without hiding or duplicating navigation actions", () => {
  expect(navigationOrder(["MESSAGES", "obsolete", "MESSAGES"])).toEqual([
    "MESSAGES", "HOME", "DISCOVER", "PUBLISH", "SEARCH", "PROFILE",
  ]);
});

it("defaults and repairs discover section order without dropping or duplicating sections", () => {
  expect(discoverSectionOrder()).toEqual(["hot-topics", "categories", "tags", "ecosystem"]);
  expect(discoverSectionOrder(["ecosystem", "obsolete", "ecosystem", "tags"])).toEqual([
    "ecosystem",
    "tags",
    "hot-topics",
    "categories",
  ]);
});

it("applies customization immediately, drops background tabs on disable, and reloads preferences", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class {
    observe() {} unobserve() {} disconnect() {}
  });
  let saved: UserPreferences | undefined;
  let topicReads = 0;
  const topics = [
    { id: 711, title: "话题甲", slug: "topic-711", postsCount: 1, highestPostNumber: 1, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
    { id: 712, title: "话题乙", slug: "topic-712", postsCount: 1, highestPostNumber: 1, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
  ];
  mockWindows("main");
  mockIPC((command, args: any) => {
    if (command === "bootstrap_state") return { platform: "macos", isAuthorized: true, state: {
      currentUser: { username: "reader", userId: 7 }, preferences: saved,
    } };
    if (command === "save_preferences") { saved = args.preferences; return; }
    if (command === "discourse_call") {
      const op = String(args?.op || "");
      if (op === "fetch_topic_feed") return { topics, hasMore: false };
      if (op === "fetch_topic_detail") {
        const topic = topics.find(t => t.id === Number(args?.params?.topicId));
        if (topic) {
          topicReads++;
          return {
            id: topic.id,
            title: topic.title,
            postsCount: 1,
            highestPostNumber: 1,
            stream: [topic.id],
            posts: [{ id: topic.id, topicId: topic.id, postNumber: 1, username: "reader", cooked: "<p>正文</p>" }],
          };
        }
        return {};
      }
      if (op === "fetch_site_categories") return { source: "site", canCreateTag: null, categories: [], rawRoot: {} };
      if (op === "fetch_notifications_page") return { items: [], nextPageUrl: null, avatarWarmups: [] };
      if (op === "fetch_chat_channels") return { rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } } };
      return {};
    }
    if (command === "site_request") return { status: 200, body: "{}" };
    return {};
  }, { shouldMockEvents: true });
  const el = document.body.appendChild(document.createElement("div"));
  let root = createRoot(el);
  const button = (label: string) =>
    el.querySelector<HTMLButtonElement>(`button[role="switch"][aria-label="${label}"]`) ??
    Array.from(el.querySelectorAll("button")).find(b => b.textContent === label)!;
  const click = async (target: HTMLElement) => { expect(target).toBeTruthy(); await act(async () => target.click()); };
  const read = async (id: number) => click(el.querySelector<HTMLElement>(`[data-topic-id="${id}"]`)!);
  const settings = async () => { await click(button("我的")); };
  const bar = () => el.querySelector('nav[aria-label="打开的帖子"]');
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(el.textContent).not.toContain("真诚 · 友善 · 团结 · 专业");
    await read(711);
    expect(bar()).toBeNull();
    const openGroup = async (key: "appearance" | "reading" | "navigation" | "account" | "network") => {
      if (el.querySelector(`[data-settings-subpage="${key}"]`)) {
        return;
      }
      const backBtn = el.querySelector<HTMLButtonElement>('[data-testid="settings-subpage-back"]');
      if (backBtn) {
        await click(backBtn);
      }
      const btn = el.querySelector<HTMLButtonElement>(`[data-testid="settings-group-toggle-${key}"]`);
      expect(btn).toBeTruthy();
      await click(btn!);
      expect(el.querySelector(`[data-settings-subpage="${key}"]`)).toBeTruthy();
      // Dedicated secondary page must hide top-level group entries so Level-1 & Level-2 never mix
      expect(el.querySelector('[data-testid="settings-group-toggle-appearance"]')).toBeNull();
    };
    const selectMultiTabOption = async (label: "关闭" | "新标签打开" | "当前页切换") => {
      await openGroup("navigation");
      const rowBtn = Array.from(el.querySelectorAll<HTMLButtonElement>("button")).find(
        (b) => b.textContent?.includes("多标签页阅读")
      )!;
      expect(rowBtn).toBeTruthy();
      if (rowBtn.getAttribute("aria-expanded") !== "true") {
        await click(rowBtn);
      }
      const radio = Array.from(el.querySelectorAll<HTMLButtonElement>('button[role="radio"]')).find(
        (b) => b.textContent?.trim() === label
      )!;
      expect(radio).toBeTruthy();
      await click(radio);
    };
    await settings();
    const settingsText = el.textContent ?? "";
    expect(settingsText.indexOf("外观与主题")).toBeGreaterThan(-1);
    expect(settingsText.indexOf("外观与主题")).toBeLessThan(settingsText.indexOf("阅读与排版"));
    expect(settingsText.indexOf("阅读与排版")).toBeLessThan(settingsText.indexOf("导航与交互"));
    expect(settingsText.indexOf("导航与交互")).toBeLessThan(settingsText.indexOf("账号与社区"));
    expect(settingsText.indexOf("账号与社区")).toBeLessThan(settingsText.indexOf("网络与系统"));
    for (const key of ["appearance", "reading", "navigation", "account", "network"] as const) {
      expect(el.querySelector(`[data-testid="settings-group-toggle-${key}"]`)).toBeTruthy();
    }
    await openGroup("appearance");
    // Clicking info icon on a non-obvious toggle expands explanation without toggling switch
    const motionInfoBtn = Array.from(el.querySelectorAll<HTMLButtonElement>("button[data-setting-info-btn]"))
      .find(b => b.getAttribute("aria-label")?.includes("动态头像与高耗能特效"))!;
    expect(motionInfoBtn).toBeTruthy();
    await click(motionInfoBtn);
    expect(el.querySelector("[data-setting-info-panel]")?.textContent).toContain("基础界面过渡与加载动画默认保持开启");
    expect(button("动态头像与高耗能特效").getAttribute("aria-checked")).toBe("false");
    expect(
      Array.from(el.querySelectorAll<HTMLButtonElement>("button[data-setting-info-btn]"))
        .find(b => b.getAttribute("aria-label")?.includes("首页顶部标语"))
    ).toBeUndefined();
    expect(button("首页顶部标语").getAttribute("aria-checked")).toBe("false");
    await click(button("首页顶部标语"));
    await selectMultiTabOption("新标签打开");
    expect(el.querySelector("[data-nav-item]")).toBeNull();
    const editOrder = el.querySelector<HTMLButtonElement>('button[aria-label="主导航栏排序"]')!;
    expect(editOrder.getAttribute("aria-expanded")).toBe("false");
    expect(editOrder.textContent).toContain("首页 · 发现 · 发布");
    await click(editOrder);
    const publish = el.querySelector('[data-nav-item="PUBLISH"] button')!;
    const discover = el.querySelector('[data-nav-item="DISCOVER"]')!;
    const list = publish.closest("ul")!;
    list.setPointerCapture = vi.fn();
    const row = publish.closest("li")!;
    vi.spyOn(row, "getBoundingClientRect").mockReturnValue({ height: 40 } as DOMRect);
    const pointer = async (type: string, target: Element, y: number) => {
      const event = new MouseEvent(type, { bubbles: true, button: 0, clientY: y });
      Object.defineProperty(event, "pointerId", { value: 1 });
      await act(async () => { target.dispatchEvent(event); });
    };
    await pointer("pointerdown", publish, 100);
    await pointer("pointermove", list, 66);
    expect(row.dataset.dragging).toBe("true");
    expect((discover as HTMLElement).style.transform).toBe("translateY(200%)");
    expect(saved?.navOrder).toBeUndefined();
    await pointer("pointercancel", list, 66);
    expect(row.dataset.dragging).toBe("false");
    expect((discover as HTMLElement).style.transform).toBe("translateY(100%)");
    await pointer("pointerdown", publish, 100);
    await pointer("pointermove", list, 66);
    await pointer("pointerup", list, 66);
    expect(saved?.navOrder).toEqual(["HOME", "PUBLISH", "DISCOVER", "MESSAGES", "SEARCH", "PROFILE"]);
    await click(editOrder);
    expect(editOrder.textContent).toContain("首页 · 发布 · 发现");
    await click(button("首页"));
    expect(el.textContent).toContain("真诚 · 友善 · 团结 · 专业");
    expect(bar()?.textContent).toContain("话题甲");
    await read(712);
    await act(async () => { await new Promise(resolve => setTimeout(resolve, 200)); });
    clearTopicDetailCache();
    const beforeSwitch = topicReads;
    const openA = bar()!.querySelector<HTMLButtonElement>('[title="话题甲"]')!;
    await click(openA);
    expect(bar()?.querySelector('[aria-current="page"]')?.textContent).toBe("话题甲");
    expect(el.querySelector('.lindo-reader-scroll [data-floor="1"]')).toBeTruthy();
    await act(async () => { await new Promise(resolve => setTimeout(resolve, 200)); });
    expect(topicReads).toBe(beforeSwitch);
    await settings();
    await selectMultiTabOption("关闭");
    await click(button("首页"));
    expect(bar()).toBeNull();
    expect(el.querySelector('[data-selected="true"]')?.getAttribute("data-topic-id")).toBe("711");
    await settings();
    await selectMultiTabOption("新标签打开");
    await click(button("首页"));
    expect(bar()?.textContent).toBe("话题甲");
    const closeTopic = (name: string) => click(bar()!.querySelector<HTMLButtonElement>(`[aria-label="关闭帖子：${name}"]`)!);
    await read(712);
    await closeTopic("话题甲");
    expect(bar()?.querySelector('[aria-current="page"]')?.textContent).toBe("话题乙");
    await read(711);
    const pressW = async (init: KeyboardEventInit) => {
      const event = new KeyboardEvent("keydown", { key: "w", bubbles: true, cancelable: true, ...init });
      await act(async () => { window.dispatchEvent(event); });
      return event.defaultPrevented;
    };
    await pressW({metaKey:true,repeat:true});
    await pressW({metaKey:true,shiftKey:true});
    await pressW({metaKey:true,isComposing:true});
    expect(bar()?.querySelector('[aria-current="page"]')?.textContent).toBe("话题甲");
    expect(await pressW({metaKey:true})).toBe(true);
    expect(bar()?.querySelector('[aria-current="page"]')?.textContent).toBe("话题乙");
    await act(async () => { window.dispatchEvent(new Event("lindo:close-tab", {cancelable:true})); });
    await act(async () => { await new Promise(resolve => setTimeout(resolve, 210)); });
    expect(bar()).toBeNull();
    expect(el.querySelector('[data-selected="true"][data-topic-id]')).toBeNull();
    await read(711);
    expect(bar()?.querySelector('[aria-current="page"]')?.textContent).toBe("话题甲");
    await act(async () => root.unmount());
    root = createRoot(el);
    await act(async () => root.render(React.createElement(App)));
    const rail = Array.from(el.querySelectorAll("aside button")).slice(0, 6).map(b => b.textContent);
    expect(rail).toEqual(["首页", "发布", "发现", "消息", "搜索", "我的"]);
    expect(el.textContent).toContain("真诚 · 友善 · 团结 · 专业");
  } finally {
    await act(async () => root.unmount());
    el.remove();
    clearMocks();
    vi.unstubAllGlobals();
  }
});

it("reveals the whole selected chip when the reader opens before its tab is registered", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const el = document.body.appendChild(document.createElement("div"));
  const root = createRoot(el);
  const first = { id: 1, title: "甲" } as TopicSummary;
  const second = { id: 2, title: "乙" } as TopicSummary;
  const render = (topics: TopicSummary[]) => act(async () => {
    root.render(React.createElement(OpenTopicBar, {
      topics, activeId: second.id, onSelect: () => {}, onRemove: () => {},
    }));
  });
  const rect = vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockImplementation(function(this: HTMLElement) {
    if (this.classList.contains("lindo-tab-viewport")) return new DOMRect(0, 0, 220, 40);
    if (this.dataset.active === "true") return new DOMRect(190, 0, 160, 40);
    return new DOMRect();
  });
  try {
    await render([first]);
    const viewport = el.querySelector<HTMLElement>(".lindo-tab-viewport")!;
    expect(viewport.scrollLeft).toBe(0);
    await render([first, second]);
    expect(viewport.scrollLeft).toBeGreaterThanOrEqual(130);
  } finally {
    await act(async () => root.unmount());
    rect.mockRestore();
    vi.unstubAllGlobals();
    el.remove();
  }
});

it("respects the saved first-topic preference and keeps an explicitly closed reader empty", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  vi.stubGlobal("innerWidth", 1200);
  const topics = [
    { id: 901, title: "置顶公告", slug: "topic-901", pinned: true, postsCount: 1, highestPostNumber: 1, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
    { id: 902, title: "第一篇普通话题", slug: "topic-902", postsCount: 1, highestPostNumber: 1, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
    { id: 903, title: "另一篇话题", slug: "topic-903", postsCount: 1, highestPostNumber: 1, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
  ];
  let preferences: UserPreferences | undefined;
  const detailRequests: number[] = [];
  let feedReads = 0;
  mockWindows("main");
  mockIPC((command, args: any) => {
    if (command === "bootstrap_state") return { platform: "macos", isAuthorized: true,
      state: { currentUser: { username: "reader", userId: 7 }, preferences } };
    if (command === "save_preferences") { preferences = args.preferences; return; }
    if (command === "discourse_call") {
      const op = String(args?.op || "");
      if (op === "fetch_topic_feed") {
        if (args?.params?.sort === "latest") feedReads++;
        return { topics, hasMore: false };
      }
      if (op === "fetch_topic_detail") {
        const topic = topics.find(t => t.id === Number(args?.params?.topicId));
        if (topic) {
          detailRequests.push(topic.id);
          return {
            id: topic.id,
            title: topic.title,
            postsCount: 1,
            highestPostNumber: 1,
            stream: [topic.id],
            posts: [{ id: topic.id, topicId: topic.id, postNumber: 1, username: "reader", cooked: "<p>正文</p>" }],
          };
        }
        return {};
      }
      if (op === "fetch_site_categories") return { source: "site", canCreateTag: null, categories: [], rawRoot: {} };
      if (op === "fetch_notifications_page") return { items: [], nextPageUrl: null, avatarWarmups: [] };
      if (op === "fetch_chat_channels") return { rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } } };
      return {};
    }
    if (command === "site_request") return { status: 200, body: "{}" };
    return {};
  }, { shouldMockEvents: true });
  const el = document.body.appendChild(document.createElement("div"));
  let root = createRoot(el);
  const select = (selector: string) => el.querySelector<HTMLButtonElement>(selector);
  const button = (label: string) =>
    el.querySelector<HTMLButtonElement>(`button[role="switch"][aria-label="${label}"]`) ??
    Array.from(el.querySelectorAll("button")).find(b => b.textContent === label);
  const click = async (target: HTMLElement | null | undefined) => {
    expect(target).toBeTruthy();
    await act(async () => target!.click());
  };
  const settle = () => act(async () => { await new Promise(resolve => setTimeout(resolve, 250)); });
  const empty = () => el.textContent?.includes("选一篇帖子，开始阅读");
  const current = () => select('[data-topic-id][data-selected="true"]')?.dataset.topicId;
  const close = () => click(select('[aria-label="关闭当前帖子"]'));
  const toggle = async () => {
    await click(button("我的"));
    const navGroupBtn = el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-navigation"]');
    if (navGroupBtn && navGroupBtn.getAttribute("aria-expanded") !== "true") {
      await click(navGroupBtn);
    }
    await click(button("启动后自动打开首帖"));
    await click(button("首页"));
  };
  try {
    clearTopicDetailCache();
    await act(async () => root.render(React.createElement(App)));
    await settle();
    expect(empty()).toBe(true);
    expect(current()).toBeUndefined();
    expect(detailRequests).toEqual([]);
    await toggle();
    await settle();
    expect(preferences?.autoOpenFirstTopic).toBe(true);
    expect(current()).toBe("902");
    expect(detailRequests).toContain(902);
    expect(select('nav[aria-label="打开的帖子"]')).toBeNull();
    await close();
    const feedScroller = select('[data-topic-id="902"]')!.closest<HTMLElement>(".lindo-scroll")!;
    feedScroller.scrollTo = vi.fn();
    const beforeRefresh = feedReads;
    await click(select('[title="刷新列表 (⌘R)"]'));
    expect(feedReads).toBeGreaterThan(beforeRefresh);
    await settle();
    expect(current()).toBeUndefined();
    expect(empty()).toBe(true);
    expect(el.querySelector('.lindo-reader-pages [data-brand-mark]')).toBeTruthy();

    await toggle();
    expect(preferences?.autoOpenFirstTopic).toBe(false);
    await act(async () => root.unmount());
    clearTopicDetailCache();
    detailRequests.length = 0;
    root = createRoot(el);
    await act(async () => root.render(React.createElement(App)));
    await settle();
    expect(empty()).toBe(true);
    expect(detailRequests).toEqual([]);
    await click(select('[data-topic-id="903"]'));
    expect(current()).toBe("903");
    await close();
    await toggle();
    await settle();
    expect(current()).toBe("902");
    await toggle();
    expect(current()).toBe("902");
    await close();

    vi.stubGlobal("innerWidth", 720);
    await act(async () => { window.dispatchEvent(new Event("resize")); });
    await toggle();
    await settle();
    expect(current()).toBeUndefined();
    await click(select('[data-topic-id="903"]'));
    await close();
    expect(select('[aria-label="关闭当前帖子"]')).toBeNull();
    expect(select('[data-topic-id="903"]')).toBeTruthy();
  } finally {
    await act(async () => root.unmount());
    el.remove();
    clearTopicDetailCache();
    clearMocks();
    vi.unstubAllGlobals();
  }
});

it("reorders Discover sections live from 佬友定制, persists via save_preferences, and resets to default", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  let saved: UserPreferences | undefined;
  mockWindows("main");
  mockIPC((command, args: any) => {
    if (command === "bootstrap_state") {
      return {
        platform: "macos",
        isAuthorized: true,
        state: {
          currentUser: { username: "reader", userId: 7 },
          preferences: saved,
        },
      };
    }
    if (command === "save_preferences") {
      saved = args.preferences;
      return;
    }
    if (command === "discourse_call") {
      const op = String(args?.op || "");
      if (op === "fetch_topic_feed") {
        return {
          topics: [{
            id: 801,
            title: "热门示例话题",
            slug: "hot-801",
            postsCount: 10,
            highestPostNumber: 10,
            views: 500,
            originalPoster: { userId: 7, username: "reader", avatarTemplate: "" },
          }],
          hasMore: false,
        };
      }
      if (op === "fetch_site_categories") return { source: "site", canCreateTag: null, categories: [], rawRoot: {} };
      if (op === "fetch_notifications_page") return { items: [], nextPageUrl: null, avatarWarmups: [] };
      if (op === "fetch_chat_channels") return { rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } } };
      if (op === "fetch_user_actions") return { items: [], rawActions: [] };
      return {};
    }
    if (command === "site_request") {
      return { status: 200, body: "{}" };
    }
    return {};
  }, { shouldMockEvents: true });

  const el = document.body.appendChild(document.createElement("div"));
  let root = createRoot(el);
  const button = (label: string) =>
    Array.from(el.querySelectorAll("button")).find((b) => b.textContent === label)!;
  const click = async (target: HTMLElement) => {
    expect(target).toBeTruthy();
    await act(async () => target.click());
  };
  const discoverOrderInDom = () =>
    Array.from(el.querySelectorAll<HTMLElement>("[data-discover-section]")).map(
      (s) => s.dataset.discoverSection
    );

  try {
    await act(async () => root.render(React.createElement(App)));
    // 1. Default Discover section order has 热门话题 first
    await click(button("发现"));
    expect(discoverOrderInDom()).toEqual(["hot-topics", "categories", "tags", "ecosystem"]);

    // 2. Open 我的 -> 发现页板块排序 (also verify 我的帖子 workbench -> SideRail 我的 returns to root)
    await click(button("我的"));
    expect(el.querySelector('[data-testid="profile-workbench-pane"]')).toBeNull();
    await click(button("我的帖子"));
    expect(el.querySelector('[data-testid="profile-workbench-pane"]')).toBeTruthy();
    await click(Array.from(el.querySelectorAll<HTMLButtonElement>("aside button")).find(b => b.textContent === "我的")!);
    expect(el.querySelector('[data-testid="profile-workbench-pane"]')).toBeNull();
    const navGroupToggle = el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-navigation"]')!;
    expect(navGroupToggle).toBeTruthy();
    await click(navGroupToggle);
    const orderToggle = el.querySelector<HTMLButtonElement>('button[aria-label="发现页板块排序"]')!;
    expect(orderToggle).toBeTruthy();
    expect(orderToggle.getAttribute("aria-expanded")).toBe("false");
    expect(orderToggle.textContent).toContain("热门话题 · 社区版块 · 热门标签 · 官方生态");
    await click(orderToggle);

    // 3. Reorder via pointer drag (drag 热门标签 from index 2 up to index 0)
    const tagsBtn = el.querySelector('[data-discover-order-item="tags"] button')!;
    const list = tagsBtn.closest("ul")!;
    list.setPointerCapture = vi.fn();
    const row = tagsBtn.closest("li")!;
    vi.spyOn(row, "getBoundingClientRect").mockReturnValue({ height: 40 } as DOMRect);
    const pointer = async (type: string, target: Element, y: number) => {
      const event = new MouseEvent(type, { bubbles: true, button: 0, clientY: y });
      Object.defineProperty(event, "pointerId", { value: 2 });
      await act(async () => {
        target.dispatchEvent(event);
      });
    };
    await pointer("pointerdown", tagsBtn, 160);
    await pointer("pointermove", list, 80);
    await pointer("pointerup", list, 80);

    expect(saved?.discoverSectionOrder).toEqual(["tags", "hot-topics", "categories", "ecosystem"]);

    // 4. Also reorder via keyboard ArrowUp on ecosystem (index 3 -> index 2)
    const ecoBtn = el.querySelector<HTMLButtonElement>(
      '[data-discover-order-item="ecosystem"] button'
    )!;
    await act(async () => {
      ecoBtn.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true }));
    });
    expect(saved?.discoverSectionOrder).toEqual(["tags", "hot-topics", "ecosystem", "categories"]);

    // 5. Switch to 发现 immediately (no reload) -> DOM order reflects customized order live!
    await click(button("发现"));
    expect(discoverOrderInDom()).toEqual(["tags", "hot-topics", "ecosystem", "categories"]);

    // 6. Remount App -> saved discoverSectionOrder persists across restart
    await act(async () => root.unmount());
    root = createRoot(el);
    await act(async () => root.render(React.createElement(App)));
    await click(button("发现"));
    expect(discoverOrderInDom()).toEqual(["tags", "hot-topics", "ecosystem", "categories"]);

    // 7. Reset back to default order via 恢复默认顺序
    await click(button("我的"));
    const navToggleReset = el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-navigation"]')!;
    if (navToggleReset.getAttribute("aria-expanded") !== "true") {
      await click(navToggleReset);
    }
    await click(el.querySelector<HTMLButtonElement>('button[aria-label="发现页板块排序"]')!);
    await click(button("恢复默认顺序"));
    expect(saved?.discoverSectionOrder).toEqual(["hot-topics", "categories", "tags", "ecosystem"]);
    await click(button("发现"));
    expect(discoverOrderInDom()).toEqual(["hot-topics", "categories", "tags", "ecosystem"]);
  } finally {
    await act(async () => root.unmount());
    el.remove();
    clearMocks();
    vi.unstubAllGlobals();
  }
});

it("resolves defaultFeedSort safely, sends order=created, and filters zero-reply topics without extra fetches", async () => {
  expect(normalizeDefaultFeedSort(undefined)).toBe("latest");
  expect(normalizeDefaultFeedSort("invalid")).toBe("latest");
  expect(normalizeDefaultFeedSort(" HOT ")).toBe("hot");
  expect(resolveInitialFeedSort("hot", false)).toBe("hot");
  expect(resolveInitialFeedSort("new", false)).toBe("latest");
  expect(resolveInitialFeedSort("unread", false)).toBe("latest");
  expect(resolveInitialFeedSort("follow", false)).toBe("latest");
  expect(resolveInitialFeedSort("unread", true)).toBe("unread");

  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal(
    "IntersectionObserver",
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    }
  );
  const feedCalls: Array<{ sort?: string; order?: string | null }> = [];
  const sampleTopics = [
    { id: 901, title: "置顶公告", slug: "topic-901", postsCount: 1, replyCount: 0, highestPostNumber: 1, pinned: true, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
    { id: 902, title: "零回复新帖", slug: "topic-902", postsCount: 1, replyCount: 0, highestPostNumber: 1, pinned: false, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
    { id: 903, title: "已有回复帖", slug: "topic-903", postsCount: 3, replyCount: 2, highestPostNumber: 3, pinned: false, originalPoster: { userId: 7, username: "reader", avatarTemplate: "" } },
  ];
  mockWindows("main");
  mockIPC(
    (command, args: any) => {
      if (command === "bootstrap_state") {
        return {
          platform: "macos",
          isAuthorized: true,
          state: {
            currentUser: { username: "reader", userId: 7 },
            preferences: { defaultFeedSort: "latest" },
          },
        };
      }
      if (command === "discourse_call") {
        const op = String(args?.op || "");
        if (op === "fetch_topic_feed") {
          feedCalls.push({ sort: args?.params?.sort, order: args?.params?.order ?? null });
          return { topics: sampleTopics, hasMore: false };
        }
        if (op === "fetch_site_categories") return { source: "site", canCreateTag: null, categories: [], rawRoot: {} };
        if (op === "fetch_notifications_page") return { items: [], nextPageUrl: null, avatarWarmups: [] };
        if (op === "fetch_chat_channels") return { rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } } };
        return {};
      }
      if (command === "site_request") {
        return { status: 200, body: "{}" };
      }
      return {};
    },
    { shouldMockEvents: true }
  );

  // Direct API check for order=created
  await fetchTopicFeed({ sort: "latest", order: "created", bypassShortCache: true });
  expect(feedCalls.some((c) => c.sort === "latest" && c.order === "created")).toBe(true);
  clearTopicDetailCache();

  const el = document.body.appendChild(document.createElement("div"));
  const root = createRoot(el);
  try {
    feedCalls.length = 0;
    await act(async () => root.render(React.createElement(App)));
    // Secondary sort pills stay collapsed off the feed row until the active tab is clicked
    expect(document.body.querySelector('[data-testid="latest-subfilter-created"]')).toBeNull();
    expect(document.body.querySelector('[data-testid="latest-subfilter-dropdown-menu"]')).toBeNull();

    const latestTab = el.querySelector<HTMLButtonElement>('[data-testid="feed-sort-tab-latest"]')!;
    expect(latestTab).toBeTruthy();
    await act(async () => latestTab.click());
    expect(document.body.querySelector('[data-testid="latest-subfilter-dropdown-menu"]')).toBeTruthy();

    const createdBtn = document.body.querySelector<HTMLButtonElement>('[data-testid="latest-subfilter-created"]')!;
    expect(createdBtn).toBeTruthy();
    await act(async () => createdBtn.click());
    const afterCreatedCalls = feedCalls.filter((c) => c.sort === "latest" && c.order === "created").length;
    expect(afterCreatedCalls).toBeGreaterThanOrEqual(1);
    expect(document.body.querySelector('[data-testid="latest-subfilter-dropdown-menu"]')).toBeNull();
    expect(latestTab.textContent).toContain("·发帖");
    const countBeforeUnanswered = feedCalls.length;

    await act(async () => latestTab.click());
    const unansweredBtn = document.body.querySelector<HTMLButtonElement>('[data-testid="latest-subfilter-unanswered"]')!;
    expect(unansweredBtn).toBeTruthy();
    await act(async () => unansweredBtn.click());
    // Switching created -> unanswered reuses loaded order=created topics with 0 extra network requests
    expect(feedCalls.length).toBe(countBeforeUnanswered);
    expect(el.textContent).toContain("零回复新帖");
    expect(el.querySelector('[data-topic-id="901"]')).toBeNull();
    expect(el.querySelector('[data-topic-id="903"]')).toBeNull();
    expect(el.querySelector('[data-topic-id="902"]')).toBeTruthy();
  } finally {
    await act(async () => root.unmount());
    el.remove();
    clearMocks();
    vi.unstubAllGlobals();
  }
});
