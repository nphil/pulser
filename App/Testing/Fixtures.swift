#if DEBUG
import InboxCore
import InboxStore
import UIKit

/// A phone that already follows a few channels, with the messages of the design mocks: UI tests launch with
/// `-fakeServer YES -fixtures YES` and take screenshots of finished screens.
enum Fixtures {
    static var isOn: Bool { AppEnvironment.isFake && UserDefaults.standard.bool(forKey: "fixtures") }

    private struct Channel {
        let topic: String
        let name: String
        let icon: String
        let hue: Int
        var pinned = false
        var muted = false
    }

    private static let channels = [
        Channel(topic: "uptime", name: "Uptime", icon: "antenna.radiowaves.left.and.right", hue: 11, pinned: true),
        Channel(topic: "beastnas", name: "BeastNAS", icon: "server.rack", hue: 5, pinned: true),
        Channel(topic: "media", name: "Media", icon: "play.rectangle.fill", hue: 2, pinned: true),
        Channel(topic: "cody", name: "Cody", icon: "text.bubble.fill", hue: 9, pinned: true),
        Channel(topic: "reprise", name: "Reprise", icon: "forward.fill", hue: 1),
        Channel(topic: "home", name: "Home", icon: "house.fill", hue: 4),
        Channel(topic: "backups", name: "Backups", icon: "externaldrive.fill", hue: 7, muted: true),
    ]

