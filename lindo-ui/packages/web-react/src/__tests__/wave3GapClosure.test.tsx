// @vitest-environment jsdom
import React, { act, useState } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  applyLindoThemeOverrides,
  LindoActionSheet,
  LindoActivityRow,
  LindoBadge,
  LindoBoostPill,
  LindoBottomNavBar,
  LindoDatePicker,
  LindoDateRangeBar,
  LindoEarlierRepliesDivider,
  LindoFileAttachmentCard,
  LindoFloatingEdgeFab,
  LindoFloatingGlassBar,
  LindoIcon,
  LindoInlineConfirmBar,
  LindoInTopicFindBar,
  LindoNewItemsPill,
  LindoPinnedTopicsBar,
  LindoPopoverMenu,
  LindoPullRefreshContainer,
  LindoQuickEntryTile,
  LindoReactionPicker,
  LindoShortcutGuide,
  LindoSideRail,
  LindoThemeProvider,
  LindoTopicMapStrip,
  resolveLindoPalette,
  runLindoThemeTransition,
} from "../index";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let container: HTMLDivElement | null = null;
let root: Root | null = null;

function mount(
  node: React.ReactNode,
  providerProps?: Partial<React.ComponentProps<typeof LindoThemeProvider>>
): HTMLDivElement {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
  act(() => {
    root!.render(<LindoThemeProvider {...providerProps}>{node}</LindoThemeProvider>);
  });
  return container;
}

function assertCleanButtonSemantics(rootEl: ParentNode): void {
  const buttons = Array.from(rootEl.querySelectorAll("button"));
  for (const btn of buttons) {
    expect(btn.querySelector("button")).toBeNull();
    expect(btn.querySelector("div")).toBeNull();
  }
}

function makeTouchEvent(type: string, clientX: number, clientY: number): Event {
  const ev = new Event(type, { bubbles: true, cancelable: true });
  Object.defineProperty(ev, "touches", {
    value: type === "touchend" || type === "touchcancel" ? [] : [{ clientX, clientY }],
  });
  return ev;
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
});

