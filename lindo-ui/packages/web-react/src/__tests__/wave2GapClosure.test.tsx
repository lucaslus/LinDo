// @vitest-environment jsdom
import React, { act, useState } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  LindoAccordion,
  LindoChatBubble,
  LindoChatComposerBar,
  LindoDataTable,
  LindoEmojiPicker,
  LindoFloorScrubberRail,
  LindoInlineQuoteCard,
  LindoNewItemsPill,
  LindoOpenTabsBar,
  LindoPollCard,
  LindoPostHeaderLine,
  LindoRevisionDiffView,
  LindoSuggestionStrip,
  LindoTagMultiInput,
  LindoThemeProvider,
  LindoTocPanel,
  LindoTypographyPanel,
  LindoUploadStatusBar,
  type LindoReaderFontFamily,
  type LindoReaderPaperTheme,
  type LindoReaderWidth,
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

describe("Wave 2 (v0.3) · 16 P1 components behavioral contract", () => {
  it("1. LindoFloorScrubberRail supports slider keyboard nav, quick jump ends, pointer scrub preview/commit, and lightweightFlat", () => {
    const jumped: number[] = [];
    const previews: number[] = [];
    const onPill = vi.fn();

    const host = mount(
      <LindoFloorScrubberRail
        currentFloor={12}
        totalFloors={100}
        currentDateLabel="2026-12"
        startDateLabel="1楼"
        endDateLabel="最新"
        onJumpToFloor={(f) => jumped.push(f)}
        onScrubPreview={(f) => previews.push(f)}
        onPillClick={onPill}
        testId="scrubber"
      />
    );

    assertCleanButtonSemantics(host);
    // Composes LindoFloatingGlassBar in standard mode
    expect(host.querySelector(".lindo-glass-bar")).not.toBeNull();

    const slider = host.querySelector<HTMLElement>('[role="slider"]')!;
    expect(slider.getAttribute("aria-valuemin")).toBe("1");
    expect(slider.getAttribute("aria-valuemax")).toBe("100");
    expect(slider.getAttribute("aria-valuenow")).toBe("12");

    // Keyboard Home / End / ArrowDown
    act(() => {
      slider.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
      slider.dispatchEvent(new KeyboardEvent("keydown", { key: "Home", bubbles: true }));
      slider.dispatchEvent(new KeyboardEvent("keydown", { key: "End", bubbles: true }));
    });
    expect(jumped).toEqual([13, 1, 100]);

    // Pointer scrub preview + release commit
    vi.spyOn(slider, "getBoundingClientRect").mockReturnValue({
      top: 0,
      left: 0,
      bottom: 200,
      right: 28,
      width: 28,
      height: 200,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    });
    act(() => {
      slider.dispatchEvent(new MouseEvent("pointerdown", { clientY: 100, bubbles: true }));
    });
    expect(previews.length).toBeGreaterThan(0);
    expect(host.querySelector('[data-lindo-scrub-bubble="true"]')?.textContent).toContain("#51");
    act(() => {
      slider.dispatchEvent(new MouseEvent("pointerup", { clientY: 100, bubbles: true }));
    });
    expect(jumped[jumped.length - 1]).toBe(51);
    expect(host.querySelector('[data-lindo-scrub-bubble="true"]')).toBeNull();

    // Jump capsule center button click
    const pillBtn = host.querySelector<HTMLButtonElement>('[data-lindo-scrubber-center="true"]')!;
    act(() => pillBtn.click());
    expect(onPill).toHaveBeenCalledTimes(1);

    // Lightweight flat mode suppresses glass bar
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoFloorScrubberRail
            currentFloor={5}
            totalFloors={20}
            lightweightFlat
            onJumpToFloor={() => {}}
          />
        </LindoThemeProvider>
      );
    });
    expect(host.querySelector(".lindo-glass-bar")).toBeNull();
    expect(host.querySelector('[data-lindo-scrubber-pill="flat"]')).not.toBeNull();
  });

  it("2. LindoOpenTabsBar uses sibling select/close buttons, supports Arrow navigation, and guards Cmd/Ctrl+W against inputs & open dialogs", () => {
    const selected: string[] = [];
    const closed: string[] = [];
    const closeAll = vi.fn();

    const host = mount(
      <div>
        <input data-testid="editor-input" />
        <LindoOpenTabsBar
          items={[
            { id: "home", title: "首页", pinned: true, icon: "Home" },
            { id: "t1", title: "Lindo v1.2", subtitle: "开发调优", unread: true },
            { id: "t2", title: "设计规范" },
          ]}
          activeId="t1"
          draggableRegion
          onSelect={(id) => selected.push(id)}
          onClose={(id) => closed.push(id)}
          onCloseAll={closeAll}
          testId="tabs-bar"
        />
      </div>
    );

    assertCleanButtonSemantics(host);
    expect(host.querySelector("[data-tauri-drag-region]")).not.toBeNull();

    // Pinned tab has no close button; non-pinned tabs do
    expect(host.querySelector('button[aria-label="关闭 首页"]')).toBeNull();
    const closeT1 = host.querySelector<HTMLButtonElement>('button[aria-label="关闭 Lindo v1.2"]')!;
    act(() => closeT1.click());
    expect(closed).toEqual(["t1"]);

    // Keyboard navigation on tabs
    const t1Tab = host.querySelectorAll<HTMLButtonElement>('[role="tab"]')[1]!;
    act(() => {
      t1Tab.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(selected).toEqual(["t2"]);

    // Cmd/Ctrl+W ignored while focused in an editable input
    const input = host.querySelector<HTMLInputElement>('[data-testid="editor-input"]')!;
    input.focus();
    act(() => {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "w", ctrlKey: true, bubbles: true }));
    });
    expect(closed).toEqual(["t1"]);

    // Cmd/Ctrl+W ignored when a modal dialog is open
    input.blur();
    const dlg = document.createElement("dialog");
    dlg.setAttribute("open", "");
    document.body.appendChild(dlg);
    act(() => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "w", metaKey: true, bubbles: true }));
    });
    expect(closed).toEqual(["t1"]);
    dlg.remove();

    // Cmd/Ctrl+W closes active closable tab cleanly outside input/dialog
    act(() => {
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "w", metaKey: true, bubbles: true }));
    });
    expect(closed).toEqual(["t1", "t1"]);
  });

  it("3. LindoPollCard enforces minSelections..maxSelections, toggles options, submits, and renders LindoProgressBar results", () => {
    const onSubmit = vi.fn();
    const onRevoke = vi.fn();

    function Demo() {
      const [selectedIds, setSelectedIds] = useState<string[]>([]);
      const [hasVoted, setHasVoted] = useState(false);
      return (
        <LindoPollCard
          title="你最喜欢的客户端？"
          multiple
          minSelections={1}
          maxSelections={2}
          selectedIds={selectedIds}
          hasVoted={hasVoted}
          totalVotes={100}
          options={[
            { id: "a", label: "Desktop Tauri", votes: 60 },
            { id: "b", label: "Android Compose", votes: 25 },
            { id: "c", label: "HarmonyOS NEXT", votes: 15 },
          ]}
          onToggleOption={(id) =>
            setSelectedIds((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
          }
          onSubmitVote={() => {
            onSubmit();
            setHasVoted(true);
          }}
          onRevokeVote={() => {
            onRevoke();
            setHasVoted(false);
          }}
          testId="poll"
        />
      );
    }

    const host = mount(<Demo />);
    assertCleanButtonSemantics(host);

    const submitBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("提交投票")
    )!;
    expect(submitBtn.disabled).toBe(true);

    const optBtns = host.querySelectorAll<HTMLButtonElement>('[data-lindo-poll-option] button');
    act(() => optBtns[0]!.click());
    act(() => optBtns[1]!.click());
    // 3rd option disabled when maxSelections=2 reached
    expect(optBtns[2]!.disabled).toBe(true);
    expect(submitBtn.disabled).toBe(false);

    act(() => submitBtn.click());
    expect(onSubmit).toHaveBeenCalledTimes(1);
    expect(host.textContent).toContain("已投票");
    expect(host.querySelectorAll('[role="progressbar"]').length).toBe(3);
    expect(host.textContent).toContain("60%");

    const revokeBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("撤销投票")
    )!;
    act(() => revokeBtn.click());
    expect(onRevoke).toHaveBeenCalledTimes(1);
  });

  it("4. LindoEmojiPicker performs IME-safe debounced search, switches tabs, and triggers onSelect", () => {
    vi.useFakeTimers();
    const picked: string[] = [];
    const host = mount(
      <LindoEmojiPicker
        searchDebounceMs={80}
        recentItems={[{ id: "r1", code: "thumbsup", label: "赞", unicode: "👍" }]}
        groups={[
          {
            id: "faces",
            label: "表情",
            items: [
              { id: "e1", code: "rocket", label: "火箭", unicode: "🚀", keywords: ["boost"] },
              { id: "e2", code: "sparkles", label: "闪耀", unicode: "✨" },
            ],
          },
        ]}
        onSelect={(item) => picked.push(item.code)}
        testId="emoji-picker"
      />
    );

    assertCleanButtonSemantics(host);
    // Starts on recent items
    expect(host.querySelector('button[aria-label="赞"]')).not.toBeNull();

    const searchInput = host.querySelector<HTMLInputElement>('input[type="search"]')!;
    // While IME is composing, search does NOT commit
    act(() => {
      searchInput.dispatchEvent(new Event("compositionstart", { bubbles: true }));
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(searchInput, "boost");
      searchInput.dispatchEvent(new Event("input", { bubbles: true }));
      vi.advanceTimersByTime(200);
    });
    expect(host.querySelector('button[aria-label="火箭"]')).toBeNull();

    // Composition end commits debounced search
    act(() => {
      searchInput.dispatchEvent(new Event("compositionend", { bubbles: true }));
      vi.advanceTimersByTime(100);
    });
    const rocketBtn = host.querySelector<HTMLButtonElement>('button[aria-label="火箭"]')!;
    expect(rocketBtn).not.toBeNull();
    act(() => rocketBtn.click());
    expect(picked).toEqual(["rocket"]);
  });

  it("5. LindoInlineQuoteCard keeps expand and jump buttons as strict siblings and toggles fullContent", () => {
    const onJump = vi.fn();
    const host = mount(
      <LindoInlineQuoteCard
        authorName="Lucas"
        authorUsername="jedilus"
        isOp
        floorNumber={7}
        excerpt="简短摘要内容"
        fullContent="完整的展开引用全文内容"
        onJumpToSource={onJump}
        testId="inline-quote"
      />
    );

    assertCleanButtonSemantics(host);
    expect(host.textContent).toContain("楼主");
    expect(host.textContent).toContain("#7");
    expect(host.textContent).toContain("简短摘要内容");

    const expandBtn = host.querySelector<HTMLButtonElement>('button[aria-expanded]')!;
    expect(expandBtn.getAttribute("aria-expanded")).toBe("false");
    act(() => expandBtn.click());
    expect(expandBtn.getAttribute("aria-expanded")).toBe("true");
    expect(host.textContent).toContain("完整的展开引用全文内容");

    const jumpBtn = host.querySelector<HTMLButtonElement>('button[aria-label="跳转原楼"]')!;
    act(() => jumpBtn.click());
    expect(onJump).toHaveBeenCalledTimes(1);
  });

  it("6. LindoChatBubble renders date separator, reply jump, failed retry button, and sibling reply button", () => {
    const onJump = vi.fn();
    const onRetry = vi.fn();
    const onReply = vi.fn();

    const host = mount(
      <LindoChatBubble
        isOwn
        senderName="我"
        timestamp="14:22"
        dateSeparator="今天"
        status="failed"
        replyPreview={{ authorName: "Neo", excerpt: "测试引用", onJump }}
        onRetry={onRetry}
        onReply={onReply}
        testId="chat-bubble"
      >
        这是一条发送失败的消息
      </LindoChatBubble>
    );

    assertCleanButtonSemantics(host);
    expect(host.querySelector('[role="separator"]')?.textContent).toContain("今天");

    const jumpBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("测试引用")
    )!;
    act(() => jumpBtn.click());
    expect(onJump).toHaveBeenCalledTimes(1);

    const retryBtn = host.querySelector<HTMLButtonElement>('button[aria-label="发送失败，点击重试"]')!;
    act(() => retryBtn.click());
    expect(onRetry).toHaveBeenCalledTimes(1);

    const replyBtn = host.querySelector<HTMLButtonElement>('button[aria-label="回复消息"]')!;
    act(() => replyBtn.click());
    expect(onReply).toHaveBeenCalledTimes(1);
  });

  it("7. LindoChatComposerBar hosts LindoUploadStatusBar, guards Enter with IME, and fires onSend", () => {
    const onSend = vi.fn();
    const onCancelReply = vi.fn();
    const onToggleTools = vi.fn();

    function Demo() {
      const [val, setVal] = useState("你好 Lindo");
      return (
        <LindoChatComposerBar
          value={val}
          onChange={setVal}
          onSend={onSend}
          replyPreview={{ authorName: "Alice", excerpt: "收到" }}
          onCancelReply={onCancelReply}
          onToggleTools={onToggleTools}
          uploadStatusSlot={<LindoUploadStatusBar status="uploading" fileName="demo.png" progress={0.5} />}
          testId="chat-composer"
        />
      );
    }

    const host = mount(<Demo />);
    assertCleanButtonSemantics(host);
    expect(host.textContent).toContain("demo.png");

    const textarea = host.querySelector("textarea")!;
    // IME Enter must NOT send
    act(() => {
      textarea.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", isComposing: true, bubbles: true }));
    });
    expect(onSend).toHaveBeenCalledTimes(0);

    // Shift+Enter must NOT send
    act(() => {
      textarea.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", shiftKey: true, bubbles: true }));
    });
    expect(onSend).toHaveBeenCalledTimes(0);

    // Plain Enter sends
    act(() => {
      textarea.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    });
    expect(onSend).toHaveBeenCalledTimes(1);

    const cancelReplyBtn = host.querySelector<HTMLButtonElement>('button[aria-label="取消回复"]')!;
    act(() => cancelReplyBtn.click());
    expect(onCancelReply).toHaveBeenCalledTimes(1);
  });

  it("8. LindoNewItemsPill applies LD-224 bottomClearance, formats 99+ cap, and separates dismiss as a sibling button", () => {
    const onClick = vi.fn();
    const onDismiss = vi.fn();

    const host = mount(
      <LindoNewItemsPill
        visible
        label="有新回复"
        count={128}
        direction="down"
        bottomClearance={56}
        onClick={onClick}
        onDismiss={onDismiss}
        testId="new-items-pill"
      />
    );

    assertCleanButtonSemantics(host);
    const pill = host.querySelector<HTMLElement>('[data-testid="new-items-pill"]')!;
    expect(pill.style.marginBottom).toBe("56px");
    expect(pill.textContent).toContain("99+");

    const buttons = pill.querySelectorAll<HTMLButtonElement>("button");
    expect(buttons.length).toBe(2);
    act(() => buttons[0]!.click());
    expect(onClick).toHaveBeenCalledTimes(1);
    act(() => buttons[1]!.click());
    expect(onDismiss).toHaveBeenCalledTimes(1);
  });

  it("9. LindoTagMultiInput adds tags on Enter/comma, strips #, deduplicates, removes via Backspace, and filters suggestions", () => {
    function Demo() {
      const [tags, setTags] = useState<string[]>(["AI"]);
      return (
        <LindoTagMultiInput
          label="帖子标签"
          tags={tags}
          onChange={setTags}
          suggestions={["AI", "开源", "鸿蒙"]}
          maxTags={3}
          testId="tag-input"
        />
      );
    }

    const host = mount(<Demo />);
    assertCleanButtonSemantics(host);
    // "AI" already selected so excluded from suggestions
    const sugBox = host.querySelector('[data-lindo-tag-suggestions="true"]')!;
    expect(sugBox.textContent).not.toContain("AI");
    expect(sugBox.textContent).toContain("开源");

    const input = host.querySelector<HTMLInputElement>("input")!;
    act(() => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(input, "#Rust");
      input.dispatchEvent(new Event("input", { bubbles: true }));
    });
    act(() => {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    });
    expect(host.textContent).toContain("Rust");
    expect(host.textContent).toContain("2 / 3");

    // Backspace on empty input removes last tag ("Rust")
    act(() => {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: "Backspace", bubbles: true }));
    });
    expect(host.textContent).toContain("1 / 3");
  });

  it("10. LindoTypographyPanel steps font size, changes family/width/paper swatches, and invokes onReset", () => {
    const onReset = vi.fn();

    function Demo() {
      const [fontFamily, setFontFamily] = useState<LindoReaderFontFamily>("system");
      const [fontStep, setFontStep] = useState(2);
      const [readingWidth, setReadingWidth] = useState<LindoReaderWidth>("standard");
      const [paperTheme, setPaperTheme] = useState<LindoReaderPaperTheme>("theme");
      return (
        <LindoTypographyPanel
          fontFamily={fontFamily}
          onFontFamilyChange={setFontFamily}
          fontStep={fontStep}
          onFontStepChange={setFontStep}
          readingWidth={readingWidth}
          onReadingWidthChange={setReadingWidth}
          paperTheme={paperTheme}
          onPaperThemeChange={setPaperTheme}
          onReset={onReset}
          testId="typography-panel"
        />
      );
    }

    const host = mount(<Demo />);
    assertCleanButtonSemantics(host);

    const incBtn = host.querySelector<HTMLButtonElement>('button[aria-label="增大字号"]')!;
    act(() => incBtn.click());
    expect(host.textContent).toContain("112%");

    const sepiaBtn = host.querySelector<HTMLButtonElement>('[data-lindo-paper-swatch="sepia"]')!;
    act(() => sepiaBtn.click());
    expect(sepiaBtn.getAttribute("aria-checked")).toBe("true");

    const resetBtn = Array.from(host.querySelectorAll<HTMLButtonElement>("button")).find((b) =>
      b.textContent?.includes("恢复默认")
    )!;
    act(() => resetBtn.click());
    expect(onReset).toHaveBeenCalledTimes(1);
  });

  it("11. LindoTocPanel indents H1–H4 headings, marks active aria-current='location', and renders empty state when empty", () => {
    const picked: string[] = [];
    const onClose = vi.fn();

    const host = mount(
      <LindoTocPanel
        headings={[
          { id: "h1", text: "架构概览", level: 1, floorNumber: 1 },
          { id: "h2", text: "核心协议", level: 2, floorNumber: 3 },
          { id: "h3", text: "性能对比", level: 3, floorNumber: 8 },
        ]}
        activeId="h2"
        onSelect={(h) => picked.push(h.id)}
        onClose={onClose}
        testId="toc-panel"
      />
    );

    assertCleanButtonSemantics(host);
    const activeBtn = host.querySelector<HTMLButtonElement>('[data-lindo-toc-id="h2"]')!;
    expect(activeBtn.getAttribute("aria-current")).toBe("location");
    expect(activeBtn.style.paddingLeft).toBe("24px"); // 12 + (2 - 1) * 12

    const h3Btn = host.querySelector<HTMLButtonElement>('[data-lindo-toc-id="h3"]')!;
    expect(h3Btn.style.paddingLeft).toBe("36px"); // 12 + (3 - 1) * 12
    act(() => h3Btn.click());
    expect(picked).toEqual(["h3"]);

    // Empty state
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoTocPanel headings={[]} onSelect={() => {}} />
        </LindoThemeProvider>
      );
    });
    expect(host.textContent).toContain("当前帖子暂无标题目录");
  });

  it("12. LindoRevisionDiffView pages revisions safely and renders structured <ins>/<del> without HTML injection", () => {
    const versions: number[] = [];
    const host = mount(
      <LindoRevisionDiffView
        currentVersion={2}
        totalVersions={3}
        authorName="Lucas"
        timestamp="2026-12-25 14:00"
        editReason="补充性能数据"
        titleDiff={[
          { kind: "unchanged", text: "Lindo " },
          { kind: "removed", text: "v1.1" },
          { kind: "added", text: "v1.2" },
        ]}
        bodyDiff={[
          { kind: "unchanged", text: "首屏耗时从 " },
          { kind: "removed", text: "320ms" },
          { kind: "added", text: "<script>alert(1)</script>140ms" },
        ]}
        onVersionChange={(v) => versions.push(v)}
        testId="revision-diff"
      />
    );

    assertCleanButtonSemantics(host);
    expect(host.textContent).toContain("第 2 / 3 版");
    // No script tag executed or created
    expect(host.querySelector("script")).toBeNull();
    expect(host.querySelectorAll("ins").length).toBe(2);
    expect(host.querySelectorAll("del").length).toBe(2);

    const prevBtn = host.querySelector<HTMLButtonElement>('button[aria-label="上一版本"]')!;
    const nextBtn = host.querySelector<HTMLButtonElement>('button[aria-label="下一版本"]')!;
    act(() => {
      prevBtn.click();
      nextBtn.click();
    });
    expect(versions).toEqual([1, 3]);
  });

  it("13. LindoSuggestionStrip preserves editor focus onMouseDown, portals anchored popover, and supports horizontal strip", () => {
    const picked: string[] = [];
    const host = mount(
      <LindoSuggestionStrip
        open
        presentation="popover"
        anchorPoint={{ x: 120, y: 180 }}
        items={[
          { id: "u1", label: "@jedilus", secondary: "Lucas", kind: "mention", badgeText: "楼主" },
          { id: "u2", label: "@neo", secondary: "Neo", kind: "mention" },
        ]}
        activeIndex={0}
        onSelect={(item) => picked.push(item.id)}
        testId="suggestion-popover"
      />
    );

    // Portaled to document.body when anchorPoint provided
    const popover = document.body.querySelector<HTMLElement>('[data-testid="suggestion-popover"]')!;
    expect(popover).not.toBeNull();
    expect(host.contains(popover)).toBe(false);
    assertCleanButtonSemantics(popover);

    const firstOpt = popover.querySelector<HTMLButtonElement>('[role="option"]')!;
    const mdEvent = new MouseEvent("mousedown", { bubbles: true, cancelable: true });
    act(() => {
      firstOpt.dispatchEvent(mdEvent);
    });
    expect(mdEvent.defaultPrevented).toBe(true);
    act(() => firstOpt.click());
    expect(picked).toEqual(["u1"]);

    // Strip presentation renders inline
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoSuggestionStrip
            open
            presentation="strip"
            items={[{ id: "c1", label: "/poll", kind: "command" }]}
            onSelect={(item) => picked.push(item.id)}
            testId="suggestion-strip"
          />
        </LindoThemeProvider>
      );
    });
    const strip = host.querySelector('[data-testid="suggestion-strip"]')!;
    expect(strip.getAttribute("aria-orientation")).toBe("horizontal");
  });

  it("14. LindoDataTable renders semantic table with guaranteed column minWidth, tabular-nums on end-aligned cells, and empty state", () => {
    const host = mount(
      <LindoDataTable
        caption="性能基准对比"
        striped
        columns={[
          { key: "platform", header: "平台", minWidth: 110 },
          { key: "fps", header: "帧率", align: "end", minWidth: 96 },
        ]}
        rows={[
          { id: "r1", cells: ["Desktop Tauri", "120"] },
          { id: "r2", cells: ["Android Compose", "120"] },
        ]}
        testId="data-table"
      />
    );

    const headers = host.querySelectorAll<HTMLTableCellElement>("th");
    expect(headers.length).toBe(2);
    expect(headers[0]!.style.minWidth).toBe("110px");
    expect(headers[1]!.style.minWidth).toBe("96px");
    expect(headers[1]!.className).toContain("tabular-nums");
    expect(host.querySelector("caption")?.textContent).toBe("性能基准对比");

    // Empty rows
    act(() => {
      root!.render(
        <LindoThemeProvider>
          <LindoDataTable
            columns={[{ key: "a", header: "列 A" }]}
            rows={[]}
            emptyLabel="暂无记录"
          />
        </LindoThemeProvider>
      );
    });
    expect(host.textContent).toContain("暂无记录");
  });

  it("15. LindoAccordion toggles aria-expanded/aria-controls cleanly in single & multiple modes with custom itemContent", () => {
    const host = mount(
      <LindoAccordion
        allowMultiple={false}
        items={[
          { key: "q1", title: "什么是 ECH 直连？", summaryText: "加密客户端握手减少阻断" },
          { key: "q2", title: "高级网络开关", subtitle: "支持嵌套设置行", badgeText: "实验" },
        ]}
        itemContent={(item) =>
          item.key === "q2" ? <span data-testid="nested-row">自定义设置面板</span> : <span>{item.summaryText}</span>
        }
        testId="accordion"
      />
    );

    assertCleanButtonSemantics(host);
    const triggers = host.querySelectorAll<HTMLButtonElement>("button[aria-expanded]");
    expect(triggers.length).toBe(2);
    expect(triggers[0]!.getAttribute("aria-expanded")).toBe("false");

    act(() => triggers[0]!.click());
    expect(triggers[0]!.getAttribute("aria-expanded")).toBe("true");
    expect(host.textContent).toContain("加密客户端握手减少阻断");

    // allowMultiple=false collapses q1 when q2 expands
    act(() => triggers[1]!.click());
    expect(triggers[0]!.getAttribute("aria-expanded")).toBe("false");
    expect(triggers[1]!.getAttribute("aria-expanded")).toBe("true");
    expect(host.querySelector('[data-testid="nested-row"]')).not.toBeNull();
  });

  it("16. LindoPostHeaderLine keeps author and revision buttons as strict siblings and renders OP, holographic title, and floor/timestamp", () => {
    const onAuthor = vi.fn();
    const onRev = vi.fn();

    const host = mount(
      <LindoPostHeaderLine
        authorName="Lucas"
        authorUsername="jedilus"
        isOp
        titleTag="破界者"
        floorNumber={42}
        timestamp="3 分钟前"
        edited
        onAuthorClick={onAuthor}
        onInspectRevisions={onRev}
        testId="post-header"
      />
    );

    assertCleanButtonSemantics(host);
    expect(host.textContent).toContain("楼主");
    expect(host.textContent).toContain("#42");
    expect(host.textContent).toContain("3 分钟前");
    expect(host.querySelector('[data-lindo-title-style="holographic"]')).not.toBeNull();

    const buttons = host.querySelectorAll<HTMLButtonElement>("button");
    expect(buttons.length).toBe(2);
    act(() => buttons[0]!.click());
    expect(onAuthor).toHaveBeenCalledTimes(1);
    act(() => buttons[1]!.click());
    expect(onRev).toHaveBeenCalledTimes(1);
  });

  it("17. P1 regression: LindoPollCard keeps LindoProgressBar outside <button> when showResults=true before voting", () => {
    const host = mount(
      <LindoPollCard
        title="预览结果投票"
        showResults
        hasVoted={false}
        closed={false}
        selectedIds={["a"]}
        totalVotes={10}
        options={[
          { id: "a", label: "方案 A", votes: 7 },
          { id: "b", label: "方案 B", votes: 3 },
        ]}
        onToggleOption={() => {}}
      />
    );
    assertCleanButtonSemantics(host);
    expect(host.querySelectorAll('[role="progressbar"]').length).toBe(2);
    for (const btn of Array.from(host.querySelectorAll("button"))) {
      expect(btn.querySelector('[role="progressbar"]')).toBeNull();
    }
  });

  it("18. P1 regression: LindoTypographyPanel roving ArrowRight moves DOM focus & advances twice across fontFamily and paperTheme", () => {
    function Demo() {
      const [fontFamily, setFontFamily] = useState<LindoReaderFontFamily>("system");
      const [paperTheme, setPaperTheme] = useState<LindoReaderPaperTheme>("theme");
      return (
        <LindoTypographyPanel
          fontFamily={fontFamily}
          onFontFamilyChange={setFontFamily}
          fontStep={2}
          onFontStepChange={() => {}}
          readingWidth="standard"
          onReadingWidthChange={() => {}}
          paperTheme={paperTheme}
          onPaperThemeChange={setPaperTheme}
        />
      );
    }

    const host = mount(<Demo />);
    const fontGroup = host.querySelector<HTMLElement>('[role="radiogroup"][aria-label="字体选择"]')!;
    const fontRadios = fontGroup.querySelectorAll<HTMLButtonElement>('[role="radio"]');
    act(() => fontRadios[0]!.focus());
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(document.activeElement).toBe(fontRadios[1]);
    expect(fontRadios[1]!.getAttribute("aria-checked")).toBe("true");
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(document.activeElement).toBe(fontRadios[2]);
    expect(fontRadios[2]!.getAttribute("aria-checked")).toBe("true");

    const paperGroup = host.querySelector<HTMLElement>('[role="radiogroup"][aria-label="纸张风格"]')!;
    const paperRadios = paperGroup.querySelectorAll<HTMLButtonElement>('[role="radio"]');
    act(() => paperRadios[0]!.focus());
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(document.activeElement).toBe(paperRadios[1]);
    act(() => {
      document.activeElement!.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }));
    });
    expect(document.activeElement).toBe(paperRadios[2]);
    expect(paperRadios[2]!.getAttribute("aria-checked")).toBe("true");
  });

  it("19. P1 regression: LindoChatBubble touch swipe fires synchronously on fast swipe, resets on drag-back, and never fires on touchcancel", () => {
    const onReply = vi.fn();
    const host = mount(
      <LindoChatBubble senderName="Neo" onReply={onReply} testId="swipe-bubble">
        左滑测试消息
      </LindoChatBubble>
    );
    const swipeTarget = host.querySelector<HTMLElement>('[data-testid="swipe-bubble"] .group')!;

    const makeTouchEvent = (type: string, clientX: number, clientY = 100) => {
      const ev = new Event(type, { bubbles: true, cancelable: true });
      Object.defineProperty(ev, "touches", {
        value: type === "touchend" || type === "touchcancel" ? [] : [{ clientX, clientY }],
      });
      return ev;
    };

    // Fast left swipe >= 48px commits on touchend in same act tick
    act(() => {
      swipeTarget.dispatchEvent(makeTouchEvent("touchstart", 200));
      swipeTarget.dispatchEvent(makeTouchEvent("touchmove", 140));
      swipeTarget.dispatchEvent(makeTouchEvent("touchend", 140));
    });
    expect(onReply).toHaveBeenCalledTimes(1);

    // Drag left 56px then drag back right past start -> must NOT trigger onReply
    act(() => {
      swipeTarget.dispatchEvent(makeTouchEvent("touchstart", 200));
      swipeTarget.dispatchEvent(makeTouchEvent("touchmove", 144));
      swipeTarget.dispatchEvent(makeTouchEvent("touchmove", 210));
      swipeTarget.dispatchEvent(makeTouchEvent("touchend", 210));
    });
    expect(onReply).toHaveBeenCalledTimes(1);

    // Drag left 56px then touchcancel -> must NOT trigger onReply
    act(() => {
      swipeTarget.dispatchEvent(makeTouchEvent("touchstart", 200));
      swipeTarget.dispatchEvent(makeTouchEvent("touchmove", 144));
      swipeTarget.dispatchEvent(makeTouchEvent("touchcancel", 144));
    });
    expect(onReply).toHaveBeenCalledTimes(1);
  });

  it("20. P1 regression: LindoEmojiPicker uses valid ARIA group and cancels pending search debounce timer on tab click", () => {
    vi.useFakeTimers();
    const host = mount(
      <LindoEmojiPicker
        searchDebounceMs={120}
        groups={[
          {
            id: "g1",
            label: "动物",
            items: [{ id: "cat", code: "cat", label: "猫", unicode: "🐱" }],
          },
          {
            id: "g2",
            label: "物体",
            items: [{ id: "rocket", code: "rocket", label: "火箭", unicode: "🚀" }],
          },
        ]}
        onSelect={() => {}}
      />
    );

    expect(host.querySelector('[role="grid"]')).toBeNull();
    expect(host.querySelector('[role="group"][aria-label="表情列表"]')).not.toBeNull();

    const searchInput = host.querySelector<HTMLInputElement>('input[type="search"]')!;
    act(() => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!;
      setter.call(searchInput, "不存在的词");
      searchInput.dispatchEvent(new Event("input", { bubbles: true }));
    });
    // Click 物体 tab BEFORE debounce fires
    const g2Tab = Array.from(host.querySelectorAll<HTMLButtonElement>('[role="tab"]')).find((t) =>
      t.textContent?.includes("物体")
    )!;
    act(() => {
      g2Tab.click();
      vi.advanceTimersByTime(250);
    });
    // Stale search timer must not overwrite selected group with empty state
    expect(host.querySelector('button[aria-label="火箭"]')).not.toBeNull();
  });

  it("21. P1 regression: LindoOpenTabsBar unmatched activeId fallback tabIndex=0, scrubber touch-target, and @username dedupe", () => {
    const host = mount(
      <div>
        <LindoOpenTabsBar
          items={[
            { id: "a", title: "标签 A" },
            { id: "b", title: "标签 B" },
          ]}
          activeId="missing-id"
          onSelect={() => {}}
        />
        <LindoFloorScrubberRail currentFloor={2} totalFloors={10} onJumpToFloor={() => {}} />
        <LindoInlineQuoteCard authorName="Lucas" authorUsername="@jedilus" excerpt="摘要" />
        <LindoPostHeaderLine authorName="Lucas" authorUsername="@@jedilus" floorNumber={2} />
      </div>
    );

    const tabs = host.querySelectorAll<HTMLButtonElement>('[role="tab"]');
    expect(tabs[0]!.tabIndex).toBe(0);
    expect(tabs[1]!.tabIndex).toBe(-1);

    const slider = host.querySelector<HTMLElement>('[role="slider"]')!;
    expect(slider.className).toContain("lindo-touch-target");

    expect(host.textContent).not.toContain("@@jedilus");
    expect(host.textContent).toContain("@jedilus");
  });
});
