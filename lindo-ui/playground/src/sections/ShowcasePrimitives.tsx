import React, { useEffect, useRef, useState } from "react";
import {
  LindoAvatar,
  LindoBadge,
  LindoBrandMark,
  LindoButton,
  LindoCategoryBadge,
  LindoChip,
  LindoCopyAction,
  LindoDivider,
  LindoGrantedBadge,
  LindoIconButton,
  LindoKbd,
  LindoProgressBar,
  LindoRefreshButton,
  LindoSkeleton,
  LindoSpinner,
  LindoTagChip,
  LindoUserTitleTag,
  type LindoToastItem,
} from "@lindo/ui-react";
import { matchesGalleryFilter, usePlaygroundGallery } from "../galleryContext";

export type PushToastFn = (message: string, tone?: LindoToastItem["tone"]) => void;

export interface DemoRowProps {
  label: string;
  specId: string;
  note?: string;
  keywords?: string;
  span?: "half" | "full";
  stageSurface?: "card" | "recessed";
  children: React.ReactNode;
}

export function SectionBlock({
  id,
  title,
  subtitle,
  count,
  countUnit = "个组件",
  alwaysShowWhenFiltering = false,
  children,
}: {
  id: string;
  title: string;
  subtitle: string;
  count?: number;
  countUnit?: string;
  alwaysShowWhenFiltering?: boolean;
  children: React.ReactNode;
}) {
  const { filterQuery, viewport, viewMode, onSectionMounted } = usePlaygroundGallery();
  const isFiltering = filterQuery.trim().length > 0;

  useEffect(() => {
    onSectionMounted?.();
  }, [onSectionMounted]);

  if (isFiltering && !alwaysShowWhenFiltering) {
    let hasVisibleDemo = false;
    React.Children.forEach(children, (child) => {
      if (React.isValidElement<DemoRowProps>(child) && child.type === DemoRow) {
        if (
          matchesGalleryFilter(filterQuery, [
            child.props.label,
            child.props.specId,
            child.props.note,
            child.props.keywords,
          ])
        ) {
          hasVisibleDemo = true;
        }
      }
    });
    if (!hasVisibleDemo) return null;
  }

  return (
    <section
      id={id}
      className={viewMode === "all" || isFiltering ? "scroll-mt-20 py-5 first:pt-1" : "scroll-mt-20 py-1"}
    >
      <div className="mb-4 flex flex-col gap-1">
        <div className="flex flex-wrap items-center gap-2.5">
          <h2 className="m-0 lindo-text-display" style={{ color: "var(--lindo-ink-primary)" }}>
            {title}
          </h2>
          {typeof count === "number" && (
            <span
              className="lindo-text-caption tabular-nums px-2 py-0.5"
              style={{
                backgroundColor: "var(--lindo-subtle-surface)",
                color: "var(--lindo-ink-tertiary)",
                borderRadius: "var(--lindo-radius-pill)",
              }}
            >
              {count} {countUnit}
            </span>
          )}
        </div>
        <p className="m-0 lindo-text-sub" style={{ color: "var(--lindo-ink-secondary)" }}>
          {subtitle}
        </p>
      </div>
      <div
        className={
          viewport === "mobile"
            ? "grid grid-cols-1 gap-3.5"
            : "grid grid-cols-1 xl:grid-cols-2 gap-4 items-stretch"
        }
      >
        {children}
      </div>
      {(viewMode === "all" || isFiltering) && <LindoDivider soft className="mt-8" />}
    </section>
  );
}

