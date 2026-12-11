import Foundation
import InboxCore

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
}

/// The relay's device API (`docs/GATEWAY-API.md`). Credentials go only to the origin they belong to.
struct GatewayClient: Sendable {
    enum Failure: Error {
        case unreachable
        case status(Int, RelayErrorBody.Detail?)
        case badReply
    }

    let origin: String
    let deviceId: String
    let token: String?

    func pair(code: String, deviceName: String) async throws -> PairReply {
        try await call("POST", "/pair", body: PairRequest(code: code, deviceId: deviceId, deviceName: deviceName), auth: false)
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
            throw Failure.status(http.statusCode, try? JSONDecoder().decode(RelayErrorBody.self, from: data).error)
        }
        do {
            return try JSONDecoder().decode(Reply.self, from: data)
        } catch {
            throw Failure.badReply
        }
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
