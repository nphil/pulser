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
        Channel(topic: "beastnas-server", name: "Uptime", icon: "waveform.path.ecg", hue: 11, pinned: true),
        Channel(topic: "beastnas", name: "BeastNAS", icon: "server.rack", hue: 5, pinned: true),
        Channel(topic: "media", name: "Media", icon: "play.rectangle.fill", hue: 2),
        Channel(topic: "reprise", name: "Reprise", icon: "arrow.triangle.2.circlepath", hue: 1),
        Channel(topic: "cody", name: "Cody", icon: "terminal", hue: 9, muted: true),
        Channel(topic: "home", name: "Home", icon: "house.fill", hue: 4),
        Channel(topic: "backups", name: "Backups", icon: "archivebox", hue: 7, muted: true),
    ]

    /// `-fakeServer YES -perfFixtures YES`: 500 messages over 24 channels, for the scroll performance test.
    static var isPerf: Bool { AppEnvironment.isFake && UserDefaults.standard.bool(forKey: "perfFixtures") }

    private static func pair(_ settings: inout AppSettings) {
        settings.ntfyURL = "https://ntfy.fake"
        settings.relayURL = "https://relay.fake"
        settings.deviceName = "Test phone"
        settings.paired = true
        settings.autoDownload = .onlyOnTap
        SettingsStore.save(settings)
        Secrets.store.set("fixture-device", for: Secrets.deviceId)
        Secrets.store.set(FakeServer.token, for: Secrets.relayToken)
        Secrets.store.set("https://relay.fake", for: Secrets.relayOrigin)
    }

    /// 500 messages spread over 24 channels and the last 20 days, one in ten unread, one in seven with a long body.
    static func seedPerf(store: InboxStore, settings: inout AppSettings) {
        pair(&settings)
        let origin = "https://ntfy.fake"
        let now = InboxStore.now()
        let symbols = ["bell.fill", "server.rack", "externaldrive.fill", "play.rectangle.fill", "house.fill", "lock.fill", "bolt.fill", "cloud.fill"]
        let topics = (0..<24).map { "perf-\($0)" }
        try? store.setSubscribed(origin: origin, topics: topics, now: now - 40 * 86400)
        let events = (0..<500).map { index -> InboxEvent in
            let age = index * 3_400 + (index * 37) % 900
            let body = index % 7 == 0
                ? "Line one of a longer message that wraps over several lines so the row height varies. Line two carries the detail the sender wanted to show. Line three ends it."
                : "Short message number \(index)."
            // One in nine carries a picture, so the fling crosses thumbnails the way the phone's inbox does.
            let picture = index % 9 == 4
                ? NtfyAttachment(name: "pic-\(index).png", type: "image/png", size: 40_000, expires: now + 86400, url: "https://ntfy.fake/file/pic-\(index).png")
                : nil
            return InboxEvent(
                eventId: "p-\(index)", topic: topics[index % topics.count], logicalId: "p-\(index)", time: now - age,
                title: "Event \(index) from channel \(index % topics.count)", message: body, priority: index % 11 == 0 ? 4 : 3,
                contentType: nil, actions: [], attachment: picture, receivedAt: (now - age) * 1000)
        }
        guard let result = try? store.apply(events, origin: origin, now: now) else { return }
        let ids = Dictionary(uniqueKeysWithValues: result.outcomes.compactMap { out in out.messageId.map { (out.eventId, $0) } })
        for index in 0..<500 where index % 10 != 0 {
            if let id = ids["p-\(index)"] { try? store.markRead(id: id) }
        }
        let picture = png()
        for index in 0..<500 where index % 9 == 4 { place(ids["p-\(index)"], store, "pic-\(index).png", "p-\(index)", picture) }
        for record in (try? store.channels()) ?? [] {
            guard let n = topics.firstIndex(of: record.topic) else { continue }
            let edit = ChannelEdit(name: .some("Channel \(n)"), icon: ChannelIcon.symbol(symbols[n % symbols.count]).raw, hue: n % Hue.count, pinned: n < 2)
            try? store.updateChannel(id: record.id, edit)
        }
    }

    /// Pairs the phone with the fake servers and fills the database.
    static func seed(store: InboxStore, settings: inout AppSettings) {
        pair(&settings)

        let origin = "https://ntfy.fake"
        let now = InboxStore.now()
        try? store.setSubscribed(origin: origin, topics: channels.map(\.topic), now: now - 40 * 86400)

        // The mock's "today" items are up to 5 h old. Run just after midnight they would fall on yesterday and split the day
        // sections, so every age under a day shrinks in proportion (nothing changes after noon).
        let sinceMidnight = Int(Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())))
        let squeeze = min(1.0, Double(max(120, sinceMidnight - 60)) / 18_000)
        func event(_ id: String, _ topic: String, _ rawAge: Int, _ title: String, _ body: String, priority: Int = 3, markdown: Bool = false,
                   actions: [NtfyAction] = [], attachment: NtfyAttachment? = nil) -> InboxEvent {
            let age = rawAge < 86_400 ? max(1, Int(Double(rawAge) * squeeze)) : rawAge
            return InboxEvent(
                eventId: id, topic: topic, logicalId: id, time: now - age, title: title, message: body, priority: priority,
                contentType: markdown ? "text/markdown" : nil, actions: actions, attachment: attachment, receivedAt: (now - age) * 1000)
        }
        let view = { (label: String, url: String) in NtfyAction(action: "view", label: label, url: url) }
        let plan = "Reply finished · \(brandName) plan"
        func attachment(_ name: String, _ type: String, _ size: Int, expires: Int = now + 86400) -> NtfyAttachment {
            NtfyAttachment(name: name, type: type, size: size, expires: expires, url: "https://ntfy.fake/file/\(name)")
        }
        let events = [
            event("f-uptime-1", "beastnas-server", 20, "Plex is down", "No answer from plex.nateshome.net for 2 minutes.", priority: 5, markdown: true,
                  actions: [view("Restart Plex", "https://plex.fake/restart"), view("Open status", "https://status.fake")]),
            event("f-nas-1", "beastnas", 12 * 60, "Disk 3 is running hot", "52 °C, above your 50 °C warning level.", priority: 4),
            event("f-media-1", "media", 25 * 60, "The Bear · S04E03 is ready", "", priority: 2),
            event("f-media-2", "media", 30 * 60, "Severance · S03E05 is ready", "Episode 5 finished downloading."),
            event("f-media-3", "media", 35 * 60, "Andor · S02E08 is ready", "Episode 8 finished downloading."),
            event("f-media-4", "media", 40 * 60, "Slow Horses · S05E02 is ready", "Episode 2 finished downloading."),
            event("f-media-5", "media", 45 * 60, "Shōgun · S02E01 is ready", "Episode 1 finished downloading."),
            event("f-media-6", "media", 50 * 60, "The Pitt · S02E04 is ready", "Episode 4 finished downloading."),
            event("f-cody-1", "cody", 62 * 60, plan, ""),
            event("f-cody-2", "cody", 5 * 3600, "Plan draft", "Attached.", attachment: attachment("plan.pdf", "application/pdf", 182_000)),
            event("f-reprise-1", "reprise", 48 * 60, "Elfen Lied S1: 3 to look at", "Season 1 · episode 4 is waiting."),
            event("f-home-1", "home", 5 * 86400, "Someone is at the door", "Front door camera.", attachment: attachment("door.png", "image/png", 40_000)),
            event("f-uptime-0", "beastnas-server", 2 * 3600, "Scrypted is back up", "Down for 3 minutes."),
            event("f-uptime-00", "beastnas-server", 2 * 3600 + 180, "Scrypted is down", "", priority: 5),
            event("f-home-0", "home", 2 * 86400 + 3600, "Furnace filter due in 3 days", "Order a new one."),
            event("f-backups-1", "backups", 3 * 86400 + 3600, "Backup ran: documents", "412 GB in 38 minutes."),
            event("f-backups-2", "backups", 4 * 86400, "Log from last night", "Attached.", attachment: attachment("backup.log", "text/plain", 3_200, expires: now - 3600)),
            event("f-backups-3", "backups", 4 * 86400 + 3600, "Archive of the week", "Attached.", attachment: attachment("week.zip", "application/zip", 880_000_000)),
            event("f-backups-4", "backups", 4 * 86400 + 7200, "Clip from the garage", "Attached.", attachment: attachment("garage.mp4", "video/mp4", 120_000_000)),
            event("f-backups-5", "backups", 4 * 86400 + 10800, "Photo set", "Attached.", attachment: attachment("photos.zip", "application/zip", 12_000_000)),
            event("f-backups-6", "backups", 4 * 86400 + 14400, "Disk image", "Attached.", attachment: attachment("disk.img", "application/octet-stream", 90_000_000)),
        ]
        guard let result = try? store.apply(events, origin: origin, now: now) else { return }
        let ids = Dictionary(uniqueKeysWithValues: result.outcomes.compactMap { out in out.messageId.map { (out.eventId, $0) } })

        for record in (try? store.channels()) ?? [] {
            guard let spec = channels.first(where: { $0.topic == record.topic }) else { continue }
            var edit = ChannelEdit(name: .some(spec.name), icon: ChannelIcon.symbol(spec.icon).raw, hue: spec.hue, pinned: spec.pinned)
            if spec.muted { edit.muteUntil = .some(now + 10 * 365 * 86400) }
            if spec.topic == "beastnas-server" { edit.priorityRules = ChannelAlertRules(threshold: .highAndUrgent).overrides }
            try? store.updateChannel(id: record.id, edit)
        }

        if UserDefaults.standard.bool(forKey: "fakeIncomplete") { try? store.markIncomplete(topics: ["media"], before: now - 3 * 86400) }

        // Read: the mock shows Cody's reply and the older items as read.
        for key in ["f-cody-1", "f-cody-2", "f-media-2", "f-media-3", "f-media-4", "f-media-5", "f-media-6", "f-home-1", "f-uptime-0", "f-uptime-00", "f-home-0", "f-backups-1", "f-backups-2", "f-backups-3", "f-backups-4", "f-backups-5", "f-backups-6"] {
            if let id = ids[key] { try? store.markRead(id: id) }
        }

        // Files: a real PNG and PDF on disk, the rest in the other states.
        place(ids["f-cody-2"], store, "plan.pdf", "f-cody-2", pdf())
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
