import React, { Suspense, lazy, useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  LINDO_BRAND_THEMES,
  LINDO_BUILTIN_THEME_PACKS,
  LINDO_ICON_NAMES,
  LindoBadge,
  LindoBottomSheet,
  LindoBrandMark,
  LindoButton,
  LindoCommandSearch,
  LindoConfirmDialog,
  LindoDivider,
  LindoEmptyState,
  LindoErrorBoundary,
  LindoExternalLinkDialog,
  LindoIcon,
  LindoImageLightbox,
  LindoKbd,
  LindoListRow,
  LindoModalShell,
  LindoRadioGroup,
  LindoSegmentedControl,
  LindoSpinner,
  LindoSwitch,
  LindoThemeProvider,
  LindoThemeSwatchPicker,
  LindoToastHost,
  runLindoThemeTransition,
  type LindoBrandThemeKey,
  type LindoColorMode,
  type LindoColorPresetKey,
  type LindoDensityMode,
  type LindoExternalLinkTier,
  type LindoThemeTransitionMode,
  type LindoToastItem,
} from "@lindo/ui-react";
import {
  PlaygroundGalleryContext,
  type PlaygroundViewMode,
  type PlaygroundViewport,
} from "./galleryContext";
import { FoundationsSection, PrimitivesSection } from "./sections/ShowcasePrimitives";

const FormsSection = lazy(() =>
  import("./sections/FormsSection").then((m) => ({ default: m.FormsSection }))
);
const LayoutSection = lazy(() =>
  import("./sections/LayoutSection").then((m) => ({ default: m.LayoutSection }))
);
const OverlaysSection = lazy(() =>
  import("./sections/OverlaysAndPatternsSection").then((m) => ({ default: m.OverlaysSection }))
);
const PatternsSection = lazy(() =>
  import("./sections/OverlaysAndPatternsSection").then((m) => ({ default: m.PatternsSection }))
);
const IconsGallerySection = lazy(() =>
  import("./sections/OverlaysAndPatternsSection").then((m) => ({ default: m.IconsGallerySection }))
);
const Wave2PatternsSection = lazy(() => import("./sections/Wave2PatternsSection"));
const Wave3PatternsSection = lazy(() => import("./sections/Wave3PatternsSection"));

type SectionId =
  | "l0"
  | "l1"
  | "l2"
  | "l3"
  | "l4"
  | "l5"
  | "reading-chat"
  | "workbench"
  | "icons";

interface NavSectionItem {
  readonly id: SectionId;
  readonly label: string;
  readonly count: number;
  readonly group: "components" | "assets";
}

/**
 * Non-overlapping component directory:
 * 4 + 15 + 12 + 14 + 13 + 10 + 16 + 15 = 99 canonical components (exact match with specs/component-registry.json).
 */
const NAV_SECTIONS: readonly NavSectionItem[] = [
  { id: "l0", label: "底座与品牌", count: 4, group: "components" },
  { id: "l1", label: "基础与身份原子", count: 15, group: "components" },
  { id: "l2", label: "表单与选择", count: 12, group: "components" },
  { id: "l3", label: "列表与导航", count: 14, group: "components" },
  { id: "l4", label: "弹层与状态", count: 13, group: "components" },
  { id: "l5", label: "社区阅读与短评", count: 10, group: "components" },
  { id: "reading-chat", label: "阅读增强与聊天", count: 16, group: "components" },
  { id: "workbench", label: "工作台与高频控件", count: 15, group: "components" },
  { id: "icons", label: "矢量图标库", count: LINDO_ICON_NAMES.length, group: "assets" },
];

const COMPONENT_SECTIONS = NAV_SECTIONS.filter((s) => s.group === "components");
const ASSET_SECTIONS = NAV_SECTIONS.filter((s) => s.group === "assets");
const TOTAL_COMPONENT_COUNT = COMPONENT_SECTIONS.reduce((sum, s) => sum + s.count, 0);

function isSectionId(value: string | null): value is SectionId {
  return value !== null && NAV_SECTIONS.some((s) => s.id === value);
}

const LIGHTBOX_SAMPLE_SVG =
  "data:image/svg+xml;utf8," +
  encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="840" height="460" viewBox="0 0 840 460"><rect width="840" height="460" rx="16" fill="#161A23"/><rect x="40" y="40" width="760" height="380" rx="12" fill="#1B202B" stroke="rgba(255,255,255,0.08)"/><text x="420" y="218" text-anchor="middle" fill="#FCD34D" font-family="-apple-system,sans-serif" font-size="28" font-weight="700">Lindo UI · Lightbox Gallery #1</text><text x="420" y="254" text-anchor="middle" fill="#9297A3" font-family="-apple-system,sans-serif" font-size="15">支持左右切图 / 双击缩放 / 拖拽平移与 Esc 关闭</text></svg>`
  );

