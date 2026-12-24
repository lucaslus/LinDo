import React, { act } from "react";
import { createRoot, type Root } from "react-dom/client";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  computeLindoBoostStats,
  computeLindoTieredFontScales,
  LINDO_BUILTIN_THEME_PACKS,
  LindoAvatar,
  LindoBadge,
  LindoBoostComposer,
  LindoBoostStrip,
  LindoButton,
  LindoCategoryBadge,
  LindoCheckbox,
  LindoCommandSearch,
  LindoContentBlock,
  LindoCopyAction,
  LindoDatePicker,
  LindoDiscreteSlider,
  LindoExternalLinkDialog,
  LindoGrantedBadge,
  LindoIcon,
  LindoInput,
  LindoModalShell,
  LindoRadioGroup,
  LindoRankingList,
  LindoRefreshButton,
  LindoReorderableList,
  LindoSettingActionRow,
  LindoStatusBanner,
  LindoSwitch,
  LindoTagChip,
  LindoThemeProvider,
  LindoTopicRow,
  LindoUserTitleTag,
  listLindoThemePacks,
  registerLindoCategoryRules,
  registerLindoIcons,
  registerLindoTagRules,
  registerLindoThemePack,
  resolveLindoCategoryVisual,
  resolveLindoPalette,
  resolveLindoTagVisual,
  runLindoThemeTransition,
  unregisterLindoIcon,
  unregisterLindoThemePack,
} from "../index";

