# LinDo 跨端巨型文件拆分与 Agent 排障提效定稿方案

> 适用基线：`release/v1.1.77-beta.3`（`6edd4f2` 定稿） 核心约束：所有拆分采用**语义命名**（严禁 `1/2/3/4`、`Part`、`Utils` 等无意义命名）；本文档可直接提交至仓库作为重构与排障规范。

---

## 1. 总判断与基线状态（最终版 `6edd4f2` / `beta.3` 定稿）

* **代码规模**：总代码 **513,447 行 / 1,018 文件**（相对 `v1.1.76` **+46,763 / +10.0%**，相对 `beta.2` **-329**）。
* **已确认闭环（无需再排进重构 P1）**：
  * Android `NotificationReadCoordinator.kt` 已接入 `MonotonicPersistGate`（4 个 Store 全部覆盖）。
  * `LinDoNetworkStack.kt` 恢复已统一 `persistNow = true`。
  * `TopicLastViewedFloorStore.kt` 已修复仅内存脏写多 `bump` 问题。
  * `net_policy.rs` 已添加 `should_restore_incumbent` 守卫。
  * Harmony `Index.ets` 已无条件清理 `pendingBrowserOAuth`。
* **明确不动 / 不拆项**：
  * `discourse` 域（96 op、14 文件、无状态）已是目标形态，本轮不动。
  * 两端 `LinDoIcons`（脚本同步的路径数据）不拆。
  * 跨端共享抽离范围**排除 `lindo-ui/`**。

---

## 2. 面向 Agent 工作流（日志 → 分析 → 改代码）的 7 项专项优化

### 2.1 目标文件甜点区

* 将单文件甜点区从 `<1500` 行收紧至 **300–800 行**（硬上限 **1,200 行**，各端根装配文件控制在 **`<800`–`1,000` 行**）。
* 目标：确保 AI Agent 在单次上下文窗口内能够完整读取**目标模块 + 对应单测**，消除跨段截断与误判。

### 2.2 Log Tag 与模块名 1:1 映射 + 关联 ID

* **禁用** `[LinDoApp]`、`[MainActivity]`、`[Bridge]` 等过宽泛的大标签。
* 统一采用 **`[domain.subdomain][event]`** 格式，并在关键链路日志中强制附带关联 ID：
  * `session_gen=`
  * `req_id=`
  * `tab_id=`
  * `attempt=`
* 示例：

  ```text
  [net.challenge_classify][soft_429_rehab] session_gen=4 req_id=812 tab_id=main attempt=2 result=rehabilitated
  [webview.renderer][process_terminated] session_gen=4 req_id=- tab_id=api_host attempt=1 grace_ms=30000 loading=true
  ```

### 2.3 仓库内双索引表模板

#### 模板 A：`docs/STATE_OWNERSHIP.md`

```markdown
# LinDo 状态归属与唯一真相源表

| 状态概念 | 唯一真相源 | Owner 模块 | 失效 / 重置触发 | 对应 Log Tag |
| :--- | :--- | :--- | :--- | :--- |
| Session 代次与当前账号 | Rust `crates/lindo-core` | `bridge/session.rs` | 登出、切号、`session_gen` 递增 | `[bridge.session]` |
| `cf_clearance` 与硬/软 429 判定 | Rust `crates/lindo-core` | `net/cf_clearance.rs` / `net/challenge_classify.rs` | 验证轮换、硬挑战命中、重启 | `[net.cf_clearance]` / `[net.challenge_classify]` |
| 验证轮次与冷却窗口 | Rust `crates/lindo-core` | `net/verify_coordinator.rs` | 验证完成、取消、超时 | `[net.verify_coordinator]` |
| WebView 导航与模态瞬态 | 各端单一宿主控制器 | `ApiWebViewHostController` / `OriginNavigationController` / `BridgeRuntimeState` | 进程终止、关窗、路由重置 | `[webview.host]` / `[webview.modal]` |
| 持久化队列（Pin/Floor/Read） | 各端 `MonotonicPersistGate` 包装的 Store | `PinnedTopicsStore` / `TopicLastViewedFloorStore` / `ChatReadCoordinator` / `NotificationReadCoordinator` | `persistEpoch` 推进、账户切换 | `[store.persist]` |
```

#### 模板 B：`docs/LOG_TO_FILE_MAP.md`

