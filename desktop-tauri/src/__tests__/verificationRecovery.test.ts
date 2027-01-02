import React, { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { App } from "../App";
import { createDiscoverSession } from "../screens/DiscoverScreen";
import { GlobalSearchModal } from "../screens/SearchScreen";
import { ProfileSettingsView } from "../screens/ProfileScreen";
import { PublicUserCardModal } from "../screens/UserAndMediaModals";
import { SiteBadgesModal } from "../screens/UpdateNotice";
import { fetchSiteCategories, clearTopicDetailCache } from "../lib/cache/topicDetailCache";
import { fetchPublicUserProfile } from "../lib/topics/api";
import { currentRecoveryEpoch, siteRequest } from "../lib/session/desktopSessionContext";
import { markSingleNotificationRead, resetNotificationReadState } from "../lib/notifications/api";
import { publishReply, publishTopic } from "../lib/posts/api";
import { uploadMediaToSite } from "../lib/bootstrap";
import { discourseMessageBus } from "../lib/messageBus";
import { buildDiagReport, clearDiagEntries, formatLast10sApiTraffic, getDiagEntries } from "../lib/diagnostics";
import { initialVerificationStatus, verificationStatus } from "../lib/verificationStatus";

const { listeners, invoke } = vi.hoisted(() => ({
  listeners: new Map<string, (event: { payload: unknown }) => void>(),
  invoke: vi.fn(),
}));

vi.mock("@tauri-apps/api/core", () => ({ invoke }));
vi.mock("@tauri-apps/api/event", () => ({
  emit: vi.fn().mockResolvedValue(undefined),
  listen: async (name: string, callback: (event: { payload: unknown }) => void) => {
    listeners.set(name, callback);
    return () => listeners.delete(name);
  },
}));
vi.mock("@tauri-apps/api/window", () => ({ getCurrentWindow: () => ({}) }));
vi.mock("@tauri-apps/api/webview", () => ({
  getCurrentWebview: () => ({ onDragDropEvent: async () => () => {} }),
}));
vi.mock("@tauri-apps/plugin-opener", () => ({ openUrl: vi.fn() }));

const CHALLENGE_403_ERR = JSON.stringify({
  code: "challenge",
  messageZh: "需要完成站点验证",
  status: 403,
  retryable: true,
  isChallenge: true,
  isUnauthenticated: false,
});

it.each([true, false])("home only reuses an authenticated browser login (fresh=%s)", async fresh => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  clearTopicDetailCache();
  const paths: string[] = [];
  const user = { userId: 1, username: "reader" };
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") return {
      platform: "macos", isAuthorized: true, recentBrowserLoginMs: fresh ? 8000 : 0, state: { currentUser: user },
    };
    if (cmd === "discourse_call") {
      if (args?.op === "fetch_topic_feed") {
        paths.push("/latest.json");
        return { topics: [{ id: 10, title: "home", postsCount: 1 }], hasMore: false };
      }
      if (args?.op === "fetch_site_categories") {
        paths.push("/site.json");
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      if (args?.op === "fetch_public_user_profile" || args?.op === "fetch_user_card") {
        paths.push(`/u/${args.params?.username || "unknown"}.json`);
        return {};
      }
      if (args?.op === "fetch_current_session") {
        paths.push("/session/current.json");
        return {
          authenticated: true,
          currentUser: {
            id: user.userId,
            username: user.username,
            name: user.username,
            avatarTemplate: "",
            trustLevel: 2,
          },
        };
      }
      return {};
    }
    if (cmd === "site_request") {
      const path = new URL(args.url).pathname;
      paths.push(path);
      const body = path === "/session/current.json" ? { current_user: user } : {};
      return { status: 200, body: JSON.stringify(body) };
    }
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(paths).toContain("/latest.json");
    await act(async () => listeners.get("lindo://state-updated")!({ payload: null }));
    expect(paths.filter(p => p === "/session/current.json")).toHaveLength(fresh ? 0 : 1);
    expect(paths.filter(p => p === "/site.json" || p.startsWith("/u/"))).toEqual([]);
  } finally {
    await act(async () => root.unmount());
    node.remove();
    vi.unstubAllGlobals();
  }
});

it("home and profile never try a different endpoint after a challenge", async () => {
  clearTopicDetailCache();
  const ops: string[] = [];
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd !== "discourse_call") return {};
    ops.push(String(args?.op || ""));
    throw JSON.stringify({
      code: "rate_limited",
      messageZh: "请求过于频繁，请稍后重试",
      status: 429,
      retryable: true,
      isChallenge: true,
      isChallenge429: true,
      isUnauthenticated: false,
    });
  });
  await fetchSiteCategories();
  await expect(fetchPublicUserProfile("alpha")).rejects.toMatchObject({ status: 429 });
  expect(ops).toEqual(["fetch_site_categories", "fetch_public_user_profile"]);
});

it.each(["sidebar", "corner-pill", "automatic", "reconnect-sidebar"])(
  "%s passive verification dismisses the shield while staying in Settings without a proactive Settings row",
  async entry => {
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    const originalInnerWidth = window.innerWidth;
    if (entry === "corner-pill") {
      Object.defineProperty(window, "innerWidth", { value: 720, configurable: true, writable: true });
    } else {
      Object.defineProperty(window, "innerWidth", { value: 1280, configurable: true, writable: true });
    }
    let finish!: (ready: boolean) => void;
    const pending = new Promise<boolean>(resolve => { finish = resolve; });
    invoke.mockReset().mockImplementation(async (cmd: string) => {
      if (cmd === "bootstrap_state") return { platform: "macos", isAuthorized: false, state: { expiredUsername: "tester" } };
      if (cmd === "site_verify") return pending;
      if (cmd === "site_request") return { status: 200, body: "{}" };
      return {};
    });
    vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
    const node = document.body.appendChild(document.createElement("div"));
    const root = createRoot(node);
    const button = (label: string) => [...node.querySelectorAll("button")].find(el => el.textContent?.includes(label));
    const shield = () => node.querySelector<HTMLButtonElement>('[data-testid="siderail-shield-verify"]');
    const reconnect = () => node.querySelector<HTMLButtonElement>('[data-testid="siderail-reconnect"]');
    const delayed = entry === "reconnect-sidebar";
    const automatic = entry === "automatic" || delayed;
    async function event(name: string, payload: unknown) {
      const listener = listeners.get("lindo://" + name);
      expect(listener).toBeDefined();
      await act(async () => listener!({ payload }));
    }
    try {
      await act(async () => root.render(React.createElement(App)));
      expect(button("我的")).toBeDefined();
      await act(async () => button("我的")!.click());
      // Settings must never render proactive manual "站点安全验证" row in idle state
      expect(button("站点安全验证")).toBeUndefined();

      await event("cf-attention-needed", true);
      // Settings still omits proactive manual row even when attention is needed; passive entrypoints take over
      expect(button("站点安全验证")).toBeUndefined();
      expect(shield()).toBeTruthy();
      if (entry === "corner-pill") {
        expect(button("连接需安全确认 · 去验证")).toBeDefined();
      }
      if (!automatic) {
        const trigger = entry === "sidebar" ? shield() : button("连接需安全确认 · 去验证");
        expect(trigger).toBeTruthy();
        await act(async () => trigger!.click());
        expect(invoke).toHaveBeenCalledWith("site_verify", expect.objectContaining({ manual: true, forceRefresh: false }));
      }
      if (automatic) {
        await event("verify-pill", { round: 7, stage: "checking", visible: true });
        await event("verify-pill", { round: 7, stage: "panel", visible: false });
      }
      await event("verify-pill", { round: 7, stage: "recovering", visible: false });
      await event("cf-attention-needed", true);
      expect(shield()).toBeNull();
      expect(button("站点安全验证")).toBeUndefined();
      expect(invoke.mock.calls.filter(([cmd]) => cmd === "site_verify")).toHaveLength(automatic ? 0 : 1);
      if (delayed) {
        await event("verify-pill", { round: 7, stage: "unavailable", visible: false });
        await event("cf-attention-needed", true);
        expect(shield()).toBeNull();
        expect(button("站点安全验证")).toBeUndefined();
        expect(reconnect()?.getAttribute("aria-label")).toBe("重试论坛连接");
        expect(invoke.mock.calls.filter(([cmd]) => cmd === "site_verify")).toHaveLength(0);
        await act(async () => { reconnect()!.click(); reconnect()!.click(); });
        expect(invoke.mock.calls.filter(([cmd]) => cmd === "site_verify")).toHaveLength(1);
        expect(invoke).toHaveBeenCalledWith("site_verify", expect.objectContaining({ manual: true, forceRefresh: false }));
        await event("verify-pill", { round: 7, stage: "recovering", visible: false });
      }
      await event("verify-pill", { round: 7, stage: "done", visible: false });
      await event("verified", undefined);
      await act(async () => finish(true));
      expect(shield()).toBeNull();
      expect(reconnect()).toBeNull();
      expect(button("站点安全验证")).toBeUndefined();
      if (entry !== "automatic") {
        expect(node.textContent).toContain("站点验证已完成");
      }
    } finally {
      Object.defineProperty(window, "innerWidth", { value: originalInnerWidth, configurable: true, writable: true });
      await act(async () => { finish(false); root.unmount(); });
      node.remove();
      vi.unstubAllGlobals();
    }
  },
);

