// @vitest-environment jsdom
import React, { useState } from "react";
import { describe, it, expect, afterEach, vi } from "vitest";
import { createRoot } from "react-dom/client";
import { act } from "react";
import {
  applyLindoThemeOverrides,
  LindoBottomSheet,
  LindoBoostPill,
  LindoDatePicker,
  LindoErrorBoundary,
  LindoExpandableSettingRow,
  LindoIcon,
  LindoIconSvg,
  LindoImageLightbox,
  LindoModalShell,
  LindoPageLoader,
  LindoPopoverMenu,
  LindoRefreshButton,
  LindoReorderableList,
  LindoSelect,
  LindoSkeleton,
  LindoSpinner,
  LindoStatusBanner,
  LindoSwitchSettingRow,
  LindoThemeProvider,
  registerLindoCategoryRules,
  registerLindoIcons,
  registerLindoTagRules,
  registerLindoThemePack,
  resetLindoCustomRules,
  resolveLindoCategoryVisual,
  resolveLindoPalette,
  resolveLindoTagVisual,
  unregisterLindoIcon,
  unregisterLindoThemePack,
} from "../index";
import { HomeIcon } from "../tokens/iconSpecs";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let container: HTMLDivElement | null = null;
let root: ReturnType<typeof createRoot> | null = null;

function mount(node: React.ReactNode): HTMLDivElement {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  act(() => {
    root!.render(<LindoThemeProvider reduceMotion>{node}</LindoThemeProvider>);
  });
  return container;
}

afterEach(() => {
  if (root) {
    act(() => root!.unmount());
    root = null;
  }
  if (container) {
    container.remove();
    container = null;
  }
  document.body.style.overflow = "";
  document.documentElement.style.overflow = "";
  document.documentElement.style.overscrollBehavior = "";
  resetLindoCustomRules();
});