```markdown
# LinDo 日志到权威文件与最小测试映射

| 日志前缀 / 报错关键词 | 权威文件 | 最小定向测试命令 |
| :--- | :--- | :--- |
| `[net.challenge_classify]` / `is_challenge_429` | `crates/lindo-core/src/net/challenge_classify.rs` | `cargo test -p lindo-core challenge_classify` |
| `[bridge.session]` / `stale_session` | `crates/lindo-core/src/bridge/session.rs` | `cargo test -p lindo-core session` |
| `[webview.eval]` / `LinDoCoreEval` | `composeApp/src/androidMain/.../webview/ApiWebViewHostController.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "*WebViewHost*"` |
| `[store.pinned_topics]` / `MonotonicPersistGate` | `composeApp/src/commonMain/.../core/site/PinnedTopicsStore.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "*PinnedTopicsStore*"` |
| `[desktop.session]` / `updateDesktopSessionContext` | `desktop-tauri/src/lib/session/desktopSessionContext.ts` | `cd desktop-tauri && npx vitest run sessionContext` |
| `[harmony.verify]` / `clearPendingBrowserOAuth` | `harmony-app/entry/src/main/ets/auth/QrAndOAuthFlowCoordinator.ets` | `bash scripts/run_harmony_tests.sh --local` |
```

### 2.4 文件顶部 10 行契约头模板

每个拆分后的核心模块顶部必须包含以下精简契约注释（≤10 行）：

```text
// @contract
// Owned state:    本模块唯一持有并允许修改的状态（无状态写 "none"）
// Inputs/Events:  外部调用入口或订阅的事件名
// Forbidden:      禁止引入的上层/循环依赖（如 UI 层、跨端私有单例）
// Log tag:        [domain.subdomain]
// Targeted test:  <该模块的最小定向测试命令>
```

### 2.5 跨端同义命名对齐表

| 业务域 | Rust (`lindo-core`) | Android / KMP | Desktop (`desktop-tauri`) | HarmonyOS (`harmony-app`) |
| :--- | :--- | :--- | :--- | :--- |
| Session | `bridge/session.rs` | `core/session/SessionRestoreCoordinator` | `lib/session/desktopSessionContext` / `state/sessionStore` | `auth/AccountSessionCoordinator` |
| Verify Window | `bridge/verify_window.rs` / `net/verify_coordinator.rs` | `policy/VerifyCoordinatorAdapter` / `ui/auth/SiteVerificationSheet` | `components/overlays/ReadingSyncVerifyPill` | `VerifySessionController` / `VerifyFlowController` |
| CF 429 Classify | `net/challenge_classify.rs` | `policy/Cf429ClassifierAdapter` | 委托 Rust core | 委托 Rust core（删除镜像） |
| Topic Detail | `discourse/` (不变) | `core/discourse/TopicDetailRepository` | `lib/topics/Api` / `lib/cache/topicDetailCache` | `TopicService` / `TopicDetailCache` |
| Composer | `discourse/post_write.rs` | `ui/composer/ComposerSheet` | `ComposerModal` | `ComposerOverlay.ets` |
| Notifications | `coordinators/notification_read.rs` | `NotificationReadCoordinator` / `core/discourse/NotificationRepository` | `lib/notifications/Api` / `screens/NotificationsScreen` | `NotificationService` / `NotificationReadQueue` |
| Chat | `coordinators/chat_read.rs` | `ChatReadCoordinator` | `lib/chat/Api` / `screens/MessagesScreen` | `ChatPanelOverlay` |

### 2.6 门面 / Barrel 纪律

* 过渡期保留的 `mod.rs`、`index.ts`、旧 `LinDoNetworkStack.kt` 等门面文件，顶部必须显式标注：

  ```text
  // DO NOT ADD LOGIC: pure re-export / forwarding facade during refactor transition.
  ```
* 门面只允许 `pub use` / `export *` / 单行委托转发，严禁在门面内新增分支、状态、缓存或日志。

### 2.7 消灭隐式状态触发 & 1:1 单测布局

* **消灭隐式触发**：
  * 消除 Desktop 中的 `*Nonce` 触发状态，改为显式 Store action / event。
  * 收敛 Harmony 分散的 `AppStorage`（当前 **71 处**）至明确的 Coordinator / Store。
  * 消除跨模块隐式 `static` 单例。
* **1:1 单测布局**：每个拆分模块配套同名最小定向单测文件与运行命令，确保 Agent 修改后可在 **2 秒内自证**。

---

