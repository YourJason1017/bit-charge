# 北理充电 · Android

Android 8.0 及以上。Java 代码在 `app/src/main/java/cn/campus/bitpower`，本地界面与设备清单在 `app/src/main/assets`。前台服务负责监测，系统通知默认开启方式可选，另可配置自己的飞书群自定义机器人。

## 从源码构建

准备 Python 3.10+、JDK 17、Android SDK Platform 35 与 Build Tools 35.0.0。设置 `JAVA_HOME` 和 `ANDROID_HOME`。如果 SDK 分开存放，可分别设置 `BIT_TOOLS` 为 build-tools 目录、`BIT_ANDROID` 为 android.jar 的完整路径。

```sh
cd android
python build.py
```

输出位于 `build/bit-charge-debug.apk`。脚本调用 SDK 自带的 aapt2、D8、zipalign、apksigner，无需 Gradle 或私人签名材料。调试密钥只在本地 build 目录生成。请在测试设备安装，调试签名无法覆盖已有官方签名或其他人构建的同包名应用。

## 验证

将 `JSON_JAR` 指向本机兼容的 org.json:json JAR，运行 `python build.py test`。界面测试需要 Node.js 和 playwright-core，设置 `CHROME` 为本地 Chromium 浏览器路径，运行 `node tests/counts-ui.cjs`。测试使用模拟数据和模拟消息，不调用真实飞书或微信。

## 权限与限制

- 可不绑定微信或飞书，直接查空位。需要微信直达时，在设置里绑定自己的常用设备入口。
- 允许通知、后台运行和自启动可减少系统省电策略导致的延迟。默认静默时间为北京时间 23:00 至次日 07:00。
- 飞书机器人由用户自己配置，群内可见推送内容。请勿提交自己的配置。旧版已绑定并取得群权限的设备可继续使用按需问答，普通新安装没有预授权。
- 无障碍只读助手供已授权用户主动启用，仅订阅飞书相关窗口，识别指定群的新提问。普通空位监测无需打开，不读取微信，不做截图或支付。
