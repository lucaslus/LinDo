// @vitest-environment jsdom
import React, { act, useState } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  LindoAppIconTile,
  LindoBadge,
  LindoBoostPill,
  LindoBottomNavBar,
  LindoChip,
  LindoCommandSearch,
  LindoConfirmDialog,
  LindoContentBlock,
  LindoCopyAction,
  LindoDatePicker,
  LindoDiscreteSlider,
  LindoExternalLinkDialog,
  LindoFloorActionBar,
  LindoFormatToolbar,
  LindoFullScreenPage,
  LindoImageLightbox,
  LindoLoadFailure,
  LindoMetricStrip,
  LindoModalShell,
  LindoPopoverMenu,
  LindoProgressBar,
  LindoRefreshButton,
  LindoReorderableList,
  LindoSectionHeader,
  LindoSegmentedControl,
  LindoSelectionQuoteBar,
  LindoSettingActionRow,
  LindoSplitPane,
  LindoSwitchSettingRow,
  LindoTabs,
  LindoThemeProvider,
  LindoToastHost,
  LindoTopicRow,
  LindoUploadStatusBar,
  LindoUserIdentityLockup,
  runLindoThemeTransition,
  supportsLindoViewTransition,
} from "../index";
import { BoldIcon, CodeIcon, CompassIcon, HomeIcon, HomeSelectedIcon, ItalicIcon, UserIcon } from "../tokens/iconSpecs";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let container: HTMLDivElement | null = null;
let root: Root | null = null;

function mount(node: React.ReactNode, providerProps?: Partial<React.ComponentProps<typeof LindoThemeProvider>>): HTMLDivElement {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  act(() => {
    root!.render(<LindoThemeProvider {...providerProps}>{node}</LindoThemeProvider>);
  });
  return container;
}

afterEach(() => {
  vi.useRealTimers();
  if (root) {
    act(() => root!.unmount());
    root = null;
  }
  if (container) {
    container.remove();
    container = null;
  }
  document.body.innerHTML = "";
  document.body.style.overflow = "";
  document.documentElement.style.overflow = "";
  document.documentElement.style.overscrollBehavior = "";
  delete document.documentElement.dataset.platform;
  delete document.documentElement.dataset.lindoThemeTransitioning;
  delete (document as unknown as { startViewTransition?: unknown }).startViewTransition;
});

