import React, { useEffect, useState } from "react";
import {
  LindoAccordion,
  LindoButton,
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
  LindoTocPanel,
  LindoTypographyPanel,
  LindoUploadStatusBar,
  type LindoOpenTabItem,
  type LindoReaderFontFamily,
  type LindoReaderPaperTheme,
  type LindoReaderWidth,
} from "@lindo/ui-react";
import { DemoRow, SectionBlock, type PushToastFn } from "./ShowcasePrimitives";

const SAMPLE_TABS: readonly LindoOpenTabItem[] = [
  { id: "home", title: "最新话题", icon: "Home", pinned: true },
  { id: "topic-1", title: "Lindo UI 四端统一组件体系", subtitle: "开发调优", unread: true },
  { id: "topic-2", title: "HarmonyOS NEXT 适配进度", subtitle: "原生架构" },
  { id: "topic-3", title: "ECH 直连网络排障笔记" },
];

export default function Wave2PatternsSection({
  pushToast,
  onMounted,
}: {
  pushToast: PushToastFn;
  onMounted?: () => void;
}): React.ReactElement {
  useEffect(() => {
    onMounted?.();
  }, [onMounted]);

  // Floor scrubber
  const [floor, setFloor] = useState(28);

  // Open tabs
  const [tabs, setTabs] = useState<readonly LindoOpenTabItem[]>(SAMPLE_TABS);
  const [activeTab, setActiveTab] = useState("topic-1");

  // Poll
  const [pollSelected, setPollSelected] = useState<string[]>(["desktop"]);
  const [pollVoted, setPollVoted] = useState(false);
  const [pollShowResults, setPollShowResults] = useState(false);

  // Chat
  const [chatText, setChatText] = useState("");
  const [chatReply, setChatReply] = useState<{ authorName: string; excerpt: string } | undefined>({
    authorName: "Neo",
    excerpt: "阅读增强与聊天频道的 16 个高频组件已四端统一契约",
  });
  const [chatToolsOpen, setChatToolsOpen] = useState(false);

  // New items pill
  const [pillVisible, setPillVisible] = useState(true);

  // Tag multi-input
  const [tags, setTags] = useState<string[]>(["AI", "开源"]);

  // Typography panel
  const [fontFamily, setFontFamily] = useState<LindoReaderFontFamily>("system");
  const [fontStep, setFontStep] = useState(2);
  const [readingWidth, setReadingWidth] = useState<LindoReaderWidth>("standard");
  const [paperTheme, setPaperTheme] = useState<LindoReaderPaperTheme>("theme");

  // TOC panel
  const [activeToc, setActiveToc] = useState("sec-2");

  // Revision diff
  const [revVersion, setRevVersion] = useState(2);

  // Suggestion strip
  const [activeSug, setActiveSug] = useState(0);

  return (
    <SectionBlock
      id="reading-chat"
      title="阅读增强与聊天"
      count={16}
      subtitle="楼层时间轴、多标签栏、投票、楼内引用、聊天对话、表情与标签输入、排版目录、编辑对比、表格与手风琴。"
    >
      <DemoRow
        label="多标签栏"
        specId="LD-OPEN-TABS"
        keywords="LindoOpenTabsBar tabs open tabs multi tab close"
        note="兄弟选择/关闭按钮 · 滚轮横滚 · ⌘/Ctrl+W 安全关闭"
        span="full"
      >
        <div className="flex flex-col gap-2.5">
          <LindoOpenTabsBar
            items={tabs}
            activeId={activeTab}
            draggableRegion
            onSelect={setActiveTab}
            onClose={(id) => {
              const next = tabs.filter((t) => t.id !== id);
              setTabs(next);
              if (activeTab === id && next[0]) setActiveTab(next[0].id);
              pushToast(`已关闭标签 ${id}`);
            }}
            onCloseAll={() => {
              setTabs(SAMPLE_TABS.filter((t) => t.pinned));
              setActiveTab("home");
              pushToast("已关闭全部可关闭标签");
            }}
          />
          {tabs.length < SAMPLE_TABS.length && (
            <div>
              <LindoButton
                size="sm"
                variant="tonal"
                onClick={() => {
                  setTabs(SAMPLE_TABS);
                  setActiveTab("topic-1");
                }}
              >
                恢复示例标签
              </LindoButton>
            </div>
          )}
        </div>
      </DemoRow>

      <DemoRow
        label="楼层时间轴 + 3 段跳转胶囊"
        specId="LD-FLOOR-SCRUBBER"
        keywords="LindoFloorScrubberRail floor scrubber timeline pill jump"
        note="右侧沉浸贴边轨道 · [↑ | 当前/总楼 | ↓] 玻璃胶囊"
        span="full"
        stageSurface="recessed"
      >
        <div
          className="relative flex items-center justify-between gap-4 p-4 min-h-[244px]"
          style={{
            backgroundColor: "var(--lindo-card-surface)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-sm)",
          }}
        >
          <div className="flex flex-col gap-2.5 flex-1 min-w-0 pr-4">
            <span className="lindo-text-sub font-semibold" style={{ color: "var(--lindo-ink-primary)" }}>
              模拟长帖阅读区（当前 #{floor} / 128 楼）
            </span>
            <p className="m-0 lindo-text-meta leading-relaxed" style={{ color: "var(--lindo-ink-secondary)" }}>
              拖拽右侧垂直时间轴或在底部三段式悬浮玻璃胶囊点击 ↑ / ↓，可实时跳转首页楼层与最新楼层。
            </p>
            <div className="pt-2">
              <LindoFloorScrubberRail
                variant="pill"
                lightweightFlat
                currentFloor={floor}
                totalFloors={128}
                onJumpToFloor={setFloor}
                onPillClick={() => pushToast("极简扁平 3 段楼层胶囊")}
              />
            </div>
          </div>
          <div className="shrink-0 self-stretch flex items-center">
            <LindoFloorScrubberRail
              currentFloor={floor}
              totalFloors={128}
              startDateLabel="2026-10"
              endDateLabel="刚刚"
              currentDateLabel="12月25日"
              onJumpToFloor={(f) => {
                setFloor(f);
                pushToast(`已跳转至第 #${f} 楼`);
              }}
              onPillClick={() => pushToast(`当前第 #${floor} / 128 楼`)}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="自适应楼层顶栏"
        specId="LD-POST-HEADER"
        keywords="LindoPostHeaderLine post header author floor op"
        note="窄屏自动折行 · 头衔与编辑记录兄弟按钮"
        span="half"
      >
        <LindoPostHeaderLine
          authorName="Lucas"
          authorUsername="jedilus"
          isOp
          titleTag="破界者"
          floorNumber={42}
          timestamp="5 分钟前"
          edited
          onAuthorClick={() => pushToast("打开作者资料卡 @jedilus")}
          onInspectRevisions={() => pushToast("查看 #42 楼编辑记录")}
        />
      </DemoRow>

      <DemoRow
        label="新帖 / 新回复悬浮胶囊"
        specId="LD-NEW-ITEMS-PILL"
        keywords="LindoNewItemsPill pill unread new replies floating"
        note="单行不换行 · 实底高对比无毛玻璃"
        span="half"
        stageSurface="recessed"
      >
        <div className="flex flex-wrap items-center gap-3">
          {pillVisible ? (
            <LindoNewItemsPill
              visible
              label="有新回复"
              count={14}
              direction="down"
              bottomClearance={8}
              onClick={() => pushToast("平滑滚动查看 14 条新回复", "success")}
              onDismiss={() => setPillVisible(false)}
            />
          ) : (
            <LindoButton size="sm" variant="tonal" onClick={() => setPillVisible(true)}>
              重新显示新回复胶囊
            </LindoButton>
          )}
          <LindoNewItemsPill
            visible
            label="回到顶部查看新话题"
            count={128}
            direction="up"
            tone="neutral"
            onClick={() => pushToast("已加载最新话题")}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="楼内可折叠引用"
        specId="LD-INLINE-QUOTE"
        keywords="LindoInlineQuoteCard quote inline collapse"
        note="2.5px 左侧色条 · 展开与跳转原楼严格兄弟按钮"
        span="full"
      >
        <LindoInlineQuoteCard
          authorName="Lucas"
          authorUsername="jedilus"
          isOp
          floorNumber={1}
          excerpt="所有跨端策略单轨沉淀在 SSOT 契约里，前端与原生客户端严格共用一致的状态机与语义 Token。"
          fullContent="所有跨端策略单轨沉淀在 SSOT 契约里，前端与原生客户端严格共用一致的状态机与语义 Token。展开后可以查看完整引用上下文，同时右侧可一键平滑滚动回 #1 原楼层。"
          onJumpToSource={() => pushToast("平滑跳转回 #1 原楼层")}
        />
      </DemoRow>

      <DemoRow
        label="社区投票卡片"
        specId="LD-POLL-CARD"
        keywords="LindoPollCard poll vote options results"
        note="复用进度条 · 单/多选上限校验 · 结果切换"
        span="half"
        stageSurface="recessed"
      >
        <LindoPollCard
          title="下一阶段优先深化的场景是？"
          multiple
          minSelections={1}
          maxSelections={2}
          selectedIds={pollSelected}
          hasVoted={pollVoted}
          showResults={pollShowResults}
          totalVotes={240}
          options={[
            { id: "desktop", label: "桌面端双栏与多标签工作台", votes: 118 },
            { id: "mobile", label: "移动端手势与离线阅读", votes: 76 },
            { id: "chat", label: "实时聊天频道与私信体验", votes: 46 },
          ]}
          onToggleOption={(id) =>
            setPollSelected((prev) => (prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]))
          }
          onToggleResults={() => setPollShowResults((v) => !v)}
          onSubmitVote={() => {
            setPollVoted(true);
            pushToast("投票提交成功", "success");
          }}
          onRevokeVote={() => {
            setPollVoted(false);
            pushToast("已撤销投票");
          }}
        />
      </DemoRow>

      <DemoRow
        label="编辑历史差异对比"
        specId="LD-REVISION-DIFF"
        keywords="LindoRevisionDiffView diff revision history ins del"
        note="结构化安全 <ins>/<del> 渲染，零危险 HTML 注入"
        span="half"
        stageSurface="recessed"
      >
        <LindoRevisionDiffView
          currentVersion={revVersion}
          totalVersions={3}
          authorName="Lucas"
          timestamp="2026-12-25 14:30"
          editReason={revVersion === 2 ? "修正 B-4 树摇说明" : revVersion === 3 ? "补充移动端触控热区标准" : "初稿发布"}
          titleDiff={[
            { kind: "unchanged", text: "Lindo UI " },
            { kind: "removed", text: "v0.2" },
            { kind: "added", text: "v0.4" },
            { kind: "unchanged", text: " 跨端组件契约" },
          ]}
          bodyDiff={[
            { kind: "unchanged", text: "本次版本完善 " },
            { kind: "removed", text: "6 个基础组件" },
            { kind: "added", text: "99 个四端原生统一契约组件" },
            { kind: "unchanged", text: "，并在四端保持 100% 命名与无障碍语义一致。" },
          ]}
          onVersionChange={setRevVersion}
        />
      </DemoRow>

      <DemoRow
        label="聊天对话气泡 & 聊天输入栏"
        specId="LD-CHAT-BUBBLE / LD-CHAT-COMPOSER"
        keywords="LindoChatBubble LindoChatComposerBar chat message bubble reply"
        note="日期分隔线 · 引用跳转 · 失败重试 · IME 安全回车发送"
        span="full"
        stageSurface="recessed"
      >
        <div
          className="flex flex-col overflow-hidden"
          style={{
            borderRadius: "var(--lindo-radius-sm)",
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            backgroundColor: "var(--lindo-card-surface)",
          }}
        >
          <div className="p-3.5 flex flex-col">
            <LindoChatBubble
              senderName="Neo"
              timestamp="14:18"
              dateSeparator="今天"
              onReply={() => setChatReply({ authorName: "Neo", excerpt: "阅读增强与聊天频道的 16 个高频组件已四端统一契约" })}
            >
              阅读增强与聊天频道的 16 个高频组件已四端统一契约，欢迎体验！
            </LindoChatBubble>
            <LindoChatBubble
              senderName="Neo"
              groupedWithPrevious
              onReply={() => setChatReply({ authorName: "Neo", excerpt: "并且 45 个固定图标组件全部通过 B-4 Tree-Shake 校验" })}
            >
              并且 45 个固定图标组件全部通过 B-4 Tree-Shake 校验。
            </LindoChatBubble>
            <LindoChatBubble
              isOwn
              timestamp="14:20"
              status="failed"
              replyPreview={{
                authorName: "Neo",
                excerpt: "阅读增强与聊天频道的 16 个高频组件已四端统一契约",
                onJump: () => pushToast("跳转至被引用消息"),
              }}
              onRetry={() => pushToast("正在重发消息…", "success")}
            >
              收到，我马上在 Playground 里逐一核对交互细节。
            </LindoChatBubble>
          </div>
          <LindoChatComposerBar
            value={chatText}
            onChange={setChatText}
            replyPreview={chatReply}
            onCancelReply={() => setChatReply(undefined)}
            toolsOpen={chatToolsOpen}
            onToggleTools={() => setChatToolsOpen((v) => !v)}
            toolsSlot={
              <div className="flex items-center gap-2 p-2 lindo-text-caption" style={{ color: "var(--lindo-ink-secondary)" }}>
                <span>可扩展聊天工具槽（图片 / 表情 / 代码块）</span>
              </div>
            }
            uploadStatusSlot={
              <LindoUploadStatusBar status="uploading" fileName="architecture-diagram.png" progress={0.68} />
            }
            onSend={() => {
              pushToast(`发送消息：${chatText}`, "success");
              setChatText("");
            }}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="表情选择器、多标签输入与建议条"
        specId="LD-EMOJI-PICKER / LD-TAG-MULTI-INPUT / LD-SUGGESTION-STRIP"
        keywords="LindoEmojiPicker LindoTagMultiInput LindoSuggestionStrip emoji tag mention"
        note="IME 防抖搜索 · 标签去重与退格删除 · @提及/命令建议"
        span="full"
        stageSurface="recessed"
      >
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          <LindoEmojiPicker
            columns={6}
            recentItems={[
              { id: "r1", code: "thumbsup", label: "赞", unicode: "👍" },
              { id: "r2", code: "rocket", label: "火箭", unicode: "🚀" },
            ]}
            groups={[
              {
                id: "classic",
                label: "常用",
                items: [
                  { id: "e1", code: "smile", label: "微笑", unicode: "😄", keywords: ["happy"] },
                  { id: "e2", code: "fire", label: "火热", unicode: "🔥", keywords: ["hot"] },
                  { id: "e3", code: "sparkles", label: "闪耀", unicode: "✨", keywords: ["star"] },
                  { id: "e4", code: "tada", label: "庆祝", unicode: "🎉", keywords: ["party"] },
                  { id: "e5", code: "thinking", label: "思考", unicode: "🤔", keywords: ["hmm"] },
                  { id: "e6", code: "heart", label: "点赞", unicode: "❤️", keywords: ["like"] },
                ],
              },
            ]}
            onSelect={(item) => pushToast(`已选表情 ${item.unicode ?? `:${item.code}:`}`)}
          />

          <div className="flex flex-col gap-4">
            <LindoTagMultiInput
              label="主题标签"
              tags={tags}
              onChange={setTags}
              suggestions={["AI", "开源", "鸿蒙", "Rust", "设计系统"]}
              helperText="回车或逗号添加，空输入按退格键删除最后一个标签"
            />

            <LindoSuggestionStrip
              open
              presentation="strip"
              activeIndex={activeSug}
              onActiveIndexChange={setActiveSug}
              items={[
                { id: "m1", label: "@jedilus", secondary: "楼主", kind: "mention" },
                { id: "m2", label: ":rocket:", secondary: "加速", kind: "emoji" },
                { id: "m3", label: "/poll", secondary: "插入投票", kind: "command" },
              ]}
              onSelect={(item) => pushToast(`插入建议 ${item.label}`)}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="阅读排版面板 & 章节目录大纲"
        specId="LD-TYPOGRAPHY-PANEL / LD-TOC-PANEL"
        keywords="LindoTypographyPanel LindoTocPanel typography reader font paper toc outline"
        note="SSOT 护眼暖纸色块 · H1–H4 层级缩进"
        span="full"
        stageSurface="recessed"
      >
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          <LindoTypographyPanel
            fontFamily={fontFamily}
            onFontFamilyChange={setFontFamily}
            fontStep={fontStep}
            onFontStepChange={setFontStep}
            readingWidth={readingWidth}
            onReadingWidthChange={setReadingWidth}
            paperTheme={paperTheme}
            onPaperThemeChange={setPaperTheme}
            onReset={() => {
              setFontFamily("system");
              setFontStep(2);
              setReadingWidth("standard");
              setPaperTheme("theme");
              pushToast("已恢复默认阅读排版");
            }}
          />

          <LindoTocPanel
            activeId={activeToc}
            headings={[
              { id: "sec-1", text: "一、Lindo UI 单轨架构原则", level: 1, floorNumber: 1 },
              { id: "sec-2", text: "1.1 四端 Token 自动编译", level: 2, floorNumber: 1 },
              { id: "sec-3", text: "1.2 B-4 图标零全量 Tree-Shake", level: 2, floorNumber: 4 },
              { id: "sec-4", text: "1.2.1 Vite 实包回归校验", level: 3, floorNumber: 6 },
              { id: "sec-5", text: "二、全端覆盖清单", level: 1, floorNumber: 12 },
            ]}
            onSelect={(h) => {
              setActiveToc(h.id);
              pushToast(`定位章节：${h.text}`);
            }}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="结构化表格 & 平铺手风琴"
        specId="LD-DATA-TABLE / LD-ACCORDION"
        keywords="LindoDataTable LindoAccordion table accordion collapse faq"
        note="0.5px 网格细线 + tabular-nums · 零卡片套娃"
        span="full"
      >
        <div className="flex flex-col gap-4">
          <LindoDataTable
            caption="Lindo UI 四端组件体系概览"
            striped
            columns={[
              { key: "layer", header: "组件分区", minWidth: 130 },
              { key: "base", header: "基础核心", align: "end", minWidth: 92 },
              { key: "extended", header: "场景扩展", align: "end", minWidth: 92 },
              { key: "total", header: "合计", align: "end", minWidth: 80 },
            ]}
            rows={[
              { id: "r1", cells: ["底座与基础原子", "19", "0", "19"] },
              { id: "r2", cells: ["表单与列表导航", "26", "+13", "39"] },
              { id: "r3", cells: ["弹层状态与社区阅读", "23", "+18", "41"] },
            ]}
          />

          <div
            className="overflow-hidden"
            style={{
              borderRadius: "var(--lindo-radius-sm)",
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            }}
          >
            <LindoAccordion
              defaultExpandedKeys={["faq-1"]}
              items={[
                {
                  key: "faq-1",
                  title: "验证中心为什么不能使用红色提示？",
                  badgeText: "设计红线",
                  summaryText: "Verify-Never-Red 原则确保 Cloudflare 人机验证在全部 7 套品牌色（含 IDEAL_RED）下均保持中性低焦虑氛围，不误导用户以为账号异常。",
                },
                {
                  key: "faq-2",
                  title: "极简轻量模式（lightweight）有哪些自动降级？",
                  subtitle: "直角、零毛玻璃、无发光头衔",
                  summaryText: "自动将所有容器与胶囊圆角归零、关闭 LindoFloatingGlassBar 模糊特效，并收敛全息与金色头衔为中性排版色。",
                },
              ]}
            />
          </div>
        </div>
      </DemoRow>
    </SectionBlock>
  );
}
