import SwiftUI
import UserNotifications
import BackgroundTasks

@MainActor
final class Model: ObservableObject {
    static let shared = Model()
    static let taskID = "cn.campus.bitpower.refresh"
    @Published private(set) var preferences: Preferences
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var records: [JournalItem]
    @Published private(set) var fetching = false
    @Published private(set) var opening: String?
    @Published private(set) var connected = false
    @Published private(set) var hasRobot = false
    @Published private(set) var now = Date()
    @Published private(set) var error = ""
    @Published private(set) var deliveryError = ""
    @Published private(set) var backgroundNote = ""
    @Published var message: String?
    @Published var route = 0
    @Published var filter = 0
    @Published var showingWeChat = false
    let builtins: [Station]
    let demonstration: Bool
    private var ledger: DeliveryLedger
    private var lastAttempt: Date?
    private var failures = 0
    private var scheduled = false
    private let storage: UserDefaults

    private init() {
        #if DEBUG && targetEnvironment(simulator)
        demonstration = ProcessInfo.processInfo.arguments.contains("-OfflineDemo")
        #else
        demonstration = false
        #endif
        let defaults = demonstration ? UserDefaults(suiteName: "Test." + UUID().uuidString)! : UserDefaults.standard
        storage = defaults
        let sites = (try? Station.load(from: Bundle.main.url(forResource:"stations",withExtension:"json"))) ?? []
        builtins = sites
        func read<T: Decodable>(_ key: String, _ fallback: T) -> T {
            guard let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode(T.self, from: data)
            else { return fallback }
            return value
        }
        preferences = read("prefs", Preferences(watched: sites.map(\.id)))
        ledger = read("ledger", DeliveryLedger())
        records = read("journal", [JournalItem]())
        if sites.isEmpty { error = ChargeError.catalog.localizedDescription }
        if !demonstration {
            connected = Vault.load(.wechat, as: String.self) != nil
            hasRobot = Vault.load(.robot, as: Robot.self) != nil
        }
        #if DEBUG && targetEnvironment(simulator)
        if demonstration { demo() }
        #endif
    }

    var known: [Station] { builtins + preferences.extra }
    var fresh: Bool {
        // Offline UI fixtures have no live refresh. Real readings must always satisfy their TTL.
        if demonstration { return snapshot != nil }
        return snapshot?.fresh(at: now, interval: preferences.interval) == true
    }
    var watching: Bool { preferences.monitoring }
    var quiet: Bool { preferences.quiet(at: now) }
    var watchLabel: String {
        if !watching { return "单次查看" }
        if !demonstration && quiet { return "静默中" }
        return "监测中"
    }
    var all: [Reading] {
        let usable = fresh ? snapshot : nil
        return (usable?.stations ?? known).map { Reading(station: $0, status: usable?.status[$0.id] ?? .unknown) }
    }
    var readings: [Reading] {
        let indexed = Dictionary(uniqueKeysWithValues: all.map { ($0.id,$0) })
        let ordered = preferences.watched.compactMap { indexed[$0] }
        return ordered.sorted { $0.status.order < $1.status.order }
    }
    var totals: Totals { Totals(readings) }
    var summary: String {
        let matches = readings.filter(\.canUse)
        let lines = matches.prefix(6).map(\.brief)
        let description = totals.title + (matches.count > 6 ? "，列出前 6 台" : "")
        return ([description] + lines).joined(separator:"\n")
    }
    private func persist() {
        guard !demonstration else { return }
        let encoder = JSONEncoder()
        storage.set(try? encoder.encode(preferences), forKey:"prefs")
        storage.set(try? encoder.encode(ledger), forKey:"ledger")
        storage.set(try? encoder.encode(records), forKey:"journal")
    }
    func record(_ title: String, _ detail: String, success: Bool = true) {
        records.insert(JournalItem(id: UUID(), date: Date(), title:title, detail:detail, success:success), at:0)
        records = Array(records.prefix(40))
        persist()
    }
    func clearRecords() { records = []; persist() }

