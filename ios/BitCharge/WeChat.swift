import Foundation

/// This code runs only after a station tap. The app does not read WeChat screens or start a charge.
enum WeChat {
    private static let start = "pages/startCharging/startCharging"
    static func normalize(_ text: String) throws -> String {
        var input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.hasPrefix("http://") { input = "https://" + input.dropFirst(7) }
        for suffix in ["#wechat_redirect","#"] where input.hasSuffix(suffix) { input.removeLast(suffix.count) }
        guard input.range(of: #"^https://wx\.99cda\.com/cda-wx/deviceStorePage\.do\?openId=[A-Za-z0-9_-]{12,80}\z"#,
                          options: .regularExpression) != nil else { throw ChargeError.link }
        return input
    }
    static func business(_ scheme: String) throws -> URL {
        guard scheme.range(of: #"^weixin://dl/business/\?t=[A-Za-z0-9_-]{5,160}\z"#, options: .regularExpression) != nil,
              let url = URL(string: scheme) else { throw ChargeError.wechat }
        return url
    }
    static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    }
    static func property(_ name: String, html: String) throws -> String {
        let regex = try NSRegularExpression(pattern: #"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\s*[:=]\s*['"]([^'"\r\n]+)['"]"#)
        guard let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { throw ChargeError.wechat }
        return String(html[range])
    }
    static func launchForm(html: String, gid: String, owner: String) throws -> Data {
        let page = try property("path", html: html).split(separator: "?").first
        let query = try property("query", html: html)
        let env = try property("envVersion", html: html)
        var components = URLComponents()
        components.query = query
        let pairs = components.queryItems ?? []
        let ids = pairs.filter { $0.name == "GID" }
        let users = pairs.filter { $0.name == "wechatNo" }
        guard page.map(String.init) == start, ["trial","release"].contains(env), html.contains("generateScheme.do"),
              ids.count == 1, ids[0].value == gid, users.count == 1, users[0].value == owner
        else { throw ChargeError.wechat }
        return Data("path=\(encoded(start))&query=\(encoded(query))&envVersion=release".utf8)
    }
    static func openURL(link: String, site: Station) async throws -> URL {
        let address = try normalize(link)
        guard let owner = URLComponents(string: address)?.queryItems?.first?.value else { throw ChargeError.link }
        let transport = Transport()
        _ = try await transport.request(address)
        let data = try await transport.request(Campus.endpoint + "lastDeviceList.do")
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        var candidate = rows.compactMap { row -> String? in
            guard let value = row["gid"] as? String, row["device_name"] as? String == site.full,
                  Campus.digest(value) == site.hash else { return nil }
            return value
        }.first
        if candidate == nil && site.source != "mini" {
            let list = try await transport.catalog([site])
            candidate = list.launchIDs[site.id]
        }
        guard let gid = candidate, Campus.digest(gid) == site.hash else { throw ChargeError.missing }
        let html = try await transport.request(Campus.endpoint + "chargingBike.do?GID=" + encoded(gid))
        let form = try launchForm(html: String(decoding: html, as: UTF8.self), gid: gid, owner: owner)
        let generated = try await transport.request(Campus.endpoint + "generateScheme.do", body: form)
        guard let result = try JSONSerialization.jsonObject(with: generated) as? [String: Any],
              Campus.number(result["code"]) == 0, let address = result["data"] as? String else { throw ChargeError.wechat }
        return try business(address)
    }
}
