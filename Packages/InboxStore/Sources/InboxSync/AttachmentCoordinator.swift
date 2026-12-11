import Foundation
import InboxCore
import InboxStore

/// One file to fetch. The ntfy token is attached only when `withCredentials` (the exact ntfy origin).
public struct DownloadRequest: Sendable, Equatable {
    public var messageId: Int64
    public var url: URL
    /// Where it goes, relative to the app's files folder.
    public var path: String
    public var withCredentials: Bool
    public var expectedBytes: Int?
}

public enum DownloadResult: Sendable, Equatable {
    case success(bytes: Int)
    case failure(String)
    case cancelled
}

/// The transfer itself (a background URLSession in the app). `start` returns at once; the outcome is reported with
/// `AttachmentCoordinator.finished`, also after the app was relaunched for a finished transfer.
public protocol FileDownloader: Sendable {
    func start(_ request: DownloadRequest)
    func cancel(messageId: Int64)
}

public struct AttachmentPolicy: Sendable, Equatable {
    public var atHome: Bool
    public var setting: AutoDownload
    public var loadOtherSites: Bool
    public var ntfyOrigin: String?

    public init(atHome: Bool, setting: AutoDownload, loadOtherSites: Bool, ntfyOrigin: String?) {
        self.atHome = atHome; self.setting = setting; self.loadOtherSites = loadOtherSites; self.ntfyOrigin = ntfyOrigin
    }
}

/// Decides and starts downloads (PLAN 5.8). Files on the ntfy server come automatically at home; away they wait and start
/// when home returns. Nothing is fetched twice at once, and at most `maxActive` run together.
public actor AttachmentCoordinator {
    private let store: InboxStore
    private let downloader: any FileDownloader
    private let policy: @Sendable () async -> AttachmentPolicy
    private let removeFile: @Sendable (String) -> Void
    private let clock: @Sendable () -> Int
    private let maxActive: Int
    private var active: Set<Int64> = []

    public init(
        store: InboxStore, downloader: any FileDownloader, policy: @escaping @Sendable () async -> AttachmentPolicy,
        removeFile: @escaping @Sendable (String) -> Void, maxActive: Int = 3,
        clock: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) }
    ) {
        self.store = store; self.downloader = downloader; self.policy = policy; self.removeFile = removeFile
        self.maxActive = maxActive; self.clock = clock
    }

    /// Looks at files that are waiting, after a message arrived or the phone came home.
    public func scan() async {
        try? store.expireAttachments(now: clock())
        let p = await policy()
        for job in (try? store.attachmentJobs()) ?? [] { await handle(job, p, manual: false) }
    }

    /// The user asked for this file.
    @discardableResult
    public func request(messageId: Int64) async -> DownloadDecision? {
        guard let info = try? store.attachment(messageId: messageId), info.state.canStart else { return nil }
        let job = AttachmentJob(messageId: messageId, eventId: "", topic: "", attachment: info.attachment, state: info.state)
        let p = await policy()
        return await handle(job, p, manual: true)
    }

    public func cancel(messageId: Int64) {
        guard active.remove(messageId) != nil else { return }
        downloader.cancel(messageId: messageId)
        try? store.setAttachment(messageId: messageId, state: .notDownloaded)
    }

    @discardableResult
    private func handle(_ job: AttachmentJob, _ p: AttachmentPolicy, manual: Bool) async -> DownloadDecision {
        let decision = AttachmentRules.decide(
            job.attachment, now: clock(), atHome: p.atHome, setting: p.setting, loadOtherSites: p.loadOtherSites,
            ntfyOrigin: p.ntfyOrigin, manual: manual)
        switch decision {
        case .start(let credentials):
            guard !active.contains(job.messageId), active.count < maxActive, let text = job.attachment.url, let url = URL(string: text)
            else { return decision }
            let name = AttachmentRules.displayName(job.attachment)
            let path = AttachmentRules.relativePath(eventId: job.eventId.isEmpty ? "m\(job.messageId)" : job.eventId, name: name)
            active.insert(job.messageId)
            try? store.setAttachment(messageId: job.messageId, state: .downloading, bytes: 0)
            downloader.start(DownloadRequest(
                messageId: job.messageId, url: url, path: path, withCredentials: credentials, expectedBytes: job.attachment.size))
        case .waitForHome:
            if job.state != .waitingForHome { try? store.setAttachment(messageId: job.messageId, state: .waitingForHome) }
        case .expired:
            try? store.setAttachment(messageId: job.messageId, state: .expired)
        case .unavailable:
            try? store.setAttachment(messageId: job.messageId, state: .failed, error: "No address for this file")
        case .manual:
            if job.state == .waitingForHome { try? store.setAttachment(messageId: job.messageId, state: .notDownloaded) }
        }
        return decision
    }

    /// Called by the downloader when a transfer ends. If the message is gone meanwhile the file is deleted.
    public func finished(messageId: Int64, path: String, result: DownloadResult) async {
        active.remove(messageId)
        let current = try? store.attachment(messageId: messageId)
        switch result {
        case .success(let bytes):
            if current != nil { try? store.setAttachment(messageId: messageId, state: .ready, path: path, bytes: bytes) } else { removeFile(path) }
        case .failure(let reason):
            if current != nil { try? store.setAttachment(messageId: messageId, state: .failed, error: reason) }
        case .cancelled:
            if current?.state == .downloading { try? store.setAttachment(messageId: messageId, state: .notDownloaded) }
        }
        await scan()
    }
}