export function DemoRow({
  label,
  specId,
  note,
  keywords,
  span = "full",
  stageSurface = "card",
  children,
}: DemoRowProps) {
  const { filterQuery, viewport } = usePlaygroundGallery();

  if (!matchesGalleryFilter(filterQuery, [label, specId, note, keywords])) {
    return null;
  }

  const isFullWidth = span === "full" || viewport === "mobile";

  return (
    <article
      data-specimen-card="1"
      className={`flex flex-col overflow-hidden min-w-0${isFullWidth ? " xl:col-span-full" : ""}`}
      style={{
        backgroundColor: "var(--lindo-card-surface)",
        border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
        borderRadius: "var(--lindo-radius-sm)",
      }}
    >
      <header
        className="px-4 py-2.5 flex flex-wrap items-center justify-between gap-x-3 gap-y-1"
        style={{
          backgroundColor: "color-mix(in srgb, var(--lindo-subtle-surface) 42%, var(--lindo-card-surface))",
          borderBottom: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
        }}
      >
        <div className="flex flex-wrap items-center gap-2 min-w-0">
          <h3 className="m-0 lindo-text-sub font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
            {label}
          </h3>
          <span
            className="px-1.5 py-0.5 max-w-full truncate"
            title={specId}
            style={{
              fontSize: "11px",
              lineHeight: "15px",
              fontFamily: "var(--lindo-font-mono)",
              backgroundColor: "var(--lindo-subtle-surface)",
              color: "var(--lindo-ink-tertiary)",
              borderRadius: "var(--lindo-radius-xs)",
            }}
          >
            {specId}
          </span>
        </div>
        {note && (
          <span
            className="lindo-text-caption truncate max-w-full"
            style={{ color: "var(--lindo-ink-tertiary)" }}
            title={note}
          >
            {note}
          </span>
        )}
      </header>
      <div
        className={viewport === "mobile" ? "p-4 flex-1 min-w-0" : "p-5 flex-1 min-w-0"}
        style={{
          backgroundColor: stageSurface === "recessed" ? "var(--lindo-feed-surface)" : "var(--lindo-card-surface)",
        }}
      >
        {children}
      </div>
    </article>
  );
}

export function FoundationsSection({ fontScale }: { fontScale: number }) {
  return (
    <SectionBlock
      id="l0"
      title="底座与品牌"
      count={4}
      subtitle="Brand v4 深浅自动切换、7 档语义字阶（随 5 档缩放非线性联动）与 0.5px 物理细线。"
    >
      <DemoRow
        label="Brand v4 品牌标识"
        specId="LD-BRAND"
        keywords="LindoBrandMark logo amber ceramic wordmark"
        note="首页仅顶栏单点出现，底栏 Tab 一律用线性 Home"
        span="half"
      >
        <div className="flex flex-wrap items-center gap-6 py-2">
          <LindoBrandMark size={36} variant="auto" showWordmark />
          <LindoBrandMark size={36} variant="amber" />
          <LindoBrandMark size={36} variant="ceramic" />
        </div>
      </DemoRow>

      <DemoRow
        label="七档字阶与三层缩放"
        specId="LD-THEME / LD-DIVIDER"
        keywords="LindoThemeProvider LindoErrorBoundary LindoDivider typography scale"
        note={`当前档位 ${fontScale}x`}
        span="half"
      >
        <div className="flex flex-col gap-1.5">
          <div className="lindo-text-display">Display 22 · 独立大页与品牌主标题</div>
          <div className="lindo-text-title">Title 17 · 弹层与分区标题</div>
          <div className="lindo-text-heading">Heading 16 · 首页宽松话题标题</div>
          <div className="lindo-text-body">Body 15 · 帖子正文与设置行主标题，中性阅读字色保持长时间浏览不疲劳。</div>
          <div className="lindo-text-sub" style={{ color: "var(--lindo-ink-secondary)" }}>
            Sub 14 · 按钮、输入框、列表副文与弹窗辅助说明
          </div>
          <div className="lindo-text-meta" style={{ color: "var(--lindo-ink-tertiary)" }}>
            Meta 12.5 · @jedilus · 3 分钟前 · #12 楼 · 1.9k 浏览
          </div>
          <div className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            Caption 12 · 标签、徽章与校验提示（全端可读底线 ≥ 11.5）
          </div>
        </div>
      </DemoRow>
    </SectionBlock>
  );
}

