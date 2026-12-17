# Lindo 鸿蒙端代码评审委托

2026-12-17 · 评审对象为 `feat/harmony-app` 本地工作区 · 安卓行为参照 `v1.1.66-beta.2`（`2f4a43f`）

**请独立检查这批改动能否解决用户反馈，并找出引入的回归。** 优先审头像加载、杀进程重启、账号隔离和 Connect 阅读上报，再对照安卓检查聊天、楼层和首页。请先给出有代码或复现证据的问题，暂不改代码。最终分别给出代码能否合入、真机体验是否验收通过两个结论。

## 一、改动目的与比较基线

- **头像和长帖**。减少正文图、表情、动图抢占下载位造成的头像迟到。快速滚动时减少无效任务，返回时复用已解码缩略图，同时保护正文可读性、内存和限流。
- **稳定性与数据正确性**。修复结束后台进程后首页必须点重试、ArkWeb 退出时回调失效、切号后旧请求污染当前状态等风险。核实在线、浏览、阅读时长和已读回执的触发条件与服务端确认。
- **界面与操作**。按安卓 beta 核对位置、触控范围、键盘避让和状态变化。重点复查心形偏右、首页仍显示“分类”、聊天表情露出短码、折叠屏误分栏及长帖卡顿。

| 评审视角 | 如何比较 |
| --- | --- |
| 整体改动 | 鸿蒙基线 `5acf04ed738bf7d9cf325ddf686fc8640c30f148` 到本地待审快照，含此前已有的未提交修改。评审包的 `harmony-source.patch` 含 109 个文本文件，其中 42 个新增。只看分支 HEAD 或普通 `git diff` 会漏项。 |
| 本轮头像 P0/P1 | 先读 `avatar-only.patch`，它对比优化前后 10 个 ArkTS 文件。再读完整差异中的队列单测、回放脚本和测试入口。头像差异已包含在整体结果中，请勿叠加应用两个补丁。 |
| 安卓行为 | 固定参照标签中的 [头像组件](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/ui/components/SmartAvatarAndBadges.kt)、[网络栈](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/core/network/LinDoNetworkStack.kt)、[活跃与阅读](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/core/connect/ConnectAndActivityEngine.kt)、[首页与楼层](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/ui/LinDoApp.kt)及[聊天](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/ui/ChatPanel.kt)。不把安卓本地未发布修改作为基准。 |

## 二、重点范围与通过标准

以下路径相对 `harmony-app/entry/src/main/ets/`。请沿着“触发操作 → 等待中的状态变化 → 回调落地 → 失败清理”检查，尤其留意在每个异步等待点切号、切页、清缓存或退后台的情况。

### 1. 头像专项

| 入口 | 必查场景与通过条件 |
| --- | --- |
| P0 · `core/network/ImageDownloadQueue.ets`、`EchImageCache.ets` | 正文图先占满普通下载位时，静态头像仍能启动。全局最多 8 个、同域最多 6 个，共享 CDN 普通图最多 4 个。持续滚动时普通图仍能完成。检查同一地址从普通图提升为头像、取消、异常退出时的计数和释放。 |
| P0 · `components/SmartAvatar.ets`、`EchImage.ets` | 静态图先显示，动图首帧就绪再切换。静态失败时动图仍可兜底。滚动暂停、轻量模式、后台和恢复前台时无双影或空白。列表单元从 A 换到 B 后，A 的迟到回调不能覆盖 B。 |
| P0 · `ArkWebApiBridge.ets`、`ChatPanelOverlay.ets`、`PostRichContent.ets` | 10 个视图请求同一头像，退出 1 个，剩余 9 个均可显示，只下载、解码各 1 次。最后一个订阅者离开时，未派发的任务不再发包。回滚后正文、聊天和展开引用中的图片能恢复。 |
| P1 · `EchImageCache.ets`、`NetworkPolicyEngine.ets` | 仅公开标准表情按允许的路径及参数转 CDN。自定义上传、签名链接、私有附件保留正确来源和凭据边界。429、验证或冷却期间不能通过换通道绕过限制，不能拉起前台验证。 |
| P1 · `AvatarMemoryCache.ets`、`EchImageCache.ets` | 热命中零查盘、零下载、零重复解码。小尺寸公开静态头像缓存上限 8 MiB、160 项，检查两者先到者生效。清缓存与在途写入竞态不能使旧数据重新生效。短写不发布残缺文件，坏缓存只补取一次，淘汰不破坏正在显示的图。 |
| P1 · `core/diagnostics/DiagnosticLogger.ets`、`ui/DebugDiagnosticsSheet.ets` | 核对 `Avatar(60s)` 成败、来源、P95 和分段耗时。取消不计失败，共享请求不重复算下载。面板、复制简报和完整导出均可查。新增指标不得含用户名、地址、令牌或消息正文。 |

