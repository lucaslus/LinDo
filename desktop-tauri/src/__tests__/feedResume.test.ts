import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, expect, it, onTestFinished, vi } from "vitest";
import { clearMocks, mockIPC, mockWindows } from "@tauri-apps/api/mocks";
import { App } from "../App";
import { clearTopicDetailCache } from "../lib/cache/topicDetailCache";
import { resetNotificationReadState } from "../lib/notifications/api";

let host: HTMLDivElement;
let root: Root;
afterEach(() => {
  act(() => root?.unmount());
  host?.remove();
  clearMocks();
  vi.restoreAllMocks();
  vi.useRealTimers();
  vi.unstubAllGlobals();
  clearTopicDetailCache();
  resetNotificationReadState();
});

const advance = async (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });

async function resumeScenario(serverWait = 0) {
  vi.useFakeTimers();
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  mockWindows("main");
  let hidden = false;
  vi.spyOn(document, "hidden", "get").mockImplementation(() => hidden);
  const polls: number[] = [];
  let verifications = 0;
  let foregroundReads = 0;
  mockIPC(async (cmd, args: any) => {
    if (cmd === "bootstrap_state") return {
      platform: "macos", isAuthorized: true, state: {
        currentUser: { userId: 42, username: "reader", displayName: "Reader", trustLevel: 3 },
        preferences: { autoOpenFirstTopic: false },
      },
    };
    if (cmd === "site_verify") { verifications++; return false; }
    if (cmd === "discourse_call") {
      const op = String(args?.op || "");
      if (op === "fetch_topic_feed" && args?.params?.sort === "latest") {
        if (args?.params?.background === true) {
          polls.push(Date.now());
          if (serverWait) {
            throw JSON.stringify({
              code: "rate_limited",
              messageZh: "请求过于频繁，请稍后重试",
              status: 429,
              retryable: true,
              isChallenge: false,
              isChallenge429: false,
              isUnauthenticated: false,
              rateLimitedMs: serverWait,
            });
          }
          throw JSON.stringify({
            code: "rate_limited",
            messageZh: "请求过于频繁，请稍后重试",
            status: 429,
            retryable: true,
            isChallenge: true,
            isChallenge429: true,
            isUnauthenticated: false,
          });
        }
        foregroundReads++;
        return {
          topics: [{
            id: 481,
            title: "测试主题",
            slug: "test-topic",
            postsCount: 1,
            highestPostNumber: 1,
            originalPoster: { userId: 1, username: "author", avatarTemplate: "" },
          }],
          hasMore: false,
        };
      }
      if (op === "fetch_site_categories") return { source: "site", canCreateTag: null, categories: [], rawRoot: {} };
      if (op === "fetch_notifications_page") return { items: [], nextPageUrl: null, avatarWarmups: [] };
      if (op === "fetch_chat_channels") return { rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } } };
      return {};
    }
    if (cmd !== "site_request") return {};
    const path = new URL(args.url).pathname;
    if (path === "/session/current.json") return { status: 200, body: '{"current_user":{"id":42,"username":"reader"}}' };
    return { status: 200, body: "{}" };
  }, { shouldMockEvents: true });
  host = document.body.appendChild(document.createElement("div"));
  root = createRoot(host);
  await act(async () => root.render(React.createElement(App)));
  await advance(5_000);
  expect(host.textContent).toContain("测试主题");
  const visibility = async (visible: boolean) => {
    hidden = !visible;
    await act(async () => { document.dispatchEvent(new Event("visibilitychange")); });
  };
  await visibility(false);
  await advance(67_000);
  return { polls, visibility, foregroundReads: () => foregroundReads, verifications: () => verifications };
}

it("defers a stale home poll on resume, merges the interval and backs off after a background challenge", async () => {
  const { polls, visibility, verifications } = await resumeScenario();
  await visibility(true);
  await advance(2_999);
  expect(polls).toHaveLength(0);
  await advance(500);
  expect(polls).toHaveLength(1);
  await visibility(false);
  await advance(40_000);
  await visibility(true);
  await advance(4_000);
  expect(polls).toHaveLength(1);
  await advance(35_000);
  expect(polls).toHaveLength(2);
  expect(verifications()).toBe(0);
});

