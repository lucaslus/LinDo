# PC-Only Features Registry (`desktop-tauri`)

本清单是 **Lindo PC 端（`desktop-tauri`：macOS / Windows / Linux）独占功能**的唯一事实来源（SSOT）。

> **为什么需要这份清单？**
> Lindo 默认实行 **三端一等对齐**（Desktop Tauri + Android Compose + HarmonyOS NEXT，见 `AGENTS.md §6`）。
> 只有**天然属于桌面操作系统形态**（多窗口/多标签、键盘快捷键、系统托盘/菜单栏、窗口控制按钮、桌面外部浏览器进程调用、桌面原生打印等）的能力才允许作为 **PC 独占功能**存在；任何通用社区功能、搜索/排序/阅读/个人页业务能力或网络/CF/登录规则，**严禁**借“只改了 PC”之名悄悄制造三端功能分裂。

---

## 1. 准入条件与隔离边界

新功能或外部 PR 申请作为 **PC 独占（PC-Only）** 合并前，必须同时满足以下全部条件：

1. **形态合理性**：功能明确依赖桌面键鼠、大屏多标签或桌面 OS 能力（Android / HarmonyOS / iOS 上不存在对应交互形态或明显不适用）。
2. **目录与模块隔离**：
   - **独立新增的 PC 独占前端功能**（UI / Hook / 工具模块）优先放入 **`desktop-tauri/src/features/pc-only/`**；
   - **独立新增的 PC 独占 Rust/Tauri 系统命令**（如桌面外部浏览器检测、系统级剪贴板监听、桌面窗口/托盘扩展）优先放入 **`desktop-tauri/src-tauri/src/pc_only/`**；
   - 如需挂接到共享桌面页面（如 `App.tsx`、`SideRail.tsx`、`TopicReaderPane.tsx`），挂载点保持最薄胶水层，核心状态与业务逻辑仍收敛在 `pc-only/` 模块内，禁止把 PC 独占分支散落污染到通用业务代码。
3. **零核心污染**：**严禁**为 PC 独占功能改动 `crates/lindo-core/`、`native-ech/` 或任何 Tier-0 受保护核心边界文件（`AGENTS.md §7`）。
4. **登记备案**：合入同一 PR/提交中必须同步更新下方登记表，写明**功能名称、代码位置、PC 独占原因**，让团队与 AI Agent 一眼看清哪些能力仅限 PC、其他三端不会实现。

### 明确禁止归类为 PC-Only 的类型
- 任何 Discourse 社区协议/接口扩展（如搜索排序方式、个人页统计指标、帖子/评论交互、草稿、徽章、通知、书签、用户卡片等）；
- 任何网络/DoH/ECH/CF 验盾/Cookie/登录态/MessageBus/阅读计时规则与修复；
- 任何全端通用的动画/性能/安全 Bug 修复（例如关闭动效后的头像重绘修复、防 XSS、防内存泄漏等——三端必须统一评估，不可只修 PC 留移动端继续耗电/出错）。

---

## 2. 已确认的 PC 独占功能登记表

| 功能模块 | 所属目录 / 核心文件 | 为什么仅限 PC（Android / HarmonyOS / iOS 不实现的原因） |
| --- | --- | --- |
| **桌面浏览器式多标签栏 & 中键 / Cmd+Click 后台新开标签** | `desktop-tauri/src/components/OpenTopicBar.tsx`、`desktop-tauri/src/App.tsx` | 依赖桌面宽屏顶部标签条与鼠标中键 / `Cmd/Ctrl+Click` 操作模型；移动端采用单栈详情页与底部抽屉导航。 |
| **桌面键盘快捷键面板与全局键位导航** | `desktop-tauri/src/components/ShortcutGuide.tsx`、`desktop-tauri/src/App.tsx` | 依赖物理键盘快捷键（`J/K`、`Cmd+K`、`Cmd+W`、`Esc` 等）；移动端以触控手势为主。 |
| **Windows 自定义无边框窗口控制栏** | `desktop-tauri/src/components/WindowsWindowControls.tsx` | 仅 Windows 桌面窗口最小化/最大化/关闭按钮；macOS 使用原生红绿灯，移动端无窗口控制概念。 |
| **macOS / Windows / Linux 桌面分栏拖拽与侧栏折叠** | `desktop-tauri/src/App.tsx`、`desktop-tauri/src/components/SideRail.tsx` | 依赖桌面大屏双栏/三栏拖拽调宽与键盘焦点控制；移动端平板分栏采用固定断点自适应布局。 |
| **桌面增强阅读宽屏弹窗与原生打印 / PDF 导出** | `desktop-tauri/src/components/EnhancedReadingModal.tsx`、`desktop-tauri/src/components/enhancedReading/` | 依赖桌面端大屏弹窗阅读与 WebView 原生打印对话；移动端导出以 Markdown 分享为主。 |
| **桌面个人中心双栏分屏工作台** | `desktop-tauri/src/components/ProfileWorkbench.tsx` | 桌面宽屏左列表右阅读器工作台布局；移动端使用单页二级路由。 |
| **macOS 应用内 DMG 覆盖升级 / Windows 便携版自更新** | `desktop-tauri/src-tauri/src/macos_update.rs`、`desktop-tauri/src/screens/UpdateNotice.tsx` | 桌面安装包分发与进程重启替换机制；Android 走 APK 安装器，HarmonyOS 走 AppGallery / AppTest。 |
| **桌面系统托盘 / macOS Dock 未读角标 / 菜单栏适配** | `desktop-tauri/src-tauri/src/lib.rs`、`desktop-tauri/src-tauri/native/macos/` | 桌面操作系统任务栏/Dock 专属 API。 |
| **Windows 切换应用图标时同步桌面/开始菜单快捷方式图标（#54）** | `desktop-tauri/src-tauri/src/pc_only/windows_shortcut_icon.rs` | 仅 Windows Shell `.lnk` 快捷方式（`IShellLinkW` / `SHChangeNotify`）专属能力；移动端无桌面 `.lnk` 快捷方式概念。 |
| **桌面鼠标右键头像快捷复制菜单（LD-173）** | `desktop-tauri/src/features/pc-only/avatarContextMenu.tsx` | 依赖桌面鼠标右键上下文菜单（`onContextMenu`）快速复制用户 ID / `@提及` / 显示名称；移动端采用点击个人页/资料卡 `@ID` 复制交互。 |

> **新增 PC 独占功能模板**：
> 新增目录后请在此表追加一行：`功能模块 | desktop-tauri/src/features/pc-only/...（及 src-tauri/src/pc_only/...） | 明确说明移动端为何刻意省略`。