    func toggle(_ station: Station) {
        if preferences.watched.contains(station.id) {
            preferences.watched.removeAll { $0 == station.id }
            preferences.extra.removeAll { $0.id == station.id }
            ledger.forget(station.id)
            if preferences.watched.isEmpty { stop() }
        } else {
            if !known.contains(where: { $0.id == station.id }) {
                guard station.source == "nearby", fresh, Campus.allowed(station.full),
                      snapshot?.stations.contains(station) == true else { message = "列表已过期，请刷新后再关注。"; return }
                preferences.extra.append(station)
            }
            preferences.watched.append(station.id)
        }
        persist()
    }
    func updateWindow(start: Int, end: Int) {
        guard (0..<1440).contains(start), (0..<1440).contains(end) else { return }
        preferences.quietStart = start
        preferences.quietEnd = end
        ledger = DeliveryLedger()
        persist()
        schedule()
    }
    func interval(_ value: Int) {
        guard [60,120,300].contains(value) else { return }
        preferences.interval = value
        persist()
    }

    func start() async {
        guard !preferences.watched.isEmpty else { message = "请先在「找桩」里关注至少一台设备。"; return }
        if !demonstration {
            if preferences.feishu {
                guard Vault.load(.robot, as: Robot.self) != nil else { message = "请先在设置中保存飞书机器人。"; return }
            } else {
                let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
                guard granted == true else { message = ChargeError.notification.localizedDescription; return }
            }
        }
        guard !preferences.watched.isEmpty else { return }
        preferences.monitoring = true
        ledger = DeliveryLedger()
        deliveryError = ""
        record("已开启监测",preferences.feishu ? "通过飞书机器人提醒" : "通过 iPhone 通知提醒")
        schedule()
        _ = await refresh(force:true)
    }
    func stop() {
        preferences.monitoring = false
        ledger = DeliveryLedger()
        deliveryError = ""
        record("已暂停监测","仍可手动刷新空位")
        schedule()
    }

    func saveLink(_ value: String) throws {
        let safe = try WeChat.normalize(value)
        if !demonstration { try Vault.save(safe, for:.wechat) }
        connected = true
    }
    func clearLink() throws {
        if !demonstration { try Vault.remove(.wechat) }
        connected = false
    }
    func saveRobot(hook: String, secret: String) throws {
        let address = hook.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Robot.accepts(address) else { throw ChargeError.feishu }
        if !demonstration {
            try Vault.save(Robot(hook:address, secret:secret.trimmingCharacters(in:.whitespacesAndNewlines)),for:.robot)
        }
        hasRobot = true
        preferences.feishu = true
        deliveryError = ""
        persist()
    }
    func switchDelivery(_ robot: Bool) async {
        if robot && !hasRobot { return }
        if !robot && watching && !demonstration {
            let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
            guard granted == true else { message = ChargeError.notification.localizedDescription; return }
        }
        preferences.feishu = robot
        deliveryError = ""
        persist()
    }
    func removeRobot() throws {
        guard !preferences.feishu else { return }
        if !demonstration { try Vault.remove(.robot) }
        hasRobot = false
        persist()
    }

    func jump(_ site: Station) async {
        guard opening == nil, UIApplication.shared.applicationState == .active else { return }
        guard connected else { showingWeChat = true; return }
        guard !demonstration else { message = "模拟数据不打开微信"; return }
        guard let link = Vault.load(.wechat, as: String.self) else { message = ChargeError.keychain.localizedDescription; return }
        opening = site.id
        defer { opening = nil }
        do {
            let url = try await WeChat.openURL(link: link, site:site)
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                  Vault.load(.wechat, as:String.self) == link else { return }
            if !(await UIApplication.shared.open(url)) { message = ChargeError.wechat.localizedDescription }
        } catch {
            message = (error as? ChargeError ?? .wechat).localizedDescription
        }
    }

    func tick() async {
        now = Date()
        guard watching, !fetching, !demonstration else { return }
        let period = min(600, preferences.interval * (1 << min(failures,3)))
        if lastAttempt.map({now.timeIntervalSince($0) >= Double(period) || now < $0}) ?? true {
            _ = await refresh()
        }
    }
    func foreground() async {
        now = Date()
        guard !demonstration else { return }
        if UIApplication.shared.backgroundRefreshStatus != .available {
            backgroundNote = "系统后台刷新未开启，前台仍可监测。"
        } else { backgroundNote = "" }
        if !fresh || lastAttempt.map({ now.timeIntervalSince($0) >= 30 }) != false {
            _ = await refresh()
        }
    }

