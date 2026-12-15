import SwiftUI

extension Color {
    static let lagoon = Color(red:0.02,green:0.49,blue:0.41)
    static let mintLight = Color(red:0.49,green:0.97,blue:0.84)
    static let inkBlue = Color(red:0.025,green:0.19,blue:0.29)
    static let canvas = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red:0.04,green:0.08,blue:0.12,alpha:1) :
            UIColor(red:0.943,green:0.968,blue:0.981,alpha:1)
    })
    static let surface = Color(uiColor:.secondarySystemGroupedBackground)
    static let action = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(red:0.40,green:0.90,blue:0.78,alpha:1) :
            UIColor(red:0.0,green:0.405,blue:0.35,alpha:1)
    })
}

struct RootView: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        TabView(selection:$model.route) {
            Dashboard().tabItem { Label("看空位", systemImage:"square.grid.2x2.fill") }.tag(0)
            FinderView().tabItem { Label("找桩",systemImage:"magnifyingglass") }.tag(1)
            JournalView().tabItem { Label("记录",systemImage:"clock.arrow.circlepath") }.tag(2)
            SettingsView().tabItem { Label("设置",systemImage:"slider.horizontal.3") }.tag(3)
        }
        .tint(.action)
        .sheet(isPresented:$model.showingWeChat) { LinkSheet().environmentObject(model) }
        .alert("北理充电",isPresented:Binding(get:{ model.message != nil },set:{ if !$0 { model.message = nil } })) {
            Button("知道了",role:.cancel) { model.message = nil }
        } message: { Text(model.message ?? "") }
    }
}

struct InfoStrip: View {
    let text: String
    var symbol = "info.circle"
    var body: some View {
        Label(text,systemImage:symbol)
            .font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(13).background(Color.surface,in:RoundedRectangle(cornerRadius:16))
    }
}

struct RefreshButton: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        Button {
            Task { await model.refresh() }
        } label:{
            ZStack {
                Circle().fill(Color.surface)
                if model.fetching { ProgressView() }
                else { Image(systemName:"arrow.clockwise").font(.headline) }
            }.frame(width:44,height:44)
        }.disabled(model.fetching).accessibilityLabel("刷新空位")
    }
}

struct Dashboard: View {
    @EnvironmentObject private var model: Model
    @State private var changing = false
    @Environment(\.dynamicTypeSize) private var type
    private var columns: [GridItem] {
        if type.isAccessibilitySize { return [GridItem(.flexible())] }
        return [GridItem(.adaptive(minimum:340), spacing:14, alignment:.top)]
    }
    private var items: [Reading] {
        model.readings.filter { row in
            switch model.filter {
            case 1: return row.canUse
            case 2: return row.status.free == 0
            case 3: return row.status.free == nil
            default:return true
            }
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(spacing:15) {
                HStack(spacing:10) {
                    VStack(alignment:.leading,spacing:5) {
                        Text("北理充电").font(.system(size:29,weight:.bold,design:.rounded))
                        Label(model.demonstration ? "中关村校区 · 模拟数据" : "北京理工大学 · 中关村校区",systemImage:"mappin.and.ellipse")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    RefreshButton()
                }.padding(.top,6)
                hero
                if !model.error.isEmpty { InfoStrip(text:model.error,symbol:"wifi.exclamationmark") }
                else if let snap = model.snapshot, !model.fresh && !model.fetching {
                    InfoStrip(text:"\(Beijing.clock(snap.date)) 的读数已过期，下拉刷新查看。",symbol:"clock.badge.exclamationmark")
                }
                if !model.deliveryError.isEmpty { InfoStrip(text:model.deliveryError,symbol:"bell.slash") }
                if model.watching && !model.backgroundNote.isEmpty { InfoStrip(text:model.backgroundNote) }
                HStack {
                    Text("我的关注").font(.title3.bold())
                    Text("\(model.preferences.watched.count)").font(.subheadline.bold()).foregroundStyle(.secondary)
                    Spacer()
                    Button { model.route = 1 } label: {
                        Label("添加设备",systemImage:"plus.circle.fill").font(.subheadline.weight(.medium))
                    }.accessibilityIdentifier("showFinder")
                }.padding(.top,4)
                Picker("筛选",selection:$model.filter) {
                    Text("全部").tag(0)
                    Text("有空位").tag(1)
                    Text("已满").tag(2)
                    Text("待核实").tag(3)
                }.pickerStyle(.segmented)
                if items.isEmpty {
                    VStack(spacing:12) {
                        Image(systemName:"bolt.circle").font(.largeTitle).foregroundStyle(Color.action)
                        Text(model.readings.isEmpty ? "还没有关注设备" : "当前筛选下没有设备").font(.headline)
                        Button(model.readings.isEmpty ? "去找桩" : "查看全部") {
                            if model.readings.isEmpty { model.route = 1 } else { model.filter = 0 }
                        }
                    }.padding(32)
                } else {
                    LazyVGrid(columns:columns, alignment:.leading, spacing:14) {
                        ForEach(items) { reading in StationCard(reading:reading) }
                    }
                    Text("仅统计已核实的在线设备。请在车充安小程序复核。")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.bottom,12)
                }
            }
            .padding(.horizontal,18).padding(.vertical,14).frame(maxWidth:type.isAccessibilitySize ? 700 : 1100)
            .frame(maxWidth:.infinity)
        }
        .background(Color.canvas.ignoresSafeArea())
        .refreshable { await model.refresh() }
    }

