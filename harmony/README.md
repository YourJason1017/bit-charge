# 北理充电 · 原生鸿蒙

本目录是可独立打开的 ArkTS、ArkUI 工程，面向 HarmonyOS 5.0.0（API 12）及以上手机和平板。入口为 `entry/src/main/ets/entryability/EntryAbility.ets`。兼容 Android 的旧设备可以使用 [Android 版](../android/)，不需要此 HAP。

## 下载和测试

1. 登录 GitHub，进入 [HarmonyOS 构建记录](https://github.com/YourJason1017/bit-charge/actions/workflows/harmony.yml)，选择绿色的成功任务。
2. 下载 Artifacts 中的 `BitCharge-HarmonyOS-4.6`，解压后可见 `BitCharge-HarmonyOS-4.6-unsigned.hap` 和 SHA-256 校验文件。Actions 压缩包只用于传输。
3. 使用匹配的 DevEco Studio 打开本目录，选择 HarmonyOS 手机模拟器后运行 `entry`。调试真机需要开发者自行配置签名。连接调试设备后在 Project Structure → Signing Configs 中配置自动签名，再选该设备运行。详见[华为调试说明](https://developer.huawei.com/consumer/cn/doc/app/agc-help-debug-overview-0000001955332054/)。
4. 未签名 HAP 不能直接发给朋友点开安装。请将调试证书、Profile、密钥与本机路径保留在私人环境，避免把带签名配置的构建文件提交到公开仓库。

## 构建

[独立工作流](../.github/workflows/harmony.yml) 在 main 分支更新本目录或工作流时触发，也可手动运行。它在 GitHub 托管的 Linux x64 环境里编译和校验 HAP，成功产物保留 14 天。工作流没有写入仓库的权限，不申请签名，不查询真实设备。

CI 采用 JDK 17 和 [HarmonyOS 命令行工具 6.1.1.280 的社区镜像](https://github.com/ErBWs/ohos-sdk/releases/tag/6.1.1.280)。下载分片在解压前按照仓库固定的 SHA-256 校验。校验可识别镜像内容变化，无法代替华为的来源认证。准备签名时建议在可信环境按[华为官方文档](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/ide-command-line-building-app/)安装原厂工具，重新构建。

在已配置好 JDK、ohpm、hvigorw 和 HarmonyOS SDK 的环境中，从仓库根目录运行以下命令。离线逻辑测试使用 Node 24，编译时请将 CLI 自带的 Node 放在 PATH 前面。

```sh
node harmony/ci/test.mjs
node harmony/ci/services.mjs
python3 harmony/ci/verify.py --project
bash harmony/ci/build.sh
python3 harmony/ci/verify.py --package
```

结果在 `harmony/build/output/`。也可以用 `python3 harmony/ci/verify.py --hap 文件路径` 检查下载的构建。校验覆盖模块、权限、设备类型、资源及 Ark 字节码，不能替代真机实测。

## 使用范围

- 首页按关注列表显示能核实的空位数。可在「找桩」里搜索、关注或取消关注。默认九台设备与 Android 和 iOS 一致。搜索不改变提醒范围。
- 请求车充安附近设备列表时使用固定校区坐标，不读取手机定位。只展示通过运营商、名称和设备标识检查的校内设备，排除家属区。离线、未核实、过期数据不计入总数。应用不识别通道号、车辆或充电进度。
- 提醒默认关闭。开启后在前台约每分钟查询，首次发现空位、确认已满后重新空出、静默结束后的首次有空位时通知。北京时间 23 点至次日 7 点保持静默。提醒记录只保留最近 20 条。
- 转到后台后由 [HarmonyOS 延迟任务](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/work-scheduler/)接管。申请间隔为两小时，系统可延迟或暂停调度。即使开启提醒也可能错过短时间的空位。设置页可以查看上次后台核实时间。
- 在「设置」中按需绑定自己的车充安「常用设备」链接。只有主动点「进微信」才向运营商请求对应设备的小程序入口。跳转取决于手机微信的协议支持，无法打开时可在车充安内手动查看。不会点击通道或支付。
- 飞书完全可选。保存个人群机器人的 Webhook 和可选加签密钥后，需分别开启飞书推送和空位提醒。机器人仅向自己的群推送名称和空位数，不读群，不发送个人微信链接。手机与飞书各自去重。
- 微信入口和机器人配置分别保存在系统关键资产存储中。账号链接、Webhook、密钥和会话 Cookie 不写入设备清单或通知。删除绑定时一并移除对应关键资产。请勿向他人转发个人入口。

## 验证范围

CI 从实际 ArkTS 源文件加载纯逻辑，离线检查校区过滤、设备身份、异常数据、静默边界、重新出现空位、双渠道去重和链接校验。服务测试使用内存 SQLite 及模拟系统接口，覆盖定时任务注册、两个通知渠道独立重试和微信跳转流程。不会提交真实机器人消息或访问个人账户。编译成功不代表已经在实体手机上验证通知、延迟调度或微信跨应用跳转。