it.each([
  { outcome: "confirmed", closed: true, status: 200, expectReads: 2 },
  { outcome: "cancelled", closed: false, status: 200, expectReads: 1 },
  { outcome: "still challenged", closed: true, status: 403, expectReads: 2 },
  { outcome: "server rate limit", closed: true, status: 429, expectReads: 2 },
  { outcome: "also receives a native ready event", closed: true, status: 200, expectReads: 2 },
  { outcome: "confirmed in Messages", fromMessages: true, closed: true, status: 200, expectReads: 2 },
  { outcome: "cancelled in Messages", fromMessages: true, closed: false, status: 200, expectReads: 1 },
  { outcome: "confirmed in Messages but Home is challenged again", fromMessages: true, closed: true, status: 403, expectReads: 2 },
])("restores the blocked Mac home feed after the site window is $outcome", async scenario => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  clearTopicDetailCache();
  let reads = 0;
  let confirmed = false;
  let finish!: (value: boolean) => void;
  const confirmation = new Promise<boolean>(resolve => { finish = resolve; });
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") return { platform: "macos", isAuthorized: true, state: { currentUser: { id: 1, username: "reader" } } };
    if (cmd === "site_verify") return confirmation;
    if (cmd === "discourse_call") {
      if (args?.op === "fetch_notifications_page") {
        if (scenario.fromMessages && !confirmed) throw CHALLENGE_403_ERR;
        return { items: [], nextPageUrl: null, avatarWarmups: [] };
      }
      if (args?.op === "fetch_topic_feed") {
        const status = ++reads === 1 ? 403 : scenario.status;
        if (status === 200) {
          return { topics: [{ id: 77, title: "关窗后可读的话题", postsCount: 1 }], hasMore: false };
        }
        if (status === 429) {
          throw JSON.stringify({
            code: "rate_limited",
            messageZh: "请稍后重试",
            status: 429,
            retryable: true,
            isChallenge: false,
            isUnauthenticated: false,
            rawError: "请稍后重试",
          });
        }
        throw CHALLENGE_403_ERR;
      }
      if (args?.op === "fetch_site_categories") {
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const switchTab = async (label: string) => {
    const tab = [...node.querySelectorAll("aside button")].find(el => el.textContent === label);
    expect(tab).toBeDefined();
    await act(async () => (tab as HTMLButtonElement).click());
  };
  try {
    await act(async () => root.render(React.createElement(App)));
    if (scenario.fromMessages) await switchTab("消息");
    const verify = [...node.querySelectorAll("button")].find(el => el.textContent === "去验证");
    expect(verify).toBeDefined();
    await act(async () => verify!.click());
    if (scenario.outcome.startsWith("also") || (scenario.fromMessages && scenario.closed)) {
      await act(async () => listeners.get("lindo://verified")!({payload:{refreshBlocked:true}}));
    }
    confirmed = scenario.closed;
    await act(async () => finish(confirmed));
    if (scenario.fromMessages) {
      expect(reads).toBe(1);
      await switchTab("首页");
      expect(reads).toBe(scenario.expectReads);
      await switchTab("消息");
      await switchTab("首页");
    }
    expect(reads).toBe(scenario.expectReads);
    expect(invoke.mock.calls.filter(([cmd]) => cmd === "site_verify")).toHaveLength(1);
    if (scenario.closed && scenario.status === 200) {
      expect(node.textContent).toContain("关窗后可读的话题");
      expect(node.textContent).not.toContain("需要完成站点验证");
    } else if (scenario.status === 429) {
      expect(node.textContent).toContain("请稍后重试");
    } else {
      expect(node.textContent).toContain("需要完成站点验证");
    }
  } finally {
    await act(async () => root.unmount());
    node.remove();
    clearTopicDetailCache();
    vi.unstubAllGlobals();
  }
});

it("offers re-login before a topic challenge while the saved account is still present", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") return {
      platform: "macos", isAuthorized: true, state: { currentUser: { username: "reader" } },
    };
    if (cmd === "discourse_call" && args?.op === "fetch_current_session") {
      listeners.get("lindo://session-login-hint")!({ payload: { username: "reader", needed: true } });
      return { authenticated: false, currentUser: null };
    }
    if (cmd === "site_request") {
      if (args.url.endsWith("/session/current.json")) {
        listeners.get("lindo://session-login-hint")!({ payload: { username: "reader", needed: true } });
        return { status: 404, body: "", diag: { contentType: "text/plain; charset=utf-8" } };
      }
      return { status: 200, body: "{}" };
    }
    return false;
  });
  const host = document.body.appendChild(document.createElement("div"));
  const root = createRoot(host);
  const button = (label: string) => Array.from(host.querySelectorAll("button")).find(b => b.textContent === label);
  const hint = async (needed: boolean, username = "reader") => {
    await act(async () => listeners.get("lindo://session-login-hint")!({ payload: { username, needed } }));
  };
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(button("重新登录")).toBeDefined();
    await act(async () => listeners.get("lindo://cf-attention-needed")!({ payload: true }));
    expect(host.querySelector('[data-testid="siderail-shield-verify"]')).toBeNull();
    await hint(false, "another-account");
    expect(button("重新登录")).toBeDefined();
    await act(async () => host.querySelector<HTMLButtonElement>('[aria-label="关闭登录提醒"]')!.click());
    await hint(true);
    expect(button("重新登录")).toBeUndefined();
    expect(host.querySelector('[data-testid="siderail-shield-verify"]')).toBeTruthy();
    await hint(false);
    await hint(true);
    await act(async () => button("重新登录")!.click());
    expect(button("系统浏览器授权")).toBeDefined();
    expect(button("稍后再说")).toBeDefined();
    await act(async () => button("使用 Linuxdo 登录")!.click());
    const windows = invoke.mock.calls.filter(([cmd]) => cmd === "site_verify");
    expect(windows).toHaveLength(1);
    expect(windows[0][1]).toMatchObject({ login: true });
    expect(invoke.mock.calls.some(([cmd]) => cmd === "logout_account" || cmd === "clear_expired_notice")).toBe(false);
    await hint(false);
    expect(button("重新登录")).toBeUndefined();
  } finally {
    await act(async () => root.unmount());
    host.remove();
    vi.unstubAllGlobals();
  }
});

it("shows the existing re-login action when a security window confirms an expired account", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  let expired = false;
  let closeWindow!: (value: boolean) => void;
  const windowResult = new Promise<boolean>(resolve => { closeWindow = resolve; });
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") return {
      platform: "macos", isAuthorized: !expired,
      state: expired ? { expiredUsername: "reader" } : { currentUser: { username: "reader" } },
    };
    if (cmd === "site_verify") return windowResult;
    if (cmd === "discourse_call" && args?.op === "fetch_current_session") {
      return { authenticated: false, currentUser: null };
    }
    if (cmd === "site_request") {
      if (args.url.includes("/session/current.json")) return { status: 404, body: "" };
      return { status: 200, body: "{}" };
    }
    return {};
  });
  const host = document.body.appendChild(document.createElement("div"));
  const root = createRoot(host);
  try {
    await act(async () => root.render(React.createElement(App)));
    await act(async () => listeners.get("lindo://cf-attention-needed")!({ payload: true }));
    const shield = host.querySelector<HTMLButtonElement>('[data-testid="siderail-shield-verify"]');
    expect(shield).toBeTruthy();
    await act(async () => shield!.click());
    expired = true;
    await act(async () => {
      listeners.get("lindo://cf-attention-needed")!({ payload: false });
      listeners.get("lindo://state-updated")!({ payload: null });
      closeWindow(false);
    });
    expect(host.textContent).toContain("@reader 登录已过期");
    expect([...host.querySelectorAll("button")].some(el => el.textContent === "重新登录")).toBe(true);
    expect(host.querySelector('[data-testid="siderail-shield-verify"]')).toBeNull();
    expect(invoke.mock.calls.filter(([cmd]) => cmd === "site_verify")).toHaveLength(1);
  } finally {
    await act(async () => root.unmount());
    host.remove();
    vi.unstubAllGlobals();
  }
});

it("renders restrained dismissible reading-sync verify pill on reading-sync-verify-needed without SideRail shield", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  Object.defineProperty(window, "innerWidth", { value: 1280, configurable: true, writable: true });
  const calledCmds: Array<{ cmd: string; args?: any }> = [];
  invoke.mockReset().mockImplementation(async (cmd: string, args?: any) => {
    calledCmds.push({ cmd, args });
    if (cmd === "bootstrap_state") {
      return {
        platform: "macos",
        isAuthorized: true,
        state: { currentUser: { id: 1, username: "reader", name: "Reader", trustLevel: 2 } },
      };
    }
    if (cmd === "site_verify") return true;
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });
  const host = document.body.appendChild(document.createElement("div"));
  const root = createRoot(host);
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(host.querySelector('[data-testid="siderail-shield-verify"]')).toBeNull();
    await act(async () => listeners.get("lindo://reading-sync-verify-needed")!({ payload: true }));
    expect(host.querySelector('[data-testid="siderail-shield-verify"]')).toBeNull();
    const pill = host.querySelector('[data-testid="reading-sync-verify-pill"]');
    expect(pill).not.toBeNull();
    expect(pill?.textContent).toContain("阅读进度同步需验证 · 去验证");
    const dismissBtn = host.querySelector<HTMLButtonElement>('[data-testid="reading-sync-verify-dismiss"]');
    expect(dismissBtn).not.toBeNull();
    await act(async () => dismissBtn!.click());
    expect(host.querySelector('[data-testid="reading-sync-verify-pill"]')).toBeNull();
    expect(calledCmds.some((c) => c.cmd === "dismiss_reading_sync_verify_hint")).toBe(true);
  } finally {
    await act(async () => root.unmount());
    host.remove();
    vi.unstubAllGlobals();
  }
});

