import SwiftUI

struct FinderView: View {
    @EnvironmentObject private var model: Model
    @State private var term = ""
    var body: some View {
        let matches = model.all.filter { $0.station.matches(term) }.sorted {
            if $0.status.order != $1.status.order { return $0.status.order < $1.status.order }
            return $0.station.name.localizedStandardCompare($1.station.name) == .orderedAscending
        }
        NavigationStack {
            List {
                Section {
                    TextField("试试「新1」「硕博」「五教」",text:$term)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("search")
                } footer: {
                    Text(model.demonstration ? "模拟数据 · 仅用于界面测试" : "仅展示中关村校区内的设备，已过滤家属区。")
                }
                if !model.error.isEmpty { Text(model.error).font(.callout).foregroundStyle(.secondary) }
                Section("校内设备 · \(matches.count)") {
                    if matches.isEmpty {
                        Text("暂未找到设备，换个楼名或刷新试试。").foregroundStyle(.secondary)
                    }
                    ForEach(matches) { row in
                        let following = model.preferences.watched.contains(row.id)
                        HStack {
                            VStack(alignment:.leading,spacing:6) {
                                Text(row.station.name).font(.headline)
                                Group {
                                    switch row.status {
                                    case .open(let n,let all):Text("\(n) / \(all) 空闲")
                                    case .offline:Text("离线")
                                    case .unknown:Text("待核实")
                                    }
                                }.font(.subheadline).foregroundStyle(row.canUse ? Color.action : Color.secondary)
                            }
                            Spacer(minLength:8)
                            Button {
                                model.toggle(row.station)
                            } label:{
                                Text(following ? "已关注" : "关注").font(.subheadline.bold())
                                    .frame(minWidth:65,minHeight:40)
                                    .foregroundStyle(following ? Color.secondary : Color.white)
                                    .background(following ? Color.secondary.opacity(0.12) : Color.lagoon,in:Capsule())
                            }.buttonStyle(.plain).accessibilityIdentifier("follow-"+row.id)
                        }.padding(.vertical,5)
                    }
                }
            }.scrollDismissesKeyboard(.interactively)
            .navigationTitle("找桩")
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    Button { Task { await model.refresh() } } label: {
                        if model.fetching { ProgressView() }
                        else { Label("刷新空位",systemImage:"arrow.clockwise") }
                    }.disabled(model.fetching)
                }
            }
            .refreshable { await model.refresh() }
        }
    }
}

