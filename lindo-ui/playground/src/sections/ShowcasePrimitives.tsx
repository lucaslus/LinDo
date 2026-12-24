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
  LindoRefreshButton,
  LindoSkeleton,
  LindoSpinner,
  LindoTagChip,
  LindoUserTitleTag,
  type LindoToastItem,
} from "@lindo/ui-react";

export type PushToastFn = (message: string, tone?: LindoToastItem["tone"]) => void;

export function SectionBlock({
  id,
  title,
  subtitle,
  children,
}: {
  id: string;
  title: string;
  subtitle: string;
  children: React.ReactNode;
}) {
  return (
    <section id={id} className="scroll-mt-24 py-6">
      <div className="mb-4">
        <h2 className="m-0 lindo-text-display" style={{ color: "var(--lindo-ink-primary)" }}>
          {title}
        </h2>
        <p className="m-0 mt-1 lindo-text-sub" style={{ color: "var(--lindo-ink-secondary)" }}>
          {subtitle}
        </p>
      </div>
      <div className="flex flex-col gap-6">{children}</div>
      <LindoDivider className="mt-8" />
    </section>
  );
}

export function DemoRow({
  label,
  specId,
  note,
  children,
}: {
  label: string;
  specId: string;
  note?: string;
  children: React.ReactNode;
}) {
  return (
    <div className="flex flex-col gap-2.5">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <div className="flex items-center gap-2">
          <span className="lindo-text-sub font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
            {label}
          </span>
          <span
            className="lindo-text-caption px-1.5 py-0.5"
            style={{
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
          <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
            {note}
          </span>
        )}
      </div>
      <div>{children}</div>
    </div>
  );
}

export function FoundationsSection({ fontScale }: { fontScale: number }) {
  return (
    <SectionBlock
      id="l0"
      title="L0 · 底座、品牌与字阶"
      subtitle="Brand v4 深浅自动切换、7 档语义字阶（随 5 档缩放非线性联动）与 0.5px 物理细线。"
    >
      <DemoRow label="Brand v4 品牌标识" specId="LD-BRAND" note="首页仅顶栏单点出现，底栏 Tab 一律用线性 Home">
        <div className="flex flex-wrap items-center gap-6 py-2">
          <LindoBrandMark size={36} variant="auto" showWordmark />
          <LindoBrandMark size={36} variant="amber" />
          <LindoBrandMark size={36} variant="ceramic" />
        </div>
      </DemoRow>

      <DemoRow label="七档字阶与三层缩放" specId="LD-THEME" note={`当前档位 ${fontScale}x`}>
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
      title="L1 · 基础原子件"
      subtitle="统一 xs(6px) 圆角与单行保护，零胶囊底栏按钮，纯线性加载指示器。"
    >
      <DemoRow label="按钮家族 & 图标按钮" specId="LD-BTN / LD-ICON-BTN">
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

      <DemoRow label="徽章、信任等级与芯片" specId="LD-BADGE / LD-CHIP" note="信任等级统一 Lv.N；同行芯片同一圆角">
        <div className="flex flex-wrap items-center gap-2">
          <LindoBadge kind="dot" />
          <LindoBadge kind="count" count={8} />
          <LindoBadge kind="count" count={126} />
          <LindoBadge kind="trustLevel" level={3} />
          <LindoBadge tone="accent">官方</LindoBadge>
          <LindoBadge tone="success">已解答</LindoBadge>
          <LindoBadge tone="warning">待处理</LindoBadge>
          <LindoBadge tone="danger">已驳回</LindoBadge>
          <LindoDivider orientation="vertical" className="mx-1 h-4" />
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
        </div>
      </DemoRow>

      <DemoRow
        label="智能头像、站点光环、组角标与行为按钮"
        specId="LD-AVATAR / LD-REFRESH-BTN / LD-COPY-ACTION / LD-SPINNER / LD-SKELETON / LD-KBD"
        note="自动识别 @neo 冰蓝方标与 g-merchant 鎏金光环；轻量模式自动退化为直角"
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
        note="内置 22 官方版块与 18 组官方标签图标/配色真源，受限版块自动补锁"
      >
        <div className="flex flex-col gap-2.5">
          <div className="flex flex-wrap items-center gap-4">
            <LindoCategoryBadge name="开发调优" />
            <LindoCategoryBadge name="搞七捻三" />
            <LindoCategoryBadge name="福利羊毛" />
            <LindoCategoryBadge name="资源荟萃" />
            <LindoCategoryBadge name="前沿快讯" />
            <LindoCategoryBadge name="深海幽域, Lv3" />
          </div>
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

      <DemoRow label="用户头衔（全息/商家/中性）与社区勋章" specId="LD-USER-TITLE / LD-GRANTED-BADGE">
        <div className="flex flex-wrap items-center gap-3">
          <LindoUserTitleTag title="种子用户" />
          <LindoUserTitleTag title="破界者" />
          <LindoUserTitleTag title="认证商家" merchantGroupTitle />
          <LindoUserTitleTag title="常规头衔" />
          <LindoDivider orientation="vertical" className="h-4" />
          <LindoGrantedBadge name="社区贡献者" tier="gold" count={3} onClick={() => pushToast("查看金徽章")} />
          <LindoGrantedBadge name="热心解答" tier="silver" />
          <LindoGrantedBadge name="首次发帖" tier="bronze" />
          <LindoGrantedBadge name="精华作者" tier="gold" variant="icon" />
        </div>
      </DemoRow>
    </SectionBlock>
  );
}
