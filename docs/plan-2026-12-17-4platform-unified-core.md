# Lindo 四端统一 Rust 核心后端（`crates/lindo-core` + `native-ech`）架构与分阶段执行方案

> **文档定位**：本方案面向后续由 **GPT / Codex** 直接接手落地的**可执行工程规范与分阶段施工蓝图**。  
> **目标基线**：`main` / `v1.1.67` 正式版（commit `c62c878`，`version = 1.1.67`，`versionCode = 210`；与 `v1.1.67-beta.1` `981f738` 相比仅更新 7 处锁步版本清单，业务与网络代码 100% 一致）。  
> **现状来源**：
> - 桌面端与安卓端基线：`/Users/lucas/Lushuo/lindo`（当前已在 `main` / tag `v1.1.67` / `c62c878`，只读参考源）。
> - `lindo-core` + iOS 首版原型：`/Users/lucas/Lushuo/lindo-ios`（分支 `feature/lindo-core-ios`，基于 `v1.1.66-beta.1` `57e3181`，已包含 Round 1–3 共 38 项评审加固修复）。
> - 鸿蒙端独立开发分支：`/Users/lucas/Lushuo/lindo-harmony`（分支 `feat/harmony-app`，最新已同步至 `origin/feat/harmony-app` commit `ea46f02`，工作区干净）。
>
> **核心原则**：**网络稳定、CF/429 验证与退避、Session/Cookie/多账号状态、ECH 网关与指纹伪装、已读水位仲裁** 全部向**安卓端（基石）**看齐并下沉至 `crates/lindo-core`；**OS 原生 WebView 内核/JS 执行、网络与代理事件监听、安全凭据存储、安装包自更新** 保持各端薄适配；**UI 层严格维持安卓、鸿蒙、iOS、桌面端 4 套独立原生实现**。任何迁移只能持平或优于 `v1.1.67` 现网稳定性，禁止以统一架构为由重写或劣化既有的网络策略。

---

## §1 全端代码体量与复用率（ROI）定量评估

### 1.1 四端现有非 UI 后端与领域逻辑代码实测基线

下表统计基于仓库当前各工作树实测行数（不含纯 UI 视图/样式代码，但标注各平台实际承接网络/桥接/协议/领域逻辑的核心文件）：

| 端侧 | 传输 / 桥接 / 会话 / ECH 逻辑行数 | 领域模型 / AST / 导出 / 未读规则行数 | 小计（非 UI 逻辑） | 关键源文件（实测） |
| --- | ---: | ---: | ---: | --- |
| **Rust 现有底座**（`crates/lindo-core`） | ~21,000 行 | 含模型/导出/legacy 序列化 | **~21,000 行** | `bridge.rs` (~11.4k), `net_policy.rs` (~3.7k), `ech_desktop.rs` (~1.9k), `ffi.rs` (~1.8k), `legacy.rs` (~1.5k), `platform_bridge.rs` (~0.6k), `host.rs`, `lib.rs`, `crypto_rsa.rs`, `forum_recovery.rs`, `network_memory.rs`, `confirm-session-expiry.js` |
| **Android**（`composeApp`） | ~18,700 行 | ~5,800 行 | **~24,500 行** | `LinDoNetworkStack.kt` (14,057), `NetworkPolicyEngine.kt` (2,152), `EchGatewayManager.kt` (1,478), `ConnectAndActivityEngine.kt` (1,398), `AndroidWebViewBridgeContract.kt` (473), `NotificationReadCoordinator.kt` (270), `ChatReadCoordinator.kt` (244), `AndroidDeepLinkPolicy.kt` (81); `DiscourseAstRenderer.kt` (1,006), `LinuxDoModels.kt` (880), `TopicExportEngine.kt` (797), `LinuxDoEmojiCatalog.kt` (659), `ComposerDrafts.kt` (540), `LinuxDoSiteRules.kt` (491), `PostReplyNavigation.kt` (425) |
| **HarmonyOS**（`harmony-app`） | ~16,800 行 | ~7,000 行 | **~23,800 行** | `DiscourseClient.ets` (6,202), `ArkWebApiBridge.ets` (3,572), `SessionStore.ets` (1,649), `EchGatewayBridge.ets` (1,404), `NetworkPolicyEngine.ets` (1,355), `DirectChatUnread.ets` (1,011), `EchImageCache.ets` (957), `WebBridgeContract.ets` (693), `lindo_ech_napi.cpp` (247); `DiscourseRichParser.ets` (2,036), `LinuxDoModels.ets` (1,168), `LinuxDoEmojiCatalog.ets` (824), `LinuxDoSiteRules.ets` (793), `TopicExportEngine.ets` (782), `PinnedTopicsStore.ets` (552), `DeepLinkPolicy.ets` (504), `QrLoginCodec.ets` (380) |
| **Desktop TS**（`desktop-tauri/src/lib`） | ~7,046 行（含 API/bridge 封装） | ~7,400 行 | **~14,400 行** | `api.ts` (7,046), `cooked.ts` (2,157), `qrLogin.ts` (1,713), `enhancedReading.ts` (1,035), `topicExporter.ts` (1,023), `forumMedia.ts` (993), `markdownPreview.ts` (902), `types.ts` (793), `chatUnread.ts` (422) |
| **iOS**（`ios-app`） | ~260 行（FFI 桥接）+ 原生 WKWebView 执行器 | ~2,275 行（Store & 模型） | **~2,535 行** | `LindoCoreBridge.swift` (260), `LindoModels.swift` (767), `LindoAppStore.swift` (1,508); 其余为 `Screens.swift` (1,100+) 与 `MainTabBarController.swift` (235) UI 层 |

> **关键发现**：目前在 Android（Kotlin）、HarmonyOS（ArkTS）、Desktop（TS + Rust）三端之间，**传输编排 + 网络策略 + 会话状态 + ECH 管理 + 协议解析**存在 **~3.5 万行级的高重合度重复实现**；而 `crates/lindo-core` 在 iOS/Desktop 原型验证中已证明单份 Rust 核心即可接管桌面 Tauri 与 iOS 的绝大部分后端语义。

### 1.2 分层复用率与长期维护 ROI

| 代码域 | 统一前模式 | 统一后归属 | 预期跨端共享率 | 核心收益 |
| --- | --- | --- | --- | --- |
| **核心后端**（Discourse API 编排、`BridgeEngine` 请求链路、`net_policy` CF/429 仲裁、ECH 路由与粘性 IP 策略、多账号与草稿/收藏/已读水位、RSA/Connect/QR 登录协议） | 4 端各自维护或双端重写 | **内环 `crates/lindo-core` + `native-ech`** | **~90%–95%** | 网络/CF/429/已读Bug一处修复，四端同步生效；彻底消除“安卓修了但鸿蒙/iOS/桌面漏修” |
| **平台薄执行器**（Android `WebView` + `ConnectivityManager`、OHOS `ArkWeb` + `@kit.NetworkKit` + `@kit.AssetStoreKit`、iOS `WKWebView` + Keychain、Desktop Tauri WebView + OS Proxy） | 混杂业务判断与底层桥接 | **中环 Platform Adapter** | **0%（按 OS 独立保留，但体积缩小 70%–85%）** | Android 端从 ~18.7k 行传输层收拢至 ~2k 行 `WebView`+`ConnectivityManager` 执行壳；OHOS 从 ~16.8k 行收拢至 ~2k 行 N-API+`ArkWeb` 壳 |
| **领域解析 / AST / 富文本增强**（`enhancedReading`、Cooked HTML -> AST、导出 Markdown/PDF） | TS / Kotlin / ArkTS 三份手写规则 | Phase 5 渐进迁移共享规则表/核心解析 | **50%–75%（Phase 5 后）** | 降低桌面/移动端渲染规则漂移，同时保留原生 UI 节点映射灵活性 |
| **原生 UI 视图与交互**（Compose / ArkUI / UIKit+SwiftUI / React+CSS） | 4 套独立 UI | **外环 4 套原生 UI** | **0%（刻意不共享）** | 保证各平台原生手感、手势、深色模式、字体与平台控件遵循，不被跨平台 UI 框架掣肘 |

