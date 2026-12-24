import React, { useMemo, useState } from "react";
import {
  LINDO_BUILTIN_THEME_PACKS,
  LindoBadge,
  LindoBottomSheet,
  LindoBrandMark,
  LindoButton,
  LindoCommandSearch,
  LindoConfirmDialog,
  LindoDivider,
  LindoErrorBoundary,
  LindoExternalLinkDialog,
  LindoImageLightbox,
  LindoListRow,
  LindoModalShell,
  LindoRadioGroup,
  LindoSegmentedControl,
  LindoSwitch,
  LindoThemeProvider,
  LindoThemeSwatchPicker,
  LindoToastHost,
  runLindoThemeTransition,
  type LindoBrandThemeKey,
  type LindoColorMode,
  type LindoColorPresetKey,
  type LindoDensityMode,
  type LindoThemeTransitionMode,
  type LindoToastItem,
} from "@lindo/ui-react";
import { FoundationsSection, PrimitivesSection } from "./sections/ShowcasePrimitives";
import { FormsSection } from "./sections/FormsSection";
import { LayoutSection } from "./sections/LayoutSection";
import { IconsGallerySection, OverlaysSection, PatternsSection } from "./sections/OverlaysAndPatternsSection";

const NAV_SECTIONS = [
  { id: "l0", label: "L0 · 底座与品牌", count: 4 },
  { id: "l1", label: "L1 · 基础与身份原子", count: 14 },
  { id: "l2", label: "L2 · 表单与选择", count: 11 },
  { id: "l3", label: "L3 · 列表与设置", count: 12 },
  { id: "l4", label: "L4 · 弹层与状态", count: 11 },
  { id: "l5", label: "L5 · 社区阅读与短评", count: 9 },
  { id: "icons", label: "矢量图标库 (157)", count: 157 },
] as const;