const LIGHTBOX_SAMPLE_SVG_2 =
  "data:image/svg+xml;utf8," +
  encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="840" height="460" viewBox="0 0 840 460"><rect width="840" height="460" rx="16" fill="#11141B"/><rect x="40" y="40" width="760" height="380" rx="12" fill="#1C212E" stroke="rgba(255,255,255,0.08)"/><text x="420" y="218" text-anchor="middle" fill="#34D399" font-family="-apple-system,sans-serif" font-size="28" font-weight="700">Lindo UI · Lightbox Gallery #2</text><text x="420" y="254" text-anchor="middle" fill="#9297A3" font-family="-apple-system,sans-serif" font-size="15">键盘 ←/→ 切换 · +/- 缩放 · 0 复位</text></svg>`
  );

function LazySectionFallback({ label }: { label: string }) {
  return (
    <div
      className="flex items-center justify-center gap-2.5 py-12"
      style={{
        backgroundColor: "var(--lindo-card-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
      }}
    >
      <LindoSpinner size={16} />
      <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-tertiary)" }}>
        正在按需加载 {label}…
      </span>
    </div>
  );
}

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
  const [viewport, setViewport] = useState<PlaygroundViewport>(
    initialParams.get("viewport") === "mobile" ? "mobile" : "desktop"
  );

  // Gallery navigation & filtering
  const initialSectionParam = initialParams.get("section");
  const [activeSection, setActiveSection] = useState<SectionId>(
    isSectionId(initialSectionParam) ? initialSectionParam : "l0"
  );
  const [viewMode, setViewMode] = useState<PlaygroundViewMode>(
    initialParams.get("view") === "all" ? "all" : "focused"
  );
  const [filterQuery, setFilterQuery] = useState("");
  const [appearanceOpen, setAppearanceOpen] = useState(false);
  const [lazyMountTick, setLazyMountTick] = useState(0);
  const [hasZeroMatches, setHasZeroMatches] = useState(false);

  const appearanceWrapRef = useRef<HTMLDivElement | null>(null);
  const galleryContentRef = useRef<HTMLDivElement | null>(null);

  // Shared cross-section & overlay state
  const [exportScope, setExportScope] = useState<"op" | "op_all" | "loaded">("op");
  const [compactTopics, setCompactTopics] = useState(false);
  const [exportModalOpen, setExportModalOpen] = useState(false);
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [sheetOpen, setSheetOpen] = useState(false);
  const [extLinkOpen, setExtLinkOpen] = useState(false);
  const [extLinkTier, setExtLinkTier] = useState<LindoExternalLinkTier>("external");
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");
  const [recentSearches, setRecentSearches] = useState([
    "lindo-ui", "鸿蒙 NEXT", "Brand v4", "直连 ECH", "MCP", "SwiftUI", "Compose", "Tailwind v4",
  ]);
  const [lightboxOpen, setLightboxOpen] = useState(false);
  const [toasts, setToasts] = useState<LindoToastItem[]>([]);
  const toastTimersRef = useRef<Set<ReturnType<typeof setTimeout>>>(new Set());

  useEffect(() => {
    const timers = toastTimersRef.current;
    return () => {
      for (const timer of timers) clearTimeout(timer);
      timers.clear();
    };
  }, []);

  // Global ⌘K / Ctrl+K shortcut for CommandSearch
  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
        event.preventDefault();
        setAppearanceOpen(false);
        setSearchOpen((open) => !open);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, []);

  // Appearance popover Escape & outside-click dismissal
  useEffect(() => {
    if (!appearanceOpen) return;
    const onPointerDown = (event: PointerEvent) => {
      const target = event.target as Node | null;
      if (target && appearanceWrapRef.current && !appearanceWrapRef.current.contains(target)) {
        setAppearanceOpen(false);
      }
    };
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        event.stopPropagation();
        setAppearanceOpen(false);
      }
    };
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [appearanceOpen]);

  const isFiltering = filterQuery.trim().length > 0;
  const handleLazyMounted = useCallback(() => {
    setLazyMountTick((t) => t + 1);
  }, []);

  // Check whether active filter produced 0 specimen cards and 0 icon tiles
  useEffect(() => {
    if (!isFiltering) {
      setHasZeroMatches(false);
      return;
    }
    const root = galleryContentRef.current;
    if (!root) return;
    const matchCount = root.querySelectorAll("[data-specimen-card], [data-icon-specimen]").length;
    setHasZeroMatches(matchCount === 0);
  }, [filterQuery, isFiltering, lazyMountTick]);

  const withSmoothTheme = useCallback(
    (update: () => void) => {
      runLindoThemeTransition(update, { mode: transitionMode, reduceMotion });
    },
    [transitionMode, reduceMotion]
  );

  const pushToast = useCallback((message: string, tone: LindoToastItem["tone"] = "neutral") => {
    const id = `${Date.now()}_${Math.random()}`;
    setToasts((prev) => [...prev.slice(-2), { id, message, tone }]);
    const timer = setTimeout(() => {
      toastTimersRef.current.delete(timer);
      setToasts((prev) => prev.filter((t) => t.id !== id));
    }, 2400);
    toastTimersRef.current.add(timer);
  }, []);

  const selectSection = useCallback(
    (id: SectionId) => {
      if (filterQuery.trim()) {
        setFilterQuery("");
      }
      setActiveSection(id);
      if (viewMode === "all") {
        requestAnimationFrame(() => {
          document.getElementById(id)?.scrollIntoView({
            behavior: reduceMotion ? "auto" : "smooth",
            block: "start",
          });
        });
      } else {
        window.scrollTo({ top: 0, behavior: "auto" });
      }
    },
    [filterQuery, reduceMotion, viewMode]
  );

  const activeSectionMeta = useMemo(
    () => NAV_SECTIONS.find((s) => s.id === activeSection) ?? NAV_SECTIONS[0],
    [activeSection]
  );
  const activeSectionIndex = useMemo(
    () => NAV_SECTIONS.findIndex((s) => s.id === activeSection),
    [activeSection]
  );
  const prevSection = activeSectionIndex > 0 ? NAV_SECTIONS[activeSectionIndex - 1] : null;
  const nextSection =
    activeSectionIndex >= 0 && activeSectionIndex < NAV_SECTIONS.length - 1
      ? NAV_SECTIONS[activeSectionIndex + 1]
      : null;

  const activeBrandSpec = useMemo(
    () => LINDO_BRAND_THEMES.find((b) => b.key === brandTheme) ?? LINDO_BRAND_THEMES[0],
    [brandTheme]
  );

  const activeThemePack = useMemo(
    () => LINDO_BUILTIN_THEME_PACKS.find((p) => p.id === themePackId) ?? null,
    [themePackId]
  );

  const isNonDefaultAppearance =
    preset !== "lindo_default" ||
    density !== "standard" ||
    brandTheme !== "OFFICIAL_GOLD" ||
    themePackId !== "none" ||
    transitionMode !== "ripple" ||
    reduceMotion;

  const resetAppearance = () => {
    withSmoothTheme(() => {
      setPreset("lindo_default");
      setDensity("standard");
      setBrandTheme("OFFICIAL_GOLD");
      setThemePackId("none");
      setTransitionMode("ripple");
      setReduceMotion(false);
    });
    pushToast("已恢复默认主题外观");
  };

  const galleryContextValue = useMemo(
    () => ({ filterQuery, viewport, viewMode, onSectionMounted: handleLazyMounted }),
    [filterQuery, viewport, viewMode, handleLazyMounted]
  );

  const shouldRenderSection = (id: SectionId) =>
    isFiltering || viewMode === "all" || activeSection === id;

  const appearanceBadgeText = activeThemePack
    ? activeThemePack.label
    : density === "lightweight"
      ? "轻量"
      : null;

  const renderNavItem = (item: NavSectionItem) => {
    const isActive = !isFiltering && viewMode === "focused" && activeSection === item.id;
    const isAnchorHighlight = !isFiltering && viewMode === "all" && activeSection === item.id;
    const highlighted = isActive || isAnchorHighlight;
    return (
      <button
        key={item.id}
        type="button"
        aria-current={highlighted ? "page" : undefined}
        onClick={() => selectSection(item.id)}
        className="relative w-full flex items-center justify-between gap-2 pl-3 pr-2.5 py-2 border-0 text-left cursor-pointer lindo-text-sub lindo-interactive lindo-focus-ring"
        style={{
          backgroundColor: highlighted ? "var(--lindo-selected-row-bg)" : "transparent",
          color: highlighted ? "var(--lindo-ink-primary)" : "var(--lindo-ink-secondary)",
          fontWeight: highlighted ? 600 : 400,
          borderRadius: "var(--lindo-radius-xs)",
        }}
      >
        {highlighted && (
          <span
            aria-hidden="true"
            className="absolute left-0 top-1/2 -translate-y-1/2 w-[3px] h-[18px] rounded-r-full"
            style={{ backgroundColor: "var(--lindo-accent)" }}
          />
        )}
        <span className="truncate">{item.label}</span>
        <span
          className="lindo-text-caption tabular-nums shrink-0"
          style={{ color: highlighted ? "var(--lindo-accent)" : "var(--lindo-ink-tertiary)" }}
        >
          {item.count}
        </span>
      </button>
    );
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
      {/* Left Specimen Directory Sidebar */}
      <aside
        className="w-[244px] shrink-0 sticky top-0 h-screen hidden md:flex flex-col"
        style={{
          backgroundColor: "var(--lindo-canvas)",
          borderRight: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        }}
      >
        <div className="px-4 pt-4 pb-3 flex flex-col gap-2">
          <div className="flex items-center justify-between gap-2">
            <LindoBrandMark size={26} showWordmark />
            <LindoBadge tone="accent">v0.4</LindoBadge>
          </div>
          <p className="m-0 lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {TOTAL_COMPONENT_COUNT} 组件 · {LINDO_ICON_NAMES.length} 图标 · 四端活标杆
          </p>
        </div>

        <LindoDivider soft />

        <nav
          aria-label="组件分区导航"
          className="flex-1 overflow-y-auto lindo-scroll px-2.5 py-3 flex flex-col gap-0.5"
        >
          <div
            className="px-3 pb-1.5"
            style={{
              fontSize: "11px",
              lineHeight: "16px",
              fontWeight: 600,
              letterSpacing: "0.04em",
              color: "var(--lindo-ink-tertiary)",
            }}
          >
            组件目录 · {TOTAL_COMPONENT_COUNT}
          </div>
          {COMPONENT_SECTIONS.map(renderNavItem)}

          <LindoDivider soft className="my-2.5 mx-2" />

          <div
            className="px-3 pb-1.5"
            style={{
              fontSize: "11px",
              lineHeight: "16px",
              fontWeight: 600,
              letterSpacing: "0.04em",
              color: "var(--lindo-ink-tertiary)",
            }}
          >
            视觉资产
          </div>
          {ASSET_SECTIONS.map(renderNavItem)}
        </nav>

        <div
          className="p-3 flex flex-col gap-2.5"
          style={{ borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)" }}
        >
          <LindoSegmentedControl
            size="sm"
            fullWidth
            ariaLabel="浏览模式"
            value={viewMode}
            onChange={setViewMode}
            options={[
              { value: "focused", label: "分区聚焦" },
              { value: "all", label: "全部展开" },
            ]}
          />
          <button
            type="button"
            onClick={() => setSearchOpen(true)}
            className="w-full h-[34px] px-3 flex items-center justify-between gap-2 border-0 cursor-pointer lindo-text-meta lindo-interactive lindo-focus-ring"
            style={{
              backgroundColor: "var(--lindo-subtle-surface)",
              color: "var(--lindo-ink-secondary)",
              borderRadius: "var(--lindo-radius-xs)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
            }}
          >
            <span className="flex items-center gap-2 min-w-0">
              <LindoIcon name="Search" size={14} />
              <span className="truncate">命令搜索</span>
            </span>
            <span className="flex items-center gap-0.5 shrink-0">
              <LindoKbd>⌘</LindoKbd>
              <LindoKbd>K</LindoKbd>
            </span>
          </button>
        </div>
      </aside>

      {/* Main Column */}
      <div
        className="flex-1 min-w-0 flex flex-col"
        style={{ backgroundColor: "var(--lindo-feed-surface)" }}
      >
        {/* Sleek Single-Row 52px Top Bar */}
        <header
          className="sticky top-0 z-20 h-[52px] px-4 sm:px-6 flex items-center justify-between gap-3"
          style={{
            backgroundColor: "var(--lindo-canvas)",
            borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          {/* Left: Current Context + Inline Filter */}
          <div className="flex items-center gap-3 min-w-0 flex-1">
            <div className="flex md:hidden items-center shrink-0">
              <LindoBrandMark size={22} />
            </div>

            <div className="hidden lg:flex items-center gap-2 shrink-0">
              <span className="lindo-text-sub font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
                {isFiltering
                  ? "全局筛选"
                  : viewMode === "all"
                    ? `全部 ${TOTAL_COMPONENT_COUNT} 组件`
                    : activeSectionMeta.label}
              </span>
              {!isFiltering && viewMode === "focused" && (
                <span
                  className="lindo-text-caption tabular-nums px-1.5 py-0.5"
                  style={{
                    backgroundColor: "var(--lindo-subtle-surface)",
                    color: "var(--lindo-ink-tertiary)",
                    borderRadius: "var(--lindo-radius-pill)",
                  }}
                >
                  {activeSectionMeta.count}
                </span>
              )}
            </div>

            <div
              className="hidden lg:block h-4 shrink-0"
              style={{ borderLeft: "var(--lindo-hairline-width) solid var(--lindo-hairline)" }}
            />

            {/* Compact inline specimen filter */}
            <div
              className="relative flex items-center w-full max-w-[260px] h-[32px] px-2.5 gap-2"
              style={{
                backgroundColor: "var(--lindo-subtle-surface)",
                border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                borderRadius: "var(--lindo-radius-xs)",
              }}
            >
              <span className="shrink-0 flex items-center" style={{ color: "var(--lindo-ink-tertiary)" }}>
                <LindoIcon name="Search" size={14} />
              </span>
              <input
                type="search"
                aria-label="筛选组件、LD-ID 或图标"
                placeholder="筛选组件名、LD-ID 或图标…"
                value={filterQuery}
                onChange={(e) => setFilterQuery(e.target.value)}
                className="w-full min-w-0 bg-transparent border-0 outline-none lindo-text-meta"
                style={{ color: "var(--lindo-ink-primary)" }}
              />
              {filterQuery && (
                <button
                  type="button"
                  aria-label="清空筛选"
                  onClick={() => setFilterQuery("")}
                  className="shrink-0 flex items-center justify-center w-5 h-5 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring"
                  style={{
                    color: "var(--lindo-ink-tertiary)",
                    borderRadius: "var(--lindo-radius-xs)",
                  }}
                >
                  <LindoIcon name="X" size={12} />
                </button>
              )}
            </div>
          </div>

          {/* Right: Mode + Viewport + Consolidated Appearance Popover */}
          <div className="flex items-center gap-2 shrink-0">
            <LindoSegmentedControl
              size="sm"
              ariaLabel="深浅模式"
              value={mode}
              onChange={(v) => withSmoothTheme(() => setMode(v))}
              options={[
                { value: "dark", label: "深色", icon: "Moon" },
                { value: "light", label: "浅色", icon: "Sun" },
              ]}
            />

            <div className="hidden sm:block">
              <LindoSegmentedControl
                size="sm"
                ariaLabel="预览视口"
                value={viewport}
                onChange={setViewport}
                options={[
                  { value: "desktop", label: "桌面" },
                  { value: "mobile", label: "390" },
                ]}
              />
            </div>

            <div ref={appearanceWrapRef} className="relative">
              <button
                type="button"
                aria-expanded={appearanceOpen}
                aria-haspopup="dialog"
                onClick={() => setAppearanceOpen((open) => !open)}
                className="h-[32px] px-2.5 flex items-center gap-2 border-0 cursor-pointer lindo-text-meta lindo-interactive lindo-focus-ring whitespace-nowrap"
                style={{
                  backgroundColor: appearanceOpen
                    ? "var(--lindo-selected-row-bg)"
                    : "var(--lindo-subtle-surface)",
                  color: "var(--lindo-ink-primary)",
                  border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                  borderRadius: "var(--lindo-radius-xs)",
                }}
              >
                <span
                  aria-hidden="true"
                  className="w-2.5 h-2.5 rounded-full shrink-0"
                  style={{
                    backgroundColor: activeBrandSpec.swatch,
                    border: "1px solid var(--lindo-hairline)",
                  }}
                />
                <span className="font-medium">主题外观</span>
                {appearanceBadgeText && (
                  <span
                    className="hidden sm:inline px-1.5 py-0.25 lindo-text-caption"
                    style={{
                      backgroundColor: "var(--lindo-active-chip-bg)",
                      color: "var(--lindo-active-chip-fg)",
                      borderRadius: "var(--lindo-radius-xs)",
                    }}
                  >
                    {appearanceBadgeText}
                  </span>
                )}
                <span
                  className="flex items-center shrink-0 transition-transform duration-150"
                  style={{
                    color: "var(--lindo-ink-tertiary)",
                    transform: appearanceOpen ? "rotate(180deg)" : undefined,
                  }}
                >
                  <LindoIcon name="ChevronDown" size={14} />
                </span>
              </button>

              {appearanceOpen && (
                <div
                  role="dialog"
                  aria-label="主题外观设置"
                  className="absolute right-0 top-[calc(100%+8px)] w-[356px] max-w-[calc(100vw-24px)] p-4 flex flex-col gap-3.5"
                  style={{
                    zIndex: "var(--lindo-z-popover)",
                    backgroundColor: "var(--lindo-elevated-surface)",
                    border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                    borderRadius: "var(--lindo-radius-md)",
                    boxShadow: "var(--lindo-shadow-popover)",
                  }}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="lindo-text-sub font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
                      主题外观调试
                    </span>
                    {isNonDefaultAppearance && (
                      <button
                        type="button"
                        onClick={resetAppearance}
                        className="px-2 py-0.5 border-0 bg-transparent cursor-pointer lindo-text-caption lindo-interactive lindo-focus-ring"
                        style={{
                          color: "var(--lindo-accent)",
                          borderRadius: "var(--lindo-radius-xs)",
                        }}
                      >
                        重置默认
                      </button>
                    )}
                  </div>

                  {/* Brand Accent */}
                  <div className="flex flex-col gap-2">
                    <div className="flex items-center justify-between">
                      <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                        品牌主题色 (7 色)
                      </span>
                      <span className="lindo-text-caption font-medium" style={{ color: "var(--lindo-ink-secondary)" }}>
                        {activeBrandSpec.label}
                      </span>
                    </div>
                    <LindoThemeSwatchPicker
                      value={brandTheme}
                      onChange={(v) => withSmoothTheme(() => setBrandTheme(v))}
                    />
                  </div>

                  {/* Surface Preset */}
                  <div className="flex flex-col gap-1.5">
                    <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                      表面预设
                    </span>
                    <LindoSegmentedControl
                      size="sm"
                      fullWidth
                      ariaLabel="表面预设"
                      value={preset}
                      onChange={(v) =>
                        withSmoothTheme(() => {
                          setThemePackId("none");
                          setPreset(v);
                        })
                      }
                      options={[
                        { value: "lindo_default", label: "Lindo 默认" },
                        { value: "linuxdo_web", label: "官方网页版" },
                        { value: "soft_charcoal", label: "柔和深灰" },
                      ]}
                    />
                  </div>

                  {/* Density */}
                  <div className="flex flex-col gap-1.5">
                    <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                      界面密度与圆角
                    </span>
                    <LindoSegmentedControl
                      size="sm"
                      fullWidth
                      ariaLabel="风格密度"
                      value={density}
                      onChange={(v) => withSmoothTheme(() => setDensity(v))}
                      options={[
                        { value: "standard", label: "标准圆角" },
                        { value: "lightweight", label: "极简轻量 (0px)" },
                      ]}
                    />
                  </div>

                  {/* Built-in Theme Packs */}
                  <div className="flex flex-col gap-1.5">
                    <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                      可拓展主题包
                    </span>
                    <div className="grid grid-cols-2 gap-1.5">
                      {[
                        { id: "none", label: "默认内核", tag: null as string | null },
                        ...LINDO_BUILTIN_THEME_PACKS.map((p) => ({
                          id: p.id,
                          label: p.label,
                          tag: p.kind === "seasonal" ? "节日" : null,
                        })),
                      ].map((pack) => {
                        const selected = themePackId === pack.id;
                        return (
                          <button
                            key={pack.id}
                            type="button"
                            aria-pressed={selected}
                            onClick={() => withSmoothTheme(() => setThemePackId(pack.id))}
                            className="px-2.5 py-1.5 flex items-center justify-between gap-1.5 cursor-pointer lindo-text-meta lindo-interactive lindo-focus-ring min-w-0"
                            style={{
                              backgroundColor: selected
                                ? "var(--lindo-active-chip-bg)"
                                : "var(--lindo-subtle-surface)",
                              color: selected
                                ? "var(--lindo-active-chip-fg)"
                                : "var(--lindo-ink-secondary)",
                              border: selected
                                ? "var(--lindo-hairline-width) solid var(--lindo-accent)"
                                : "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                              borderRadius: "var(--lindo-radius-xs)",
                              fontWeight: selected ? 600 : 400,
                            }}
                          >
                            <span className="truncate">{pack.label}</span>
                            {pack.tag && (
                              <span className="lindo-text-caption shrink-0 opacity-80">{pack.tag}</span>
                            )}
                          </button>
                        );
                      })}
                    </div>
                  </div>

                  {/* Transition Mode */}
                  <div className="flex flex-col gap-1.5">
                    <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                      主题切换过渡
                    </span>
                    <LindoSegmentedControl
                      size="sm"
                      fullWidth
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

                  <LindoDivider soft />

                  {/* Reduce Motion */}
                  <div className="flex items-center justify-between gap-3">
                    <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-secondary)" }}>
                      减少动效 (prefers-reduced-motion)
                    </span>
                    <LindoSwitch size="sm" checked={reduceMotion} onChange={setReduceMotion} label="减少动效" />
                  </div>
                </div>
              )}
            </div>
          </div>
        </header>

        {/* Compact Mobile Section Strip (< md) */}
        <div
          className="md:hidden overflow-x-auto lindo-no-scrollbar px-4 py-2 flex items-center gap-1.5"
          style={{
            backgroundColor: "var(--lindo-canvas)",
            borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
          }}
        >
          {NAV_SECTIONS.map((item) => {
            const active = !isFiltering && activeSection === item.id;
            return (
              <button
                key={item.id}
                type="button"
                aria-current={active ? "page" : undefined}
                onClick={() => selectSection(item.id)}
                className="px-2.5 py-1 shrink-0 border-0 cursor-pointer lindo-text-caption whitespace-nowrap lindo-interactive lindo-focus-ring"
                style={{
                  backgroundColor: active ? "var(--lindo-active-chip-bg)" : "var(--lindo-subtle-surface)",
                  color: active ? "var(--lindo-active-chip-fg)" : "var(--lindo-ink-secondary)",
                  fontWeight: active ? 600 : 400,
                  borderRadius: "var(--lindo-radius-pill)",
                }}
              >
                {item.label}
              </button>
            );
          })}
        </div>

        {/* Main Specimen Gallery Stage */}
        <PlaygroundGalleryContext.Provider value={galleryContextValue}>
          <main
            className={
              viewport === "mobile"
                ? "w-full px-4 py-6 flex justify-center"
                : "w-full max-w-[1120px] mx-auto px-5 sm:px-7 lg:px-8 pt-6 pb-16"
            }
          >
            <div
              ref={galleryContentRef}
              className={viewport === "mobile" ? "w-[422px] max-w-full overflow-hidden flex flex-col" : "w-full"}
              style={
                viewport === "mobile"
                  ? {
                      backgroundColor: "var(--lindo-feed-surface)",
                      border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                      borderRadius: "var(--lindo-radius-md)",
                      boxShadow: "var(--lindo-shadow-popover)",
                    }
                  : undefined
              }
            >
              {viewport === "mobile" && (
                <div
                  className="px-4 py-2 flex items-center justify-between gap-2"
                  style={{
                    backgroundColor: "var(--lindo-canvas)",
                    borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
                  }}
                >
                  <span className="lindo-text-caption font-medium" style={{ color: "var(--lindo-ink-tertiary)" }}>
                    移动视口预览 · 390px
                  </span>
                  <button
                    type="button"
                    onClick={() => setViewport("desktop")}
                    className="px-2 py-0.5 border-0 bg-transparent cursor-pointer lindo-text-caption lindo-interactive lindo-focus-ring"
                    style={{
                      color: "var(--lindo-accent)",
                      borderRadius: "var(--lindo-radius-xs)",
                    }}
                  >
                    返回桌面宽
                  </button>
                </div>
              )}

              <div className={viewport === "mobile" ? "p-4 pb-10" : ""}>
                <LindoErrorBoundary>
                  {isFiltering && (
                    <div className="mb-5 flex flex-wrap items-center justify-between gap-2">
                      <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-secondary)" }}>
                        正在跨全部分区筛选「<strong style={{ color: "var(--lindo-ink-primary)" }}>{filterQuery.trim()}</strong>」
                      </span>
                      <LindoButton size="sm" variant="ghost" onClick={() => setFilterQuery("")}>
                        清空筛选
                      </LindoButton>
                    </div>
                  )}

                  {shouldRenderSection("l0") && <FoundationsSection fontScale={fontScale} />}
                  {shouldRenderSection("l1") && (
                    <PrimitivesSection pushToast={pushToast} onOpenConfirm={() => setConfirmOpen(true)} />
                  )}
                  {shouldRenderSection("l2") && (
                    <Suspense fallback={<LazySectionFallback label="表单与选择" />}>
                      <FormsSection
                        fontScale={fontScale}
                        onCommitFontScale={setFontScale}
                        searchQuery={searchQuery}
                        onSearchQueryChange={setSearchQuery}
                        exportScope={exportScope}
                        onExportScopeChange={setExportScope}
                        pushToast={pushToast}
                      />
                    </Suspense>
                  )}
                  {shouldRenderSection("l3") && (
                    <Suspense fallback={<LazySectionFallback label="列表与导航" />}>
                      <LayoutSection
                        brandTheme={brandTheme}
                        onBrandThemeChange={(v) => withSmoothTheme(() => setBrandTheme(v))}
                        pushToast={pushToast}
                      />
                    </Suspense>
                  )}
                  {shouldRenderSection("l4") && (
                    <Suspense fallback={<LazySectionFallback label="弹层与状态" />}>
                      <OverlaysSection
                        onOpenExportModal={() => setExportModalOpen(true)}
                        onOpenConfirm={() => setConfirmOpen(true)}
                        onOpenSheet={() => setSheetOpen(true)}
                        onOpenExternalLink={(tier) => {
                          setExtLinkTier(tier);
                          setExtLinkOpen(true);
                        }}
                        onToggleCompactTopics={() => setCompactTopics((v) => !v)}
                        pushToast={pushToast}
                      />
                    </Suspense>
                  )}
                  {shouldRenderSection("l5") && (
                    <Suspense fallback={<LazySectionFallback label="社区阅读与短评" />}>
                      <PatternsSection
                        compactTopics={compactTopics}
                        onCompactTopicsChange={setCompactTopics}
                        onOpenLightbox={() => setLightboxOpen(true)}
                        pushToast={pushToast}
                      />
                    </Suspense>
                  )}
                  {shouldRenderSection("reading-chat") && (
                    <Suspense fallback={<LazySectionFallback label="阅读增强与聊天" />}>
                      <Wave2PatternsSection pushToast={pushToast} />
                    </Suspense>
                  )}
                  {shouldRenderSection("workbench") && (
                    <Suspense fallback={<LazySectionFallback label="工作台与高频控件" />}>
                      <Wave3PatternsSection pushToast={pushToast} />
                    </Suspense>
                  )}
                  {shouldRenderSection("icons") && (
                    <Suspense fallback={<LazySectionFallback label="矢量图标库" />}>
                      <IconsGallerySection pushToast={pushToast} />
                    </Suspense>
                  )}

                  {isFiltering && hasZeroMatches && (
                    <div
                      className="my-6"
                      style={{
                        backgroundColor: "var(--lindo-card-surface)",
                        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                        borderRadius: "var(--lindo-radius-sm)",
                      }}
                    >
                      <LindoEmptyState
                        icon="Search"
                        title="未找到匹配的组件或图标"
                        description={`没有与「${filterQuery.trim()}」匹配的结果，试试输入组件中文名、英文名或 LD-ID（如 SideRail、LD-POLL、按钮）。`}
                        action={
                          <LindoButton size="sm" variant="tonal" onClick={() => setFilterQuery("")}>
                            清空筛选
                          </LindoButton>
                        }
                      />
                    </div>
                  )}

                  {/* Focused Mode Prev/Next Section Footer */}
                  {!isFiltering && viewMode === "focused" && (
                    <nav
                      aria-label="分区翻页导航"
                      className="mt-8 pt-5 flex items-center justify-between gap-3"
                      style={{ borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)" }}
                    >
                      {prevSection ? (
                        <button
                          type="button"
                          onClick={() => selectSection(prevSection.id)}
                          className="px-3.5 py-2.5 flex items-center gap-2 border-0 cursor-pointer text-left lindo-interactive lindo-focus-ring"
                          style={{
                            backgroundColor: "var(--lindo-card-surface)",
                            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                            borderRadius: "var(--lindo-radius-sm)",
                          }}
                        >
                          <span style={{ color: "var(--lindo-ink-tertiary)" }}>
                            <LindoIcon name="ChevronLeft" size={16} />
                          </span>
                          <span className="flex flex-col">
                            <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                              上一分区
                            </span>
                            <span className="lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
                              {prevSection.label}
                            </span>
                          </span>
                        </button>
                      ) : (
                        <span />
                      )}

                      {nextSection ? (
                        <button
                          type="button"
                          onClick={() => selectSection(nextSection.id)}
                          className="px-3.5 py-2.5 flex items-center gap-2 border-0 cursor-pointer text-right lindo-interactive lindo-focus-ring"
                          style={{
                            backgroundColor: "var(--lindo-card-surface)",
                            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                            borderRadius: "var(--lindo-radius-sm)",
                          }}
                        >
                          <span className="flex flex-col">
                            <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
                              下一分区
                            </span>
                            <span className="lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
                              {nextSection.label}
                            </span>
                          </span>
                          <span style={{ color: "var(--lindo-ink-tertiary)" }}>
                            <LindoIcon name="ChevronRight" size={16} />
                          </span>
                        </button>
                      ) : (
                        <span />
                      )}
                    </nav>
                  )}
                </LindoErrorBoundary>
              </div>
            </div>
          </main>
        </PlaygroundGalleryContext.Provider>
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
              onClick={() => {
                setExportModalOpen(false);
                pushToast("已导出 Markdown 文件", "success");
              }}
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
        url={
          extLinkTier === "risky"
            ? "http://198.51.100.42/login?redirect=linux.do"
            : extLinkTier === "safe"
              ? "https://docs.github.com/en"
              : "https://github.com/lucaslus/LinDo"
        }
        tier={extLinkTier}
        riskReason={extLinkTier === "risky" ? "该链接为明文 HTTP IP 地址，请谨慎确认后再继续访问。" : undefined}
        onCancel={() => setExtLinkOpen(false)}
        onConfirm={(remember) => {
          setExtLinkOpen(false);
          pushToast(remember ? "已信任该域名并打开链接" : "正在外部浏览器打开", "success");
        }}
      />

      <LindoConfirmDialog
        open={confirmOpen}
        onClose={() => setConfirmOpen(false)}
        onConfirm={() => {
          setConfirmOpen(false);
          pushToast("已删除该草稿", "danger");
        }}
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
        onOpenDirectUrl={(url) => {
          setSearchOpen(false);
          pushToast(`直达帖子：${url}`, "success");
        }}
      />

      <LindoImageLightbox
        open={lightboxOpen}
        images={[
          { src: LIGHTBOX_SAMPLE_SVG, alt: "Lindo UI 原图灯箱示例 1", caption: "第 1 张 · 多图画廊支持左右切换与双击缩放" },
          { src: LIGHTBOX_SAMPLE_SVG_2, alt: "Lindo UI 原图灯箱示例 2", caption: "第 2 张 · 键盘 ←/→ 切图 · +/- 缩放 · 0 复位" },
        ]}
        onClose={() => setLightboxOpen(false)}
      />

      <LindoToastHost
        toasts={toasts}
        onDismiss={(id) => setToasts((prev) => prev.filter((t) => t.id !== id))}
      />
    </LindoThemeProvider>
  );
}