---

## §2 三环架构与严格边界划分

四端统一架构采用严格的三环分层，**禁止跨环反向依赖**：

```mermaid
flowchart TD
    subgraph UIRing["外环：4 套独立原生 UI 层（不共享 UI 代码）"]
        UI_AND["Android UI (composeApp Jetpack Compose)"]
        UI_HM["HarmonyOS UI (harmony-app ArkUI / Navigation)"]
        UI_IOS["iOS UI (ios-app UIKit Tabs + SwiftUI 15.0+)"]
        UI_DESK["Desktop UI (desktop-tauri/src React + OS 分支样式)"]
    end

    subgraph AdapterRing["中环：平台薄适配层（OS 专属执行器，不含业务/风控状态机）"]
        AD_AND["Android JNI + AndroidWebViewExecutor (Main Looper + CookieManager + ConnectivityManager + EncryptedPrefs)"]
        AD_HM["OHOS N-API ThreadsafeFn + ArkWebExecutor (WebviewController + NetworkKit + AssetStoreKit)"]
        AD_IOS["iOS C-ABI Bridge + WKWebViewExecutor (Keychain + NWPathMonitor + ASWebAuthenticationSession)"]
        AD_DESK["Tauri Host (tauri_host.rs + win_webview_bridge.rs + macOS/Linux/Win Updater)"]
    end

    subgraph CoreRing["内环：Rust 统一核心后端（全端唯一业务与网络事实源）"]
        CORE["crates/lindo-core (host.rs + bridge.rs + net_policy.rs + host_webview_ffi.rs + domain_coordinators.rs + legacy.rs + ech_desktop.rs + ffi.rs)"]
        ECH["native-ech (TLS/JA3/H2 指纹 + ECH DNS/DOH + 粘性 IP + MITM CA)"]
        CORE --> ECH
    end

    UI_AND <--> AD_AND
    UI_HM <--> AD_HM
    UI_IOS <--> AD_IOS
    UI_DESK <--> AD_DESK

    AD_AND <-->|"JNI liblindo_core.so"| CORE
    AD_HM <-->|"N-API liblindo_core_napi.so"| CORE
    AD_IOS <-->|"Static FFI liblindo_core.a"| CORE
    AD_DESK <-->|"Rust Trait CoreHostBackend"| CORE
```

### 2.1 内环（`crates/lindo-core` + `native-ech`）：强共享边界

以下能力**必须**全部下沉至内环，由 Rust 单一实现并维护权威状态：

1. **网络稳定性与风控仲裁（`net_policy.rs`）**
   - 统一 CF Challenge / 429 Too Many Requests / Turnstile / 登录态失效识别、退避窗口、队列并发抑制与后台请求标记（`Discourse-Background: true`）。
   - `VerifyCoordinator`：**8s 成功豁免窗口**（`VERIFY_RECENT_PASS_COALESCE_SECS = 8`），与安卓 `RECENT_PASS_COALESCE_MS = 8_000L` 严格一致；避免连续并行请求重复弹出验证页。
   - **桥接 WebView 回收防抖与观测分离**：从安卓 `ApiWebViewRecyclePolicy.kt` 提取阈值——长时间挂起阈值 `300_000 ms`（5 分钟）、同路由回收合并窗口 `5_000 ms`；将验证弹窗签名与普通路由观察签名拆分（`last_observed_watch_signature`），防止刚关闭的 CF 页面与新跳转混淆。
   - **`route_health` 与 ECH 模式切换**：按真实网络错误分类触发 `Direct` / `Proxy` / `DoH` / `ECH` 回退或粘性 IP 轮换，向 `native-ech` 下发 `rotate_sticky_ip_for_challenge`。
2. **会话状态、多账号与离线草稿（`legacy.rs` / state store）**
   - 权威状态文件原子保存（`try_save_state_to_path`，禁止静默吞错；保留失败诊断并在切号/登出失败时执行内存状态回滚 + 发出 `lindo://state-updated` 事件）。
   - 多账号隔离与切号（`switch_saved_account` / `logout`）：按 `account_owner` 隔离收藏、草稿、未读通知水位与聊天水位，同时保留未登录草稿桶 `guest_drafts`。
   - 草稿单调递增版本号与删除墓碑（`(generation, owner, key)` + deletion tombstone）：彻底杜绝并发异步保存覆盖刚删除或刚编辑的最新草稿。
   - 合并 `v1.1.67` 新增偏好字段：`PinnedTopicRecord.op_verified`、`UserPreferences.color_scheme_preset`（默认 `"lindo_default"`）、`UserPreferences.enhance_reading`（默认 `false`）。
3. **权威未读协调器（从安卓 `v1.1.67` 下沉至 `domain_coordinators.rs`）**
   - **`ChatReadCoordinator` 语义等价迁移**：维护每频道 `locallyReadThrough`、`serverConfirmedThrough`、`pendingMarkReads`，容量上限与安卓保持一致（160 / 80 / 120 条）、按 `owner` 隔离、并在 CF 或网络恢复后静默补传挂起的已读回执。
   - **`NotificationReadCoordinator` 语义等价迁移**：维护 `locallyReadIds`、`pendingMarkReadIds`、`unconfirmedOverlaidIds`（容量上限 1000 / 500 / 300 / 150）、支持 `POST_FLOOR_READABLE_TYPES`、严格校对 `fromAuthoritativeServerPayload`（仅权威服务端载荷允许清零未确认叠加态），修复首页 `< 60` 条时的精确未读数计算与桌面/iOS 立即角标同步。
4. **Discourse 业务接口编排与认证协议（`bridge.rs`, `crypto_rsa.rs`, `forum_recovery.rs`）**
   - 帖子/话题/分类/标签/通知/聊天/搜索/点赞/回复/编辑/上传等完整 REST + WebView Bridge 双通道编排。
   - 保留 `v1.1.67` Bridge 懒加载与空闲淘汰策略：`should_eagerly_warmup_bridge_at_startup`、`can_evict_idle_bridge`、`should_defer_passive_poll_for_lazy_or_evicted_bridge`、`enter_active_bridge_op`、`try_evict_idle_bridge`、`should_block_hidden_bridge_subresource`。
   - Linux.do Connect OAuth、User API Key RSA 密钥对生成与加密解密、QR 扫码登录编解码。
   - 媒体安全抓取通道：保留原有内存级 `site_fetch_media`（兼容桌面小资源），并新增面向移动端的 **`site_fetch_media_to_file`**（写入宿主指定缓存目录，执行单文件与总缓存 36 MB 配额上限，仅返回本地路径，避免 Base64 跨 FFI OOM）。
5. **ECH 本地网关与 TLS/HTTP2 指纹引擎（`native-ech` + `ech_desktop.rs`）**
   - 统一 DoH / ECH 配置获取、本地 MITM 代理端口监听、叶子证书校验（`verify_leaf_der`）、粘性 IP 池管理、连接预热与状态 JSON 导出。

### 2.2 中环（Platform Adapter）：禁止共用的清晰边界

以下 5 类能力**严格留在各端中环原生代码**，通过 `CoreHostBackend` trait（Desktop）或 `lindo_core.h` / JNI / N-API 回调与内环交互，**绝不在 Rust 核心中硬编码 OS 私有逻辑**：