**性能判定**。先用 50、100、300 ms 固定响应回放检查调度。100 ms 档下，6 个头像全部绑定的当前参照值为纯头像 100 ms、前置 6 个标准表情 200 ms、前置 6 张正文图 300 ms、离开仍有 12 张正文图等待的旧页 180 ms。同步检查正文图完成时间，避免把等待从头像转移到正文。

真机建议用同账号、同帖、同网络、可比窗口和同类构建，分别测鸿蒙旧版、新版与安卓。区分清缓存首开、杀进程后有磁盘缓存、进程内热返回三种状态。每组建议至少 5 轮，提供原始记录和中位数，记录首个及第六个头像可见时间、失败数、正文加载、掉帧与内存峰值。若新版重复慢于安卓或正文、内存明显回退，请列明差值和复现条件。离线绑定耗时不能证明最终上屏速度。没有双端数据时将“与安卓等速”标为待验证。

### 2. 全链路回归

| 范围与代码入口 | 必查场景与通过条件 |
| --- | --- |
| 杀进程重启 · `pages/Index.ets` 的 `coldFeedRecoveryAvailable`、`core/network/ArkWebApiBridge.ets`、`components/HiddenApiWebHost.ets`、`entryability/EntryAbility.ets` | 已登录，保留应用数据，结束进程后重开。注入慢会话和乱序响应，正常网络首屏无需手动重试，真实切号仍丢弃旧响应。仅符合条件的首次首页 GET 遇 0、502、503、504 可在 400 ms 后恢复一次。401、403、429、验证、切号和后台不得误重试。另测渲染进程退出、窗口销毁、回前台，无未处理异常、重复弹验证或悬挂请求。 |
| Connect · `pages/TopicDetailView.ets` 的 `TopicTimingsQueue`、`DiscourseClient.sendTopicTimingsWithResult`、`ArkWebApiBridge.ets` | 登录前台真实交互才带在线标记，静默预取不计浏览。检查主动访问的 `track_visit`、追踪头及 `POST /topics/timings` 中话题、楼层和毫秒数。两层同屏 1 秒、后台 600 秒、再读 1.1 秒，话题合计 2100 ms，每层各 2100 ms。验证长静置、429、切号和 HTML 登录页返回 200，防漏报、重复算和串号。需另附真实阅读回执及同账号 Connect 更新前后统计。等级由服务端计算，记录强杀前最后一批未发送数据可能丢失的边界。 |
| 聊天 · `components/ChatPanelOverlay.ets`、`ui/ChatComposerToolsSheet.ets`、`state/AppState.ets`、`core/site/LinuxDoEmojiCatalog.ets` | 键盘弹出后只留 8 vp，收起恢复安全区。底部跟随新消息，上翻不跳底。输入法候选、多行、附件、引用、切房及切号均不串内容。末条真正可见且无遮挡 450 ms 后复核再报已读。临时失败最多共 3 次，尊重冷却。气泡、摘要与引用显示 🥰、👍、🫡，代码、网址、复制和发送原文不被误改。 |
| 楼层及点赞 · `components/PostFloorCard.ets`、`pages/TopicDetailView.ets`、`DiscourseClient.toggleReaction` | 常规操作位 48 × 48，书签位宽 36。心形中心距操作组右边界，基础组合 120、加 Boost 为 168、再加书签为 204 逻辑单位。检查锁帖、本人、访客、撤销、楼中楼、窄屏和首访未读点。同一楼层连续点击及跨入口点击只允许一个在途操作，切号后不补发。 |
| 首页、搜索和折叠屏 · `ui/FeedToolbar.ets`、`FeedTagFilterPanel.ets`、`components/GlobalSearchOverlay.ets`、`state/AppState.ets` | 默认入口依次为九宫格、标签、刷新、布局。分类和标签面板互斥，筛选可叠加。四按钮同排、等宽且相邻，设备用例允许边界差 1 px。展开竖屏折叠机保持单栏，普通平板按规则分栏。中文组词不发搜索，后台查询带 `Discourse-Background: true`，切范围后过期结果不回填。 |
| 其他业务和平台边界 | 抽查消息分页与阅读位置、长帖索引和跳楼、个人页主题、书签草稿、通知及导出。复核 `core/storage/SessionStore.ets`、`core/links/DeepLinkPolicy.ets`、更新流程、`entry/src/main/module.json5`、N-API 和 `native-ech/src/`，检查账号隔离、外链与权限边界、代理失败回退、敏感信息脱敏及调试和发布架构配置。 |