it("cancels a returning window's scheduled poll if the app hides again", async () => {
  const { polls, visibility } = await resumeScenario();
  await visibility(true);
  await advance(200);
  await visibility(false);
  await advance(5_000);
  expect(polls).toHaveLength(0);
});

it("keeps the feed and the manual refresh available while a failed passive check is backed off", async () => {
  const { polls, visibility, foregroundReads, verifications } = await resumeScenario();
  await visibility(true);
  await advance(4_000);
  expect(polls).toHaveLength(1);
  expect(host.textContent).toContain("测试主题");
  const before = foregroundReads();
  const refresh = host.querySelector<HTMLButtonElement>('button[title^="刷新列表"]');
  expect(refresh).toBeTruthy();
  // jsdom has no scrolling implementation. Exercise the real refresh button.
  if (!HTMLElement.prototype.scrollTo) {
    Object.defineProperty(HTMLElement.prototype, "scrollTo", { value: vi.fn(), configurable: true });
    onTestFinished(() => { Reflect.deleteProperty(HTMLElement.prototype, "scrollTo"); });
  }
  await act(async () => refresh!.click());
  await advance(500);
  expect(foregroundReads()).toBe(before + 1);
  expect(verifications()).toBe(0);
});

it("honors a longer server hint even when the next 75-second poll is due", async () => {
  const { polls, visibility } = await resumeScenario(120_000);
  await visibility(true);
  await advance(82_000);
  expect(polls).toHaveLength(1);
  await advance(75_000);
  expect(polls).toHaveLength(2);
});

it("auto-heals an empty offline home feed when returning to the window without firing during CF challenges", async () => {
  vi.useFakeTimers();
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  mockWindows("main");
  let hidden = false;
  vi.spyOn(document, "hidden", "get").mockImplementation(() => hidden);
  let online = false;
  let feedCalls = 0;
  let verifications = 0;
  mockIPC(async (cmd, args: any) => {
    if (cmd === "bootstrap_state") return {
      platform: "macos", isAuthorized: true, state: {
        currentUser: { userId: 42, username: "reader", displayName: "Reader", trustLevel: 3 },
        preferences: { autoOpenFirstTopic: false },
      },
    };
    if (cmd === "site_verify") { verifications++; return false; }
    if (cmd === "discourse_call") {
      const op = String(args?.op || "");
      if (op === "fetch_topic_feed" && args?.params?.sort === "latest") {
        feedCalls++;
        if (!online) {
          throw JSON.stringify({
            code: "transport_error",
            messageZh: "站点连接失败：The Internet connection appears to be offline.",
            status: 0,
            retryable: true,
            isChallenge: false,
            isChallenge429: false,
            isUnauthenticated: false,
            rawError: "站点连接失败：The Internet connection appears to be offline.",
          });
        }
        return {
          topics: [{
            id: 512,
            title: "断网重连后自动恢复的话题",
            slug: "recovered-topic",
            postsCount: 2,
            highestPostNumber: 2,
            originalPoster: { userId: 1, username: "author", avatarTemplate: "" },
          }],
          hasMore: false,
        };
      }
      if (op === "fetch_site_categories") return { source: "site", canCreateTag: null, categories: [], rawRoot: {} };
      if (op === "fetch_notifications_page") return { items: [], nextPageUrl: null, avatarWarmups: [] };
      if (op === "fetch_chat_channels") return { rawRoot: { direct_message_channels: [], public_channels: [], tracking: { channel_tracking: {} } } };
      return {};
    }
    if (cmd !== "site_request") return {};
    return { status: 200, body: "{}" };
  }, { shouldMockEvents: true });

  host = document.body.appendChild(document.createElement("div"));
  root = createRoot(host);
  await act(async () => root.render(React.createElement(App)));
  await advance(500);
  expect(feedCalls).toBe(1);
  expect(host.textContent).toContain("The Internet connection appears to be offline");

  // Window goes hidden while VPN reconnects -> comes back to foreground -> auto-heals once!
  hidden = true;
  await act(async () => { document.dispatchEvent(new Event("visibilitychange")); });
  online = true;
  hidden = false;
  await act(async () => { document.dispatchEvent(new Event("visibilitychange")); });
  await advance(600);
  expect(feedCalls).toBe(2);
  expect(host.textContent).toContain("断网重连后自动恢复的话题");
  expect(verifications).toBe(0);
});
