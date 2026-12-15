# 北理充电 · iOS

原生 SwiftUI 客户端，支持 iOS 16.0 及以上的 iPhone 和 iPadOS 16.0 及以上的 iPad，无第三方运行时依赖。无需 Scriptable、电脑常开或自建服务器。签名和运行平台的要求见下文。

## 开发与测试

用 Mac 上的 Xcode 打开 `BitCharge.xcodeproj`，选择共享方案 `BitCharge` 和 iPhone 或 iPad 模拟器，按 Run 即可。真机调试先选择自己的签名团队，设置可用的 Bundle ID。改 Bundle ID 时保持 App 与 UI 测试目标一致，并核对测试脚本中的标识符。请不要提交签名材料或真实的个人配置。

在仓库根目录，使用与 [GitHub Actions](../.github/workflows/ios.yml) 一致的命令。

```sh
bash ios/ci/test.sh
bash ios/ci/build.sh
```

- 通用 IPA 会校验签名前的设备类型、最低系统、二进制架构和 iPad 方向配置。常规构建同时测试 iPhone 和 iPad。
- 手动运行[兼容性测试](../.github/workflows/ios-compat.yml)并选择 `priority`，可检查 iOS 18、26 的小屏和大屏 iPhone，以及 iPadOS 26 的 mini 和 Pro。用例包含浅色、深色和放大字体。测试指定机型和系统版本，运行时缺失会尝试从苹果下载，无法取得时不会换成其他版本。选择 `16`、`17`、`18` 或 `all` 可单独检查旧版 iPadOS。
- 逻辑测试只用本地样例，涵盖校区过滤、状态解析、静默时间、恢复提醒、去重、微信入口校验和飞书签名。
- UI 测试通过 Debug 模拟器专用参数加载离线样例，检查筛选和搜索、关注与取消关注、监测开关、返回前台、提醒记录、定时说明和微信绑定入口。只操作模拟器，不访问用户的微信、飞书或相册。Release 应用不含这套演示数据。
- 工作流在 `main` 分支的 iOS 或工作流代码更新时触发，也可以手动启动。标准 macOS 运行器不需要自己的 Mac。它只编译与测试，不执行持续监控。
- 成功后在 Actions 对应任务的 Artifacts 下载 `BitCharge-iOS-4.6`。解压一次即可看到两份产物和截图。用 `shasum -a 256 -c SHA256.txt` 校验。

| 文件 | 用途 |
| --- | --- |
| `BitCharge-iOS-4.6-unsigned.ipa` | iPhone 和 iPad 共用的 arm64 未签名构建。真机上安装前需要签名，也不能直接作为 TestFlight 构建上传。 |
| `BitCharge-iOS-4.6-simulator.zip` | 给有 Mac 和 Xcode 的测试者。解压所得 .app 可在 iPhone 或 iPad 模拟器中运行，无法安装到真机。 |
| `screenshots/` | 模拟数据下的界面检查图片，不代表实际空位。 |

模拟器测试者先在 Xcode 启动 iPhone 或 iPad 模拟器，再在解压工作流产物后的目录运行以下命令。也可以把解压后的 `BitCharge.app` 拖到已启动的模拟器。

```sh
ditto -x -k BitCharge-iOS-4.6-simulator.zip Simulator
xcrun simctl install booted Simulator/BitCharge.app
xcrun simctl launch booted cn.campus.bitpower
```

如果只在自己的设备测试，可用免费 Apple 账户在 Xcode 中选择个人团队，不必上架。免费描述文件有效期为七天，过期后需要重新签名安装。详见[苹果开发者账户说明](https://developer.apple.com/cn/help/account/basics/about-your-developer-account/)。

只有 Windows 电脑时，可自行评估第三方开源工具 [iloader](https://iloader.app/)。它需要安装 [Windows 版 iTunes](https://www.apple.com/itunes/download/win64)，并会处理 Apple 账户登录信息。确认信任该工具后，用 USB 连接并解锁自己的设备，选择“导入 IPA”，使用本人的账户签名安装。不要把密码、验证码或配对文件交给他人。若系统要求开启[开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)，请先了解安全影响。

若要向普通 iPhone 和 iPad 用户发放测试版，请在自己的 [Apple 开发者团队](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices) 下配置签名，归档并使用符合要求的分发方式。通过 [TestFlight](https://developer.apple.com/cn/testflight/) 外测需要在 App Store Connect 配置相应 App，提交签名构建并完成外部测试审核。

## 使用

1. 首页自动查询关注的校内设备，下拉可刷新。「找桩」支持楼名、别名和关注管理。只显示空位总数，过期、离线和无法核实的设备不加入汇总。
2. 点「开始监测」并允许通知。前台检查间隔可选 1、2、5 分钟。北京时间默认 23:00 至次日 07:00 静默。启用时、静默结束后或满位重新变为有空位时提醒，同一空位不会反复发送。
3. 可选用自己的飞书群自定义机器人。机器人仅推送设备名称与数量，不读取群消息，不转发含个人标识的微信链接。开启签名验证时请填写签名密钥。
4. 需要看详情时绑定本人微信车充安服务号「常用设备」链接，点某台设备的「进微信」。只有主动点按才会尝试跳转。真实落地依赖车充安、微信安装状态及本人账号。应用不会读取微信页面、发起支付或代选通道。

### 后台与定时

后台使用系统 [BGAppRefreshTask](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app)。系统决定运行时机，不能承诺分钟级实时提醒。低电量、关闭后台刷新或上划强制退出都可能影响提醒。

- 在苹果「快捷指令」中运行「查询北理充电空位」，单次返回当前结果。
- 建立「特定时间」个人自动化，选择「检查北理充电并按设置提醒」。该动作执行一次查询并遵循监测开关、免打扰及去重设置。可按需配置多个时刻。
- 去重状态、关注清单和最近 40 条提醒记录保存在本机。个人微信入口和飞书凭据放入本机钥匙串，不随源码分发。附近查询只使用固定的校园中心坐标，不请求手机定位、通讯录或相册权限。

## 文件布局

`Campus.swift` 校验设备和空位，`Monitoring.swift` 管理时段和去重，`Model.swift` 协调应用状态。网络、微信跳转与本机钥匙串在 `Network.swift`、`WeChat.swift`、`PrivateSettings.swift` 中。应用入口、Apple 快捷指令和后台注册在 `BitChargeApp.swift` 中。
