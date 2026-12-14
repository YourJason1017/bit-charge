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

在已配置好 JDK、Node、ohpm、hvigorw 和 HarmonyOS SDK 的环境中，从仓库根目录运行以下命令。

```sh
python3 harmony/ci/verify.py --project
bash harmony/ci/build.sh
python3 harmony/ci/verify.py --package
```

结果在 `harmony/build/output/`。也可以用 `python3 harmony/ci/verify.py --hap 文件路径` 检查下载的构建。校验覆盖模块、权限、设备类型、资源及 Ark 字节码，不能替代真机实测。

## 使用范围

使用车充安公开附近设备列表核实校内空位，排除家属区。不读取定位，不获取充电通道编号或车辆信息。开启提醒后在页面前台每分钟刷新，按北京时间 23 点至次日 7 点静默。页面转入后台后停止轮询。