| 边界能力 | Android 负责 | HarmonyOS 负责 | iOS 负责 | Desktop 负责 |
| --- | --- | --- | --- | --- |
| **隐藏/前台 WebView JS 执行与 Cookie 注入** | `android.webkit.WebView`（必须在 Main Looper 创建与执行）+ `CookieManager` + `ProxyController` | `ArkWeb` `WebviewController`（UI 线程）+ `@kit.ArkWeb` `WebCookieManager` | `WKWebView` + `WKHTTPCookieStore`（Main Thread） | Tauri `WebviewWindow` / `win_webview_bridge.rs`（Windows 内存采样 `WinWebViewProcSample`） |
| **系统网络/VPN/代理变化监听** | `ConnectivityManager.NetworkCallback` -> `lindo_core_notify_network_changed` | `@kit.NetworkKit` `connection.createNetConnection()` | `Network.framework` `NWPathMonitor` | Rust 桌面定时/网卡监听 + 用户代理设置 |
| **高敏凭据存储与生物识别锁** | Android Keystore / `EncryptedSharedPreferences` | `@kit.AssetStoreKit` (`asset`) + `@kit.ArkData` (`preferences`) | iOS Security `Keychain` | OS Keychain / Credential Manager + 兼容 `legacy.json` |
| **OAuth 浏览器拉起与 DeepLink 拦截** | Custom Tabs / Intent Filter | `Want` / `Web` modal + `openLink` | `ASWebAuthenticationSession` / `UIApplication.open` | 系统默认浏览器 + Custom URL Scheme / 本地回调端口 |
| **应用版本检查与安装包更新器** | APK 下载 + `FileProvider` 安装器 + `.preview` 区分 | OHOS 应用更新/内测下载（`AppUpdateManager.ets`） | 无开发者账号场景：AltStore/SideStore IPA 引导 + 版本提示 | Tauri Updater / DMG / MSI / AppImage 安装包流 |

### 2.3 外环（4 套原生 UI）：界面与平台差异约定

- **UI 基石以安卓为准**：功能清单、交互链路、风控验证弹窗时机、错误提示文案与状态切换逻辑统一以 `composeApp`（Android）为产品与体验基准，HarmonyOS（`harmony-app`）、iOS（`ios-app`）、Desktop（`desktop-tauri/src`）在交互与能力上对齐安卓，但渲染与组件选型完全原生。
- **桌面端 OS 细分允许保留在 `desktop-tauri/src` 内**：macOS 标题栏/毛玻璃/快捷键、Windows `WebView2` 隐藏子资源节流与内存诊断面板、Linux `WebKitGTK` 兼容样式均保留在桌面端内处理，**不污染** Rust 核心或移动端。

---

## §3 统一跨端接口协议（C-ABI / JNI / OHOS N-API / Tauri）

### 3.1 现有导出面与扩展规范（兼容 `lindo-ios` Round-3 契约）

`crates/lindo-core/include/lindo_core.h` 与 `ffi.rs` 已建立的 6 个基础 C-ABI 符号保持向后兼容，并在 Phase 1–2 按如下方式扩展：

1. **既有保留符号（不破坏现有签名）**：
   - `int32_t lindo_core_start(const char* app_data_dir_utf8, const char* app_version_utf8, void* user_ctx, LindoCoreEventCallback event_cb, LindoCoreOpenUrlCallback open_url_cb);`
   - `int32_t lindo_core_invoke(uint64_t call_id, const char* cmd_utf8, const char* args_json_utf8);`
   - `char* lindo_core_call_sync(const char* cmd_utf8, const char* args_json_utf8);`
   - `void lindo_core_free_string(char* ptr);`
   - `void lindo_core_set_foreground(int32_t active);`
   - `void lindo_core_notify_ui_activity(const char* activity_json_utf8);`

2. **Phase 1–2 新增统一核心 C-ABI 符号（供 Android JNI、OHOS N-API、iOS FFI 共用）**：
   - **双向 WebView Executor 注册与回调**：
     - `typedef void (*LindoCoreWebViewCommandCallback)(void* user_ctx, uint64_t req_id, const char* method_utf8, const char* params_json_utf8, uint64_t timeout_ms);`
     - `int32_t lindo_core_register_webview_executor(void* user_ctx, LindoCoreWebViewCommandCallback cmd_cb);`
     - `void lindo_core_complete_webview_command(uint64_t req_id, int32_t ok, const char* result_or_err_json_utf8);`
   - **系统网络状态变化与前台网络句柄通知**：
     - `void lindo_core_notify_network_changed(const char* network_snapshot_json_utf8);`
     - 字段约定：`{"network_type":"wifi|cellular|vpn|none","net_handle":0,"has_validated_internet":true,"interface_name":"..."}`
   - **安全凭据持久化桥（由宿主在切号/冷启动前注入或落盘高敏字段）**：
     - `int32_t lindo_core_import_legacy_state(const char* migration_payload_json_utf8);`（幂等导入，详见 §6）
     - `void lindo_core_set_media_cache_dir(const char* cache_dir_utf8);`（移动端启用 `site_fetch_media_to_file` 必需）

3. **`CoreHostBackend`（`crates/lindo-core/src/host.rs`）四端映射表**：

| `CoreHostBackend` 方法 / 事件 | Desktop (`tauri_host.rs`) | iOS (`LindoCoreBridge.swift`) | Android (`NativeLindoCoreBridge.kt`) | HarmonyOS (`lindo_core_napi.cpp` + ETS) |
| --- | --- | --- | --- | --- |
| `emit_json(event, payload)` | `app_handle.emit(event, payload)` | C `event_cb` -> `DispatchQueue.main` -> `LindoAppStore` | C `event_cb` -> JNI `GlobalRef` 回调 -> `SharedFlow` | C `event_cb` -> `napi_call_threadsafe_function` -> ArkTS `emitter` |
| `open_external_url(url)` | `tauri_plugin_opener` | `UIApplication.shared.open` | Android `Intent.ACTION_VIEW` / CustomTabs | `UIAbilityContext.openLink` |
| `native_webview_call(method, params, timeout)` | 直调 `WebviewWindow` + `eval` | `lindo_core_register_webview_executor` -> `WKWebView` (MainThread) -> `complete` | `register_webview_executor` -> JNI -> `MainLooper` `WebView` -> `complete` | `register_webview_executor` -> `ThreadsafeFn` -> `ArkWeb` `WebviewController` -> `complete` |
| `ensure_host_cert_pinned_for_url(url)` | 桌面内置 CA/策略 | `WKWebView` challenge `URLCredential` 校验 `lindo_ech_verify_leaf_der` | `WebViewClient.onReceivedSslError` 校验 `verify_leaf_der` | `Web.onSslErrorEventReceive` / CA 校验 `lindo_ech_verify_leaf_der` |
| `app_version()` | `package_info().version` | `Bundle.main` via `lindo_core_start` | `BuildConfig.VERSION_NAME` via `lindo_core_start` | `bundleManager` versionName via `lindo_core_start` |

### 3.2 双向异步 WebView Executor 调用时序（`host_webview_ffi.rs`）

针对 Android 与 HarmonyOS 上“Rust `BridgeEngine` 请求必须借由 OS 原生 WebView 带指纹与 Cookie 执行 JS `fetch`”的核心场景，协议设计必须严格遵循**零锁跨 `.await`** 与 **UI 线程异步回传**原则：

```mermaid
sequenceDiagram
    participant UI as "Native UI (Compose / ArkUI / SwiftUI)"
    participant Core as "lindo-core (Tokio Async Task)"
    participant Map as "PendingWebViewCalls (DashMap/Mutex)"
    participant Adapter as "Host Adapter (JNI / N-API TSFN / Swift)"
    participant WV as "OS WebView (Main Thread / UI Thread)"

    UI->>Core: "lindo_core_invoke(call_id, \"site_api_call\", args)"
    Core->>Core: "net_policy 检查退避 / CF 豁免窗 / ECH 路由"
    alt "需要 OS WebView 执行 JS fetch 或读取挑战态"
        Core->>Map: "插入 (req_id -> oneshot::Sender)，立即释放锁"
        Core->>Adapter: "cmd_cb(user_ctx, req_id, method, params_json, timeout_ms)"
        Adapter->>WV: "投递到 Main Looper / ArkTS UI 线程执行 JS 或 Cookie 读取"
        Note over Core,WV: "Rust 侧 tokio::time::timeout(timeout_ms + 5s) 等待 oneshot::Receiver"
        WV-->>Adapter: "JS Promise resolve / reject 或超时兜底"
        Adapter->>Core: "lindo_core_complete_webview_command(req_id, ok, result_json)"
        Core->>Map: "取出 oneshot::Sender 并 send(result)"
        Map-->>Core: "唤醒 async task，解析响应并更新 net_policy / 已读水位"
    end
    Core-->>UI: "event_cb(\"lindo://invoke-result\", {call_id, ok, data/error})"
```