const LIGHTBOX_SAMPLE_SVG =
  "data:image/svg+xml;utf8," +
  encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="840" height="460" viewBox="0 0 840 460"><rect width="840" height="460" rx="16" fill="#161A23"/><rect x="40" y="40" width="760" height="380" rx="12" fill="#1B202B" stroke="rgba(255,255,255,0.08)"/><text x="420" y="218" text-anchor="middle" fill="#FCD34D" font-family="-apple-system,sans-serif" font-size="28" font-weight="700">Lindo UI · Lightbox Sample</text><text x="420" y="254" text-anchor="middle" fill="#9297A3" font-family="-apple-system,sans-serif" font-size="15">支持滚轮 / 按钮缩放与 Esc 快速关闭</text></svg>`
  );

export function App(): React.ReactElement {
  const initialParams = useMemo(() => new URLSearchParams(window.location.search), []);
  const [mode, setMode] = useState<LindoColorMode>(initialParams.get("mode") === "light" ? "light" : "dark");
  const [preset, setPreset] = useState<LindoColorPresetKey>(
    (initialParams.get("preset") as LindoColorPresetKey) || "lindo_default"
  );
  const [density, setDensity] = useState<LindoDensityMode>(
    initialParams.get("density") === "lightweight" ? "lightweight" : "standard"
  );
  const [brandTheme, setBrandTheme] = useState<LindoBrandThemeKey>(
    (initialParams.get("accent") as LindoBrandThemeKey) || "OFFICIAL_GOLD"
  );
  const [themePackId, setThemePackId] = useState<string>(initialParams.get("pack") || "none");
  const [transitionMode, setTransitionMode] = useState<LindoThemeTransitionMode>("ripple");
  const [fontScale, setFontScale] = useState<number>(1.0);
  const [reduceMotion, setReduceMotion] = useState(false);
  const [viewport, setViewport] = useState<"desktop" | "mobile">("desktop");

  // Shared cross-section & overlay state
  const [exportScope, setExportScope] = useState<"op" | "op_all" | "loaded">("op");
  const [compactTopics, setCompactTopics] = useState(false);
  const [exportModalOpen, setExportModalOpen] = useState(false);
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [sheetOpen, setSheetOpen] = useState(false);
  const [extLinkOpen, setExtLinkOpen] = useState(false);
  const [extLinkRisky, setExtLinkRisky] = useState(false);
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");
  const [recentSearches, setRecentSearches] = useState([
    "lindo-ui", "鸿蒙 NEXT", "Brand v4", "直连 ECH", "MCP", "SwiftUI", "Compose", "Tailwind v4",
  ]);
  const [lightboxOpen, setLightboxOpen] = useState(false);
  const [toasts, setToasts] = useState<LindoToastItem[]>([]);
  const toastTimersRef = React.useRef<Set<ReturnType<typeof setTimeout>>>(new Set());

  React.useEffect(() => {
    const timers = toastTimersRef.current;
    return () => {
      for (const timer of timers) clearTimeout(timer);
      timers.clear();
    };
  }, []);

  const withSmoothTheme = (update: () => void) => {
    runLindoThemeTransition(update, { mode: transitionMode, reduceMotion });
  };

  const pushToast = (message: string, tone: LindoToastItem["tone"] = "neutral") => {
    const id = `${Date.now()}_${Math.random()}`;
    setToasts((prev) => [...prev.slice(-2), { id, message, tone }]);
    const timer = setTimeout(() => {
      toastTimersRef.current.delete(timer);
      setToasts((prev) => prev.filter((t) => t.id !== id));
    }, 2400);
    toastTimersRef.current.add(timer);
  };

  return (
    <LindoThemeProvider
      mode={mode}
      preset={preset}
      density={density}
      brandTheme={brandTheme}
      themePack={themePackId === "none" ? null : themePackId}
      transition={transitionMode}
      fontScale={fontScale}
      reduceMotion={reduceMotion}
      className="min-h-screen flex"
    >
      <aside
        className="w-[232px] shrink-0 sticky top-0 h-screen overflow-y-auto flex flex-col justify-between p-4 hidden md:flex"
        style={{
          backgroundColor: "var(--lindo-feed-surface)",
          borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        <div className="flex flex-col gap-4">
          <div className="flex items-center justify-between px-1">
            <LindoBrandMark size={28} showWordmark />
            <LindoBadge tone="accent">UI v0.1</LindoBadge>
          </div>
          <p className="m-0 px-1 lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            @lindo/ui-react 活标杆实验室 · 61 组件实时调试
          </p>
          <LindoDivider soft />
          <nav aria-label="组件分区导航" className="flex flex-col gap-0.5">
            {NAV_SECTIONS.map((s) => (
              <a
                key={s.id}
                href={`#${s.id}`}
                className="flex items-center justify-between px-2.5 py-2 no-underline lindo-text-sub lindo-interactive lindo-focus-ring"
                style={{ color: "var(--lindo-ink-secondary)", borderRadius: "var(--lindo-radius-xs)" }}
              >
                <span className="truncate">{s.label}</span>
                <span className="lindo-text-caption tabular-nums" style={{ color: "var(--lindo-ink-tertiary)" }}>
                  {s.count}
                </span>
              </a>
            ))}
          </nav>
        </div>

        <div className="flex flex-col gap-2 pt-4">
          <LindoDivider soft />
          <LindoButton variant="tonal" leadingIcon="Search" fullWidth onClick={() => setSearchOpen(true)}>
            打开命令搜索 ⌘K
          </LindoButton>
        </div>
      </aside>

      <div className="flex-1 min-w-0 flex flex-col">
        <header
          className="sticky top-0 z-20 px-6 py-2.5 flex flex-col gap-2"
          style={{
            backgroundColor: "var(--lindo-canvas)",
            borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <div className="flex flex-wrap items-center justify-between gap-2.5">
            <div className="flex flex-wrap items-center gap-2">
              <LindoSegmentedControl
                ariaLabel="深浅模式"
                value={mode}
                onChange={(v) => withSmoothTheme(() => setMode(v))}
                options={[
                  { value: "dark", label: "深色", icon: "Moon" },
                  { value: "light", label: "浅色", icon: "Sun" },
                ]}
              />
              <LindoSegmentedControl
                ariaLabel="表面预设"
                value={preset}
                onChange={(v) => withSmoothTheme(() => { setThemePackId("none"); setPreset(v); })}
                options={[
                  { value: "lindo_default", label: "Lindo 默认" },
                  { value: "linuxdo_web", label: "官方网页版" },
                  { value: "soft_charcoal", label: "柔和深灰" },
                ]}
              />
              <LindoSegmentedControl
                ariaLabel="风格密度"
                value={density}
                onChange={(v) => withSmoothTheme(() => setDensity(v))}
                options={[
                  { value: "standard", label: "标准" },
                  { value: "lightweight", label: "极简轻量" },
                ]}
              />
              <LindoSegmentedControl
                ariaLabel="预览宽度"
                value={viewport}
                onChange={setViewport}
                options={[
                  { value: "desktop", label: "桌面宽" },
                  { value: "mobile", label: "移动 390" },
                ]}
              />
            </div>

            <div className="flex flex-wrap items-center gap-3">
              <LindoThemeSwatchPicker value={brandTheme} onChange={(v) => withSmoothTheme(() => setBrandTheme(v))} />
              <div className="flex items-center gap-1.5">
                <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>减少动效</span>
                <LindoSwitch checked={reduceMotion} onChange={setReduceMotion} label="减少动效" />
              </div>
            </div>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap items-center gap-2">
              <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>可拓展主题包</span>
              <LindoSegmentedControl
                size="sm"
                ariaLabel="可拓展主题包"
                value={themePackId}
                onChange={(id) => withSmoothTheme(() => setThemePackId(id))}
                options={[
                  { value: "none", label: "默认内核" },
                  ...LINDO_BUILTIN_THEME_PACKS.map((p) => ({
                    value: p.id,
                    label: p.kind === "seasonal" ? `${p.label} · 节日` : p.label,
                  })),
                ]}
              />
            </div>
            <div className="flex items-center gap-2">
              <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>切换过渡</span>
              <LindoSegmentedControl
                size="sm"
                ariaLabel="主题切换过渡"
                value={transitionMode}
                onChange={setTransitionMode}
                options={[
                  { value: "ripple", label: "波纹扩散" },
                  { value: "crossfade", label: "柔和淡入" },
                  { value: "instant", label: "即时" },
                ]}
              />
            </div>
          </div>
        </header>

        <main
          className="mx-auto w-full px-6 pb-20 transition-all duration-200"
          style={{ maxWidth: viewport === "mobile" ? "438px" : "940px" }}
        >
          <LindoErrorBoundary>
            <FoundationsSection fontScale={fontScale} />
            <PrimitivesSection pushToast={pushToast} onOpenConfirm={() => setConfirmOpen(true)} />
            <FormsSection
              fontScale={fontScale}
              onCommitFontScale={setFontScale}
              searchQuery={searchQuery}
              onSearchQueryChange={setSearchQuery}
              exportScope={exportScope}
              onExportScopeChange={setExportScope}
              pushToast={pushToast}
            />
            <LayoutSection
              brandTheme={brandTheme}
              onBrandThemeChange={(v) => withSmoothTheme(() => setBrandTheme(v))}
              pushToast={pushToast}
            />
            <OverlaysSection
              onOpenExportModal={() => setExportModalOpen(true)}
              onOpenConfirm={() => setConfirmOpen(true)}
              onOpenSheet={() => setSheetOpen(true)}
              onOpenExternalLink={(risky) => { setExtLinkRisky(risky); setExtLinkOpen(true); }}
              onToggleCompactTopics={() => setCompactTopics((v) => !v)}
              pushToast={pushToast}
            />
            <PatternsSection
              compactTopics={compactTopics}
              onCompactTopicsChange={setCompactTopics}
              onOpenLightbox={() => setLightboxOpen(true)}
              pushToast={pushToast}
            />
            <IconsGallerySection pushToast={pushToast} />
          </LindoErrorBoundary>
        </main>
      </div>

      {/* Live Overlay Instances */}
      <LindoModalShell
        open={exportModalOpen}
        onClose={() => setExportModalOpen(false)}
        title="导出帖子"
        subtitle="单一标准 ModalShell + 内部平铺 RadioGroup（无卡片套娃）"
        footer={
          <>
            <LindoButton variant="tonal" onClick={() => setExportModalOpen(false)}>取消</LindoButton>
            <LindoButton
              variant="primary"
              leadingIcon="Download"
              onClick={() => { setExportModalOpen(false); pushToast("已导出 Markdown 文件", "success"); }}
            >
              导出 Markdown
            </LindoButton>
          </>
        }
      >
        <LindoRadioGroup
          value={exportScope}
          onChange={setExportScope}
          options={[
            { value: "op", label: "仅主帖 (#1)", description: "适合归档教程与长文笔记" },
            { value: "op_all", label: "当前已加载的楼主楼层 (5 层)", description: "仅导出当前已加载内容" },
            { value: "loaded", label: "当前已加载的全部楼层 (19 层)", description: "保留完整楼层讨论结构" },
          ]}
        />
      </LindoModalShell>

      <LindoExternalLinkDialog
        open={extLinkOpen}
        url={extLinkRisky ? "http://198.51.100.42/login?redirect=linux.do" : "https://github.com/lucaslus/LinDo"}
        tier={extLinkRisky ? "risky" : "normal"}
        riskReason={extLinkRisky ? "该链接为明文 HTTP IP 地址，请谨慎确认后再继续访问。" : undefined}
        onCancel={() => setExtLinkOpen(false)}
        onConfirm={(remember) => {
          setExtLinkOpen(false);
          pushToast(remember ? "已信任该域名并打开链接" : "正在外部浏览器打开", "success");
        }}
      />

      <LindoConfirmDialog
        open={confirmOpen}
        onClose={() => setConfirmOpen(false)}
        onConfirm={() => { setConfirmOpen(false); pushToast("已删除该草稿", "danger"); }}
        title="删除草稿"
        description="删除后无法恢复该本地草稿内容，是否继续？"
        confirmLabel="确认删除"
        destructive
      />

      <LindoBottomSheet
        open={sheetOpen}
        onClose={() => setSheetOpen(false)}
        title="固定帖子抽屉（无毛玻璃 · 自适应高）"
      >
        <LindoListRow onClick={() => setSheetOpen(false)}>
          <span className="lindo-text-body">【Lindo】HarmonyOS NEXT 客户端内测预约帖</span>
        </LindoListRow>
        <LindoListRow onClick={() => setSheetOpen(false)} showDivider={false}>
          <span className="lindo-text-body">【开源推广】Lindo 多端原生客户端主帖</span>
        </LindoListRow>
      </LindoBottomSheet>

      <LindoCommandSearch
        open={searchOpen}
        onClose={() => setSearchOpen(false)}
        query={searchQuery}
        onQueryChange={setSearchQuery}
        onSubmitSearch={(q) => pushToast(`搜索：${q || "(全部)"}`)}
        recentSearches={recentSearches}
        onRemoveRecent={(item) => setRecentSearches((prev) => prev.filter((x) => x !== item))}
        onClearRecent={() => setRecentSearches([])}
        hotKeywords={["Lindo UI", "HarmonyOS", "SwiftUI", "Compose", "直连"]}
        onOpenDirectUrl={(url) => { setSearchOpen(false); pushToast(`直达帖子：${url}`, "success"); }}
      />

      <LindoImageLightbox
        open={lightboxOpen}
        src={LIGHTBOX_SAMPLE_SVG}
        alt="Lindo UI 原图灯箱示例"
        onClose={() => setLightboxOpen(false)}
      />

      <LindoToastHost
        toasts={toasts}
        onDismiss={(id) => setToasts((prev) => prev.filter((t) => t.id !== id))}
      />
    </LindoThemeProvider>
  );
}