it("ignores old attention while reconnecting and accepts a new verification round", () => {
  const recovering = verificationStatus(initialVerificationStatus, {
    type: "progress", event: { round: 7, stage: "recovering", visible: false },
  });
  const offline = verificationStatus(recovering, {
    type: "progress", event: { round: 7, stage: "unavailable", visible: false },
  });
  expect(offline.attentionNeeded).toBe(false);
  expect(verificationStatus(offline, {
    type: "progress", event: { round: 6, stage: "panel", visible: true },
  })).toEqual(offline);
  expect(verificationStatus(offline, { type: "attention", needed: true })).toEqual(offline);
  const next = verificationStatus(offline, {
    type: "progress", event: { round: 8, stage: "checking", visible: true },
  });
  expect(verificationStatus(next, { type: "attention", needed: true }).attentionNeeded).toBe(true);
});

it("keeps locally skipped polls out of network counts and visible reader recovery", async () => {
  const request = () => siteRequest("https://linux.do/t/799/posts.json", "GET", undefined,
    { "Discourse-Background": "true" }, { silentDiag: true });
  const epoch = currentRecoveryEpoch();
  const clock = vi.spyOn(Date, "now").mockReturnValue(Date.now());
  try {
    const before = formatLast10sApiTraffic();
    invoke.mockReset()
      .mockResolvedValueOnce({ status: 403, isChallenge: true, body: "", diag: { localCooldown: true } })
      .mockResolvedValueOnce({ status: 429, body: '{"localCooldown":true}', diag: { localCooldown: true } })
      .mockResolvedValueOnce({ status: 429, body: '{"localCooldown":true,"extras":{"wait_seconds":8.17}}' });
    await request();
    await request();
    expect(formatLast10sApiTraffic()).toEqual(before);
    expect(currentRecoveryEpoch()).toBe(epoch);
    await request();
    expect(formatLast10sApiTraffic()).toContain("->429");
    expect(currentRecoveryEpoch()).toBe(epoch + 1);
  } finally {
    clock.mockRestore();
  }
});

it("reports unavailable reads as waiting for connection and never opens verification on their behalf", async () => {
  invoke.mockReset().mockRejectedValue("论坛连接尚未恢复");
  await expect(siteRequest("https://linux.do/latest.json")).rejects.toMatchObject({
    message: "论坛连接尚未恢复", retryReadAfterVerification: true, isVerification: false,
  });
  expect(invoke.mock.calls.map(([cmd]) => cmd)).toEqual(["site_request"]);
});

it.each(["topic", "reply"])("returns the %s submission to the author after verification without posting twice", async type => {
  const text = "回复内容保留在编辑器里";
  const submit = () => type === "topic"
    ? publishTopic({ title: "讨论", raw: text, categoryId: 4, tags: [] })
    : publishReply({ topicId: 482293, raw: text, replyToPostNumber: 2 });
  invoke.mockReset().mockRejectedValueOnce(
    JSON.stringify({
      code: "transport_error",
      messageZh: "论坛连接已恢复，请确认后重新提交",
      status: 0,
      retryable: false,
      isChallenge: false,
      isUnauthenticated: false,
      rawError: "论坛连接已恢复，请确认后重新提交",
    })
  );
  await expect(submit()).rejects.toThrow("请确认后重新提交");
  expect(invoke.mock.calls).toHaveLength(1);
  expect(invoke).toHaveBeenCalledWith("discourse_call", expect.objectContaining({
    op: type === "topic" ? "create_topic" : "create_reply",
    params: expect.objectContaining({ raw: text }),
  }));
  invoke.mockResolvedValueOnce({ enqueued: true, topicId: 0, post: null });
  await expect(submit()).resolves.toMatchObject({ pendingReview: true });
  expect(invoke.mock.calls).toHaveLength(2);
});

it("narrow window returns from a message topic back to Messages without resetting its sub-tab", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  const originalInnerWidth = window.innerWidth;
  Object.defineProperty(window, "innerWidth", { value: 720, configurable: true, writable: true });
  clearTopicDetailCache();

  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") {
      return { platform: "macos", isAuthorized: true, state: { currentUser: { id: 1, username: "reader" } } };
    }
    if (cmd === "discourse_call") {
      const p = args?.params ?? {};
      if (args?.op === "fetch_topic_feed") {
        return { topics: [{ id: 10, title: "首页热门帖子", postsCount: 1 }], hasMore: false };
      }
      if (args?.op === "fetch_notifications_page") {
        return {
          items: [
            {
              id: 501,
              notificationType: 2,
              read: false,
              topicId: 909,
              postNumber: 2,
              title: "消息来源验证帖",
              actorUsername: "bob",
            },
          ],
          nextPageUrl: null,
          avatarWarmups: [],
        };
      }
      if (args?.op === "fetch_private_messages") {
        return {
          topics: [
            {
              id: 991,
              title: "私信来源对话",
              slug: "pm-origin",
              postsCount: 2,
              highestPostNumber: 1,
              originalPoster: { id: 2, username: "bob", name: "Bob", avatarTemplate: "" },
              participantAvatars: [{ id: 2, username: "bob", name: "Bob", avatarTemplate: "" }],
            },
          ],
          hasMore: false,
          moreTopicsUrl: null,
          perPage: 30,
          page: 0,
        };
      }
      if (args?.op === "fetch_topic_detail" && Number(p.topicId) === 991) {
        return {
          id: 991,
          title: "私信来源对话",
          slug: "pm-origin",
          archetype: "private_message",
          postsCount: 1,
          stream: [1001],
          posts: [
            {
              id: 1001,
              topicId: 991,
              postNumber: 1,
              username: "bob",
              cooked: "<p>私信正文内容</p>",
              createdAt: "2026-12-05T10:00:00Z",
            },
          ],
        };
      }
      if (args?.op === "fetch_site_categories") {
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });

  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const buttonContaining = (label: string) =>
    [...node.querySelectorAll("button")].find((el) => el.textContent?.includes(label));

  try {
    await act(async () => root.render(React.createElement(App)));
    const messagesTab = buttonContaining("消息");
    expect(messagesTab).toBeDefined();
    await act(async () => messagesTab!.click());

    // Switch to 私信 sub-tab inside MessagesView
    const pmSubTab = buttonContaining("私信");
    expect(pmSubTab).toBeDefined();
    await act(async () => pmSubTab!.click());
    expect(node.textContent).toContain("私信来源对话");

    // Open the PM topic in narrow overlay reader
    const pmRow = buttonContaining("私信来源对话");
    expect(pmRow).toBeDefined();
    await act(async () => pmRow!.click());
    expect(node.textContent).toContain("私信正文内容");

    // Click Back in TopicReaderPane -> must return directly to Messages > 私信 (not HOME)
    const backBtn = node.querySelector<HTMLButtonElement>('button[aria-label="返回列表"]');
    expect(backBtn).toBeTruthy();
    await act(async () => backBtn!.click());
    expect(node.textContent).toContain("私信来源对话");
    expect(node.textContent).not.toContain("首页热门帖子");
  } finally {
    Object.defineProperty(window, "innerWidth", { value: originalInnerWidth, configurable: true, writable: true });
    await act(async () => root.unmount());
    node.remove();
    clearTopicDetailCache();
    vi.unstubAllGlobals();
  }
});

