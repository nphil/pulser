import Foundation

/// The App Group folder (PLAN 5.3). Only the app replaces files; the extension writes new files only.
enum SharedFiles {
    /// The App Group id arrives through the Info.plist (from Config/Brand.xcconfig).
    static var groupID: String { Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? "" }

    /// UI tests run without the shared container: they point the app at a folder of its own.
    nonisolated(unsafe) static var overrideRoot: URL?

    static func root() -> URL? {
        overrideRoot ?? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    }

    static func directory(_ name: String, create: Bool = false) -> URL? {
        guard let dir = root()?.appendingPathComponent(name, isDirectory: true) else { return nil }
        if create { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        return dir
    }

    private static let protection: Data.WritingOptions = .completeFileProtectionUntilFirstUserAuthentication

    /// Atomic replace. App only.
    static func replace(_ data: Data, name: String, in folder: String) throws {
        guard let dir = directory(folder, create: true) else { throw CocoaError(.fileNoSuchFile) }
        try data.write(to: dir.appendingPathComponent(name), options: [.atomic, protection])
    }

    /// A new file that is never rewritten; false when the name already exists.
    @discardableResult
    static func writeNew(_ data: Data, name: String, in folder: String) throws -> Bool {
        guard let dir = directory(folder, create: true) else { throw CocoaError(.fileNoSuchFile) }
        // `.withoutOverwriting` traps in Data.write (seen on the simulator), so the check is explicit. A rare double write
        // of the same event writes identical content, which is harmless.
        if exists(name, in: folder) { return false }
        try data.write(to: dir.appendingPathComponent(name), options: [.atomic, protection])
        return true
    }

    static func read(_ name: String, in folder: String) -> Data? {
        directory(folder).flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }
    }

    static func list(_ folder: String) -> [String] {
        guard let dir = directory(folder) else { return [] }
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    static func remove(_ name: String, in folder: String) {
        if let dir = directory(folder) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
    }

    static func exists(_ name: String, in folder: String) -> Bool {
        directory(folder).map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) } ?? false
    }
}
