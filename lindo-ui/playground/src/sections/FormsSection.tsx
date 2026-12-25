import React, { useMemo, useState } from "react";
import {
  LINDO_TYPOGRAPHY,
  LindoCheckbox,
  LindoDatePicker,
  LindoDiscreteSlider,
  LindoFormatToolbar,
  LindoInput,
  LindoRadioGroup,
  LindoSearchInput,
  LindoSegmentedControl,
  LindoSelect,
  LindoSwitch,
  LindoTextArea,
} from "@lindo/ui-react";
import { DemoRow, SectionBlock, type PushToastFn } from "./ShowcasePrimitives";

export function FormsSection({
  fontScale,
  onCommitFontScale,
  searchQuery,
  onSearchQueryChange,
  exportScope,
  onExportScopeChange,
  pushToast,
}: {
  fontScale: number;
  onCommitFontScale: (v: number) => void;
  searchQuery: string;
  onSearchQueryChange: (v: string) => void;
  exportScope: "op" | "op_all" | "loaded";
  onExportScopeChange: (v: "op" | "op_all" | "loaded") => void;
  pushToast: PushToastFn;
}) {
  const [inputVal, setInputVal] = useState("");
  const [areaVal, setAreaVal] = useState("以阅读为中心，用排版建立层级，用轻分隔组织内容。");
  const [sw1, setSw1] = useState(true);
  const [cb1, setCb1] = useState(true);
  const [cb2, setCb2] = useState(false);
  const [segVal, setSegVal] = useState<"all" | "users">("all");
  const [radioShowDesc, setRadioShowDesc] = useState(false);
  const [radioIndicator, setRadioIndicator] = useState<"radio" | "check">("radio");
  const [selectVal, setSelectVal] = useState<"latest" | "hot" | "unread">("latest");
  const [dateVal, setDateVal] = useState("2026-12-24");
  const [rangeStart, setRangeStart] = useState("2026-12-17");
  const [rangeEnd, setRangeEnd] = useState("2026-12-24");
  const [reminderTime, setReminderTime] = useState("09:30");
  const [activeFormats, setActiveFormats] = useState<string[]>(["bold"]);
  const [toolbarLayout, setToolbarLayout] = useState<"scroll-row" | "two-row">("scroll-row");
  const [diagHours, setDiagHours] = useState<"1h" | "6h" | "24h" | "all">("24h");

  const fontSteps = useMemo(
    () => LINDO_TYPOGRAPHY.fontScalePresets.map((p) => ({ value: p.scale, label: p.label })),
    []
  );

  return (
    <SectionBlock
      id="l2"
      title="表单与选择"
      count={12}
      subtitle="IME 组字态防误触、自定义复选与开关、平铺互斥单选组与主题化选择器。"
    >
      <DemoRow
        label="输入框、搜索框与多行文本"
        specId="LD-INPUT / LD-SEARCH-INPUT / LD-TEXTAREA"
        keywords="LindoInput LindoSearchInput LindoTextArea input search textarea ime"
        span="full"
      >
        <div className="grid grid-cols-1 md:grid-cols-2 gap-3.5">
          <LindoInput
            label="话题标题（回车提交带 IME 防护）"
            placeholder="请输入标题…"
            value={inputVal}
            onChange={(e) => setInputVal(e.target.value)}
            clearable
            onClear={() => setInputVal("")}
            onSubmitEnter={(v) => pushToast(`已提交：${v || "(空)"}`)}
            helperText="输入中文选词敲回车不会误触提交"
          />
          <LindoSearchInput
            label="快速搜索"
            value={searchQuery}
            onChange={(e) => onSearchQueryChange(e.target.value)}
            onClear={() => onSearchQueryChange("")}
            shortcutHint="⌘K"
          />
        </div>
        <div className="mt-3.5">
          <LindoTextArea
            label="快捷回复"
            rows={3}
            value={areaVal}
            onChange={(e) => setAreaVal(e.target.value)}
            maxLength={280}
            showCount
            helperText="按 ⌘/Ctrl + Enter 快捷发送"
            onQuickSubmit={() => pushToast("快捷回复已发送", "success")}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="开关、复选框与分段控制"
        specId="LD-SWITCH / LD-CHECKBOX / LD-SEGMENT"
        keywords="LindoSwitch LindoCheckbox LindoSegmentedControl toggle segment"
        note="替代原生表单控件，支持紧凑与网格分段"
        span="half"
      >
        <div className="flex flex-col gap-3.5">
          <div className="flex flex-wrap items-center gap-4">
            <LindoSwitch checked={sw1} onChange={setSw1} label="强制直连" showLabel />
            <LindoSegmentedControl
              value={segVal}
              onChange={setSegVal}
              options={[
                { value: "all", label: "综合" },
                { value: "users", label: "用户" },
              ]}
            />
          </div>
          <div className="flex flex-col gap-2">
            <LindoCheckbox checked={cb2} onChange={setCb2} label="下次打开直接看帖（无说明自动居中）" />
            <LindoCheckbox
              checked={cb1}
              onChange={setCb1}
              label="含说明复选框"
              description="带副文案时自动顶对齐首行"
            />
          </div>
          <div className="max-w-[360px]">
            <LindoSegmentedControl
              layout="grid"
              columns={4}
              size="sm"
              ariaLabel="诊断日志时间范围"
              value={diagHours}
              onChange={setDiagHours}
              options={[
                { value: "1h", label: "1 小时" },
                { value: "6h", label: "6 小时" },
                { value: "24h", label: "24 小时" },
                { value: "all", label: "全部" },
              ]}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="纯配置式编辑器格式工具栏"
        specId="LD-FORMAT-TOOLBAR"
        keywords="LindoFormatToolbar toolbar markdown bold italic editor"
        note="统一发帖器与聊天工具栏，onMouseDown 保护选区"
        span="half"
      >
        <div className="flex flex-col gap-3">
          <div className="flex items-center gap-2">
            <LindoSegmentedControl
              size="sm"
              ariaLabel="工具栏布局"
              value={toolbarLayout}
              onChange={setToolbarLayout}
              options={[
                { value: "scroll-row", label: "单行横滑" },
                { value: "two-row", label: "双行分组" },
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
            <LindoFormatToolbar
              layout={toolbarLayout}
              activeIds={activeFormats}
              canUndo
              onUndo={() => pushToast("撤销一步")}
              canRedo
              onRedo={() => pushToast("重做一步")}
              onAction={(id) => {
                setActiveFormats((prev) =>
                  prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]
                );
                pushToast(`格式动作：${id}`);
              }}
              items={[
                { id: "bold", label: "加粗", icon: "Bold", shortcut: "⌘B", row: 1 },
                { id: "italic", label: "斜体", icon: "Italic", shortcut: "⌘I", row: 1 },
                { id: "quote", label: "引用", icon: "Quote", row: 1, dividerAfter: true },
                { id: "code", label: "代码", icon: "Code", row: 1 },
                { id: "link", label: "链接", icon: "Link", row: 2 },
                { id: "list", label: "无序列表", icon: "ListBullet", row: 2 },
                { id: "image", label: "上传图片", icon: "Image", row: 2 },
              ]}
            />
          </div>
        </div>
      </DemoRow>

      <DemoRow
        label="平铺互斥单选组"
        specId="LD-RADIO-GROUP"
        keywords="LindoRadioGroup radio check single select"
        note="支持无说明垂直居中与单选圈 / 右勾选两种形态"
        span="half"
      >
        <div className="flex flex-wrap items-center gap-3 mb-3">
          <LindoSwitch size="sm" checked={radioShowDesc} onChange={setRadioShowDesc} label="显示底部说明" showLabel />
          <LindoSegmentedControl
            size="sm"
            ariaLabel="指示器样式"
            value={radioIndicator}
            onChange={setRadioIndicator}
            options={[
              { value: "radio", label: "单选圈" },
              { value: "check", label: "右侧勾选" },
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
          <LindoRadioGroup
            value={exportScope}
            onChange={onExportScopeChange}
            indicator={radioIndicator}
            options={[
              {
                value: "op",
                label: "仅主帖 (#1)",
                description: radioShowDesc ? "适合归档教程、技术笔记或分享帖" : undefined,
              },
              {
                value: "op_all",
                label: "已加载的楼主楼层 (5 层)",
                description: radioShowDesc ? "仅使用当前已加载内容，避免额外请求" : undefined,
              },
              {
                value: "loaded",
                label: "已加载的全部楼层 (19 层)",
                description: radioShowDesc ? "导出当前已浏览的完整讨论串" : undefined,
              },
            ]}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="五档字号离散滑块"
        specId="LD-SLIDER"
        keywords="LindoDiscreteSlider slider font scale"
        note="局部预览 → 松手全局生效，拖动不抖动"
        span="half"
      >
        <div className="flex flex-col gap-2">
          <LindoDiscreteSlider
            steps={fontSteps}
            value={fontScale}
            startLabel="A-"
            endLabel="A+"
            showTicks
            onCommit={(v) => {
              onCommitFontScale(v);
              pushToast(`全局阅读字号已切换为 ${v}x`);
            }}
            previewContent={(v) => (
              <div
                className="px-3.5 py-2.5"
                style={{
                  backgroundColor: "var(--lindo-subtle-surface)",
                  borderRadius: "var(--lindo-radius-sm)",
                  fontSize: `${Math.round(15 * v)}px`,
                  lineHeight: 1.6,
                }}
              >
                预览示例（{v}x）：松手后自动应用到整个界面，拖动时绝不跳动。
              </div>
            )}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="主题化下拉选择 & 日期选择器"
        specId="LD-SELECT / LD-DATE / LD-THEME-SWATCH"
        keywords="LindoSelect LindoDatePicker LindoThemeSwatchPicker select dropdown calendar date range"
        span="full"
      >
        <div className="flex flex-wrap items-start gap-6">
          <LindoSelect
            label="默认排序"
            value={selectVal}
            onChange={setSelectVal}
            options={[
              { value: "latest", label: "最新动态", description: "按最后回复时间排序" },
              { value: "hot", label: "今日热门", description: "按社区活跃度排序" },
              { value: "unread", label: "未读优先", description: "优先展示未读追踪话题" },
            ]}
          />
          <LindoDatePicker
            label="书签提醒日期与时间（含 ±1 天步进）"
            value={dateVal}
            onChange={setDateVal}
            includeTime
            timeValue={reminderTime}
            onTimeChange={setReminderTime}
            showDayStepper
            presets={[
              { label: "今天", value: "2026-12-24" },
              { label: "近 7 天", value: "2026-12-17" },
              { label: "近 30 天", value: "2026-11-24" },
            ]}
          />
          <LindoDatePicker
            mode="range"
            label="自定义时间区间"
            value={rangeStart}
            endValue={rangeEnd}
            onChange={setRangeStart}
            onRangeChange={(s, e) => {
              setRangeStart(s);
              setRangeEnd(e);
            }}
            showDayStepper
          />
        </div>
      </DemoRow>
    </SectionBlock>
  );
}