it("recovers DiscoverView hot topics and ProfileSettingsView sub-sheets after verification and drains pending reads", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  clearTopicDetailCache();
  resetNotificationReadState();

  let topReads = 0;
  let bookmarkReads = 0;
  let markReadCalls = 0;
  let verifyResolves = 0;

  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") {
      return { platform: "macos", isAuthorized: true, state: { currentUser: { id: 1, username: "reader" } } };
    }
    if (cmd === "site_verify") {
      verifyResolves += 1;
      // Match real Rust bridge.rs order: emit `lindo://verified` BEFORE returning `true`!
      listeners.get("lindo://verified")?.({ payload: { refreshBlocked: true } });
      await new Promise((r) => setTimeout(r, 5));
      return true;
    }
    if (cmd === "discourse_call") {
      const p = args?.params ?? {};
      if (args?.op === "mark_notifications_read") {
        markReadCalls += 1;
        if (markReadCalls === 1) throw CHALLENGE_403_ERR;
        return { ok: true, notificationId: p.notificationId ?? null };
      }
      if (args?.op === "fetch_topic_feed") {
        if (p.sort === "top") {
          topReads += 1;
          if (topReads === 1) throw CHALLENGE_403_ERR;
          return {
            topics: [{ id: 88, title: "验证恢复后的热门榜", postsCount: 5, views: 99 }],
            hasMore: false,
          };
        }
        return { topics: [], hasMore: false };
      }
      if (args?.op === "fetch_user_bookmarks") {
        bookmarkReads += 1;
        if (bookmarkReads === 1) throw CHALLENGE_403_ERR;
        return {
          bookmarks: [{ id: 1, topicId: 301, title: "恢复后的书签条目", postNumber: 1, linkedPostNumber: 1 }],
          hasMore: false,
        };
      }
      if (args?.op === "fetch_site_categories") {
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });

  // Queue a failed notification mark-read so handleTriggerVerify must drain it on completion.
  await markSingleNotificationRead(707);
  expect(markReadCalls).toBe(1);

  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const buttonContaining = (label: string) =>
    [...node.querySelectorAll("button")].find((el) => el.textContent?.includes(label));

  try {
    await act(async () => root.render(React.createElement(App)));

    // 1. DiscoverView shows 去验证 on 403 challenge and reloads after verification + drains mark-read
    await act(async () => buttonContaining("发现")!.click());
    expect(node.textContent).toContain("去验证");
    await act(async () => {
      buttonContaining("去验证")!.click();
      await new Promise((r) => setTimeout(r, 25));
    });
    expect(verifyResolves).toBe(1);
    expect(topReads).toBe(2);
    expect(markReadCalls).toBe(1); // Do not send the backlog with the visible read.
    await act(async () => { await new Promise((resolve) => setTimeout(resolve, 1300)); });
    expect(markReadCalls).toBe(2);
    expect(node.textContent).toContain("验证恢复后的热门榜");

    // 2. ProfileSettingsView bookmarks sub-sheet shows 去验证 on 403 challenge and recovers on verify
    await act(async () => buttonContaining("我的")!.click());
    expect(buttonContaining("站点安全验证")).toBeUndefined();
    await act(async () => buttonContaining("收藏")!.click());
    expect(node.textContent).toContain("去验证");
    await act(async () => {
      buttonContaining("去验证")!.click();
      await new Promise((r) => setTimeout(r, 25));
    });
    expect(verifyResolves).toBe(2);
    expect(bookmarkReads).toBe(2);
    expect(node.textContent).toContain("恢复后的书签条目");
  } finally {
    await act(async () => root.unmount());
    node.remove();
    clearTopicDetailCache();
    resetNotificationReadState();
    vi.unstubAllGlobals();
  }
});

it("narrow window DISCOVER reader subscribes to MessageBus and handles Cmd+[ back shortcut", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  const originalInnerWidth = window.innerWidth;
  Object.defineProperty(window, "innerWidth", { value: 720, configurable: true, writable: true });
  clearTopicDetailCache();

  const subscribeSpy = vi.spyOn(discourseMessageBus, "subscribe");

  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") {
      return { platform: "macos", isAuthorized: true, state: { currentUser: { id: 1, username: "reader" } } };
    }
    if (cmd === "discourse_call") {
      const p = args?.params ?? {};
      if (args?.op === "fetch_topic_feed" && p.sort === "top") {
        return { topics: [{ id: 456, title: "发现页窄窗话题", postsCount: 1, views: 10 }], hasMore: false };
      }
      if (args?.op === "fetch_topic_feed") {
        return { topics: [], hasMore: false };
      }
      if (args?.op === "fetch_topic_detail" && Number(p.topicId) === 456) {
        return {
          id: 456,
          title: "发现页窄窗话题",
          slug: "discover-narrow",
          postsCount: 1,
          stream: [5001],
          posts: [
            {
              id: 5001,
              topicId: 456,
              postNumber: 1,
              username: "alice",
              cooked: "<p>窄窗正文内容</p>",
              createdAt: "2026-12-06T00:00:00Z",
            },
          ],
        };
      }
      if (args?.op === "fetch_site_categories") {
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });

  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const buttonContaining = (label: string) =>
    [...node.querySelectorAll("button")].find((el) => el.textContent?.includes(label));

  try {
    await act(async () => root.render(React.createElement(App)));
    await act(async () => buttonContaining("发现")!.click());
    expect(node.textContent).toContain("发现页窄窗话题");

    // Open topic from Discover in narrow overlay
    await act(async () => buttonContaining("发现页窄窗话题")!.click());
    expect(node.textContent).toContain("窄窗正文内容");
    expect(subscribeSpy).toHaveBeenCalledWith("/topic/456", expect.any(Function));

    // Cmd+[ closes narrow reader overlay back to Discover
    await act(async () => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "[", metaKey: true, bubbles: true }));
    });
    expect(node.textContent).not.toContain("窄窗正文内容");
    expect(node.textContent).toContain("热门话题");
  } finally {
    subscribeSpy.mockRestore();
    Object.defineProperty(window, "innerWidth", { value: originalInnerWidth, configurable: true, writable: true });
    await act(async () => root.unmount());
    node.remove();
    clearTopicDetailCache();
    vi.unstubAllGlobals();
  }
});

it("ProfileSettingsView keeps activityError and bookmarksError visible with verify/retry when list has <25 items and !hasMore", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  let activityCalls = 0;
  let bookmarkCalls = 0;
  const onTriggerVerify = vi.fn();

  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "discourse_call") {
      const p = args?.params ?? {};
      if (args?.op === "fetch_user_follow_list") {
        if (p.followers) throw CHALLENGE_403_ERR;
        return {
          users: [{ username: "friend1", displayName: "已关注好友", avatarTemplate: "", trustLevel: 2, isFollowing: true }],
        };
      }
      if (args?.op === "fetch_user_actions") {
        activityCalls += 1;
        // 1st call ("全部" filter): returns 1 item (< 25, so activityHasMore === false)
        if (activityCalls === 1) {
          return {
            items: [
              { id: 1010, topicId: 101, postNumber: 1, title: "已加载的动态条目", actionType: 4, createdAt: "2026-12-06T00:00:00Z" },
            ],
          };
        }
        // 2nd call (switching filter): hits 403 challenge while old list (<25 items) remains rendered
        if (activityCalls === 2) throw CHALLENGE_403_ERR;
        // 3rd call (after verification): recovers
        return {
          items: [
            { id: 2020, topicId: 202, postNumber: 2, title: "筛选恢复后的新动态", actionType: 5, createdAt: "2026-12-06T01:00:00Z" },
          ],
        };
      }
      if (args?.op === "fetch_user_bookmarks") {
        bookmarkCalls += 1;
        // 1st call: returns 1 item with hasMore=false
        if (bookmarkCalls === 1) {
          return {
            bookmarks: [{ id: 1, topicId: 301, title: "已有书签条目", postNumber: 1, linkedPostNumber: 1 }],
            hasMore: false,
          };
        }
        // 2nd call (re-entering bookmarks): hits 403 challenge while previous item stays rendered and !bookmarksHasMore
        throw CHALLENGE_403_ERR;
      }
      if (args?.op === "fetch_user_badges") {
        return {
          badges: [{ id: 10, name: "铜质初见徽章", description: "测试", badgeTypeId: 3, isEarned: true }],
          rawBadges: [],
          rawUserBadges: [],
        };
      }
      if (args?.op === "fetch_all_site_badges") {
        throw CHALLENGE_403_ERR;
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });

  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const baseProps = {
    isAuthorized: true,
    isDark: true,
    currentUser: {
      userId: 1,
      username: "reader",
      displayName: "Reader",
      avatarTemplate: "",
      trustLevel: 2,
    },
    savedAccounts: [],
    preferences: {} as any,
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
    cfAttentionNeeded: false,
    verifyActive: false,
    lastVerifiedAtMs: null as number | null,
    onTriggerVerify,
  };

  const buttonContaining = (label: string) =>
    [...node.querySelectorAll("button")].find((el) => el.textContent?.includes(label));

  try {
    await act(async () => root.render(React.createElement(ProfileSettingsView, baseProps)));

    // Open 活动 -> loads 1 item (<25 -> !activityHasMore)
    await act(async () => buttonContaining("活动")!.click());
    expect(node.textContent).toContain("已加载的动态条目");

    // Settings stays mounted behind the sheet and also has controls containing “回复”.
    const repliesTab = [...node.querySelectorAll("button")].find(
      (el) => el.textContent?.trim() === "我的回复"
    );
    expect(repliesTab).toBeDefined();
    await act(async () => repliesTab!.click());
    expect(activityCalls).toBe(2);
    expect(baseProps.onUpdatePreferences).not.toHaveBeenCalled();
    expect(node.textContent).toContain("已加载的动态条目");
    const verifyBtn = buttonContaining("去验证");
    const retryBtn = buttonContaining("重试");
    expect(verifyBtn).toBeDefined();
    expect(retryBtn).toBeDefined();
    await act(async () => verifyBtn!.click());
    expect(onTriggerVerify).toHaveBeenCalledTimes(1);

    // Verification completes -> auto-reloads activity filter
    await act(async () =>
      root.render(React.createElement(ProfileSettingsView, { ...baseProps, lastVerifiedAtMs: 1001 }))
    );
    expect(activityCalls).toBe(3);
    expect(node.textContent).toContain("筛选恢复后的新动态");

    // Close 活动 and open 收藏 -> loads 1 bookmark (!bookmarksHasMore), close and re-open -> fails with 403 while item stays rendered
    const closeSubSheetBtn = () => node.querySelector<HTMLButtonElement>('button[aria-label="关闭"]');
    await act(async () => closeSubSheetBtn()!.click());
    await act(async () => buttonContaining("收藏")!.click());
    expect(node.textContent).toContain("已有书签条目");
    await act(async () => closeSubSheetBtn()!.click());
    await act(async () => buttonContaining("收藏")!.click());
    expect(node.textContent).toContain("已有书签条目");
    expect(buttonContaining("去验证")).toBeDefined();
    expect(buttonContaining("重试")).toBeDefined();

    // Close 收藏, expand 账号与社区 accordion, and open 关注 -> loads 1 following user, switch to 我的粉丝 -> fails with 403 and exposes verify/retry
    await act(async () => closeSubSheetBtn()!.click());
    await act(async () => node.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-account"]')!.click());
    await act(async () => buttonContaining("关注")!.click());
    expect(node.textContent).toContain("已关注好友");
    const followersTabBtn = [...node.querySelectorAll("button")].find(
      (el) => el.textContent?.trim() === "我的粉丝"
    );
    expect(followersTabBtn).toBeDefined();
    await act(async () => followersTabBtn!.click());
    expect(buttonContaining("去验证")).toBeDefined();
    expect(buttonContaining("重试")).toBeDefined();

    // Close 关注, return to L1 profile, and open 徽章 via the two-row badge summary pill -> loads 1 bronze badge, filter by 金质 (filteredBadges.length === 0),
    // switch to 全站徽章 -> fails with 403 -> badgesError banner with verify/retry must STILL render!
    await act(async () => closeSubSheetBtn()!.click());
    await act(async () => node.querySelector<HTMLButtonElement>('[data-testid="settings-subpage-back"]')!.click());
    await act(async () => node.querySelector<HTMLButtonElement>('[data-testid="profile-badges-all-btn"]')!.click());
    expect(node.textContent).toContain("铜质初见徽章");
    const goldTierBtn = [...node.querySelectorAll("button")].find(
      (el) => el.textContent?.trim() === "金"
    );
    expect(goldTierBtn).toBeDefined();
    await act(async () => goldTierBtn!.click());
    expect(node.textContent).toContain("暂无匹配的徽章数据");
    const siteBadgesTabBtn = [...node.querySelectorAll("button")].find(
      (el) => el.textContent?.trim() === "全站徽章"
    );
    expect(siteBadgesTabBtn).toBeDefined();
    await act(async () => siteBadgesTabBtn!.click());
    expect(buttonContaining("去验证")).toBeDefined();
    expect(buttonContaining("重试")).toBeDefined();
  } finally {
    await act(async () => root.unmount());
    node.remove();
    vi.unstubAllGlobals();
  }
});

