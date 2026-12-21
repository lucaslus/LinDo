# 鸿蒙头像加载优化与前后对比

2026-12-17 · 本地 `feat/harmony-app` · 安卓参照 `v1.1.66-beta.2`（`2f4a43f`）

最容易看到改善的是从图多的长帖快速切回列表。按单次响应 100 ms 回放，离开旧页时尚未发出的 12 个正文图请求全部撤销，新列表首个静态头像从 2383 ms 提前到 100 ms。没有其他图片抢占时，两版 6 个头像都在 100 ms 就绪。现有证据能量化鸿蒙排队的改善，真机与安卓的上屏差距仍需实测。

## 为什么慢，改了什么

旧版的 6 个下载位由所有图片共享。主站正文、动图和标准表情占满下载位后，即使 ArkWeb 还在给前台接口让行，CDN 头像也得排队等。列表复用只丢弃过期回调，旧请求还会继续。内存只存文件地址，热命中也要同步访问文件系统。

| 级别 | 已完成的修改 | 保护条件和取舍 |
| --- | --- | --- |
| P0 | [调度队列](../harmony-app/entry/src/main/ets/core/network/ImageDownloadQueue.ets)给静态头像预留两个下载位 | 总并发上限 8，同域上限 6。共享 CDN 上普通图最多 4 个。连续调度 4 个头像后优先选可执行的普通图，避免正文饥饿。没有头像时，共享 CDN 上的普通图峰值也受限。 |
| P0 | [头像组件](../harmony-app/entry/src/main/ets/components/SmartAvatar.ets)先显示静态缩略图，再加载动画 | 缩略图缺失或失败时允许动图兜底。切后台、滚动暂停和轻量模式沿用原开关。 |
| P0 | [图片组件](../harmony-app/entry/src/main/ets/components/EchImage.ets)、[聊天](../harmony-app/entry/src/main/ets/components/ChatPanelOverlay.ets)和[帖子表情](../harmony-app/entry/src/main/ets/components/PostRichContent.ets)离屏或换源时取消订阅 | 同一地址只查盘和下载一次。最后一个订阅者离开才取消排队。已发出的请求可以完成并缓存，回到可视区补加载。 |
| P1 | [图片缓存](../harmony-app/entry/src/main/ets/core/network/EchImageCache.ets)将内置标准表情转到官方 CDN | 限定格式和路径，仅允许无参数或版本参数。自定义上传、私有附件和签名地址保留原路径。与主站共用 429 和验证冷却规则。 |
| P1 | [解码缓存](../harmony-app/entry/src/main/ets/core/network/AvatarMemoryCache.ets)复用公开静态头像的 PixelMap，异步查盘、写临时文件并原子替换 | 按最近使用顺序淘汰，最多 8 MiB 或 160 项。只尝试不超过 1 MiB、288 × 288 的缩略图，排除 GIF。解码不兼容时回退文件地址。损坏的头像缓存只重新下载一次。 |
| P1 | [诊断模块](../harmony-app/entry/src/main/ets/core/diagnostics/DiagnosticLogger.ets)和[诊断面板](../harmony-app/entry/src/main/ets/ui/DebugDiagnosticsSheet.ets)增加 `Avatar(60s)` | 最近一分钟最多 160 个已完成样本，含成功和失败，取消不计入。内存统计，不记录地址、账号或用户名。可在面板查看、复制简报或导出完整报告。 |

