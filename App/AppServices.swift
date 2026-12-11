import Foundation
import InboxCore
import InboxSync

/// The extension's files in the App Group folder, read for the sync engine. Files nobody can read are deleted; the probe
/// files of the WP0.3 diagnostics are left to the Debug screen except for old ones.
struct SharedFolder: EventFolder {
    func readEvents() -> FolderBatch<EventFile> {
        var batch = FolderBatch<EventFile>()
        let names = SharedFiles.list("Events").filter { $0.hasSuffix(".json") }
        for name in names.filter({ $0.hasPrefix("probe-") }).dropLast() { SharedFiles.remove(name, in: "Events") }
        for name in names where !name.hasPrefix("probe-") {
            guard let data = SharedFiles.read(name, in: "Events") else { continue }
            if let file = try? JSONDecoder().decode(EventFile.self, from: data) {
                batch.items.append(file)
                batch.handles.append(name)
            } else {
                SharedFiles.remove(name, in: "Events")
            }
        }
        return batch
    }

    func discardEvents(_ handles: [String]) { for name in handles { SharedFiles.remove(name, in: "Events") } }

    func readReceipts() -> FolderBatch<ReceiptFile> {
        var batch = FolderBatch<ReceiptFile>()
        for name in SharedFiles.list("Receipts").filter({ $0.hasSuffix(".json") }).prefix(500) {
            guard let data = SharedFiles.read(name, in: "Receipts") else { continue }
            if let file = try? JSONDecoder().decode(ReceiptFile.self, from: data) {
                batch.items.append(file)
                batch.handles.append(name)
            } else {
                SharedFiles.remove(name, in: "Receipts")
            }
        }
        return batch
    }

    func discardReceipts(_ handles: [String]) { for name in handles { SharedFiles.remove(name, in: "Receipts") } }
}

/// The sealing keys in the shared keychain.
struct KeychainSealKeys: SealKeys {
    func deviceId() -> String? { Secrets.store.get(Secrets.deviceId) }
    func key(forId keyId: String) -> Data? { Secrets.store.get(Secrets.sealKey(keyId)).flatMap(Base64URL.decode) }
}

/// Downloads files with a background URLSession (PLAN 5.8): the transfer continues while the app is suspended and the app is
/// relaunched to record it. The ntfy token is sent only to the file's own origin and dropped at every redirect to another one.
final class FileTransfers: NSObject, FileDownloader, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = FileTransfers()

    /// Set by the app delegate when iOS relaunches the app for finished transfers.
    nonisolated(unsafe) var backgroundCompletion: (() -> Void)?

    private struct Tag: Codable { var messageId: Int64; var path: String }

    private let lock = NSLock()
    private var finishedHere: Set<Int> = []
    private lazy var session: URLSession = {
        let config: URLSessionConfiguration
        if AppEnvironment.isFake {
            config = .ephemeral
            #if DEBUG
            config.protocolClasses = [FakeServer.self] + (config.protocolClasses ?? [])
            #endif
        } else {
            config = .background(withIdentifier: (Bundle.main.bundleIdentifier ?? "app") + ".files")
            config.sessionSendsLaunchEvents = true
            config.isDiscretionary = false
        }
        config.waitsForConnectivity = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    /// Reconnects to transfers that were running when the app was last closed.
    func reconnect() { _ = session }

    func start(_ request: DownloadRequest) {
        let session = session
        Task {
            let tasks = await session.allTasks
            if tasks.contains(where: { Self.tag(of: $0)?.messageId == request.messageId }) { return }
            var urlRequest = URLRequest(url: request.url)
            if request.withCredentials, let token = Secrets.store.get(Secrets.ntfyToken), !token.isEmpty {
                urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            let task = session.downloadTask(with: urlRequest)
            task.taskDescription = (try? JSONEncoder().encode(Tag(messageId: request.messageId, path: request.path)))
                .flatMap { String(data: $0, encoding: .utf8) }
            task.resume()
        }
    }

    func cancel(messageId: Int64) {
        let session = session
        Task {
            for task in await session.allTasks where Self.tag(of: task)?.messageId == messageId { task.cancel() }
        }
    }

    private static func tag(of task: URLSessionTask) -> Tag? {
        task.taskDescription.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(Tag.self, from: $0) }
    }

    private func report(_ tag: Tag, _ result: DownloadResult) {
        Task { @MainActor in await AppModel.shared.attachmentFinished(messageId: tag.messageId, path: tag.path, result: result) }
    }

    // MARK: delegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let tag = Self.tag(of: downloadTask) else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        lock.withLock { _ = finishedHere.insert(downloadTask.taskIdentifier) }
        guard (200..<300).contains(status) else {
            report(tag, .failure(status == 404 || status == 410 ? "The server no longer has this file." : "The server answered \(status)."))
            return
        }
        do {
            report(tag, .success(bytes: try AppFiles.place(location, at: tag.path)))
        } catch {
            report(tag, .failure("The file could not be saved: \(error.localizedDescription)"))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let handled = lock.withLock { finishedHere.remove(task.taskIdentifier) != nil }
        guard !handled, let tag = Self.tag(of: task) else { return }
        if (error as? URLError)?.code == .cancelled {
            report(tag, .cancelled)
        } else {
            report(tag, .failure(error?.localizedDescription ?? "The download stopped."))
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        var next = request
        if let from = task.originalRequest?.url, Identifiers.origin(of: from.absoluteString) != request.url.flatMap({ Identifiers.origin(of: $0.absoluteString) }) {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(next)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
