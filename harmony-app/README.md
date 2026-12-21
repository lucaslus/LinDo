# LinDo HarmonyOS NEXT 原生客户端 (`harmony-app/`)

与 `composeApp/`（Android）和 `desktop-tauri/`（macOS / Windows / Linux）并列的纯血鸿蒙原生端（ArkTS + ArkUI Stage 模型），支持 AppGallery 邀请测试和开发者自签运行。

## AppGallery 邀请测试更新

`do.linux.lindo.preview` 使用独立的 [harmony-version.json](../website/public/harmony-version.json)。配置初始关闭。发布条件、配置示例、真机验收及撤回操作详见[鸿蒙测试版更新手册](../docs/harmony-preview-updates.md)。

## 架构概览

| 模块 | 路径 | 职责 |
| :--- | :--- | :--- |
| 入口与窗口 | `entry/src/main/ets/entryability/EntryAbility.ets` | 沉浸式全屏、`AvoidArea` 避让、窗口宽度断点（折叠屏/平板双栏）、系统深浅色与 Deep Link（`lindo://` / `discourse://`） |
| 主题与设计语言 | `entry/src/main/ets/core/theme/LinDoPalette.ets` | 1:1 复刻 Android 7 套主题色、浅深色 Palette、5 档字号、莫兰迪版块色与 LINUX DO 站点视觉规则 |
| 会话与存储 | `entry/src/main/ets/core/storage/SessionStore.ets` | `@kit.ArkData` Preferences + `@kit.AssetStoreKit` 敏感凭证存储 |
| 同源 API Bridge | `entry/src/main/ets/core/network/ArkWebApiBridge.ets` | 隐蔽常驻 ArkWeb + `javaScriptProxy('LinDoJsBridge')` + 1:1 Android 超时预算与自动 CSRF 刷新 + Level-1 环境重置 |
| Discourse 客户端 | `entry/src/main/ets/core/network/DiscourseClient.ets` | 话题流、分类、帖子正文、搜索、通知、点赞、回复、跨设备 QR v2 兑换与 CF 挑战识别 |
| ECH 预留桥 | `entry/src/main/ets/core/network/EchGatewayBridge.ets` | API 15+ `webview.ProxyController` 门控与 `onSslErrorEvent` 校验预留位（待接入 `native-ech` OHOS `.so`） |
| 共享资源同步 | `../scripts/sync-harmony-assets.py` | 自动从 `shared/icons/lindo-icons.json`、`design/brand-v3/` 与 `composeApp/.../assets/` 同步图标、零度娘矢量和页面探测脚本 |

## 本地构建与真机调试

1. 安装带 **HarmonyOS SDK 26.0.0 或更高版本** 和 `hdc` 的 DevEco Studio。最低运行版本仍为 5.0.0（API 12）。
2. 如更新了共享图标或品牌资产，在仓库根目录执行：
   ```sh
   python3 scripts/sync-harmony-assets.py
   ```
3. 使用 DevEco Studio 打开本目录 `harmony-app/`。
4. 手机开启「开发者选项 → USB 调试」并连接电脑，确认 `hdc list targets` 能看到设备。
5. 在 DevEco Studio 打开 `File → Project Structure → Signing Configs`，勾选 **Automatically generate signature**（使用华为开发者账号自动签发本地调试证书），点击右上角 **Run** 即可安装到真机调试。

## 本地回归

- `bash scripts/run_harmony_tests.sh --local` 运行 ArkTS 单测和离线回归。
- `bash scripts/run_harmony_tests.sh --build-ohostest` 构建安装包和测试包。
- `bash scripts/run_harmony_tests.sh --emulator LindoSmoke26` 在同名模拟器上运行 UI 测试。先通过 DevEco 安装镜像、创建实例并完成首次启动许可确认。
- `bash scripts/run_harmony_tests.sh --device <HDC 目标>` 在明确指定的设备上运行 UI 测试。

## 后续分阶段规划

- **M0（当前已搭好架子）**：工程骨架、资产同步、主题/存储/ArkWeb Bridge/登录验证/跨设备扫码口令/四 Tab 与双栏阅读基础闭环，待真机实测 ArkWeb 与 Cloudflare Turnstile 行为。
- **M1**：补齐 Discourse 完整富文本 AST（引用折叠、投票、表格、代码块高亮、表情短码与图片画廊保存 `SaveButton`）、多账号切换、阅读进度同步与 MessageBus 实时新回复。
- **M2**：补齐完整底部 Markdown 编辑器（实时预览、草稿同步、图片上传、`@` 提及）、私信、收藏与阅读历史。
- **M3**：交叉编译 `native-ech` 至 `aarch64-unknown-linux-ohos` 并接入 `EchGatewayBridge` NAPI 绑定 + GitHub Release 未签名 `.hap` 打包工作流。