## 3. 各端巨型文件清单与语义拆分蓝图（完整合并版，无编号拆分）

### 3.1 Rust core & `native-ech` & iOS 原生桥

| 原文件（估算行数） | 语义拆分目标 | 关键备注 |
| :--- | :--- | :--- |
| `crates/lindo-core/src/bridge.rs` (\~15,600 行) | `bridge/{session,verify_window,site_transport,cookie_jar,route_recycle,diagnostics,qr_login,js_transport,media_clipboard,mod}.rs` | **先搬文件、后拆锁**，拆锁单独一轮 PR |
| `crates/lindo-core/src/unified_net_guard.rs` (\~7,400 行) | `net/{challenge_classify,rate_pacer,verify_coordinator,ech_routing,network_history,engine_registry,command_dispatch}.rs` + `stores/{floor_store,pinned_topics,forum_unread}.rs` | 清理跨域混放，与 `net_policy.rs` 收口唯一真相源 |
| `native-ech/src/lib.rs` (\~4,100 行) | `jni_exports.rs` + `c_abi_exports.rs` | 按 ABI 边界分离 |
| `crates/lindo-core/src/net_policy.rs` (\~3,800 行) | 429 分类并入 `challenge_classify`；其余按 `cf_clearance` / `verify_coordinator` / `priority_gate` / `timeouts` 收口 | 避免与 `unified_net_guard.rs` 双轨重复 |
| `crates/lindo-core/src/ffi.rs` (\~2,800 行) | `ffi/{c_abi,command_dispatch,state_persistence,bootstrap,ffi_guard}.rs` | 统一错误返回与 panic 守卫边界 |
| `crates/lindo-core/src/domain_coordinators.rs` (\~1,588 行) | `coordinators/{chat_read,notification_read,bounded_collections}.rs` + `deeplink/route_url.rs` | 按协调域与深链域拆分 |
| `native/ios_webkit_bridge.m` (\~2,167 行) | `ios/{LindoWebKitProxyBarrier,LindoWebKitAuthAndCert,LindoNetworkMonitor,LindoIosSheetController,LindoIosBridgeHost}.m` | 保持 Obj-C 代理与生命周期单一职责 |

### 3.2 Android / KMP

| 原文件（估算行数 / 规模） | 语义拆分目标 | 关键备注 |
| :--- | :--- | :--- |
| `LinDoApp.kt` (29,639 行，149 Composable，459 `mutableStateOf`，根函数约 4,200 行) | `ui/theme/{LinDoThemeTokens,BrandThemeOptions,CategoryColorResolver}`、`ui/navigation/{BackNavigationBridge,SplitPaneShortcutBridge}`、`ui/state/{OverlayState,FeedAndReaderState}`、`ui/root/{LinDoApp(<800行),RootOverlays}`、`ui/home/{HomeFeedScreen,HomeCategoryFilterPanel,HomeTagFilterPanel,CommunityTopicItem}`、`ui/auth/{SiteVerificationSheet,UserApiKeyAuthSheet,AuthAndWebOverlays}`、`ui/notices/SessionNoticesOverlay`、`ui/reader/{ReaderTopBar,ReaderPaneActions,CommunityTopicReaderPane}`、`ui/dialogs/`、`ui/components/`（`lindo-ui` 种子） | 先纯搬移再缩减根函数至 `<800` 行 |
| `LinDoNetworkStack.kt` (\~12,804 行) | `core/session/{SessionRestoreCoordinator,AuthTransitionGuard,OtpSessionFinalizer}`、`core/cf/{ClearanceCookieHygiene,ChallengeLoopDetector,VerificationStartPolicy}`、`core/discourse/{TopicFeedRepository,TopicDetailRepository,PostWriteRepository,NotificationRepository,NotificationMapper,BookmarkRepository,UploadShortUrlResolver}`、`NetworkDiagnostics` | **先门面后删**，门面严禁加逻辑 |
| `MainActivity.kt` (\~7,741 行) | `webview/{ApiWebViewHostController,BridgeOriginDocumentLoader,ApiWebViewNavigationClient}`、`login/{LoginModalController,LoginModalWebViewClient}`、`UploadBridgeChannel`、`NetworkRecoveryMonitor`、`CookieProfileMirror`、`SessionPersistenceWriter` | 剥离 Activity 与 WebView/上传/持久化逻辑 |
| `NetworkPolicyEngine.kt` (\~2,328 行) | 去掉 `Engine` 命名改为适配器：`policy/{JniPolicyBridge,VerifyCoordinatorAdapter,Cf429ClassifierAdapter,AdaptiveTokenBucketAdapter,RequestPacers,PolicyFallbacks}` | 明确权威在 Rust core，Android 仅为适配器 |
| 次级大文件 | `ComposerSheet.kt` (>2,165 行)、`EchGatewayManager.kt` (\~1,582 行)、`ConnectAndActivityEngine.kt` (>1,300 行)、`AndroidLindoWebViewHost.kt` (\~1,273 行)、`PostReplyJumpController.kt` (>1,025 行) | 在 P0/P1 完成后按职责逐个瘦身至 `<800` 行 |

