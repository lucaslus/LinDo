import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import { clearMocks, mockIPC, mockWindows } from "@tauri-apps/api/mocks";
import { buildDiscourseSearchQuery, searchCommunity, searchDirectoryUsers } from "../lib/search/api";
import { GlobalSearchModal } from "../screens/SearchScreen";
import { extractPastedLinuxDoTopicLink, extractSearchDirectTopicTarget } from "../lib/cooked";
import { describeRepliesFilterBar } from "../lib/topicTransition";
import {
  clearTopicDetailCache,
  getCachedTopicDetail,
  pruneTopicDetailCacheForBackground,
  putCachedTopicDetail,
} from "../lib/cache/topicDetailCache";
import { readRecentSearches } from "../lib/recentSearches";
import { clearSearchDirectLinkPreviewCacheForTest } from "../lib/searchDirectLinkPreview";

describe("P0-02 Global Search & User Search UX", () => {
  let root: Root | null = null;
  let host: HTMLDivElement | null = null;

  const mount = (node: React.ReactElement) => {
    host = document.createElement("div");
    document.body.appendChild(host);
    root = createRoot(host);
    act(() => {
      root!.render(node);
    });
    return host;
  };

  afterEach(() => {
    if (root) {
      act(() => {
        root!.unmount();
      });
      root = null;
    }
    if (host) {
      host.remove();
      host = null;
    }
    clearMocks();
  });

  it("searchCommunity merges /u/search/users.json hits and gracefully degrades when user endpoint returns 429", async () => {
    mockWindows("main");
    let failUsers429 = false;
    const calledOps: Array<{ op: string; params: Record<string, any> }> = [];
    mockIPC(async (cmd, args: any) => {
      if (cmd !== "discourse_call") return {};
      calledOps.push({ op: args.op, params: args.params ?? {} });
      if (args.op === "search_directory_users") {
        if (failUsers429) {
          throw JSON.stringify({
            code: "rate_limited",
            messageZh: "请求过于频繁，请稍后重试",
            status: 429,
            retryable: true,
            isChallenge: false,
            isUnauthenticated: false,
            rawError: "rate limited",
          });
        }
        return {
          users: [
            { username: "wpd", name: "WPD 佬友", avatarTemplate: "/u/wpd/{size}.png", trustLevel: 3 },
          ],
        };
      }
      if (args.op === "search_community") {
        return {
          posts: [
            {
              id: "11",
              topicId: 201,
              postNumber: 1,
              title: "搜索体验反馈",
              username: "wpd",
              blurb: "搜索功能优化建议",
              postsCount: 5,
            },
          ],
          topics: [],
          users: failUsers429
            ? []
            : [{ username: "wpd", name: "WPD 佬友", avatarTemplate: "/u/wpd/{size}.png", trustLevel: 3 }],
          tags: [],
          hasMore: false,
        };
      }
      return {};
    });

    const first = await searchCommunity("@wpd", 1);
    expect(first.posts).toHaveLength(1);
    expect(first.users.map((u) => u.username)).toEqual(["wpd"]);
    expect(
      calledOps.some(
        (c) =>
          c.op === "search_community" &&
          c.params.query === "@wpd" &&
          c.params.includeInlineUsers === true
      )
    ).toBe(true);

    // 429 on user directory must NOT fail primary post search or background directory lookup
    failUsers429 = true;
    const degraded = await searchCommunity("wpd", 1);
    expect(degraded.posts).toHaveLength(1);
    expect(degraded.users).toEqual([]);
    await expect(searchDirectoryUsers("wpd", 6, true, false)).resolves.toEqual([]);
  });

  it("GlobalSearchModal supports dedicated Users scope, inline user cards, author autocomplete, and auto-refresh on sort/filter", async () => {
    mockWindows("main");
    const searchQueries: string[] = [];
    const userQueries: string[] = [];
    mockIPC(async (cmd, args: any) => {
      if (cmd !== "discourse_call") return {};
      const params = args.params ?? {};
      if (args.op === "search_directory_users") {
        userQueries.push(String(params.term || ""));
        return {
          users: [
            { username: "wpd", name: "WPD 佬友", avatarTemplate: "/u/wpd/{size}.png", trustLevel: 3 },
            { username: "wpd_dev", name: "WPD Dev", avatarTemplate: "/u/wpd_dev/{size}.png", trustLevel: 2 },
          ],
        };
      }
      if (args.op === "search_community") {
        const q = buildDiscourseSearchQuery(
          String(params.query || ""),
          params.order,
          params.filters
        );
        searchQueries.push(q);
        const rawQuery = String(params.query || "").trim();
        const hasFilters = Boolean(
          params.filters &&
            (params.filters.categorySlug ||
              params.filters.tag ||
              params.filters.author ||
              params.filters.inTitle ||
              params.filters.solved ||
              (params.filters.afterDays && params.filters.afterDays > 0))
        );
        const inlineTerm =
          params.includeInlineUsers && !hasFilters && rawQuery.length >= 2 && !/[\s:#]/.test(rawQuery)
            ? rawQuery.replace(/^[@＠]/, "")
            : null;
        return {
          posts: [
            {
              id: "21",
              topicId: 301,
              postNumber: 1,
              title: `结果：${q}`,
              username: "wpd",
              blurb: `命中 ${q}`,
              postsCount: 8,
            },
          ],
          topics: [],
          users: inlineTerm
            ? [
                { username: "wpd", name: "WPD 佬友", avatarTemplate: "/u/wpd/{size}.png", trustLevel: 3 },
                { username: "wpd_dev", name: "WPD Dev", avatarTemplate: "/u/wpd_dev/{size}.png", trustLevel: 2 },
              ]
            : [],
          tags: [],
          hasMore: false,
        };
      }
      return {};
    });

    const inspectedUsers: string[] = [];
    const container = mount(
      React.createElement(GlobalSearchModal, {
        categories: [{ id: 4, name: "开发调优", displayName: "开发调优", slug: "develop", colorHex: "2563EB", description: "", readRestricted: false }],
        onSelectHit: () => {},
        onInspectUser: (u) => inspectedUsers.push(u),
        onClose: () => {},
      })
    );

    const setInputValue = (el: HTMLInputElement, value: string) => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(el, value);
      el.dispatchEvent(new Event("input", { bubbles: true }));
    };

    const mainInput = container.querySelector<HTMLInputElement>('input[type="text"]')!;
    const submitBtn = () =>
      Array.from(container.querySelectorAll("button")).find((b) => b.textContent === "搜索")!;

    // 1. Search "@wpd" in All scope -> top inline user hit appears from /u/search/users.json
    await act(async () => {
      setInputValue(mainInput, "@wpd");
    });
    await act(async () => {
      submitBtn().click();
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(container.querySelector('[data-inline-user-hit="wpd"]')).toBeTruthy();
      });
    });

    // 2. Click sort ("最多获赞") -> auto-refreshes WITHOUT wiping to "点击搜索或按回车查看结果"
    const likesBtn = Array.from(container.querySelectorAll("button")).find(
      (b) => b.textContent === "最多获赞"
    )!;
    await act(async () => {
      likesBtn.click();
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(searchQueries.some((q) => q.includes("order:likes"))).toBe(true);
      });
    });
    expect(container.textContent).not.toContain("点击搜索或按回车查看结果");

    // 3. Switch to Users scope -> shows dedicated user cards with "看主页" and "看他的帖子"
    const usersTab = container.querySelector<HTMLButtonElement>('[data-search-scope="users"]')!;
    await act(async () => {
      usersTab.click();
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(container.querySelector('[data-user-search-card="wpd"]')).toBeTruthy();
      });
    });

    // Clicking "看主页" inspects user
    const profileBtn = container.querySelector<HTMLButtonElement>('[data-user-action-profile="wpd"]')!;
    await act(async () => {
      profileBtn.click();
    });
    expect(inspectedUsers).toEqual(["wpd"]);

    // Clicking "看他的帖子" switches back to All scope with author filter & queries @wpd posts
    const postsBtn = container.querySelector<HTMLButtonElement>('[data-user-action-posts="wpd"]')!;
    await act(async () => {
      postsBtn.click();
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(searchQueries[searchQueries.length - 1]).toContain("@wpd");
      });
    });

    // 4. Author autocomplete in Advanced Filters
    const authorInput = container.querySelector<HTMLInputElement>(
      'input[placeholder="限定作者（@用户名）"]'
    )!;
    expect(authorInput).toBeTruthy();
    await act(async () => {
      authorInput.focus();
      setInputValue(authorInput, "wpd_d");
      await new Promise((r) => setTimeout(r, 300));
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(container.querySelector('[data-author-suggestion="wpd_dev"]')).toBeTruthy();
      });
    });
    const suggestionBtn = container.querySelector<HTMLButtonElement>(
      '[data-author-suggestion="wpd_dev"]'
    )!;
    await act(async () => {
      suggestionBtn.dispatchEvent(new MouseEvent("mousedown", { bubbles: true }));
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(searchQueries[searchQueries.length - 1]).toContain("@wpd_dev");
      });
    });
    expect(userQueries.length).toBeGreaterThanOrEqual(2);
  });

  it("extractPastedLinuxDoTopicLink parses bare, scheme-less, #post_N, /last, /p/id, and mixed share text while rejecting non-topic links", () => {
    expect(extractPastedLinuxDoTopicLink("https://linux.do/t/topic/3328943")).toEqual({
      kind: "topic",
      topicId: 3328943,
      matchedUrl: "https://linux.do/t/topic/3328943",
    });
    expect(extractPastedLinuxDoTopicLink("linux.do/t/3328943/28?u=lucas")).toEqual({
      kind: "topic",
      topicId: 3328943,
      postNumber: 28,
      matchedUrl: "https://linux.do/t/3328943/28?u=lucas",
    });
    expect(extractPastedLinuxDoTopicLink("https://www.linux.do/t/阿里云抽奖/3328943#post_16")).toEqual({
      kind: "topic",
      topicId: 3328943,
      postNumber: 16,
      matchedUrl: "https://www.linux.do/t/%E9%98%BF%E9%87%8C%E4%BA%91%E6%8A%BD%E5%A5%96/3328943#post_16",
    });
    expect(extractPastedLinuxDoTopicLink("https://linux.do/t/topic/3328943/last")).toEqual({
      kind: "topic",
      topicId: 3328943,
      postNumber: 999_999,
      matchedUrl: "https://linux.do/t/topic/3328943/last",
    });
    expect(
      extractPastedLinuxDoTopicLink("【好帖推荐】快看 https://linux.do/t/topic/3328943/28?u=lucas，绝了！")
    ).toEqual({
      kind: "topic",
      topicId: 3328943,
      postNumber: 28,
      matchedUrl: "https://linux.do/t/topic/3328943/28?u=lucas",
    });
    expect(extractPastedLinuxDoTopicLink("[查看楼层](https://linux.do/p/987654)")).toEqual({
      kind: "post",
      postId: 987654,
      matchedUrl: "https://linux.do/p/987654",
    });

    expect(extractPastedLinuxDoTopicLink("linux.do 每日签到")).toBeNull();
    expect(extractPastedLinuxDoTopicLink("https://notlinux.do/t/topic/3328943")).toBeNull();
    expect(extractPastedLinuxDoTopicLink("https://connect.linux.do/t/topic/3328943")).toBeNull();
    expect(extractPastedLinuxDoTopicLink("https://linux.do/login")).toBeNull();
    expect(extractPastedLinuxDoTopicLink("https://linux.do/u/lucas")).toBeNull();
  });

  it("extractSearchDirectTopicTarget supports #id, t/id, id/floor, p/id, and bare numeric Topic IDs while pruning background detail cache and formatting onlyMeFilter", () => {
    expect(extractSearchDirectTopicTarget("#3374964")).toEqual({
      kind: "topic",
      topicId: 3374964,
      matchedUrl: "https://linux.do/t/topic/3374964",
      isExplicit: true,
    });
    expect(extractSearchDirectTopicTarget("t/3374964/28")).toEqual({
      kind: "topic",
      topicId: 3374964,
      postNumber: 28,
      matchedUrl: "https://linux.do/t/topic/3374964/28",
      isExplicit: true,
    });
    expect(extractSearchDirectTopicTarget("3374964/last")).toEqual({
      kind: "topic",
      topicId: 3374964,
      postNumber: 999_999,
      matchedUrl: "https://linux.do/t/topic/3374964/last",
      isExplicit: true,
    });
    expect(extractSearchDirectTopicTarget("p/987654")).toEqual({
      kind: "post",
      postId: 987654,
      matchedUrl: "https://linux.do/p/987654",
      isExplicit: true,
    });
    expect(extractSearchDirectTopicTarget("3374964")).toEqual({
      kind: "topic",
      topicId: 3374964,
      matchedUrl: "https://linux.do/t/topic/3374964",
      isExplicit: false,
    });
    expect(extractSearchDirectTopicTarget("80/443")).toEqual({
      kind: "topic",
      topicId: 80,
      postNumber: 443,
      matchedUrl: "https://linux.do/t/topic/80/443",
      isExplicit: false,
    });
    expect(extractSearchDirectTopicTarget("0")).toBeNull();
    expect(extractSearchDirectTopicTarget("#3374964/0")).toBeNull();
    expect(extractSearchDirectTopicTarget("t/3374964/0")).toBeNull();
    expect(extractSearchDirectTopicTarget("#3374964/9999999999")).toBeNull();
    expect(extractSearchDirectTopicTarget("9999999999")).toBeNull();
    expect(extractSearchDirectTopicTarget("claude 4")).toBeNull();

    // Verify onlyMeFilter bar formatting
    const onlyMeLabel = describeRepliesFilterBar(
      {
        postsCount: 25,
        posts: [
          { id: 1, postNumber: 1, username: "op" } as any,
          { id: 9, postNumber: 9, username: "me" } as any,
          { id: 14, postNumber: 14, username: "me" } as any,
        ],
        streamIds: [1, 9, 14],
      },
      { onlyOp: false, onlyMe: true, summary: false }
    );
    expect(onlyMeLabel).toEqual({ label: "我的发言 · 2 条", filteredReplyCount: 2 });

    // Verify background cache pruning releases all non-active topics
    clearTopicDetailCache();
    putCachedTopicDetail({ id: 101, title: "A", posts: [{ id: 1, postNumber: 1 }] } as any);
    putCachedTopicDetail({ id: 102, title: "B", posts: [{ id: 2, postNumber: 1 }] } as any);
    pruneTopicDetailCacheForBackground([102]);
    expect(getCachedTopicDetail(101)).toBeNull();
    expect(getCachedTopicDetail(102)?.id).toBe(102);
    clearTopicDetailCache();
  });

  it("GlobalSearchModal recognizes pasted linux.do topic & /p/ links with instant Enter/click direct jump, 0 /search.json calls, and clean RecentSearches", async () => {
    mockWindows("main");
    const searchCalls: string[] = [];
    const postLookupCalls: string[] = [];
    mockIPC(async (cmd, args: any) => {
      if (cmd === "discourse_call" && args?.op === "fetch_post_location_by_id") {
        postLookupCalls.push(`https://linux.do/posts/${args.params?.postId}.json`);
        return { topicId: 445566, postNumber: 19 };
      }
      if (cmd === "discourse_call" && args?.op === "search_community") {
        searchCalls.push(String(args.params?.query || ""));
        return { posts: [], topics: [], users: [], tags: [], hasMore: false };
      }
      if (cmd !== "site_request") return {};
      const url = new URL(args.url);
      if (url.pathname === "/search.json") {
        searchCalls.push(url.href);
        return { status: 200, body: JSON.stringify({ posts: [], topics: [] }) };
      }
      return { status: 200, body: "{}" };
    });

    const selected: Array<{ tid: number; floor?: number }> = [];
    let closedCount = 0;
    const owner = "test:direct-link-jump";
    const container = mount(
      React.createElement(GlobalSearchModal, {
        historyOwner: owner,
        onSelectHit: (tid, _title, floor) => selected.push({ tid, floor }),
        onClose: () => {
          closedCount += 1;
        },
      })
    );

    const setInputValue = (el: HTMLInputElement, value: string) => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(el, value);
      el.dispatchEvent(new Event("input", { bubbles: true }));
    };

    const mainInput = container.querySelector<HTMLInputElement>('input[type="text"]')!;

    // 1. Paste mixed WeChat share text with topic + floor -> direct-jump card renders immediately
    await act(async () => {
      setInputValue(mainInput, "【抽奖】看看 https://linux.do/t/topic/3328943/28?u=lucas 绝了！");
    });
    const directCard = container.querySelector<HTMLButtonElement>('[data-testid="search-direct-topic-link"]');
    expect(directCard).toBeTruthy();
    expect(directCard!.textContent).toContain("帖子 #3328943 · 第 28 楼");
    expect(directCard!.textContent).not.toContain("回车直达");

    // Press Enter -> opens topic #3328943 floor 28, closes modal, 0 /search.json, 0 RecentSearches pollution
    await act(async () => {
      mainInput.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    });
    expect(selected).toEqual([{ tid: 3328943, floor: 28 }]);
    expect(closedCount).toBe(1);
    expect(searchCalls).toEqual([]);
    expect(readRecentSearches(owner)).toEqual([]);

    // 2. Paste short post permalink `/p/987654` and click direct-jump row -> resolves via /posts/987654.json
    await act(async () => {
      setInputValue(mainInput, "linux.do/p/987654");
    });
    const postCard = container.querySelector<HTMLButtonElement>('[data-testid="search-direct-topic-link"]')!;
    expect(postCard.textContent).toContain("楼层链接 #987654");
    await act(async () => {
      postCard.click();
    });
    await act(async () => {
      await vi.waitFor(() => {
        expect(selected).toEqual([
          { tid: 3328943, floor: 28 },
          { tid: 445566, floor: 19 },
        ]);
      });
    });
    expect(postLookupCalls).toHaveLength(1);
    expect(searchCalls).toEqual([]);
    expect(closedCount).toBe(2);
    expect(readRecentSearches(owner)).toEqual([]);
  });

  it("GlobalSearchModal renders a pasted topic link exactly like a normal search hit (avatar, author, title, excerpt) via a silent background lookup", async () => {
    mockWindows("main");
    clearSearchDirectLinkPreviewCacheForTest();
    const topicLookups: Array<{ topicId: number; postNumber?: number }> = [];
    mockIPC(async (cmd, args: any) => {
      if (cmd === "discourse_call" && args?.op === "fetch_direct_link_preview") {
        topicLookups.push({
          topicId: Number(args.params?.topicId || 0),
          postNumber: args.params?.postNumber,
        });
        return {
          preview: {
            topicId: 3379845,
            postNumber: 1,
            visited: false,
            title: "Lindo 鸿蒙端内测招募",
            blurb: "欢迎大家参与 内测",
            username: "lucas",
            avatarTemplate: "/user_avatar/linux.do/lucas/{size}/1.png",
            createdAt: new Date().toISOString(),
            likeCount: 7,
            postsCount: 42,
          },
        };
      }
      return {};
    });

    const container = mount(
      React.createElement(GlobalSearchModal, {
        historyOwner: "test:direct-link-preview",
        onSelectHit: () => {},
        onClose: () => {},
      })
    );
    const mainInput = container.querySelector<HTMLInputElement>('input[type="text"]')!;
    await act(async () => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(mainInput, "https://linux.do/t/topic/3379845");
      mainInput.dispatchEvent(new Event("input", { bubbles: true }));
    });
    // 260ms 去抖 + 后台读取完成后，React 在 act 结束时提交预览
    await act(async () => {
      await new Promise((r) => setTimeout(r, 600));
    });
    const card = container.querySelector('[data-testid="search-direct-topic-link"]')!;
    expect(card.textContent).toContain("Lindo 鸿蒙端内测招募");
    expect(card.textContent).toContain("欢迎大家参与 内测");
    expect(card.textContent).toContain("@lucas");
    expect(card.textContent).toContain("42 帖");
    expect(card.textContent).toContain("7 赞");
    expect(card.textContent).not.toContain("回车直达");
    expect(topicLookups).toEqual([{ topicId: 3379845, postNumber: undefined }]);
  });
});
