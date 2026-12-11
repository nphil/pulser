import Foundation

/// What a file is, for the thumbnail or chip and for the choice of viewer (PLAN 5.8).
public enum AttachmentKind: String, Sendable, Equatable, Codable {
    case image, gif, video, audio, pdf, text, document, archive, other

    /// Shown as a thumbnail rather than a chip.
    public var isMedia: Bool { self == .image || self == .gif || self == .video }
}

/// Where a file is, for the screens. Never a spinner without an end: every state names what happens next.
public enum AttachmentState: String, Sendable, Equatable, Codable {
    case notDownloaded, downloading, ready, waitingForHome, expired, failed

    public var canStart: Bool { self == .notDownloaded || self == .failed || self == .waitingForHome }
    public var canCancel: Bool { self == .downloading }
    public var hasFile: Bool { self == .ready }
}

/// The setting "Download files automatically".
public enum AutoDownload: String, Sendable, Equatable, Codable, CaseIterable {
    case always, under25MB, onlyOnTap

    public static let limitBytes = 25 * 1024 * 1024
}

public enum DownloadDecision: Sendable, Equatable {
    /// Start now; the ntfy token is sent only when `sendCredentials`.
    case start(sendCredentials: Bool)
    /// The file is on the ntfy server and the phone is away.
    case waitForHome
    /// The server's expiry time has passed.
    case expired
    /// Only when the user taps.
    case manual
    /// No usable address.
    case unavailable
}

/// Pure rules for files on messages. The ntfy-ios cases (`NotificationTests`, attachment parts) are ported in the tests.
public enum AttachmentRules {
    /// The name, else the last part of the address, else "attachment".
    public static func displayName(_ a: NtfyAttachment) -> String {
        if let name = a.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        if let url = a.url.flatMap({ URL(string: $0) }), !url.lastPathComponent.isEmpty, url.lastPathComponent != "/" {
            return url.lastPathComponent
        }
        return "attachment"
    }

    /// `expires` is the server's time of deletion; 0 or missing means none.
    public static func isExpired(_ a: NtfyAttachment, now: Int) -> Bool {
        guard let expires = a.expires, expires > 0 else { return false }
        return expires <= now
    }

    private static let extensionKinds: [String: AttachmentKind] = [
        "jpg": .image, "jpeg": .image, "png": .image, "heic": .image, "heif": .image, "webp": .image, "bmp": .image,
        "tif": .image, "tiff": .image, "svg": .image, "gif": .gif,
        "mp4": .video, "mov": .video, "m4v": .video, "mkv": .video, "webm": .video, "avi": .video,
        "mp3": .audio, "m4a": .audio, "wav": .audio, "aac": .audio, "flac": .audio, "ogg": .audio, "opus": .audio,
        "pdf": .pdf,
        "txt": .text, "log": .text, "md": .text, "json": .text, "csv": .text, "xml": .text, "yaml": .text, "yml": .text,
        "doc": .document, "docx": .document, "xls": .document, "xlsx": .document, "ppt": .document, "pptx": .document,
        "pages": .document, "numbers": .document, "key": .document, "rtf": .document,
        "zip": .archive, "gz": .archive, "tar": .archive, "7z": .archive, "rar": .archive,
    ]

    /// The kind from the declared type, else from the file name's extension.
    public static func kind(_ a: NtfyAttachment) -> AttachmentKind {
        kind(type: a.type, name: displayName(a))
    }

    public static func kind(type: String?, name: String) -> AttachmentKind {
        let type = (type ?? "").lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if type == "image/gif" { return .gif }
        if type.hasPrefix("image/") { return .image }
        if type.hasPrefix("video/") { return .video }
        if type.hasPrefix("audio/") { return .audio }
        if type == "application/pdf" { return .pdf }
        if type.hasPrefix("text/") || type == "application/json" || type == "application/xml" { return .text }
        let ext = (name as NSString).pathExtension.lowercased()
        if let kind = extensionKinds[ext] { return kind }
        if type.contains("zip") || type.contains("tar") || type.contains("compressed") { return .archive }
        if type.contains("officedocument") || type.contains("msword") || type.contains("ms-excel") || type.contains("powerpoint") {
            return .document
        }
        return .other
    }

    public static func isImage(_ a: NtfyAttachment) -> Bool {
        let k = kind(a)
        return k == .image || k == .gif
    }