### 3.3 Desktop (`desktop-tauri`)

| 原文件（估算行数 / 规模） | 语义拆分目标 | 关键备注 |
| :--- | :--- | :--- |
| `SecondaryScreens.tsx` (14,201 行，7 个屏幕域) | `screens/{NotificationsScreen,DiscoverScreen,MessagesScreen,SettingsScreen,SearchScreen,ProfileScreen,UpdateNotice,VerificationFaqPanel}` | 纯函数移出 `.ts` |
| `TopicReaderPane.tsx` (9,445 行)、`ComposerModal` (5,934 行)、`EnhancedReadingModal` (5,207 行) | 按视图分区、状态控制器、弹窗/工具栏拆解 | 控制单文件 300–800 行 |
| `App.tsx` (7,022 行，141 `useState`) | 状态先行：`state/{sessionStore,preferencesStore,feedFilterStore,layoutStore}` + `hooks/{useAppBootstrap,useTauriEventBridge}.ts` + `components/overlays/{AppModalsHost,ReadingSyncVerifyPill}.tsx` | **消灭 `*Nonce`**，根装配 `<1,000` 行 |
| `lib/api.ts` (\~6,953 行) | `lib/session/desktopSessionContext`、`lib/bootstrap`、`lib/{topics,posts,notifications,chat,search,drafts,timings}/Api`、`lib/mappers/`、`lib/cache/topicDetailCache` | barrel `index.ts` 过渡 |
| `src-tauri/src/lib.rs` (\~5,873 行) | `commands/{bootstrap,discourse,account,qr_login,preferences}.rs` + `attachments/site_attachment` + `deeplink` | 按 Tauri command 域拆分 |
| `macos_webkit_bridge.m` (\~2,935 行) | `Bridge/NavigationDelegate/VerifyOverlay` | 按职责分离 Obj-C 委托 |
| `win_webview_bridge.rs` & `linux_webview_bridge.rs` | 重复的 8 个 `static Atomic*` 统一收口到 `platform_bridge::BridgeRuntimeState` | 消除双端平台桥状态镜像 |

### 3.4 HarmonyOS (`harmony-app`)

| 原文件（估算行数 / 规模） | 语义拆分目标 | 关键备注 |
| :--- | :--- | :--- |
| `pages/Index.ets` (7,328 行，189 `@State`) | 先搬纯逻辑：`{TopicDetailCache,FeedController,VerifyFlowController,DeepLinkHandler,SplitPaneLayout}` + `home/HomeBootstrapCoordinator`、`auth/{AccountSessionCoordinator,QrAndOAuthFlowCoordinator}`、`update/AppUpdateCoordinator`、`overlays/IndexOverlayHost`，再抽子 struct | 注意 ArkUI `@Prop` 拷贝语义 |
| `TopicDetailView.ets` (5,922 行)、`ProfileTabView.ets` (4,152 行)、`ComposerOverlay.ets` (3,256 行)、`PostRichContent` (2,967 行)、`ChatPanelOverlay` (2,907 行)、`WebModalOverlay.ets` (\~1,787 行)、`PostFloorCard.ets` (\~804 行) | 按头 / 体 / 动作栏 / 状态控制器拆分 | P2 阶段逐个推进 |
| `DiscourseClient.ets` (\~5,047 行) | `{FeedService,TopicService,NotificationService,UserService,SearchService}` + 缓存 `{AvatarCache,UploadShortUrlResolver,TopicBookmarkIdCache,NotificationReadQueue}` | 逐步向 `LindoDiscourseClient` 收口退役双轨 |
| `ArkWebApiBridge.ets` (\~4,073 行) | `{VerifySessionController,ClearanceMirror(或删),CookieJarGateway,OriginNavigationController,RendererExitRecovery,CsrfTokenTracker,ChallengeLoopHint}` | 收紧各控制器边界 |
| `SessionStore` | `{AccountVault,PreferencesStore,ReadingHistoryStore,LocalDraftStore,SearchHistoryStore,TrustedHostsStore}` + `PreferenceBackend` | 拆分持久化职责并统一后端抽象 |
| `AppState.ets` | 名不副实（实为布局常量）→ 改名 `ui/layout/LayoutMetrics` + `ScrollPhysics` | 消除命名误导 |
| `NetworkPolicyEngine.ets` (\~1,904 行) | 优先删镜像，对齐 Rust 适配器语义 | 不再在 ArkTS 重复实现策略判定 |
| 其余核心文件 | `HarmonyLindoWebViewHost.ets` (1,638 行)、`LindoDiscourseClient.ets` (954 行)、`LindoCoreSyncDispatcher.ets` (724 行)、`cpp/lindo_ech_napi.cpp` (\~810 行) | 语义拆分并补齐契约头 |

