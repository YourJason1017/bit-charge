import Foundation
import CryptoKit
import CoreFoundation

struct Station: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let full: String
    let hash: String
    let source: String
    let total: Int

    static func load(from url: URL?) throws -> [Station] {
        guard let url else { throw ChargeError.catalog }
        let sites = try JSONDecoder().decode([Station].self, from: Data(contentsOf: url))
        guard !sites.isEmpty, Set(sites.map(\.id)).count == sites.count,
              Set(sites.map(\.hash)).count == sites.count,
              sites.allSatisfy({ Campus.allowed($0.full) && $0.hash.count == 64 && $0.total > 0 })
        else { throw ChargeError.catalog }
        return sites
    }

    var searchable: String { Campus.normalize(name + " " + full) }
    func matches(_ text: String) -> Bool {
        let keyword = Campus.normalize(text)
        return keyword.isEmpty || searchable.contains(keyword) || hash.prefix(6) == keyword
    }
}

enum Availability: Equatable {
    case open(free: Int, total: Int)
    case offline
    case unknown

    var free: Int? {
        if case .open(let n, _) = self { return n }
        return nil
    }
    var order: Int {
        if let n = free { return n > 0 ? 0 : 1 }
        return self == .offline ? 3 : 2
    }
}

struct Reading: Identifiable {
    let station: Station
    let status: Availability
    var id: String { station.id }
    var canUse: Bool { (status.free ?? 0) > 0 }
    var brief: String {
        switch status {
        case .open(let n, let total): return "\(station.name)  \(n)/\(total) 空闲"
        case .offline: return "\(station.name)  离线"
        case .unknown: return "\(station.name)  待核实"
        }
    }
}

struct Totals {
    let free: Int
    let checked: Int
    let available: Int
    let selected: Int
    init(_ readings: [Reading]) {
        let counts = readings.compactMap { $0.status.free }
        selected = readings.count
        checked = counts.count
        free = counts.reduce(0, +)
        available = counts.filter { $0 > 0 }.count
    }
    var title: String {
        if selected == 0 { return "还没有关注设备" }
        if checked == 0 { return "暂未核实空位" }
        return "\(available) 台有空位，共 \(free) 个空位"
    }
}

struct Snapshot {
    let date: Date
    let stations: [Station]
    let status: [String: Availability]

    func fresh(at now: Date, interval: Int) -> Bool {
        let elapsed = now.timeIntervalSince(date)
        return elapsed >= 0 && elapsed <= Double(max(120, interval * 2 + 20))
    }
}

enum ChargeError: Error, LocalizedError {
    case catalog, feed, unsafe, wechat, missing, notification, feishu, keychain, link
    var errorDescription: String? {
        switch self {
        case .catalog: return "设备清单未能加载，请重新安装应用。"
        case .feed: return "暂时无法核实空位，已隐藏旧数据。请检查网络或稍后刷新。"
        case .unsafe: return "请求未完成，请检查网络与入口地址。"
        case .wechat: return "微信入口暂不可用。请检查是否已安装微信，并用本人的常用设备链接重新绑定。"
        case .missing: return "这台设备暂时没有可核实的直达入口。请在微信车充安中查看。"
        case .notification: return "未能发送手机通知，请检查系统通知权限。"
        case .feishu: return "飞书未确认送达，请检查机器人地址、关键词和签名。"
        case .keychain: return "无法访问本机钥匙串，请先解锁手机。"
        case .link: return "请复制车充安服务号中本人的「常用设备」完整链接。"
        }
    }
}

enum Campus {
    static let endpoint = "https://wx.99cda.com/cda-wx/"
    static let area = "latitudeAndLongitude=116.322%2C39.958&offSet=0&pageSize=150&distance=2000"
    private static let pattern = #"^(?:海淀区)?(?:(?:北京)?理工大学|理工(?=研究生))(?=.*(?:教学楼|食堂|学生公寓|学生宿舍|研究生|硕博公寓|[0-9]+号公寓|实验楼|实验室|主楼|求是楼|图书馆|体育馆|配电室|教学区|校内|学院|综合楼|科研楼|中心楼|体育场|创新楼|宿舍楼|校医院|新[0-9]+公寓|办公楼|大学生[0-9]+号公寓))(?!.*(?:家属|生活区|住宅|单元|教职工公寓|教工公寓|职工宿舍|职工公寓|物业|小区|校外|校门外|社区|居民|拆|烧|停用|脱机)).+$"#

