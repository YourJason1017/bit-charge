# 北理充电  ·  bit-charge

[![iOS 构建与测试](https://github.com/YourJason1017/bit-charge/actions/workflows/ios.yml/badge.svg)](https://github.com/YourJason1017/bit-charge/actions/workflows/ios.yml)
[![鸿蒙构建与校验](https://github.com/YourJason1017/bit-charge/actions/workflows/harmony.yml/badge.svg)](https://github.com/YourJason1017/bit-charge/actions/workflows/harmony.yml)

查询北京理工大学中关村校区电动车充电桩的空位数，关注常用设备，在有空位时接收提醒。个人制作的非官方应用，与学校、运营商、微信和飞书均无隶属关系。

| 平台 | 从这里开始 | 构建与运行 |
| --- | --- | --- |
| Android | [android/](android/) | Android 8 及以上，Java、本地 WebView 界面、Android SDK 和 Python 构建脚本 |
| iOS | [ios/](ios/) | iOS 和 iPadOS 16 及以上，原生 SwiftUI、Xcode 工程、GitHub Actions macOS 编译和模拟器测试 |
| HarmonyOS 原生鸿蒙 | [harmony/](harmony/) | HarmonyOS 5.0 及以上，ArkTS、ArkUI、Hvigor，GitHub Actions 在 Linux 上编译并校验 HAP |

## iOS 测试文件在哪里

在 [Actions](https://github.com/YourJason1017/bit-charge/actions/workflows/ios.yml) 中选择成功的构建，在 Artifacts 下载 `BitCharge-iOS-4.6`。需要登录 GitHub。解压后请按目标选择文件。

- **有 Mac 和 Xcode** 的测试者可以把模拟器 ZIP 解压出的 `BitCharge.app` 拖入已启动的 iPhone 或 iPad 模拟器。
- **需要在 iPhone 或 iPad 上安装** 的开发者，请用自己的团队对 App 签名。当前导出的 `unsigned.ipa` 是两类设备共用的未签名构建，真机安装需要签名。给普通用户测试可使用签名构建和 TestFlight。

构建环境只在代码更新和手动构建时运行。空位查询由用户设备发起，不需要将个人配置放进仓库。

## 鸿蒙测试文件在哪里

从 [原生鸿蒙构建记录](https://github.com/YourJason1017/bit-charge/actions/workflows/harmony.yml) 下载成功任务的 `BitCharge-HarmonyOS-4.6`，解压可得到未签名 HAP 和校验文件。真机调试需要配置华为签名，详见[鸿蒙使用与构建说明](harmony/README.md)。鸿蒙版开启提醒后，在前台每分钟检查，后台由系统调度，可能延迟数小时。

## 使用与隐私

- 只处理车充安附近设备列表中可核实的校内设备，排除家属区等校外地点。未核实、离线和过期的数据不计入空位总数。
- 默认用系统通知提醒。关注、免打扰和提醒记录保存在本机。iOS 后台刷新由系统安排，无法保证每分钟检查，可用 [苹果快捷指令](ios/README.md#后台与定时) 补充定时查询。
- 可选配置自己的飞书群自定义机器人，群成员可看到消息。iOS 和鸿蒙仅发送名称与空位数量，不读取飞书群消息。
- 打开微信查看详情需使用自己的车充安入口。只有点按设备时才请求跳转，不选择通道或发起支付。以现场及运营商页面为准。
- 请勿提交个人微信入口、机器人地址、账号配置、设备签名或含有这些信息的截图。公开仓库中的日志和下载产物也可能对所有人可见。
- 设备名称和接口响应由运营商维护，访问条件变化可能影响可用性。部署和测试请遵守服务条款及学校规定，避免密集请求。
