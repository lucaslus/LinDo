import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { clearMocks, mockIPC, mockWindows } from "@tauri-apps/api/mocks";
import { afterEach, describe, expect, it, vi } from "vitest";
import { App } from "../App";
import { clearTopicDetailCache } from "../lib/cache/topicDetailCache";

(globalThis as any).IS_REACT_ACT_ENVIRONMENT = true;

let root: Root | null = null;
let host: HTMLDivElement | null = null;

afterEach(() => {
  if (root) {
    act(() => root!.unmount());
    root = null;
  }
  host?.remove();
  host = null;
  clearMocks();
  clearTopicDetailCache();
  vi.unstubAllGlobals();
});

async function boot(
  autoOpenFirstTopic: boolean,
  width = 1440,
  prefsOverride?: Record<string, unknown>
): Promise<HTMLDivElement> {
  vi.stubGlobal("IntersectionObserver", class {
    observe() {}
    unobserve() {}
    disconnect() {}
  });
  vi.stubGlobal("innerWidth", width);
  const topics = [
    { id: 601, title: "默认收起测试话题一" },
    { id: 602, title: "默认收起测试话题二" },
  ];
  mockWindows("main");
  mockIPC(
    (cmd, args: any) => {
      if (cmd === "bootstrap_state") {
        return {
          platform: "macos",
          isAuthorized: true,
          state: {
            currentUser: { username: "reader", userId: 7 },
            preferences: prefsOverride ?? {
              splitFraction: 0.42,
              autoOpenFirstTopic,
              enableAnimations: false,
            },
          },
        };
      }
      if (cmd === "discourse_call") {
        if (args?.op === "fetch_topic_feed") {
          return {
            topics: topics.map((t) => ({
              id: t.id,
              title: t.title,
              slug: "topic",
              postsCount: 1,
              replyCount: 0,
              views: 10,
              likeCount: 0,
              highestPostNumber: 1,
              unreadPosts: 0,
              unseen: false,
              pinned: false,
              closed: false,
              archived: false,
              bookmarked: false,
              hasAcceptedAnswer: false,
              tags: [],
              createdAt: "2026-12-20T00:00:00Z",
              lastPostedAt: "2026-12-20T00:00:00Z",
              originalPoster: { userId: 7, username: "reader", name: "reader", avatarTemplate: "" },
            })),
            hasMore: false,
          };
        }
        if (args?.op === "fetch_topic_detail") {
          const matched = topics.find((t) => t.id === Number(args?.params?.topicId));
          if (matched) {
            return {
              id: matched.id,
              title: matched.title,
              postsCount: 1,
              highestPostNumber: 1,
              stream: [matched.id],
              posts: [
                {
                  id: matched.id,
                  topicId: matched.id,
                  postNumber: 1,
                  username: "reader",
                  displayUsername: "reader",
                  cooked: "<p>正文</p>",
                  createdAt: "2026-12-20T00:00:00Z",
                },
              ],
            };
          }
        }
        if (args?.op === "fetch_site_categories") {
          return { source: "site", canCreateTag: false, categories: [], rawRoot: { categories: [] } };
        }
        if (args?.op === "fetch_notifications_page") {
          return { items: [], nextPageUrl: null, avatarWarmups: [] };
        }
        if (args?.op === "fetch_chat_channels") {
          return { rawRoot: { direct_message_channels: [], public_channels: [] } };
        }
      }
      return {};
    },
    { shouldMockEvents: true }
  );
  host = document.body.appendChild(document.createElement("div"));
  root = createRoot(host);
  await act(async () => {
    root!.render(React.createElement(App));
    await new Promise((r) => setTimeout(r, 80));
  });
  return host;
}

const key = (k: string, extra: KeyboardEventInit = {}) =>
  act(async () => {
    window.dispatchEvent(new KeyboardEvent("keydown", { key: k, metaKey: true, bubbles: true, ...extra }));
  });

