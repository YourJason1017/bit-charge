import Foundation

@main
struct CoreTests {
    static func main() throws {
        var checks = 0
        func check(_ ok: Bool, _ description: String) {
            guard ok else { fatalError("Failed: \(description)") }
            checks += 1
        }
        let builtins = try Station.load(from: URL(fileURLWithPath: "BitCharge/stations.json"))
        check(builtins.count == 9, "default count")
        check(builtins.filter { $0.matches("五教") }.count == 4, "classroom aliases")
        check(builtins.filter { $0.matches("十一号楼") }.count == 2, "dorm aliases")
        check(Set(builtins.filter { $0.matches("１１") }.map(\.id)) == ["dorm1","dorm2"], "full-width search")
        check(builtins.allSatisfy { $0.matches("  ") }, "clearing search restores devices")
        check(Campus.allowed("北京理工大学硕博公寓C区车棚2号机"), "campus")
        check(!Campus.allowed("理工大学家属区学生公寓"), "family residences excluded")
        check(!Campus.allowed("上海大学学生公寓"), "other campus")
        check(!Campus.allowed("北京理工大学校门外学生公寓"), "outside campus")
        check(Campus.number(true) == nil && Campus.number("1.5") == nil, "numbers only")
        let name = "北京理工大学硕博公寓C区车棚2号机"
        func row(_ key: String = "local", _ full: String = "北京理工大学硕博公寓C区车棚2号机",
                 _ free: Any = 2, _ status: String = "在线") -> [String: Any] {
            ["GID":key,"deviceName":full,"freeChannel":free,"deviceStatus":status,
             "operatorId":100664,"allChannel":"10"]
        }
        func parse(_ values: [[String:Any]], _ known: [Station] = []) throws -> Campus.Catalog {
            let data = try JSONSerialization.data(withJSONObject: ["returnCode":"200","deviceList":values])
            return try Campus.parse(data, known: known)
        }
        let result = try parse([row(),row("other","理工大学家属区学生公寓")])
        let site = result.snapshot.stations[0]
        check(result.snapshot.stations.count == 1 && site.full == name, "discover")
        check(result.snapshot.status[site.id]?.free == 2 && result.launchIDs[site.id] == "local", "counts")
        check((try? parse([row(),row()])) == nil, "duplicate identity")
        check((try? parse([row("a",name,11)])) == nil, "out of range")
        check((try? parse([row("a",name,"-1")])) == nil, "bad number")
        check((try? parse([row("a",name,true)])) == nil, "bool rejected")
        check((try? parse([row("a",name,0,"未知")])) == nil, "missing status")
        check((try? parse([row("local","北京理工大学新1宿舍楼")],[site])) == nil, "wrong name")
        check((try? parse([row("other",name)],[site])) == nil, "wrong hash")
        check(try parse([row("local",name,1,"离线")],[site]).snapshot.status[site.id] == .offline, "offline")
        check(!result.snapshot.fresh(at:result.snapshot.date.addingTimeInterval(141),interval:60), "stale hidden")
        check(result.snapshot.fresh(at:result.snapshot.date.addingTimeInterval(140),interval:60), "fresh at expiry boundary")
        check(!result.snapshot.fresh(at:result.snapshot.date.addingTimeInterval(-1),interval:60), "clock rollback")
        check(try parse([row("local",name,"0")],[site]).snapshot.status[site.id] == .open(free:0,total:10), "full is verified")
        check(try parse([row("local",name,"10")],[site]).snapshot.status[site.id] == .open(free:10,total:10), "all free")
        var changed = row()
        changed["allChannel"] = 12
        check((try? parse([changed],[site])) == nil, "mismatched number of ports")
        changed["operatorId"] = 0
        check((try? parse([changed])) == nil, "different provider")
        let good = Reading(station: site, status:.open(free: 2,total: 10))
        let full = Reading(station: site, status:.open(free: 0,total: 10))
        let unknown = Reading(station: site, status:.unknown)
        let offline = Reading(station: site, status:.offline)
        let summary = Totals([good,unknown,offline])
        check(summary.checked == 1 && summary.free == 2 && summary.selected == 3 && summary.available == 1, "unknown not zero")
        check(Totals([unknown,offline]).title == "暂未核实空位", "no verified readings")
        check(Totals([]).title == "还没有关注设备", "empty selection")
        var prefs = Preferences(watched: [site.id])
        var ledger = DeliveryLedger()
        func time(_ local: String) -> Date {
            ISO8601DateFormatter().date(from:"2026-12-14T\(local):00+08:00")!
        }
        func scan(_ r: Reading, _ local: String) -> Bool {
            !ledger.pending([r],prefs:prefs,now:time(local)).isEmpty
        }
        check(!scan(good,"08:00"), "off")
        prefs.monitoring = true
        check(!scan(good,"06:59") && scan(good,"07:00"), "wake up")
        check(scan(good,"07:01"), "retry if not delivered")
        ledger.acknowledge([good])
        check(!scan(good,"07:02"), "duplicate")
        check(!scan(unknown,"07:03") && !scan(offline,"07:04") && !scan(good,"07:05"), "outage not availability")
        check(!scan(full,"07:06") && scan(good,"07:07"), "new vacancy")
        check(scan(good,"22:59") && !scan(good,"23:00"), "quiet begins")
        ledger.acknowledge([good])
        check(!scan(good,"23:59") && !scan(good,"00:00"), "overnight quiet")
        let nextMorning = time("07:00").addingTimeInterval(86400)
        check(ledger.pending([good],prefs:prefs,now:nextMorning).count == 1, "remind at next wake-up")
        ledger.acknowledge([good])
        let other = Reading(station:builtins[0],status:.open(free:4,total:10))
        prefs.watched.append(other.id)
        let pending = ledger.pending([other,good],prefs:prefs,now:nextMorning)
        check(pending.map(\.id) == [other.id], "only newly available station")
        ledger.acknowledge(pending)
        let saved = try JSONEncoder().encode(ledger)
        var restored = try JSONDecoder().decode(DeliveryLedger.self,from:saved)
        check(restored.pending([good,other],prefs:prefs,now:nextMorning).isEmpty, "no repetition after relaunch")
        restored.forget(other.id)
        check(restored.pending([good,other],prefs:prefs,now:nextMorning).map(\.id) == [other.id], "follow again")
        prefs.quietStart = 720
        prefs.quietEnd = 780
        check(prefs.quiet(at:time("12:00")) && !prefs.quiet(at:time("13:00")), "daytime quiet")
        prefs.quietStart = 780
        check(!prefs.quiet(at:time("13:00")), "disabled quiet")
        prefs.watched.removeAll()
        check(!scan(good,"13:00"),"never notify unselected")
        let link = "http://wx.99cda.com/cda-wx/deviceStorePage.do?openId=" + String(repeating:"0",count:16)
        check(try WeChat.normalize(link+"#wechat_redirect").hasPrefix("https://"), "https conversion")
        check((try? WeChat.normalize(link+"&extra=1")) == nil, "reject additional parameters")
        check((try? WeChat.normalize(link.replacingOccurrences(of:"wx.99cda.com",with:"wx.99cda.com.invalid"))) == nil, "reject host")
        let html = #"path:'pages/startCharging/startCharging', query:'GID=abc&wechatNo=demo', envVersion:'trial' /*generateScheme.do*/"#
        let form = try WeChat.launchForm(html:html,gid:"abc",owner:"demo")
        check(String(decoding:form,as:UTF8.self).hasSuffix("envVersion=release"), "release")
        check((try? WeChat.launchForm(html:html,gid:"ab",owner:"demo")) == nil, "exact device")
        check((try? WeChat.launchForm(html:html,gid:"abc",owner:"other")) == nil, "exact owner")
        check((try? WeChat.launchForm(html:html.replacingOccurrences(of:"GID=",with:"GID=abc&GID="),gid:"abc",owner:"demo")) == nil, "reject duplicates")
        check((try? WeChat.business("weixin://dl/business/?t=abcde")) != nil, "scheme")
        check((try? WeChat.business("weixin://dl/business/?t=abcde&action=other")) == nil, "scheme isolation")
        let hook = "https://open.feishu.cn/open-apis/bot/v2/hook/" + String(repeating:"0",count:24)
        check(Robot.accepts(hook) && !Robot.accepts(hook+"?x") && !Robot.accepts(hook.replacingOccurrences(of:"https:",with:"http:")), "hook")
        let json = try Transport.payload(message:"demo",secret:"sample",epoch:1700000000)
        let object = try JSONSerialization.jsonObject(with:json) as! [String:Any]
        check(object["sign"] as? String == "CFz/OqiucB+l0VTT2gEZrW0p7Nb5RWH289Esx/V2Uvg=", "HMAC")
        let message = DeliveryMessage(new:[good],all:[good,unknown],now:time("10:00"))
        check(message.text.contains("1/2 台") && message.text.contains("2/10 空闲") && !message.text.contains("openId"), "counts without private links")
        let mixed = DeliveryMessage(new:[other],all:[good,other,unknown],now:time("10:00"))
        check(mixed.detail == other.brief && mixed.text.contains("共 6 个空位"), "new alert vs total")
        check(mixed.text.components(separatedBy:other.brief).count == 2, "no duplicate station in push")
        print("BitCharge: \(checks) offline checks passed")
    }
}