**强制契约细节（对齐安卓 `AndroidWebViewBridgeContract.kt`）**：
- **超时预算分层**：宿主 JS 硬超时为 `js_hard_cap_ms`（如 25,000 ms）；宿主 Kotlin/ETS/Swift 协程等待至少比 JS 多 `+5_000 ms`；Rust `host_webview_ffi.rs` 等待再多 `+3_000 ms`，确保 JS 侧结构化错误优先于底层超时误判（避免误将业务 403/429 当成桥接崩溃）。
- **取消与宿主销毁兜底**：若超时或 `PendingWebViewCalls` 条目已被清理，`lindo_core_complete_webview_command` **静默忽略**（幂等返回，不 panic）；若宿主 WebView 实例重建，可主动上报特定 `ERR_WEBVIEW_RECYCLED` 让 `net_policy` 按 `ApiWebViewRecyclePolicy` 处理而不计数为服务器 5xx。
- **Header 白名单过滤**：延续安卓 `sanitizeJsHeaders`，严禁 JS 层或调用方覆盖 `Cookie`、`Host`、`User-Agent`、`Referer`、`Origin` 等受控头，由 Rust 核心与 OS WebView 内核协同控制。

---

## §4 `crates/lindo-core` 模块拆解与 Cargo / 构建拓扑

### 4.1 强制构建拓扑约束（保护 `pre-release-check.sh` 与 `release.yml`）

1. **禁止建立仓库级 Root Cargo Workspace**：
   - `crates/lindo-core/Cargo.toml`（含独立 `Cargo.lock`）、`native-ech/Cargo.toml`（含独立 `Cargo.lock`）、`desktop-tauri/src-tauri/Cargo.toml`（含独立 `Cargo.lock`）**继续保持各自独立**。
   - **原因**：根目录 `scripts/pre-release-check.sh` 与 `.github/workflows/release.yml` 依赖精确的 `--manifest-path`、`--locked` 与 `desktop-tauri/src-tauri/Cargo.lock` 版本校验；擅自合并为根 workspace 会破坏现有的 `pre-release-check.sh` 锁步门禁与 CI 缓存键。
2. **共享依赖路径引用**：
   - `crates/lindo-core/Cargo.toml` 通过相对路径依赖 `native-ech = { path = "../../native-ech" }`（iOS/Android/HarmonyOS 构建直接编入 `lindo-core` 产出的单二进制库，避免移动端维护多份 `.so` 或 `.a`）。
   - `desktop-tauri/src-tauri/Cargo.toml` 依赖 `lindo-core = { path = "../../crates/lindo-core" }`。

### 4.2 `crates/lindo-core` 目标模块结构

在现有 `lindo-ios` 工作树已验证的模块基础上，升级为面向 4 端的完整布局：

```text
crates/lindo-core/
├── Cargo.toml                  # features: default, ios-ffi, android-jni, harmony-napi, desktop-host
├── Cargo.lock                  # 必须保持 --locked 可构建
├── include/
│   └── lindo_core.h            # 完整 C-ABI 头文件（iOS Swift bridging header + OHOS CMake 引用）
├── native/
│   └── ios_webkit_bridge.m     # iOS WKWebView 原生扩展桥（已有，保持）
└── src/
    ├── lib.rs                  # 公开模块导出、feature 条件编译入口
    ├── host.rs                 # CoreHostBackend trait（四端唯一宿主抽象）
    ├── ffi.rs                  # 通用 C-ABI 入口、Async 调用分发、状态同步
    ├── host_webview_ffi.rs     # [Phase 1 新增] 双向 WebView Executor FFI (req_id + oneshot) & 网络变化通知
    ├── jni_android.rs          # [Phase 1 新增, cfg(feature="android-jni")] Android JNI 导出（合并 NativeLindoCoreBridge + NativeEchBridge）
    ├── bridge.rs               # Discourse API 编排、BridgeEngine、懒加载与空闲淘汰（合入 v1.1.67 新增项）
    ├── net_policy.rs           # CF/429 风控、VerifyCoordinator 8s、WebView 回收 5s/300s 策略、route_health
    ├── domain_coordinators.rs  # [Phase 2 新增] ChatReadCoordinator + NotificationReadCoordinator + DeepLinkPolicy
    ├── media_cache.rs          # [Phase 2 新增] site_fetch_media_to_file 本地缓存落盘与 36MB 配额管理
    ├── legacy.rs               # 多账号、prefs（含 color_scheme_preset/enhance_reading）、pinned（含 op_verified）、草稿墓碑、legacy 迁移
    ├── ech_desktop.rs          # 重命名/泛化为 ech_runtime.rs（或保留别名）：四端统一 ECH 网关生命周期与状态托管
    ├── platform_bridge.rs      # 平台能力矩阵 CAPS（含修复 target_env="ohos" 的隔离判断）
    ├── crypto_rsa.rs           # User API Key RSA 密钥生成与加解密
    ├── forum_recovery.rs       # 站点降级恢复与健康探测
    └── network_memory.rs       # 进程内请求缓存与内存压力响应
```

### 4.3 三项关键跨平台底层编译隔离设计

#### 设计 A：Android 单一 `.so` 合包（节省包体积并消除双份 Tokio/Rustls）
- **做法**：在 `crates/lindo-core/Cargo.toml` 中开启 `android-jni` feature 时，`jni_android.rs` 同时导出：
  1. 原 `Java_do_1_linux_lindo_ech_NativeEchBridge_*` 全部 JNI 方法（直接转发到内联的 `native_ech` crate）；
  2. 新增 `Java_do_1_linux_lindo_core_NativeLindoCoreBridge_*`（start、invoke、callSync、setForeground、notifyUiActivity、notifyNetworkChanged、completeWebViewCommand、setMediaCacheDir）。
- **构建产物**：Gradle / `cargo-ndk` 对 `arm64-v8a`（及发布时 `armeabi-v7a`）仅产出 **一个** `liblindo_core.so`（并在 `NativeEchBridge` 中保留兼容加载逻辑，优先加载 `lindo_core` 或通过符号别名兼容过渡），节省 ~3–4 MB APK 体积并避免两个 Rust `.so` 各自初始化独立的 `rustls`/Tokio 运行时。

#### 设计 B：HarmonyOS 单一 N-API 共享库（`liblindo_core_napi.so`）
- **做法**：`harmony-app/entry/src/main/cpp/CMakeLists.txt` 从仅链接 `liblindo_ech.so` 演进为链接交叉编译的 `aarch64-unknown-linux-ohos` `liblindo_core.so`（其 crate-type 为 `cdylib`，同时向外暴露 `lindo_core_*` 与 `lindo_ech_*` C-ABI 符号）。
- `lindo_core_napi.cpp`（兼容保留 `lindo_ech_napi.cpp` 导出给现存测试直到 Phase 4 切换完毕）通过 **`napi_create_threadsafe_function`** 安全把 Rust 后台线程发出的 `event_cb`、`open_url_cb` 与 `webview_cmd_cb` 投递回 ArkTS UI 主线程。
- **关键约束**：`event_cb` 在 Rust 非 JS 线程触发时，**禁止**直接调用任何 `napi_value` / `napi_call_function`；必须经 `napi_call_threadsafe_function(..., napi_tsfn_nonblocking)` 投递并由 JS callback 消费后释放堆分配的 C 字符串。

