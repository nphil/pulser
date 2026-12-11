import Foundation
import InboxCore
import InboxSync

enum Net {
    /// One session; UI tests put the fake server in front of it.
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        #if DEBUG
        if AppEnvironment.isFake { config.protocolClasses = [FakeServer.self] + (config.protocolClasses ?? []) }
        #endif
        return URLSession(configuration: config)
    }()

    /// For the live ntfy stream: ntfy sends a keepalive every 45 s, so 90 s of silence means the connection is dead.
    static let streamSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 7 * 24 * 3600
        config.waitsForConnectivity = false
        #if DEBUG
        if AppEnvironment.isFake { config.protocolClasses = [FakeServer.self] + (config.protocolClasses ?? []) }
        #endif
        return URLSession(configuration: config)
    }()
}

/// The relay's device API (`docs/GATEWAY-API.md`). Credentials go only to the origin they belong to.
struct GatewayClient: RelayAPI {
    typealias Failure = RelayFailure

    let origin: String
    let deviceId: String
    let token: String?

    func pair(code: String, deviceName: String) async throws -> PairReply {
        // A current token for this device id is sent too, so a reinstalled app keeps its subscriptions and journal.
        try await call("POST", "/pair", body: PairRequest(code: code, deviceId: deviceId, deviceName: deviceName), auth: true)
    }

    func register(_ registration: DeviceRegistration) async throws -> RegistrationReply {
        try await call("PUT", "/devices/\(deviceId)", body: registration)
    }

    func status(timeout: TimeInterval = 15) async throws -> DeviceStatusReply {
        try await call("GET", "/devices/\(deviceId)/status", body: Optional<TestRequest>.none, timeout: timeout)
    }

    func test(_ request: TestRequest) async throws -> TestReply {
        try await call("POST", "/devices/\(deviceId)/test", body: request)
    }

    func journal(after: Int, limit: Int) async throws -> JournalReply {
        try await call("GET", "/devices/\(deviceId)/journal?after=\(after)&limit=\(limit)", body: Optional<TestRequest>.none)
    }

    func receipts(_ request: ReceiptsRequest) async throws {
        struct Ack: Decodable { var ok: Bool }
        _ = try await call("POST", "/devices/\(deviceId)/receipts", body: request) as Ack
    }

    /// The 2-second probe of PLAN section 3: true when the relay answers at all (any HTTP status), false otherwise.
    func probe() async -> Bool {
        do {
            _ = try await status(timeout: 2)
            return true
        } catch Failure.unreachable {
            return false
        } catch {
            return true
        }
    }

    private func call<Reply: Decodable, Body: Encodable>(
        _ method: String, _ path: String, body: Body?, auth: Bool = true, timeout: TimeInterval = 15
    ) async throws -> Reply {
        guard let url = URL(string: origin + "/api/relay/v1" + path) else { throw Failure.unreachable }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if auth, let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Net.session.data(for: request)
        } catch {
            throw Failure.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        guard (200..<300).contains(http.statusCode) else {
            throw Failure.status(http.statusCode, code: (try? JSONDecoder().decode(RelayErrorBody.self, from: data))?.error.code)
        }
        do {
            return try JSONDecoder().decode(Reply.self, from: data)
        } catch {
            throw Failure.badReply
        }
    }
}

/// ntfy's JSON API: one-shot reads and the live stream. The token goes only to the configured ntfy origin.
struct NtfyHTTP: NtfyAPI {
    let origin: String
    let token: @Sendable () -> String?

    private func request(topics: [String], query: String, session: URLSession) throws -> URLRequest {
        guard let url = URL(string: origin + "/" + topics.joined(separator: ",") + "/json?" + query) else { throw RelayFailure.unreachable }
        var request = URLRequest(url: url)
        if let token = token(), !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    private static func truncated(_ response: URLResponse) -> Bool {
        let value = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Messages-Truncated")?.lowercased()
        return value == "true" || value == "1"
    }

    func poll(topics: [String], since: String) async throws -> NtfyReplay {
        let (data, response) = try await Self.perform { try await Net.session.data(for: request(topics: topics, query: "poll=1&since=\(since)", session: Net.session)) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw RelayFailure.status((response as? HTTPURLResponse)?.statusCode ?? 0, code: nil) }
        let events = data.split(separator: UInt8(ascii: "\n")).compactMap { NtfyEvent.parse(line: Data($0)) }
        return NtfyReplay(events: events, truncated: Self.truncated(response))
    }

    func stream(topics: [String], since: Int) async throws -> NtfyLiveStream {
        let (bytes, response) = try await Self.perform { try await Net.streamSession.bytes(for: request(topics: topics, query: "since=\(since)", session: Net.streamSession)) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw RelayFailure.status((response as? HTTPURLResponse)?.statusCode ?? 0, code: nil) }
        let events = AsyncThrowingStream<NtfyEvent, Error> { continuation in
            let task = Task {
                do {
                    for try await line in bytes.lines {
                        if let event = NtfyEvent.parse(line: Data(line.utf8)) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return NtfyLiveStream(truncated: Self.truncated(response), events: events)
    }

    private static func perform<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch is CancellationError { throw CancellationError() } catch { throw RelayFailure.unreachable }
    }
}

enum NtfyClient {
    /// ntfy's health endpoint, 2-second limit. The token goes only to the server it was typed for.
    static func healthy(origin: String, token: String?) async -> Bool {
        guard let url = URL(string: origin + "/v1/health") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 2)
        if let token, !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        guard let (data, response) = try? await Net.session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return false }
        struct Health: Decodable { var healthy: Bool }
        return (try? JSONDecoder().decode(Health.self, from: data))?.healthy ?? false
    }
}
