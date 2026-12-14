import SwiftUI

private extension View {
    func localCredential() -> some View {
        self.textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
    }
}

struct LinkSheet: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var error = ""
    @State private var clearing = false
    var body: some View {
        NavigationStack {
            Form {
                Section("从自己的微信获取") {
                    Text("1. 打开车充安服务号，进入「充电 → 常用设备」。")
                    Text("2. 点右上角「…」，复制链接。回到这里，粘贴并保存。")
                    Text("3. 回到「看空位」，点需要查看的设备旁的「进微信」。")
                }
                Section {
                    SecureField("粘贴本人的常用设备链接",text:$link).localCredential()
                        .keyboardType(.URL).accessibilityIdentifier("wechatURL")
                } header:{ Text(model.connected ? "已保存，可粘贴新链接替换" : "我的微信入口") }
                footer:{
                    Text("该链接包含你的个人标识，请勿转发。保存时只检查链接格式，点设备时再向车充安验证并请求跳转。")
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
                if model.connected {
                    Button("移除本机微信入口",role:.destructive) { clearing = true }
                }
            }
            .navigationTitle("绑定微信").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("取消") { dismiss() }.accessibilityIdentifier("cancelLink")
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        do { try model.saveLink(link); link = ""; dismiss() }
                        catch { self.error = error.localizedDescription }
                    }.disabled(link.isEmpty)
                }
            }
            .confirmationDialog("从本机移除微信入口？",isPresented:$clearing,titleVisibility:.visible) {
                Button("移除",role:.destructive) {
                    do { try model.clearLink(); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
    }
}

struct RobotSheet: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var hook = ""
    @State private var secret = ""
    @State private var error = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("飞书 Webhook 地址",text:$hook).localCredential().keyboardType(.URL)
                    SecureField("签名密钥（可选）",text:$secret).localCredential()
                } header:{ Text("自定义机器人") } footer:{
                    Text("请使用自己有权配置的群机器人。开启签名校验时，请同时粘贴密钥。更新时留空会清除旧密钥。")
                }
                Section("开启前请确认") {
                    Text("群成员会看到校内设备名称和空位数。开启关键词过滤时，请允许「北理充电助手」。")
                    Text("保存后将切换为飞书提醒。保存操作不发送测试消息。")
                }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }.navigationTitle("飞书提醒").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存并启用") {
                            do { try model.saveRobot(hook:hook,secret:secret); hook = ""; secret = ""; dismiss() }
                            catch { self.error = error.localizedDescription }
                        }.disabled(hook.isEmpty)
                    }
                }
        }
    }
}
