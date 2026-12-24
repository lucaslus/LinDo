import React, { useMemo, useState } from "react";
import {
  LINDO_TYPOGRAPHY,
  LindoCheckbox,
  LindoDatePicker,
  LindoDiscreteSlider,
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
  const [previewScale, setPreviewScale] = useState<number>(fontScale);
  const [selectVal, setSelectVal] = useState<"latest" | "hot" | "unread">("latest");
  const [dateVal, setDateVal] = useState("2026-12-24");

  const fontSteps = useMemo(
    () => LINDO_TYPOGRAPHY.fontScalePresets.map((p) => ({ value: p.scale, label: p.label })),
    []
  );

  return (
    <SectionBlock
      id="l2"
      title="L2 · 表单与选择控件"
      subtitle="IME 组字态防误触、消灭原生丑陋 Checkbox、弹窗互斥单选用平铺 RadioGroup 彻底取代套娃卡片。"
    >
      <DemoRow label="输入框、搜索框与多行文本" specId="LD-INPUT / LD-SEARCH-INPUT / LD-TEXTAREA">
        <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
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
        <div className="mt-3">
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

      <DemoRow label="开关、自定义复选框与分段控制" specId="LD-SWITCH / LD-CHECKBOX / LD-SEGMENT">
        <div className="flex flex-wrap items-center gap-5">
          <LindoSwitch checked={sw1} onChange={setSw1} label="强制直连" showLabel />
          <LindoCheckbox checked={cb2} onChange={setCb2} label="下次打开直接看帖（无说明自动居中）" />
          <LindoCheckbox
            checked={cb1}
            onChange={setCb1}
            label="含说明复选框"
            description="带副文案时自动顶对齐首行"
          />
          <LindoSegmentedControl
            value={segVal}
            onChange={setSegVal}
            options={[
              { value: "all", label: "综合" },
              { value: "users", label: "用户" },
            ]}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="平铺互斥单选组（说明选填：缺省自动垂直居中）"
        specId="LD-RADIO-GROUP"
        note="可切换无说明/含说明与单选圈/右勾选两种形态"
      >
        <div className="flex flex-wrap items-center gap-3 mb-2.5">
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

      <DemoRow label="五档字号离散滑块（局部预览 → 松手生效）" specId="LD-SLIDER">
        <div className="max-w-[460px] flex flex-col gap-2">
          <LindoDiscreteSlider
            steps={fontSteps}
            value={fontScale}
            onPreviewChange={setPreviewScale}
            onCommit={(v) => {
              setPreviewScale(v);
              onCommitFontScale(v);
              pushToast(`全局阅读字号已切换为 ${v}x`);
            }}
          />
          <div
            className="px-3 py-2"
            style={{
              backgroundColor: "var(--lindo-subtle-surface)",
              borderRadius: "var(--lindo-radius-sm)",
              fontSize: `${Math.round(15 * previewScale)}px`,
              lineHeight: 1.6,
            }}
          >
            预览示例（{previewScale}x）：松手后自动应用到整个界面，拖动时绝不跳动。
          </div>
        </div>
      </DemoRow>

      <DemoRow label="主题化下拉选择 & 日期选择器" specId="LD-SELECT / LD-DATE">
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
            label="筛选起始日期"
            value={dateVal}
            onChange={setDateVal}
            presets={[
              { label: "今天", value: "2026-12-24" },
              { label: "近 7 天", value: "2026-12-17" },
              { label: "近 30 天", value: "2026-11-24" },
            ]}
          />
        </div>
      </DemoRow>
    </SectionBlock>
  );
}
