import fs from "node:fs";
import path from "node:path";
import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { UserPreferences } from "../lib/types";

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

import { SideRail } from "../components/SideRail";
import {
  ProfileSettingsView,
  formatSiteVerifyStatusLabel,
} from "../components/SecondaryScreens";
import {
  fetchTopicAiSummary,
  getCachedConnectReport,
  logoutAccount,
  publishReply,
  removeSavedAccountInRust,
  saveCachedConnectReport,
  sendPostBoost,
  siteRequest,
  triggerInteractiveVerifyOnce,
} from "../lib/api";
import { prepareCookedHtml } from "../lib/cooked";
import {
  clearForumMediaBlobCache,
  fetchForumMediaBlobUrl,
  markCookedImageLoaded,
  observeCookedForumImages,
  rememberImageNaturalDimensions,
} from "../lib/forumMedia";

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

function findButtonByText(container: HTMLElement, text: string): HTMLButtonElement | undefined {
  return Array.from(container.querySelectorAll("button")).find((btn) =>
    (btn.textContent || "").includes(text)
  );
}

const DEFAULT_PREFS: UserPreferences = {
  appearance: "dark",
  themeOption: "gold",
  compactFeed: false,
  fontScale: 1,
  enableAnimations: true,
  splitFraction: 0.34,
  defaultSearchExpanded: false,
  echRoutingMode: "smart_auto",
};