describe("Wave 1 — Upstream Blockers (§3.1 B1–B7)", () => {
  it("B1: acquireBackgroundInert exempts data-lindo-inert-exempt siblings & nested hosts, and LindoToastHost stays interactive over modals", () => {
    const winControls = document.createElement("div");
    winControls.setAttribute("data-lindo-inert-exempt", "true");
    winControls.setAttribute("data-testid", "win-controls");
    document.body.appendChild(winControls);

    const normalBg = document.createElement("div");
    normalBg.setAttribute("data-testid", "normal-bg");
    document.body.appendChild(normalBg);

    const explicitFalse = document.createElement("div");
    explicitFalse.setAttribute("data-lindo-inert-exempt", "false");
    document.body.appendChild(explicitFalse);

    const onToastAction = vi.fn();
    mount(
      <>
        <LindoModalShell open onClose={() => {}} title="设置弹窗" testId="b1-modal">
          <div>内容</div>
        </LindoModalShell>
        <LindoToastHost
          testId="b1-toast-host"
          toasts={[{ id: "t1", message: "已复制", actionLabel: "撤销", onAction: onToastAction }]}
        />
      </>
    );

    expect(winControls.hasAttribute("inert")).toBe(false);
    expect(normalBg.hasAttribute("inert")).toBe(true);
    expect(explicitFalse.hasAttribute("inert")).toBe(true);

    const toastHost = document.body.querySelector<HTMLElement>('[data-testid="b1-toast-host"]')!;
    expect(toastHost.getAttribute("data-lindo-inert-exempt")).toBe("true");
    expect(toastHost.hasAttribute("inert")).toBe(false);

    const undoBtn = Array.from(toastHost.querySelectorAll("button")).find((b) => b.textContent === "撤销")!;
    act(() => {
      undoBtn.click();
    });
    expect(onToastAction).toHaveBeenCalledTimes(1);
  });

  it("B2: supportsLindoViewTransition & runLindoThemeTransition bypass startViewTransition on Linux WebKitGTK", () => {
    const mockVt = vi.fn((cb: () => void) => {
      cb();
      return { ready: Promise.resolve(), finished: Promise.resolve() };
    });
    (document as unknown as { startViewTransition?: typeof mockVt }).startViewTransition = mockVt;

    // Default (macOS / non-linux jsdom) supports View Transition
    expect(supportsLindoViewTransition()).toBe(true);

    // Linux platform attribute blocks View Transition and performs instant update without crashing WebKitGTK
    document.documentElement.dataset.platform = "linux";
    expect(supportsLindoViewTransition()).toBe(false);
    const update = vi.fn();
    runLindoThemeTransition(update, { mode: "crossfade", reduceMotion: false });
    expect(update).toHaveBeenCalledTimes(1);
    expect(mockVt).not.toHaveBeenCalled();
    expect(document.documentElement.dataset.lindoThemeTransitioning).toBeUndefined();

    // Linux WebKitGTK UA string also blocks even without data-platform
    delete document.documentElement.dataset.platform;
    const origUa = Object.getOwnPropertyDescriptor(navigator, "userAgent");
    Object.defineProperty(navigator, "userAgent", {
      configurable: true,
      value: "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
    });
    try {
      expect(supportsLindoViewTransition()).toBe(false);
      runLindoThemeTransition(update, { mode: "ripple", reduceMotion: false });
      expect(update).toHaveBeenCalledTimes(2);
      expect(mockVt).not.toHaveBeenCalled();
    } finally {
      if (origUa) Object.defineProperty(navigator, "userAgent", origUa);
    }
  });

  it("B3: LindoSelectionQuoteBar sets data-selection-quote-popover, triggers on mousedown with preventDefault, and deduplicates click", () => {
    const onQuote = vi.fn();
    const onCopy = vi.fn();
    mount(
      <LindoSelectionQuoteBar
        open
        top={120}
        left={240}
        onQuote={onQuote}
        onCopy={onCopy}
        testId="b3-quote-bar"
      />
    );

    const bar = document.body.querySelector<HTMLElement>('[data-selection-quote-popover="true"]')!;
    expect(bar).not.toBeNull();
    expect(bar.className).toContain("whitespace-nowrap");
    expect(bar.className).toContain("w-max");

    const buttons = bar.querySelectorAll<HTMLButtonElement>("button");
    const quoteBtn = buttons[0];
    const mdEvent = new MouseEvent("mousedown", { bubbles: true, cancelable: true });
    act(() => {
      quoteBtn.dispatchEvent(mdEvent);
    });
    expect(mdEvent.defaultPrevented).toBe(true);
    expect(onQuote).toHaveBeenCalledTimes(1);

    // Immediate subsequent click from same pointer sequence must not double-fire
    act(() => {
      quoteBtn.click();
    });
    expect(onQuote).toHaveBeenCalledTimes(1);

    // Direct keyboard / programmatic click without mousedown fires cleanly
    const copyBtn = buttons[1];
    act(() => {
      copyBtn.click();
    });
    expect(onCopy).toHaveBeenCalledTimes(1);
  });

  it("B4: LindoPopoverMenu supports controlled open, anchorPoint, bottom-edge auto-flip; LindoCommandSearch exposes ariaLabel & hideCloseButton", () => {
    const onOpenChange = vi.fn();
    const onSelect = vi.fn();

    mount(
      <>
        <LindoPopoverMenu
          open
          onOpenChange={onOpenChange}
          anchorPoint={{ x: 200, y: window.innerHeight - 10 }}
          testId="b4-popover"
          items={[
            { id: "a", label: "复制链接", onSelect },
            { id: "b", label: "复制 Markdown", onSelect },
            { id: "c", label: "删除", destructive: true, onSelect },
          ]}
        />
        <LindoCommandSearch
          open
          onClose={() => {}}
          query=""
          onQueryChange={() => {}}
          onSubmitSearch={() => {}}
          hideCloseButton={false}
          testId="b4-search"
        />
      </>
    );

    const menu = document.body.querySelector<HTMLElement>('[data-testid="b4-popover"]')!;
    expect(menu).not.toBeNull();
    expect(menu.getAttribute("data-lindo-placement")).toBe("top");

    const searchModal = document.body.querySelector<HTMLElement>('[data-testid="b4-search"]')!;
    expect(searchModal.getAttribute("aria-label")).toBe("全站搜索");
    expect(searchModal.querySelector('button[aria-label="关闭弹窗"]')).not.toBeNull();
  });

  it("B5 (LD-211): LindoRefreshButton keeps functional spin under reduceMotion unless opted out, and resets done state on resetKey change", () => {
    function RefreshHarness() {
      const [refreshing, setRefreshing] = useState(true);
      const [resetKey, setResetKey] = useState(0);
      return (
        <div>
          <LindoRefreshButton
            refreshing={refreshing}
            resetKey={resetKey}
            onRefresh={() => setRefreshing(true)}
            testId="b5-default"
          />
          <LindoRefreshButton
            refreshing
            keepSpinOnReduceMotion={false}
            onRefresh={() => {}}
            testId="b5-opt-out"
          />
          <LindoRefreshButton
            refreshing
            animated={false}
            onRefresh={() => {}}
            testId="b5-static"
          />
          <button type="button" data-testid="b5-finish" onClick={() => setRefreshing(false)}>
            完成
          </button>
          <button type="button" data-testid="b5-reset" onClick={() => setResetKey((k) => k + 1)}>
            重置
          </button>
        </div>
      );
    }

    const host = mount(<RefreshHarness />, { reduceMotion: true });

    // Under reduceMotion=true: default functional spin stays active (LD-211)
    const defaultBtn = host.querySelector<HTMLButtonElement>('[data-testid="b5-default"]')!;
    expect(defaultBtn.getAttribute("data-lindo-animated")).toBe("true");
    expect(defaultBtn.getAttribute("data-lindo-functional-spin")).toBe("true");
    expect(defaultBtn.querySelector("svg")!.getAttribute("class")).toContain("lindo-refresh-spin");

    // Opt-out via keepSpinOnReduceMotion={false} or animated={false} stops spin
    expect(host.querySelector('[data-testid="b5-opt-out"]')!.getAttribute("data-lindo-animated")).toBe("false");
    expect(host.querySelector('[data-testid="b5-static"]')!.getAttribute("data-lindo-animated")).toBe("false");

    // Finish refreshing -> done state; bumping resetKey clears done state immediately
    act(() => {
      host.querySelector<HTMLButtonElement>('[data-testid="b5-finish"]')!.click();
    });
    expect(defaultBtn.getAttribute("data-lindo-refresh-state")).toBe("done");
    act(() => {
      host.querySelector<HTMLButtonElement>('[data-testid="b5-reset"]')!.click();
    });
    expect(defaultBtn.getAttribute("data-lindo-refresh-state")).toBe("idle");
  });

  it("B6 & B7: LindoBoostPill avatarSlot works without nested buttons; LindoExternalLinkDialog supports 3-tier safe/external/risky", () => {
    const onConfirmSafe = vi.fn();
    const onConfirmRisky = vi.fn();

    const host = mount(
      <>
        <LindoBoostPill
          testId="b6-boost"
          item={{ id: 1, username: "lucas", content: "好棒" }}
          avatarSlot={<span data-testid="custom-boost-avatar">L</span>}
        />
        <LindoExternalLinkDialog
          open
          url="https://docs.github.com/en"
          tier="safe"
          onConfirm={onConfirmSafe}
          onCancel={() => {}}
          testId="b7-safe"
        />
      </>
    );

    expect(host.querySelector('[data-testid="custom-boost-avatar"]')).not.toBeNull();
    expect(host.querySelectorAll("button button").length).toBe(0);

    const safeDialog = document.body.querySelector<HTMLElement>('[data-testid="b7-safe"]')!;
    expect(safeDialog.textContent).toContain("外部链接确认");
    expect(safeDialog.querySelector('[data-lindo-link-tier="safe"]')).not.toBeNull();
    expect(safeDialog.querySelector('[role="checkbox"]')).not.toBeNull();
    const goSafeBtn = Array.from(safeDialog.querySelectorAll("button")).find((b) => b.textContent?.includes("前往链接"))!;
    act(() => {
      goSafeBtn.click();
    });
    expect(onConfirmSafe).toHaveBeenCalledWith(false);

    // Risky tier shows warning banner and hides remember-host checkbox
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoExternalLinkDialog
            open
            url="http://198.51.100.10/phish"
            risky
            onConfirm={onConfirmRisky}
            onCancel={() => {}}
            testId="b7-risky"
          />
        </LindoThemeProvider>
      );
    });
    const riskyDialog = document.body.querySelector<HTMLElement>('[data-testid="b7-risky"]')!;
    expect(riskyDialog.textContent).toContain("注意外部链接风险");
    expect(riskyDialog.querySelector('[data-lindo-link-tier="risky"]')).not.toBeNull();
    expect(riskyDialog.querySelector('[role="checkbox"]')).toBeNull();
  });
});

