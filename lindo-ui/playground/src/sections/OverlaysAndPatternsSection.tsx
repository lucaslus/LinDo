import React, { useMemo, useState } from "react";
import {
  LINDO_ICON_NAMES,
  LindoBoostComposer,
  LindoBoostStrip,
  LindoBottomOverlayStack,
  LindoButton,
  LindoContentBlock,
  LindoDivider,
  LindoEmptyState,
  LindoFloatingGlassBar,
  LindoFloorActionBar,
  LindoIcon,
  LindoLoadFailure,
  LindoLoadStateFooter,
  LindoPopoverMenu,
  LindoRankingList,
  LindoSearchInput,
  LindoSegmentedControl,
  LindoSelectionQuoteBar,
  LindoStatusBanner,
  LindoTooltip,
  LindoTopicRow,
  type LindoBoostItem,
  type LindoIconName,
  type LindoLoadFooterState,
} from "@lindo/ui-react";
import { DemoRow, SectionBlock, type PushToastFn } from "./ShowcasePrimitives";

export function OverlaysSection({
  onOpenExportModal,
  onOpenConfirm,
  onOpenSheet,
  onOpenExternalLink,
  onToggleCompactTopics,
  pushToast,
}: {
  onOpenExportModal: () => void;
  onOpenConfirm: () => void;
  onOpenSheet: () => void;
  onOpenExternalLink: (risky: boolean) => void;
  onToggleCompactTopics: () => void;
  pushToast: PushToastFn;
}) {
  const [footerState, setFooterState] = useState<LindoLoadFooterState>("loading");

  return (
    <SectionBlock
      id="l4"
      title="L4 · 弹层与状态反馈"
      subtitle="统一单层 ModalShell、弹性 BottomSheet、锚定 Popover、永不标红的站点验证横幅与底部单队列。"
    >
      <DemoRow label="四大浮层实时触发（全 Portal 挂载）" specId="LD-MODAL / LD-CONFIRM / LD-SHEET / LD-POPOVER / LD-TOOLTIP">
        <div className="flex flex-wrap items-center gap-2">
          <LindoButton variant="primary" onClick={onOpenExportModal}>
            打开 ModalShell（导出示例）
          </LindoButton>
          <LindoButton variant="danger" onClick={onOpenConfirm}>
            打开 ConfirmDialog
          </LindoButton>
          <LindoButton variant="tonal" onClick={onOpenSheet}>
            打开 BottomSheet
          </LindoButton>
          <LindoPopoverMenu
            trigger={(p) => (
              <LindoButton ref={p.ref} variant="tonal" trailingIcon="ChevronDown" onClick={p.onClick}>
                打开 PopoverMenu
              </LindoButton>
            )}
            items={[
              { id: "copy", label: "复制帖子链接", icon: "Copy", shortcut: "⌘C", onSelect: () => pushToast("已复制链接") },
              { id: "pin", label: "收入固定帖子", icon: "Pin", onSelect: () => pushToast("已加入固定帖子", "success") },
              { id: "del", label: "删除草稿", icon: "Trash", destructive: true, dividerBefore: true, onSelect: () => pushToast("已删除草稿", "danger") },
            ]}
          />
          <LindoTooltip content="切换紧凑/宽松密度" shortcut="D">
            <LindoButton variant="ghost" leadingIcon="Sliders" onClick={onToggleCompactTopics}>
              悬停看 Tooltip
            </LindoButton>
          </LindoTooltip>
          <LindoButton variant="ghost" onClick={() => pushToast("单行胶囊 Toast 不会叠压底栏", "success")}>
            触发 Toast
          </LindoButton>
          <LindoButton variant="tonal" leadingIcon="ExternalLink" onClick={() => onOpenExternalLink(false)}>
            外链确认窗
          </LindoButton>
          <LindoButton variant="danger" leadingIcon="AlertTriangle" onClick={() => onOpenExternalLink(true)}>
            高风险外链窗
          </LindoButton>
        </div>
      </DemoRow>

      <DemoRow label="状态横幅家族（硬规：verify 安全确认永不标红）" specId="LD-STATUS-BANNER / LD-TOAST">
        <div className="flex flex-col gap-2">
          <LindoStatusBanner
            kind="verify"
            variant="inline"
            title="需安全确认后发送（Inline 纯表面形态，对齐现网 VerificationInlineStatus）"
            actionLabel="去验证"
            onAction={() => pushToast("已进入安全确认")}
          />
          <LindoStatusBanner
            kind="verify"
            title="需要完成站点安全确认"
            description="中性底色 + 主题色盾牌图标，绝不渲染成红色报错警报。"
            actionLabel="去验证"
            onAction={() => pushToast("已进入安全确认")}
          />
          <LindoStatusBanner
            kind="error"
            title="网络连接暂时不可用"
            description="请检查当前网络后重试。"
            actionLabel="重试"
            onAction={() => pushToast("正在重试")}
          />
          <LindoStatusBanner kind="success" title="已同步最新阅读进度" />
        </div>
      </DemoRow>

      <DemoRow label="底部单队列槽位 & 克制空态" specId="LD-TOAST / LD-EMPTY">
        <LindoBottomOverlayStack
          slots={[
            {
              id: "s1",
              priority: 20,
              content: <LindoStatusBanner kind="verify" title="优先级 20 · 安全确认浮条" />,
            },
            {
              id: "s2",
              priority: 10,
              content: (
                <LindoFloatingGlassBar>
                  <span className="lindo-text-meta px-2">优先级 10 · 1 / 88 楼</span>
                </LindoFloatingGlassBar>
              ),
            },
          ]}
        />
        <LindoEmptyState
          icon="Inbox"
          title="暂时没有未读私信"
          description="新的社区消息会按时间平铺展示在这里。"
        />
      </DemoRow>

      <DemoRow label="分页底部状态条 & 统一加载失败面板" specId="LD-LOAD-FOOTER / LD-LOAD-FAILURE">
        <div className="flex flex-col gap-3">
          <div className="flex items-center gap-2">
            <LindoSegmentedControl
              size="sm"
              ariaLabel="底栏状态"
              value={footerState}
              onChange={setFooterState}
              options={[
                { value: "loading", label: "加载中" },
                { value: "end", label: "已到底" },
                { value: "error", label: "加载失败" },
              ]}
            />
          </div>
          <div
            style={{
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoLoadStateFooter state={footerState} onRetry={() => setFooterState("loading")} />
          </div>
          <div
            style={{
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoLoadFailure
              compact
              title="帖子内容加载失败"
              description="请检查网络连接或稍后重试。"
              onRetry={() => pushToast("正在重新加载帖子")}
            />
          </div>
        </div>
      </DemoRow>
    </SectionBlock>
  );
}

export function PatternsSection({
  compactTopics,
  onCompactTopicsChange,
  onOpenLightbox,
  pushToast,
}: {
  compactTopics: boolean;
  onCompactTopicsChange: (v: boolean) => void;
  onOpenLightbox: () => void;
  pushToast: PushToastFn;
}) {
  const [selectedTopic, setSelectedTopic] = useState("t1");
  const [rankPeriod, setRankPeriod] = useState<"today" | "week">("today");
  const [liked, setLiked] = useState(true);
  const [likeCount, setLikeCount] = useState(42);
  const [bookmarked, setBookmarked] = useState(false);
  const [childRepliesOpen, setChildRepliesOpen] = useState(false);
  const [boosts, setBoosts] = useState<LindoBoostItem[]>([
    { id: 1, username: "jedilus", content: "🚀 前排支持", canDelete: true },
    { id: 2, username: "neo", content: "🔥 太强了" },
    { id: 3, username: "lucas", content: "❤️ 学到了" },
  ]);
  const [boostComposerOpen, setBoostComposerOpen] = useState(true);

  return (
    <SectionBlock
      id="l5"
      title="L5 · Lindo 社区阅读复合模式"
      subtitle="平铺主帖行、限宽热门榜单、统一正文引用与代码块、主题自适应划词浮条、楼层操作条与原图灯箱。"
    >
      <DemoRow label="社区主帖列表行（支持宽松 / 紧凑切换）" specId="LD-TOPIC-ROW">
        <div className="flex justify-end mb-2">
          <LindoSegmentedControl
            value={compactTopics ? "compact" : "loose"}
            onChange={(v) => onCompactTopicsChange(v === "compact")}
            options={[
              { value: "loose", label: "宽松密度" },
              { value: "compact", label: "紧凑密度" },
            ]}
          />
        </div>
        <div style={{ borderTop: "var(--lindo-hairline-width) solid var(--lindo-hairline)" }}>
          <LindoTopicRow
            title="【Lindo UI 立项】一份设计真相源，四端独立原生组件库"
            authorName="jedilus"
            authorUsername="jedilus"
            category="资源荟萃"
            tags={["开源", "人工智能", "Claude"]}
            replies={128}
            views="4.6k"
            timeAgo="5m"
            pinned
            selected={selectedTopic === "t1"}
            compact={compactTopics}
            onClick={() => setSelectedTopic("t1")}
          />
          <LindoTopicRow
            title="为什么我们坚持不做套娃圆角卡片，而用平铺 0.5px 细分隔"
            authorName="neo"
            authorUsername="neo"
            category="开发调优"
            tags={["软件开发", "快问快答"]}
            replies={64}
            views="2.1k"
            timeAgo="22m"
            unread
            selected={selectedTopic === "t2"}
            compact={compactTopics}
            onClick={() => setSelectedTopic("t2")}
          />
        </div>
      </DemoRow>

      <DemoRow label="平铺热门榜单（限宽 840px · 仅 #1 用主题色）" specId="LD-RANK-LIST">
        <LindoRankingList
          title="热门话题"
          period={rankPeriod}
          periodOptions={[
            { value: "today", label: "今日" },
            { value: "week", label: "本周" },
          ]}
          onPeriodChange={setRankPeriod}
          onSelectItem={(item) => pushToast(`打开榜单 #${item.rank}：${item.title}`)}
          items={[
            { id: "r1", rank: 1, title: "Lindo 四端原生设计系统正式立项", stats: "218 回复 · 8.9k 浏览", category: "开源推广" },
            { id: "r2", rank: 2, title: "HarmonyOS NEXT 折叠屏双栏体验分享", stats: "153 回复 · 5.4k 浏览", category: "开发调优" },
            { id: "r3", rank: 3, title: "关于保持社区克制阅读体验的几点思考", stats: "96 回复 · 3.2k 浏览", category: "日常闲聊" },
          ]}
        />
      </DemoRow>

      <DemoRow label="正文内容块、自适应划词浮条、楼层底栏与原图灯箱" specId="LD-CONTENT-BLOCK / LD-SELECTION-BAR / LD-FLOOR-BAR / LD-LIGHTBOX">
        <div className="flex flex-col gap-3">
          <LindoContentBlock kind="quote" title="引用 @jedilus #1">
            以阅读为中心，用排版建立层级，用轻分隔组织内容，用少量主题色表达操作与状态。
          </LindoContentBlock>
          <LindoContentBlock kind="code" language="bash" copyText="cd lindo-ui && npm run verify:ssot">
            {`cd lindo-ui && npm run verify:ssot`}
          </LindoContentBlock>
          <LindoContentBlock kind="special" icon="Gift" title="社区活动 · 中性克制特型卡">
            去除了高饱和彩色渐变与弹跳阴影，安静融于帖子正文中。
          </LindoContentBlock>
          <LindoContentBlock kind="special" title="折叠详情块（对齐 Discourse details）" collapsible defaultCollapsed>
            点击标题即可展开隐藏的补充配置、长日志或剧透说明。
          </LindoContentBlock>

          <div className="flex flex-wrap items-center justify-between gap-3 pt-1">
            <LindoSelectionQuoteBar
              open
              inlinePreview
              top={0}
              left={0}
              onQuote={() => pushToast("已插入划词引用")}
              onCopy={() => pushToast("已复制选中文字")}
            />
            <LindoButton variant="tonal" leadingIcon="Image" onClick={onOpenLightbox}>
              预览原图灯箱 Lightbox
            </LindoButton>
          </div>

          <LindoDivider soft />
          <LindoFloorActionBar
            liked={liked}
            likeCount={likeCount}
            onToggleLike={() => {
              setLiked((v) => !v);
              setLikeCount((n) => (liked ? n - 1 : n + 1));
            }}
            childReplyCount={4}
            childRepliesExpanded={childRepliesOpen}
            onToggleChildReplies={() => setChildRepliesOpen((v) => !v)}
            replyCount={12}
            onReply={() => pushToast("打开楼层回复")}
            bookmarked={bookmarked}
            onToggleBookmark={() => setBookmarked((v) => !v)}
            solved
            reactions={[
              { emoji: "👍", count: 14, active: true },
              { emoji: "🎉", count: 5 },
            ]}
            onMore={() => pushToast("更多楼层操作")}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="楼层短评胶囊（Boost）& 小火箭单行输入条"
        specId="LD-BOOST-PILL / LD-BOOST-COMPOSER"
        note="点击胶囊展开 @作者与语义红删除；输入条内置 16 字 / 5 表情实时校验与快捷短语"
      >
        <div className="flex flex-col gap-2.5">
          <LindoBoostStrip
            items={boosts}
            onInspectUser={(u) => pushToast(`查看用户 @${u}`)}
            onDelete={(id) => {
              setBoosts((prev) => prev.filter((b) => b.id !== id));
              pushToast("已删除短评", "danger");
            }}
            onAddBoost={() => setBoostComposerOpen(true)}
          />
          {boostComposerOpen && (
            <LindoBoostComposer
              onSubmit={(txt) => {
                setBoosts((prev) => [...prev, { id: Date.now(), username: "jedilus", content: txt, canDelete: true }]);
                pushToast(`已发送短评：${txt}`, "success");
              }}
              onClose={() => setBoostComposerOpen(false)}
            />
          )}
        </div>
      </DemoRow>
    </SectionBlock>
  );
}

export function IconsGallerySection({ pushToast }: { pushToast: PushToastFn }) {
  const [iconQuery, setIconQuery] = useState("");
  const filteredIcons = useMemo(() => {
    const q = iconQuery.trim().toLowerCase();
    return q ? LINDO_ICON_NAMES.filter((n) => n.toLowerCase().includes(q)) : LINDO_ICON_NAMES;
  }, [iconQuery]);

  return (
    <SectionBlock
      id="icons"
      title={`矢量图标库（共 ${LINDO_ICON_NAMES.length} 枚）`}
      subtitle="同步自 Lindo 规范图标源，点击任意图标即可复制组件调用代码。"
    >
      <div className="max-w-[360px]">
        <LindoSearchInput
          placeholder="按英文名筛选图标，例如 Shield / Search / Heart…"
          value={iconQuery}
          onChange={(e) => setIconQuery(e.target.value)}
          onClear={() => setIconQuery("")}
        />
      </div>
      <div className="grid grid-cols-3 sm:grid-cols-5 md:grid-cols-6 gap-1.5">
        {filteredIcons.map((name: LindoIconName) => (
          <button
            key={name}
            type="button"
            onClick={() => {
              const snippet = `<LindoIcon name="${name}" size={16} />`;
              if (navigator.clipboard) void navigator.clipboard.writeText(snippet).catch(() => {});
              pushToast(`已复制 ${snippet}`);
            }}
            className="flex flex-col items-center justify-center gap-1.5 p-2.5 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring"
            style={{
              borderRadius: "var(--lindo-radius-xs)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline-soft)",
              color: "var(--lindo-ink-primary)",
            }}
          >
            <LindoIcon name={name} size={18} />
            <span className="lindo-text-caption truncate max-w-full" style={{ color: "var(--lindo-ink-tertiary)" }}>
              {name}
            </span>
          </button>
        ))}
      </div>
    </SectionBlock>
  );
}
