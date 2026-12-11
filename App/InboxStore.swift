import Foundation
import InboxCore

/// Where the app keeps its messages. The GRDB database (WP2.2) replaces the JSON file behind this protocol.
@MainActor
protocol InboxStoring: AnyObject {
    func load() -> InboxItems
    func save(_ items: InboxItems) throws
}

@MainActor
final class JSONInboxStore: InboxStoring {
    nonisolated static var defaultURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("inbox.json")
    }

    private let url: URL

    init(url: URL = JSONInboxStore.defaultURL) { self.url = url }

    func load() -> InboxItems {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(InboxItems.self, from: $0) } ?? InboxItems()
    }

    func save(_ items: InboxItems) throws {
        try JSONEncoder().encode(items).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct ImportedFile: Sendable {
    let name: String
    let file: EventFile
}

struct ImportBatch: Sendable {
    var files: [ImportedFile] = []
    var unreadable: [String] = []
    var probes: [String] = []
}

/// Reads `Events/` (the files the extension wrote). Deleting is a separate step, after the store has saved.
enum EventImporter {
    static func read() -> ImportBatch {
        var batch = ImportBatch()
        for name in SharedFiles.list("Events") where name.hasSuffix(".json") {
            if name.hasPrefix("probe-") {
                batch.probes.append(name)
                continue
            }
            guard let data = SharedFiles.read(name, in: "Events") else { continue }
            if let file = try? JSONDecoder().decode(EventFile.self, from: data) {
                batch.files.append(ImportedFile(name: name, file: file))
            } else {
                batch.unreadable.append(name)
            }
        }
        return batch
    }

    static func discard(_ names: [String]) {
        for name in names { SharedFiles.remove(name, in: "Events") }
    }
}
