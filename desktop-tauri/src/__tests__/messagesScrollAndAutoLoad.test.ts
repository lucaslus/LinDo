// @vitest-environment jsdom
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const { invokeMock } = vi.hoisted(() => ({
  invokeMock: vi.fn(),
}));

vi.mock("@tauri-apps/api/core", () => ({
  invoke: invokeMock,
}));

vi.mock("@tauri-apps/plugin-opener", () => ({
  openUrl: vi.fn(),
}));

import { AutoLoadMoreSentinel } from "../components/AutoLoadMoreSentinel";
import { invalidateNotificationShortCache, resetNotificationReadState } from "../lib/notifications/api";
import { MessagesView } from "../screens/MessagesScreen";
import type { UserProfile } from "../lib/types";

const CURRENT_USER: UserProfile = {
  userId: 1,
  username: "jedilus",
  displayName: "Jedilus",
  avatarTemplate: "/user_avatar/linux.do/jedilus/{size}/1.png",
  trustLevel: 3,
};

type ObserverInstance = {
  callback: IntersectionObserverCallback;
  elements: Set<Element>;
  options?: IntersectionObserverInit;
  trigger: (isIntersecting: boolean) => void;
};

let activeObservers: ObserverInstance[] = [];

class FakeIntersectionObserver implements IntersectionObserver {
  readonly root: Element | Document | null;
  readonly rootMargin: string;
  readonly thresholds: ReadonlyArray<number>;
  private record: ObserverInstance;

  constructor(callback: IntersectionObserverCallback, options?: IntersectionObserverInit) {
    this.root = options?.root ?? null;
    this.rootMargin = options?.rootMargin ?? "0px";
    this.thresholds = [0];
    this.record = {
      callback,
      elements: new Set(),
      options,
      trigger: (isIntersecting: boolean) => {
        const entries = Array.from(this.record.elements).map(
          (target) => ({ isIntersecting, target } as IntersectionObserverEntry)
        );
        callback(entries, this);
      },
    };
    activeObservers.push(this.record);
  }

  observe(target: Element): void {
    this.record.elements.add(target);
  }

  unobserve(target: Element): void {
    this.record.elements.delete(target);
  }

  disconnect(): void {
    this.record.elements.clear();
  }

  takeRecords(): IntersectionObserverEntry[] {
    return [];
  }
}

async function flushMicrotasks(rounds = 4): Promise<void> {
  for (let i = 0; i < rounds; i++) {
    await Promise.resolve();
  }
}