export function PrimitivesSection({
  pushToast,
  onOpenConfirm,
}: {
  pushToast: PushToastFn;
  onOpenConfirm: () => void;
}) {
  const [loadingBtn, setLoadingBtn] = useState(false);
  const [chips, setChips] = useState(["开发调优", "开源推广", "HarmonyOS"]);
  const [selectedChip, setSelectedChip] = useState("开发调优");
  const [refreshingDemo, setRefreshingDemo] = useState(false);
  const loadingTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const refreshTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (loadingTimerRef.current !== null) clearTimeout(loadingTimerRef.current);
      if (refreshTimerRef.current !== null) clearTimeout(refreshTimerRef.current);
    };
  }, []);

  return (
    <SectionBlock
      id="l1"
      title="基础与身份原子"
      count={15}
      subtitle="统一 xs(6px) 圆角与单行保护，零胶囊底栏按钮，纯线性加载指示器与社区身份原语。"
    >
      <DemoRow
        label="按钮家族 & 图标按钮"
        specId="LD-BTN / LD-ICON-BTN"
        keywords="LindoButton LindoIconButton primary tonal ghost danger"
        span="full"
      >
        <div className="flex flex-wrap items-center gap-2">
          <LindoButton
            variant="primary"
            leadingIcon="Download"
            loading={loadingBtn}
            onClick={() => {
              setLoadingBtn(true);
              if (loadingTimerRef.current !== null) clearTimeout(loadingTimerRef.current);
              loadingTimerRef.current = setTimeout(() => {
                loadingTimerRef.current = null;
                setLoadingBtn(false);
                pushToast("已导出 Markdown", "success");
              }, 900);
            }}
          >
            主操作 Primary
          </LindoButton>
          <LindoButton variant="tonal" leadingIcon="Copy" onClick={() => pushToast("已复制链接")}>
            次操作 Tonal
          </LindoButton>
          <LindoButton variant="ghost" leadingIcon="Refresh">
            轻量 Ghost
          </LindoButton>
          <LindoButton variant="danger" leadingIcon="Trash" onClick={onOpenConfirm}>
            危险 Danger
          </LindoButton>
          <LindoButton variant="tonal" size="sm" disabled>
            禁用态
          </LindoButton>
          <LindoDivider orientation="vertical" className="mx-1 h-5" />
          <LindoIconButton icon="Pin" label="固定帖子" />
          <LindoIconButton icon="BookmarkFilled" label="已收藏" active />
          <LindoIconButton icon="Trash" label="删除" tone="danger" />
        </div>
      </DemoRow>

      <DemoRow
        label="徽章、信任等级与芯片"
        specId="LD-BADGE / LD-CHIP"
        keywords="LindoBadge LindoChip trustLevel count dot"
        note="信任等级统一 Lv.N；同行芯片同一圆角"
        span="half"
      >
        <div className="flex flex-col gap-3">
          <div className="flex flex-wrap items-center gap-2">
            <LindoBadge kind="dot" />
            <LindoBadge kind="count" count={8} />
            <LindoBadge kind="count" count={126} />
            <LindoBadge kind="trustLevel" level={3} />
            <LindoBadge tone="accent">官方</LindoBadge>
            <LindoBadge tone="success">已解答</LindoBadge>
            <LindoBadge tone="warning">待处理</LindoBadge>
            <LindoBadge tone="danger">已驳回</LindoBadge>
          </div>
          <LindoDivider soft />
          <div className="flex flex-wrap items-center gap-2">
            {chips.map((c) => (
              <LindoChip
                key={c}
                selected={selectedChip === c}
                showCheckWhenSelected
                onClick={() => setSelectedChip(c)}
                onRemove={chips.length > 1 ? () => setChips((prev) => prev.filter((x) => x !== c)) : undefined}
              >
                {c}
              </LindoChip>
            ))}
            <LindoChip dotColor="#059669" onClick={() => pushToast("按圆点分类筛选")}>
              带语义圆点
            </LindoChip>
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="确定性 / 不确定性线性进度条"
        specId="LD-PROGRESS"
        keywords="LindoProgressBar progress indeterminate download"
        note="用于更新下载、附件上传、投票条与同步进度"
        span="half"
      >
        <div className="flex flex-col gap-3">
          <LindoProgressBar progress={0.72} label="正在下载 Lindo v1.2.0 更新…" showPercent />
          <LindoProgressBar progress={1} tone="success" label="校验完成" showPercent />
          <LindoProgressBar progress={0.35} tone="warning" label="正在上传附件" showPercent />
          <LindoProgressBar progress={null} label="正在建立安全连接（不确定进度）" />
        </div>
      </DemoRow>

      <DemoRow
        label="智能头像、站点光环、组角标与行为按钮"
        specId="LD-AVATAR / LD-REFRESH-BTN / LD-COPY-ACTION / LD-SPINNER / LD-SKELETON / LD-KBD"
        keywords="LindoAvatar LindoRefreshButton LindoCopyAction LindoSpinner LindoSkeleton LindoKbd"
        note="自动识别 @neo 冰蓝方标与 g-merchant 鎏金光环；轻量模式退化直角"
        span="full"
      >
        <div className="flex flex-wrap items-center gap-4">
          <LindoAvatar name="Jedilus" size="xs" />
          <LindoAvatar name="Neo" username="neo" size="md" />
          <LindoAvatar
            name="Merchant"
            primaryGroupName="g-merchant"
            size="md"
            flair={{ icon: "Sparkles", bgColor: "#1F2937", fgColor: "#FCD34D", label: "认证组" }}
          />
          <LindoAvatar name="Lucas" size="md" ring="accent" online />
          <LindoAvatar name="Lindo" size="lg" shape="rounded" statusEmoji="🚀" />
          <LindoDivider orientation="vertical" className="h-6" />
          <LindoRefreshButton
            refreshing={refreshingDemo}
            onRefresh={() => {
              setRefreshingDemo(true);
              if (refreshTimerRef.current !== null) clearTimeout(refreshTimerRef.current);
              refreshTimerRef.current = setTimeout(() => {
                refreshTimerRef.current = null;
                setRefreshingDemo(false);
              }, 850);
            }}
          />
          <LindoCopyAction
            text="https://linux.do/t/topic/3374964"
            secondaryText="[Lindo 内测预约帖](https://linux.do/t/topic/3374964)"
            secondaryLabel="复制为 Markdown"
            label="复制链接"
            variant="button"
            onCopied={() => pushToast("已复制帖子链接", "success")}
          />
          <LindoDivider orientation="vertical" className="h-6" />
          <LindoSpinner size={16} />
          <div className="flex flex-col gap-1.5 w-28">
            <LindoSkeleton height={10} width="85%" />
            <LindoSkeleton height={10} width="55%" />
          </div>
          <div className="flex items-center gap-1">
            <LindoKbd>⌘</LindoKbd>
            <LindoKbd>K</LindoKbd>
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="官方版块分类徽标 & 带图标话题标签"
        specId="LD-CATEGORY-BADGE / LD-TAG-CHIP"
        keywords="LindoCategoryBadge LindoTagChip category tag"
        note="22 官方版块 + 18 组标签图标配色真源"
        span="half"
      >
        <div className="flex flex-col gap-3">
          <div className="flex flex-wrap items-center gap-3.5">
            <LindoCategoryBadge name="开发调优" />
            <LindoCategoryBadge name="搞七捻三" />
            <LindoCategoryBadge name="福利羊毛" />
            <LindoCategoryBadge name="资源荟萃" />
            <LindoCategoryBadge name="前沿快讯" />
            <LindoCategoryBadge name="深海幽域, Lv3" />
          </div>
          <LindoDivider soft />
          <div className="flex flex-wrap items-center gap-1.5">
            <LindoTagChip tag="人工智能" onClick={() => pushToast("筛选标签：人工智能")} />
            <LindoTagChip tag="Claude" selected onClick={() => pushToast("已选中 Claude")} />
            <LindoTagChip tag="软件开发" />
            <LindoTagChip tag="快问快答" />
            <LindoTagChip tag="纯水" />
            <LindoTagChip tag="精华神帖" />
            <LindoTagChip tag="Docker" />
            <LindoTagChip tag="自定义标签" onRemove={() => pushToast("移除自定义标签")} />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="用户头衔（全息/商家/中性）与社区勋章"
        specId="LD-USER-TITLE / LD-GRANTED-BADGE"
        keywords="LindoUserTitleTag LindoGrantedBadge title badge gold silver bronze"
        note="轻量模式自动收敛全息渐变"
        span="half"
      >
        <div className="flex flex-col gap-3">
          <div className="flex flex-wrap items-center gap-2.5">
            <LindoUserTitleTag title="种子用户" />
            <LindoUserTitleTag title="破界者" />
            <LindoUserTitleTag title="认证商家" merchantGroupTitle />
            <LindoUserTitleTag title="常规头衔" />
          </div>
          <LindoDivider soft />
          <div className="flex flex-wrap items-center gap-2.5">
            <LindoGrantedBadge name="社区贡献者" tier="gold" count={3} onClick={() => pushToast("查看金徽章")} />
            <LindoGrantedBadge name="热心解答" tier="silver" />
            <LindoGrantedBadge name="首次发帖" tier="bronze" />
            <LindoGrantedBadge name="精华作者" tier="gold" variant="icon" />
          </div>
        </div>
      </DemoRow>
    </SectionBlock>
  );
}
