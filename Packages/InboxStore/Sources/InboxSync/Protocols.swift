import Foundation
import InboxCore

/// Why a relay call failed. The relay being unreachable is a normal state (away from home), not an error to show.
public enum RelayFailure: Error, Equatable, Sendable {
    case unreachable
    /// HTTP status and the relay's error code, if it sent one.
    case status(Int, code: String?)
    case badReply
}

/// The relay's side of sync (`docs/GATEWAY-API.md`). The app's `GatewayClient` is the real one.
public protocol RelayAPI: Sendable {
    /// True when the relay answers: the phone is at home.
    func probe() async -> Bool
    func register(_ registration: DeviceRegistration) async throws -> RegistrationReply
    func journal(after: Int, limit: Int) async throws -> JournalReply
    func receipts(_ request: ReceiptsRequest) async throws
}

public struct NtfyReplay: Sendable {
    public var events: [NtfyEvent]
    /// ntfy cut the replay at its size cap (`X-Messages-Truncated`).
    public var truncated: Bool

    public init(events: [NtfyEvent], truncated: Bool = false) { self.events = events; self.truncated = truncated }
}

public struct NtfyLiveStream: Sendable {
    public var truncated: Bool
    /// Replayed events first, then live ones; throws when the connection drops.
    public var events: AsyncThrowingStream<NtfyEvent, Error>

    public init(truncated: Bool = false, events: AsyncThrowingStream<NtfyEvent, Error>) {
        self.truncated = truncated; self.events = events
    }
}

/// The ntfy server's side (`/<topics>/json`).
public protocol NtfyAPI: Sendable {
    /// One-shot read (`poll=1`). `since` is a Unix time or `all`.
    func poll(topics: [String], since: String) async throws -> NtfyReplay
    /// One connection for all topics, replaying from `since` (Unix time) first.
    func stream(topics: [String], since: Int) async throws -> NtfyLiveStream
}

/// Files in the shared folder written by the notification extension, read in order and removed after the database has them.
public struct FolderBatch<Item: Sendable>: Sendable {
    public var items: [Item]
    /// One per item, in order.
    public var handles: [String]

    public init(items: [Item] = [], handles: [String] = []) { self.items = items; self.handles = handles }
}

public protocol EventFolder: Sendable {
    func readEvents() -> FolderBatch<EventFile>
    func discardEvents(_ handles: [String])
    func readReceipts() -> FolderBatch<ReceiptFile>
    func discardReceipts(_ handles: [String])
}

/// Keys for opening sealed events (the Keychain, in the app).
public protocol SealKeys: Sendable {
    func deviceId() -> String?
    func key(forId keyId: String) -> Data?
}

/// Where the phone stands with its home server.
public enum LinkState: String, Sendable, Equatable {
    case stopped
    /// Trying; not yet live.
    case connecting
    /// Connected to the stream and caught up.
    case live
    /// The relay cannot be reached: away from home. Messages still arrive by push.
    case away
}