    private var hero: some View {
        let total = model.totals
        let count = total.checked == 0 ? "–" : String(total.free)
        let updated = model.fresh ? model.snapshot.map { Beijing.clock($0.date) + " 更新" } : nil
        return VStack(alignment:.leading, spacing:14) {
            HStack {
                HStack(spacing:6) {
                    Circle().fill(model.watching ? Color.mintLight : Color.white.opacity(0.65)).frame(width:7,height:7)
                    Text(model.watchLabel).font(.caption.weight(.semibold))
                }.padding(.horizontal,10).padding(.vertical,6).background(Color.white.opacity(0.12),in:Capsule())
                Spacer()
                Text(updated ?? (model.fetching ? "正在查询" : "等待更新"))
                    .font(.caption.monospacedDigit()).foregroundColor(.white.opacity(0.8))
            }
            ZStack(alignment:.leading) {
                if !type.isAccessibilitySize {
                    GeometryReader { geometry in
                        Image("Campus").resizable().scaledToFit()
                            .frame(width:min(geometry.size.width * 0.60, 340),height:geometry.size.height,alignment:.trailing)
                            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.trailing).offset(x:16)
                            .accessibilityHidden(true)
                    }
                }
                VStack(alignment:.leading,spacing:6) {
                    HStack(alignment:.lastTextBaseline,spacing:7) {
                        Text(count).font(.system(size:58,weight:.bold,design:.rounded)).monospacedDigit()
                            .foregroundStyle(Color.mintLight).accessibilityIdentifier("vacancyCount")
                        Text("个空位").font(.subheadline.weight(.medium))
                    }.accessibilityElement(children:.combine)
                    Text(total.checked == 0 ? "暂无核实数据" : "\(total.available) 台有空位")
                        .font(.subheadline.weight(.medium))
                }
            }.frame(minHeight:96)
            Divider().overlay(.white.opacity(0.22))
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:3) {
                    Text("已核实 \(total.checked) / \(total.selected) 台").font(.subheadline.bold()).monospacedDigit()
                    Text(model.watching && model.quiet ? "当前处于免打扰时段" :
                         (model.preferences.feishu ? "飞书机器人提醒" : "本机通知提醒"))
                        .font(.caption).foregroundColor(.white.opacity(0.77))
                }
                Spacer(minLength:0)
                Button {
                    changing = true
                    Task {
                        if model.watching { model.stop() } else { await model.start() }
                        changing = false
                    }
                } label: {
                    Label(model.watching ? "暂停监测" : "开始监测",systemImage:model.watching ? "pause.fill" : "bell.fill")
                        .font(.subheadline.bold()).minimumScaleFactor(0.8).padding(.horizontal,14)
                        .frame(minHeight:44).foregroundStyle(Color.inkBlue)
                        .background(Color.mintLight,in:Capsule())
                }.disabled(changing).accessibilityIdentifier("monitor")
            }
        }.padding(18)
        .foregroundStyle(.white)
        .background(LinearGradient(colors:[.inkBlue, Color(red:0.03,green:0.34,blue:0.38)],startPoint:.topLeading,endPoint:.bottomTrailing),
                    in:RoundedRectangle(cornerRadius:26,style:.continuous))
        .shadow(color:Color.inkBlue.opacity(0.12),radius:12,y:6)
    }
}

struct StationCard: View {
    @EnvironmentObject private var model: Model
    let reading: Reading
    private var accent: Color {
        if reading.canUse { return .action }
        return reading.status.free == 0 ? .orange : .secondary
    }
    private var state: String {
        switch reading.status {
        case .open(let n,_): return n == 0 ? "已满" : "有空位"
        case .unknown: return "待核实"
        case .offline: return "离线"
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:9) {
                Capsule().fill(accent).frame(width:4,height:18)
                Text(reading.station.name).font(.headline).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                Text(state).font(.caption.bold()).foregroundStyle(accent)
                    .padding(.horizontal,9).padding(.vertical,5).background(accent.opacity(0.11),in:Capsule())
            }
            HStack(alignment:.center,spacing:6) {
                if case .open(let free,let total) = reading.status {
                    HStack(alignment:.lastTextBaseline,spacing:6) {
                        Text("\(free)").font(.system(.title,design:.rounded).bold()).foregroundStyle(accent)
                        Text("/ \(total) 空闲").font(.subheadline).foregroundStyle(.secondary)
                    }.accessibilityElement(children:.combine)
                } else {
                    Text(reading.status == .offline ? "设备当前离线" :
                         (reading.station.source == "mini" ? "去微信查看" : "暂无有效读数"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                Button { Task { await model.jump(reading.station) } } label:{
                    HStack(spacing:5) {
                        if model.opening == reading.id { ProgressView().controlSize(.small) }
                        Text(model.connected ? "进微信" : "绑定微信").font(.subheadline.weight(.semibold))
                        Image(systemName:"chevron.right").font(.caption.bold())
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.disabled(model.opening != nil).accessibilityIdentifier("jump-"+reading.id)
            }
            if case .open(let free,let total) = reading.status {
                ProgressView(value:Double(free),total:Double(total)).tint(accent).accessibilityHidden(true)
            }
        }.padding(.horizontal,17).padding(.vertical,14)
        .background(Color.surface,in:RoundedRectangle(cornerRadius:20,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).stroke(.primary.opacity(0.045)))
    }
}