describe("Wave 3 (v0.4) · 15 P2 components behavioral contract", () => {
  it("1. LindoInTopicFindBar guards IME Enter/Shift+Enter/Escape, formats counts, and disables Prev/Next at 0 matches", () => {
    const onPrev = vi.fn();
    const onNext = vi.fn();
    const onClose = vi.fn();
    const onToggleCase = vi.fn();

    const host = mount(
      <LindoInTopicFindBar
        query="ECH"
        onQueryChange={() => {}}
        activeMatch={2}
        totalMatches={5}
        caseSensitive
        onToggleCaseSensitive={onToggleCase}
        onPrev={onPrev}
        onNext={onNext}
        onClose={onClose}
        testId="find-bar"
      />
    );

    assertCleanButtonSemantics(host);
    expect(host.textContent).toContain("2/5");

    const input = host.querySelector<HTMLInputElement>('input[type="search"]')!;
    // IME Enter ignored
    act(() => {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", isComposing: true, bubbles: true }));
    });
    expect(onNext).toHaveBeenCalledTimes(0);

    // Enter -> next, Shift+Enter -> prev, Escape -> close
    act(() => {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", shiftKey: true, bubbles: true }));
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onNext).toHaveBeenCalledTimes(1);
    expect(onPrev).toHaveBeenCalledTimes(1);
    expect(onClose).toHaveBeenCalledTimes(1);

    // Zero matches disables Prev/Next and displays 无匹配
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoInTopicFindBar
            query="不存在"
            onQueryChange={() => {}}
            activeMatch={0}
            totalMatches={0}
            onPrev={onPrev}
            onNext={onNext}
            onClose={onClose}
          />
        </LindoThemeProvider>
      );
    });
    expect(host.textContent).toContain("无匹配");
    expect(host.querySelector<HTMLButtonElement>('button[aria-label="上一个匹配"]')!.disabled).toBe(true);
    expect(host.querySelector<HTMLButtonElement>('button[aria-label="下一个匹配"]')!.disabled).toBe(true);
  });

  it("2. LindoSideRail supports roving keyboard focus, merged badge ARIA labels, and inert/Escape flyout", () => {
    const onCloseFlyout = vi.fn();

    function Demo() {
      const [activeKey, setActiveKey] = useState("home");
      const [flyoutOpen, setFlyoutOpen] = useState(false);
      return (
        <div>
          <button type="button" data-testid="open-flyout" onClick={() => setFlyoutOpen(true)}>
            打开浮层
          </button>
          <LindoSideRail
            activeKey={activeKey}
            onSelect={setActiveKey}
            items={[
              { key: "home", label: "首页", icon: "Home", selectedIcon: "HomeSelected" },
              { key: "msg", label: "消息", icon: "Bell", badgeCount: 120 },
              { key: "me", label: "我的", icon: "User", badgeDot: true },
            ]}
            flyoutOpen={flyoutOpen}
            flyoutContent={<div>侧栏扩展面板</div>}
            onCloseFlyout={() => {
              onCloseFlyout();
              setFlyoutOpen(false);
            }}
            testId="side-rail"
          />
        </div>
      );
    }

    const host = mount(<Demo />);
    assertCleanButtonSemantics(host);

    const msgBtn = host.querySelector<HTMLButtonElement>('[data-lindo-rail-key="msg"]')!;
    expect(msgBtn.getAttribute("aria-label")).toBe("消息，99+ 条未读");

    // ArrowDown moves DOM focus and selection twice
    const homeBtn = host.querySelector<HTMLButtonElement>('[data-lindo-rail-key="home"]')!;
    act(() => homeBtn.focus());
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    });
    expect(document.activeElement).toBe(msgBtn);
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    });
    const meBtn = host.querySelector<HTMLButtonElement>('[data-lindo-rail-key="me"]')!;
    expect(document.activeElement).toBe(meBtn);

    // Closed flyout is hidden & inert
    const flyout = host.querySelector<HTMLElement>('[data-lindo-rail-flyout="true"]')!;
    expect(flyout.hidden).toBe(true);
    expect(flyout.hasAttribute("inert")).toBe(true);

    // Opening flyout removes inert; Escape closes it
    act(() => host.querySelector<HTMLButtonElement>('[data-testid="open-flyout"]')!.click());
    expect(flyout.hidden).toBe(false);
    expect(flyout.hasAttribute("inert")).toBe(false);
    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onCloseFlyout).toHaveBeenCalledTimes(1);
  });

  it("3. LindoFloatingEdgeFab composes LindoFloatingGlassBar, snaps edges on drag without accidental click, and cancels safely", () => {
    const onClick = vi.fn();
    const onEdgeChange = vi.fn();

    const host = mount(
      <LindoFloatingEdgeFab
        edge="right"
        yRatio={0.75}
        onClick={onClick}
        onEdgeChange={onEdgeChange}
        testId="edge-fab"
      />
    );

    assertCleanButtonSemantics(host);
    expect(host.querySelector(".lindo-glass-bar")).not.toBeNull();

    const fabRoot = host.querySelector<HTMLElement>('[data-testid="edge-fab"]')!;
    const fabBtn = fabRoot.querySelector<HTMLButtonElement>("button")!;

    // Plain click fires onClick
    act(() => fabBtn.click());
    expect(onClick).toHaveBeenCalledTimes(1);

    // Drag >= 8px snaps to left edge and suppresses accidental click
    act(() => {
      fabRoot.dispatchEvent(new MouseEvent("pointerdown", { clientX: 900, clientY: 500, bubbles: true }));
      fabRoot.dispatchEvent(new MouseEvent("pointermove", { clientX: 120, clientY: 400, bubbles: true }));
      fabRoot.dispatchEvent(new MouseEvent("pointerup", { clientX: 120, clientY: 400, bubbles: true }));
      fabBtn.click();
    });
    expect(onEdgeChange).toHaveBeenCalledTimes(1);
    expect(onEdgeChange.mock.calls[0]![0]).toBe("left");
    expect(onClick).toHaveBeenCalledTimes(1);

    // pointercancel never calls onEdgeChange; subsequent normal tap still works (no stale suppressClickRef)
    act(() => {
      fabRoot.dispatchEvent(new MouseEvent("pointerdown", { clientX: 100, clientY: 300, bubbles: true }));
      fabRoot.dispatchEvent(new MouseEvent("pointermove", { clientX: 800, clientY: 300, bubbles: true }));
      fabRoot.dispatchEvent(new MouseEvent("pointercancel", { clientX: 800, clientY: 300, bubbles: true }));
    });
    expect(onEdgeChange).toHaveBeenCalledTimes(1);
    act(() => {
      fabRoot.dispatchEvent(new MouseEvent("pointerdown", { clientX: 100, clientY: 300, bubbles: true }));
      fabRoot.dispatchEvent(new MouseEvent("pointerup", { clientX: 100, clientY: 300, bubbles: true }));
      fabBtn.click();
    });
    expect(onClick).toHaveBeenCalledTimes(2);
  });

  it("4. LindoPinnedTopicsBar collapses/expands cleanly and returns null when empty", () => {
    const picked: string[] = [];
    const host = mount(
      <LindoPinnedTopicsBar
        items={[
          { id: "p1", title: "Lindo 鸿蒙公测通知", unread: true, category: "公告", timeAgo: "2小时前" },
          { id: "p2", title: "社区规范总览" },
        ]}
        onSelect={(item) => picked.push(item.id)}
        testId="pinned-bar"
      />
    );

    assertCleanButtonSemantics(host);
    expect(host.textContent).toContain("2 置顶");
    const toggleBtn = host.querySelector<HTMLButtonElement>('button[aria-expanded]')!;
    expect(toggleBtn.getAttribute("aria-expanded")).toBe("false");

    act(() => toggleBtn.click());
    expect(toggleBtn.getAttribute("aria-expanded")).toBe("true");
    assertCleanButtonSemantics(host);

    const p2Btn = host.querySelector<HTMLButtonElement>('[data-lindo-pinned-item="p2"]')!;
    act(() => p2Btn.click());
    expect(picked).toEqual(["p2"]);

    // Empty renders null inside LindoThemeProvider root
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoPinnedTopicsBar items={[]} onSelect={() => {}} />
        </LindoThemeProvider>
      );
    });
    expect(host.querySelector(".lindo-root")!.innerHTML).toBe("");
  });

  it("5. LindoEarlierRepliesDivider applies cancellable 140ms anti-flash delay and renders error retry CTA", () => {
    vi.useFakeTimers();
    const onLoadEarlier = vi.fn();
    const onRetry = vi.fn();

    const host = mount(
      <LindoEarlierRepliesDivider
        state="loading"
        delayMs={140}
        remainingCount={18}
        onLoadEarlier={onLoadEarlier}
        onRetry={onRetry}
        testId="earlier-divider"
      />
    );

    // Before 140ms, spinner is NOT shown (anti-flash)
    expect(host.querySelector('[role="status"]')).toBeNull();
    act(() => {
      vi.advanceTimersByTime(100);
    });
    expect(host.querySelector('[role="status"]')).toBeNull();

    // Switching back to idle before 140ms cancels timer cleanly
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoEarlierRepliesDivider
            state="idle"
            delayMs={140}
            remainingCount={18}
            onLoadEarlier={onLoadEarlier}
          />
        </LindoThemeProvider>
      );
    });
    act(() => {
      vi.advanceTimersByTime(200);
    });
    expect(host.querySelector('[role="status"]')).toBeNull();

    // Entering loading and waiting >= 140ms shows spinner
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoEarlierRepliesDivider state="loading" delayMs={140} />
        </LindoThemeProvider>
      );
    });
    act(() => {
      vi.advanceTimersByTime(150);
    });
    expect(host.querySelector('[role="status"]')?.textContent).toContain("正在加载更早回复");

    // Error state renders alert + sibling retry CTA
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoEarlierRepliesDivider state="error" errorText="网络超时" onRetry={onRetry} />
        </LindoThemeProvider>
      );
    });
    assertCleanButtonSemantics(host);
    expect(host.querySelector('[role="alert"]')?.textContent).toContain("网络超时");
    act(() => host.querySelector<HTMLButtonElement>("button")!.click());
    expect(onRetry).toHaveBeenCalledTimes(1);
  });

  it("6. LindoPullRefreshContainer triggers refresh past deadZone + threshold, never fires on touchcancel, and hosts newItemsPillSlot", () => {
    const onRefresh = vi.fn();
    const host = mount(
      <LindoPullRefreshContainer
        refreshing={false}
        deadZonePx={16}
        thresholdPx={64}
        onRefresh={onRefresh}
        newItemsPillSlot={<LindoNewItemsPill label="3 条新帖" onClick={() => {}} />}
        testId="pull-container"
      >
        <div>内容列表</div>
      </LindoPullRefreshContainer>
    );

    const el = host.querySelector<HTMLElement>('[data-testid="pull-container"]')!;
    expect(el.textContent).toContain("3 条新帖");

    // Pull past deadZone (16) + threshold (64) -> 90px delta triggers refresh
    act(() => {
      el.dispatchEvent(makeTouchEvent("touchstart", 100, 100));
      el.dispatchEvent(makeTouchEvent("touchmove", 100, 195));
      el.dispatchEvent(makeTouchEvent("touchend", 100, 195));
    });
    expect(onRefresh).toHaveBeenCalledTimes(1);

    // Pull past threshold then touchcancel -> MUST NOT trigger refresh
    act(() => {
      el.dispatchEvent(makeTouchEvent("touchstart", 100, 100));
      el.dispatchEvent(makeTouchEvent("touchmove", 100, 210));
      el.dispatchEvent(makeTouchEvent("touchcancel", 100, 210));
    });
    expect(onRefresh).toHaveBeenCalledTimes(1);
  });

  it("7. LindoDateRangeBar is strictly 429-safe (draft/step/preset never auto-fires), steps ±1d, and blocks inverted ranges", () => {
    const applied: Array<[string, string]> = [];
    const onReset = vi.fn();
    const host = mount(
      <LindoDateRangeBar
        afterIso="2026-12-01"
        beforeIso="2026-12-10"
        presets={[
          { id: "7d", label: "近 7 天", afterIso: "2026-12-18", beforeIso: "2026-12-25" },
        ]}
        onReset={onReset}
        onApply={(a, b) => applied.push([a, b])}
        testId="date-range-bar"
      />
    );

    assertCleanButtonSemantics(host);
    // Stepping after +1d updates draft ONLY (no onApply); Reset reverts draft to prop even when prop didn't change
    const stepAfterPlus = host.querySelector<HTMLButtonElement>('button[aria-label="开始日期加 1 天"]')!;
    const afterInput = host.querySelector<HTMLInputElement>('input[aria-label="开始日期"]')!;
    act(() => stepAfterPlus.click());
    expect(applied).toEqual([]);
    expect(afterInput.value).toBe("2026-12-02");
    const resetBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("重置")
    )!;
    act(() => resetBtn.click());
    expect(onReset).toHaveBeenCalledTimes(1);
    expect(afterInput.value).toBe("2026-12-01");

    // Clicking preset populates draft ONLY (applyOnPreset=false)
    const presetBtn = host.querySelector<HTMLButtonElement>('[data-lindo-date-preset="7d"]')!;
    act(() => presetBtn.click());
    expect(applied).toEqual([]);

    // Explicit Apply emits draft range
    const applyBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("应用")
    )!;
    act(() => applyBtn.click());
    expect(applied).toEqual([["2026-12-18", "2026-12-25"]]);

    // Inverted range disables Apply and renders alert
    act(() => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(afterInput, "2026-12-30");
      afterInput.dispatchEvent(new Event("input", { bubbles: true }));
    });
    expect(applyBtn.disabled).toBe(true);
    expect(host.querySelector('[role="alert"]')?.textContent).toContain("不能晚于");
  });

  it("8. LindoTopicMapStrip renders metrics, clickable participants, and collapsible popular links", () => {
    const onParticipant = vi.fn();
    const onOpenLink = vi.fn();
    const host = mount(
      <LindoTopicMapStrip
        metrics={[
          { id: "replies", label: "回复", value: "48" },
          { id: "views", label: "浏览", value: "2.4k" },
        ]}
        participants={[{ username: "jedilus", displayName: "Lucas", postCount: 9 }]}
        onSelectParticipant={onParticipant}
        links={[{ url: "https://linux.do", title: "LINUX DO", domain: "linux.do", clicks: 31 }]}
        onOpenLink={onOpenLink}
        testId="topic-map"
      />
    );

    assertCleanButtonSemantics(host);
    act(() => host.querySelector<HTMLButtonElement>('[data-lindo-participant="jedilus"]')!.click());
    expect(onParticipant).toHaveBeenCalledWith("jedilus");

    const toggleLinks = host.querySelector<HTMLButtonElement>('button[aria-expanded]')!;
    act(() => toggleLinks.click());
    const linkBtn = host.querySelector<HTMLButtonElement>('[data-lindo-topic-link="https://linux.do"]')!;
    act(() => linkBtn.click());
    expect(onOpenLink).toHaveBeenCalledWith("https://linux.do");
  });

  it("9. LindoActionSheet builds on LindoBottomSheet, keeps open on toggle rows, and auto-closes on action rows", () => {
    const onClose = vi.fn();
    const onAction = vi.fn();
    const onToggle = vi.fn();

    mount(
      <LindoActionSheet
        open
        onClose={onClose}
        title="帖子操作"
        cancelLabel="取消"
        items={[
          { id: "t1", title: "仅看楼主", kind: "toggle", checked: false, onToggle },
          { id: "a1", title: "举报内容", icon: "Flag", destructive: true, dividerBefore: true, onSelect: onAction },
        ]}
        testId="action-sheet"
      />
    );

    const dialog = document.body.querySelector<HTMLElement>('[data-testid="action-sheet"]')!;
    expect(dialog).not.toBeNull();
    assertCleanButtonSemantics(dialog);

    // Toggle row switches without closing the sheet
    const sw = dialog.querySelector<HTMLButtonElement>('[role="switch"]')!;
    act(() => sw.click());
    expect(onToggle).toHaveBeenCalledWith(true);
    expect(onClose).toHaveBeenCalledTimes(0);

    // Action row calls onSelect and closes
    const actionBtn = dialog.querySelector<HTMLButtonElement>('button[data-lindo-action-sheet-item="a1"]')!;
    act(() => actionBtn.click());
    expect(onAction).toHaveBeenCalledTimes(1);
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("10. LindoReactionPicker highlights selected option, moves focus with ArrowRight, and supports onClose", () => {
    const picked: string[] = [];
    const onClose = vi.fn();
    const host = mount(
      <LindoReactionPicker
        selectedId="r1"
        options={[
          { id: "r1", emoji: "❤️", label: "赞", count: 12 },
          { id: "r2", emoji: "🚀", label: "火箭", count: 4 },
        ]}
        onSelect={(opt) => picked.push(opt.id)}
        onClose={onClose}
        testId="reaction-picker"
      />
    );

    assertCleanButtonSemantics(host);
    const r1 = host.querySelector<HTMLButtonElement>('[data-lindo-reaction-id="r1"]')!;
    const r2 = host.querySelector<HTMLButtonElement>('[data-lindo-reaction-id="r2"]')!;
    expect(r1.getAttribute("aria-pressed")).toBe("true");

    act(() => r1.focus());
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(document.activeElement).toBe(r2);

    act(() => r2.click());
    expect(picked).toEqual(["r2"]);

    act(() => host.querySelector<HTMLButtonElement>('button[aria-label="收起表态"]')!.click());
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("11. LindoFileAttachmentCard keeps open/retry/remove as strict sibling buttons in file and image modes", () => {
    const onOpen = vi.fn();
    const onRetry = vi.fn();
    const onRemove = vi.fn();

    const host = mount(
      <div>
        <LindoFileAttachmentCard
          kind="file"
          fileName="diagnostics.zip"
          fileSizeLabel="1.4 MB"
          onClick={onOpen}
          onRemove={onRemove}
          testId="file-card"
        />
        <LindoFileAttachmentCard
          kind="image"
          fileName="screenshot.png"
          state="failed"
          errorText="上传中断"
          onRetry={onRetry}
          onRemove={onRemove}
          testId="image-card"
        />
      </div>
    );

    assertCleanButtonSemantics(host);
    const fileCard = host.querySelector('[data-testid="file-card"]')!;
    const fileBtns = fileCard.querySelectorAll<HTMLButtonElement>("button");
    expect(fileBtns.length).toBe(2);
    act(() => fileBtns[0]!.click());
    expect(onOpen).toHaveBeenCalledTimes(1);
    act(() => fileBtns[1]!.click());
    expect(onRemove).toHaveBeenCalledTimes(1);

    const imgCard = host.querySelector('[data-testid="image-card"]')!;
    const retryBtn = Array.from(imgCard.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("重试")
    )!;
    act(() => retryBtn.click());
    expect(onRetry).toHaveBeenCalledTimes(1);
  });

  it("12. LindoInlineConfirmBar disables Cancel when busy and fires onConfirm / onCancel", () => {
    const onConfirm = vi.fn();
    const onCancel = vi.fn();

    const host = mount(
      <LindoInlineConfirmBar
        message="确认清空本地诊断日志？"
        description="不影响已保存草稿与登录态。"
        destructive
        onConfirm={onConfirm}
        onCancel={onCancel}
        testId="inline-confirm"
      />
    );

    assertCleanButtonSemantics(host);
    const btns = host.querySelectorAll<HTMLButtonElement>("button");
    act(() => btns[0]!.click());
    act(() => btns[1]!.click());
    expect(onCancel).toHaveBeenCalledTimes(1);
    expect(onConfirm).toHaveBeenCalledTimes(1);

    // Busy disables cancel
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoInlineConfirmBar
            message="正在清空…"
            busy
            onConfirm={onConfirm}
            onCancel={onCancel}
          />
        </LindoThemeProvider>
      );
    });
    expect(host.querySelectorAll<HTMLButtonElement>("button")[0]!.disabled).toBe(true);
  });

  it("13. LindoActivityRow keeps badgesSlot and trailing buttons as strict siblings outside clickable body", () => {
    const onOpen = vi.fn();
    const onAction = vi.fn();

    const host = mount(
      <LindoActivityRow
        metaText="刚刚 · 开发调优"
        title="Lindo UI Wave 3 全部 99 组件达成四端一致"
        excerpt="零业务耦合、零嵌套按钮、B-4 全量树摇校验通过"
        unread
        onClick={onOpen}
        badgesSlot={<LindoBadge tone="accent">v0.4</LindoBadge>}
        trailing={
          <button type="button" onClick={onAction}>
            收藏
          </button>
        }
        testId="activity-row"
      />
    );

    assertCleanButtonSemantics(host);
    const btns = host.querySelectorAll<HTMLButtonElement>("button");
    expect(btns.length).toBe(2);
    act(() => btns[0]!.click());
    expect(onOpen).toHaveBeenCalledTimes(1);
    expect(onAction).toHaveBeenCalledTimes(0);
    act(() => btns[1]!.click());
    expect(onAction).toHaveBeenCalledTimes(1);
  });

  it("14. LindoQuickEntryTile merges badgeCount (99+ cap) & locked state into ARIA label and invokes onClick", () => {
    const onClick = vi.fn();
    const host = mount(
      <LindoQuickEntryTile
        title="全部书签"
        subtitle="离线可读"
        icon="Bookmark"
        badgeCount={150}
        accented
        onClick={onClick}
        testId="quick-tile"
      />
    );

    assertCleanButtonSemantics(host);
    const btn = host.querySelector<HTMLButtonElement>('[data-testid="quick-tile"]')!;
    expect(btn.getAttribute("aria-label")).toContain("99+ 项");
    act(() => btn.click());
    expect(onClick).toHaveBeenCalledTimes(1);
  });

  it("15. LindoShortcutGuide renders semantic <dl>/<dt>/<dd> reusing LindoKbd and renders emptyLabel when empty", () => {
    const host = mount(
      <LindoShortcutGuide
        title="键盘快捷键"
        columns={2}
        groups={[
          {
            id: "nav",
            title: "导航与搜索",
            items: [
              { id: "search", label: "打开全站搜索", keys: ["⌘", "K"], description: "任意页面可用" },
              { id: "move", label: "上下切换", keys: ["↑", "/", "↓"] },
            ],
          },
        ]}
        testId="shortcut-guide"
      />
    );

    expect(host.querySelectorAll("dl").length).toBe(1);
    expect(host.querySelectorAll("dt").length).toBe(2);
    expect(host.querySelectorAll("kbd").length).toBe(4); // ⌘, K, ↑, ↓ ('/' is separator text)

    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoShortcutGuide groups={[]} emptyLabel="暂无可用快捷键" />
        </LindoThemeProvider>
      );
    });
    expect(host.textContent).toContain("暂无可用快捷键");
  });

  it("16. P1 regression: LindoTopicMapStrip blocks javascript:/data: hrefs when onOpenLink is omitted and handles duplicate links", () => {
    const host = mount(
      <LindoTopicMapStrip
        metrics={[]}
        defaultLinksExpanded
        links={[
          { url: "javascript:alert(1)", title: "恶意链接" },
          { url: "data:text/html,<script>1</script>", title: "Data 链接" },
          { url: "https://linux.do/t/1", title: "安全链接 1" },
          { url: "https://linux.do/t/1", title: "安全链接 2" },
        ]}
      />
    );
    const anchors = Array.from(host.querySelectorAll<HTMLAnchorElement>("a"));
    expect(anchors.length).toBe(2);
    for (const a of anchors) {
      expect(a.getAttribute("href")).toMatch(/^https:\/\//);
    }
    expect(host.querySelectorAll('[data-lindo-topic-link-unsafe="true"]').length).toBe(2);
  });

  it("17. P1 regression: LindoFloatingEdgeFab clears suppressClickRef for keyboard activation after drag/cancel and drops touch-none when draggable=false", () => {
    vi.useFakeTimers();
    const onClick = vi.fn();
    const onEdgeChange = vi.fn();
    const host = mount(
      <LindoFloatingEdgeFab
        onClick={onClick}
        onEdgeChange={onEdgeChange}
        draggable
        testId="fab-kbd"
      />
    );
    const rootEl = host.querySelector<HTMLElement>('[data-testid="fab-kbd"]')!;
    const btn = rootEl.querySelector<HTMLButtonElement>("button")!;
    expect(rootEl.className).toContain("touch-none");

    // Drag without synthetic click -> macrotask clears suppressClickRef so keyboard activation works
    act(() => {
      rootEl.dispatchEvent(new MouseEvent("pointerdown", { clientX: 900, clientY: 500, bubbles: true }));
      rootEl.dispatchEvent(new MouseEvent("pointermove", { clientX: 100, clientY: 400, bubbles: true }));
      rootEl.dispatchEvent(new MouseEvent("pointerup", { clientX: 100, clientY: 400, bubbles: true }));
    });
    expect(onEdgeChange).toHaveBeenCalledTimes(1);
    act(() => {
      vi.advanceTimersByTime(10);
    });
    act(() => {
      btn.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
      btn.click();
    });
    expect(onClick).toHaveBeenCalledTimes(1);

    // draggable=false removes touch-none
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoFloatingEdgeFab onClick={onClick} draggable={false} testId="fab-kbd" />
        </LindoThemeProvider>
      );
    });
    expect(host.querySelector<HTMLElement>('[data-testid="fab-kbd"]')!.className).not.toContain("touch-none");
  });

  it("18. P1 regression: LindoShortcutGuide preserves single and chord-final '/' and '+' inside <kbd>", () => {
    const host = mount(
      <LindoShortcutGuide
        groups={[
          {
            id: "g",
            title: "符号快捷键",
            items: [
              { id: "slash", label: "快速搜索", keys: ["/"] },
              { id: "plus", label: "放大图片", keys: ["+"] },
              { id: "chord", label: "放大字体", keys: ["⌘", "+"] },
            ],
          },
        ]}
      />
    );
    const kbds = Array.from(host.querySelectorAll("kbd")).map((el) => el.textContent);
    expect(kbds).toEqual(["/", "+", "⌘", "+"]);
  });

  it("19. P1 regression: LindoInTopicFindBar and LindoReactionPicker catch Escape on child buttons and stopPropagation", () => {
    const onCloseFind = vi.fn();
    const onCloseReact = vi.fn();
    const parentEsc = vi.fn();

    const host = mount(
      <div
        onKeyDown={(e) => {
          if (e.key === "Escape") parentEsc();
        }}
      >
        <LindoInTopicFindBar
          query="test"
          onQueryChange={() => {}}
          activeMatch={1}
          totalMatches={2}
          onPrev={() => {}}
          onNext={() => {}}
          onClose={onCloseFind}
        />
        <LindoReactionPicker
          options={[{ id: "r1", emoji: "❤️" }]}
          onSelect={() => {}}
          onClose={onCloseReact}
        />
      </div>
    );

    const nextBtn = host.querySelector<HTMLButtonElement>('button[aria-label="下一个匹配"]')!;
    act(() => {
      nextBtn.focus();
      nextBtn.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onCloseFind).toHaveBeenCalledTimes(1);
    expect(parentEsc).toHaveBeenCalledTimes(0);

    const closeReactBtn = host.querySelector<HTMLButtonElement>('button[aria-label="收起表态"]')!;
    act(() => {
      closeReactBtn.focus();
      closeReactBtn.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onCloseReact).toHaveBeenCalledTimes(1);
    expect(parentEsc).toHaveBeenCalledTimes(0);
  });

  it("20. P1 regression: LindoPullRefreshContainer ignores pulls when inner scroll child is scrolled and cancels on multi-touch", () => {
    const onRefresh = vi.fn();
    const host = mount(
      <LindoPullRefreshContainer
        refreshing={false}
        deadZonePx={16}
        thresholdPx={64}
        onRefresh={onRefresh}
        testId="pull-guard"
      >
        <div data-testid="inner-scroller">滚动内容</div>
      </LindoPullRefreshContainer>
    );

    const rootEl = host.querySelector<HTMLElement>('[data-testid="pull-guard"]')!;
    const inner = host.querySelector<HTMLElement>('[data-testid="inner-scroller"]')!;

    // Inner scrolled child -> must NOT trigger refresh
    Object.defineProperty(inner, "scrollTop", { value: 120, configurable: true });
    act(() => {
      inner.dispatchEvent(makeTouchEvent("touchstart", 100, 100));
      inner.dispatchEvent(makeTouchEvent("touchmove", 100, 220));
      inner.dispatchEvent(makeTouchEvent("touchend", 100, 220));
    });
    expect(onRefresh).toHaveBeenCalledTimes(0);

    // Multi-touch cancels active pull -> must NOT trigger refresh
    Object.defineProperty(inner, "scrollTop", { value: 0, configurable: true });
    const twoTouchMove = new Event("touchmove", { bubbles: true, cancelable: true });
    Object.defineProperty(twoTouchMove, "touches", {
      value: [
        { clientX: 100, clientY: 220 },
        { clientX: 150, clientY: 220 },
      ],
    });
    act(() => {
      rootEl.dispatchEvent(makeTouchEvent("touchstart", 100, 100));
      rootEl.dispatchEvent(makeTouchEvent("touchmove", 100, 200));
      rootEl.dispatchEvent(twoTouchMove);
      rootEl.dispatchEvent(makeTouchEvent("touchend", 100, 220));
    });
    expect(onRefresh).toHaveBeenCalledTimes(0);
  });

  it("21. P1 regression: static LindoQuickEntryTile exposes count & locked state and LindoPinnedTopicsBar uses sr-only instead of aria-label on dot spans", () => {
    const host = mount(
      <div>
        <LindoQuickEntryTile title="加密箱" icon="Lock" badgeCount={5} locked testId="static-tile" />
        <LindoPinnedTopicsBar
          defaultExpanded
          items={[{ id: "p1", title: "未读置顶", unread: true }]}
          onSelect={() => {}}
          testId="pinned-a11y"
        />
      </div>
    );

    const staticTile = host.querySelector<HTMLElement>('[data-testid="static-tile"]')!;
    expect(staticTile.querySelector('[aria-hidden="true"]')?.textContent).not.toBe("5");
    expect(staticTile.textContent).toContain("5");
    expect(staticTile.textContent).toContain("已锁定");

    const pinned = host.querySelector<HTMLElement>('[data-testid="pinned-a11y"]')!;
    expect(pinned.querySelector('span[aria-label="未读"]')).toBeNull();
    expect(pinned.querySelector(".sr-only")?.textContent).toContain("未读");
  });

  it("22. Batch A & B + Visual Fidelity regressions: LindoIcon prototype guard, Verify-Never-Red kebab block, VT AbortError catch, rAF cancel, Boost touch-target, DatePicker coarse width, and V1/V2/V4 contracts", async () => {
    // 1. LindoIcon Object.hasOwn guards prototype keys ("constructor", "toString")
    const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});
    const iconHost = mount(
      <div>
        <LindoIcon name={"constructor" as never} size={16} />
        <LindoIcon name={"toString" as never} size={16} />
      </div>
    );
    expect(iconHost.querySelectorAll("svg").length).toBe(2);
    warnSpy.mockRestore();

    // 2. applyLindoThemeOverrides blocks kebab-case verify-tint / verify-bg
    const base = resolveLindoPalette({ mode: "dark" });
    const res = applyLindoThemeOverrides(base, "dark", null, {
      semantic: {
        ["verify-tint" as never]: "#FF0000",
        ["verify-bg" as never]: "#FF0000",
      },
    });
    expect(res.cssVars["--lindo-verify-tint"]).toBeUndefined();
    expect(res.cssVars["--lindo-verify-bg"]).toBeUndefined();

    // 3. runLindoThemeTransition catches AbortError rejections on vt.ready & vt.finished
    const origStartVt = (document as unknown as { startViewTransition?: unknown }).startViewTransition;
    const rejectedReady = Promise.reject(new DOMException("Aborted", "AbortError"));
    const rejectedFinished = Promise.reject(new DOMException("Aborted", "AbortError"));
    (document as unknown as { startViewTransition: unknown }).startViewTransition = (cb: () => void) => {
      cb();
      return { ready: rejectedReady, finished: rejectedFinished };
    };
    const updated = vi.fn();
    runLindoThemeTransition(updated, { mode: "crossfade" });
    expect(updated).toHaveBeenCalledTimes(1);
    await new Promise((r) => setTimeout(r, 10));
    if (origStartVt === undefined) {
      delete (document as unknown as { startViewTransition?: unknown }).startViewTransition;
    } else {
      (document as unknown as { startViewTransition?: unknown }).startViewTransition = origStartVt;
    }

    // 4. LindoPopoverMenu cancels pending focus-restore rAF on unmount
    const cancelSpy = vi.spyOn(window, "cancelAnimationFrame");
    const rafSpy = vi.spyOn(window, "requestAnimationFrame").mockReturnValue(999);
    const popHost = mount(
      <LindoPopoverMenu
        trigger={(p) => (
          <button ref={p.ref} type="button" onClick={p.onClick}>
            更多
          </button>
        )}
        items={[{ id: "a", label: "操作 A", onSelect: () => {} }]}
      />
    );
    const trig = popHost.querySelector<HTMLButtonElement>("button")!;
    act(() => trig.click());
    const opt = document.body.querySelector<HTMLButtonElement>('[role="menuitem"]')!;
    act(() => opt.click());
    act(() => root!.unmount());
    root = null;
    expect(cancelSpy).toHaveBeenCalledWith(999);
    cancelSpy.mockRestore();
    rafSpy.mockRestore();

    // 5. LindoBoostPill buttons carry lindo-touch-target; LindoDatePicker popover carries coarse-pointer width;
    //    LindoSideRail defaults to 72px rail + primaryAction; LindoBottomNavBar renders sliding pill + flat canvas;
    //    LindoFloatingGlassBar compactPadding omits default padding.
    const onPrimary = vi.fn();
    const host = mount(
      <div>
        <LindoBoostPill
          item={{ id: 1, content: "赞", username: "jedilus", canDelete: true }}
          expanded
          onInspectUser={() => {}}
          onDelete={() => {}}
          testId="boost-touch"
        />
        <LindoDatePicker value="2026-12-25" onChange={() => {}} testId="dp-trigger" />
        <LindoSideRail
          items={[{ key: "home", label: "首页", icon: "Home" }]}
          activeKey="home"
          onSelect={() => {}}
          primaryAction={{ label: "发布", onClick: onPrimary, testId: "rail-publish" }}
          testId="rail-v1"
        />
        <LindoBottomNavBar
          items={[
            { key: "home", label: "首页", icon: "Home" },
            { key: "msg", label: "消息", icon: "Bell", badgeCount: 5 },
          ]}
          activeKey="home"
          onSelect={() => {}}
          centerAction={{ label: "发帖", onAction: () => {} }}
          testId="bnav-v2"
        />
        <LindoFloatingGlassBar compactPadding testId="glass-compact">
          <span>orb</span>
        </LindoFloatingGlassBar>
      </div>
    );

    const boostBtns = host.querySelectorAll<HTMLButtonElement>('[data-testid="boost-touch"] button');
    expect(boostBtns.length).toBe(3);
    for (const b of Array.from(boostBtns)) {
      expect(b.className).toContain("lindo-touch-target");
    }

    act(() => host.querySelector<HTMLButtonElement>('[data-testid="dp-trigger"]')!.click());
    const dpDialog = document.body.querySelector<HTMLElement>('[role="dialog"][aria-label="选择日期"]')!;
    expect(dpDialog.className).toContain("[@media(pointer:coarse)]:w-[344px]");

    const rail = host.querySelector<HTMLElement>('[data-testid="rail-v1"]')!;
    expect(rail.getAttribute("data-lindo-rail-layout")).toBe("rail");
    act(() => host.querySelector<HTMLButtonElement>('[data-testid="rail-publish"]')!.click());
    expect(onPrimary).toHaveBeenCalledTimes(1);

    expect(host.querySelector('[data-lindo-bottom-nav-pill="true"]')).not.toBeNull();
    expect(host.querySelector('[data-testid="bnav-v2.center"]')?.textContent).toContain("发帖");

    const compactGlass = host.querySelector<HTMLElement>('[data-testid="glass-compact"]')!;
    expect(compactGlass.className).toContain("p-0");

    // 6. #80 regressions: surface cast-injection verifyTint blocked, DatePicker coarse-pointer 390px left clamp,
    //    LindoFloatingGlassBar 0px lightweight radius, disabled LindoSideRail omits lindo-interactive
    const surfaceInjectRes = applyLindoThemeOverrides(base, "dark", null, {
      surface: { ["verifyTint" as never]: "#FF0000", ["verify-bg" as never]: "#FF0000" },
    });
    expect(surfaceInjectRes.cssVars["--lindo-verify-tint"]).toBeUndefined();
    expect(surfaceInjectRes.cssVars["--lindo-verify-bg"]).toBeUndefined();

    const origInnerWidth = window.innerWidth;
    const origMatchMedia = window.matchMedia;
    Object.defineProperty(window, "innerWidth", { value: 390, configurable: true });
    window.matchMedia = ((q: string) => ({
      matches: q.includes("pointer: coarse"),
      media: q,
      onchange: null,
      addListener: () => {},
      removeListener: () => {},
      addEventListener: () => {},
      removeEventListener: () => {},
      dispatchEvent: () => false,
    })) as typeof window.matchMedia;
    const coarseHost = mount(
      <div>
        <LindoDatePicker value="2026-12-25" onChange={() => {}} testId="dp-coarse" />
        <LindoFloatingGlassBar testId="glass-lw">
          <span>lw</span>
        </LindoFloatingGlassBar>
        <LindoSideRail
          items={[{ key: "dis", label: "禁用项", icon: "Home", disabled: true }]}
          activeKey="none"
          onSelect={() => {}}
          testId="rail-dis"
        />
      </div>,
      { density: "lightweight" }
    );
    const coarseTrig = coarseHost.querySelector<HTMLButtonElement>('[data-testid="dp-coarse"]')!;
    vi.spyOn(coarseTrig, "getBoundingClientRect").mockReturnValue({
      left: 200,
      right: 348,
      top: 40,
      bottom: 78,
      width: 148,
      height: 38,
      x: 200,
      y: 40,
      toJSON: () => ({}),
    });
    act(() => coarseTrig.click());
    const coarseDialog = document.body.querySelector<HTMLElement>('[role="dialog"][aria-label="选择日期"]')!;
    // popW = min(374, 344) = 344 -> left clamped to 390 - 344 - 8 = 38px (never overflows right edge!)
    expect(parseFloat(coarseDialog.style.left)).toBeLessThanOrEqual(38);
    expect(coarseHost.querySelector<HTMLElement>('[data-testid="glass-lw"]')!.style.borderRadius).toBe("0px");
    expect(coarseHost.querySelector('[data-testid="rail-dis"] .lindo-interactive')).toBeNull();
    Object.defineProperty(window, "innerWidth", { value: origInnerWidth, configurable: true });
    window.matchMedia = origMatchMedia;
  });
});