#### 设计 C：修复 `target_os = "linux"` 与 HarmonyOS `ArkWeb` 指纹冲突（P0 防错！）
> [!CAUTION]
> HarmonyOS 交叉编译目标为 `aarch64-unknown-linux-ohos`，Cargo 中 **`target_os` 为 `"linux"`**，但 `ArkWeb` 是 **Chromium 内核**，绝不是桌面 Linux 的 `WebKitGTK`！

必须在两个位置显式使用 `all(target_os = "linux", not(target_env = "ohos"))` 进行隔离：
1. **`native-ech/src/tls_upstream.rs`**：
   - WebKit JA3/JA4 + H2 指纹组仅启用于：`#[cfg(any(target_os = "macos", target_os = "ios", all(target_os = "linux", not(target_env = "ohos"))))]`
   - Chromium JA3/JA4 + H2 指纹组启用于：`#[cfg(not(any(target_os = "macos", target_os = "ios", all(target_os = "linux", not(target_env = "ohos")))))]`（覆盖 Android System WebView、Windows WebView2、**HarmonyOS ArkWeb**）。
2. **`crates/lindo-core/src/platform_bridge.rs`**：
   - `CAPS.linux_webkit_quirks` 仅在 Desktop Linux（`all(target_os = "linux", not(target_env = "ohos"))`）为 `true`；HarmonyOS 与 Android 均必须为 `false`。

---

## §5 分阶段可执行路线图（Phase 1 – Phase 5）

执行策略：**基线合入优先 -> 非 UI 域下沉与单测锁死 -> Android 先行切换双轨验收 -> HarmonyOS 跟进 -> Desktop/iOS 对齐与收口**。

### Phase 1：对齐 `main` / `v1.1.67`、重建干净工作树与补全 `host_webview_ffi`

- **前置动作（切勿原地破坏 `/Users/lucas/Lushuo/lindo` 或 `/Users/lucas/Lushuo/lindo-harmony`）**：
  1. 确认 `/Users/lucas/Lushuo/lindo-harmony` 停留在 `feat/harmony-app` 最新干净提交（`ea46f02`）；记录当前 `/Users/lucas/Lushuo/lindo-ios` 的 `feature/lindo-core-ios` 为可参考/cherry-pick 源。
  2. 基于 `main`（tag `v1.1.67`，`c62c878`）新建干净集成工作树 `/Users/lucas/Lushuo/lindo-unified`（分支名遵循 `AGENTS.md` 规范：`feature/unified-lindo-core`，**严禁使用 `codex/...`**）。
- **核心任务**：
  1. 从 `/Users/lucas/Lushuo/lindo-ios` 移植 `crates/lindo-core`、`ios-app/`、`native-ech`（iOS TLS/H2）与 `scripts/{build_ios_unsigned_ipa.sh,run_ios_simulator.sh,test-ios-core-contract.sh}`。
  2. **无损合入 `v1.1.67`（相对 `v1.1.66-beta.1`）对 Desktop Rust 与 Android 的新增改动**（逐项对照，严禁回退）：
     - `bridge.rs` 懒加载与空闲淘汰谓词及单测（`should_eagerly_warmup_bridge_at_startup`、`can_evict_idle_bridge`、`should_defer_passive_poll_for_lazy_or_evicted_bridge`、`enter_active_bridge_op`、`try_evict_idle_bridge`、`lazy_boot_and_idle_eviction_predicates_protect_active_sessions_and_defer_passive_polls`）。
     - `net_policy.rs` & `bridge.rs`（`v1.1.66-beta.4` `23d3499`）：`ChallengeLoopDetector::SHORT_POST_PASS_ROTATE_WINDOW_MS = 5 * 60 * 1_000`（5 分钟窗口）、`challenge_429_hits_ms.len() >= 2` 冷挑战换线，以及 `BridgeEngine` 前台挑战通知前触发 `should_rotate_ech_sticky_ip_on_challenge_429` + `lindo_ech::rotate_sticky_ip_for_challenge()`。
     - `legacy.rs` 新增字段（`PinnedTopicRecord.op_verified`、`UserPreferences.color_scheme_preset = "lindo_default"`、`UserPreferences.enhance_reading = false`）。
     - `platform_bridge.rs` 隐藏子资源节流与 Windows 诊断（`should_block_hidden_bridge_subresource`、`WinWebViewProcSample`、`format_windows_memory_diag`）以及 `target_env = "ohos"` `CAPS` 隔离。
     - `desktop-tauri/src-tauri/src/win_webview_bridge.rs` 接线保留、`scripts/windows-proxy-lab/Program.cs` 与 `.github/workflows/regression.yml` 保留。
  3. 合入 `/Users/lucas/Lushuo/lindo-harmony` 的 `native-ech/src/tls_upstream.rs` OHOS 适配与 `not(target_env = "ohos")` 统一条件编译。
  4. 新增 `crates/lindo-core/src/host_webview_ffi.rs` 及 `include/lindo_core.h` 新导出符号（`register_webview_executor`、`complete_webview_command`、`notify_network_changed`、`set_media_cache_dir`、`import_legacy_state`），并编写纯 Rust 并发超时/乱序完成/宿主销毁竞态单测。
  5. 修改 `.github/workflows/regression.yml` 之前先确保桌面、iOS、Rust 既有回归全绿。
- **Phase 1 完成标准**：
  - `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib` 全部通过（含 `v1.1.67` 懒加载单测与 Round 1–3 加固单测，预期 `>= 170 passed`）。
  - `cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --lib` 全绿（`>= 33 passed`）。
  - `scripts/fast-verify.sh --desktop-only` 与 `scripts/test-ios-core-contract.sh` 全绿。
  - `scripts/pre-release-check.sh`（默认 diff-scoped）通过 7-manifest 锁步检查（**保持 7 个版本清单在 `1.1.67` / `210` 不变**）。

### Phase 2：安卓核心策略与域协调器下沉至 `crates/lindo-core` + 媒体文件缓存通道

- **核心任务**：
  1. 在 `crates/lindo-core/src/domain_coordinators.rs` 严格 1:1 移植安卓 `v1.1.67` 的三大协调器：
     - `ChatReadCoordinator`（源自 `ChatReadCoordinator.kt`：本地/服务端已读水位、pending 队列上限 160/80/120、owner 隔离、CF/断网恢复后静默补传）。
     - `NotificationReadCoordinator`（源自 `NotificationReadCoordinator.kt`：1000/500/300/150 上限、`POST_FLOOR_READABLE_TYPES`、`fromAuthoritativeServerPayload`、page-0 `< 60` 精确未读修复）。
     - `DeepLinkPolicy`（源自 `AndroidDeepLinkPolicy.kt` 与 `DeepLinkPolicy.ets` 超集：站内路由识别、外链过滤、话题/楼层/聊天/分类解析）。
  2. 在 `crates/lindo-core/src/net_policy.rs` 逐条对照安卓 `NetworkPolicyEngine.kt`（2,152 行）、`LinDoNetworkStack.kt`（风控/重放队列）与 `ApiWebViewRecyclePolicy.kt`：
     - 补齐并校准 300s 长期挂起回收阈值、5s 同路由回收防抖、`VerifyCoordinator` 8s 豁免、后台请求 `Discourse-Background: true` 自动降级不弹窗、429 `Retry-After` 与抖动退避参数；并确保完整保留 `v1.1.66-beta.4` / `ea46f02` 已落地的三项策略细则：过盾后 20s 后台静默窗放行 `auth-denial/confirm/fallback` 主动退登复核、5m / 2 次 ECH `stickyIp` 撞盾换线（60s 去抖）、持有有效 `cf_clearance` 时首次软 challenge-429 全局跨操作封锁收窄为 6s 缓冲（原操作保留 30s 退避）。
  3. 新增 `crates/lindo-core/src/media_cache.rs`，提供 `site_fetch_media_to_file` 命令：支持 ECH 链路与 Cookie/Referer 校验、写入宿主媒体缓存目录、原子替换（temp -> rename）及 36 MB 总配额/单条上限清理，并对齐鸿蒙 `ea46f02` 的 `status=0` 瞬态失败自动重试。
  4. 新增 `crates/lindo-core/src/jni_android.rs`（`feature = "android-jni"`），统一暴露 `NativeEchBridge` + `NativeLindoCoreBridge` JNI 符号，使用 `cargo-ndk` 验证 `aarch64-linux-android` 编译产出 `liblindo_core.so`。
  5. 为 `domain_coordinators.rs` 与 `media_cache.rs` 编写高覆盖 Rust 单元测试（包括 Kotlin 对照向量集：同一组输入事件流，Rust 与 Kotlin 输出完全一致）。
