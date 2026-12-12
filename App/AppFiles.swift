import Foundation

/// The app's own folders (not the shared App Group): the database and downloaded files.
enum AppFiles {
    static var fakeRoot: URL { FileManager.default.temporaryDirectory.appendingPathComponent("fake-app", isDirectory: true) }

    /// Application Support, or a fresh temporary folder for the UI tests. Resolved and created once: list rows ask for file addresses
    /// while they draw, and that must not touch the disk.
    static let root: URL = {
        let base: URL
        if AppEnvironment.isFake {
            base = fakeRoot
        } else {
            base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
                ?? FileManager.default.temporaryDirectory
        }
        try? FileManager.default.createDirectory(
            at: base, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return base
    }()

    static var databaseURL: URL { root.appendingPathComponent("inbox.sqlite") }

    /// `path` is the relative path the store keeps (`Attachments/<event id>/<name>`).
    static func fileURL(_ path: String) -> URL { root.appendingPathComponent(path) }

    static func fileExists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: fileURL(path).path) }

    static func remove(_ path: String) {
        let url = fileURL(path)
        try? FileManager.default.removeItem(at: url)
        // The per-message folder goes with its last file.
        let folder = url.deletingLastPathComponent()
        if folder.lastPathComponent != "Attachments", ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).isEmpty {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// Moves a finished download into place and protects it like the database.
    static func place(_ temporary: URL, at path: String) throws -> Int {
        let url = fileURL(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: temporary, to: url)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        return (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }
}
