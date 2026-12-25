# LinDo 核心高优先级日志精选索引（权威文件与最小测试映射）

> 适用分支：`release/v1.1.77-beta.4`（基于 `release/v1.1.77-beta.3@6edd4f2`）。
> 定位说明：本表为高频排障场景的**精选入口索引**（非全仓全部日志 Tag 的 1:1 穷举表），每完成一波拆分同步维护路径与最小定向测试命令。

| 日志前缀 / 报错关键词 | 权威文件（完整仓库相对路径） | 最小定向测试命令 |
| :--- | :--- | :--- |
| `[net.cf_clearance]` / `rehabilitate_soft_429` | `crates/lindo-core/src/net_policy/cf_clearance.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib net_policy` |
| `[net.challenge_classify]` / `is_challenge_429` | `crates/lindo-core/src/net/challenge_classify.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd` |
| `[net.verify_coordinator]` / `VerifyCoordinator` | `crates/lindo-core/src/net_policy/verify_coordinator.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd` |
| `[verify.routing]` / `/challenge` 404 | `crates/lindo-core/src/domains/verify_routing.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test verify_bdd` |
| `[bridge.session]` / `stale_session` / `expectedSession` | `crates/lindo-core/src/bridge/session.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test auth_bdd` |
| `[net.screentrack]` / `POST /topics/timings` | `crates/lindo-core/src/domains/screentrack.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test screentrack_bdd` |
| `[discourse.op]` / `unconfirmed` / write error | `crates/lindo-core/src/discourse/types.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test discourse_bdd` |
| `[bridge.js_transport]` / `DESKTOP_HTTP_BRIDGE_TEMPLATE_JS` | `crates/lindo-core/src/bridge/js_transport.rs` | `node scripts/test-desktop-webview-bridge.mjs` |
| `[session.auth]` / passive session expiry | `crates/lindo-core/src/domains/session_auth.rs` | `node scripts/test-passive-session-expiry.mjs` |
| `[ffi.dispatch]` / duplicate `call_id` (`-5`) | `crates/lindo-core/src/ffi/command_dispatch.rs` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --lib ffi` |
| `[ech.gateway]` / DoH / Sticky IP / TLS | `native-ech/src/lib.rs` | `cargo test --manifest-path native-ech/Cargo.toml --locked` |
| `[macos.proxy_network]` / `challenges.cloudflare.com` | `desktop-tauri/src-tauri/native/macos/LindoMacProxyAndNetwork.m` | `cargo test --manifest-path crates/lindo-core/Cargo.toml --locked --test routing_bdd` |
| `[ios.bridge_host]` / `LindoIosBridgeHost` | `crates/lindo-core/native/ios/LindoIosBridgeHost.m` | `cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim` |
| `[webview.host]` / `installBinaryBridgeHelperJs` | `composeApp/src/androidMain/kotlin/do_/linux/lindo/webview/ApiWebViewHostController.kt` | `cd desktop-tauri && npx vitest run src/__tests__/androidBinaryRecovery.test.ts` |
| `[webview.upload]` / `uploadOnce` | `composeApp/src/androidMain/kotlin/do_/linux/lindo/UploadBridgeChannel.kt` | `scripts/fast-verify.sh --compose-only` |
| `[store.session]` / `restoreSessionFromDisk` | `composeApp/src/androidMain/kotlin/do_/linux/lindo/SessionPersistenceWriter.kt` | `scripts/fast-verify.sh --compose-only` |
| `[webview.network_recovery]` / `handleNetworkRestoreRecycle` | `composeApp/src/androidMain/kotlin/do_/linux/lindo/NetworkRecoveryMonitor.kt` | `scripts/fast-verify.sh --compose-only` |
| `[login.modal]` / `AndroidWebLoginModal` | `composeApp/src/androidMain/kotlin/do_/linux/lindo/login/LoginModalController.kt` | `scripts/fast-verify.sh --compose-only` |
| `[discourse.notifications]` / `drainPendingNotificationReadsAsync` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/discourse/NotificationRepository.kt` | `scripts/fast-verify.sh --compose-only` |
| `[discourse.upload_short_url]` / `resolveUploadShortUrlSingleFlight` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/discourse/UploadShortUrlResolver.kt` | `scripts/fast-verify.sh --compose-only` |
| `[store.persist]` / `MonotonicPersistGate` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/MonotonicPersistGate.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "do_.linux.lindo.core.CoreDomainBddContractTest"` |
| `[store.pinned_topics]` / `PinnedTopicsStore` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/site/PinnedTopicsStore.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "do_.linux.lindo.core.CoreDomainBddContractTest"` |
| `[store.floor]` / `TopicLastViewedFloorStore` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/site/TopicLastViewedFloorStore.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "do_.linux.lindo.core.CoreDomainBddContractTest"` |
| `[store.chat_read]` / `ChatReadCoordinator` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/network/ChatReadCoordinator.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "do_.linux.lindo.core.CoreDomainBddContractTest"` |
| `[store.notif_read]` / `NotificationReadCoordinator` | `composeApp/src/commonMain/kotlin/do_/linux/lindo/core/network/NotificationReadCoordinator.kt` | `./gradlew :composeApp:testDebugUnitTest --tests "do_.linux.lindo.core.CoreDomainBddContractTest"` |
| `[desktop.session]` / `sessionGeneration` | `desktop-tauri/src/lib/session/desktopSessionContext.ts` | `cd desktop-tauri && npx vitest run src/__tests__/verificationRecovery.test.ts` |
| `[desktop.pinned_topics]` / `usePinnedTopics` | `desktop-tauri/src/hooks/usePinnedTopics.ts` | `scripts/fast-verify.sh --desktop-ts-only` |
| `[desktop.profile.feedback]` / `AuthorFeedbackModal` | `desktop-tauri/src/screens/profile/AuthorFeedbackModal.tsx` | `scripts/fast-verify.sh --desktop-ts-only` |
| `[desktop.qr_login]` / QR login deep link | `desktop-tauri/src/screens/AuthModals.tsx` | `cd desktop-tauri && npx vitest run src/__tests__/qrLogin.test.ts` |
| `[desktop.feed_signals]` / `useFeedUiSignals` | `desktop-tauri/src/state/feedFilterStore.ts` | `cd desktop-tauri && npx vitest run src/__tests__/feedResume.test.ts` |
| `[desktop.ui]` / WebKit layout | `desktop-tauri/src/App.tsx` | `cd desktop-tauri && npx vitest run src/__tests__/linuxWebkitRenderingFix.test.ts` |
| `[desktop.rust]` / Tauri commands | `desktop-tauri/src-tauri/src/commands/mod.rs` | `cargo test --manifest-path desktop-tauri/src-tauri/Cargo.toml --locked --lib` |
| `[harmony.verify]` / `clearPendingBrowserOAuth` | `harmony-app/entry/src/main/ets/auth/QrAndOAuthFlowCoordinator.ets` | `bash scripts/run_harmony_tests.sh --local` |
| `[harmony.bridge.cookie_jar]` / `purge_clearance` | `harmony-app/entry/src/main/ets/core/network/bridge/CookieJarGateway.ets` | `./scripts/build_host_core_napi.sh && node scripts/test-harmony-regressions.cjs` |
| `[harmony.storage.vault]` / `clear_blocked` | `harmony-app/entry/src/main/ets/core/storage/AccountVault.ets` | `./scripts/build_host_core_napi.sh && node scripts/test-harmony-regressions.cjs` |
| `[harmony.topic.timings]` / `TopicTimingsQueue` | `harmony-app/entry/src/main/ets/pages/topic/TopicTimingsQueue.ets` | `./scripts/build_host_core_napi.sh && node scripts/test-harmony-regressions.cjs` |
| `[harmony.parity]` / ArkWeb bridge probes | `harmony-app/entry/src/main/ets/core/network/ArkWebApiBridge.ets` | `./scripts/build_host_core_napi.sh && node scripts/test-harmony-parity-probes.cjs` |
| `[harmony.napi]` / ArkTS compile & ELF | `harmony-app/entry/src/main/cpp/lindo_ech_napi.cpp` | `node scripts/test-harmony-static-gates.mjs` |