describe("SideRail shield indicator, Settings manual verify, and zero-CLS image skeletons", () => {
  beforeEach(() => {
    invokeMock.mockReset();
    openUrlMock.mockReset();
    clearForumMediaBlobCache();
  });

  afterEach(() => {
    unmountActive();
    vi.restoreAllMocks();
  });

  it.each([
    { status: 429, isChallenge: true },
    { status: 429, isChallenge: false },
    { status: 503, isChallenge: false },
  ])("stops summary requests on $status (challenge=$isChallenge)", async ({ status, isChallenge }) => {
    invokeMock.mockRejectedValue(
      JSON.stringify({
        code: status === 429 ? "rate_limited" : "transient",
        messageZh: status === 429 ? "请求过于频繁，请稍后重试" : "加载 AI 总结失败",
        status,
        retryable: true,
        isChallenge,
        isChallenge429: status === 429 && isChallenge,
        isUnauthenticated: false,
        rateLimitedMs: status === 429 ? 5000 : undefined,
      })
    );
    await expect(fetchTopicAiSummary(123)).rejects.toMatchObject({ status, isVerification: false });
    expect(
      invokeMock.mock.calls.filter(([cmd, args]) => cmd === "discourse_call" && args?.op === "fetch_topic_ai_summary")
    ).toHaveLength(1);
    expect(invokeMock.mock.calls.some(([cmd]) => cmd === "site_verify")).toBe(false);
  });

  it("reports the site's reply limit even when a local verification cooldown is active", async () => {
    invokeMock.mockRejectedValueOnce(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "请求过于频繁，请稍后重试",
        status: 429,
        retryable: true,
        isChallenge: true,
        isChallenge429: true,
        isUnauthenticated: false,
        localCooldown: false,
        rateLimitedMs: 60000,
      })
    );
    await expect(publishReply({ topicId: 123, raw: "fixture" })).rejects.toMatchObject({
      status: 429, isVerification: false, retryAfterMs: 60000,
    });
    invokeMock.mockRejectedValueOnce(
      JSON.stringify({
        code: "rate_limited",
        messageZh: "稍后再发这条回复",
        status: 429,
        retryable: true,
        isChallenge: false,
        isChallenge429: false,
        isUnauthenticated: false,
        localCooldown: false,
        rawError: "稍后再发这条回复",
      })
    );
    await expect(publishReply({ topicId: 123, raw: "fixture" })).rejects.toMatchObject({
      message: "稍后再发这条回复", retryAfterMs: 0, isVerification: false,
    });
    expect(
      invokeMock.mock.calls.filter(([cmd, args]) => cmd === "discourse_call" && args?.op === "create_reply")
    ).toHaveLength(2);
  });

  it("releases a shared GET after an IPC failure so the user can retry", async () => {
    const url = "https://linux.do/latest.json";
    invokeMock.mockRejectedValueOnce(new Error("offline"));
    const results = await Promise.allSettled([siteRequest(url), siteRequest(url)]);
    expect(results.map((r) => r.status)).toEqual(["rejected", "rejected"]);
    invokeMock.mockResolvedValue({ status: 200, body: "{}", isChallenge: false });
    await expect(siteRequest(url)).resolves.toMatchObject({ status: 200 });
    expect(invokeMock.mock.calls.filter(([cmd]) => cmd === "site_request")).toHaveLength(2);
  });

  it("renders SideRail shield indicator directly below Sun/Moon toggle ONLY when cfAttentionNeeded or verifyActive", () => {
    const onTriggerVerify = vi.fn();

    // 1. Hidden when neither flag is active
    const idleContainer = mountElement(
      React.createElement(SideRail, {
        currentTab: "HOME",
        isDark: true,
        unreadCount: 0,
        isMacos: true,
        cfAttentionNeeded: false,
        verifyActive: false,
        onSelectTab: vi.fn(),
        onPublishClick: vi.fn(),
        onToggleTheme: vi.fn(),
        onTriggerVerify,
      })
    );
    expect(idleContainer.querySelector('[data-testid="siderail-shield-verify"]')).toBeNull();

    // 2. Visible right below theme toggle when cfAttentionNeeded is true
    const attnContainer = mountElement(
      React.createElement(SideRail, {
        currentTab: "HOME",
        isDark: true,
        unreadCount: 0,
        isMacos: true,
        cfAttentionNeeded: true,
        verifyActive: false,
        onSelectTab: vi.fn(),
        onPublishClick: vi.fn(),
        onToggleTheme: vi.fn(),
        onTriggerVerify,
      })
    );
    const themeBtn = attnContainer.querySelector('button[title="切换为浅色外观"]');
    const shieldBtn = attnContainer.querySelector<HTMLButtonElement>(
      '[data-testid="siderail-shield-verify"]'
    );
    expect(themeBtn).not.toBeNull();
    expect(shieldBtn).not.toBeNull();
    expect(themeBtn?.nextElementSibling).toBe(shieldBtn);
    expect(shieldBtn?.getAttribute("title")).toBe("需要站点安全确认 · 点击验证");
    expect(shieldBtn?.getAttribute("aria-label")).toContain("安全确认");

    act(() => {
      shieldBtn?.click();
    });
    expect(onTriggerVerify).toHaveBeenCalledTimes(1);

    // 3. Shows active tooltip when verifyActive is true
    const activeContainer = mountElement(
      React.createElement(SideRail, {
        currentTab: "HOME",
        isDark: false,
        unreadCount: 0,
        isMacos: true,
        cfAttentionNeeded: false,
        verifyActive: true,
        onSelectTab: vi.fn(),
        onPublishClick: vi.fn(),
        onToggleTheme: vi.fn(),
        onTriggerVerify,
      })
    );
    const activeShield = activeContainer.querySelector<HTMLButtonElement>(
      '[data-testid="siderail-shield-verify"]'
    );
    expect(activeShield).not.toBeNull();
    expect(activeShield?.getAttribute("title")).toBe("安全校验中…");
  });

  it("omits proactive 站点安全验证 row in ProfileSettingsView across idle, attention, and active states", () => {
    const onTriggerVerify = vi.fn();
    const baseProps = {
      isAuthorized: false,
      isDark: true,
      currentUser: null,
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
      onTriggerVerify,
    };

    const idleDom = mountElement(
      React.createElement(ProfileSettingsView, {
        ...baseProps,
        cfAttentionNeeded: false,
        verifyActive: false,
      })
    );
    expect(findButtonByText(idleDom, "站点安全验证")).toBeUndefined();

    const attnDom = mountElement(
      React.createElement(ProfileSettingsView, {
        ...baseProps,
        cfAttentionNeeded: true,
        verifyActive: false,
      })
    );
    expect(findButtonByText(attnDom, "站点安全验证")).toBeUndefined();

    const busyDom = mountElement(
      React.createElement(ProfileSettingsView, {
        ...baseProps,
        cfAttentionNeeded: true,
        verifyActive: true,
      })
    );
    expect(findButtonByText(busyDom, "站点安全验证")).toBeUndefined();
    expect(onTriggerVerify).not.toHaveBeenCalled();
  });

  it("annotates cooked content images for zero-CLS skeletons while skipping emojis, avatars, tiny icons, and cached hits", async () => {
    // 1. Dimensioned content image, percentage-scaled image, dimensionless image, lightbox meta image, emoji, avatar, tiny icon
    const html = prepareCookedHtml(`
      <p><img class="content-a" src="https://cdn.example.com/photo.jpg" width="800" height="450" alt="photo" /></p>
      <p><img class="content-pct" src="https://cdn.example.com/half.jpg" width="800" height="400" style="width: 50%;" /></p>
      <p><img class="content-nodims" src="https://cdn.example.com/unknown.png" /></p>
      <div class="lightbox-wrapper">
        <a class="lightbox" href="https://cdn.example.com/lb.png">
          <img class="content-lb" src="https://cdn.example.com/lb.png" />
          <div class="meta"><span class="informations">1200×800 180 KB</span></div>
        </a>
      </div>
      <p><img class="emoji" src="https://linux.do/images/emoji/twemoji/smile.png" width="20" height="20" /></p>
      <p><img class="avatar" src="https://linux.do/user_avatar/linux.do/neo/96/1.png" width="48" height="48" /></p>
      <p><img class="tiny-badge" src="https://cdn.example.com/badge.png" width="24" height="24" /></p>
    `);

    const wrap = document.createElement("div");
    wrap.innerHTML = html;

    const imgA = wrap.querySelector<HTMLImageElement>("img.content-a")!;
    expect(imgA.getAttribute("decoding")).toBe("async");
    expect(imgA.classList.contains("lindo-img-loading")).toBe(true);
    expect(imgA.classList.contains("lindo-img-loading-fallback")).toBe(false);
    expect(imgA.getAttribute("data-lindo-loading")).toBe("1");
    expect(imgA.getAttribute("style")).toContain("--lindo-img-w:800px");
    expect(imgA.getAttribute("style")).toContain("aspect-ratio:800 / 450");

    const imgPct = wrap.querySelector<HTMLImageElement>("img.content-pct")!;
    expect(imgPct.classList.contains("lindo-img-loading")).toBe(true);
    expect(imgPct.getAttribute("style")).toContain("width: 50%");
    expect(imgPct.getAttribute("style")).toContain("aspect-ratio:800 / 400");
    expect(imgPct.getAttribute("style")).not.toContain("--lindo-img-w:");

    const imgNoDims = wrap.querySelector<HTMLImageElement>("img.content-nodims")!;
    expect(imgNoDims.classList.contains("lindo-img-loading")).toBe(true);
    expect(imgNoDims.classList.contains("lindo-img-loading-fallback")).toBe(true);
    expect(imgNoDims.getAttribute("data-lindo-loading")).toBe("1");

    const imgLb = wrap.querySelector<HTMLImageElement>("img.content-lb")!;
    expect(imgLb.classList.contains("lindo-img-loading")).toBe(true);
    expect(imgLb.classList.contains("lindo-img-loading-fallback")).toBe(false);
    expect(imgLb.getAttribute("style")).toContain("--lindo-img-w:1200px");
    expect(imgLb.getAttribute("style")).toContain("aspect-ratio:1200 / 800");

    const emoji = wrap.querySelector<HTMLImageElement>("img.emoji")!;
    expect(emoji.classList.contains("lindo-img-loading")).toBe(false);
    expect(emoji.getAttribute("data-lindo-loading")).toBeNull();

    const avatar = wrap.querySelector<HTMLImageElement>("img.avatar")!;
    expect(avatar.classList.contains("lindo-img-loading")).toBe(false);

    const tiny = wrap.querySelector<HTMLImageElement>("img.tiny-badge")!;
    expect(tiny.classList.contains("lindo-img-loading")).toBe(false);

    // 2. Pre-cached same-origin upload renders immediately without skeleton flicker
    const uploadUrl = "https://linux.do/uploads/default/original/4X/a/b/c/cached.png";
    const createObjUrlSpy = vi.spyOn(URL, "createObjectURL").mockReturnValue("blob:cached-test");
    invokeMock.mockResolvedValueOnce({
      status: 200,
      contentType: "image/png",
      dataBase64: "iVBORw0KGgo=",
    });
    const blob = await fetchForumMediaBlobUrl(uploadUrl);
    expect(blob).toBe("blob:cached-test");
    expect(createObjUrlSpy).toHaveBeenCalledTimes(1);

    const cachedHtml = prepareCookedHtml(
      `<p><img class="cached-upload" src="${uploadUrl}" width="640" height="360" /></p>`
    );
    const cachedWrap = document.createElement("div");
    cachedWrap.innerHTML = cachedHtml;
    const cachedImg = cachedWrap.querySelector<HTMLImageElement>("img.cached-upload")!;
    expect(cachedImg.getAttribute("src")).toBe("blob:cached-test");
    expect(cachedImg.classList.contains("lindo-img-loading")).toBe(false);
    expect(cachedImg.getAttribute("data-lindo-loading")).toBeNull();
  });

  it("clears skeleton classes on load/cached-complete and marks error fallback cleanly on failure", async () => {
    const origIO = (globalThis as any).IntersectionObserver;
    (globalThis as any).IntersectionObserver = undefined;
    try {
      const html = prepareCookedHtml(`
        <p><img class="ext-ok" src="https://cdn.example.com/ok.jpg" width="600" height="400" /></p>
        <p><img class="ext-cached" src="https://cdn.example.com/cached.jpg" width="600" height="400" /></p>
        <p><img class="ext-err" src="https://cdn.example.com/broken.jpg" /></p>
        <p><img class="bridge-err" src="https://linux.do/uploads/default/original/4X/x/y/z/fail.png" width="500" height="300" /></p>
      `);
      const container = document.createElement("div");
      container.innerHTML = html;

      const extOk = container.querySelector<HTMLImageElement>("img.ext-ok")!;
      const extCached = container.querySelector<HTMLImageElement>("img.ext-cached")!;
      const extErr = container.querySelector<HTMLImageElement>("img.ext-err")!;
      const bridgeErr = container.querySelector<HTMLImageElement>("img.bridge-err")!;

      Object.defineProperty(extOk, "complete", { value: false, configurable: true });
      Object.defineProperty(extErr, "complete", { value: false, configurable: true });
      Object.defineProperty(extCached, "complete", { value: true, configurable: true });
      Object.defineProperty(extCached, "naturalWidth", { value: 600, configurable: true });

      invokeMock.mockResolvedValueOnce({ status: 404, contentType: "", dataBase64: "" });

      const cleanup = observeCookedForumImages(container);

      // Already-complete browser-cached image clears synchronously
      expect(extCached.classList.contains("lindo-img-loading")).toBe(false);
      expect(extCached.classList.contains("lindo-img-loaded")).toBe(true);
      expect(extCached.getAttribute("data-lindo-loading")).toBeNull();

      // External load clears skeleton cleanly
      extOk.dispatchEvent(new Event("load"));
      expect(extOk.classList.contains("lindo-img-loading")).toBe(false);
      expect(extOk.classList.contains("lindo-img-loaded")).toBe(true);
      expect(extOk.getAttribute("data-lindo-loading")).toBeNull();

      // External error swaps to subtle error state (no endless shimmer)
      extErr.dispatchEvent(new Event("error"));
      expect(extErr.classList.contains("lindo-img-loading")).toBe(false);
      expect(extErr.classList.contains("lindo-img-loading-fallback")).toBe(false);
      expect(extErr.classList.contains("lindo-img-error")).toBe(true);
      expect(extErr.getAttribute("data-lindo-loading")).toBeNull();

      // Failed bridged upload marks error cleanly instead of hanging in shimmer
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
      expect(bridgeErr.classList.contains("lindo-img-loading")).toBe(false);
      expect(bridgeErr.classList.contains("lindo-img-error")).toBe(true);
      expect(bridgeErr.getAttribute("data-lindo-loading")).toBeNull();

      cleanup();
    } finally {
      (globalThis as any).IntersectionObserver = origIO;
    }
  });

  it.each(["light", "dark"])("paints the loading highlight over the image background in the %s theme", (theme) => {
    const style = document.createElement("style");
    style.textContent = fs.readFileSync(path.resolve(__dirname, "../styles/app.css"), "utf8").replace('@import "tailwindcss";', "");
    const post = document.createElement("div");
    post.className = "lindo-cooked";
    post.innerHTML = prepareCookedHtml('<img src="https://cdn.example.com/photo.jpg" width="320" height="180">');
    const img = post.querySelector("img")!;
    const root = document.documentElement;
    const originalClasses = root.className;
    try {
      document.head.append(style);
      document.body.append(post);
      root.classList.toggle("dark", theme === "dark");
      expect(getComputedStyle(img).backgroundImage).toContain("linear-gradient");
      expect(getComputedStyle(img).animationName).toBe("lindo-img-skeleton-shimmer");
      expect(getComputedStyle(img).backgroundRepeat).toBe("no-repeat");

      root.classList.add("lindo-reduce-motion");
      expect(getComputedStyle(img).animationName).toBe("none");
      expect(getComputedStyle(img).backgroundPositionX).toBe("-100%");
      root.classList.remove("lindo-reduce-motion");

      markCookedImageLoaded(img);
      expect(getComputedStyle(img).backgroundImage).toBe("none");
    } finally {
      root.className = originalClasses;
      style.remove();
      post.remove();
    }
  });

  it("enforces single-shot forceRefresh separation in triggerInteractiveVerifyOnce and live lastVerifiedAtMs labels", async () => {
    // 1. Settings forceRefresh = true -> sends forceRefresh: true
    invokeMock.mockResolvedValueOnce(true);
    const okForce = await triggerInteractiveVerifyOnce({ manual: true, forceRefresh: true });
    expect(okForce).toBe(true);
    expect(invokeMock).toHaveBeenLastCalledWith(
      "site_verify",
      expect.objectContaining({ login: false, manual: true, forceRefresh: true })
    );

    // 2. Reactive SideRail / banner verify -> sends forceRefresh: false
    invokeMock.mockResolvedValueOnce(true);
    const okReactive = await triggerInteractiveVerifyOnce({ manual: true, forceRefresh: false });
    expect(okReactive).toBe(true);
    expect(invokeMock).toHaveBeenLastCalledWith(
      "site_verify",
      expect.objectContaining({ login: false, manual: true, forceRefresh: false })
    );

    // 3. Non-manual verify MUST clamp forceRefresh to false even if requested
    invokeMock.mockResolvedValueOnce(true);
    await triggerInteractiveVerifyOnce({ manual: false, forceRefresh: true });
    expect(invokeMock).toHaveBeenLastCalledWith(
      "site_verify",
      expect.objectContaining({ login: false, manual: false, forceRefresh: false })
    );

    // 4. Live status labels for lastVerifiedAtMs / cfAttentionNeeded / verifyActive
    const now = 1_760_000_000_000;
    expect(
      formatSiteVerifyStatusLabel({ cfAttentionNeeded: false, verifyActive: true, lastVerifiedAtMs: now - 5_000, nowMs: now })
    ).toBe("验证中…");
    expect(
      formatSiteVerifyStatusLabel({ cfAttentionNeeded: true, verifyActive: false, lastVerifiedAtMs: now - 5_000, nowMs: now })
    ).toBe("待验证");
    expect(
      formatSiteVerifyStatusLabel({ cfAttentionNeeded: false, verifyActive: false, lastVerifiedAtMs: now - 15_000, nowMs: now })
    ).toBe("刚刚已验证");
    expect(
      formatSiteVerifyStatusLabel({ cfAttentionNeeded: false, verifyActive: false, lastVerifiedAtMs: now - 7 * 60_000, nowMs: now })
    ).toBe("7 分钟前已验证");
    expect(
      formatSiteVerifyStatusLabel({ cfAttentionNeeded: false, verifyActive: false, lastVerifiedAtMs: now - 65 * 60_000, nowMs: now })
    ).toBe("刷新验证票据");
    expect(
      formatSiteVerifyStatusLabel({ cfAttentionNeeded: false, verifyActive: false, lastVerifiedAtMs: null, nowMs: now })
    ).toBe("刷新验证票据");

    // 5. ProfileSettingsView stays clean without manual 站点安全验证 row even when lastVerifiedAtMs is present
    const rendered = mountElement(
      React.createElement(ProfileSettingsView, {
        isAuthorized: false,
        isDark: true,
        currentUser: null,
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
        cfAttentionNeeded: false,
        verifyActive: false,
        lastVerifiedAtMs: Date.now() - 5_000,
        onTriggerVerify: vi.fn(),
      })
    );
    expect(findButtonByText(rendered, "站点安全验证")).toBeUndefined();

    // 6. sendPostBoost attaches topic/site referer via unified create_post_boost aligned with mobile
    invokeMock.mockResolvedValueOnce({
      ok: true,
      boost: {
        id: 88,
        cooked: "<p>赞</p>",
        raw: "赞",
        canDelete: true,
        user: { id: 1, username: "neo", avatarTemplate: "" },
      },
    });
    const boost1 = await sendPostBoost(5001, "赞", { topicId: 9001 });
    expect(boost1).toMatchObject({ id: 88, username: "neo", cooked: "<p>赞</p>", canDelete: true });
    expect(invokeMock).toHaveBeenLastCalledWith(
      "discourse_call",
      expect.objectContaining({
        op: "create_post_boost",
        params: expect.objectContaining({
          postId: 5001,
          raw: "赞",
          referer: "https://linux.do/t/topic/9001",
        }),
      })
    );

    invokeMock.mockResolvedValueOnce({
      ok: true,
      boost: {
        id: 89,
        cooked: "<p>好</p>",
        raw: "好",
        canDelete: true,
        user: { id: 1, username: "neo", avatarTemplate: "" },
      },
    });
    const boost2 = await sendPostBoost(5002, "好");
    expect(boost2).toMatchObject({ id: 89, username: "neo", cooked: "<p>好</p>", canDelete: true });
    expect(invokeMock).toHaveBeenLastCalledWith(
      "discourse_call",
      expect.objectContaining({
        op: "create_post_boost",
        params: expect.objectContaining({
          postId: 5002,
          raw: "好",
          referer: "https://linux.do/",
        }),
      })
    );

    // 7. removeSavedAccountInRust & logoutAccount(true) clear per-account Connect 100-day cache (aligned with Mobile)
    const sampleConnect = {
      title: "信任级别 3",
      subtitle: "100 天保级",
      statusBadgeText: "已达标",
      isQualified: true,
      timePeriodDays: 100,
      isLiveConnectData: true,
      metrics: [
        {
          label: "访问天数",
          currentValue: 60,
          targetValue: 50,
          displayCurrent: "60",
          displayTarget: "50",
          isMet: true,
          progress: 1,
        },
      ],
    };
    saveCachedConnectReport("alice", sampleConnect);
    saveCachedConnectReport("bob", sampleConnect);
    invokeMock.mockResolvedValueOnce(undefined);
    await removeSavedAccountInRust("alice");
    expect(getCachedConnectReport("alice")).toBeNull();
    expect(getCachedConnectReport("bob")?.metrics[0]?.currentValue).toBe(60);

    invokeMock.mockResolvedValueOnce(undefined);
    await logoutAccount(false);
    expect(getCachedConnectReport("bob")?.metrics[0]?.currentValue).toBe(60);

    invokeMock.mockResolvedValueOnce(undefined);
    await logoutAccount(true);
    expect(getCachedConnectReport("bob")).toBeNull();
  });

  it("locks .lindo-img-sized across Retina/scaled loads, extracts optimized URL & cached dims, skips onebox thumbnails, and releases mismatched HTML ratios", () => {
    // 1. Pre-seed session dimension cache for an external image with no HTML width/height
    rememberImageNaturalDimensions("https://img.example.com/previously-seen.webp", 720, 405);

    const html = prepareCookedHtml(`
      <p><img class="retina-scaled" src="https://cdn.example.com/shot.png" width="345" height="258" /></p>
      <p><img class="bad-meta" src="https://cdn.example.com/wrong.png" width="400" height="400" /></p>
      <p><img class="opt-url" src="https://cdn.example.com/optimized/4X/a/b/c/abc_2_690x388.jpeg" /></p>
      <p><img class="cached-ext" src="https://img.example.com/previously-seen.webp" /></p>
      <aside class="onebox"><div class="onebox-body"><img class="thumbnail" src="https://cdn.example.com/thumb.png" /></div></aside>
    `);
    const wrap = document.createElement("div");
    wrap.innerHTML = html;

    // 2. Retina/50%-scaled image keeps .lindo-img-sized after load when real aspect ratio matches (690/517 ~= 345/258)
    const retinaImg = wrap.querySelector<HTMLImageElement>("img.retina-scaled")!;
    expect(retinaImg.classList.contains("lindo-img-sized")).toBe(true);
    expect(retinaImg.getAttribute("style")).toContain("--lindo-img-w:345px");
    Object.defineProperty(retinaImg, "naturalWidth", { value: 690, configurable: true });
    Object.defineProperty(retinaImg, "naturalHeight", { value: 516, configurable: true });
    markCookedImageLoaded(retinaImg);
    expect(retinaImg.classList.contains("lindo-img-loading")).toBe(false);
    expect(retinaImg.classList.contains("lindo-img-sized")).toBe(true);

    // 3. Corrupted HTML metadata (declared 400x400, real 800x200) releases .lindo-img-sized on load so image never distorts
    const badMeta = wrap.querySelector<HTMLImageElement>("img.bad-meta")!;
    expect(badMeta.classList.contains("lindo-img-sized")).toBe(true);
    Object.defineProperty(badMeta, "naturalWidth", { value: 800, configurable: true });
    Object.defineProperty(badMeta, "naturalHeight", { value: 200, configurable: true });
    markCookedImageLoaded(badMeta);
    expect(badMeta.classList.contains("lindo-img-sized")).toBe(false);

    // 4. Discourse optimized URL `_2_690x388.jpeg` resolves exact dimensions without fallback
    const optImg = wrap.querySelector<HTMLImageElement>("img.opt-url")!;
    expect(optImg.classList.contains("lindo-img-loading-fallback")).toBe(false);
    expect(optImg.classList.contains("lindo-img-sized")).toBe(true);
    expect(optImg.getAttribute("style")).toContain("--lindo-img-w:690px");
    expect(optImg.getAttribute("style")).toContain("aspect-ratio:690 / 388");

    // 5. Previously loaded external image without HTML dims hits session dim cache cleanly
    const cachedExt = wrap.querySelector<HTMLImageElement>("img.cached-ext")!;
    expect(cachedExt.classList.contains("lindo-img-loading-fallback")).toBe(false);
    expect(cachedExt.getAttribute("style")).toContain("--lindo-img-w:720px");
    expect(cachedExt.getAttribute("style")).toContain("aspect-ratio:720 / 405");

    // 6. Onebox thumbnail is excluded from giant 480x300 content skeleton fallback
    const thumb = wrap.querySelector<HTMLImageElement>("img.thumbnail")!;
    expect(thumb.classList.contains("lindo-img-loading")).toBe(false);
    expect(thumb.classList.contains("lindo-img-loading-fallback")).toBe(false);
  });
});