describe("Right reader pane defaults to collapsed when no topic is open (per split tab)", () => {
  it("starts collapsed on first launch, expands/collapses manually (button + Cmd+Arrow), and auto-expands when a topic is opened", async () => {
    const el = await boot(false);
    const right = () => el.querySelector<HTMLElement>('[data-pane="right"]')!;
    const left = () => el.querySelector<HTMLElement>('[data-pane="left"]')!;

    expect(right().dataset.collapsed).toBe("true");
    expect(left().dataset.centered).toBe("true");
    expect(right().style.opacity).toBe("0");

    // Manual expand via header button -> empty placeholder shown; manual collapse again.
    await act(async () => {
      el.querySelector<HTMLButtonElement>('button[aria-label="展开右侧阅读栏"]')!.click();
    });
    expect(right().dataset.collapsed).toBe("false");
    await act(async () => {
      el.querySelector<HTMLButtonElement>('button[aria-label="收起右侧阅读栏"]')!.click();
    });
    expect(right().dataset.collapsed).toBe("true");

    // Cmd+ArrowLeft restores split, Cmd+ArrowRight folds the reader again.
    await key("ArrowLeft");
    expect(right().dataset.collapsed).toBe("false");
    await key("ArrowRight");
    expect(right().dataset.collapsed).toBe("true");

    // Clicking a topic auto-expands the reader.
    await act(async () => {
      el.querySelector<HTMLElement>('[data-topic-id="601"]')!.click();
      await new Promise((r) => setTimeout(r, 60));
    });
    expect(right().dataset.collapsed).toBe("false");
    expect(left().dataset.centered).toBe("false");
  });

  it("keeps MESSAGES' right pane collapsed (own state) after a topic was opened on HOME", async () => {
    const el = await boot(false);
    const right = () => el.querySelector<HTMLElement>('[data-pane="right"]')!;
    const railBtn = (label: string) =>
      Array.from(el.querySelectorAll<HTMLButtonElement>("aside button")).find((b) =>
        b.textContent?.includes(label)
      )!;

    await act(async () => {
      el.querySelector<HTMLElement>('[data-topic-id="601"]')!.click();
      await new Promise((r) => setTimeout(r, 60));
    });
    expect(right().dataset.collapsed).toBe("false");

    await act(async () => {
      railBtn("消息").click();
      await new Promise((r) => setTimeout(r, 40));
    });
    // MESSAGES has no topic selected -> its reader pane stays collapsed.
    expect(right().dataset.collapsed).toBe("true");

    await act(async () => {
      railBtn("首页").click();
      await new Promise((r) => setTimeout(r, 40));
    });
    // HOME still shows its open topic expanded.
    expect(right().dataset.collapsed).toBe("false");
  });

  it("still auto-opens the first topic and expands the reader when autoOpenFirstTopic is on", async () => {
    const el = await boot(true);
    await act(async () => {
      await new Promise((r) => setTimeout(r, 450));
    });
    const right = el.querySelector<HTMLElement>('[data-pane="right"]')!;
    expect(right.dataset.collapsed).toBe("false");
    expect(el.textContent).toContain("默认收起测试话题一");
  });

  it("does not auto-open again after the user manually collapsed the reader", async () => {
    const el = await boot(true);
    await act(async () => {
      await new Promise((r) => setTimeout(r, 450));
    });
    await act(async () => {
      el.querySelector<HTMLButtonElement>('button[aria-label="收起右侧阅读栏"]')!.click();
      await new Promise((r) => setTimeout(r, 300));
    });
    expect(el.querySelector<HTMLElement>('[data-pane="right"]')!.dataset.collapsed).toBe("true");
  });
  it("keeps a topic opened in narrow mode visible in the expanded right pane after widening the window", async () => {
    const el = await boot(false, 700);
    await act(async () => {
      el.querySelector<HTMLElement>('[data-topic-id="601"]')!.click();
      await new Promise((r) => setTimeout(r, 60));
    });
    vi.stubGlobal("innerWidth", 1440);
    await act(async () => {
      window.dispatchEvent(new Event("resize"));
      await new Promise((r) => setTimeout(r, 60));
    });
    const right = el.querySelector<HTMLElement>('[data-pane="right"]')!;
    expect(right).not.toBeNull();
    expect(right.dataset.collapsed).toBe("false");
    expect(el.querySelector<HTMLElement>('[data-pane="left"]')!.dataset.centered).toBe("false");
  });

  it("falls back to a valid splitFraction when bootstrapped with partial preferences missing splitFraction", async () => {
    const el = await boot(false, 1440, {
      appearance: "dark",
      autoOpenFirstTopic: false,
      enableAnimations: true,
    });
    const left = () => el.querySelector<HTMLElement>('[data-pane="left"]')!;
    const right = () => el.querySelector<HTMLElement>('[data-pane="right"]')!;

    expect(right().dataset.collapsed).toBe("true");
    expect(left().style.width).toBe("100%");

    await act(async () => {
      el.querySelector<HTMLElement>('[data-topic-id="601"]')!.click();
      await new Promise((r) => setTimeout(r, 60));
    });

    expect(right().dataset.collapsed).toBe("false");
    expect(left().style.width).toBe("42%");
    expect(left().style.width).not.toContain("NaN");
  });
});