describe("Wave 1 — 6 New P0 Components (v0.2)", () => {
  it("P0-1 LindoProgressBar: determinate clamping, percent label, and indeterminate mode", () => {
    const host = mount(
      <div>
        <LindoProgressBar progress={0.64} label="下载更新" showPercent tone="success" testId="p0-det" />
        <LindoProgressBar progress={1.5} showPercent testId="p0-clamp" />
        <LindoProgressBar progress={null} label="校验中" testId="p0-indet" />
      </div>
    );

    const detBar = host.querySelector('[data-testid="p0-det"] [role="progressbar"]')!;
    expect(detBar.getAttribute("aria-valuenow")).toBe("64");
    expect(host.querySelector('[data-testid="p0-det"]')!.textContent).toContain("64%");

    const clampBar = host.querySelector('[data-testid="p0-clamp"] [role="progressbar"]')!;
    expect(clampBar.getAttribute("aria-valuenow")).toBe("100");

    const indetBar = host.querySelector('[data-testid="p0-indet"] [role="progressbar"]')!;
    expect(indetBar.hasAttribute("aria-valuenow")).toBe(false);
  });

  it("P0-2 LindoFormatToolbar: two-row layout, active state, undo/redo, selection-safe mousedown, and keyboard navigation", () => {
    const onAction = vi.fn();
    const onUndo = vi.fn();
    const onRedo = vi.fn();

    const host = mount(
      <LindoFormatToolbar
        layout="two-row"
        testId="p0-toolbar"
        activeIds={["bold"]}
        canUndo
        onUndo={onUndo}
        canRedo={false}
        onRedo={onRedo}
        onAction={onAction}
        items={[
          { id: "bold", label: "加粗", icon: BoldIcon, shortcut: "⌘B", row: 1 },
          { id: "italic", label: "斜体", icon: ItalicIcon, row: 1 },
          { id: "code", label: "代码", icon: CodeIcon, row: 2 },
        ]}
      />
    );

    const toolbar = host.querySelector<HTMLElement>('[data-testid="p0-toolbar"]')!;
    expect(toolbar.getAttribute("data-lindo-toolbar-layout")).toBe("two-row");

    const boldBtn = toolbar.querySelector<HTMLButtonElement>('[data-lindo-format-action="bold"]')!;
    expect(boldBtn.getAttribute("aria-pressed")).toBe("true");
    const mdEv = new MouseEvent("mousedown", { bubbles: true, cancelable: true });
    act(() => {
      boldBtn.dispatchEvent(mdEv);
      boldBtn.click();
    });
    expect(mdEv.defaultPrevented).toBe(true);
    expect(onAction).toHaveBeenCalledWith("bold");

    const undoBtn = toolbar.querySelector<HTMLButtonElement>('[data-lindo-format-action="undo"]')!;
    const redoBtn = toolbar.querySelector<HTMLButtonElement>('[data-lindo-format-action="redo"]')!;
    expect(redoBtn.disabled).toBe(true);
    act(() => {
      undoBtn.click();
    });
    expect(onUndo).toHaveBeenCalledTimes(1);

    // ArrowRight moves focus cleanly to next enabled button
    undoBtn.focus();
    act(() => {
      toolbar.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(document.activeElement).toBe(boldBtn);
  });

  it("P0-3 LindoUploadStatusBar (LD-212): pending/uploading/failed/needsVerify states with Verify-Never-Red under IDEAL_RED", () => {
    const onRetry = vi.fn();
    const onCancel = vi.fn();
    const onDismiss = vi.fn();

    const host = mount(
      <div className="flex flex-col gap-2">
        <LindoUploadStatusBar status="pending" fileName="clip.png" onCancel={onCancel} testId="up-pending" />
        <LindoUploadStatusBar status="uploading" fileName="demo.png" progress={0.45} count={3} onCancel={onCancel} testId="up-uploading" />
        <LindoUploadStatusBar status="failed" fileName="huge.png" errorText="网络超时" onRetry={onRetry} onDismiss={onDismiss} testId="up-failed" />
        <LindoUploadStatusBar status="needsVerify" fileName="shot.png" onRetry={onRetry} onDismiss={onDismiss} testId="up-verify" />
      </div>,
      { mode: "light", brandTheme: "IDEAL_RED" }
    );

    expect(host.querySelector('[data-testid="up-uploading"]')!.textContent).toContain("共 3 项");
    expect(host.querySelector('[data-testid="up-uploading"] [role="progressbar"]')!.getAttribute("aria-valuenow")).toBe("45");

    const failedEl = host.querySelector<HTMLElement>('[data-testid="up-failed"]')!;
    expect(failedEl.getAttribute("role")).toBe("alert");
    act(() => {
      Array.from(failedEl.querySelectorAll("button")).find((b) => b.textContent?.includes("重试"))!.click();
      failedEl.querySelector<HTMLButtonElement>('button[aria-label="移除上传提示"]')!.click();
    });
    expect(onRetry).toHaveBeenCalledTimes(1);
    expect(onDismiss).toHaveBeenCalledTimes(1);

    // Verify-Never-Red: needsVerify uses neutral verifyBg + role="status" + tonal button (never primary/red)
    const verifyEl = host.querySelector<HTMLElement>('[data-testid="up-verify"]')!;
    expect(verifyEl.getAttribute("role")).toBe("status");
    expect(verifyEl.style.backgroundColor).toBe("var(--lindo-verify-bg)");
    const verifyCta = Array.from(verifyEl.querySelectorAll("button")).find((b) => b.textContent?.includes("去验证"))!;
    expect(verifyCta.style.backgroundColor).toContain("--lindo-subtle-surface");
  });

  it("P0-4 & P0-5 LindoFullScreenPage + LindoBottomNavBar: top bar, footer, max-5 tabs, badges, centerAction, and lightweightFlat mode", () => {
    const onBack = vi.fn();
    const onSelect = vi.fn();
    const onCenter = vi.fn();

    const host = mount(
      <LindoFullScreenPage
        title="外观设置"
        subtitle="子页面壳"
        onBack={onBack}
        testId="p0-page"
        footer={
          <LindoBottomNavBar
            testId="p0-bnav"
            activeKey="home"
            onSelect={onSelect}
            centerAction={{ label: "发帖", onAction: onCenter }}
            lightweightFlat
            items={[
              { key: "home", label: "首页", icon: HomeIcon, selectedIcon: HomeSelectedIcon },
              { key: "discover", label: "发现", icon: CompassIcon, badgeDot: true },
              { key: "msg", label: "消息", icon: UserIcon, badgeCount: 150 },
              { key: "me", label: "我的", icon: UserIcon },
              { key: "extra1", label: "扩展", icon: UserIcon },
              { key: "extra2", label: "第六项应被截断", icon: UserIcon },
            ]}
          />
        }
      >
        <div>页面正文</div>
      </LindoFullScreenPage>
    );

    const page = host.querySelector<HTMLElement>('[data-testid="p0-page"]')!;
    expect(page.textContent).toContain("外观设置");
    expect(page.textContent).toContain("页面正文");
    act(() => {
      page.querySelector<HTMLButtonElement>('button[aria-label="返回"]')!.click();
    });
    expect(onBack).toHaveBeenCalledTimes(1);

    const nav = host.querySelector<HTMLElement>('[data-testid="p0-bnav"]')!;
    expect(nav.getAttribute("data-lindo-bottom-nav-mode")).toBe("flat");
    expect(nav.textContent).not.toContain("第六项应被截断");
    expect(nav.textContent).toContain("99+");
    expect(nav.querySelector('[data-testid="p0-bnav.tab.home"]')!.getAttribute("aria-current")).toBe("page");

    act(() => {
      nav.querySelector<HTMLButtonElement>('[data-testid="p0-bnav.tab.discover"]')!.click();
      nav.querySelector<HTMLButtonElement>('[data-testid="p0-bnav.center"]')!.click();
    });
    expect(onSelect).toHaveBeenCalledWith("discover");
    expect(onCenter).toHaveBeenCalledTimes(1);
  });

  it("P0-6 LindoUserIdentityLockup (LD-222): normalizes @handle, wraps meta without truncating username, copyableHandle & zero nested buttons", () => {
    const onCopyHandle = vi.fn();
    const onOpenProfile = vi.fn();

    const host = mount(
      <LindoUserIdentityLockup
        variant="hero"
        displayName="Cornfield"
        username="@@Cornfield6892_LongHandle"
        trustLevel={3}
        titleTag="种子用户"
        copyableHandle
        onCopyHandle={onCopyHandle}
        onClick={onOpenProfile}
        actions={<button type="button">关注</button>}
        testId="p0-lockup"
      />
    );

    const lockup = host.querySelector<HTMLElement>('[data-testid="p0-lockup"]')!;
    expect(lockup.textContent).toContain("@Cornfield6892_LongHandle");
    expect(lockup.textContent).not.toContain("@@Cornfield6892_LongHandle");
    expect(lockup.textContent).toContain("Lv.3");
    // Zero nested interactive buttons
    expect(lockup.querySelectorAll("button button").length).toBe(0);
    // Meta line uses flex-wrap so Lv.3 & title wrap rather than squashing @handle
    const metaRow = lockup.querySelector<HTMLElement>('[data-lindo-lockup-meta="true"]')!;
    expect(metaRow.className).toContain("flex-wrap");

    const copyBtn = lockup.querySelector<HTMLButtonElement>('[data-lindo-handle-copyable="true"]')!;
    expect(copyBtn.className).not.toContain("truncate");
    act(() => {
      copyBtn.click();
    });
    expect(onCopyHandle).toHaveBeenCalledWith("@Cornfield6892_LongHandle");
    expect(onOpenProfile).not.toHaveBeenCalled();
  });
});

describe("Wave 1 — §3.2 Existing Component Upgrades", () => {
  it("LindoImageLightbox supports multi-image gallery navigation, keyboard zoom/reset, double-click zoom, and retry on failure", () => {
    const onIndexChange = vi.fn();
    const onRetry = vi.fn();
    const img1 = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
    const img2 = "data:image/gif;base64,R0lGODlhAQABAIAAAAUEBAAAACwAAAAAAQABAAACAkQBADs=";

    mount(
      <LindoImageLightbox
        open
        images={[
          { src: img1, alt: "第一张", caption: "图一说明" },
          { src: img2, alt: "第二张", caption: "图二说明" },
        ]}
        onIndexChange={onIndexChange}
        actions={<button type="button" data-testid="lb-save">保存</button>}
        onClose={() => {}}
        testId="lb-multi"
      />
    );

    const lb = document.body.querySelector<HTMLElement>('[data-testid="lb-multi"]')!;
    expect(lb.querySelector('[data-lindo-lightbox-counter="true"]')!.textContent).toBe("1 / 2");
    expect(lb.querySelector('[data-testid="lb-save"]')).not.toBeNull();

    // Keyboard ArrowRight switches to image 2
    act(() => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(onIndexChange).toHaveBeenCalledWith(1);
    expect(lb.querySelector('[data-lindo-lightbox-counter="true"]')!.textContent).toBe("2 / 2");
    expect(lb.textContent).toContain("图二说明");

    // Keyboard + zooms in, 0 resets to 100%
    act(() => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "+", bubbles: true }));
    });
    expect(lb.textContent).toContain("125%");
    act(() => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "0", bubbles: true }));
    });
    expect(lb.textContent).toContain("100%");

    // Failed state shows retry button
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoImageLightbox open src={img1} failed onRetry={onRetry} onClose={() => {}} testId="lb-fail" />
        </LindoThemeProvider>
      );
    });
    const retryBtn = Array.from(document.body.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("重新加载")
    )!;
    act(() => {
      retryBtn.click();
    });
    expect(onRetry).toHaveBeenCalledTimes(1);
  });

  it("LindoContentBlock supports spoiler reveal, onebox click, callout 6 tones + controlled expanded, and code wrapToggle", () => {
    const onOneboxClick = vi.fn();
    const onExpandedChange = vi.fn();

    const host = mount(
      <div className="flex flex-col gap-2">
        <LindoContentBlock kind="spoiler" testId="cb-spoiler">
          剧透正文
        </LindoContentBlock>
        <LindoContentBlock
          kind="onebox"
          domain="linux.do"
          title="Lindo UI 设计系统"
          onClick={onOneboxClick}
          testId="cb-onebox"
        >
          四端组件库
        </LindoContentBlock>
        <LindoContentBlock
          kind="callout"
          calloutTone="warning"
          title="注意事项"
          collapsible
          expanded={false}
          onExpandedChange={onExpandedChange}
          testId="cb-callout"
        >
          折叠中的警告说明
        </LindoContentBlock>
        <LindoContentBlock kind="code" language="ts" wrapToggle testId="cb-code">
          {"const veryLongLine = 123456;"}
        </LindoContentBlock>
      </div>
    );

    const spoiler = host.querySelector<HTMLElement>('[data-testid="cb-spoiler"]')!;
    expect(spoiler.getAttribute("data-lindo-spoiler-revealed")).toBe("false");
    act(() => {
      spoiler.querySelector("button")!.click();
    });
    expect(spoiler.getAttribute("data-lindo-spoiler-revealed")).toBe("true");

    act(() => {
      host.querySelector<HTMLButtonElement>('[data-testid="cb-onebox"]')!.click();
    });
    expect(onOneboxClick).toHaveBeenCalledTimes(1);

    const callout = host.querySelector<HTMLElement>('[data-testid="cb-callout"]')!;
    expect(callout.getAttribute("data-lindo-callout-tone")).toBe("warning");
    expect(callout.textContent).not.toContain("折叠中的警告说明");
    act(() => {
      callout.querySelector("button")!.click();
    });
    expect(onExpandedChange).toHaveBeenCalledWith(true);

    const codeBlock = host.querySelector<HTMLElement>('[data-testid="cb-code"]')!;
    expect(codeBlock.getAttribute("data-lindo-code-wrapped")).toBe("false");
    act(() => {
      Array.from(codeBlock.querySelectorAll("button")).find((b) => b.textContent?.includes("自动换行"))!.click();
    });
    expect(codeBlock.getAttribute("data-lindo-code-wrapped")).toBe("true");
  });

  it("LindoModalShell busy/expandable/dirtyGuardBanner and LindoConfirmDialog 3-button alternate + errorText", () => {
    const onClose = vi.fn();
    const onAlt = vi.fn();

    mount(
      <>
        <LindoModalShell
          open
          onClose={onClose}
          title="编辑弹窗"
          busy
          expandable
          dirtyGuardBanner={<div>有未保存草稿</div>}
          testId="m-busy"
        >
          <div>内容</div>
        </LindoModalShell>
        <LindoConfirmDialog
          open
          onClose={() => {}}
          onConfirm={() => {}}
          title="离开编辑？"
          alternateLabel="放弃更改"
          onAlternate={onAlt}
          errorText="草稿同步失败"
          testId="c-3btn"
        />
      </>
    );

    const modal = document.body.querySelector<HTMLElement>('[data-testid="m-busy"]')!;
    expect(modal.textContent).toContain("有未保存草稿");
    // Busy blocks Escape
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onClose).not.toHaveBeenCalled();

    // Expandable toggles expanded state
    act(() => {
      modal.querySelector<HTMLButtonElement>('button[aria-label="展开窗口宽度"]')!.click();
    });
    expect(modal.getAttribute("data-lindo-modal-expanded")).toBe("true");

    const confirm = document.body.querySelector<HTMLElement>('[data-testid="c-3btn"]')!;
    expect(confirm.textContent).toContain("草稿同步失败");
    act(() => {
      Array.from(confirm.querySelectorAll("button")).find((b) => b.textContent === "放弃更改")!.click();
    });
    expect(onAlt).toHaveBeenCalledTimes(1);

    // Native <dialog> mode renders a single native <dialog> without nested role="dialog"
    const onNativeClose = vi.fn();
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoModalShell open useNativeDialog onClose={onNativeClose} title="原生顶层对话框" testId="m-native">
            <div>顶层内容</div>
          </LindoModalShell>
        </LindoThemeProvider>
      );
    });
    const nativeEl = document.body.querySelector<HTMLElement>('[data-testid="m-native"]')!;
    expect(nativeEl.tagName).toBe("DIALOG");
    expect(nativeEl.querySelector('[role="dialog"]')).toBeNull();
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onNativeClose).toHaveBeenCalledTimes(1);
  });

  it("LindoToastHost supports pauseOnHover auto-dismiss, secondaryAction, and bottom-left position; LindoCopyAction falls back on clipboard reject", async () => {
    vi.useFakeTimers();
    const onDismiss = vi.fn();
    const origClip = Object.getOwnPropertyDescriptor(navigator, "clipboard");
    Object.defineProperty(navigator, "clipboard", {
      configurable: true,
      value: { writeText: vi.fn().mockRejectedValue(new Error("denied")) },
    });

    try {
      const host = mount(
        <>
          <LindoToastHost
            position="bottom-left"
            pauseOnHover
            onDismiss={onDismiss}
            testId="toast-auto"
            toasts={[{ id: "t-auto", message: "草稿已删除", durationMs: 1000, actionLabel: "撤销", onAction: () => {} }]}
          />
          <LindoCopyAction
            text="https://linux.do"
            secondaryText="[LINUX DO](https://linux.do)"
            secondaryLabel="复制为 Markdown"
            testId="copy-dual"
          />
        </>
      );

      const toastHost = document.body.querySelector<HTMLElement>('[data-testid="toast-auto"]')!;
      expect(toastHost.getAttribute("data-lindo-toast-position")).toBe("bottom-left");
      const toastCard = toastHost.querySelector<HTMLElement>('[role="status"]')!;

      // Hover pauses auto-dismiss timer
      act(() => {
        vi.advanceTimersByTime(500);
        toastCard.dispatchEvent(new MouseEvent("mouseover", { bubbles: true }));
      });
      act(() => {
        vi.advanceTimersByTime(2000);
      });
      expect(onDismiss).not.toHaveBeenCalled();

      // Mouseleave resumes remaining countdown
      act(() => {
        toastCard.dispatchEvent(new MouseEvent("mouseout", { bubbles: true }));
      });
      act(() => {
        vi.advanceTimersByTime(600);
      });
      expect(onDismiss).toHaveBeenCalledWith("t-auto");

      // Clipboard rejection opens readOnly manual fallback input
      const copyBtn = host.querySelector<HTMLButtonElement>('[data-testid="copy-dual"]')!;
      await act(async () => {
        copyBtn.click();
        await Promise.resolve();
      });
      const fallbackInput = host.querySelector<HTMLInputElement>('input[aria-label="手动复制内容"]')!;
      expect(fallbackInput).not.toBeNull();
      expect(fallbackInput.readOnly).toBe(true);
      expect(fallbackInput.value).toBe("https://linux.do");
    } finally {
      if (origClip) Object.defineProperty(navigator, "clipboard", origClip);
      else Reflect.deleteProperty(navigator, "clipboard");
    }
  });

  it("Remaining §3.2 upgrades: SegmentedControl grid, DiscreteSlider preview/ticks, DatePicker range+stepper+time, Tabs pill+reserveWidth, SplitPane resizable, ReorderableList drag+dirtyReset, LoadFailure inline, FloorBar compact, TopicRow readDimmed, MetricStrip wrap-grid, Badge/Chip, SectionHeader, SettingActionRow, SwitchSettingRow, AppIconTile", () => {
    const onReorder = vi.fn();
    const onRange = vi.fn();
    const onDate = vi.fn();
    const onTime = vi.fn();
    const onWidth = vi.fn();
    const onSecondaryFail = vi.fn();
    const onReactionPicker = vi.fn();

    const host = mount(
      <div className="flex flex-col gap-3">
        <LindoSegmentedControl
          layout="grid"
          columns={2}
          value="1h"
          onChange={() => {}}
          options={[
            { value: "1h", label: "近 1 小时" },
            { value: "24h", label: "近 24 小时" },
          ]}
          testId="seg-grid"
        />
        <LindoDiscreteSlider
          value={1.0}
          onCommit={() => {}}
          startLabel="A-"
          endLabel="A+"
          showTicks
          previewContent={(v) => <span data-testid="slider-prev">字号 {v}x</span>}
          steps={[
            { value: 0.88, label: "小" },
            { value: 1.0, label: "标准" },
            { value: 1.28, label: "大" },
          ]}
          testId="slider-up"
        />
        <LindoDatePicker
          mode="range"
          value="2026-12-20"
          endValue="2026-12-25"
          onChange={onDate}
          onRangeChange={onRange}
          includeTime
          timeValue="10:30"
          onTimeChange={onTime}
          showDayStepper
          testId="date-up"
        />
        <LindoTabs
          value="new"
          onChange={() => {}}
          badgeStyle="pill"
          reserveBadgeWidth
          items={[
            { value: "latest", label: "动态" },
            { value: "new", label: "新帖", badge: 120 },
          ]}
          testId="tabs-up"
        />
        <LindoSplitPane
          resizable
          defaultListWidth={320}
          onListWidthChange={onWidth}
          list={<div>列表</div>}
          detail={<div>详情</div>}
          testId="split-up"
        />
        <LindoReorderableList
          showDragHandle
          showResetOnlyWhenDirty
          isDirty={false}
          onReset={() => {}}
          onReorder={onReorder}
          items={[
            { id: "a", label: "第一项" },
            { id: "b", label: "第二项" },
          ]}
          testId="reorder-up"
        />
        <LindoLoadFailure
          variant="inline"
          title="加载受限"
          onRetry={() => {}}
          secondaryActionLabel="诊断"
          onSecondaryAction={onSecondaryFail}
          testId="fail-inline"
        />
        <LindoFloorActionBar
          size="compact"
          reactions={[{ emoji: "👍", count: 3 }]}
          reactionGlyphContent={(r) => <span data-testid="custom-rx">{r.emoji}!</span>}
          onOpenReactionPicker={onReactionPicker}
          testId="floor-compact"
        />
        <LindoTopicRow
          title="已读话题"
          readDimmed
          bookmarked
          watchingLevel="watching"
          testId="topic-dimmed"
        />
        <LindoMetricStrip
          layout="wrap-grid"
          columns={3}
          items={[
            { id: "1", label: "回复", value: 10 },
            { id: "2", label: "浏览", value: 200 },
            { id: "3", label: "获赞", value: 30 },
            { id: "4", label: "收藏", value: 5 },
          ]}
          testId="metric-wrap"
        />
        <LindoBadge kind="count" count={150} testId="badge-cap" />
        <LindoChip dotColor="#059669" testId="chip-dot">
          开发调优
        </LindoChip>
        <LindoSectionHeader title="高级选项" density="compact" testId="sec-compact" />
        <LindoSettingActionRow
          title="版本通道"
          badgeText="BETA"
          dot
          value="v1.1.80"
          highlightValue
          testId="set-action-up"
        />
        <LindoSwitchSettingRow
          title="强制直连"
          inlineStatusNote="已生效"
          checked
          onChange={() => {}}
          testId="set-switch-up"
        />
        <LindoAppIconTile
          baseImageUrl="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
          expressionImageUrl="data:image/gif;base64,R0lGODlhAQABAIAAAAUEBAAAACwAAAAAAQABAAACAkQBADs="
          respectHideMascot
          systemDark={false}
          testId="icon-tile-up"
        />
      </div>
    );

    expect(host.querySelector('[data-testid="seg-grid"]')!.getAttribute("data-lindo-segment-layout")).toBe("grid");
    expect(host.querySelector('[data-testid="slider-prev"]')!.textContent).toBe("字号 1x");
    expect(host.querySelectorAll('[data-lindo-slider-tick]').length).toBe(3);

    // DatePicker +1 day stepper shifts both start & end in range mode
    act(() => {
      host.querySelector<HTMLButtonElement>('button[aria-label="后一天"]')!.click();
    });
    expect(onDate).toHaveBeenCalledWith("2026-12-21");
    expect(onRange).toHaveBeenCalledWith("2026-12-21", "2026-12-26");

    // Tabs reserveBadgeWidth + pill count cap
    const tabs = host.querySelector('[data-testid="tabs-up"]')!;
    expect(tabs.textContent).toContain("99+");
    expect(tabs.querySelectorAll('[data-lindo-tab-badge-slot="true"]').length).toBe(2);

    // SplitPane separator keyboard ArrowRight adjusts width, doubleClick resets
    const sep = host.querySelector<HTMLElement>('[data-testid="split-up"] [role="separator"]')!;
    act(() => {
      sep.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(onWidth).toHaveBeenCalledWith(336);

    // ReorderableList hides reset button when showResetOnlyWhenDirty && !isDirty, and drag handle supports ArrowDown
    const reorder = host.querySelector('[data-testid="reorder-up"]')!;
    expect(reorder.textContent).not.toContain("恢复默认顺序");
    const dragBtn = reorder.querySelector<HTMLButtonElement>('button[aria-label="拖动排序 第一项"]')!;
    act(() => {
      dragBtn.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    });
    expect(onReorder).toHaveBeenCalledWith(["b", "a"]);

    // Inline LoadFailure secondary action
    expect(host.querySelector('[data-testid="fail-inline"]')!.getAttribute("data-lindo-load-failure-variant")).toBe("inline");
    act(() => {
      Array.from(host.querySelectorAll<HTMLButtonElement>('[data-testid="fail-inline"] button')).find(
        (b) => b.textContent === "诊断"
      )!.click();
    });
    expect(onSecondaryFail).toHaveBeenCalledTimes(1);

    // FloorActionBar compact + custom reaction glyph + reaction picker trigger
    expect(host.querySelector('[data-testid="floor-compact"]')!.getAttribute("data-lindo-floor-bar-size")).toBe("compact");
    expect(host.querySelector('[data-testid="custom-rx"]')!.textContent).toBe("👍!");
    act(() => {
      host.querySelector<HTMLButtonElement>('button[aria-label="添加表情回应"]')!.click();
    });
    expect(onReactionPicker).toHaveBeenCalledTimes(1);

    // TopicRow readDimmed, MetricStrip wrap-grid, Badge merged aria-label, Chip dot, SectionHeader compact, SettingActionRow badge+dot, SwitchSettingRow inlineStatusNote, AppIconTile respectHideMascot
    expect(host.querySelector('[data-testid="topic-dimmed"] [data-lindo-read-dimmed="true"]')).not.toBeNull();
    expect(host.querySelector('[data-testid="metric-wrap"]')!.getAttribute("data-lindo-metric-layout")).toBe("wrap-grid");
    expect(host.querySelector('[data-testid="badge-cap"]')!.getAttribute("aria-label")).toBe("150 条未读");
    expect(host.querySelector('[data-testid="chip-dot"] [data-lindo-chip-dot="true"]')).not.toBeNull();
    expect(host.querySelector('[data-testid="sec-compact"]')!.getAttribute("data-lindo-section-density")).toBe("compact");
    expect(host.querySelector('[data-testid="set-action-up"]')!.textContent).toContain("BETA");
    expect(host.querySelector('[data-testid="set-switch-up"]')!.textContent).toContain("已生效");
    expect(host.querySelector('[data-testid="icon-tile-up"] [data-lindo-icon-expression="true"]')).toBeNull();
  });

  it("Verifier P1 fixes: zero nested <button> in LindoTopicRow, ExternalLink 3-tier iconColor, PopoverMenu re-render focus stability, DatePicker includeTime auto-close, UserIdentityLockup valid HTML + touch targets, Lightbox keydown & drag-pan guards", () => {
    // 1. LindoTopicRow with onClick + onSelectCategory + onSelectTag: zero nested <button>
    const onRowClick = vi.fn();
    const onSelectCat = vi.fn();
    const onSelectTag = vi.fn();
    const host = mount(
      <LindoTopicRow
        title="无嵌套按钮话题行"
        authorName="lucas"
        category="开发调优"
        tags={["开源"]}
        onClick={onRowClick}
        onSelectCategory={onSelectCat}
        onSelectTag={onSelectTag}
        testId="p1-topic-row"
      />
    );
    expect(host.querySelectorAll("button button").length).toBe(0);
    const catBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("开发调优")
    )!;
    const tagBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("开源")
    )!;
    const titleBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("无嵌套按钮话题行")
    )!;
    act(() => {
      catBtn.click();
      tagBtn.click();
    });
    expect(onSelectCat).toHaveBeenCalledTimes(1);
    expect(onSelectTag).toHaveBeenCalledWith("开源");
    expect(onRowClick).toHaveBeenCalledTimes(0);
    act(() => {
      titleBtn.click();
    });
    expect(onRowClick).toHaveBeenCalledTimes(1);

    // 2. LindoExternalLinkDialog 3-tier iconColor (safe=success under IDEAL_RED, risky=danger under BAMBOO_GREEN)
    act(() => {
      root!.render(
        <LindoThemeProvider mode="light" brandTheme="IDEAL_RED">
          <LindoExternalLinkDialog
            open
            url="https://docs.github.com"
            tier="safe"
            onConfirm={() => {}}
            onCancel={() => {}}
            testId="p1-ext-safe"
          />
        </LindoThemeProvider>
      );
    });
    const safeIcon = document.body.querySelector<SVGSVGElement>('[data-testid="p1-ext-safe"] header svg')!;
    expect(safeIcon.style.color).toBe("var(--lindo-success)");

    act(() => {
      root!.render(
        <LindoThemeProvider mode="light" brandTheme="BAMBOO_GREEN">
          <LindoExternalLinkDialog
            open
            url="http://198.51.100.1/bad"
            tier="risky"
            onConfirm={() => {}}
            onCancel={() => {}}
            testId="p1-ext-risky"
          />
        </LindoThemeProvider>
      );
    });
    const riskyIcon = document.body.querySelector<SVGSVGElement>('[data-testid="p1-ext-risky"] header svg')!;
    expect(riskyIcon.style.color).toBe("var(--lindo-danger)");

    // 3. LindoPopoverMenu parent re-render with inline anchorPoint / onOpenChange does NOT hijack focus back to item #0
    function PopoverRerenderHarness() {
      const [tick, setTick] = useState(0);
      return (
        <div>
          <button type="button" data-testid="p1-rerender-btn" onClick={() => setTick((n) => n + 1)}>
            重渲染 {tick}
          </button>
          <LindoPopoverMenu
            open
            onOpenChange={() => {}}
            anchorPoint={{ x: 100, y: 100 }}
            testId="p1-stable-menu"
            items={[
              { id: "m1", label: "第一项", onSelect: () => {} },
              { id: "m2", label: "第二项", onSelect: () => {} },
            ]}
          />
        </div>
      );
    }
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <PopoverRerenderHarness />
        </LindoThemeProvider>
      );
    });
    const menuItems = Array.from(
      document.body.querySelectorAll<HTMLButtonElement>('[data-testid="p1-stable-menu"] [role="menuitem"]')
    );
    menuItems[1].focus();
    expect(document.activeElement).toBe(menuItems[1]);
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="p1-rerender-btn"]')!.click();
    });
    expect(document.activeElement).toBe(menuItems[1]);

    // 4. LindoDatePicker with includeTime closes calendar popover after selecting a day
    const onDatePick = vi.fn();
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoDatePicker
            value="2026-12-24"
            onChange={onDatePick}
            includeTime
            timeValue="09:00"
            onTimeChange={() => {}}
            testId="p1-date-time"
          />
        </LindoThemeProvider>
      );
    });
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="p1-date-time"]')!.click();
    });
    expect(document.body.querySelector('[role="dialog"][aria-label="选择日期"]')).not.toBeNull();
    const day10 = Array.from(
      document.body.querySelectorAll<HTMLButtonElement>('[role="dialog"][aria-label="选择日期"] button')
    ).find((b) => b.textContent === "10")!;
    act(() => {
      day10.click();
    });
    expect(onDatePick).toHaveBeenCalledWith("2026-12-10");
    expect(document.body.querySelector('[role="dialog"][aria-label="选择日期"]')).toBeNull();

    // 5. LindoUserIdentityLockup has ZERO <div> inside <button> and carries lindo-touch-target on interactive buttons
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <div>
            <LindoUserIdentityLockup
              displayName="Jedilus"
              username="jedilus"
              trustLevel={3}
              onClick={() => {}}
              testId="p1-lockup-single"
            />
            <LindoUserIdentityLockup
              displayName="Cornfield"
              username="Cornfield6892"
              copyableHandle
              onClick={() => {}}
              testId="p1-lockup-multi"
            />
          </div>
        </LindoThemeProvider>
      );
    });
    const singleLockup = document.querySelector<HTMLElement>('[data-testid="p1-lockup-single"]')!;
    expect(singleLockup.tagName).toBe("BUTTON");
    expect(singleLockup.querySelector("div")).toBeNull();
    expect(singleLockup.className).toContain("lindo-touch-target");

    const multiLockup = document.querySelector<HTMLElement>('[data-testid="p1-lockup-multi"]')!;
    const multiButtons = Array.from(multiLockup.querySelectorAll<HTMLButtonElement>("button"));
    expect(multiButtons.length).toBe(3);
    for (const btn of multiButtons) {
      expect(btn.className).toContain("lindo-touch-target");
    }

    // 6. LindoImageLightbox ignores keydown inside inputs / outside overlays, and disables transition during drag or reduceMotion
    const onIdx = vi.fn();
    const imgA = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
    const imgB = "data:image/gif;base64,R0lGODlhAQABAIAAAAUEBAAAACwAAAAAAQABAAACAkQBADs=";
    act(() => {
      root!.render(
        <LindoThemeProvider reduceMotion>
          <>
            <input data-testid="p1-ext-input" />
            <LindoImageLightbox
              open
              images={[{ src: imgA, alt: "A" }, { src: imgB, alt: "B" }]}
              onIndexChange={onIdx}
              onClose={() => {}}
              testId="p1-lb-guard"
            />
          </>
        </LindoThemeProvider>
      );
    });
    const lbImg = document.body.querySelector<HTMLImageElement>('[data-testid="p1-lb-guard"] img')!;
    // Under reduceMotion=true, transition-transform is suppressed
    expect(lbImg.className).not.toContain("transition-transform");

    // Keydown originating from an <input> must NOT flip the lightbox slide
    const extInput = document.querySelector<HTMLInputElement>('[data-testid="p1-ext-input"]')!;
    act(() => {
      extInput.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(onIdx).not.toHaveBeenCalled();

    // Dragging when zoomed disables transition even when reduceMotion=false
    act(() => {
      root!.render(
        <LindoThemeProvider reduceMotion={false}>
          <LindoImageLightbox
            open
            images={[{ src: imgA, alt: "A" }, { src: imgB, alt: "B" }]}
            onIndexChange={onIdx}
            onClose={() => {}}
            testId="p1-lb-drag"
          />
        </LindoThemeProvider>
      );
    });
    const dragImg = document.body.querySelector<HTMLImageElement>('[data-testid="p1-lb-drag"] img')!;
    expect(dragImg.className).toContain("transition-transform");
    act(() => {
      dragImg.dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    });
    act(() => {
      dragImg.dispatchEvent(new MouseEvent("mousedown", { bubbles: true, cancelable: true, clientX: 50, clientY: 50 }));
    });
    expect(dragImg.getAttribute("data-lindo-lightbox-dragging")).toBe("true");
    expect(dragImg.className).not.toContain("transition-transform");
    act(() => {
      window.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
    });
    expect(dragImg.getAttribute("data-lindo-lightbox-dragging")).toBe("false");
  });
});