---

## 4. 统一状态归属总表（建议直接落地为 `docs/STATE_OWNERSHIP.md`）

| 层级 | 状态内容 | 约束与唯一真相源 |
| :--- | :--- | :--- |
| **Core 权威** | `session` 代次、`cf` 票据、429 分类/冷却、验证轮次 | 唯一真相源在 `crates/lindo-core`，各端不得自行维护权威副本 |
| **宿主瞬态** | WebView 导航、渲染进程退出恢复、验证模态显隐 | 单 owner（每端仅由一个 Host/Controller 持有） |
| **UI 状态** | 主题、布局、筛选、弹窗、读楼层、草稿、提示、账号视图 | 各端 UI 层 Store，统一 8 个投影概念 |
| **本地持久化** | 置顶、最后浏览楼层、Chat/Notification 已读进度 | 统一走 `MonotonicPersistGate` / 等价序列化写入门禁（锁外落盘） |
| **内存缓存** | 详情缓存、头像、短链、书签 ID、分类元数据 | 每份缓存必须显式写明 **owner** 与 **失效触发条件** |

---

## 5. 执行优先级与风险防线

### 优先级排期

* **P0（先建规范 + 拆最高痛点）**：
  * 先建立 `docs/STATE_OWNERSHIP.md` 和 `docs/LOG_TO_FILE_MAP.md`。
  * `crates/lindo-core/src/bridge.rs`
  * `LinDoNetworkStack.kt`、`MainActivity.kt`、`LinDoApp.kt`（纯搬移）
  * `desktop-tauri/src/lib/api.ts`、`SecondaryScreens.tsx`
  * 鸿蒙 `pages/Index.ets`、`DiscourseClient.ets`、`ArkWebApiBridge.ets`
* **P1（归位 + Store 化）**：
  * `crates/lindo-core/src/unified_net_guard.rs` 归位
  * 桌面 Store 化（一次只迁一个域）
  * Harmony `SessionStore` 与 `AppState.ets` 重构
  * `desktop-tauri/src-tauri/src/lib.rs`
  * *注：Android `NotificationReadCoordinator.kt` 接入 `MonotonicPersistGate` 已完成，从 P1 剔除。*
* **P2（UI 大屏按 section 拆分）**：
  * `TopicReaderPane.tsx`、`ComposerModal`、`EnhancedReadingModal`
  * `TopicDetailView.ets`、`ProfileTabView.ets` 等按 section 拆分
* **P3（收口与可观测性补齐）**：
  * 纯渲染 / 纯函数文件收口
  * 全仓 Log Tag 规范化与关联 ID 补齐

### 风险防线

1. **拆锁风险 > 拆文件**：涉及 `Mutex` / `synchronized` / 线程边界调整的拆锁操作必须单独开 PR，禁止与纯文件搬移混在同一个提交中。
2. **ArkUI `@Prop` 拷贝语义**：HarmonyOS 拆分 `Index.ets` 与大组件时，严防误用 `@Prop` 导致深拷贝失效或状态不同步，明确单向/双向绑定归属。
3. **单例初始化顺序与循环依赖**：通过顶部 `@contract` 的 `Forbidden` 字段与门面纯转发纪律，严防初始化死锁和环状 import。
4. **验证纪律**：每批只做纯搬移、**不夹带行为改动**；每批执行双审 + 对应端编译 + 最小定向单测验证。