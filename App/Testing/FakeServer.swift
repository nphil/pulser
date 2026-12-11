#if DEBUG
import Foundation
import InboxCore

/// A stand-in ntfy server and relay for the UI tests: they launch the app with `-fakeServer YES` and every request to a
/// `*.fake` host is answered here, in the app's own process. A test message is written into `Events/` the way the
/// notification extension would write it.
final class FakeServer: URLProtocol {
    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var revision = 0
        var seq = 0
    }

    private static let state = State()
    static let token = "hlnr_fake"

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasSuffix(".fake") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        // The live ntfy stream: an `open` line, then silence until the app closes it.
        if request.url?.host == "ntfy.fake", request.url?.path.hasSuffix("/json") == true, request.url?.query?.contains("poll=1") != true {
            let response = HTTPURLResponse(
                url: request.url ?? URL(fileURLWithPath: "/"), statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/x-ndjson"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("{\"id\":\"open1\",\"time\":\(Int(Date().timeIntervalSince1970)),\"event\":\"open\",\"topic\":\"fake\"}\n".utf8))
            return
        }
        let (status, body) = Self.respond(to: request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(fileURLWithPath: "/"), statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func json(_ status: Int, _ object: [String: Any]) -> (Int, Data) {
        (status, (try? JSONSerialization.data(withJSONObject: object)) ?? Data())
    }

    private static func failure(_ status: Int, _ code: String) -> (Int, Data) {
        json(status, ["error": ["code": code, "message": code]])
    }

    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    private static func respond(to request: URLRequest) -> (Int, Data) {
        guard let url = request.url, let host = url.host else { return failure(404, "not_found") }
        let method = request.httpMethod ?? "GET"
        if host == "ntfy.fake" {
            if url.path == "/v1/health" { return json(200, ["healthy": true]) }
            // A one-shot read of a topic's history: nothing there.
            if url.path.hasSuffix("/json") { return (200, Data()) }
            return failure(404, "not_found")
        }
        let prefix = "/api/relay/v1"
        guard host == "relay.fake", url.path.hasPrefix(prefix) else { return failure(404, "not_found") }
        let route = String(url.path.dropFirst(prefix.count))

        if method == "POST", route == "/pair" {
            guard let pair = try? JSONDecoder().decode(PairRequest.self, from: body(of: request)) else { return failure(400, "bad_request") }
            let code = pair.code.uppercased().replacingOccurrences(of: "-", with: "")
            guard code == "ABCDEFGH" else { return failure(403, "pairing_invalid") }
            return json(200, ["deviceId": pair.deviceId, "token": token, "allowedTopics": NSNull()])
        }
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)" else { return failure(401, "unauthorized") }
        let parts = route.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts[0] == "devices" else { return failure(404, "not_found") }
        let deviceId = parts[1]
        let action = parts.count > 2 ? parts[2] : ""
        state.lock.lock()
        defer { state.lock.unlock() }
        switch (method, action) {
        case ("PUT", ""):
            guard let registration = try? JSONDecoder().decode(DeviceRegistration.self, from: body(of: request)) else {
                return failure(400, "bad_request")
            }
            let applied = registration.revision > state.revision
            if applied { state.revision = registration.revision }
            return json(200, [
                "applied": applied, "revision": state.revision, "accepted": registration.topics, "rejected": [],
                "highSeq": state.seq, "serverTime": Int(Date().timeIntervalSince1970 * 1000),
            ])
        case ("GET", "status"):
            return json(200, [
                "enabled": true, "serverTime": Int(Date().timeIntervalSince1970 * 1000), "ntfyConnected": true,
                "device": ["id": deviceId, "state": "active", "topics": 0, "highSeq": state.seq, "ackedSeq": 0, "queued": 0],
            ])
        case ("POST", "test"):
            let test = (try? JSONDecoder().decode(TestRequest.self, from: body(of: request))) ?? TestRequest()
            state.seq += 1
            deliver(seq: state.seq, deviceId: deviceId, title: test.title ?? "Test", message: test.message ?? "Test from the relay")
            return json(200, ["queued": true, "seq": state.seq])
        case ("GET", "journal"):
            return json(200, ["entries": [], "highSeq": state.seq, "more": false])
        case ("POST", "receipts"):
            return json(200, ["ok": true, "acked": 0])
        default:
            return failure(404, "not_found")
        }
    }

    /// What the extension does on a push: one new event file in the App Group folder.
    private static func deliver(seq: Int, deviceId: String, title: String, message: String) {
        let now = Int(Date().timeIntervalSince1970)
        let eventId = "fake\(seq)"
        let event = SealedEvent(e: eventId, t: "relay-test", l: eventId, ts: now, ti: title, m: message, p: 3, lv: .active)
        let origin = "https://ntfy.fake"
        let file = EventFile(
            s: seq, notificationId: Identifiers.notificationId(deviceId: deviceId, origin: origin, topic: "relay-test", logicalId: eventId),
            threadId: Identifiers.threadId(origin: origin, topic: "relay-test"), at: now * 1000, event: event)
        if let data = try? JSONEncoder().encode(file) { _ = try? SharedFiles.writeNew(data, name: "\(eventId).json", in: "Events") }
    }
}
#endif
