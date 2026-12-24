import React, { useState } from "react";
import {
  LindoAppIconTile,
  LindoCopyAction,
  LindoExpandableSettingRow,
  LindoFloatingGlassBar,
  LindoIconButton,
  LindoListRow,
  LindoMetricStrip,
  LindoPageTopBar,
  LindoRefreshButton,
  LindoReorderableList,
  LindoSectionHeader,
  LindoSettingActionRow,
  LindoSplitPane,
  LindoSwitchSettingRow,
  LindoTabs,
  LindoThemeSwatchPicker,
  type LindoBrandThemeKey,
  type LindoReorderableItem,
} from "@lindo/ui-react";
import { DemoRow, SectionBlock, type PushToastFn } from "./ShowcasePrimitives";

const DEFAULT_REORDER_ITEMS: LindoReorderableItem[] = [
  { id: "home", label: "首页", icon: "Home", locked: true },
  { id: "discover", label: "发现", icon: "Compass" },
  { id: "chat", label: "私聊", icon: "MessageCircle" },
  { id: "apps", label: "微应用", icon: "AppsGrid", hidden: false },
];

export function LayoutSection({
  brandTheme,
  onBrandThemeChange,
  pushToast,
}: {
  brandTheme: LindoBrandThemeKey;
  onBrandThemeChange: (v: LindoBrandThemeKey) => void;
  pushToast: PushToastFn;
}) {
  const [feedTab, setFeedTab] = useState<"latest" | "hot" | "new" | "unread">("latest");
  const [sw2, setSw2] = useState(false);
  const [selectedAppIcon, setSelectedAppIcon] = useState<"amber" | "ceramic">("amber");
  const [reorderItems, setReorderItems] = useState<LindoReorderableItem[]>(DEFAULT_REORDER_ITEMS);

  return (
    <SectionBlock
      id="l3"
      title="L3 · 平铺列表、设置行与导航"
      subtitle="全宽平铺 + 0.5 细分隔、展开式就地设置行、严格白名单毛玻璃胶囊。"
    >
      <DemoRow label="频道 Tabs 与设置折叠行" specId="LD-TABS / LD-SETTING-EXPAND / LD-SETTING-SWITCH">
        <div
          className="overflow-hidden"
          style={{
            border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
            borderRadius: "var(--lindo-radius-sm)",
          }}
        >
          <LindoTabs
            value={feedTab}
            onChange={setFeedTab}
            items={[
              { value: "latest", label: "动态" },
              { value: "hot", label: "热门" },
              { value: "new", label: "新帖", badge: 12 },
              { value: "unread", label: "未读", badge: 4 },
            ]}
          />
          <LindoExpandableSettingRow icon="Palette" title="外观主题色" value={brandTheme} defaultExpanded>
            <LindoThemeSwatchPicker value={brandTheme} onChange={onBrandThemeChange} />
          </LindoExpandableSettingRow>
          <LindoSwitchSettingRow
            icon="ShieldCheck"
            title="强制直连模式"
            description="绕过共享代理 IP 解决站点验证转圈"
            info="开启后优先走直连通道并跳过常规代理出口，仅影响社区接口请求。"
            checked={sw2}
            onChange={setSw2}
          />
          <LindoSettingActionRow
            icon="InfoCircle"
            title="诊断日志与版本信息"
            value="v1.1.77-beta.3"
            onClick={() => pushToast("打开诊断设置")}
            showDivider={false}
          />
        </div>
      </DemoRow>

      <DemoRow
        label="页面顶栏、指标条、可排序导航与图标切换块"
        specId="LD-TOP-BAR / LD-SETTING-ACTION / LD-METRIC-STRIP / LD-REORDER-LIST / LD-APP-ICON-TILE"
      >
        <div className="flex flex-col gap-4">
          <div
            className="overflow-hidden"
            style={{
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoPageTopBar
              onBack={() => pushToast("返回上一页")}
              title="外观与图标设置"
              subtitle="全端共享 LindoPageTopBar 契约"
              trailing={
                <>
                  <LindoCopyAction text="lindo://settings/appearance" icon="Link" />
                  <LindoRefreshButton refreshing={false} onRefresh={() => pushToast("已同步设置")} size="sm" />
                </>
              }
              showDivider={false}
            />
          </div>

          <LindoMetricStrip
            items={[
              { id: "m1", label: "回复", value: 218, icon: "MessageCircle" },
              { id: "m2", label: "浏览", value: "8.9k", icon: "Eye" },
              { id: "m3", label: "参与用户", value: 64, icon: "User" },
              { id: "m4", label: "获赞", value: 312, icon: "Heart" },
            ]}
          />

          <div className="grid grid-cols-1 md:grid-cols-2 gap-4 items-start">
            <LindoReorderableList
              items={reorderItems}
              onReorder={(ids) =>
                setReorderItems((prev) => ids.map((id) => prev.find((p) => p.id === id)!).filter(Boolean))
              }
              onToggleVisibility={(id) =>
                setReorderItems((prev) => prev.map((p) => (p.id === id ? { ...p, hidden: !p.hidden } : p)))
              }
              onReset={() => setReorderItems(DEFAULT_REORDER_ITEMS)}
            />

            <div className="flex flex-wrap items-center gap-2" role="radiogroup" aria-label="应用图标">
              <LindoAppIconTile
                brandVariant="amber"
                label="朝阳琥珀"
                subtitle="深色默认"
                badge="默认"
                selected={selectedAppIcon === "amber"}
                onClick={() => setSelectedAppIcon("amber")}
              />
              <LindoAppIconTile
                brandVariant="ceramic"
                label="曦白琉璃"
                subtitle="浅色默认"
                selected={selectedAppIcon === "ceramic"}
                onClick={() => setSelectedAppIcon("ceramic")}
              />
            </div>
          </div>
        </div>
      </DemoRow>

      <DemoRow label="桌面分栏布局 & 毛玻璃白名单胶囊" specId="LD-SPLIT / LD-GLASS-BAR">
        <div className="flex flex-col gap-3">
          <div
            className="h-[180px] overflow-hidden"
            style={{
              border: "var(--lindo-hairline-width) solid var(--lindo-hairline)",
              borderRadius: "var(--lindo-radius-sm)",
            }}
          >
            <LindoSplitPane
              listWidth={240}
              list={
                <div>
                  <LindoSectionHeader title="固定帖子" />
                  <LindoListRow selected onClick={() => {}}>
                    <span className="lindo-text-sub truncate block">Lindo 设计系统规范 v1</span>
                  </LindoListRow>
                  <LindoListRow unread onClick={() => {}}>
                    <span className="lindo-text-sub truncate block">HarmonyOS NEXT 内测进度</span>
                  </LindoListRow>
                </div>
              }
              detail={
                <div className="p-4 flex flex-col gap-1.5">
                  <span className="lindo-text-heading">详情阅读区（零 transform 裁剪陷阱）</span>
                  <span className="lindo-text-sub" style={{ color: "var(--lindo-ink-secondary)" }}>
                    分栏容器绝不残留永久 transform / contain，保证内部 Portal 弹层与划词浮条定位准确。
                  </span>
                </div>
              }
            />
          </div>
          <div className="flex items-center gap-3">
            <LindoFloatingGlassBar ariaLabel="悬浮导航示例">
              <LindoIconButton icon="HomeSelected" label="首页" active />
              <LindoIconButton icon="Compass" label="发现" />
              <LindoIconButton icon="Plus" label="发布" />
              <LindoIconButton icon="Bell" label="消息" />
              <LindoIconButton icon="User" label="我的" />
            </LindoFloatingGlassBar>
            <span className="lindo-text-caption" style={{ color: "var(--lindo-ink-tertiary)" }}>
              切到「极简轻量」模式时自动退化为实色
            </span>
          </div>
        </div>
      </DemoRow>
    </SectionBlock>
  );
}