- **Phase 2 完成标准**：
  - `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib` 与 `cargo ndk -t arm64-v8a build --features android-jni --release` 成功产出单一 `liblindo_core.so`。
  - Rust vs Kotlin 契约向量测试（ChatRead / NotificationRead / DeepLink / NetPolicy）100% 匹配。

### Phase 3：Android 端接入 `liblindo_core.so`（保持 `composeApp` UI 零回退）

> [!IMPORTANT]
> 本阶段必须严格遵守 `AGENTS.md` 中的 Android 字节码门禁：`@Composable` 函数禁止膨胀导致 D8 寄存器 >= 256 或 JVM bytecode `>= 62,500`；任何时候禁止并行执行两个 `./gradlew`。

- **核心任务**：
  1. 在 `composeApp/src/androidMain/kotlin/do_/linux/lindo/core/` 新增薄桥接层：
     - `NativeLindoCoreBridge.kt`：`System.loadLibrary("lindo_core")`，封装 JNI 调用与 C->Kotlin 异步事件/WebView 命令分发。
     - `AndroidWebViewExecutor.kt`：抽取现有 `LinDoNetworkStack.kt` 中**纯 WebView + CookieManager + Main Looper** 执行片段，作为 `host_webview_ffi` 的执行端，保持 `AndroidBridgeTimeoutBudget`（Kotlin timeout >= JS + 5s）。
     - `AndroidLegacyStateExporter.kt`：冷启动检测是否存在未迁移的旧版 Android 账号/草稿/设置，通过 `lindo_core_import_legacy_state` 迁移（详见 §6）。
  2. 将 `composeApp` 的 `NetworkPolicyEngine`、`ChatReadCoordinator`、`NotificationReadCoordinator`、`ConnectAndActivityEngine`、`EchGatewayManager` 状态持有逐步切换为**订阅 `lindo-core` 权威快照 + invoke 命令**（可通过可测试的 `CoreBackendToggle` 先在单测跑双轨对比校验，全绿后默认切到统一后端，清理冗余的 ~16k 行重复传输逻辑，仅保留 UI 所需展示态与 Android 系统监听壳）。
  3. 确保 `ConnectivityManager` 网络变化回调实时调用 `NativeLindoCoreBridge.notifyNetworkChanged(...)` 驱动内环 ECH 粘性 IP 与连接池重建。
- **Phase 3 完成标准**：
  - `scripts/fast-verify.sh --compose-only --fresh` 全绿。
  - `scripts/pre-release-check.sh` 中的 `:composeApp:compileReleaseKotlinAndroid` + `scripts/verify_android_bytecode.py`（若有 APK 则带 `--apk` 扫描 D8 寄存器）0 错误。
  - 既有 Android 单元测试（尤其是 `ChatReadCoordinator`、`NotificationReadCoordinator`、`NetworkPolicyEngine`、`AndroidWebViewBridgeContract`、`EchGatewayManager` 相关测试）全部通过。

### Phase 4：HarmonyOS 端对齐 `v1.1.67` 并接入 `liblindo_core_napi.so`

- **前置校验**：确保 `/Users/lucas/Lushuo/lindo-harmony` 在 `feat/harmony-app`（`ea46f02`）上的最新更新已合入集成分支 `feature/unified-lindo-core` 的 `harmony-app/`、`docs/harmony-preview-updates.md`、`website/public/harmony-version.json` 与 `scripts/test-harmony-regressions.cjs`，完整保留华为应用市场内测更新通道（`AppUpdateManager.ets`、`HarmonyPreview.ets` 等）。
- **核心任务**：
  1. 交叉编译工具链接入：`aarch64-unknown-linux-ohos` 构建脚本输出 `liblindo_core.so` 至 `harmony-app/entry/libs/arm64-v8a/`，替代原先独立的 `liblindo_ech.so`（C-ABI 符号超集兼容）。
  2. 新增 `harmony-app/entry/src/main/cpp/lindo_core_napi.cpp`（基于 `napi_create_threadsafe_function`）：
     - 向 ArkTS 暴露 `startCore`, `invokeCore`, `callCoreSync`, `setForeground`, `notifyUiActivity`, `notifyNetworkChanged`, `registerWebViewExecutor`, `completeWebViewCommand`, `setMediaCacheDir`, `importLegacyState`；
     - 同时保留 `lindo_ech_*` N-API 包装避免切换中途断裂。
  3. 新增 `harmony-app/entry/src/main/ets/core/bridge/LindoCoreBridge.ets` 与 `ArkWebExecutor.ets`：
     - 用 `ArkWeb` `WebviewController` 实现 `registerWebViewExecutor` 回调，复用 `WebBridgeContract.ets` 的合法性检查；
     - 按 §6 实现 `@kit.AssetStoreKit` 瞬时失败保护（`AssetReadOutcome.transientFailure` 绝不误清空/覆写已保存凭据）；
     - 将 `@kit.NetworkKit` 网络变更事件接入 `notifyNetworkChanged`。
  4. 将 `DiscourseClient.ets`（6,202 行）、`ArkWebApiBridge.ets`（3,572 行）、`SessionStore.ets`（1,649 行）、`EchGatewayBridge.ets`（1,404 行）、`NetworkPolicyEngine.ets`（1,355 行）、`DirectChatUnread.ets`（1,011 行）、`EchImageCache.ets`（957 行）收拢为订阅 `lindo-core` 事件与按本地文件路径渲染图片，**不改动并完整保留 `ea46f02` 的原生 UI、导航逻辑与渲染性能优化**（含 `BasicListDataSource.ets` 增量 `LazyForEach`、`EchImage.ets` 降采样与滚动冻结多帧动图、`WebModalOverlay.ets` 验证分流引导与空历史禁翻页、`PostRichContent.ets`/`DiscourseRichParser.ets` 表格与列表图片及剥离 `.lightbox` 元信息）。
- **Phase 4 完成标准**：
  - `node scripts/test-harmony-regressions.cjs`（及 HarmonyOS 单元回归）全绿。
  - DevEco Studio / `hvigorw assembleHap` 产物中确认仅依赖 `liblindo_core.so` + `liblindo_core_napi.so`，无 `WebKit` 指纹误编入（验证 UA/JA3 日志为 Chromium/OHOS 组）。

### Phase 5：Desktop & iOS 全端同步收益、Domain 解析表统一与收尾压测

- **核心任务**：
  1. **Desktop TS 收口**：将 `desktop-tauri/src/lib/chatUnread.ts` 与通知未读叠加逻辑切换为消费 `crates/lindo-core` `domain_coordinators.rs` 权威快照（保持 `desktop-tauri/src/lib/api.ts` 对外函数签名稳定，不破坏 React UI 调用方）。
  2. **iOS 同步升级至 `v1.1.67` 能力**：
     - 让 `ios-app/Lindo/State/LindoAppStore.swift` 接入已读水位协调器、`op_verified`、`color_scheme_preset`、`enhance_reading` 与 `site_fetch_media_to_file`；
     - 确保 `ios-app/` 全量沿用已有 iOS 15.0+ UIKit+SwiftUI 代码并补齐新增 UI 测试。
  3. **高复用 Domain / 规则统一（可选但高收益）**：将 `LinuxDoSiteRules`、`TopicExportEngine` 核心 Markdown 拼装逻辑下沉至 `crates/lindo-core`，Desktop `enhancedReading.ts` / Android / OHOS / iOS 逐步共用同一份结构化规则输出。
  4. **清理双轨开关与废代码**：确认 4 端无任何调用遗留后，移除冗余双轨开关与老旧重复传输代码，补充 CI（`.github/workflows/regression.yml`）覆盖 4 端构建与核心 Rust 契约验证。