it("GlobalSearchModal, PublicUserCardModal, and SiteBadgesModal offer verify/retry actions and auto-recover on lastVerifiedAtMs", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  let searchCalls = 0;
  let profileCalls = 0;
  let badgesCalls = 0;
  const onTriggerVerify = vi.fn();

  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "discourse_call") {
      const p = args?.params ?? {};
      if (args?.op === "fetch_user_follow_list") {
        if (p.followers) throw CHALLENGE_403_ERR;
        return {
          users: [{ username: "friend1", displayName: "已关注好友", avatarTemplate: "", trustLevel: 2, isFollowing: true }],
        };
      }
      if (args?.op === "search_community") {
        searchCalls += 1;
        if (searchCalls === 1) throw CHALLENGE_403_ERR;
        return {
          posts: [
            {
              id: "1",
              topicId: 901,
              postNumber: 1,
              title: "搜索恢复后的话题",
              username: "bob",
              blurb: "搜索命中摘要",
              createdAt: "2026-12-06T00:00:00Z",
              postsCount: 3,
              likeCount: 2,
            },
          ],
          topics: [],
          users: [],
          tags: [],
          hasMore: false,
        };
      }
      if (args?.op === "fetch_public_user_profile" && p.username === "targetuser") {
        profileCalls += 1;
        if (profileCalls === 1) throw CHALLENGE_403_ERR;
        return {
          id: 42,
          username: "targetuser",
          displayName: "恢复后的用户",
          trustLevel: 3,
          avatarTemplate: "",
          badges: [],
        };
      }
      if (args?.op === "fetch_user_actions") {
        return { items: [], rawActions: [] };
      }
      if (args?.op === "fetch_all_site_badges") {
        badgesCalls += 1;
        if (badgesCalls === 1) throw CHALLENGE_403_ERR;
        return {
          badges: [{ id: 7, name: "恢复后的徽章", description: "站点验证恢复测试", badgeTypeId: 1, isEarned: false }],
          rawBadges: [],
        };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });

  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const buttonContaining = (label: string) =>
    [...node.querySelectorAll("button")].find((el) => el.textContent?.includes(label));

  try {
    // 1. SiteBadgesModal: shows 去验证 + 重试 on 403 and recovers when lastVerifiedAtMs advances
    await act(async () =>
      root.render(
        React.createElement(SiteBadgesModal, {
          lastVerifiedAtMs: null,
          onTriggerVerify,
          onInspectBadge: vi.fn(),
          onClose: vi.fn(),
        })
      )
    );
    expect(buttonContaining("去验证")).toBeDefined();
    expect(buttonContaining("重试")).toBeDefined();
    await act(async () => buttonContaining("去验证")!.click());
    expect(onTriggerVerify).toHaveBeenCalledTimes(1);
    await act(async () =>
      root.render(
        React.createElement(SiteBadgesModal, {
          lastVerifiedAtMs: 2001,
          onTriggerVerify,
          onInspectBadge: vi.fn(),
          onClose: vi.fn(),
        })
      )
    );
    expect(badgesCalls).toBe(2);
    expect(node.textContent).toContain("恢复后的徽章");

    // 2. PublicUserCardModal: shows 去验证 + 重试 on 403 and recovers when lastVerifiedAtMs advances
    await act(async () =>
      root.render(
        React.createElement(PublicUserCardModal, {
          username: "targetuser",
          isAuthorized: true,
          currentUsername: "reader",
          lastVerifiedAtMs: 2001,
          onTriggerVerify,
          onStartPm: vi.fn(),
          onOpenTopic: vi.fn(),
          onClose: vi.fn(),
        })
      )
    );
    expect(buttonContaining("去验证")).toBeDefined();
    expect(buttonContaining("重试")).toBeDefined();
    await act(async () => buttonContaining("去验证")!.click());
    expect(onTriggerVerify).toHaveBeenCalledTimes(2);
    await act(async () =>
      root.render(
        React.createElement(PublicUserCardModal, {
          username: "targetuser",
          isAuthorized: true,
          currentUsername: "reader",
          lastVerifiedAtMs: 2002,
          onTriggerVerify,
          onStartPm: vi.fn(),
          onOpenTopic: vi.fn(),
          onClose: vi.fn(),
        })
      )
    );
    expect(profileCalls).toBe(2);
    expect(node.textContent).toContain("恢复后的用户");

    // 3. GlobalSearchModal: shows 去验证 + 重试 on 403 and recovers when lastVerifiedAtMs advances
    await act(async () =>
      root.render(
        React.createElement(GlobalSearchModal, {
          categories: [],
          lastVerifiedAtMs: 2002,
          onTriggerVerify,
          onSelectHit: vi.fn(),
          onClose: vi.fn(),
        })
      )
    );
    // Click hot search keyword "Claude" (triggers immediate search with 0ms delay)
    await act(async () => buttonContaining("Claude")!.click());
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(searchCalls).toBe(1);
    expect(buttonContaining("去验证")).toBeDefined();
    expect(buttonContaining("重试")).toBeDefined();
    await act(async () => buttonContaining("去验证")!.click());
    expect(onTriggerVerify).toHaveBeenCalledTimes(3);
    await act(async () =>
      root.render(
        React.createElement(GlobalSearchModal, {
          categories: [],
          lastVerifiedAtMs: 2003,
          onTriggerVerify,
          onSelectHit: vi.fn(),
          onClose: vi.fn(),
        })
      )
    );
    await act(async () => {
      await new Promise((r) => setTimeout(r, 20));
    });
    expect(searchCalls).toBe(2);
    expect(node.textContent).toContain("搜索恢复后的话题");
  } finally {
    await act(async () => root.unmount());
    node.remove();
    vi.unstubAllGlobals();
  }
});

