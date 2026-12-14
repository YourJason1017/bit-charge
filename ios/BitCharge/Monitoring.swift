import Foundation

struct Preferences: Codable, Equatable {
    var watched: [String]
    var extra = [Station]()
    var monitoring = false
    var interval = 60
    var quietStart = 23 * 60
    var quietEnd = 7 * 60
    var feishu = false
    var freshness: TimeInterval { Double(max(120, interval * 2 + 20)) }
    var quietText: String {
        quietStart == quietEnd ? "不静默" : Beijing.time(quietStart) + " – " + Beijing.time(quietEnd)
    }
    func quiet(at date: Date) -> Bool {
        let minute = Beijing.minute(date)
        if quietStart == quietEnd { return false }
        if quietStart < quietEnd { return minute >= quietStart && minute < quietEnd }
        return minute >= quietStart || minute < quietEnd
    }
    func cycle(at date: Date) -> Int {
        if quietStart == quietEnd { return 0 }
        return Int(floor((date.timeIntervalSince1970 + 28800 - Double(quietEnd * 60)) / 86400))
    }
}

enum Beijing {
    static let zone = TimeZone(secondsFromGMT: 8 * 3600)!
    static func minute(_ date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
    static func time(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
    static func clock(_ date: Date) -> String { time(minute(date)) }
    static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = zone
        formatter.dateFormat = "MM月dd日  HH:mm"
        return formatter.string(from: date)
    }
}

struct DeliveryLedger: Codable {
    var cycle: Int?
    private(set) var delivered = Set<String>()

    // Failed notifications are deliberately left eligible for the next successful scan.
    mutating func pending(_ readings: [Reading], prefs: Preferences, now: Date) -> [Reading] {
        guard prefs.monitoring, !prefs.quiet(at: now) else { return [] }
        if cycle != prefs.cycle(at: now) {
            cycle = prefs.cycle(at: now)
            delivered.removeAll()
        }
        delivered.formIntersection(Set(prefs.watched))
        var candidates = [Reading]()
        for reading in readings where prefs.watched.contains(reading.id) {
            guard let n = reading.status.free else { continue }
            if n == 0 { delivered.remove(reading.id) }
            else if !delivered.contains(reading.id) { candidates.append(reading) }
        }
        return candidates
    }
    mutating func acknowledge(_ readings: [Reading]) { delivered.formUnion(readings.map(\.id)) }
    mutating func forget(_ id: String) { delivered.remove(id) }
}

struct JournalItem: Identifiable, Codable {
    let id: UUID
    let date: Date
    let title: String
    let detail: String
    let success: Bool
}

struct DeliveryMessage {
    let title: String
    let detail: String
    let text: String
    init(new: [Reading], all: [Reading], now: Date) {
        let total = Totals(all)
        title = "北理充电 · \(new.count) 台有新空位"
        detail = new.prefix(5).map(\.brief).joined(separator: "\n") + (new.count > 5 ? "\n其余请在应用内查看" : "")
        let ids = Set(new.map(\.id))
        let rows = new + all.filter { $0.canUse && !ids.contains($0.id) }
        text = "北理充电助手 · 有空位\n\(Beijing.clock(now))  已核实 \(total.checked)/\(total.selected) 台\n\(total.title)\n"
            + rows.prefix(30).map(\.brief).joined(separator: "\n")
            + (rows.count > 30 ? "\n其余请在应用内查看" : "")
            + "\n空闲数来自车充安，出发前请在微信小程序复核。"
    }
}