    @discardableResult
    func refresh(force: Bool = false, notify: Bool = true) async -> Bool {
        guard !builtins.isEmpty else { return false }
        guard !demonstration else { now = Date(); return true }
        if fetching {
            for _ in 0..<80 where fetching {
                do { try await Task.sleep(nanoseconds: 200_000_000) } catch { return false }
            }
            return !fetching && fresh
        }
        if !force, let last = lastAttempt, (0..<8.0).contains(Date().timeIntervalSince(last)) { return fresh }
        fetching = true
        lastAttempt = Date()
        defer { fetching = false }
        do {
            let value = try await Transport().catalog(known).snapshot
            try Task.checkCancellation()
            snapshot = value
            now = Date()
            self.error = ""
            failures = 0
            if notify { await evaluate() }
            return true
        } catch {
            if Task.isCancelled { return false }
            now = Date()
            snapshot = nil
            failures += 1
            self.error = ChargeError.feed.localizedDescription
            if failures == 1 && watching { record("暂未获取状态",self.error,success:false) }
            return false
        }
    }

    private func evaluate() async {
        now = Date()
        guard watching, fresh, !quiet, !Task.isCancelled else { return }
        let current = preferences
        let rows = readings
        let hits = ledger.pending(rows,prefs:current,now:now)
        persist()
        guard !hits.isEmpty else { return }
        let body = DeliveryMessage(new:hits,all:rows,now:now)
        do {
            if current.feishu {
                guard let bot = Vault.load(.robot, as:Robot.self) else { throw ChargeError.keychain }
                try await Transport().submit(bot,message:body.text)
            } else {
                let center = UNUserNotificationCenter.current()
                let status = await center.notificationSettings().authorizationStatus
                guard [.authorized,.provisional,.ephemeral].contains(status) else { throw ChargeError.notification }
                guard current == preferences, !current.quiet(at: Date()), !Task.isCancelled else { return }
                let content = UNMutableNotificationContent()
                content.title = body.title
                content.body = body.detail
                content.sound = .default
                try await center.add(UNNotificationRequest(identifier:UUID().uuidString,content:content,trigger:nil))
            }
            if current == preferences { ledger.acknowledge(hits) }
            deliveryError = ""
            record(current.feishu ? "已提交飞书" : "已提交本机提醒",body.detail)
        } catch {
            let note = current.feishu ? ChargeError.feishu.localizedDescription : ChargeError.notification.localizedDescription
            if deliveryError != note { record("提醒未送达",note,success:false) }
            deliveryError = note
        }
    }

    func schedule() {
        guard !demonstration else { return }
        if !watching {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:Self.taskID)
            scheduled = false
            backgroundNote = ""
            return
        }
        let request = BGAppRefreshTaskRequest(identifier:Self.taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow:15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
            scheduled = true
        } catch {
            if !scheduled { backgroundNote = "系统暂未接受后台刷新，可用快捷指令补充查询。" }
        }
    }
    func background() async -> Bool {
        scheduled = false
        guard watching else { return true }
        schedule()
        return await refresh()
    }
}

#if DEBUG && targetEnvironment(simulator)
private extension Model {
    func demo() {
        let extra = Station(id:"ndemo",name:"硕博公寓 C 区车棚 2 号机",full:"北京理工大学硕博公寓C区车棚2号机",
                            hash:Campus.digest("sample"),source:"nearby",total:10)
        let mock = ["dorm1":3,"dorm2":1,"class1":0,"class2":2,"class3":0,"class4":0,"lab":0,"ndemo":2]
        snapshot = Snapshot(date:Date(),stations:builtins+[extra],status:mock.mapValues { .open(free:$0,total:10) })
        if ProcessInfo.processInfo.arguments.contains("-PreviewFinder") { route = 1 }
        if ProcessInfo.processInfo.arguments.contains("-PreviewSettings") { route = 3 }
    }
}
#endif