it("does not mount unsolicited challenge-loop guidance cards while diag report still includes chl429 & lastPassAge", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  invoke.mockReset().mockImplementation(async (cmd: string) => {
    if (cmd === "bootstrap_state") {
      return {
        platform: "macos",
        isAuthorized: true,
        state: {
          preferences: { echRoutingMode: "system_default" },
        },
      };
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(listeners.get("lindo://challenge-loop-hint")).toBeUndefined();
    expect(node.querySelector('[data-testid="challenge-loop-guidance"]')).toBeNull();

    // Diagnostics report still preserves chl429 and lastPassAge fields silently.
    const report = buildDiagReport("1.1.57", true, "ALL", {
      os: "macos",
      arch: "aarch64",
      originReady: true,
      verifying: false,
      bootstrapChallenged: false,
      cfAttentionNotified: false,
      hasCookieT: true,
      hasForumSession: true,
      hasCfClearance: true,
      savedAccountsCount: 1,
      rateLimitRemainMs: 0,
      fgChallengeRemainMs: 0,
      bgChallengeRemainMs: 0,
      mediaCooldownRemainMs: 0,
      challenge429Streak: 2,
      chl429RecentCount: 5,
      lastPassAgeSecs: 495,
      mediaCacheEntries: 0,
      mediaCacheBytes: 0,
    });
    expect(report).toContain("chl429=5");
    expect(report).toContain("lastPassAge=495s");
  } finally {
    await act(async () => root.unmount());
    node.remove();
    vi.unstubAllGlobals();
  }
});

it("keeps Discover rankings, scroll and reader on tab switches, and only re-fetches on refresh", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  vi.stubGlobal("innerWidth", 1360);
  clearTopicDetailCache();
  const calls: string[] = [];
  let resolveWeek!: (data: unknown) => void;
  let owner = "reader";
  const ranking = (title: string) => ({
    topics: [
      { id: 705, title: title + "一", postsCount: 1, views: 100 },
      { id: 706, title: title + "二", postsCount: 1, views: 120 },
    ],
    hasMore: false,
  });
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "bootstrap_state") return {
      platform: "macos", isAuthorized: true,
      state: { currentUser: { userId: owner === "reader" ? 1 : 2, username: owner }, preferences: { autoOpenFirstTopic: false } },
    };
    if (cmd === "discourse_call") {
      const p = args?.params ?? {};
      if (args?.op === "fetch_topic_feed") {
        if (p.sort === "top") {
          const period = String(p.topPeriod || "daily");
          calls.push(owner + "/" + period);
          if (period === "weekly" && calls.length === 2) return new Promise(resolve => { resolveWeek = resolve; });
          return ranking(owner + period + calls.length);
        }
        return { topics: [], hasMore: false };
      }
      if (args?.op === "fetch_topic_detail") {
        const id = Number(p.topicId);
        if (id === 705 || id === 706) {
          return {
            id,
            title: "话题" + id,
            postsCount: 1,
            stream: [id],
            posts: [{ id, topicId: id, postNumber: 1, username: "alice", cooked: "<p>榜单正文" + id + "</p>", createdAt: "2026-12-06T00:00:00Z" }],
          };
        }
      }
      if (args?.op === "fetch_site_categories") {
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  const scroll = () => node.querySelector<HTMLElement>("[data-discover-scroll]")!;
  const tap = async (text: string, selector = "aside button") => {
    const button = [...node.querySelectorAll<HTMLButtonElement>(selector)].find(el => el.textContent?.includes(text))!;
    await act(async () => button.click());
  };
  const hot = '[data-discover-section="hot-topics"] button';
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(calls).toEqual([]);
    await tap("发现");
    expect(scroll().textContent).toContain("readerdaily1一");
    // Even with auto-open off and no selected topic, the wide reader
    // can be opened explicitly without fetching or marking a topic read.
    await act(async () => node.querySelector<HTMLButtonElement>('[aria-label="展开右侧阅读栏"]')!.click());
    expect(node.querySelector('[data-pane="right"]')).toBeTruthy();
    await act(async () => node.querySelector<HTMLButtonElement>('[aria-label="收起右侧阅读栏"]')!.click());
    expect(node.querySelector('[data-pane="right"]')).toBeNull();
    scroll().scrollTop = 134;
    scroll().dispatchEvent(new Event("scroll"));
    await tap("首页");
    await tap("发现");
    expect(calls).toEqual(["reader/daily"]);
    expect(scroll().scrollTop).toBe(134);
    await tap("本周", hot);
    await tap("首页");
    await tap("发现");
    await act(async () => resolveWeek(ranking("本周热门")));
    expect(scroll().textContent).toContain("本周热门一");
    expect(calls).toEqual(["reader/daily", "reader/weekly"]);
    const list = scroll();
    await tap("本周热门一", hot);
    expect(scroll()).toBe(list);
    expect(node.querySelector('[data-pane="right"]')?.textContent).toContain("榜单正文705");
    await tap("本周热门二", hot);
    // App debounces rapid skimming for 165 ms before sending the next request.
    await act(async () => { await new Promise(resolve => setTimeout(resolve, 180)); });
    expect(scroll()).toBe(list);
    expect(node.querySelector('[data-pane="right"]')?.textContent).toContain("榜单正文706");
    expect(scroll().querySelector('[aria-current="true"]')?.textContent).toContain("本周热门二");
    for (const width of [720, 1360]) {
      vi.stubGlobal("innerWidth", width);
      await act(async () => { window.dispatchEvent(new Event("resize")); });
      expect(scroll()).toBe(list);
      expect(node.textContent).toContain("榜单正文706");
    }
    await act(async () => node.querySelector<HTMLButtonElement>('[aria-label="收起右侧阅读栏"]')!.click());
    expect(scroll()).toBe(list);
    expect(node.querySelector('[data-pane="right"]')).toBeNull();
    const reopen = node.querySelector<HTMLButtonElement>('[aria-label="展开右侧阅读栏"]')!;
    expect(reopen.style.color).toBe("var(--ink-secondary)");
    await act(async () => reopen.click());
    expect(scroll()).toBe(list);
    expect(node.querySelector('[data-pane="right"]')?.textContent).toContain("榜单正文706");
    expect(calls).toHaveLength(2);
    await tap("今日", hot);
    expect(scroll().textContent).toContain("readerdaily1一");
    await tap("本周", hot);
    expect(calls).toHaveLength(2);
    await act(async () => node.querySelector<HTMLButtonElement>('[title="刷新热门"]')!.click());
    expect(calls).toEqual(["reader/daily", "reader/weekly", "reader/weekly"]);
    expect(scroll().textContent).toContain("readerweekly3一");
    await tap("首页");
    owner = "other";
    await act(async () => listeners.get("lindo://state-updated")!({ payload: null }));
    await tap("发现");
    expect(scroll().textContent).toContain("otherdaily4一");
    expect(scroll().textContent).not.toContain("readerweekly");
  } finally {
    await act(async () => root.unmount());
    node.remove();
    clearTopicDetailCache();
    vi.unstubAllGlobals();
  }
});

it("retains a successful ranking on 429 and does not retry on remount or unrelated verification", async () => {
  const session = createDiscoverSession();
  const response = {
    topics: [{ id: 17, title: "上次成功的热门话题", postsCount: 1, views: 5 }],
    hasMore: false,
  };
  invoke.mockReset()
    .mockResolvedValueOnce(response)
    .mockRejectedValueOnce(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "请稍后重试",
        status: 429,
        retryable: true,
        isChallenge: false,
        isUnauthenticated: false,
        rateLimitedMs: 60000,
        rawError: "请稍后重试",
      })
    )
    .mockResolvedValueOnce(response);
  await session.load("daily", null);
  await session.load("daily", null, true);
  expect(session.read("daily")?.topics[0]?.id).toBe(17);
  expect(session.read("daily")?.error).toBeTruthy();
  await session.load("daily", null);
  await session.load("daily", 1000);
  expect(invoke).toHaveBeenCalledTimes(2);
  await session.load("daily", 1000, true);
  expect(invoke).toHaveBeenCalledTimes(3);
  expect(session.read("daily")?.error).toBeNull();
});

it("loads DiscoverView hot topics as foreground (waking idle-evicted bridge) and auto-retries an empty transient failure on re-entry", async () => {
  const session = createDiscoverSession();
  const seenParams: Array<Record<string, unknown>> = [];
  let attempt = 0;
  invoke.mockReset().mockImplementation(async (cmd: string, args) => {
    if (cmd === "discourse_call" && args?.op === "fetch_topic_feed") {
      seenParams.push((args?.params ?? {}) as Record<string, unknown>);
      attempt += 1;
      if (attempt === 1) {
        throw JSON.stringify({
          code: "transient",
          messageZh: "网络连接波动，请稍后重试",
          status: 503,
          retryable: true,
          isChallenge: false,
          isUnauthenticated: false,
          rawError: "transient_503",
        });
      }
      return {
        topics: [{ id: 901, title: "唤醒后恢复的热门话题", postsCount: 3, views: 42 }],
        hasMore: false,
      };
    }
    return {};
  });

  // First open hits transient 503 with empty topics; MUST dispatch as foreground (`background: false`)
  await session.load("daily", null);
  expect(seenParams.length).toBe(1);
  expect(seenParams[0]?.background).toBe(false);
  expect(session.read("daily")?.topics).toEqual([]);
  expect(session.read("daily")?.error?.isRateLimited).toBe(false);

  // Returning to Discover tab with empty topics & non-429 transient error auto-retries without stranding user
  await session.load("daily", null);
  expect(seenParams.length).toBe(2);
  expect(seenParams[1]?.background).toBe(false);
  expect(session.read("daily")?.error).toBeNull();
  expect(session.read("daily")?.topics[0]?.id).toBe(901);
});

it("rejects an HTTP 200 error envelope without losing a ranking and accepts an empty list", async () => {
  const session = createDiscoverSession();
  invoke.mockReset()
    .mockResolvedValueOnce({ topics: [{ id: 71, title: "旧榜单" }], hasMore: false })
    .mockRejectedValueOnce(
      JSON.stringify({
        code: "invalid_payload",
        messageZh: "upstream error",
        status: 200,
        retryable: false,
        isChallenge: false,
        isUnauthenticated: false,
        rawError: "upstream error",
      })
    )
    .mockResolvedValueOnce({ topics: [], hasMore: false });
  await session.load("daily", null);
  await session.load("daily", null, true);
  expect(session.read("daily")?.topics[0]?.id).toBe(71);
  expect(session.read("daily")?.error).toBeTruthy();
  await session.load("daily", null, true);
  expect(session.read("daily")?.topics).toEqual([]);
  expect(session.read("daily")?.error).toBeNull();
});