describe("AutoLoadMoreSentinel & Messages scroll-to-new / infinite-scroll contracts", () => {
  let host: HTMLDivElement;
  let root: Root | null = null;
  const origObserver = globalThis.IntersectionObserver;

  beforeEach(() => {
    (globalThis as any).IS_REACT_ACT_ENVIRONMENT = true;
    activeObservers = [];
    (globalThis as any).IntersectionObserver = FakeIntersectionObserver;
    invokeMock.mockReset();
    resetNotificationReadState();
    invalidateNotificationShortCache();
    host = document.createElement("div");
    document.body.appendChild(host);
  });

  afterEach(async () => {
    if (root) {
      await act(async () => {
        root!.unmount();
      });
      root = null;
    }
    host.remove();
    (globalThis as any).IntersectionObserver = origObserver;
  });

  it("auto-triggers once per page on intersection, skips while errored/disabled, and allows manual retry", async () => {
    const onLoadMore = vi.fn();
    root = createRoot(host);

    await act(async () => {
      root!.render(
        React.createElement(AutoLoadMoreSentinel, {
          hasMore: true,
          loading: false,
          hasError: false,
          itemCount: 20,
          onLoadMore,
          idleLabel: "加载更多私信",
          retryLabel: "重试加载更多私信",
        })
      );
    });

    expect(activeObservers.length).toBe(1);
    act(() => {
      activeObservers[0].trigger(true);
    });
    expect(onLoadMore).toHaveBeenCalledTimes(1);

    // Same itemCount does not spin-loop even if observer re-fires
    act(() => {
      activeObservers[0].trigger(true);
    });
    expect(onLoadMore).toHaveBeenCalledTimes(1);

    // Next page arrives (itemCount grows 20 -> 40) -> auto-load arms again
    await act(async () => {
      root!.render(
        React.createElement(AutoLoadMoreSentinel, {
          hasMore: true,
          loading: false,
          hasError: false,
          itemCount: 40,
          onLoadMore,
          idleLabel: "加载更多私信",
          retryLabel: "重试加载更多私信",
        })
      );
    });
    const latest = activeObservers[activeObservers.length - 1];
    act(() => {
      latest.trigger(true);
    });
    expect(onLoadMore).toHaveBeenCalledTimes(2);

    // Error state disables auto-load, but clicking retry button still calls onLoadMore
    const observerCountBeforeErr = activeObservers.length;
    await act(async () => {
      root!.render(
        React.createElement(AutoLoadMoreSentinel, {
          hasMore: true,
          loading: false,
          hasError: true,
          itemCount: 40,
          onLoadMore,
          idleLabel: "加载更多私信",
          retryLabel: "重试加载更多私信",
        })
      );
    });
    expect(activeObservers.length).toBe(observerCountBeforeErr);
    const retryBtn = host.querySelector("button")!;
    expect(retryBtn.textContent).toBe("重试加载更多私信");
    act(() => {
      retryBtn.click();
    });
    expect(onLoadMore).toHaveBeenCalledTimes(3);
  });

  it("snaps scrolled MessagesView back to top on tab activation and auto-loads older notifications & PMs on bottom reach", async () => {
    let notifFetchPage = 0;
    let pmPagesRequested: number[] = [];
    let hasNewUnreadOnServer = false;

    invokeMock.mockImplementation(async (cmd: string, args: any) => {
      if (cmd !== "discourse_call") return {};
      if (args?.op === "fetch_notifications_page") {
        const nextPageUrl = args?.params?.nextPageUrl ?? null;
        if (!nextPageUrl) {
          notifFetchPage += 1;
          const items = [
            ...(hasNewUnreadOnServer
              ? [
                  {
                    id: 901,
                    notificationType: 2,
                    read: false,
                    createdAt: "2026-12-25T12:00:00Z",
                    topicId: 8001,
                    postNumber: 5,
                    actorUsername: "new_reply_user",
                    actorAvatarTemplate: "",
                    title: "全新回复通知",
                    excerpt: "刚刚回复了你",
                  },
                ]
              : []),
            {
              id: 900,
              notificationType: 2,
              read: true,
              createdAt: "2026-12-25T11:00:00Z",
              topicId: 8000,
              postNumber: 1,
              actorUsername: "older_user",
              actorAvatarTemplate: "",
              title: "旧通知",
              excerpt: "早前的消息",
            },
          ];
          return {
            items,
            nextPageUrl: "/notifications.json?offset=60",
            hasMore: true,
          };
        }
        return {
          items: [
            {
              id: 899,
              notificationType: 2,
              read: true,
              createdAt: "2026-12-25T10:00:00Z",
              topicId: 7999,
              postNumber: 1,
              actorUsername: "page2_user",
              actorAvatarTemplate: "",
              title: "第二页更早通知",
              excerpt: "翻页加载到的内容",
            },
          ],
          nextPageUrl: null,
          hasMore: false,
        };
      }
      if (args?.op === "fetch_private_messages") {
        const page = Number(args?.params?.page ?? 0);
        pmPagesRequested.push(page);
        if (page === 0) {
          const topics = Array.from({ length: 25 }, (_, i) => ({
            id: 5000 + i,
            title: i === 0 ? "最新未读私信" : `历史私信 ${i}`,
            postsCount: 2,
            unreadPosts: i === 0 ? 1 : 0,
            unseen: i === 0,
            originalPoster: { id: 2, username: "bob", avatarTemplate: "" },
          }));
          return { topics, hasMore: true, moreTopicsUrl: "/topics/private-messages/jedilus.json?page=1", perPage: 25, page: 0 };
        }
        return {
          topics: [
            {
              id: 4999,
              title: "第二页私信记录",
              postsCount: 1,
              unreadPosts: 0,
              unseen: false,
              originalPoster: { id: 3, username: "carol", avatarTemplate: "" },
            },
          ],
          hasMore: false,
          moreTopicsUrl: null,
          perPage: 25,
          page: 1,
        };
      }
      return {};
    });

    const baseProps = {
      isAuthorized: true,
      currentUser: CURRENT_USER,
      selectedTopicId: null,
      onOpenNotificationTopic: vi.fn(),
      onOpenAuth: vi.fn(),
      onOpenChat: vi.fn(),
    };

    root = createRoot(host);
    await act(async () => {
      root!.render(
        React.createElement(MessagesView, {
          ...baseProps,
          unreadCount: 0,
          pmUnreadCount: 0,
          tabActivateNonce: 0,
        })
      );
      await flushMicrotasks();
    });

    const scrollEl = host.querySelector<HTMLElement>(".lindo-scroll.flex-1")!;
    expect(scrollEl).toBeTruthy();

    // 1. User scrolls down notifications, a new unread arrives, and user taps Messages tab -> refreshes & snaps scrollTop to 0
    scrollEl.scrollTop = 420;
    hasNewUnreadOnServer = true;
    await act(async () => {
      root!.render(
        React.createElement(MessagesView, {
          ...baseProps,
          unreadCount: 1,
          pmUnreadCount: 0,
          tabActivateNonce: 1,
        })
      );
      await flushMicrotasks();
    });
    expect(scrollEl.scrollTop).toBe(0);
    expect(host.textContent).toContain("全新回复通知");
    expect(notifFetchPage).toBeGreaterThanOrEqual(2);

    // 2. Reaching bottom of notifications auto-loads page 2 without clicking button
    const notifObserver = activeObservers[activeObservers.length - 1];
    await act(async () => {
      notifObserver.trigger(true);
      await flushMicrotasks();
    });
    expect(host.textContent).toContain("第二页更早通知");

    // 3. Switch to PM tab -> scrolls to top, then reaching bottom auto-loads PM page 1 without clicking button
    const pmTabBtn = Array.from(host.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("私信")
    )!;
    await act(async () => {
      pmTabBtn.click();
      await flushMicrotasks();
    });
    expect(pmPagesRequested).toEqual([0]);

    scrollEl.scrollTop = 360;
    await act(async () => {
      root!.render(
        React.createElement(MessagesView, {
          ...baseProps,
          unreadCount: 1,
          pmUnreadCount: 1,
          tabActivateNonce: 2,
        })
      );
      await flushMicrotasks();
    });
    expect(scrollEl.scrollTop).toBe(0);

    const pmObserver = activeObservers[activeObservers.length - 1];
    await act(async () => {
      pmObserver.trigger(true);
      await flushMicrotasks();
    });
    expect(pmPagesRequested).toEqual([0, 1]);
    expect(host.textContent).toContain("第二页私信记录");
  });
});