- **Phase 5 完成标准**：四端全量验收通过 §8 矩阵，无任何性能或稳定性指标倒退。

---

## §6 无损状态与 Legacy 迁移契约

用户从现有 `v1.1.67`（或更早桌面/安卓/鸿蒙版本）升级至统一 `lindo-core` 版本时，**必须保证 0 数据丢失、0 误清凭据、0 重复导入**：

| 平台 | 旧版存储源 | 高敏凭据位置 | 迁移时机与幂等策略 | 关键防呆契约 |
| --- | --- | --- | --- | --- |
| **Desktop** | 原有 `state.json` / `legacy.json`（Tauri `app_data_dir`） | OS / 现有应用数据目录 `legacy` 读取 | 冷启动自动检测 `lindo_core` 状态文件版本与 `migrated_sources` | 已存在（`legacy.rs`），保留 `op_verified`、`color_scheme_preset`、`enhance_reading` 缺省值补全，失败报错不静默覆盖 |
| **Android** | `SharedPreferences` / DataStore（账号列表、Cookie 元数据、Drafts、PinnedTopics、`NetworkPrefs`） | Android Keystore / `EncryptedSharedPreferences` | 首次启动 `lindo_core` 前先读取旧存储构建 JSON，调用 `lindo_core_import_legacy_state` 并写 `migration_marker_v1` | **高敏 Cookie/Token 仍可保留在原生安全存储或加密迁移**；导入失败绝不删除旧 `SharedPreferences`，下次启动重试 |
| **HarmonyOS** | `@kit.ArkData` `preferences`（`SessionStore.ets` 快照、草稿、Pending OAuth） | `@kit.AssetStoreKit` (`asset`) | 首次启动校验 `AssetReadOutcome` 后执行导入 | **P0 红线**：当 `@kit.AssetStoreKit` 返回 **`AssetReadOutcome.transientFailure`**（如锁屏/密钥服务暂不可用）时，**严禁当作“未登录”触发导入或清空状态**，必须退避重试或保持现状 |
| **iOS** | 既有 `ios-app` `state.json` + Keychain | iOS Security `Keychain` | 已有自动补字段 + `state.json` 原子保存（`try_save_state_to_path`） | 沿用 `lindo-ios` Round 1–3 验证逻辑：`logout` / `switch_saved_account` 失败时回滚内存态并重新广播 `lindo://state-updated` |

**通用迁移规则**：
- `lindo_core_import_legacy_state` 使用 `source_tag`（如 `"android_v1"`、`"harmony_v1"`、`"desktop_legacy"`）记录在 `state.json` 的 `completed_migrations` 集合中，天然幂等；草稿合并严格遵循 `(generation, owner, key)` 较大版本号胜出原则，不覆盖用户升级后新写的草稿。

---

## §7 对抗式审稿反证与八大防回归红线

本节汇总从 `lindo-ios` 3 轮评审与跨 4 端架构分析中提炼的**8 条硬性反回归红线**，GPT 在每一步提交前必须逐条自检证伪：

1. **红线 1 — HarmonyOS 指纹误伤桌面 WebKit 规则**：
   - **反例**：`aarch64-unknown-linux-ohos` 满足 `target_os = "linux"`，若直接复用 `lindo-ios` 的 `#[cfg(any(target_os = "macos", target_os = "ios", target_os = "linux"))]`，HarmonyOS `ArkWeb` 会发送 `WebKitGTK` JA3/H2 指纹，瞬间触发 Cloudflare 403/无限挑战。
   - **强制门禁**：全仓所有 `target_os = "linux"` 判定必须附带 `not(target_env = "ohos")`（见 §4.3 设计 C）。
2. **红线 2 — 持同步锁跨 `.await` 或阻塞 UI 线程导致死锁**：
   - **反例**：在 `host_webview_ffi.rs` 持有 `std::sync::Mutex` 或 `RwLock` 读锁期间 `.await` `oneshot::Receiver`，或 Android JNI / OHOS N-API 在 `MainLooper` 同步等待 `invoke` 返回。
   - **强制门禁**：`PendingWebViewCalls` Map 锁只在 `insert` / `remove` 的几行同步代码内持有并立即 drop；FFI 回调必须通过 `tokio::spawn` + `oneshot` 异步派发；OHOS 后台线程必须经 `napi_call_threadsafe_function` 切换线程。
3. **红线 3 — 销毁期 / 超时后的延迟 WebView 回调导致崩溃或错误记账**：
   - **反例**：`native_webview_call` 28 秒已超时返回并移除 `req_id`，第 29 秒 Android `WebView` 才调回 `lindo_core_complete_webview_command(req_id, ...)`；或页面关闭时 `WebView` 回调失败被计入论坛服务器错误从而误触发 ECH 切节点。
   - **强制门禁**：找不到 `req_id` 一律静默成功丢弃；明确区分 `ERR_WEBVIEW_RECYCLED` / `ERR_HOST_PAUSED` 与真实 HTTP 4xx/5xx/TLS 错误。
4. **红线 4 — CF 验证风暴与切账号/重试状态串台**：
   - **反例**：同时发起的 4 个首页请求同时收到 403 CF，连续弹出 4 次验证；或用户刚完成验证切换了另一个账号，前一个账号挂起的延迟请求恢复并覆盖当前账号的已读/验证态。
   - **强制门禁**：`VerifyCoordinator` 必须保留 **8s 成功豁免窗口**、**5s 同路由回收合并窗口**、`last_observed_watch_signature` 独立字段；所有异步任务回写状态前必须校对 `(account_owner, auth_generation)`。
5. **红线 5 — 非权威载荷误清零未读数 / 乐观已读回退**：
   - **反例**：前端本地缓存、不完整的单条推送或失败的补全响应触发 `NotificationReadCoordinator` 或 `ChatReadCoordinator` 清空 `unconfirmedOverlaidIds` / `locallyReadThrough`，导致用户刚读完的消息或帖子角标闪烁恢复。
   - **强制门禁**：必须保留 `fromAuthoritativeServerPayload` 守护与 `owner` 隔离；所有待同步的 `pendingMarkReads` / `pendingMarkReadIds` 在网络/CF 恢复后自动静默重放。
6. **红线 6 — 大图/附件 Base64 跨 FFI 引发移动端 OOM**：
   - **反例**：手机浏览长图贴时若直接通过 JSON 字符串在 Rust <-> JNI/N-API/Swift 间传输 10 MB 图片的 Base64，峰值内存瞬间翻 3–4 倍触发 Android/iOS 杀进程。
   - **强制门禁**：移动端图片与附件**必须**走 `site_fetch_media_to_file` 落盘接口，Native 图片加载器（Coil/Glide / OHOS `Image` / iOS `UIImage`）直接读取本地文件路径，受 36 MB 缓存配额控制。
7. **红线 7 — 并行 Gradle 与 Android DEX 寄存器溢出（`VerifyError`）**：
   - **反例**：两个脚本或子代理同时执行 `./gradlew`，破坏构建锁；或者在 Compose 内联大量桥接分支使单个 `@Composable` 超过 256 DEX 寄存器（JVM 单测全绿，但 Android 16 真机必崩 `VerifyError`）。
   - **强制门禁**：永远单线程执行 Gradle，优先走 `scripts/fast-verify.sh` 共享锁；任何 `@Composable` 变更必须通过 `scripts/verify_android_bytecode.py`（JVM bytecode `< 62,500`，APK D8 寄存器无截断）。