(globalThis as unknown as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let container: HTMLDivElement;
let root: Root;

beforeEach(() => {
  container = document.createElement("div");
  document.body.appendChild(container);
  root = createRoot(container);
});

afterEach(() => {
  act(() => {
    root.unmount();
  });
  container.remove();
  document.body.innerHTML = "";
});

function render(node: React.ReactElement) {
  act(() => {
    root.render(<LindoThemeProvider>{node}</LindoThemeProvider>);
  });
}

describe("@lindo/ui-react behavioral contracts", () => {
  it("computes nonlinear 3-tier font scales with safety clamps", () => {
    expect(computeLindoTieredFontScales(1.0)).toEqual({ reading: 1, meta: 1, chrome: 1 });
    const max = computeLindoTieredFontScales(1.28);
    expect(max.reading).toBe(1.28);
    expect(max.meta).toBe(1.14);
    expect(max.chrome).toBe(1.07);
    const min = computeLindoTieredFontScales(0.88);
    expect(min.reading).toBe(0.88);
    expect(min.meta).toBe(0.94);
    expect(min.chrome).toBe(0.97);
  });

  it("resolves lightweight density radius collapse and non-red verify tokens even under IDEAL_RED", () => {
    const lw = resolveLindoPalette({ mode: "light", density: "lightweight", brandTheme: "GEEK_BLUE" });
    expect(lw.radius).toEqual({ none: 0, xs: 0, sm: 0, md: 6, pill: 9999 });
    expect(lw.verifyTint).toBe("#92400E");
    expect(lw.verifyBg).toBe("#E5E7EB");
    expect(lw.verifyTint).not.toBe(lw.danger);

    // P0-1 Redline #4 (Verify-Never-Red): IDEAL_RED brand MUST NEVER turn verifyTint red!
    const idealRedDark = resolveLindoPalette({ mode: "dark", brandTheme: "IDEAL_RED" });
    expect(idealRedDark.accent).toBe("#F87171");
    expect(idealRedDark.verifyTint).toBe("#FCD34D");
    expect(idealRedDark.verifyTint).not.toBe(idealRedDark.danger);
    const idealRedLight = resolveLindoPalette({ mode: "light", brandTheme: "IDEAL_RED" });
    expect(idealRedLight.accent).toBe("#B91C1C");
    expect(idealRedLight.verifyTint).toBe("#92400E");
    expect(idealRedLight.verifyTint).not.toBe(idealRedLight.danger);
  });

  it("syncs 4D theme attributes to container and documentElement", () => {
    act(() => {
      root.render(
        <LindoThemeProvider
          mode="light"
          preset="soft_charcoal"
          density="lightweight"
          brandTheme="BAMBOO_GREEN"
          fontScale={1.12}
        >
          <span>hello</span>
        </LindoThemeProvider>
      );
    });
    expect(document.documentElement.dataset.lindoMode).toBe("light");
    expect(document.documentElement.dataset.lindoPreset).toBe("soft_charcoal");
    expect(document.documentElement.dataset.lindoDensity).toBe("lightweight");
    expect(document.documentElement.dataset.lindoAccent).toBe("BAMBOO_GREEN");
  });

  it("disables LindoButton when loading and renders inline spinner without bounce", () => {
    const onClick = vi.fn();
    render(
      <LindoButton variant="primary" loading onClick={onClick}>
        导出 Markdown
      </LindoButton>
    );
    const btn = container.querySelector("button")!;
    expect(btn.disabled).toBe(true);
    expect(btn.getAttribute("aria-busy")).toBe("true");
    expect(btn.querySelector('[role="status"]')).not.toBeNull();
    expect(btn.innerHTML).not.toContain("animate-bounce");
  });

  it("formats trustLevel badges consistently as Lv.N and caps unread counts at 99+", () => {
    render(
      <div>
        <LindoBadge kind="trustLevel" level={3} />
        <LindoBadge kind="count" count={128} />
      </div>
    );
    expect(container.textContent).toContain("Lv.3");
    expect(container.textContent).toContain("99+");
  });

  it("guards LindoInput Enter submit during IME composition", () => {
    const onSubmit = vi.fn();
    render(<LindoInput value="中文" onChange={() => {}} onSubmitEnter={onSubmit} />);
    const input = container.querySelector("input")!;

    act(() => {
      const ev = new KeyboardEvent("keydown", { key: "Enter", keyCode: 229, bubbles: true });
      input.dispatchEvent(ev);
    });
    expect(onSubmit).not.toHaveBeenCalled();

    act(() => {
      const ev = new KeyboardEvent("keydown", { key: "Enter", keyCode: 13, bubbles: true });
      input.dispatchEvent(ev);
    });
    expect(onSubmit).toHaveBeenCalledWith("中文");
  });

  it("toggles LindoSwitch and custom LindoCheckbox with ARIA semantics and zero raw checkboxes", () => {
    const onSw = vi.fn();
    const onCb = vi.fn();
    render(
      <div>
        <LindoSwitch checked={false} onChange={onSw} label="轻量模式" />
        <LindoCheckbox checked={false} onChange={onCb} label="同意社区规则" />
      </div>
    );
    expect(container.querySelector('input[type="checkbox"]')).toBeNull();
    const sw = container.querySelector('[role="switch"]') as HTMLButtonElement;
    const cb = container.querySelector('[role="checkbox"]') as HTMLButtonElement;
    act(() => {
      sw.click();
      cb.click();
    });
    expect(onSw).toHaveBeenCalledWith(true);
    expect(onCb).toHaveBeenCalledWith(true);
  });

  it("switches LindoRadioGroup options and commits LindoDiscreteSlider steps", () => {
    const onRadio = vi.fn();
    const onCommit = vi.fn();
    render(
      <div>
        <LindoRadioGroup
          value="op"
          onChange={onRadio}
          options={[
            { value: "op", label: "仅主帖" },
            { value: "all", label: "全部已加载楼层" },
          ]}
        />
        <LindoDiscreteSlider
          value={1.0}
          onCommit={onCommit}
          steps={[
            { value: 0.88, label: "最小" },
            { value: 1.0, label: "标准" },
            { value: 1.28, label: "最大" },
          ]}
        />
      </div>
    );
    const radios = container.querySelectorAll('[role="radio"]');
    act(() => {
      (radios[1] as HTMLButtonElement).click();
    });
    expect(onRadio).toHaveBeenCalledWith("all");

    const maxBtn = Array.from(container.querySelectorAll("button")).find((b) => b.textContent === "最大")!;
    act(() => {
      maxBtn.click();
    });
    expect(onCommit).toHaveBeenCalledWith(1.28);
  });

  it("portals LindoModalShell to document.body and closes on Escape", () => {
    const onClose = vi.fn();
    render(
      <LindoModalShell open onClose={onClose} title="导出帖子">
        <p>正文内容</p>
      </LindoModalShell>
    );
    const dialog = document.body.querySelector('[role="dialog"]');
    expect(dialog).not.toBeNull();
    expect(container.contains(dialog)).toBe(false);

    act(() => {
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    });
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("renders LindoStatusBanner verify state with role=status and neutral verify tokens (never alert/red)", () => {
    render(<LindoStatusBanner kind="verify" title="需要完成安全确认" actionLabel="去验证" onAction={() => {}} />);
    const banner = container.querySelector('[data-lindo-status-kind="verify"]') as HTMLElement;
    expect(banner.getAttribute("role")).toBe("status");
    expect(banner.style.backgroundColor).toBe("var(--lindo-verify-bg)");
  });

  it("collapses recent searches to <= 6 and detects direct topic URLs in LindoCommandSearch", () => {
    const onDirect = vi.fn();
    render(
      <LindoCommandSearch
        open
        onClose={() => {}}
        query=""
        onQueryChange={() => {}}
        onSubmitSearch={() => {}}
        recentSearches={["1", "2", "3", "4", "5", "6", "7", "8"]}
      />
    );
    expect(document.body.textContent).toContain("展开其余 2 条");

    act(() => {
      root.render(
        <LindoThemeProvider>
          <LindoCommandSearch
            open
            onClose={() => {}}
            query="https://linux.do/t/topic/3374964"
            onQueryChange={() => {}}
            onSubmitSearch={() => {}}
            onOpenDirectUrl={onDirect}
          />
        </LindoThemeProvider>
      );
    });
    const jumpBtn = Array.from(document.body.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("直达帖子链接")
    )!;
    act(() => {
      jumpBtn.click();
    });
    expect(onDirect).toHaveBeenCalledWith("https://linux.do/t/topic/3374964");
  });

  it("opens calendar popover on LindoDatePicker and picks a date", () => {
    const onChange = vi.fn();
    render(<LindoDatePicker value="2026-12-24" onChange={onChange} />);
    const trigger = container.querySelector("button")!;
    act(() => {
      trigger.click();
    });
    const day15 = Array.from(document.body.querySelectorAll<HTMLButtonElement>('[role="dialog"] button')).find(
      (b) => b.textContent === "15"
    )!;
    act(() => {
      day15.click();
    });
    expect(onChange).toHaveBeenCalledWith("2026-12-15");
  });

  it("renders LindoRankingList with accent on #1 and neutral on #2+", () => {
    render(
      <LindoRankingList
        title="热门话题"
        items={[
          { id: "a", rank: 1, title: "第一帖", stats: "100 回复" },
          { id: "b", rank: 2, title: "第二帖", stats: "80 回复" },
        ]}
      />
    );
    const ranks = Array.from(container.querySelectorAll("span")).filter(
      (el) => el.textContent === "1" || el.textContent === "2"
    );
    expect(ranks[0].style.color).toBe("var(--lindo-accent)");
    expect(ranks[1].style.color).toBe("var(--lindo-ink-secondary)");
  });

  it("auto-centers LindoRadioGroup & LindoCheckbox when description is omitted, and top-aligns when provided", () => {
    render(
      <div>
        <LindoRadioGroup
          value="a"
          onChange={() => {}}
          options={[
            { value: "a", label: "简洁选项" },
            { value: "b", label: "带说明选项", description: "补充说明文本" },
          ]}
        />
        <LindoCheckbox checked={false} onChange={() => {}} label="无说明居中复选框" />
        <LindoCheckbox checked={true} onChange={() => {}} label="含说明复选框" description="次级说明" />
      </div>
    );
    const radios = container.querySelectorAll<HTMLButtonElement>('[role="radio"]');
    expect(radios[0].className).toContain("items-center");
    expect(radios[0].className).not.toContain("items-start");
    expect(radios[0].querySelector('span[aria-hidden="true"]')?.className).not.toContain("mt-0.5");
    expect(radios[1].className).toContain("items-start");

    const checkboxes = container.querySelectorAll<HTMLButtonElement>('[role="checkbox"]');
    expect(checkboxes[0].className).toContain("items-center");
    expect(checkboxes[1].className).toContain("items-start");
  });

  it("supports inline verify StatusBanner, collapsible ContentBlock, and minimal-prop TopicRow", () => {
    render(
      <div>
        <LindoStatusBanner
          kind="verify"
          variant="inline"
          title="需安全确认后发送"
          actionLabel="去验证"
          onAction={() => {}}
        />
        <LindoContentBlock kind="special" title="折叠说明" collapsible defaultCollapsed>
          隐藏详情内容
        </LindoContentBlock>
        <LindoTopicRow title="仅标题精简话题行" />
      </div>
    );
    const inlineBar = container.querySelector('[data-lindo-status-variant="inline"]') as HTMLElement;
    expect(inlineBar).not.toBeNull();
    expect(inlineBar.style.backgroundColor).toBe("");
    expect(container.textContent).not.toContain("隐藏详情内容");
    const toggleBtn = Array.from(container.querySelectorAll("button")).find((b) =>
      b.textContent?.includes("折叠说明")
    )!;
    act(() => {
      toggleBtn.click();
    });
    expect(container.textContent).toContain("隐藏详情内容");
    expect(container.textContent).toContain("仅标题精简话题行");
  });

  it("resolves official LINUX DO categories (with restricted lock), icon tags, and avatar site rules", () => {
    expect(resolveLindoCategoryVisual("深海幽域, Lv3").restricted).toBe(true);
    expect(resolveLindoCategoryVisual("开发调优").iconName).toBe("FaCode");
    expect(resolveLindoTagVisual("Claude")?.iconName).toBe("FaRobot");
    expect(resolveLindoTagVisual("纯水")?.iconName).toBe("FaFaucet");

    render(
      <div>
        <LindoAvatar name="Neo" username="neo" size="md" />
        <LindoAvatar name="Shop" primaryGroupName="g-merchant" size="md" />
        <LindoCategoryBadge name="深海幽域, Lv3" />
        <LindoTagChip tag="Claude" />
        <LindoUserTitleTag title="种子用户" />
        <LindoGrantedBadge name="社区贡献者" tier="gold" count={3} />
      </div>
    );
    const avatars = container.querySelectorAll("[data-lindo-avatar-glow]");
    expect(avatars[0].getAttribute("data-lindo-avatar-glow")).toBe("blue");
    expect(avatars[0].getAttribute("data-lindo-avatar-shape")).toBe("square");
    expect(avatars[1].getAttribute("data-lindo-avatar-glow")).toBe("gold");
    expect(container.querySelector('[data-lindo-title-style="holographic"]')).not.toBeNull();
    expect(container.textContent).toContain("×3");

    // In lightweight mode, avatar collapses glow & holographic title falls back to neutral
    act(() => {
      root.render(
        <LindoThemeProvider density="lightweight">
          <LindoAvatar name="Neo" username="neo" size="md" />
          <LindoUserTitleTag title="种子用户" />
        </LindoThemeProvider>
      );
    });
    expect(container.querySelector("[data-lindo-avatar-glow]")?.getAttribute("data-lindo-avatar-glow")).toBe("none");
    expect(container.querySelector('[data-lindo-title-style="neutral"]')).not.toBeNull();
  });

  it("expands/deletes LindoBoostStrip pills and validates 16-char / 5-emoji limits in LindoBoostComposer", () => {
    expect(computeLindoBoostStats("🚀 前排支持").canSubmit).toBe(true);
    expect(computeLindoBoostStats("一二三四五六七八九十一二三四五六七").exceedsLength).toBe(true);
    expect(computeLindoBoostStats("🚀🚀🚀🚀🚀🚀").exceedsEmojiLimit).toBe(true);

    const onInspect = vi.fn();
    const onDelete = vi.fn();
    const onSubmit = vi.fn();
    render(
      <div>
        <LindoBoostStrip
          items={[{ id: 1, username: "jedilus", content: "🚀 前排支持", canDelete: true }]}
          onInspectUser={onInspect}
          onDelete={onDelete}
        />
        <LindoBoostComposer onSubmit={onSubmit} />
      </div>
    );
    const pill = container.querySelector('button[aria-expanded="false"]') as HTMLButtonElement;
    act(() => {
      pill.click();
    });
    expect(container.textContent).toContain("@jedilus");
    const delBtn = container.querySelector('button[aria-label="删除短评"]') as HTMLButtonElement;
    act(() => {
      delBtn.click();
    });
    expect(onDelete).toHaveBeenCalledWith(1);

    // Quick phrase submits immediately
    const trayBtn = container.querySelector('button[aria-label="展开快捷短语与表情"]') as HTMLButtonElement;
    act(() => {
      trayBtn.click();
    });
    const phraseBtn = Array.from(container.querySelectorAll("button")).find(
      (b) => !b.hasAttribute("aria-expanded") && b.textContent?.includes("前排支持")
    )!;
    act(() => {
      phraseBtn.click();
    });
    expect(onSubmit).toHaveBeenCalledWith("🚀 前排支持");
  });

  it("supports RefreshButton spin-to-check, CopyAction feedback, ReorderableList move, SettingActionRow centering, and ExternalLinkDialog", () => {
    const onReorder = vi.fn();
    const onCopied = vi.fn();
    const onConfirmLink = vi.fn();

    render(
      <div>
        <LindoRefreshButton refreshing={true} onRefresh={() => {}} />
        <LindoCopyAction text="https://linux.do" onCopied={onCopied} />
        <LindoSettingActionRow title="诊断日志" value="v1.1.77" onClick={() => {}} />
        <LindoReorderableList
          items={[
            { id: "a", label: "首页" },
            { id: "b", label: "发现" },
          ]}
          onReorder={onReorder}
        />
        <LindoExternalLinkDialog
          open
          url="https://github.com/lucaslus/LinDo"
          onConfirm={onConfirmLink}
          onCancel={() => {}}
        />
      </div>
    );
    expect(container.querySelector('[data-lindo-refresh-state="spinning"]')).not.toBeNull();

    // Transition refreshing true -> false triggers transient success checkmark on the same mounted instance
    act(() => {
      root.render(
        <LindoThemeProvider>
          <div>
            <LindoRefreshButton refreshing={false} onRefresh={() => {}} />
            <LindoCopyAction text="https://linux.do" onCopied={onCopied} />
            <LindoSettingActionRow title="诊断日志" value="v1.1.77" onClick={() => {}} />
            <LindoReorderableList
              items={[
                { id: "a", label: "首页" },
                { id: "b", label: "发现" },
              ]}
              onReorder={onReorder}
            />
            <LindoExternalLinkDialog
              open
              url="https://github.com/lucaslus/LinDo"
              onConfirm={onConfirmLink}
              onCancel={() => {}}
            />
          </div>
        </LindoThemeProvider>
      );
    });
    expect(container.querySelector('[data-lindo-refresh-state="done"]')).not.toBeNull();

    const copyBtn = container.querySelector('button[aria-label="复制"]') as HTMLButtonElement;
    act(() => {
      copyBtn.click();
    });
    expect(onCopied).toHaveBeenCalledWith("https://linux.do");

    const moveDown = container.querySelector('button[aria-label="下移 首页"]') as HTMLButtonElement;
    act(() => {
      moveDown.click();
    });
    expect(onReorder).toHaveBeenCalledWith(["b", "a"]);

    const trustCb = document.body.querySelector('[role="dialog"] [role="checkbox"]') as HTMLButtonElement;
    const goBtn = Array.from(document.body.querySelectorAll<HTMLButtonElement>('[role="dialog"] button')).find(
      (b) => b.textContent?.includes("继续访问")
    )!;
    act(() => {
      trustCb.click();
    });
    act(() => {
      goBtn.click();
    });
    expect(onConfirmLink).toHaveBeenCalledWith(true);
  });

  it("supports extensible ThemePacks (built-in & runtime), custom icons, custom community rules, and global component defaults", () => {
    expect(LINDO_BUILTIN_THEME_PACKS.map((p) => p.id)).toEqual([
      "oled_midnight",
      "warm_paper",
      "winter_hearth",
    ]);

    registerLindoThemePack({
      id: "spring_vermilion",
      label: "新春朱砂",
      kind: "seasonal",
      surface: { dark: { canvas: "#1A1212" } },
      brand: { dark: { accent: "#F87171" } },
      extensions: { lanternGlow: "rgba(248, 113, 113, 0.16)" },
    });
    registerLindoIcons({
      CustomLantern: {
        viewBox: "0 0 24 24",
        category: "custom",
        paths: [{ d: "M12 4 V20", fill: "none", stroke: "currentColor", strokeWidth: 2 }],
      },
    });
    registerLindoCategoryRules([
      {
        id: "festival",
        iconKey: "lantern",
        iconName: "FaGift",
        color: "#F59E0B",
        keywords: ["春节活动"],
        restricted: false,
      },
    ]);
    registerLindoTagRules([
      {
        id: "newyear",
        iconName: "FaFire",
        color: "#EF4444",
        exact: ["新春"],
        contains: [],
        exactLower: [],
      },
    ]);

    expect(listLindoThemePacks().some((p) => p.id === "spring_vermilion")).toBe(true);
    expect(resolveLindoCategoryVisual("春节活动").iconName).toBe("FaGift");
    expect(resolveLindoTagVisual("新春")?.iconName).toBe("FaFire");

    act(() => {
      root.render(
        <LindoThemeProvider
          mode="dark"
          themePack="spring_vermilion"
          components={{ avatar: { autoSiteRules: false } }}
        >
          <LindoIcon name="CustomLantern" label="自定义灯笼" />
          <LindoAvatar name="Neo" username="neo" size="md" />
        </LindoThemeProvider>
      );
    });

    expect(document.documentElement.dataset.lindoThemePack).toBe("spring_vermilion");
    expect(document.documentElement.style.getPropertyValue("--lindo-canvas")).toBe("#1A1212");
    expect(document.documentElement.style.getPropertyValue("--lindo-ext-lantern-glow")).toBe(
      "rgba(248, 113, 113, 0.16)"
    );
    expect(container.querySelector('svg[aria-label="自定义灯笼"] path')?.getAttribute("d")).toBe("M12 4 V20");
    // Global component default disabled site auto-glow on @neo
    expect(container.querySelector("[data-lindo-avatar-glow]")?.getAttribute("data-lindo-avatar-glow")).toBe("none");

    // Removing themePack cleans up dynamic CSS overrides cleanly
    act(() => {
      root.render(
        <LindoThemeProvider mode="dark" themePack={null}>
          <span>clean</span>
        </LindoThemeProvider>
      );
    });
    expect(document.documentElement.dataset.lindoThemePack).toBeUndefined();
    expect(document.documentElement.style.getPropertyValue("--lindo-canvas")).toBe("");
    expect(document.documentElement.style.getPropertyValue("--lindo-ext-lantern-glow")).toBe("");

    unregisterLindoThemePack("spring_vermilion");
    unregisterLindoIcon("CustomLantern");
  });

  it("runs silky theme transitions via View Transitions API, falls back cleanly, and honors reduceMotion", () => {
    const update = vi.fn();

    // 1. reduceMotion -> instant, no fallback attribute
    delete document.documentElement.dataset.lindoThemeTransitioning;
    runLindoThemeTransition(update, { mode: "ripple", reduceMotion: true });
    expect(update).toHaveBeenCalledTimes(1);
    expect(document.documentElement.dataset.lindoThemeTransitioning).toBeUndefined();

    // 2. Fallback path (no startViewTransition in jsdom) sets temporary transitioning flag
    runLindoThemeTransition(update, { mode: "crossfade", reduceMotion: false });
    expect(update).toHaveBeenCalledTimes(2);
    expect(document.documentElement.dataset.lindoThemeTransitioning).toBe("true");
    delete document.documentElement.dataset.lindoThemeTransitioning;

    // 3. Native View Transitions API path sets ripple coordinates & mode
    const mockVt = vi.fn((cb: () => void) => {
      cb();
      return { ready: Promise.resolve(), finished: Promise.resolve() };
    });
    (document as unknown as { startViewTransition?: typeof mockVt }).startViewTransition = mockVt;
    runLindoThemeTransition(update, { mode: "ripple", origin: { x: 120, y: 40 } });
    expect(mockVt).toHaveBeenCalledTimes(1);
    expect(document.documentElement.style.getPropertyValue("--lindo-vt-x")).toBe("120px");
    expect(document.documentElement.style.getPropertyValue("--lindo-vt-y")).toBe("40px");
    delete (document as unknown as { startViewTransition?: typeof mockVt }).startViewTransition;
  });
});