**像素验收**。建议至少看 320、344、345、390 逻辑宽度及分栏，覆盖深浅色、大字号和横竖屏。固定可用宽度、密度、字体缩放、安全区与按钮组合，提供双端截图，标出中心坐标、触控框、文字基线和截断位置。不能直接将不同密度的物理像素相减。四按钮的 1 px 标准只适用于该设备用例。

## 三、证据与评审结论

在鸿蒙根目录执行 `bash scripts/run_harmony_tests.sh --local`。构建测试包用 `bash scripts/run_harmony_tests.sh --build-ohostest`。在指定测试设备执行 `bash scripts/run_harmony_tests.sh --device <TARGET_ID>` 会安装主包和测试包，请使用允许覆盖安装的设备。评审包只包含源码差异，构建需完整工程和对应原生库。

已有记录为本地 Hypium 47/47、离线业务检查和头像回放通过，两个签名调试包已构建，73 条既有 ArkTS 警告。5 个设备用例只编译过。真机崩溃率、进程回收、输入法动画、像素对照、双端头像速度与 Connect 后台入账均未获实机证明。请检查测试替身是否遗漏真实生命周期、系统解码和限流。

| 建议分级 | 判定与处理 |
| --- | --- |
| P0 | 崩溃、正常网络无法进入、跨账号读写、凭据泄漏、错误发送或不可逆数据损坏。建议阻断合入。 |
| P1 | 核心交互错误、漏报或重复上报、误标已读、头像错图或持续排队、明显性能回退、键盘遮挡关键操作。建议修复后复审，未解决前不建议发布。 |
| P2 | 不影响操作的间距、字形、配色偏差及一般可维护性问题。记录差值和后续处理建议。 |

**请按严重度排序返回问题。** 每条给出文件与行号、触发前提、最小复现步骤或异步时序、预期与实际、影响范围、截图或脱敏日志、建议修法及回归用例。区分本轮引入、历史遗留、平台差异和待验证风险。无问题也请列出覆盖范围、未执行项及缺失证据。未验证项单列，避免把推测写成已复现缺陷。

附录可查 [头像性能与回放数据](harmony-avatar-performance-2026-12-17.md)、[逐页 UI 尺寸](harmony-ui-review-2026-12-17.md)、[用户反馈、问题记录与 Connect 口径](harmony-android-beta-review-2026-12-17.md)。