    static func allowed(_ full: String) -> Bool {
        full.count <= 72 && full.rangeOfCharacter(from: .controlCharacters) == nil &&
        full.rangeOfCharacter(from: CharacterSet(charactersIn: "<>/:\\@")) == nil &&
        full.range(of: pattern, options: .regularExpression) != nil
    }

    static func normalize(_ raw: String) -> String {
        var key = raw.precomposedStringWithCompatibilityMapping.lowercased()
        for (a,b) in [("海淀区",""),("北京理工大学",""),("理工大学",""),("北理工",""),
                      ("新一","新1"),("十一","11"),("一","1"),("二","2"),("三","3"),("四","4"),
                      ("五教","5教"),("学生",""),("宿舍楼","公寓"),("宿舍","公寓"),("车棚",""),
                      ("教学楼","教"),("公寓",""),("号楼",""),("号",""),("区",""),("机","")] {
            key = key.replacingOccurrences(of: a, with: b)
        }
        return key.replacingOccurrences(of: #"[\s·，,、。!！?？#-]+"#, with: "", options: .regularExpression)
    }

    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format:"%02x", $0) }.joined()
    }
    static func number(_ raw: Any?) -> Int? {
        if let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return Int(n.stringValue) }
        if let s = raw as? String, s.utf8.count <= 9, s.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) { return Int(s) }
        return nil
    }

    /// GIDs are held in memory only, for the duration of a user-initiated WeChat handoff.
    struct Catalog {
        let snapshot: Snapshot
        let launchIDs: [String: String]
    }
    static func parse(_ data: Data, known: [Station], now: Date = Date()) throws -> Catalog {
        guard data.count <= 524288, let response = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              number(response["returnCode"]) == 200,
              let devices = response["deviceList"] as? [[String: Any]], devices.count <= 300
        else { throw ChargeError.feed }
        let groups = Dictionary(grouping: devices.compactMap { $0["GID"] as? String }, by: { $0 })
        var matched = [String: Availability]()
        var newSites = [Station]()
        var rawIDs = [String: String]()
        for row in devices.prefix(150) {
            guard let gid = row["GID"] as? String, !gid.isEmpty, gid.count <= 128,
                  groups[gid]?.count == 1, number(row["operatorId"]) == 100664,
                  let raw = row["deviceName"] as? String else { continue }
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard allowed(name) else { continue }
            let hash = digest(gid)
            let existing = known.first { $0.hash == hash }
            if let existing, existing.full != name { continue }
            if existing == nil && known.contains(where: { $0.full == name }) { continue }
            let total = number(row["allChannel"]) ?? 0
            let state: Availability
            if row["deviceStatus"] as? String == "离线" {
                state = .offline
            } else if row["deviceStatus"] as? String == "在线", (1...100).contains(total),
                      let free = number(row["freeChannel"]), (0...total).contains(free),
                      existing == nil || existing?.total == 0 || existing?.total == total {
                state = .open(free: free, total: total)
            } else { continue }
            let short = name.replacingOccurrences(of: #"^(海淀区)?(北京)?理工大学"#, with: "", options: .regularExpression)
            let station = existing ?? Station(id: "n" + hash.prefix(20), name: short, full: name, hash: hash,
                                              source: "nearby", total: state == .offline ? 0 : total)
            guard matched[station.id] == nil else { throw ChargeError.feed }
            matched[station.id] = state
            rawIDs[station.id] = gid
            if existing == nil { newSites.append(station) }
        }
        guard !matched.isEmpty else { throw ChargeError.feed }
        return Catalog(snapshot: Snapshot(date: now, stations: known + newSites, status: matched), launchIDs: rawIDs)
    }
}