安卓 [SmartAvatarAndBadges.kt](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/ui/components/SmartAvatarAndBadges.kt#L121) 和鸿蒙都按 60 dp/vp 分界请求 144、288 两档，复用同一个静态地址。[安卓网络层](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/commonMain/kotlin/do_/linux/lindo/core/network/LinDoNetworkStack.kt#L4115-L4144)允许全局 18 个请求、同域 6 个。[安卓 Coil](https://github.com/lucaslus/LinDo/blob/v1.1.66-beta.2/composeApp/src/androidMain/kotlin/do_/linux/lindo/MainActivity.kt#L1778-L1787)为全部图片配置了 22% 的内存预算及 128 MiB 磁盘缓存。鸿蒙同时存在 ArkWeb 和 NetStack，采用更保守的总并发和独立缩略图预算。两端配置仍有区别。

## 同条件回放

[回放脚本](../scripts/test-harmony-avatar.cjs)对修改前保存的鸿蒙源码快照和修改后工作区分别运行。使用真实的头像规则、组件加载方法、缓存、队列、ArkWeb 让行与限速代码。以虚拟时钟控制网络往返，用内存替身模拟文件系统和 ImageKit。表中是 6 个不同的静态头像从发起到最后一个图片源绑定就绪的毫秒数，每格为优化前 → 优化后。两轮三档回放结果一致。

| 图片负载 | 每请求 50 ms | 每请求 100 ms | 每请求 300 ms |
| --- | ---: | ---: | ---: |
| 只加载头像 | 50 → 50 | 100 → 100 | 300 → 300 |
| 前面有 6 个标准表情 | 760 → 100 | 960 → 200 | 1622 → 600 |
| 前面有 6 张主站正文图 | 760 → 150 | 960 → 300 | 1622 → 900 |
| 前面有 6 张主站 GIF | 760 → 150 | 960 → 300 | 1760 → 900 |
| 切走旧页，12 张主站正文图还在等前台接口 | 2523 → 130 | 2783 → 180 | 3623 → 380 |
| 切走旧页，24 张同域 CDN 图已开始排队 | 250 → 100 | 500 → 200 | 1500 → 600 |
| 6 个头像各自带动画 | 150 → 50 | 300 → 100 | 900 → 300 |

- 100 ms 档的首个头像在标准表情、正文、GIF 三种争用下均由 760 ms 提前到 100 ms。切走主站旧页时总请求数从 18 降到 6，切走 CDN 旧页时从 30 降到 10，后者保留 4 个已发请求。
- 6 张热头像的同步文件检查由 6 次降到 0 次，命中内存时下载与重新解码均为 0。仅磁盘命中时，旧版 6 次同步访问和 6 次同步取属性改成 6 次异步取属性。替身没有模拟读写和解码耗时，因此不换算节省的毫秒数。
- 10 个组件请求同一头像，1 个提前退出。两版均只下载 1 次。新版只查盘和解码各 1 次，其余 9 个组件全部成功绑定。
- 60 个头像、20 个同域表情和 5 张其他域名的图片混合加载，85 个全部完成，峰值总并发 8、单域 6。普通图在全部头像完成前已获得下载机会。

回放不包含真机网络波动、真实磁盘耗时、系统图片解码成本、动画首帧和最终绘制。用以下命令可重跑当前版本，也可将对应旧工作区的 `entry/src/main/ets` 目录作为脚本第一个参数做对照。

```sh
for ms in 50 100 300; do
  LINDO_AVATAR_MOCK_MS=$ms node scripts/test-harmony-avatar.cjs
done
bash scripts/run_harmony_tests.sh --local
bash scripts/run_harmony_tests.sh --build-ohostest
```

## 真机验收口径

对同一账号、同一话题、相同网络分别录制安卓与鸿蒙首屏、快速滚动返回、缓存再次打开三组操作。每组分别看第一个和第六个头像上屏的时间，分开比较冷缓存与热缓存。长帖同时检查正文图、表情和动画是否出现延迟。设备跑完后一分钟内复制鸿蒙诊断简报。

`ok` 表示成功数与总样本数，`memory / disk / net / shared / local` 为来源计数。`totalP95Ms` 是成功样本从组件加载到 ArkUI 完成回调的第 95 百分位。各阶段均值单独统计，`queue` 和 `fetch` 统计发起下载流程的样本，`fetch` 包含底层通道等待与重试。`io` 和 `decode` 统计磁盘及网络来源。`render` 从绑定图片源计到 ArkUI 完成回调，文件回退时也包含系统解码。各列分母不同，不宜相加推算总时间。

## 回归测试与构建记录

- 鸿蒙本地 Hypium 实跑 47/47 通过，离线业务回归和头像回放通过。覆盖共享订阅、列表复用、账号切换、清缓存、短写、解码失败、损坏缓存单次恢复、内存淘汰、CDN 范围、限流、验证冷却、诊断数据以及聊天、正文、展开引用的离屏取消与恢复。新版额外按单次响应 25 ms 和 1000 ms 跑过两档边界测试。
- 安卓参照工作区用 `scripts/fast-verify.sh --compose-only --ui-tests PostImageRecoveryTest,InlineReplyMediaUiTest,LightweightThemeAndMascotUiTest --fresh` 复跑，JVM 单测 645/645、定向界面测试 22/22 均实际执行并通过，JVM 字节码和 APK DEX 扫描通过。首轮单测 644/645，`CommunityActionsTest.passiveReadRejectsRateLimitsEmptySuccessAndUnverifiedSessions` 失败，字节码扫描时找不到 `SessionReseedGuard.class`。首轮定向界面测试 22/22、DEX 扫描通过。两处失败在复跑中都未复现。本轮未修改安卓源码。
- `git diff --check`、脚本语法、报告中的 21 组对比值、文件链接、包大小及 SHA-256 校验通过。

主包和测试包均为本地签名调试构建，ZIP CRC 均通过，两个包中的 arm64-v8a 与 x86_64 动态库均与 SDK 产物及独立去符号结果相符。73 条 ArkTS 警告按文件与文本对比无新增。HDC 与 DevEco 模拟器列表均为空，未执行设备用例。

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| `entry-default-signed.hap` | 25,421,047 | `014eb3feba07b09db66248f0b28094ad80a0b058910176fc3ca95d3413fe93d7` |
| `entry-ohosTest-signed.hap` | 11,171,731 | `99cda981b9c9d9e58d5a5ed7490a1b4c339bcf2fbc3ab97b0c56bc3e8f2e09cc` |
