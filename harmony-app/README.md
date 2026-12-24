# LinDo HarmonyOS NEXT 原生客户端 (`harmony-app/`)

与 `composeApp/`（Android）和 `desktop-tauri/`（macOS / Windows / Linux）并列的纯血鸿蒙原生端（ArkTS + ArkUI Stage 模型），共享统一 Rust 核心 `crates/lindo-core`（含 BoringSSL ECH 网关与 96 个 Discourse 协议接口），支持 AppGallery 邀请测试和开发者自签运行。

## AppGallery 邀请测试更新

`do.linux.lindo.preview` 使用独立的 [harmony-version.json](../website/public/harmony-version.json)。发布条件、配置示例、真机验收及撤回操作详见[鸿蒙测试版更新手册](../docs/harmony-preview-updates.md)。

## 架构概览

| 模块 | 路径 | 职责 |
| :--- | :--- | :--- |
| 入口与窗口 | `entry/src/main/ets/entryability/EntryAbility.ets` | 沉浸式全屏、`AvoidArea` 避让、窗口宽度断点（折叠屏/平板双栏）、系统深浅色与 Deep Link（`lindo://` / `discourse://`） |
| 统一核心 N-API 桥 | `entry/src/main/cpp/lindo_ech_napi.cpp`、`entry/src/main/ets/core/network/LindoCoreBridge.ets` | 链接 `liblindo_ech.so`（由 `crates/lindo-core` 交叉编译），承载 `discourse_call`、`site_request`、`site_verify` 与 ECH 代理生命周期 |
| 单一 ArkWeb 宿主 | `entry/src/main/ets/core/network/HarmonyLindoWebViewHost.ets`、`HiddenApiWebHost.ets` | 执行 Rust `BridgeEngine` 下发的 12 类 WebView 指令与验证模态租约 |
| 富文本与编辑器 | `entry/src/main/ets/core/render/DiscourseRichParser.ets`、`components/ComposerOverlay.ets` | Discourse 富文本 AST 渲染（引用/投票/表格/代码高亮/SVG 光栅化缓存）与 Markdown 编辑器 |
| 会话与加密存储 | `entry/src/main/ets/core/storage/` | `@kit.ArkData` Preferences + `@kit.AssetStoreKit` 多账号凭证、偏好、阅读历史与草稿 |
| 共享资源同步 | `../scripts/sync-harmony-assets.py` | 自动从 `shared/icons/lindo-icons.json`、`design/brand-v3/` 与共享 JS 探测脚本同步图标、吉祥物和页面脚本 |

## 本地构建与真机调试

1. 安装带 **HarmonyOS SDK 26.0.0 或更高版本** 和 `hdc` 的 DevEco Studio。最低运行版本仍为 5.0.0（API 12）。
2. 如更新了共享图标或品牌资产，在仓库根目录执行：
   ```sh
   python3 scripts/sync-harmony-assets.py
   ```
3. 如修改了 `crates/lindo-core` / `native-ech` 且需要真机打包，执行 `./scripts/build_harmony_ech.sh arm64-v8a`；本地 Node 回归仅需 `./scripts/build_host_core_napi.sh`。
4. 使用 DevEco Studio 打开 `harmony-app/` 并连接已开启 USB 调试的真机，点击 **Run** 调试。

## 本地回归

- `bash scripts/run_harmony_tests.sh --local`：运行静态编译/ELF 门禁、离线回归与 Previewer UI 验证。
- `bash scripts/run_harmony_tests.sh --build-ohostest`：构建安装包和测试包。
- `bash scripts/run_harmony_tests.sh --emulator LindoSmoke26` 或 `--device <HDC 目标>`：运行设备 UI 测试。