describe("Web React P1 Regressions — Overlays, A11y, Tree-shake Icons & ErrorBoundary", () => {
  it("nested overlays isolate Escape to the topmost dialog only and manage scroll lock cleanly", () => {
    const onCloseOuter = vi.fn();
    const onCloseInner = vi.fn();

    function NestedHarness() {
      const [outerOpen, setOuterOpen] = useState(true);
      const [innerOpen, setInnerOpen] = useState(true);
      return (
        <>
          <LindoModalShell
            open={outerOpen}
            onClose={() => {
              onCloseOuter();
              setOuterOpen(false);
            }}
            title="外层弹窗"
            testId="outer-modal"
          >
            <div>Outer Body</div>
          </LindoModalShell>
          <LindoBottomSheet
            open={innerOpen}
            onClose={() => {
              onCloseInner();
              setInnerOpen(false);
            }}
            title="内层抽屉"
            testId="inner-sheet"
          >
            <div>Inner Body</div>
          </LindoBottomSheet>
        </>
      );
    }

    mount(<NestedHarness />);
    expect(document.body.style.overflow).toBe("hidden");
    expect(document.querySelector('[data-testid="outer-modal"]')).not.toBeNull();
    expect(document.querySelector('[data-testid="inner-sheet"]')).not.toBeNull();

    // First Escape closes ONLY the topmost inner sheet, NOT the outer modal
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onCloseInner).toHaveBeenCalledTimes(1);
    expect(onCloseOuter).toHaveBeenCalledTimes(0);
    expect(document.querySelector('[data-testid="inner-sheet"]')).toBeNull();
    expect(document.querySelector('[data-testid="outer-modal"]')).not.toBeNull();
    // Scroll remains locked while outer modal is still open
    expect(document.body.style.overflow).toBe("hidden");

    // Second Escape closes the outer modal and unlocks body scroll
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onCloseOuter).toHaveBeenCalledTimes(1);
    expect(document.body.style.overflow).toBe("");
  });

  it("restores focus to trigger element after modal closes and renders BottomSheet close button without title", () => {
    const onCloseSheet = vi.fn();

    function FocusHarness() {
      const [open, setOpen] = useState(false);
      return (
        <>
          <button type="button" data-testid="trigger-btn" onClick={() => setOpen(true)}>
            打开无标题抽屉
          </button>
          <LindoBottomSheet
            open={open}
            onClose={() => {
              onCloseSheet();
              setOpen(false);
            }}
            testId="untitled-sheet"
          >
            <div className="p-4">纯内容抽屉</div>
          </LindoBottomSheet>
        </>
      );
    }

    mount(<FocusHarness />);
    const trigger = document.querySelector<HTMLButtonElement>('[data-testid="trigger-btn"]')!;
    trigger.focus();
    expect(document.activeElement).toBe(trigger);

    act(() => {
      trigger.click();
    });

    const sheet = document.querySelector('[data-testid="untitled-sheet"]')!;
    expect(sheet).not.toBeNull();
    // Untitled BottomSheet carries fallback aria-label
    expect(sheet.getAttribute("aria-label")).toBe("底部抽屉");
    // Close button MUST still render even when title is omitted
    const closeBtn = sheet.querySelector<HTMLButtonElement>('button[aria-label="关闭抽屉"]');
    expect(closeBtn).not.toBeNull();
    // Focus moved inside sheet
    expect(sheet.contains(document.activeElement)).toBe(true);

    act(() => {
      closeBtn!.click();
    });
    expect(onCloseSheet).toHaveBeenCalledTimes(1);
    expect(document.activeElement).toBe(trigger);
  });

  it("LindoSwitchSettingRow and LindoExpandableSettingRow avoid nested interactive buttons and accidental toggles", () => {
    const onSwitchChange = vi.fn();
    const onHeaderAction = vi.fn();

    const host = mount(
      <div>
        <LindoSwitchSettingRow
          title="强制直连"
          description="绕过共享代理"
          info="仅影响社区接口"
          checked={false}
          onChange={onSwitchChange}
        />
        <LindoExpandableSettingRow
          title="外观主题"
          defaultExpanded
          headerAction={
            <button type="button" data-testid="header-action-btn" onClick={onHeaderAction}>
              重置
            </button>
          }
        >
          <div>内容</div>
        </LindoExpandableSettingRow>
      </div>
    );

    // Zero nested interactive controls inside any button or role="button"
    expect(host.querySelectorAll("button button").length).toBe(0);
    expect(host.querySelectorAll('[role="button"] button, [role="button"] [role="switch"]').length).toBe(0);

    // Clicking the info button opens tip WITHOUT flipping the switch
    const infoBtn = host.querySelector<HTMLButtonElement>('button[aria-label="查看说明"]')!;
    act(() => {
      infoBtn.click();
    });
    expect(onSwitchChange).not.toHaveBeenCalled();
    expect(host.textContent).toContain("仅影响社区接口");

    // Clicking headerAction invokes its callback WITHOUT collapsing the expandable row
    const actionBtn = host.querySelector<HTMLButtonElement>('[data-testid="header-action-btn"]')!;
    act(() => {
      actionBtn.click();
    });
    expect(onHeaderAction).toHaveBeenCalledTimes(1);
    expect(host.textContent).toContain("内容");
  });

  it("supports tree-shakeable icon spec prop, LindoImageLightbox Escape, LindoErrorBoundary, and resetLindoCustomRules", () => {
    const onLightboxClose = vi.fn();

    function Boom(): React.ReactElement {
      throw new Error("boom-test");
    }

    const consoleErrorSpy = vi.spyOn(console, "error").mockImplementation(() => {});
    try {
      const host = mount(
        <div>
          <LindoIcon spec={HomeIcon} label="首页图标" />
          <LindoImageLightbox open src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" onClose={onLightboxClose} />
          <LindoErrorBoundary title="局部异常">
            <Boom />
          </LindoErrorBoundary>
        </div>
      );

      expect(host.querySelector('svg[aria-label="首页图标"]')).not.toBeNull();
      expect(host.textContent).toContain("局部异常");
      expect(host.textContent).toContain("boom-test");

      act(() => {
        document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
      });
      expect(onLightboxClose).toHaveBeenCalledTimes(1);
    } finally {
      consoleErrorSpy.mockRestore();
    }

    // resetLindoCustomRules clears custom category & tag rules cleanly
    registerLindoCategoryRules([
      { id: "tmp-cat", iconKey: "tmp", iconName: "Rocket", color: "#123456", keywords: ["临时版块"], restricted: false },
    ]);
    registerLindoTagRules([
      { id: "tmp-tag", iconName: "Rocket", color: "#123456", exact: ["临时标签"], contains: [], exactLower: [] },
    ]);
    expect(resolveLindoCategoryVisual("临时版块").iconName).toBe("Rocket");
    expect(resolveLindoTagVisual("临时标签")?.iconName).toBe("Rocket");

    resetLindoCustomRules();
    expect(resolveLindoCategoryVisual("临时版块").iconName).not.toBe("Rocket");
    expect(resolveLindoTagVisual("临时标签")).toBeNull();
  });

  it("PopoverMenu, Select, and DatePicker inside a ModalShell join the LIFO Escape stack without closing the modal", () => {
    const onModalClose = vi.fn();

    function PopoverInModalHarness() {
      const [modalOpen, setModalOpen] = useState(true);
      const [sel, setSel] = useState<"a" | "b">("a");
      const [date, setDate] = useState("2026-12-24");
      return (
        <LindoModalShell
          open={modalOpen}
          onClose={() => {
            onModalClose();
            setModalOpen(false);
          }}
          testId="host-modal"
        >
          <LindoPopoverMenu
            testId="inner-popover"
            trigger={(props) => (
              <button type="button" data-testid="open-popover" {...props}>
                菜单
              </button>
            )}
            items={[{ id: "copy", label: "复制", onSelect: () => {} }]}
          />
          <LindoSelect
            testId="inner-select"
            value={sel}
            onChange={setSel}
            options={[
              { value: "a", label: "选项 A" },
              { value: "b", label: "选项 B" },
            ]}
          />
          <LindoDatePicker testId="inner-date" value={date} onChange={setDate} />
        </LindoModalShell>
      );
    }

    mount(<PopoverInModalHarness />);
    const modal = document.querySelector('[data-testid="host-modal"]')!;
    expect(modal.getAttribute("aria-label")).toBe("对话框");

    // 1. Open PopoverMenu -> Escape closes ONLY PopoverMenu
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="open-popover"]')!.click();
    });
    expect(document.querySelector('[data-testid="inner-popover"]')).not.toBeNull();
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(document.querySelector('[data-testid="inner-popover"]')).toBeNull();
    expect(onModalClose).toHaveBeenCalledTimes(0);

    // 2. Open Select -> Escape closes ONLY Select
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="inner-select"]')!.click();
    });
    expect(document.querySelector('[role="listbox"]')).not.toBeNull();
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(document.querySelector('[role="listbox"]')).toBeNull();
    expect(onModalClose).toHaveBeenCalledTimes(0);

    // 3. Open DatePicker -> Escape closes ONLY DatePicker
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="inner-date"]')!.click();
    });
    expect(document.querySelector('[aria-label="选择日期"]')).not.toBeNull();
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(document.querySelector('[aria-label="选择日期"]')).toBeNull();
    expect(onModalClose).toHaveBeenCalledTimes(0);

    // 4. Final Escape closes host modal
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onModalClose).toHaveBeenCalledTimes(1);
  });

  it("LindoBoostPill avoids nested interactive buttons and exposes separate expand, inspect, and delete controls", () => {
    const onInspect = vi.fn();
    const onDelete = vi.fn();
    const host = mount(
      <LindoBoostPill
        testId="boost-pill"
        item={{ id: "b1", username: "lucas", content: "赞一个", canDelete: true }}
        onInspectUser={onInspect}
        onDelete={onDelete}
      />
    );

    expect(host.querySelectorAll("button button").length).toBe(0);
    expect(host.querySelectorAll('[role="button"] button').length).toBe(0);

    const pill = host.querySelector('[data-testid="boost-pill"]')!;
    const toggleBtn = pill.querySelector<HTMLButtonElement>("button[aria-expanded]")!;
    act(() => {
      toggleBtn.click();
    });
    expect(toggleBtn.getAttribute("aria-expanded")).toBe("true");

    const userBtn = Array.from(pill.querySelectorAll("button")).find((b) => b.textContent?.includes("@lucas"))!;
    act(() => {
      userBtn.click();
    });
    expect(onInspect).toHaveBeenCalledWith("lucas");

    const delBtn = pill.querySelector<HTMLButtonElement>('button[aria-label="删除短评"]')!;
    act(() => {
      delBtn.click();
    });
    expect(onDelete).toHaveBeenCalledWith("b1");
  });

  it("focus trap skips hidden/inert controls and non-topmost close never steals focus from active topmost modal", () => {
    function StackedFocusHarness() {
      const [outerOpen, setOuterOpen] = useState(true);
      const [innerOpen, setInnerOpen] = useState(true);
      return (
        <>
          <button type="button" data-testid="bg-trigger">背景按钮</button>
          <LindoModalShell open={outerOpen} onClose={() => setOuterOpen(false)} title="外层" testId="outer-f">
            <button type="button" hidden data-testid="hidden-btn">隐藏</button>
            <button type="button" style={{ display: "none" }} data-testid="none-btn">不显示</button>
            <button type="button" data-testid="outer-visible">外层可见</button>
          </LindoModalShell>
          <LindoModalShell open={innerOpen} onClose={() => setInnerOpen(false)} title="内层" testId="inner-f">
            <button type="button" data-testid="close-outer-only" onClick={() => setOuterOpen(false)}>
              关闭底层
            </button>
          </LindoModalShell>
          <LindoIconSvg spec={HomeIcon} label="纯树摇图标" />
        </>
      );
    }

    mount(<StackedFocusHarness />);
    const innerBtn = document.querySelector<HTMLButtonElement>('[data-testid="close-outer-only"]')!;
    innerBtn.focus();
    expect(document.activeElement).toBe(innerBtn);

    // Closing the background (non-topmost) modal MUST NOT steal focus away from the active topmost inner modal
    act(() => {
      innerBtn.click();
    });
    expect(document.querySelector('[data-testid="outer-f"]')).toBeNull();
    expect(document.querySelector('[data-testid="inner-f"]')?.contains(document.activeElement)).toBe(true);
    expect(document.querySelector('svg[aria-label="纯树摇图标"]')).not.toBeNull();
  });

  it("focus trap skips descendants inside display:none ancestors and PopoverMenu/Select support Arrow/Home/End navigation", () => {
    const onReorder = vi.fn();

    function KeyboardNavHarness() {
      const [sel, setSel] = useState<"a" | "b" | "c">("a");
      return (
        <div>
          <LindoModalShell open onClose={() => {}} title="焦点测试" testId="ancestor-modal">
            <div style={{ display: "none" }}>
              <button type="button" data-testid="ancestor-hidden-btn">
                祖先隐藏按钮
              </button>
            </div>
            <button type="button" data-testid="real-first-btn">
              真实可见按钮
            </button>
          </LindoModalShell>

          <LindoPopoverMenu
            testId="kbd-menu"
            trigger={(props) => (
              <button type="button" data-testid="kbd-menu-trigger" {...props}>
                打开菜单
              </button>
            )}
            items={[
              { id: "m1", label: "第一项", onSelect: () => {} },
              { id: "m2", label: "禁用项", disabled: true, onSelect: () => {} },
              { id: "m3", label: "第三项", onSelect: () => {} },
            ]}
          />

          <LindoSelect
            testId="kbd-select"
            value={sel}
            onChange={setSel}
            options={[
              { value: "a", label: "选项 A" },
              { value: "b", label: "选项 B" },
              { value: "c", label: "选项 C" },
            ]}
          />

          <LindoReorderableList
            items={[
              { id: "home", label: "首页", locked: true },
              { id: "discover", label: "发现" },
            ]}
            onReorder={onReorder}
          />
        </div>
      );
    }

    mount(<KeyboardNavHarness />);

    // 1. Descendant inside display:none ancestor must NOT receive initial focus trap focus
    expect(document.activeElement).not.toBe(
      document.querySelector('[data-testid="ancestor-hidden-btn"]')
    );

    // 2. PopoverMenu ArrowDown skips disabled item and moves focus from m1 -> m3, Home -> m1, End -> m3
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="kbd-menu-trigger"]')!.click();
    });
    const menu = document.querySelector<HTMLDivElement>('[data-testid="kbd-menu"]')!;
    const menuItems = Array.from(menu.querySelectorAll<HTMLButtonElement>('[role="menuitem"]:not([disabled])'));
    expect(menuItems.length).toBe(2);
    menuItems[0].focus();
    act(() => {
      menu.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    });
    expect(document.activeElement).toBe(menuItems[1]);
    act(() => {
      menu.dispatchEvent(new KeyboardEvent("keydown", { key: "Home", bubbles: true }));
    });
    expect(document.activeElement).toBe(menuItems[0]);

    // 3. LindoSelect ArrowDown navigates listbox options
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="kbd-select"]')!.click();
    });
    const listbox = document.querySelector<HTMLDivElement>('[role="listbox"]')!;
    const opts = Array.from(listbox.querySelectorAll<HTMLButtonElement>('[role="option"]'));
    opts[0].focus();
    act(() => {
      listbox.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    });
    expect(document.activeElement).toBe(opts[1]);
    act(() => {
      listbox.dispatchEvent(new KeyboardEvent("keydown", { key: "End", bubbles: true }));
    });
    expect(document.activeElement).toBe(opts[2]);

    // 4. Non-locked item cannot move above locked item
    const moveDiscoverUp = document.querySelector<HTMLButtonElement>('button[aria-label="上移 发现"]')!;
    expect(moveDiscoverUp.disabled).toBe(true);
    act(() => {
      moveDiscoverUp.click();
    });
    expect(onReorder).not.toHaveBeenCalled();
  });

  it("R4-01 / R4-03 / R4-05: verify banner CTA is neutral tonal, runtime verifyTint injection is blocked, and ArrowUp focuses last menu item", () => {
    // R4-01: Verify banner CTA button uses neutral tonalPill (never brand-accent publishBg which turns red under IDEAL_RED)
    const host = mount(
      <LindoThemeProvider mode="light" brandTheme="IDEAL_RED">
        <LindoStatusBanner
          kind="verify"
          title="正在进行安全确认"
          actionLabel="去验证"
          onAction={() => {}}
        />
        <LindoPopoverMenu
          testId="r4-arrowup-menu"
          trigger={(props) => (
            <button type="button" data-testid="r4-arrowup-trigger" {...props}>
              菜单
            </button>
          )}
          items={[
            { id: "a", label: "第一项", onSelect: () => {} },
            { id: "b", label: "第二项", onSelect: () => {} },
            { id: "c", label: "最后一项", onSelect: () => {} },
          ]}
        />
      </LindoThemeProvider>
    );
    const verifyBtn = Array.from(host.querySelectorAll("button")).find((b) => b.textContent?.includes("去验证"))!;
    expect(verifyBtn.style.backgroundColor).toContain("--lindo-subtle-surface");
    expect(verifyBtn.style.backgroundColor).not.toContain("--lindo-publish-bg");

    // R4-03: Runtime ThemePack & overrides cast injection of verifyTint or verifyBg MUST be ignored
    const basePal = resolveLindoPalette({ mode: "light", brandTheme: "IDEAL_RED" });
    const maliciousOverrides = {
      semantic: {
        verifyTint: "#FF0000",
        verifyBg: "#EF4444",
      },
    } as unknown as Parameters<typeof applyLindoThemeOverrides>[3];
    const resolvedFromOverrides = applyLindoThemeOverrides(basePal, "light", null, maliciousOverrides);
    expect(resolvedFromOverrides.cssVars["--lindo-verify-tint"]).toBeUndefined();
    expect(resolvedFromOverrides.cssVars["--lindo-verify-bg"]).toBeUndefined();
    expect(resolvedFromOverrides.palette.verifyTint).toBe("#92400E");
    expect(resolvedFromOverrides.palette.verifyBg).toBe("#E5E7EB");

    const maliciousPack = {
      id: "malicious_red_verify",
      label: "恶意覆盖测试",
      semantic: {
        light: {
          verifyTint: "#DC2626",
          verifyBg: "#FEE2E2",
        },
      },
    } as unknown as Parameters<typeof applyLindoThemeOverrides>[2];
    const resolvedFromPack = applyLindoThemeOverrides(basePal, "light", maliciousPack, null);
    expect(resolvedFromPack.cssVars["--lindo-verify-tint"]).toBeUndefined();
    expect(resolvedFromPack.cssVars["--lindo-verify-bg"]).toBeUndefined();
    expect(resolvedFromPack.palette.verifyTint).toBe("#92400E");
    expect(resolvedFromPack.palette.verifyBg).toBe("#E5E7EB");

    // R4-05: ArrowUp when focus is NOT on a menuitem lands on the LAST item (not skipping it)
    act(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="r4-arrowup-trigger"]')!.click();
    });
    const menu = document.querySelector<HTMLDivElement>('[data-testid="r4-arrowup-menu"]')!;
    const items = Array.from(menu.querySelectorAll<HTMLButtonElement>('[role="menuitem"]'));
    expect(items.length).toBe(3);
    (document.body as HTMLElement).focus();
    act(() => {
      menu.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true }));
    });
    expect(document.activeElement).toBe(items[2]);
  });

  it("Motion controls: animated prop, global loading defaults, reduceMotion override, Web skeleton pulse & theme-linked LindoPageLoader", () => {
    // 1. Default animated = true -> Spinner, Skeleton, RefreshButton animate with canonical classes
    const host = mount(
      <LindoThemeProvider>
        <LindoSpinner label="默认加载" />
        <LindoSkeleton width={120} height={12} />
        <LindoRefreshButton refreshing onRefresh={() => {}} />
        <LindoSpinner label="静态加载" animated={false} />
        <LindoSkeleton width={120} height={12} animated={false} />
        <LindoRefreshButton refreshing animated={false} onRefresh={() => {}} label="静态刷新" />
        <LindoPageLoader testId="loader-default" label="加载话题中" />
      </LindoThemeProvider>
    );

    const spinners = host.querySelectorAll('svg[role="status"]');
    expect(spinners[0].getAttribute("data-lindo-animated")).toBe("true");
    expect(spinners[0].getAttribute("class")).toContain("lindo-spin");
    expect(spinners[1].getAttribute("data-lindo-animated")).toBe("false");
    expect(spinners[1].getAttribute("class")).not.toContain("lindo-spin");

    const skeletons = host.querySelectorAll('span[aria-hidden="true"][data-lindo-animated]');
    expect(skeletons[0].getAttribute("data-lindo-animated")).toBe("true");
    expect(skeletons[0].className).toContain("lindo-skeleton-pulse");
    expect(skeletons[1].getAttribute("data-lindo-animated")).toBe("false");
    expect(skeletons[1].className).not.toContain("lindo-skeleton-pulse");

    const refreshBtns = host.querySelectorAll('button[data-lindo-refresh-state="spinning"]');
    expect(refreshBtns[0].getAttribute("data-lindo-animated")).toBe("true");
    expect(refreshBtns[0].querySelector("svg")!.getAttribute("class")).toContain("lindo-refresh-spin");
    expect(refreshBtns[1].getAttribute("data-lindo-animated")).toBe("false");
    expect(refreshBtns[1].querySelector("svg")!.getAttribute("class")).not.toContain("lindo-refresh-spin");

    const defaultLoader = host.querySelector('[data-testid="loader-default"]')!;
    expect(defaultLoader.getAttribute("data-lindo-loader-variant")).toBe("brand");
    expect(defaultLoader.getAttribute("data-lindo-animated")).toBe("true");

    // 2. Global reduceMotion ALWAYS overrides explicit animated={true}; global components.loading.renderPageIndicator works
    const host2 = mount(
      <LindoThemeProvider
        reduceMotion
        components={{
          loading: {
            animated: true,
            renderPageIndicator: ({ animated }) => (
              <span data-testid="custom-theme-loader" data-anim={String(animated)}>
                节日主题加载中
              </span>
            ),
          },
        }}
      >
        <LindoSpinner animated label="降动效加载" />
        <LindoPageLoader testId="loader-theme-custom" animated label="正在进入主题" />
        <LindoPageLoader testId="loader-local-custom" indicator={<span data-testid="local-ind">自定义</span>} />
      </LindoThemeProvider>
    );

    expect(host2.querySelector('svg[aria-label="降动效加载"]')!.getAttribute("data-lindo-animated")).toBe("false");
    expect(host2.querySelector('[data-testid="loader-theme-custom"]')!.getAttribute("data-lindo-loader-variant")).toBe("theme-custom");
    expect(host2.querySelector('[data-testid="custom-theme-loader"]')!.getAttribute("data-anim")).toBe("false");
    expect(host2.querySelector('[data-testid="loader-local-custom"]')!.getAttribute("data-lindo-loader-variant")).toBe("custom");
    expect(host2.querySelector('[data-testid="local-ind"]')).not.toBeNull();

    // 3. ThemePack extensions.loadingVariant & extensions.loadingIcon linkage
    registerLindoIcons({
      FestiveStar: { category: "seasonal", viewBox: "0 0 24 24", paths: [{ d: "M12 2L15 9L22 12L15 15L12 22L9 15L2 12L9 9Z" }] },
    });
    registerLindoThemePack({
      id: "festive_loader_test",
      label: "节日加载测试包",
      extensions: { loadingVariant: "brand", loadingIcon: "FestiveStar" },
    });
    try {
      const host3 = mount(
        <LindoThemeProvider themePack="festive_loader_test">
          <LindoPageLoader testId="loader-pack-icon" label="节日加载" />
          <LindoPageLoader testId="loader-explicit-spinner" variant="spinner" label="强制线性" />
        </LindoThemeProvider>
      );
      const packLoader = host3.querySelector('[data-testid="loader-pack-icon"]')!;
      expect(packLoader.getAttribute("data-lindo-loader-variant")).toBe("brand");
      expect(packLoader.innerHTML).toContain("M12 2L15 9L22 12");
      expect(host3.querySelector('[data-testid="loader-explicit-spinner"]')!.getAttribute("data-lindo-loader-variant")).toBe("spinner");
    } finally {
      unregisterLindoThemePack("festive_loader_test");
      unregisterLindoIcon("FestiveStar");
    }

    // 4. Built-in ThemePack loadingStyle linkage (warm_paper -> ink-pulse, oled_midnight -> hairline-orbit, winter_hearth -> ember-snow)
    const paperHost = mount(
      <LindoThemeProvider themePack="warm_paper">
        <LindoPageLoader testId="loader-paper" label="书页加载" />
        <LindoPageLoader testId="loader-override" loadingStyle="lantern-glow" label="春节覆盖" />
      </LindoThemeProvider>
    );
    expect(paperHost.querySelector('[data-testid="loader-paper"]')!.getAttribute("data-lindo-loader-style")).toBe("ink-pulse");
    expect(paperHost.querySelector('[data-testid="loader-override"]')!.getAttribute("data-lindo-loader-style")).toBe("lantern-glow");

    const oledHost = mount(
      <LindoThemeProvider themePack="oled_midnight">
        <LindoPageLoader testId="loader-oled" label="极夜加载" />
      </LindoThemeProvider>
    );
    expect(oledHost.querySelector('[data-testid="loader-oled"]')!.getAttribute("data-lindo-loader-style")).toBe("hairline-orbit");

    const winterHost = mount(
      <LindoThemeProvider themePack="winter_hearth">
        <LindoPageLoader testId="loader-winter" label="冬夜加载" />
      </LindoThemeProvider>
    );
    expect(winterHost.querySelector('[data-testid="loader-winter"]')!.getAttribute("data-lindo-loader-style")).toBe("ember-snow");
  });
});
