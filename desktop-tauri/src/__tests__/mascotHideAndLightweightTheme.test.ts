import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import { clearMocks, mockIPC, mockWindows } from "@tauri-apps/api/mocks";
import { applyPaletteToDocument, BRAND_THEMES, resolveAvatarUrl } from "../lib/palette";
import {
  DesktopAppIconProvider,
  normalizeThemeStyle,
  resolveUiVisualMode,
  UiVisualModeProvider,
} from "../lib/uiVisualMode";
import { BrandMarkIcon, MascotIllustration } from "../components/MascotIllustration";
import { SideRail } from "../components/SideRail";
import { TopicReaderPane } from "../components/TopicReaderPane";
import { ProfileSettingsView } from "../screens/ProfileScreen";
import { DEFAULT_PREFS } from "../state/appStateDefaults";
import { App } from "../App";
import type { UserPreferences } from "../lib/types";

function parseHexRgb(hex: string): [number, number, number] {
  const clean = hex.trim().replace(/^#/, "");
  return [
    Number.parseInt(clean.slice(0, 2), 16),
    Number.parseInt(clean.slice(2, 4), 16),
    Number.parseInt(clean.slice(4, 6), 16),
  ];
}

function contrastRatio(hexA: string, hexB: string): number {
  const lum = (hex: string) => {
    const [r, g, b] = parseHexRgb(hex).map((v) => v / 255);
    const lin = (c: number) =>
      c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
  };
  const l1 = lum(hexA);
  const l2 = lum(hexB);
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}

describe("Hide Mascot (隐藏零度娘元素) & Lightweight Theme (轻量主题)", () => {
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
    document.documentElement.className = "";
    delete document.documentElement.dataset.themeStyle;
    document.documentElement.removeAttribute("style");
  });

  it("resolves visual mode with lightweight theme automatically linking hideMascot", () => {
    expect(normalizeThemeStyle(undefined)).toBe("standard");
    expect(normalizeThemeStyle("LIGHTWEIGHT")).toBe("lightweight");
    expect(normalizeThemeStyle("unknown")).toBe("standard");

    expect(resolveUiVisualMode("standard", false)).toEqual({
      themeStyle: "standard",
      lightweight: false,
      hideMascotPref: false,
      hideMascot: false,
      enableAnimations: true,
    });
    expect(resolveUiVisualMode("standard", true)).toEqual({
      themeStyle: "standard",
      lightweight: false,
      hideMascotPref: true,
      hideMascot: true,
      enableAnimations: true,
    });
    // Explicit disable of animations in standard mode
    expect(resolveUiVisualMode("standard", false, false)).toEqual({
      themeStyle: "standard",
      lightweight: false,
      hideMascotPref: false,
      hideMascot: false,
      enableAnimations: false,
    });
    // Lightweight theme automatically hides mascot and disables animations even when prefs are off/on
    expect(resolveUiVisualMode("lightweight", false)).toEqual({
      themeStyle: "lightweight",
      lightweight: true,
      hideMascotPref: false,
      hideMascot: true,
      enableAnimations: false,
    });
    expect(resolveUiVisualMode("lightweight", false, true)).toEqual({
      themeStyle: "lightweight",
      lightweight: true,
      hideMascotPref: false,
      hideMascot: true,
      enableAnimations: false,
    });
  });

  it("applies WCAG AA/AAA lightweight palettes for both light and dark modes while preserving standard mode", () => {
    const read = (v: string) => document.documentElement.style.getPropertyValue(v).trim();

    // Standard mode stays default & has no lightweight class
    applyPaletteToDocument(false, "WARM_ORANGE", 1.0, "standard");
    expect(document.documentElement.classList.contains("lindo-theme-lightweight")).toBe(false);
    expect(document.documentElement.dataset.themeStyle).toBe("standard");
    expect(read("--canvas")).toBe("#F4F6F8");

    // Lightweight light mode: pure white canvas + high-contrast editorial inks
    applyPaletteToDocument(false, "WARM_ORANGE", 1.0, "lightweight");
    expect(document.documentElement.classList.contains("lindo-theme-lightweight")).toBe(true);
    expect(document.documentElement.dataset.themeStyle).toBe("lightweight");
    expect(read("--canvas")).toBe("#FFFFFF");
    expect(read("--feed-surface")).toBe("#FAFAFB");
    expect(read("--accent")).toBe("#9A3412");
    expect(contrastRatio(read("--ink-primary"), read("--canvas"))).toBeGreaterThanOrEqual(15.0);
    expect(contrastRatio(read("--ink-secondary"), read("--canvas"))).toBeGreaterThanOrEqual(6.0);
    expect(contrastRatio(read("--ink-tertiary"), read("--feed-surface"))).toBeGreaterThanOrEqual(4.5);
    expect(contrastRatio(read("--publish-btn-fg"), read("--publish-btn-bg"))).toBeGreaterThanOrEqual(4.5);
    // Success and error remain distinguishable without motion.
    expect(read("--solved-fg")).toBe("#166343");
    expect(read("--error-fg")).toBe("#B33838");

    // Lightweight dark mode: pure neutral graphite + crisp light inks
    applyPaletteToDocument(true, "WARM_ORANGE", 1.0, "lightweight");
    expect(document.documentElement.classList.contains("lindo-theme-lightweight")).toBe(true);
    expect(document.documentElement.classList.contains("dark")).toBe(true);
    expect(read("--canvas")).toBe("#111214");
    expect(read("--feed-surface")).toBe("#141619");
    expect(read("--accent")).toBe("#FDBA74");
    expect(read("--solved-fg")).toBe("#77DAB1");
    expect(read("--error-fg")).toBe("#FF9090");
    expect(contrastRatio(read("--ink-primary"), read("--canvas"))).toBeGreaterThanOrEqual(15.0);
    expect(contrastRatio(read("--ink-secondary"), read("--feed-surface"))).toBeGreaterThanOrEqual(6.0);
    expect(contrastRatio(read("--ink-tertiary"), read("--feed-surface"))).toBeGreaterThanOrEqual(4.5);
    expect(contrastRatio(read("--publish-btn-fg"), read("--publish-btn-bg"))).toBeGreaterThanOrEqual(4.5);

    for (const theme of BRAND_THEMES) for (const dark of [false,true]) {
      applyPaletteToDocument(dark,theme.key,1,"lightweight");
      expect(read("--accent")).toBe(dark ? theme.darkChipText : theme.lightChipText);
      expect(read("--tab-indicator")).toBe(read("--accent"));
      expect(contrastRatio(read("--publish-btn-fg"),read("--publish-btn-bg"))).toBeGreaterThanOrEqual(4.5);
    }
  });

  it("never falls back to mascot SVG in resolveAvatarUrl by default or when hideMascot is active", () => {
    expect(resolveAvatarUrl("")).toBe("/brand/lin-ceramic.svg");
    document.documentElement.classList.add("dark");
    expect(resolveAvatarUrl("")).toBe("/brand/lin-amber.svg");
    document.documentElement.dataset.appIcon = "classic_amber";
    expect(resolveAvatarUrl("")).toBe("/brand/lindo-mark.svg");
    document.documentElement.classList.add("lindo-hide-mascot");
    expect(resolveAvatarUrl("")).toBe("/brand/linuxdo-mark.svg");
    expect(resolveAvatarUrl(null)).toBe("/brand/linuxdo-mark.svg");
  });

  it("replaces mascot illustrations, brand marks, SideRail Home icon, and empty reader placeholder when hideMascot is active", () => {
    const emptyReaderProps: React.ComponentProps<typeof TopicReaderPane> = {
      summary: null,
      detail: null,
      isLoading: false,
      errorMessage: null,
      isAuthorized: true,
      currentUser: null,
      onlyOpFilter: false,
      summaryFilter: false,
      targetFloor: null,
      targetJumpNonce: 0,
      showBackButton: false,
      onBack: vi.fn(),
      onRefresh: vi.fn(),
      onToggleOnlyOp: vi.fn(),
      onToggleSummaryFilter: vi.fn(),
      onAppendPosts: vi.fn(),
      onUpdateDetail: vi.fn(),
      onRemovePost: vi.fn(),
      onOpenComposer: vi.fn(),
      onInspectUser: vi.fn(),
      onOpenImageLightbox: vi.fn(),
      onNavigateTopicLink: vi.fn(),
      onSelectCategory: vi.fn(),
      onSelectTag: vi.fn(),
      onRequestGuestLogin: vi.fn(),
      onTriggerVerify: vi.fn(),
      onOpenInAppUrl: vi.fn(),
      onFloorSeen: vi.fn(),
    };

    const el = mount(
      React.createElement(
        DesktopAppIconProvider,
        { value: "classic_amber" },
        React.createElement(
          UiVisualModeProvider,
          { value: resolveUiVisualMode("standard", true) },
          React.createElement(
            "div",
            null,
            React.createElement(BrandMarkIcon, { sizePx: 30 }),
            React.createElement(MascotIllustration, { pose: "waiting", sizePx: 26 }),
            React.createElement(MascotIllustration, { pose: "retry", sizePx: 24 }),
            React.createElement(MascotIllustration, { pose: "rest", sizePx: 20 }),
            React.createElement(MascotIllustration, { pose: "success", sizePx: 24 }),
            React.createElement(MascotIllustration, { pose: "greeting", sizePx: 144, alt: "零度娘向你挥手" }),
            React.createElement(SideRail, {
              currentTab: "HOME",
              isDark: true,
              unreadCount: 0,
              isMacos: true,
              onSelectTab: vi.fn(),
              onPublishClick: vi.fn(),
              onToggleTheme: vi.fn(),
            }),
            React.createElement(TopicReaderPane, emptyReaderProps)
          )
        )
      )
    );

    // Zero mascot assets rendered anywhere
    expect(el.querySelector('img[src*="lindo-mark.svg"]')).toBeNull();
    expect(el.querySelector('img[src*="lindo_mascot_"]')).toBeNull();
    // Standard replacements present
    expect(el.querySelector('[data-brand-mark="standard"]')?.getAttribute("src")).toBe(
      "/brand/linuxdo-mark.svg"
    );
    expect(el.querySelector('[data-standard-mascot-fallback="waiting"] .lindo-std-spinner')).not.toBeNull();
    expect(el.querySelector('[data-standard-mascot-fallback="retry"] svg')).not.toBeNull();
    expect(el.querySelector('[data-standard-mascot-fallback="rest"] svg')).not.toBeNull();
    expect(el.querySelector('[data-standard-mascot-fallback="success"] svg')).not.toBeNull();
    expect(el.querySelector('[data-standard-mascot-fallback="greeting"] img[src="/brand/linuxdo-mark.svg"]')).not.toBeNull();
    expect(el.querySelector('[data-standard-reader-empty="1"] svg')).not.toBeNull();
    expect(el.querySelector(".lindo-reader-empty-minimal")).not.toBeNull();
  });

  it("persists 隐藏零度娘元素 and 界面主题 (轻量) from Settings and links lightweight -> hideMascot live", async () => {
    mockWindows("main");
    const savedPrefsRef: { current: UserPreferences | null } = { current: null };
    const basePrefs: UserPreferences = {
      appearance: "dark",
      themeOption: "WARM_ORANGE",
      themeStyle: "standard",
      fontScale: 1.0,
      splitFraction: 0.42,
      compactFeed: true,
      defaultSearchExpanded: true,
      enableAnimations: true,
      showHomeMotto: false,
      autoOpenFirstTopic: false,
      keepOpenTopics: false,
      hideMascot: false,
      discoverSectionOrder: ["hot-topics", "categories", "tags", "ecosystem"],
    };

    mockIPC((cmd, args) => {
      const payload = (args ?? {}) as Record<string, unknown>;
      if (cmd === "bootstrap_state") {
        return {
          platform: "macos",
          isAuthorized: true,
          state: {
            currentUser: {
              userId: 1,
              username: "lucas",
              displayName: "Lucas",
              avatarTemplate: "",
              trustLevel: 3,
            },
            savedAccounts: [],
            preferences: basePrefs,
            readFloors: {},
            drafts: {},
            unreadNotifications: 0,
          },
        };
      }
      if (cmd === "save_preferences") {
        savedPrefsRef.current = payload.preferences as UserPreferences;
        return {};
      }
      if (cmd === "site_request") {
        const path = String(payload.path ?? "");
        if (path.includes("categories.json")) {
          return { status: 200, body: JSON.stringify({ category_list: { categories: [] } }) };
        }
        if (path.includes("/u/lucas.json")) {
          return { status: 200, body: JSON.stringify({ user: { id: 1, username: "lucas", name: "Lucas", trust_level: 3 } }) };
        }
        return { status: 200, body: JSON.stringify({ topic_list: { topics: [] }, users: [] }) };
      }
      if (cmd === "get_ech_status") {
        return { mode: "smart_auto", active: false, summary: "系统默认" };
      }
      return {};
    });

    const el = mount(React.createElement(App));
    await act(async () => {
      await new Promise((r) => setTimeout(r, 40));
    });

    // Default: Brand v4 Lin visible (dark -> lin-amber), standard theme active, zero anime mascot
    expect(document.documentElement.classList.contains("lindo-hide-mascot")).toBe(false);
    expect(document.documentElement.classList.contains("lindo-theme-lightweight")).toBe(false);
    expect(el.querySelector('img[src="/brand/lin-amber.svg"]')).not.toBeNull();
    expect(el.querySelector('img[src="/brand/lindo-mark.svg"]')).toBeNull();

    // Open 我的 tab
    const profileBtn = Array.from(el.querySelectorAll("button")).find(
      (b) => b.textContent?.trim() === "我的"
    );
    expect(profileBtn).toBeTruthy();
    await act(async () => {
      profileBtn!.click();
    });

    // Expand 外观与主题 accordion group, then toggle 隐藏看板娘形象
    const appearanceGroupBtn = el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-appearance"]');
    expect(appearanceGroupBtn).toBeTruthy();
    await act(async () => {
      appearanceGroupBtn!.click();
    });

    const hideMascotSwitch = el.querySelector<HTMLButtonElement>(
      'button[role="switch"][aria-label="隐藏看板娘形象"]'
    );
    expect(hideMascotSwitch).toBeTruthy();
    expect(hideMascotSwitch!.getAttribute("aria-checked")).toBe("false");

    await act(async () => {
      hideMascotSwitch!.click();
    });
    expect(savedPrefsRef.current?.hideMascot).toBe(true);
    expect(document.documentElement.classList.contains("lindo-hide-mascot")).toBe(true);
    expect(el.querySelector('img[src="/brand/lindo-mark.svg"]')).toBeNull();

    // Turn 隐藏看板娘形象 back OFF, then switch 界面主题 -> 轻量 and verify auto-linkage!
    await act(async () => {
      hideMascotSwitch!.click();
    });
    expect(savedPrefsRef.current?.hideMascot).toBe(false);
    expect(document.documentElement.classList.contains("lindo-hide-mascot")).toBe(false);

    const styleBtn = Array.from(el.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("界面主题")
    );
    expect(styleBtn).toBeTruthy();
    await act(async () => {
      styleBtn!.click();
    });

    const liteRadio = Array.from(el.querySelectorAll<HTMLButtonElement>('button[role="radio"]')).find(
      (b) => b.textContent?.trim() === "轻量"
    );
    expect(liteRadio).toBeTruthy();
    await act(async () => {
      liteRadio!.click();
    });

    expect(savedPrefsRef.current?.themeStyle).toBe("lightweight");
    expect(document.documentElement.classList.contains("lindo-theme-lightweight")).toBe(true);
    expect(document.documentElement.classList.contains("lindo-hide-mascot")).toBe(true);
    // Lightweight theme also automatically forces zero motion (lindo-reduce-motion) and locks 动态头像与高耗能特效 off
    expect(document.documentElement.classList.contains("lindo-reduce-motion")).toBe(true);
    expect(el.querySelector('img[src="/brand/lindo-mark.svg"]')).toBeNull();
    const animSwitch = el.querySelector<HTMLButtonElement>(
      'button[role="switch"][aria-label="动态头像与高耗能特效"]'
    );
    expect(animSwitch?.getAttribute("aria-checked")).toBe("false");
    expect(animSwitch?.disabled).toBe(true);
    // Description/status note is tucked behind (i) info button instead of cluttering the row title
    expect(el.textContent).not.toContain("轻量主题下已关闭");
    const animInfoBtn = Array.from(el.querySelectorAll<HTMLButtonElement>("button[data-setting-info-btn]")).find(
      (b) => b.getAttribute("aria-label")?.includes("动态头像与高耗能特效")
    );
    expect(animInfoBtn).toBeTruthy();
    await act(async () => {
      animInfoBtn!.click();
    });
    expect(el.textContent).toContain("轻量主题下已关闭");
  });

  it("applies forward/back sub-page transition classes when navigating L1 <-> L2 settings groups", async () => {
    const el = mount(
      React.createElement(ProfileSettingsView, {
        isAuthorized: true,
        isDark: false,
        currentUser: { userId: 1, username: "alice", displayName: "Alice", avatarTemplate: "", trustLevel: 2 },
        savedAccounts: [],
        preferences: { ...DEFAULT_PREFS, themeStyle: "standard", enableAnimations: false },
        readFloors: {},
        drafts: {},
        knownTopics: [],
        onUpdatePreferences: () => {},
        onToggleDark: () => {},
        onRequestLogin: () => {},
        onOpenAuthSheet: () => {},
        onOpenQrLoginSheet: () => {},
        onRequestGuestLogin: () => {},
        onOpenInAppUrl: () => {},
        onRequestLogout: () => {},
        onOpenTopicById: () => {},
        onResumeComposerDraft: () => {},
        onInspectUser: () => {},
        onHistoryCleared: () => {},
        onDraftsChanged: () => {},
        onProfileUpdated: () => {},
      })
    );
    const initialContainer = el.querySelector('[data-profile-container="1"]');
    expect(initialContainer?.classList.contains("lindo-subpage-enter-forward")).toBe(false);
    expect(initialContainer?.classList.contains("lindo-subpage-enter-back")).toBe(false);

    const readingGroupBtn = el.querySelector<HTMLButtonElement>('[data-testid="settings-group-toggle-reading"]');
    expect(readingGroupBtn).toBeTruthy();
    await act(async () => {
      readingGroupBtn!.click();
    });
    const subpageContainer = el.querySelector('[data-profile-container="1"]');
    expect(subpageContainer?.classList.contains("lindo-subpage-enter-forward")).toBe(true);
    expect(el.querySelector('[data-settings-subpage="reading"]')).toBeTruthy();

    const backBtn = el.querySelector<HTMLButtonElement>('[data-testid="settings-subpage-back"]');
    expect(backBtn).toBeTruthy();
    await act(async () => {
      backBtn!.click();
    });
    const backContainer = el.querySelector('[data-profile-container="1"]');
    expect(backContainer?.classList.contains("lindo-subpage-enter-back")).toBe(true);
    expect(el.querySelector('[data-settings-subpage="reading"]')).toBeNull();
  });

  it("renders unified App Logo orbital loader in standard theme and minimal spinner when hideMascot is enabled", () => {
    document.documentElement.classList.add("dark");
    const withMascot = mount(
      React.createElement(
        UiVisualModeProvider,
        { value: resolveUiVisualMode("standard", false) },
        React.createElement(MascotIllustration, {
          pose: "waiting",
          sizePx: 20,
        })
      )
    );
    expect(withMascot.querySelector('[data-logo-loader="1"] .lindo-logo-loader-orbit')).not.toBeNull();
    expect(withMascot.querySelector('img[src="/brand/lin-amber.svg"]')).not.toBeNull();

    act(() => {
      root!.render(
        React.createElement(
          UiVisualModeProvider,
          { value: resolveUiVisualMode("standard", true) },
          React.createElement(MascotIllustration, {
            pose: "waiting",
            sizePx: 20,
          })
        )
      );
    });
    const fallbackSpan = withMascot.querySelector('[data-standard-mascot-fallback="waiting"]');
    expect(fallbackSpan).not.toBeNull();
    expect(fallbackSpan!.querySelector(".lindo-std-spinner")).not.toBeNull();
  });
});