    /// What the first bytes of a file say it is (nil when they say nothing). The file's content outranks the declared type.
    public static func sniff(prefix: Data) -> AttachmentKind? {
        let b = [UInt8](prefix.prefix(16))
        func starts(_ s: [UInt8], at offset: Int = 0) -> Bool {
            b.count >= offset + s.count && Array(b[offset..<offset + s.count]) == s
        }
        if starts([0x89, 0x50, 0x4E, 0x47]) || starts([0xFF, 0xD8, 0xFF]) { return .image }
        if starts(Array("GIF8".utf8)) { return .gif }
        if starts(Array("RIFF".utf8)), starts(Array("WEBP".utf8), at: 8) { return .image }
        if starts(Array("RIFF".utf8)), starts(Array("WAVE".utf8), at: 8) { return .audio }
        if starts(Array("ftyp".utf8), at: 4) {
            return starts(Array("heic".utf8), at: 8) || starts(Array("heix".utf8), at: 8) || starts(Array("mif1".utf8), at: 8)
                ? .image : (starts(Array("M4A ".utf8), at: 8) ? .audio : .video)
        }
        if starts(Array("%PDF".utf8)) { return .pdf }
        if starts(Array("ID3".utf8)) || starts([0xFF, 0xFB]) || starts(Array("OggS".utf8)) || starts(Array("fLaC".utf8)) {
            return .audio
        }
        if starts([0x50, 0x4B, 0x03, 0x04]) { return .archive }
        return nil
    }

    /// The content decides when it recognises the file; otherwise the declared kind stands.
    public static func resolve(declared: AttachmentKind, sniffed: AttachmentKind?) -> AttachmentKind {
        guard let sniffed else { return declared }
        // A zip is also what Office documents are: keep the more specific declared kind.
        if sniffed == .archive, declared == .document { return declared }
        return sniffed
    }

    /// A file name that cannot leave its folder: no path parts, no control characters, no leading dots, at most 100 bytes
    /// with the extension kept.
    public static func safeFileName(_ name: String) -> String {
        var s = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        s = String(s.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0 != ":" && $0 != "\0" })
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix(".") { s.removeFirst() }
        if s.isEmpty { return "file" }
        if s.utf8.count > 100 {
            let ext = (s as NSString).pathExtension
            let keep = ext.isEmpty || ext.utf8.count > 12 ? "" : "." + ext
            var base = String(s.dropLast(keep.count))
            while base.utf8.count + keep.utf8.count > 100 { base.removeLast() }
            s = base + keep
        }
        return s
    }

    private static func safeComponent(_ s: String) -> String {
        let out = String(s.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
        return out.isEmpty ? "event" : out
    }

    /// `Attachments/<event id>/<safe name>`, relative to the app's own files folder.
    public static func relativePath(eventId: String, name: String) -> String {
        "Attachments/\(safeComponent(eventId))/\(safeFileName(name))"
    }

    /// True only when the address is on exactly the ntfy origin (scheme, host and port): the one place the token may go.
    public static func sendsCredentials(url: String, ntfyOrigin: String?) -> Bool {
        guard let ntfyOrigin, let origin = Identifiers.origin(of: url) else { return false }
        return origin == Identifiers.origin(of: ntfyOrigin)
    }

    /// The first state of a file that just arrived with a message.
    public static func initialState(_ a: NtfyAttachment, now: Int) -> AttachmentState {
        isExpired(a, now: now) ? .expired : .notDownloaded
    }

    /// Whether, and how, to fetch a file now. `manual` is true when the user asked for it.
    public static func decide(
        _ a: NtfyAttachment, now: Int, atHome: Bool, setting: AutoDownload, loadOtherSites: Bool, ntfyOrigin: String?,
        manual: Bool = false
    ) -> DownloadDecision {
        guard let url = a.url, !url.isEmpty, Identifiers.origin(of: url) != nil else { return .unavailable }
        if isExpired(a, now: now) { return .expired }
        let ours = sendsCredentials(url: url, ntfyOrigin: ntfyOrigin)
        let sizeAllows: Bool = switch setting {
        case .always: true
        case .under25MB: (a.size ?? Int.max) <= AutoDownload.limitBytes
        case .onlyOnTap: false
        }
        if ours {
            guard atHome else { return .waitForHome }
            return manual || sizeAllows ? .start(sendCredentials: true) : .manual
        }
        return manual || (loadOtherSites && sizeAllows) ? .start(sendCredentials: false) : .manual
    }
}
