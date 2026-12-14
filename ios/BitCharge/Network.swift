import Foundation
import CryptoKit

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// One ephemeral session per operation. WeChat handoff may need a short-lived cookie between steps.
final class Transport {
    private let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 14
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieAcceptPolicy = .onlyFromMainDocumentDomain
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }
    deinit { session.invalidateAndCancel() }

    func request(_ address: String, body: Data? = nil, json: Bool = false, nearby: Bool = false) async throws -> Data {
        let approved = json ? Robot.accepts(address) : address.hasPrefix(Campus.endpoint)
        guard approved, let url = URL(string: address), url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil, url.host == (json ? "open.feishu.cn" : "wx.99cda.com") else { throw ChargeError.unsafe }
        var request = URLRequest(url: url)
        request.mainDocumentURL = url
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue((json ? "application/json" : "application/x-www-form-urlencoded") + "; charset=UTF-8",
                             forHTTPHeaderField: "Content-Type")
            if nearby { request.setValue(Campus.endpoint + "siteList.html", forHTTPHeaderField: "Referer") }
            else if !json { request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With") }
        }
        let (payload, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200, payload.count <= 524288 else { throw ChargeError.unsafe }
        return payload
    }

    func catalog(_ sites: [Station]) async throws -> Campus.Catalog {
        let data = try await request(Campus.endpoint + "getNearDevice.do", body: Data(Campus.area.utf8), nearby: true)
        return try Campus.parse(data, known: sites)
    }

    static func payload(message: String, secret: String, epoch: Int) throws -> Data {
        var fields: [String: Any] = ["msg_type": "text", "content": ["text": message]]
        if !secret.isEmpty {
            let key = SymmetricKey(data: Data("\(epoch)\n\(secret)".utf8))
            let digest = HMAC<SHA256>.authenticationCode(for: Data(), using: key)
            fields["timestamp"] = String(epoch)
            fields["sign"] = Data(digest).base64EncodedString()
        }
        return try JSONSerialization.data(withJSONObject: fields)
    }

    func submit(_ robot: Robot, message: String) async throws {
        guard Robot.accepts(robot.hook) else { throw ChargeError.feishu }
        let body = try Self.payload(message: message, secret: robot.secret, epoch: Int(Date().timeIntervalSince1970))
        let data = try await request(robot.hook, body: body, json: true)
        guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Campus.number(result["code"] ?? result["StatusCode"]) == 0 else { throw ChargeError.feishu }
    }
}
