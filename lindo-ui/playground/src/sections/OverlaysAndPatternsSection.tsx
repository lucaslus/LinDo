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
  LindoPageLoader,
  LindoPopoverMenu,
  LindoRankingList,
  LindoSearchInput,
  LindoSegmentedControl,
  LindoSelectionQuoteBar,
  LindoStatusBanner,
  LindoTooltip,
  LindoTopicRow,
  LindoUploadStatusBar,
  LindoUserIdentityLockup,
  type LindoBoostItem,
  type LindoExternalLinkTier,
  type LindoIconName,
  type LindoLoadFooterState,
  type LindoPageLoaderStyle,
} from "@lindo/ui-react";
import { usePlaygroundGallery } from "../galleryContext";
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
  onOpenExternalLink: (tier: LindoExternalLinkTier) => void;
  onToggleCompactTopics: () => void;
  pushToast: PushToastFn;
}) {
  const [footerState, setFooterState] = useState<LindoLoadFooterState>("loading");
  const [loaderStyle, setLoaderStyle] = useState<LindoPageLoaderStyle>("auto");

  return (
    <SectionBlock
      id="l4"
      title="弹层与状态"
      count={13}
      subtitle="单层 ModalShell、弹性 BottomSheet、锚定 Popover、永不标红的站点验证横幅与统一加载反馈。"
    >
      <DemoRow
        label="四大浮层实时触发（全 Portal 挂载）"
        specId="LD-MODAL / LD-CONFIRM / LD-SHEET / LD-POPOVER / LD-TOOLTIP / LD-EXT-LINK"
        keywords="LindoModalShell LindoConfirmDialog LindoBottomSheet LindoPopoverMenu LindoTooltip LindoToastHost LindoExternalLinkDialog modal dialog sheet popover toast"
        span="full"
      >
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
          <LindoDivider orientation="vertical" className="mx-1 h-5" />
          <LindoButton variant="ghost" leadingIcon="ShieldCheck" onClick={() => onOpenExternalLink("safe")}>
            安全外链窗
          </LindoButton>
          <LindoButton variant="tonal" leadingIcon="ExternalLink" onClick={() => onOpenExternalLink("external")}>
            普通外链窗
          </LindoButton>
          <LindoButton variant="danger" leadingIcon="AlertTriangle" onClick={() => onOpenExternalLink("risky")}>
            高风险外链窗
          </LindoButton>
        </div>
      </DemoRow>

      <DemoRow
        label="状态横幅家族（Verify 永不标红）"
        specId="LD-STATUS-BANNER"
        keywords="LindoStatusBanner verify error success warning banner"
        note="verify 始终采用中性底色 + 主题色盾牌"
        span="half"
      >
        <div className="flex flex-col gap-2">
          <LindoStatusBanner
            kind="verify"
            variant="inline"
            title="需安全确认后发送（Inline 纯表面形态）"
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

      <DemoRow
        label="附件上传状态反馈条"
        specId="LD-UPLOAD-STATUS"
        keywords="LindoUploadStatusBar upload pending uploading failed needsVerify"
        note="直连 LD-212，needsVerify 永不标红"
        span="half"
      >
        <div className="flex flex-col gap-2">
          <LindoUploadStatusBar status="pending" fileName="architecture-diagram.png" onCancel={() => pushToast("已取消排队")} />
          <LindoUploadStatusBar status="uploading" fileName="screen-recording.webp" progress={0.62} count={3} onCancel={() => pushToast("已取消上传")} />
          <LindoUploadStatusBar
            status="failed"
            fileName="large-export.png"
            errorText="网络超时，未能上传到服务器"
            onRetry={() => pushToast("正在原地重试上传")}
            onDismiss={() => pushToast("已关闭上传提示")}
          />
          <LindoUploadStatusBar
            status="needsVerify"
            fileName="clipboard-image.png"
            count={2}
            onRetry={() => pushToast("打开安全确认")}
            onDismiss={() => pushToast("已放弃待传附件")}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="底部单队列槽位 & 克制空态"
        specId="LD-BOTTOM-STACK / LD-EMPTY"
        keywords="LindoBottomOverlayStack LindoEmptyState empty overlay stack"
        span="half"
        stageSurface="recessed"
      >
        <div className="flex flex-col gap-4">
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
          <div
            style={{
              backgroundColor: "var(--lindo-card-surface)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoEmptyState
              compact
              icon="Inbox"
              title="暂时没有未读私信"
              description="新的社区消息会按时间平铺展示在这里。"
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="整页品牌加载态 & 分页底栏 / 失败面板"
        specId="LD-PAGE-LOADER / LD-LOAD-FOOTER / LD-LOAD-FAILURE"
        keywords="LindoPageLoader LindoLoadStateFooter LindoLoadFailure loader error retry"
        span="half"
      >
        <div className="flex flex-col gap-3">
          <div className="flex flex-wrap items-center gap-2">
            <LindoSegmentedControl
              size="sm"
              ariaLabel="加载光轨主题"
              value={loaderStyle}
              onChange={(v) => setLoaderStyle(v as LindoPageLoaderStyle)}
              options={[
                { value: "auto", label: "随主题包" },
                { value: "amber-comet", label: "默认彗星" },
                { value: "ink-pulse", label: "暖纸双环" },
                { value: "hairline-orbit", label: "OLED 极细" },
                { value: "ember-snow", label: "暖炉微雪" },
                { value: "lantern-glow", label: "春节灯晕" },
              ]}
            />
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
            <div
              style={{
                border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                borderRadius: "var(--lindo-radius-sm)",
              }}
            >
              <LindoPageLoader
                compact
                variant="brand"
                loadingStyle={loaderStyle}
                label="品牌 × 主题联动加载"
                description={loaderStyle === "auto" ? "切换顶部主题包实时变轨" : `当前光轨：${loaderStyle}`}
              />
            </div>
            <div
              style={{
                border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
                borderRadius: "var(--lindo-radius-sm)",
              }}
            >
              <LindoPageLoader compact variant="spinner" label="纯线性加载态" description="轻量 / 降动效克制兜底" />
            </div>
          </div>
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
          <LindoLoadFailure
            variant="inline"
            title="历史回复加载失败（横向 Inline 变体）"
            description="网络波动导致分页超时"
            onRetry={() => pushToast("正在重试加载")}
            secondaryActionLabel="查看诊断"
            onSecondaryAction={() => pushToast("打开诊断面板")}
          />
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
      title="社区阅读与短评"
      count={10}
      subtitle="平铺主帖行、限宽热门榜单、统一正文引用与代码块、自适应划词浮条、楼层操作条与 Boost 短评。"
    >
      <DemoRow
        label="社区主帖列表行"
        specId="LD-TOPIC-ROW"
        keywords="LindoTopicRow topic list feed pinned compact"
        note="支持宽松 / 紧凑密度切换与未读左移提示"
        span="full"
      >
        <div className="flex justify-end mb-2.5">
          <LindoSegmentedControl
            size="sm"
            value={compactTopics ? "compact" : "loose"}
            onChange={(v) => onCompactTopicsChange(v === "compact")}
            options={[
              { value: "loose", label: "宽松密度" },
              { value: "compact", label: "紧凑密度" },
            ]}
          />
        </div>
        <div
          className="overflow-hidden"
          style={{
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-sm)",
          }}
        >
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

      <DemoRow
        label="平铺热门榜单"
        specId="LD-RANK-LIST"
        keywords="LindoRankingList ranking hot top leaderboard"
        note="限宽 840px · 仅 #1 排名高亮主题色"
        span="full"
      >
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

      <DemoRow
        label="正文内容块、划词浮条、楼层底栏与原图灯箱"
        specId="LD-CONTENT-BLOCK / LD-SELECTION-BAR / LD-FLOOR-BAR / LD-LIGHTBOX"
        keywords="LindoContentBlock LindoSelectionQuoteBar LindoFloorActionBar LindoImageLightbox LindoCommandSearch quote callout code spoiler onebox"
        span="full"
      >
        <div className="flex flex-col gap-3">
          <LindoContentBlock kind="quote" title="引用 @jedilus #1">
            以阅读为中心，用排版建立层级，用轻分隔组织内容，用少量主题色表达操作与状态。
          </LindoContentBlock>
          <LindoContentBlock kind="callout" calloutTone="tip" title="Callout · Tip 语义提示">
            支持 note / tip / success / warning / danger / example 6 档语义配色。
          </LindoContentBlock>
          <LindoContentBlock kind="code" language="bash" wrapToggle copyText="cd lindo-ui && npm run verify:ssot">
            {`cd lindo-ui && npm run verify:ssot`}
          </LindoContentBlock>
          <LindoContentBlock kind="spoiler" title="剧透遮罩块（点击展开）">
            支持受控与非受控揭晓状态，并在减少动效模式下平滑无跳变。
          </LindoContentBlock>
          <LindoContentBlock
            kind="onebox"
            domain="linux.do"
            title="Lindo UI · 四端原生设计系统"
            subtitle="Onebox 克制外链预览卡"
            onClick={() => pushToast("打开 Onebox 链接")}
          >
            统一规范组件注册表、跨端 Token 与自动化红线校验。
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
        label="用户身份抬头锁"
        specId="LD-USER-LOCKUP"
        keywords="LindoUserIdentityLockup profile user handle lockup"
        note="直连 LD-222 · 窄屏 @handle 零截断 · 一键复制"
        span="full"
      >
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          <div
            className="p-3.5"
            style={{
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoUserIdentityLockup
              variant="hero"
              displayName="Cornfield"
              username="Cornfield6892_Architect"
              trustLevel={3}
              titleTag="种子用户"
              copyableHandle
              onCopyHandle={(h) => pushToast(`已复制 ${h}`, "success")}
              actions={
                <>
                  <LindoButton size="sm" variant="primary" onClick={() => pushToast("打开私信")}>
                    发私信
                  </LindoButton>
                  <LindoButton size="sm" variant="tonal" onClick={() => pushToast("查看主页")}>
                    主页
                  </LindoButton>
                </>
              }
            />
          </div>
          <div
            className="p-3.5 flex flex-col justify-between gap-3"
            style={{
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoUserIdentityLockup
              variant="compact"
              displayName="Neo"
              username="neo"
              trustLevel={4}
              titleTag="破界者"
              copyableHandle
              onCopyHandle={(h) => pushToast(`已复制 ${h}`, "success")}
            />
            <LindoDivider soft />
            <LindoUserIdentityLockup
              variant="inline"
              displayName="Jedilus"
              username="jedilus"
              trustLevel={3}
              onClick={() => pushToast("点击内联抬头")}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="共享富文本 CSS 契约预览"
        specId="CSS · lindo-rich-content.css"
        keywords="rich-content css callout diff table markdown"
        note="仅使用 --lindo-* 语义变量，零硬编码色值"
        span="half"
      >
        <div className="lindo-rich-content flex flex-col gap-2.5">
          <div className="lindo-callout lindo-callout-note">
            <div className="lindo-callout-title">
              <span className="lindo-callout-title-text">Callout 样式契约</span>
            </div>
            <div className="lindo-callout-body">
              全文仅使用 <mark className="lindo-find-hit is-active">--lindo-*</mark> 语义变量，自动适配深浅主题与轻量极简模式。
            </div>
          </div>
          <div className="lindo-diff-body lindo-text-meta">
            修改对比：<del>旧版硬编码色值</del> <ins>新版语义 Token 契约</ins>
          </div>
          <div className="lindo-table-wrap">
            <table>
              <thead>
                <tr>
                  <th>契约类</th>
                  <th>用途</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td>.lindo-table-wrap</td>
                  <td>0.5px 细线可横滑数据表</td>
                </tr>
                <tr>
                  <td>.lindo-task-list</td>
                  <td>Markdown 复选任务列表</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="楼层短评胶囊（Boost）& 小火箭输入条"
        specId="LD-BOOST-PILL / LD-BOOST-COMPOSER"
        keywords="LindoBoostPill LindoBoostStrip LindoBoostComposer boost rocket comment"
        note="16 字 / 5 表情实时校验与快捷短语"
        span="half"
      >
        <div className="flex flex-col gap-3">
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
  const { filterQuery, viewport } = usePlaygroundGallery();
  const [localIconQuery, setLocalIconQuery] = useState("");
  const isGlobalFiltering = filterQuery.trim().length > 0;
  const effectiveQuery = isGlobalFiltering ? filterQuery : localIconQuery;

  const filteredIcons = useMemo(() => {
    const q = effectiveQuery.trim().toLowerCase();
    return q ? LINDO_ICON_NAMES.filter((n) => n.toLowerCase().includes(q)) : LINDO_ICON_NAMES;
  }, [effectiveQuery]);

  if (isGlobalFiltering && filteredIcons.length === 0) {
    return null;
  }

  return (
    <SectionBlock
      id="icons"
      title="矢量图标库"
      count={filteredIcons.length}
      countUnit="枚图标"
      alwaysShowWhenFiltering
      subtitle="同步自 Lindo 规范图标真源，点击任意图标即可复制组件调用代码。"
    >
      <div
        className={viewport === "mobile" ? "flex flex-col gap-3.5" : "xl:col-span-full flex flex-col gap-4"}
        style={{
          backgroundColor: "var(--lindo-card-surface)",
          border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          borderRadius: "var(--lindo-radius-sm)",
          padding: viewport === "mobile" ? "16px" : "20px",
        }}
      >
        {!isGlobalFiltering && (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="w-full max-w-[340px]">
              <LindoSearchInput
                placeholder="按英文名筛选图标，例如 Shield / Search / Heart…"
                value={localIconQuery}
                onChange={(e) => setLocalIconQuery(e.target.value)}
                onClear={() => setLocalIconQuery("")}
              />
            </div>
            <span className="lindo-text-caption tabular-nums" style={{ color: "var(--lindo-ink-tertiary)" }}>
              显示 {filteredIcons.length} / {LINDO_ICON_NAMES.length} 枚
            </span>
          </div>
        )}

        {filteredIcons.length === 0 ? (
          <LindoEmptyState
            compact
            icon="Search"
            title="未找到匹配的图标"
            description="试试其他英文关键词，例如 Arrow、Check、Bell。"
            action={
              <LindoButton size="sm" variant="tonal" onClick={() => setLocalIconQuery("")}>
                清空图标筛选
              </LindoButton>
            }
          />
        ) : (
          <div
            className={
              viewport === "mobile"
                ? "grid grid-cols-3 gap-1.5"
                : "grid grid-cols-3 sm:grid-cols-5 md:grid-cols-6 lg:grid-cols-8 gap-2"
            }
          >
            {filteredIcons.map((name: LindoIconName) => (
              <button
                key={name}
                type="button"
                data-icon-specimen="1"
                onClick={() => {
                  const snippet = `<LindoIcon name="${name}" size={16} />`;
                  if (navigator.clipboard) void navigator.clipboard.writeText(snippet).catch(() => {});
                  pushToast(`已复制 ${snippet}`);
                }}
                className="flex flex-col items-center justify-center gap-1.5 px-2 py-3 border-0 bg-transparent cursor-pointer lindo-interactive lindo-focus-ring"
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
        )}
      </div>
    </SectionBlock>
  );
}