struct JournalView: View {
    @EnvironmentObject private var model: Model
    @State private var clearing = false
    var body: some View {
        NavigationStack {
            Group {
                if model.records.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:"bell.badge").font(.system(size:42)).foregroundStyle(Color.action)
                        Text("暂无提醒记录").font(.headline)
                        Text("开启监测后，这里会保留最近 40 条记录。")
                            .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("返回看空位") { model.route = 0 }.padding(.top,8)
                    }.padding()
                } else {
                    List(model.records) { item in
                        VStack(alignment:.leading,spacing:7) {
                            HStack {
                                Label(item.title,systemImage:item.success ? "checkmark.circle" : "exclamationmark.circle")
                                    .font(.headline).foregroundStyle(item.success ? Color.action : Color.orange)
                                Spacer()
                                Text(Beijing.stamp(item.date)).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(item.detail).font(.subheadline)
                        }.padding(.vertical,8)
                    }
                }
            }
            .navigationTitle("提醒记录")
            .toolbar {
                ToolbarItem(placement:.navigationBarTrailing) {
                    if !model.records.isEmpty {
                        Button("清空",role:.destructive) { clearing = true }
                    }
                }
            }
            .confirmationDialog("清空本机全部提醒记录？",isPresented:$clearing,titleVisibility:.visible) {
                Button("清空记录",role:.destructive) { model.clearRecords() }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @State private var robotSheet = false
    @State private var automation = false
    @State private var removeRobot = false
    @Environment(\.openURL) private var openURL
    private func minutes(_ start: Bool) -> Binding<Date> {
        Binding(get:{
            let value = start ? model.preferences.quietStart : model.preferences.quietEnd
            return Date(timeIntervalSince1970:Double(value * 60 - 28800))
        },set:{ newValue in
            let minutes = Beijing.minute(newValue)
            model.updateWindow(start:start ? minutes : model.preferences.quietStart,
                               end:start ? model.preferences.quietEnd : minutes)
        })
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("监测关注设备",isOn:Binding(get:{model.watching},set:{ on in
                        Task { if on { await model.start() } else { model.stop() } }
                    })).accessibilityIdentifier("settingsWatch")
                    Picker("前台查询间隔",selection:Binding(get:{ model.preferences.interval },set:{ model.interval($0) })) {
                        ForEach([60,120,300],id:\.self) { value in Text("\(value/60) 分钟").tag(value) }
                    }
                    Button { automation = true } label: {
                        Label("后台刷新与定时检查",systemImage:"clock.badge.checkmark")
                    }
                    if !model.backgroundNote.isEmpty { Text(model.backgroundNote).font(.footnote).foregroundStyle(.secondary) }
                } header:{ Text("监测") } footer:{
                    Text("后台刷新由 iOS 安排，不能保证按分钟执行。首次发现空位、满位后再次有空位、静默结束后仍有空位时提醒。")
                }
                Section {
                    DatePicker("静默开始",selection:minutes(true),displayedComponents:.hourAndMinute)
                    DatePicker("恢复提醒",selection:minutes(false),displayedComponents:.hourAndMinute)
                } header:{ Text("免打扰 · 北京时间") } footer:{
                    Text(model.preferences.quietStart == model.preferences.quietEnd ?
                         "开始与结束相同，全天可提醒。" : "每天 \(model.preferences.quietText) 停止主动提醒，仍可手动查询。")
                }.environment(\.timeZone,Beijing.zone).environment(\.locale,Locale(identifier:"zh_CN"))
                Section {
                    Toggle("使用飞书机器人",isOn:Binding(get:{model.preferences.feishu},set:{ enabled in
                        if enabled && !model.hasRobot { robotSheet = true }
                        else { Task { await model.switchDelivery(enabled) } }
                    }))
                    if model.hasRobot {
                        Button("更新机器人设置") { robotSheet = true }
                        if !model.preferences.feishu {
                            Button("移除本机机器人配置",role:.destructive) { removeRobot = true }
                        }
                    } else if !model.preferences.feishu {
                        Button("打开本机通知设置") {
                            if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                } header:{ Text("提醒方式") } footer:{
                    Text("默认使用本机通知。开启飞书后，空位消息发到你自己的机器人群。只发送设备名和数量，不读取群聊或发送个人微信链接。")
                }
                Section {
                    Button { model.showingWeChat = true } label:{
                        HStack {
                            Text("我的微信入口")
                            Spacer()
                            Text(model.connected ? "已保存" : "未绑定").foregroundStyle(.secondary)
                            Image(systemName:"chevron.right").font(.caption)
                        }
                    }.accessibilityIdentifier("wechatSettings")
                } header:{ Text("车充安") } footer:{
                    Text("查空位无需登录。绑定后点设备的「进微信」可查看详情。凭据只存放在这台设备的钥匙串。")
                }
                Section {
                    LabeledContent("北理充电",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "4.6")
                    Text("个人制作的非官方应用。使用固定校区中心点查询车充安公开列表，不申请你的定位或相册权限。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .sheet(isPresented:$robotSheet) { RobotSheet().environmentObject(model) }
            .sheet(isPresented:$automation) { AutomationHelp() }
            .confirmationDialog("从本机移除机器人地址及签名密钥？",isPresented:$removeRobot,titleVisibility:.visible) {
                Button("移除",role:.destructive) {
                    do { try model.removeRobot() } catch { model.message = error.localizedDescription }
                }
            }
        }
    }
}

struct AutomationHelp: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("后台检查") {
                    Text("打开系统设置 → 通用 → 后台 App 刷新，允许北理充电刷新。系统会根据使用频率、网络和电量等条件决定运行时机。")
                    Text("手动划掉应用、关闭后台刷新或启用低电量模式，都可能让提醒延迟或停止。")
                }
                Section("在固定时间检查") {
                    Text("1. 在北理充电开启监测，并允许本机通知，或配置飞书。")
                    Text("2. 打开苹果「快捷指令」的自动化页面，新建个人自动化，选择特定时间和重复日期。")
                    Text("3. 搜索北理充电，选择「检查北理充电并按设置提醒」。如系统提供立即运行选项，可选择立即运行。")
                    Text("4. 自动化会执行一次查询，沿用免打扰和去重设置。需要多个时刻时，可分别添加。")
                }
                Section("只想问一下") {
                    Text("运行「查询北理充电空位」可直接获得当前结果，不触发新的飞书推送。")
                }
            }.navigationTitle("定时检查").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
