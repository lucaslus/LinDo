# Lindo 鸿蒙邀请测试版更新手册

仅适用于 AppGallery 的 `do.linux.lindo.preview`。用户打开应用后，Lindo 会在首页加载成功后检查，回到前台时也会检查。同一进程内自动检查间隔为 30 分钟。「我的 → 检查更新」可主动刷新，仍遵守服务器限流。无需接入 Push Kit。

## 首次启用

1. 首先把[关闭状态的配置文件](../website/public/harmony-version.json)随网站发布。目前 [Pages 工作流](../.github/workflows/website.yml)从 `main` 构建。只发布这份文件即可，无需将鸿蒙客户端合入主分支。确认 [线上地址](https://lucaslus.github.io/LinDo/harmony-version.json)直接返回 HTTP 200 和预期 JSON。
2. 发布首个包含检查逻辑的预览包，使用原 AppGallery 应用、签名和递增的版本码。201 和 205 没有这个检查逻辑，需通过原有邀请测试渠道通知用户安装首个支持版本。
3. 在下一次有更高版本的测试任务可用时，按下节启用提醒。无需给当前最高版本发送自己的更新提醒。

## 每次发布

1. 提交更高 `versionCode` 的测试包，选择原测试群组。审核中维持当前有效配置。如果旧任务已结束，先关闭提醒。
2. 仅在后台显示「测试中」且原群组账号可以看到并安装目标版本时更新配置。核对包名、版本码、任务分享链接的 `taskId`、起止时间和更新说明。资格由华为校验。配置面向同包名的所有安装者，无法判断个人测试资格。仅面向部分群组的版本不宜开启全量提醒。
3. 在内部测试机用原群组账号验证 [App Linking](https://developer.huawei.com/consumer/cn/doc/harmonyOS-faqs/appgallery-kit-faq-0002/) 能打开对应任务。若无法直达，验证「华为应用市场 → 应用尝鲜 → Lindo」路径。邀请测试页可能显示「安装」，请实际确认覆盖安装后登录状态、个人设置和草稿保留。不要引导用户卸载旧版。
4. 更新 `website/public/harmony-version.json` 并发布网站。核对远端内容与本地一致，使用上一个支持检查的版本手动刷新，再用新版验证不会提示自身。

以下为虚构示例，任务 ID 和日期必须换成华为后台的实际值。时间采用 UTC 秒精度，例中的 02:00 对应北京时间 10:00。开始时间包含在内，结束时立即失效。

```json
{
  "schemaVersion": 1,
  "bundleName": "do.linux.lindo.preview",
  "channel": "appgallery-preview",
  "enabled": true,
  "versionCode": 1001207,
  "versionName": "1.1.66-beta.4",
  "taskId": "0123456789abcdef0123456789abcdef",
  "startsAt": "2026-12-18T02:00:00Z",
  "endsAt": "2027-01-17T02:00:00Z",
  "releaseNotes": ["优化折叠屏阅读布局", "修复部分网络环境下的加载问题"]
}
```

- 使用鸿蒙安装包的整数版本码，不能用构建号代替。版本名称只用于显示。
- 本通道支持 32 位十六进制任务 ID。发布文件是公开的，禁止放入邀请码、完整邀请链接、账号、凭据或个人信息。客户端只拼接华为官方的测试页地址。
- 文件不超过 16 KiB。更新说明用纯文本，最多 6 条，每条不超过 120 个 UTF-16 代码单元。
- 「稍后」收起提醒。「跳过此版本」记住该版本码，仍可手动检查。前往应用尝鲜时会重新获取清单。目标发生变化时需再次确认。手机离线、配置无效或已撤回时不会跳转。

## 关闭提醒和验证

将文件恢复为以下内容并重新发布。不要删文件，否则用户手动检查会看到获取失败。网站部署和 CDN 缓存可能有延迟。若包有严重问题，同时在华为后台停止对应测试，避免仍持有旧链接的人继续安装。关闭提示不会停止华为测试任务，也不会回滚已安装的包。

```json
{
  "schemaVersion": 1,
  "bundleName": "do.linux.lindo.preview",
  "channel": "appgallery-preview",
  "enabled": false
}
```

在鸿蒙分支仓库根目录运行以下检查。第一条覆盖 ArkTS 单测、模拟网络和跳转场景。第二条只比较已发布的线上配置，不执行上传。

```sh
bash scripts/run_harmony_tests.sh --local
curl --fail --silent --show-error https://lucaslus.github.io/LinDo/harmony-version.json | cmp - website/public/harmony-version.json
```

参考[华为邀请测试参与方式](https://developer.huawei.com/consumer/cn/doc/App/agc-help-appgallery-invite-testuser-0000002292624413/)及[应用内更新限制](https://developer.huawei.com/consumer/cn/doc/harmonyOS-faqs/appgallery-kit-faq-0006/)。