it("logs the actual preflight of a silent operation, keeping distinct 429 evidence", async () => {
  clearDiagEntries();
  let request = 0;
  invoke.mockReset().mockImplementation(async (cmd: string) => cmd === "site_request" ? {
    status: 429, body: "private_payload", rateLimitedMs: 8000, isChallenge: false,
    diag: { responseSource: "csrf", targetDispatched: false, cfRay: `edge-${++request}`, waitSource: "body" }
  } : undefined);
  for (let i = 0; i < 2; i++) {
    await siteRequest("https://linux.do/topics/timings?secret=private_query", "POST", {},
      { "Discourse-Background": "true" }, { silentDiag: true });
  }
  const entries = getDiagEntries();
  expect(entries.filter(e => e.status === 429)).toHaveLength(2);
  expect(entries[0]).toMatchObject({ method: "GET", path: "/session/csrf.json", tag: "RateLimit" });
  const report = buildDiagReport("test", true, "ALL");
  for (const text of ["edge-1", "edge-2", "source=csrf", "targetDispatched=false",
    "operation=POST /topics/timings", "waitSource=body", "waitHintMs=8000"]) expect(report).toContain(text);
  expect(report).not.toMatch(/private_query|private_payload|retry-after=|challengeSource=/);
  expect(formatLast10sApiTraffic()).toContain("GET /session/csrf.json->429");
  expect(formatLast10sApiTraffic()).not.toContain("POST /topics/timings");
});

it("exports upload 429 headers and route change without leaking filenames or response text", async () => {
  clearDiagEntries();
  invoke.mockReset().mockImplementation(async (cmd: string) => cmd === "site_upload" ? {
    status: 429, body: '{"errors":["secret_message"]}', rateLimitedMs: 9000, isChallenge: true,
    diag: { cfMitigated: "challenge", cfRay: "example-ray", rateLimitReset: "9", waitSource: "rate-limit-reset",
      responseSource: "target", targetDispatched: true, routeStart: "tun=0", routeEnd: "tun=1" }
  } : undefined);
  await expect(uploadMediaToSite("secret_file.png", "image/png", "YWJj")).rejects.toMatchObject({ status: 429 });
  const report = buildDiagReport("test", true, "ALL");
  for (const text of ["POST /uploads.json", "example-ray", "challengeSource=header", "rate-limit-reset=9",
    "waitSource=rate-limit-reset", "routeStart: tun=0", "routeEnd: tun=1", "targetDispatched=true"]) expect(report).toContain(text);
  expect(report).not.toMatch(/secret_message|secret_file|YWJj|retry-after=/);
  expect(formatLast10sApiTraffic()).toContain("POST /uploads.json->429");
});

it("keeps a local pause out of traffic and a client-only challenge out of raw headers", async () => {
  clearDiagEntries();
  invoke.mockReset().mockImplementation(async (cmd: string) => cmd === "site_request" ? {
    status: 429, body: "", diag: { responseSource: "local", targetDispatched: false, localCooldown: true }
  } : undefined);
  await siteRequest("https://linux.do/posts.json", "POST");
  expect(formatLast10sApiTraffic()).toBeNull();
  expect(getDiagEntries()[0].tag).toBe("LocalCooldown");
  expect(getDiagEntries()[0].summary).not.toContain("HTTP 429");
  invoke.mockResolvedValueOnce({ status: 403, isChallenge: true, body: "private_html", diag: { responseSource: "target" } });
  await siteRequest("https://linux.do/latest.json", "GET", undefined, undefined, { silentDiag: true });
  expect(getDiagEntries()[0].detail).toContain("challengeSource=client");
  expect(getDiagEntries()[0].detail).not.toMatch(/cf-mitigated|private_html/);
  clearDiagEntries();
});

it("records one HTTP sample when two operations share a single failed CSRF fetch", async () => {
  clearDiagEntries();
  let calls = 0;
  invoke.mockReset().mockImplementation(async (cmd: string) => cmd === "site_request" ? {
    status: 429, body: "limited", diag: { responseSource: "csrf", targetDispatched: false, sharedCsrf: ++calls > 1 }
  } : undefined);
  await siteRequest("https://linux.do/posts.json", "POST");
  await siteRequest("https://linux.do/topics/timings", "POST");
  expect(formatLast10sApiTraffic()?.match(/csrf.json->429/g)).toHaveLength(1);
  expect(getDiagEntries()[0].detail).toContain("sharedCsrf=true");
  clearDiagEntries();
});

it("site-window-rescue bar renders compact copy without embedded FAQ and invokes backend force-direct rescue command", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  const commands: string[] = [];
  invoke.mockReset().mockImplementation(async (cmd: string) => {
    commands.push(cmd);
    if (cmd === "bootstrap_state") {
      return {
        platform: "macos",
        isAuthorized: true,
        state: {
          preferences: { echRoutingMode: "smart_auto" },
        },
      };
    }
    if (cmd === "switch_to_force_direct_and_retry_site_window") {
      return { mode: "ech_force_direct", active: true, vpnYielded: false };
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  try {
    await act(async () => root.render(React.createElement(App)));
    const rescueListener = listeners.get("lindo://site-window-rescue");
    expect(rescueListener).toBeDefined();

    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "browser_callback",
          canForceDirect: false,
          recommendedMode: "smart_auto",
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: true,
        },
      })
    );
    const card = document.body.querySelector('[data-testid="site-window-rescue-card"]');
    expect(card).toBeTruthy();
    expect(card?.textContent).toContain("直连验证码受阻，可切换代理优先重试");
    expect(card?.querySelector('[data-testid="verification-faq-toggle"]')).toBeNull();

    const rescueBtn = card?.querySelector<HTMLButtonElement>('[data-testid="site-window-rescue-force-direct-btn"]');
    expect(rescueBtn).toBeTruthy();
    expect(rescueBtn?.textContent).toBe("切换代理优先");
    await act(async () => rescueBtn!.click());
    expect(commands).toContain("switch_network_mode_and_retry_site_window");
    expect(document.body.querySelector('[data-testid="site-window-rescue-card"]')).toBeNull();

    // Proxy-First policy: even if a legacy payload sets `canForceDirect: true`, rescue UI never
    // offers switching to `ech_force_direct` and shows proxy guidance instead.
    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "browser_callback",
          reason: "challenge_loop",
          canForceDirect: true,
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: true,
        },
      })
    );
    const loopCard = document.body.querySelector('[data-testid="site-window-rescue-card"]');
    expect(loopCard?.textContent).toContain("验证反复跳转或触发限流，请固定代理单节点并稍候重试");
    expect(loopCard?.querySelector('[data-testid="site-window-rescue-force-direct-btn"]')).toBeNull();

    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "login",
          reason: "challenge_loop",
          canForceDirect: false,
          vpnYielded: true,
          proxyOrVpnActive: true,
          tunActive: true,
        },
      })
    );
    expect(document.body.querySelector('[data-testid="site-window-rescue-card"]')?.textContent).toContain(
      "验证反复跳转，可切换代理为全局模式重试"
    );
    expect(document.body.querySelector('[data-testid="site-window-rescue-force-direct-btn"]')).toBeNull();

    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "login",
          reason: "challenge_loop",
          canForceDirect: false,
          vpnYielded: false,
          proxyOrVpnActive: false,
          tunActive: false,
        },
      })
    );
    expect(document.body.querySelector('[data-testid="site-window-rescue-card"]')?.textContent?.trim()).toBe(
      "验证反复跳转或触发限流，请固定代理单节点并稍候重试"
    );

    // Same-node IPv4/IPv6 dual-stack verification loop surfaces explicit IPv6-disable hint instead of Global mode
    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "verification",
          reason: "challenge_loop",
          canForceDirect: false,
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: true,
          dualStackSplit: true,
          egressHint:
            "同一节点下论坛走 IPv4、验证码走 IPv6 导致验证循环（切全局模式无效），请在代理中关闭 IPv6 后重试",
        },
      })
    );
    const dualStackCardText =
      document.body.querySelector('[data-testid="site-window-rescue-card"]')?.textContent?.trim() ?? "";
    expect(dualStackCardText).toContain("关闭 IPv6");
    expect(dualStackCardText).toContain("全局模式无效");
    expect(dualStackCardText).not.toContain("切换代理为全局模式");

    // Cross-route multi-IPv4 split surfaces fixed strategy-group guidance
    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "verification",
          reason: "challenge_loop",
          canForceDirect: false,
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: false,
          crossRouteSplit: true,
        },
      })
    );
    expect(
      document.body.querySelector('[data-testid="site-window-rescue-card"]')?.textContent?.trim()
    ).toContain("同一固定节点策略组");

    // Fallback when `dualStackSplit: true` arrives without `egressHint`, and `vpnYielded` priority
    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "verification",
          reason: "challenge_loop",
          canForceDirect: false,
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: true,
          dualStackSplit: true,
        },
      })
    );
    expect(
      document.body.querySelector('[data-testid="site-window-rescue-card"]')?.textContent?.trim()
    ).toContain("关闭 IPv6");

    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "verification",
          reason: "challenge_loop",
          canForceDirect: false,
          vpnYielded: true,
          proxyOrVpnActive: true,
          tunActive: true,
          dualStackSplit: true,
        },
      })
    );
    expect(
      document.body.querySelector('[data-testid="site-window-rescue-card"]')?.textContent?.trim()
    ).toContain("切换代理为全局模式重试");

    // Reverse rescue on macOS verify window is hosted in native sheet; browser_callback and Windows/Linux render clickable card
    await act(async () =>
      rescueListener!({
        payload: {
          visible: true,
          mode: "verify",
          reason: "challenge_loop",
          canForceDirect: false,
          recommendedMode: "smart_auto",
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: false,
        },
      })
    );
    expect(document.body.querySelector('[data-testid="site-window-rescue-card"]')).toBeNull();
  } finally {
    await act(async () => root.unmount());
    node.remove();
  }
});