    /// Pairs the phone with the fake servers and fills the database.
    static func seed(store: InboxStore, settings: inout AppSettings) {
        settings.ntfyURL = "https://ntfy.fake"
        settings.relayURL = "https://relay.fake"
        settings.deviceName = "Test phone"
        settings.paired = true
        settings.autoDownload = .onlyOnTap
        SettingsStore.save(settings)
        Secrets.store.set("fixture-device", for: Secrets.deviceId)
        Secrets.store.set(FakeServer.token, for: Secrets.relayToken)
        Secrets.store.set("https://relay.fake", for: Secrets.relayOrigin)

        let origin = "https://ntfy.fake"
        let now = InboxStore.now()
        try? store.setSubscribed(origin: origin, topics: channels.map(\.topic), now: now - 40 * 86400)

        func event(_ id: String, _ topic: String, _ age: Int, _ title: String, _ body: String, priority: Int = 3, markdown: Bool = false,
                   actions: [NtfyAction] = [], attachment: NtfyAttachment? = nil) -> InboxEvent {
            InboxEvent(
                eventId: id, topic: topic, logicalId: id, time: now - age, title: title, message: body, priority: priority,
                contentType: markdown ? "text/markdown" : nil, actions: actions, attachment: attachment, receivedAt: (now - age) * 1000)
        }
        let view = { (label: String, url: String) in NtfyAction(action: "view", label: label, url: url) }
        let plan = "Reply finished · \(brandName) plan"
        func attachment(_ name: String, _ type: String, _ size: Int, expires: Int = now + 86400) -> NtfyAttachment {
            NtfyAttachment(name: name, type: type, size: size, expires: expires, url: "https://ntfy.fake/file/\(name)")
        }
        let events = [
            event("f-uptime-1", "uptime", 120, "Plex is down", "Health check failed 3 times. The last answer was a 502.", priority: 5,
                  actions: [view("Restart Plex", "https://plex.fake/restart"), view("Open status", "https://status.fake")]),
            event("f-nas-1", "beastnas", 18 * 60, "Disk 3 is running hot", "42 °C and rising. The fan curve is on Quiet.", priority: 4),
            event("f-media-1", "media", 41 * 60, "The Bear · S04E03 is ready", "Episode 3 finished downloading (1.4 GB)."),
            event("f-media-2", "media", 52 * 60, "Severance · S03E05 is ready", "Episode 5 finished downloading."),
            event("f-media-3", "media", 64 * 60, "Andor · S02E08 is ready", "Episode 8 finished downloading."),
            event("f-media-4", "media", 75 * 60, "Slow Horses · S05E02 is ready", "Episode 2 finished downloading."),
            event("f-media-5", "media", 88 * 60, "Shōgun · S02E01 is ready", "Episode 1 finished downloading."),
            event("f-media-6", "media", 99 * 60, "The Pitt · S02E04 is ready", "Episode 4 finished downloading."),
            event("f-cody-1", "cody", 3 * 3600, plan, "Drafted the phase 3 steps and the open questions.\n\n- **Done:** theme runtime\n- **Next:** screens\n\n> Plan attached.",
                  markdown: true, attachment: attachment("plan.pdf", "application/pdf", 182_000)),
            event("f-reprise-1", "reprise", 5 * 3600, "Skipped the intro", "Season 2 · episode 4 on the living-room TV."),
            event("f-home-1", "home", 6 * 3600, "Someone is at the door", "Front door camera.", attachment: attachment("door.png", "image/png", 40_000)),
            event("f-uptime-0", "uptime", 26 * 3600, "Plex is back", "Up again after 4 minutes."),
            event("f-home-0", "home", 28 * 3600, "Garage door left open", "It has been open for 20 minutes.", priority: 4),
            event("f-backups-1", "backups", 27 * 3600, "Nightly backup finished", "412 GB in 38 minutes."),
            event("f-backups-2", "backups", 29 * 3600, "Log from last night", "Attached.", attachment: attachment("backup.log", "text/plain", 3_200, expires: now - 3600)),
            event("f-backups-3", "backups", 30 * 3600, "Archive of the week", "Attached.", attachment: attachment("week.zip", "application/zip", 880_000_000)),
            event("f-backups-4", "backups", 31 * 3600, "Clip from the garage", "Attached.", attachment: attachment("garage.mp4", "video/mp4", 120_000_000)),
            event("f-backups-5", "backups", 32 * 3600, "Photo set", "Attached.", attachment: attachment("photos.zip", "application/zip", 12_000_000)),
            event("f-backups-6", "backups", 33 * 3600, "Disk image", "Attached.", attachment: attachment("disk.img", "application/octet-stream", 90_000_000)),
        ]
        guard let result = try? store.apply(events, origin: origin, now: now) else { return }
        let ids = Dictionary(uniqueKeysWithValues: result.outcomes.compactMap { out in out.messageId.map { (out.eventId, $0) } })

        for record in (try? store.channels()) ?? [] {
            guard let spec = channels.first(where: { $0.topic == record.topic }) else { continue }
            var edit = ChannelEdit(name: .some(spec.name), icon: spec.icon, hue: spec.hue, pinned: spec.pinned)
            if spec.muted { edit.muteUntil = .some(now + 10 * 365 * 86400) }
            try? store.updateChannel(id: record.id, edit)
        }

        if UserDefaults.standard.bool(forKey: "fakeIncomplete") { try? store.markIncomplete(topics: ["media"], before: now - 3 * 86400) }

        // Read: the mock shows Cody's reply and the older items as read.
        for key in ["f-cody-1", "f-reprise-1", "f-home-1", "f-uptime-0", "f-home-0", "f-backups-1"] {
            if let id = ids[key] { try? store.markRead(id: id) }
        }

        // Files: a real PNG and PDF on disk, the rest in the other states.
        place(ids["f-cody-1"], store, "plan.pdf", "f-cody-1", pdf())
        place(ids["f-home-1"], store, "door.png", "f-home-1", png())
        if let id = ids["f-backups-3"] { try? store.setAttachment(messageId: id, state: .waitingForHome) }
        if let id = ids["f-backups-4"] { try? store.setAttachment(messageId: id, state: .downloading) }
        if let id = ids["f-backups-5"] { try? store.setAttachment(messageId: id, state: .failed, error: "The server did not answer.") }
        if let id = ids["f-backups-2"] { try? store.setAttachment(messageId: id, state: .expired) }
    }

    private static func place(_ id: Int64?, _ store: InboxStore, _ name: String, _ event: String, _ data: Data) {
        guard let id else { return }
        let path = "Attachments/\(event)/\(name)"
        let url = AppFiles.fileURL(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
        try? store.setAttachment(messageId: id, state: .ready, path: path, bytes: data.count)
    }

    private static func png() -> Data {
        let size = CGSize(width: 640, height: 400)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            let colors = [UIColor.systemTeal.cgColor, UIColor.systemIndigo.cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            UIColor.white.withAlphaComponent(0.85).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 220, y: 100, width: 200, height: 200))
        }
    }

    private static func pdf() -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            ("Plan" as NSString).draw(at: CGPoint(x: 48, y: 48), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28)])
        }
    }
}
#endif