8. **红线 8 — 擅自修改 7 处锁步版本清单或破坏无 Root Workspace 约定**：
   - **反例**：开发功能过程中顺手改了 `package.json`/`tauri.conf.json`/`Cargo.toml`/`diagnostics.ts`/`build.gradle.kts`/`LinDoDiagnosticLogger.kt` 的版本或新建根 `Cargo.toml` workspace，导致 `scripts/pre-release-check.sh` 失败。
   - **强制门禁**：除非进入正式发版流，**严禁改动 7 个版本清单与 `Cargo.lock` 对齐版本号**；始终保留 3 个独立 `Cargo.lock`。

---

## §8 四端验证矩阵

每一阶段合并前，必须实跑对应作用域验证并记录真实通过用例数（禁止引用缓存/历史数字）：

| 验证目标 | 必须执行的命令 / 检查项 | 通过标准 | 适用阶段 |
| --- | --- | --- | --- |
| **`lindo-core` 核心 + 跨端协调器** | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib` & `--features android-jni` 编译检查 + `cargo clippy --manifest-path crates/lindo-core/Cargo.toml --locked --lib` | 全量单测 0 失败；Clippy 0 errors | Phase 1–5 每次改动 Rust 后 |
| **`native-ech` 指纹与路由** | `cargo test --manifest-path native-ech/Cargo.toml --locked --lib` + 检查 `target_os="linux"` + `target_env="ohos"` cfg 分支单元测试 | 全量通过；OHOS 明确命中 Chromium 指纹、Desktop Linux 命中 WebKit 指纹 | Phase 1, Phase 4 |
| **Desktop Rust & TS** | `scripts/fast-verify.sh --desktop-only`（含 `tsc --noEmit`、`vitest`、`cargo test` desktop-tauri） | TS 类型 0 错 + Vitest 全绿 + `desktop-tauri` Cargo 单测全绿 | Phase 1, Phase 5 |
| **iOS 核心契约 & 无签 IPA** | `scripts/test-ios-core-contract.sh` + `scripts/build_ios_unsigned_ipa.sh --debug --out-dir dist` | 4 套件断言全绿；`xcodebuild` `BUILD SUCCEEDED` + IPA `unzip -tq` 无损 | Phase 1, Phase 5 |
| **Android 编排 & 字节码防线** | `scripts/fast-verify.sh --compose-only --fresh`（加指定 `--ui-tests`）+ `python3 scripts/verify_android_bytecode.py`（有包体加 `--apk`） | JUnit XML 实际 executed 全绿；0 个 `@Composable` 超限/D8 截断 | Phase 3, Phase 5 |
| **HarmonyOS 桥接与回归** | `node scripts/test-harmony-regressions.cjs` + OHOS `aarch64-unknown-linux-ohos` `cargo check/build` + `hvigorw` 构建验证 | JS/ETS 回归全绿；N-API 链接 `liblindo_core.so` 成功且线程安全回调无泄漏 | Phase 4, Phase 5 |
| **全仓发版门禁（最终收口）** | `scripts/pre-release-check.sh` | 7-manifest 锁步校验、TS、Kotlin Compile、`verify_android_bytecode.py --skip-dex` 与受影响栈测试全绿 | Phase 1, Phase 3, Phase 5 |

---

## §9 可直接交付给 GPT / Codex 的完整执行指令（Runbook Prompt）

三处工作树均已就绪（`/Users/lucas/Lushuo/lindo` 在 `main`/`v1.1.67` `c62c878`，`/Users/lucas/Lushuo/lindo-harmony` 在 `feat/harmony-app` `ea46f02` 且工作区干净）。可直接将下方整段 Prompt 复制发送给 GPT / Codex 执行：

```markdown
请作为高级跨端架构与 Rust/Kotlin/ArkTS/Swift 工程师，严格按照项目内规范文档 `docs/plan-2026-12-17-4platform-unified-core.md`（以及根目录 `AGENTS.md`）分阶段落地 Lindo 四端统一 Rust 后端架构（对齐 `main` / `v1.1.67` 正式版基线）。

### 前置强制检查（动手改代码前必须先完成并向我汇报）
1. 确认以下工作树现状，且不要破坏原参考仓库：
   - `/Users/lucas/Lushuo/lindo`（预期在 `main` / tag `v1.1.67` / `c62c878`，只读参考源）
   - `/Users/lucas/Lushuo/lindo-ios`（`feature/lindo-core-ios`，包含 Round 1-3 加固后的 `crates/lindo-core` + `ios-app/`）
   - `/Users/lucas/Lushuo/lindo-harmony`（预期在 `feat/harmony-app` / `ea46f02` 且工作区干净，已含华为应用市场内测更新与 `v1.1.66-beta.4` 网络治理对齐）
2. 请基于 `main`（tag `v1.1.67`，`c62c878`）创建一个新的干净集成 worktree（例如 `/Users/lucas/Lushuo/lindo-unified`，分支名必须使用 `feature/unified-lindo-core`，严禁使用 `codex/...` 命名，也保持 7 个锁步发版版本清单在 `1.1.67` / `210` 不变）。

### 总体目标与铁律
- 最大程度把“网络稳定策略（CF/429/Verify 8s/WebView recycle 5s & 300s）、Discourse API 编排、多账号/草稿墓碑/已读水位协调器（ChatReadCoordinator & NotificationReadCoordinator）、ECH 网关与指纹（native-ech）”统一收敛到 `crates/lindo-core`。
- 严格保持四端 UI（`composeApp`、`harmony-app`、`ios-app`、`desktop-tauri/src`）彼此独立，UI 交互以 Android `composeApp` 为基石对齐；OS WebView JS 执行器、网络变化监听、安全凭据存储（尤其是 HarmonyOS `@kit.AssetStoreKit` `transientFailure` 防护）、安装包自更新保持在各自平台薄适配层。
- 关键红线（每完成一个 Phase 必须对照自检）：
  1. 不要建立根 Cargo workspace，继续保持 `crates/lindo-core`、`native-ech`、`desktop-tauri/src-tauri` 各自 `Cargo.lock` 与 `--locked` 构建。
  2. `native-ech` 与 `platform_bridge.rs` 中凡涉及 `target_os = "linux"` 的 WebKit 指纹/Quirks，必须显式加上 `not(target_env = "ohos")`，绝不能让 HarmonyOS ArkWeb 发送 WebKitGTK 指纹。
  3. `host_webview_ffi.rs` 严禁持锁跨 `.await`；Android JNI（单 `.so` `liblindo_core.so` 合入 `lindo_ech`）和 HarmonyOS N-API（`napi_create_threadsafe_function`）必须把 WebView 调用投递回 UI/Main 线程，移动端图片下载统一走 `site_fetch_media_to_file` 避免 Base64 OOM。
  4. 绝对不要并行运行两个 `./gradlew`；每次改动 Compose 必须确保通过 `scripts/verify_android_bytecode.py`；不要私自 commit/push/tag 或修改未授权的发布文件。

### 执行节奏（按 Phase 推进，每完成一个 Phase 暂停汇报实测结果，等待我确认后再进入下一 Phase）
- 现在先从 **前置检查 + Phase 1（对齐 `main` / `v1.1.67` 合入 `crates/lindo-core`、`ios-app/`、鸿蒙 `native-ech` OHOS 指纹并新增 `host_webview_ffi.rs`）** 开始执行。
- 完成后，按 `docs/plan-2026-12-17-4platform-unified-core.md` 第 §8 节运行 Phase 1 对应的真实测试命令（不引用旧计数），向我报告：
  1) 新建 worktree 与基准 commit 信息；
  2) `v1.1.67`（相对 `v1.1.66-beta.1`）全部差异点（懒加载桥接、`ChallengeLoopDetector` 5m/2 次换线与前台挑战 `rotate_sticky_ip_for_challenge` (`23d3499`)、`op_verified` / `color_scheme_preset` / `enhance_reading`、`win_webview_bridge`）无损保留清单；
  3) `cargo test` / `fast-verify.sh` / `test-ios-core-contract.sh` 的实测输出摘要。
```