it("supports reverse rescue switching to smart_auto on non-macOS while keeping reading-sync pill retired", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  Object.defineProperty(window, "innerWidth", { value: 640, configurable: true, writable: true });
  const calls: Array<{ cmd: string; args: unknown }> = [];
  invoke.mockReset().mockImplementation(async (cmd: string, args?: unknown) => {
    calls.push({ cmd, args });
    if (cmd === "bootstrap_state") {
      return {
        platform: "windows",
        isAuthorized: true,
        state: {
          currentUser: { id: 1, username: "reader", name: "Reader", trustLevel: 2 },
          preferences: { echRoutingMode: "ech_force_direct" },
        },
      };
    }
    if (cmd === "switch_network_mode_and_retry_site_window") {
      return { mode: "smart_auto", active: false, vpnYielded: false };
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  try {
    await act(async () => root.render(React.createElement(App)));
    await act(async () =>
      listeners.get("lindo://site-window-rescue")!({
        payload: {
          visible: true,
          mode: "verify",
          reason: "challenge_loop",
          canForceDirect: false,
          recommendedMode: "smart_auto",
          vpnYielded: false,
          proxyOrVpnActive: true,
          tunActive: false,
        },
      })
    );
    const card = document.body.querySelector('[data-testid="site-window-rescue-card"]');
    expect(card?.getAttribute("role")).toBe("status");
    expect(card?.textContent).toContain("验证反复跳转，可切换代理优先重试");
    const btn = card?.querySelector<HTMLButtonElement>('[data-testid="site-window-rescue-force-direct-btn"]');
    expect(btn?.textContent).toBe("切换代理优先");
    await act(async () => btn!.click());
    expect(calls).toContainEqual({
      cmd: "switch_network_mode_and_retry_site_window",
      args: { targetMode: "smart_auto" },
    });

    // Narrow window surfaces restrained dismissible reading-sync verify pill after 3 confirmed CF 403 hits
    await act(async () => listeners.get("lindo://reading-sync-verify-needed")!({ payload: true }));
    const pill = node.querySelector('[data-testid="reading-sync-verify-pill"]');
    expect(pill).not.toBeNull();
    expect(pill?.textContent).toContain("阅读进度同步需验证 · 去验证");
    const dismissBtn = node.querySelector<HTMLButtonElement>('[data-testid="reading-sync-verify-dismiss"]');
    expect(dismissBtn).not.toBeNull();
    await act(async () => dismissBtn!.click());
    expect(node.querySelector('[data-testid="reading-sync-verify-pill"]')).toBeNull();
  } finally {
    await act(async () => root.unmount());
    node.remove();
    vi.unstubAllGlobals();
  }
});

it("passes forceRefresh: true when clicking 去验证 inside ComposerModal", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  Object.defineProperty(window, "innerWidth", { value: 1280, configurable: true, writable: true });
  invoke.mockReset().mockImplementation(async (cmd: string, args?: any) => {
    if (cmd === "bootstrap_state") {
      return {
        platform: "macos",
        isAuthorized: true,
        state: { currentUser: { id: 1, username: "writer", name: "Writer", trustLevel: 2 } },
      };
    }
    if (cmd === "discourse_call") {
      if (args?.op === "fetch_site_categories") {
        return {
          source: "site",
          canCreateTag: false,
          categories: [{ id: 4, name: "开发调优", slug: "develop", colorHex: "0088cc", canCreateTopic: true }],
          rawRoot: {},
        };
      }
      if (args?.op === "fetch_topic_feed") return { topics: [], hasMore: false };
      if (args?.op === "fetch_category_allowed_tags") {
        return {
          options: [],
          requiredGroup: null,
          forbiddenMessage: null,
          forbidden: false,
          maxTagsPerTopic: 5,
        };
      }
      if (args?.op === "create_topic") throw CHALLENGE_403_ERR;
      return {};
    }
    if (cmd === "site_verify") return true;
    if (cmd === "site_request") return { status: 200, body: '{"results":[]}' };
    return {};
  });
  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  try {
    await act(async () => root.render(React.createElement(App)));
    await act(async () => listeners.get("lindo://tray-command")!({ payload: "new_topic" }));
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 25));
    });
    const titleInput = document.body.querySelector<HTMLInputElement>('input[placeholder="话题标题"]');
    const bodyTextarea = document.body.querySelector<HTMLTextAreaElement>("textarea");
    expect(titleInput).toBeTruthy();
    expect(bodyTextarea).toBeTruthy();
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(
        titleInput!,
        "测试标题不少于要求字数规范"
      );
      titleInput!.dispatchEvent(new Event("input", { bubbles: true }));
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value")!.set!.call(
        bodyTextarea!,
        "这是一段符合长度要求的测试正文内容。"
      );
      bodyTextarea!.dispatchEvent(new Event("input", { bubbles: true }));
    });
    const publishBtn = document.body.querySelector<HTMLButtonElement>('button[aria-label="发布"]');
    expect(publishBtn).toBeTruthy();
    await act(async () => publishBtn!.click());
    const verifyBtn = [...document.body.querySelectorAll("button")].find(
      (b) => b.textContent?.trim() === "去验证"
    );
    expect(verifyBtn).toBeTruthy();
    await act(async () => verifyBtn!.click());
    expect(invoke).toHaveBeenCalledWith(
      "site_verify",
      expect.objectContaining({ manual: true, forceRefresh: true })
    );
  } finally {
    await act(async () => root.unmount());
    node.remove();
    vi.unstubAllGlobals();
  }
});

it("recovers other verificationBlocked surfaces and delays auxiliary wakeups by 800ms on autoReplaying lindo://verified", async () => {
  vi.useFakeTimers();
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  vi.stubGlobal("IntersectionObserver", class { observe() {} unobserve() {} disconnect() {} });
  Object.defineProperty(window, "innerWidth", { value: 1280, configurable: true, writable: true });
  clearTopicDetailCache();

  const timingsMod = await import("../lib/timings/api");
  const msgBusMod = await import("../lib/messageBus");
  const resumeSpy = vi.spyOn(timingsMod, "resumeTimingsAfterVerify");
  const busSpy = vi.spyOn(msgBusMod.discourseMessageBus, "onVerifiedOrRecovered");

  let feedCalls = 0;
  invoke.mockReset().mockImplementation(async (cmd: string, args?: any) => {
    if (cmd === "bootstrap_state") {
      return {
        platform: "macos",
        isAuthorized: true,
        state: { currentUser: { id: 1, username: "reader", name: "Reader", trustLevel: 2 } },
      };
    }
    if (cmd === "discourse_call") {
      if (args?.op === "fetch_site_categories") {
        return { source: "site", canCreateTag: false, categories: [], rawRoot: {} };
      }
      if (args?.op === "fetch_topic_feed") {
        feedCalls += 1;
        if (feedCalls === 1) throw CHALLENGE_403_ERR;
        return {
          topics: [{ id: 501, title: "过盾后恢复的左栏话题", postsCount: 2, views: 10 }],
          hasMore: false,
        };
      }
      return {};
    }
    if (cmd === "site_request") return { status: 200, body: "{}" };
    return {};
  });

  const node = document.body.appendChild(document.createElement("div"));
  const root = createRoot(node);
  try {
    await act(async () => root.render(React.createElement(App)));
    expect(feedCalls).toBe(1);
    expect(node.textContent).toContain("需要完成站点验证");
    resumeSpy.mockClear();
    busSpy.mockClear();

    // Another in-flight request triggers Rust auto-verify (`autoReplaying: true, refreshBlocked: false`):
    // the stuck HomeFeed surface MUST still recover immediately, while MessageBus & timings wakeups wait 800ms.
    await act(async () => {
      listeners.get("lindo://cf-attention-needed")!({ payload: true });
    });
    await act(async () => {
      listeners.get("lindo://verified")!({
        payload: { refreshBlocked: false, autoReplaying: true },
      });
    });

    expect(feedCalls).toBe(2);
    expect(node.textContent).toContain("过盾后恢复的左栏话题");
    expect(resumeSpy).not.toHaveBeenCalled();
    expect(busSpy).not.toHaveBeenCalled();

    await act(async () => {
      await vi.advanceTimersByTimeAsync(790);
    });
    expect(resumeSpy).not.toHaveBeenCalled();
    expect(busSpy).not.toHaveBeenCalled();

    await act(async () => {
      await vi.advanceTimersByTimeAsync(20);
    });
    expect(resumeSpy).toHaveBeenCalledTimes(1);
    expect(busSpy).toHaveBeenCalledTimes(1);
  } finally {
    resumeSpy.mockRestore();
    busSpy.mockRestore();
    await act(async () => root.unmount());
    node.remove();
    clearTopicDetailCache();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  }
});
