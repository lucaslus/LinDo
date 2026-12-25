import React, { useEffect, useRef, useState } from "react";
import {
  LindoActionSheet,
  LindoActivityRow,
  LindoBadge,
  LindoButton,
  LindoDateRangeBar,
  LindoEarlierRepliesDivider,
  LindoFileAttachmentCard,
  LindoFloatingEdgeFab,
  LindoInlineConfirmBar,
  LindoInTopicFindBar,
  LindoNewItemsPill,
  LindoPinnedTopicsBar,
  LindoPullRefreshContainer,
  LindoQuickEntryTile,
  LindoReactionPicker,
  LindoSegmentedControl,
  LindoShortcutGuide,
  LindoSideRail,
  LindoTopicMapStrip,
  type LindoEarlierRepliesState,
  type LindoFabEdge,
  type LindoSideRailLayout,
} from "@lindo/ui-react";
import { DemoRow, SectionBlock, type PushToastFn } from "./ShowcasePrimitives";

const SAMPLE_THUMB_SVG =
  "data:image/svg+xml;utf8," +
  encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="320" height="200" viewBox="0 0 320 200"><rect width="320" height="200" fill="#18202C"/><text x="160" y="106" text-anchor="middle" fill="#FCD34D" font-family="-apple-system,sans-serif" font-size="16" font-weight="600">attachment.png</text></svg>`
  );

export default function Wave3PatternsSection({
  pushToast,
  onMounted,
}: {
  pushToast: PushToastFn;
  onMounted?: () => void;
}): React.ReactElement {
  useEffect(() => {
    onMounted?.();
  }, [onMounted]);

  const timersRef = useRef<Set<ReturnType<typeof setTimeout>>>(new Set());
  useEffect(() => {
    const timers = timersRef.current;
    return () => {
      for (const t of timers) clearTimeout(t);
      timers.clear();
    };
  }, []);

  const scheduleDemo = (fn: () => void, ms: number) => {
    const id = setTimeout(() => {
      timersRef.current.delete(id);
      fn();
    }, ms);
    timersRef.current.add(id);
  };

  // Find bar
  const [findQuery, setFindQuery] = useState("Lindo");
  const [findMatch, setFindMatch] = useState(2);
  const [findCase, setFindCase] = useState(false);

  // Side rail
  const [railKey, setRailKey] = useState("home");
  const [railLayout, setRailLayout] = useState<LindoSideRailLayout>("rail");
  const [railCollapsed, setRailCollapsed] = useState(false);

  // Edge FAB
  const [fabEdge, setFabEdge] = useState<LindoFabEdge>("right");
  const [fabY, setFabY] = useState(0.78);

  // Earlier replies
  const [earlierState, setEarlierState] = useState<LindoEarlierRepliesState>("idle");

  // Pull refresh
  const [refreshing, setRefreshing] = useState(false);

  // Date range
  const [afterIso, setAfterIso] = useState("2026-12-01");
  const [beforeIso, setBeforeIso] = useState("2026-12-25");

  // Action sheet
  const [sheetOpen, setSheetOpen] = useState(false);
  const [onlyOp, setOnlyOp] = useState(false);

  // Reaction picker
  const [reactionId, setReactionId] = useState("heart");

  // Inline confirm
  const [confirmOpen, setConfirmOpen] = useState(true);

  return (
    <SectionBlock
      id="workbench"
      title="工作台与高频控件"
      count={15}
      subtitle="帖内查找、侧栏导航、磁吸悬浮球、置顶栏、更早回复、下拉刷新、日期范围、帖子地图、操作抽屉、快捷表态与快捷键指南。"
    >
      <DemoRow
        label="帖内查找条"
        specId="LD-FIND-BAR"
        keywords="LindoInTopicFindBar find search topic bar"
        note="IME 安全 Enter / Shift+Enter / Esc"
        span="half"
      >
        <LindoInTopicFindBar
          query={findQuery}
          onQueryChange={setFindQuery}
          activeMatch={findQuery.trim() ? findMatch : 0}
          totalMatches={findQuery.trim() ? 6 : 0}
          caseSensitive={findCase}
          onToggleCaseSensitive={() => setFindCase((v) => !v)}
          onPrev={() => setFindMatch((m) => (m <= 1 ? 6 : m - 1))}
          onNext={() => setFindMatch((m) => (m >= 6 ? 1 : m + 1))}
          onClose={() => pushToast("关闭帖内查找栏")}
        />
      </DemoRow>

      <DemoRow
        label="更早回复分割条"
        specId="LD-EARLIER-DIVIDER"
        keywords="LindoEarlierRepliesDivider earlier replies load divider"
        note="140ms 防快加载闪烁 · 错误态内联重试"
        span="half"
      >
        <LindoEarlierRepliesDivider
          state={earlierState}
          remainingCount={24}
          onLoadEarlier={() => {
            setEarlierState("loading");
            scheduleDemo(() => setEarlierState("error"), 500);
          }}
          onRetry={() => {
            setEarlierState("idle");
            pushToast("已加载 24 条更早回复", "success");
          }}
        />
      </DemoRow>

      <DemoRow
        label="可折叠置顶栏"
        specId="LD-PINNED-BAR"
        keywords="LindoPinnedTopicsBar pinned topics collapse bar"
        note="收起单行预览 + 展开平铺细线列表"
        span="half"
      >
        <div
          className="overflow-hidden"
          style={{
            borderRadius: "var(--lindo-radius-sm)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
          }}
        >
          <LindoPinnedTopicsBar
            showDivider={false}
            items={[
              { id: "p1", title: "【Lindo】多端统一 UI v0.4 完整 99 组件达成公告", unread: true, category: "公告", timeAgo: "1小时前" },
              { id: "p2", title: "HarmonyOS NEXT 与 iOS SwiftUI 测试渠道汇总", category: "开发调优", timeAgo: "昨天" },
            ]}
            onSelect={(item) => pushToast(`打开置顶：${item.title}`)}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="下拉刷新容器"
        specId="LD-PULL-REFRESH"
        keywords="LindoPullRefreshContainer pull refresh container"
        note="死区/阈值保护 · 原生 newItemsPillSlot"
        span="half"
        stageSurface="recessed"
      >
        <div
          className="p-3"
          style={{
            borderRadius: "var(--lindo-radius-sm)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            backgroundColor: "var(--lindo-card-surface)",
          }}
        >
          <LindoPullRefreshContainer
            refreshing={refreshing}
            onRefresh={() => {
              setRefreshing(true);
              scheduleDemo(() => {
                setRefreshing(false);
                pushToast("下拉刷新完成", "success");
              }, 700);
            }}
            newItemsPillSlot={
              <LindoNewItemsPill
                label="有新话题"
                count={5}
                onClick={() => pushToast("已加载 5 条新话题")}
              />
            }
          >
            <div className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span className="lindo-text-meta" style={{ color: "var(--lindo-ink-secondary)" }}>
                触摸向下拖拽或点击演示刷新态
              </span>
              <LindoButton
                size="sm"
                variant="tonal"
                onClick={() => {
                  setRefreshing(true);
                  scheduleDemo(() => setRefreshing(false), 700);
                }}
              >
                演示刷新中
              </LindoButton>
            </div>
          </LindoPullRefreshContainer>
        </div>
      </DemoRow>

      <DemoRow
        label="桌面主侧栏（72px 竖排图标栏 / 可选宽侧栏）"
        specId="LD-SIDE-RAIL"
        keywords="LindoSideRail rail sidebar navigation desktop"
        note="默认 72px 堆叠图标栏 + 3×22 左侧金条 + 圆形发布键"
        span="full"
        stageSurface="recessed"
      >
        <div className="flex flex-col gap-3">
          <div className="flex items-center gap-2">
            <LindoSegmentedControl
              size="sm"
              ariaLabel="侧栏布局模式"
              value={railLayout}
              onChange={setRailLayout}
              options={[
                { value: "rail", label: "Lindo 72px 图标栏 (默认)" },
                { value: "sidebar", label: "宽侧栏模式 (sidebar)" },
              ]}
            />
          </div>
          <div
            className="h-[376px] overflow-hidden flex"
            style={{
              borderRadius: "var(--lindo-radius-sm)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              backgroundColor: "var(--lindo-card-surface)",
            }}
          >
            <LindoSideRail
              layout={railLayout}
              activeKey={railKey}
              onSelect={setRailKey}
              collapsed={railCollapsed}
              onToggleCollapse={railLayout === "sidebar" ? () => setRailCollapsed((v) => !v) : undefined}
              primaryAction={{
                label: "发布",
                icon: "Plus",
                onClick: () => pushToast("打开新话题编辑器", "success"),
              }}
              items={[
                { key: "home", label: "首页", icon: "Home", selectedIcon: "HomeSelected" },
                { key: "discover", label: "发现", icon: "Compass", selectedIcon: "CompassSelected" },
                { key: "messages", label: "消息", icon: "Bell", selectedIcon: "BellSelected", badgeCount: 14 },
                { key: "profile", label: "我的", icon: "User", selectedIcon: "UserSelected", badgeDot: true },
              ]}
            />
            <div className="flex-1 flex flex-col items-center justify-center gap-1 p-4 lindo-text-meta" style={{ color: "var(--lindo-ink-tertiary)" }}>
              <span className="lindo-text-sub font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
                当前选中：{railKey}
              </span>
              <span>布局模式：{railLayout === "rail" ? "72px 堆叠图标栏" : "200px 横排侧栏"}</span>
            </div>
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="磁吸圆形悬浮球"
        specId="LD-EDGE-FAB"
        keywords="LindoFloatingEdgeFab fab edge floating magnetic"
        note="44×44 正圆玻璃球 · 拖拽 ≥8px 防误触"
        span="half"
        stageSurface="recessed"
      >
        <div
          className="relative flex flex-wrap items-center justify-between gap-3 p-4 min-h-[124px]"
          style={{
            borderRadius: "var(--lindo-radius-sm)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            backgroundColor: "var(--lindo-card-surface)",
          }}
        >
          <div className="flex flex-col gap-1 min-w-0 flex-1">
            <span className="lindo-text-meta font-medium" style={{ color: "var(--lindo-ink-primary)" }}>
              当前吸附：{fabEdge === "left" ? "左侧" : "右侧"} · {Math.round(fabY * 100)}%
            </span>
            <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              按住圆形悬浮球拖拽可测试左右磁吸。
            </span>
          </div>
          <div className="flex items-center gap-2.5 shrink-0">
            <LindoFloatingEdgeFab
              edge={fabEdge}
              yRatio={fabY}
              label="刷新当前列表"
              onEdgeChange={(edge, y) => {
                setFabEdge(edge);
                setFabY(y);
                pushToast(`已吸附至 ${edge} 侧 (${Math.round(y * 100)}%)`);
              }}
              onClick={() => pushToast("触发悬浮球刷新", "success")}
            />
            <LindoFloatingEdgeFab
              lightweightFlat
              label="极简扁平悬浮球"
              onClick={() => pushToast("触发极简悬浮球")}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="文件胶囊与图片缩略卡"
        specId="LD-ATTACHMENT-CARD"
        keywords="LindoFileAttachmentCard attachment file image card upload"
        note="严格兄弟打开/重试/删除按钮"
        span="half"
        stageSurface="recessed"
      >
        <div className="flex flex-wrap items-start gap-2.5">
          <LindoFileAttachmentCard
            kind="file"
            fileName="lindo-ui-v0.4-spec.pdf"
            fileSizeLabel="2.1 MB"
            onClick={() => pushToast("打开附件 PDF")}
            onRemove={() => pushToast("移除文件附件")}
          />
          <LindoFileAttachmentCard
            kind="image"
            fileName="preview-dark.png"
            fileSizeLabel="420 KB"
            thumbnailUrl={SAMPLE_THUMB_SVG}
            onClick={() => pushToast("预览原图")}
            onRemove={() => pushToast("移除图片")}
          />
          <LindoFileAttachmentCard
            kind="image"
            fileName="upload-retry.png"
            state="failed"
            errorText="网络中断"
            onRetry={() => pushToast("正在重新上传…", "success")}
            onRemove={() => pushToast("移除失败附件")}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="429 安全自定义日期区间条"
        specId="LD-DATE-RANGE-BAR"
        keywords="LindoDateRangeBar date range filter presets"
        note="本地草稿 ±1天步进 + 快捷预设 · 仅显式点应用才回调"
        span="full"
      >
        <LindoDateRangeBar
          afterIso={afterIso}
          beforeIso={beforeIso}
          presets={[
            { id: "7d", label: "近 7 天", afterIso: "2026-12-18", beforeIso: "2026-12-25" },
            { id: "30d", label: "近 30 天", afterIso: "2026-11-25", beforeIso: "2026-12-25" },
            { id: "90d", label: "近 90 天", afterIso: "2026-09-26", beforeIso: "2026-12-25" },
          ]}
          onReset={() => {
            setAfterIso("2026-12-01");
            setBeforeIso("2026-12-25");
            pushToast("已重置日期范围");
          }}
          onApply={(a, b) => {
            setAfterIso(a);
            setBeforeIso(b);
            pushToast(`应用时间范围：${a} 至 ${b}`, "success");
          }}
        />
      </DemoRow>

      <DemoRow
        label="帖子概览地图条"
        specId="LD-TOPIC-MAP"
        keywords="LindoTopicMapStrip topic map participants links metrics"
        note="纯数据驱动指标 + 活跃参与者头像计数 + 可折叠热门链接"
        span="full"
        stageSurface="recessed"
      >
        <LindoTopicMapStrip
          metrics={[
            { id: "m1", label: "回复", value: "128" },
            { id: "m2", label: "浏览", value: "6.4k" },
            { id: "m3", label: "用户", value: "42" },
            { id: "m4", label: "点赞", value: "319" },
          ]}
          participants={[
            { username: "jedilus", displayName: "Lucas", postCount: 16 },
            { username: "neo", displayName: "Neo", postCount: 9 },
            { username: "alice", displayName: "Alice", postCount: 5 },
          ]}
          onSelectParticipant={(u) => pushToast(`筛选 @${u} 的楼层`)}
          links={[
            { url: "https://linux.do", title: "LINUX DO 社区首页", domain: "linux.do", clicks: 84 },
            { url: "https://github.com/lucaslus/LinDo", title: "Lindo 跨端客户端源码仓库", domain: "github.com", clicks: 52 },
          ]}
          onOpenLink={(url) => pushToast(`打开链接：${url}`)}
        />
      </DemoRow>

      <DemoRow
        label="操作抽屉、快捷表态与行内确认"
        specId="LD-ACTION-SHEET / LD-REACTION-PICKER / LD-INLINE-CONFIRM"
        keywords="LindoActionSheet LindoReactionPicker LindoInlineConfirmBar sheet reaction emoji confirm"
        note="零毛玻璃抽屉 · 快捷表态胶囊 · 零弹窗套娃行内确认"
        span="full"
      >
        <div className="flex flex-col gap-3.5">
          <div className="flex flex-wrap items-center gap-3">
            <LindoButton variant="tonal" onClick={() => setSheetOpen(true)}>
              打开操作抽屉 (ActionSheet)
            </LindoButton>

            <LindoReactionPicker
              selectedId={reactionId}
              options={[
                { id: "heart", emoji: "❤️", label: "喜欢", count: 24 },
                { id: "rocket", emoji: "🚀", label: "火箭", count: 9 },
                { id: "thumbs", emoji: "👍", label: "赞", count: 15 },
                { id: "tada", emoji: "🎉", label: "庆祝", count: 6 },
              ]}
              onSelect={(opt) => {
                setReactionId(opt.id);
                pushToast(`已表态 ${opt.emoji}`);
              }}
            />
          </div>

          {confirmOpen ? (
            <LindoInlineConfirmBar
              message="确认清空本地诊断日志？"
              description="此操作仅清理本地缓存记录，不会影响账号会话与草稿。"
              confirmLabel="确认清空"
              onCancel={() => setConfirmOpen(false)}
              onConfirm={() => {
                setConfirmOpen(false);
                pushToast("已清空本地诊断日志", "danger");
              }}
            />
          ) : (
            <div>
              <LindoButton size="sm" variant="ghost" onClick={() => setConfirmOpen(true)}>
                重新显示行内确认条
              </LindoButton>
            </div>
          )}

          <LindoActionSheet
            open={sheetOpen}
            onClose={() => setSheetOpen(false)}
            title="帖子快捷操作"
            subtitle="内置开关行保持抽屉打开 · 操作行自动收起"
            cancelLabel="取消"
            items={[
              {
                id: "only-op",
                title: "仅看楼主楼层",
                subtitle: "过滤非作者回复",
                icon: "User",
                kind: "toggle",
                checked: onlyOp,
                onToggle: (next) => {
                  setOnlyOp(next);
                  pushToast(next ? "已开启仅看楼主" : "已显示全部楼层");
                },
              },
              {
                id: "share",
                title: "复制帖子链接",
                icon: "Share",
                onSelect: () => pushToast("已复制链接", "success"),
              },
              {
                id: "flag",
                title: "举报违规内容",
                icon: "Flag",
                destructive: true,
                dividerBefore: true,
                onSelect: () => pushToast("打开举报流程", "danger"),
              },
            ]}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="动态行 & 快捷入口瓷砖"
        specId="LD-ACTIVITY-ROW / LD-QUICK-TILE"
        keywords="LindoActivityRow LindoQuickEntryTile activity tile bento quick entry"
        note="平铺细线动态行（零嵌套按钮） · 网格 Bento 瓷砖"
        span="full"
        stageSurface="recessed"
      >
        <div className="flex flex-col gap-4">
          <div
            className="overflow-hidden"
            style={{
              borderRadius: "var(--lindo-radius-sm)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              backgroundColor: "var(--lindo-card-surface)",
            }}
          >
            <LindoActivityRow
              metaText="10 分钟前 · 回复了你的话题"
              title="Lindo UI 四端 99 组件全量收编完成！"
              excerpt="所有 P0 / P1 / P2 组件均通过严格跨端属性一致性与 B-4 树摇验证。"
              unread
              onClick={() => pushToast("跳转动态详情")}
              badgesSlot={<LindoBadge tone="accent">v0.4</LindoBadge>}
              trailing={
                <LindoButton size="sm" variant="ghost" onClick={() => pushToast("已标为已读")}>
                  已读
                </LindoButton>
              }
            />
            <LindoActivityRow
              metaText="昨天 · 收藏提醒"
              title="HarmonyOS NEXT 预览版构建脚本说明"
              showDivider={false}
              onClick={() => pushToast("打开收藏帖子")}
            />
          </div>

          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
            <LindoQuickEntryTile
              title="全部书签"
              subtitle="离线可读"
              icon="Bookmark"
              badgeCount={12}
              accented
              onClick={() => pushToast("打开书签")}
            />
            <LindoQuickEntryTile
              title="阅读历史"
              subtitle="最近浏览"
              icon="HistoryClock"
              onClick={() => pushToast("打开阅读历史")}
            />
            <LindoQuickEntryTile
              title="社区徽章"
              badgeText="Lv.3"
              icon="AwardBadge"
              onClick={() => pushToast("查看社区徽章")}
            />
            <LindoQuickEntryTile
              title="加密草稿箱"
              subtitle="需登录后解锁"
              icon="ShieldCheck"
              locked
              onClick={() => pushToast("请先登录解锁")}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="响应式分组快捷键指南"
        specId="LD-SHORTCUT-GUIDE"
        keywords="LindoShortcutGuide shortcut keyboard kbd guide"
        note="语义化 <dl>/<dt>/<dd> · 复用 LindoKbd"
        span="full"
      >
        <LindoShortcutGuide
          columns={2}
          groups={[
            {
              id: "common",
              title: "常用与导航",
              items: [
                { id: "s1", label: "打开或关闭全站搜索", keys: ["⌘", "K"] },
                { id: "s2", label: "帖内查找", keys: ["⌘", "F"] },
                { id: "s3", label: "下一个 / 上一个匹配", keys: ["Enter", "/", "Shift", "Enter"] },
              ],
            },
            {
              id: "compose",
              title: "发帖与聊天",
              items: [
                { id: "c1", label: "发布或发送回复", keys: ["⌘", "Enter"] },
                { id: "c2", label: "发送聊天消息", keys: ["Enter"], description: "Shift+Enter 换行" },
                { id: "c3", label: "关闭当前标签页", keys: ["⌘", "W"] },
              ],
            },
          ]}
        />
      </DemoRow>
    </SectionBlock>
  );
}
