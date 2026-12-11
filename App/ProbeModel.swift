import Observation
import UIKit
import UserNotifications

/// WP0.3 probe state: permission, Apple token, challenge written for the extension, last extension result.
@MainActor @Observable
final class ProbeModel {
    static let shared = ProbeModel()

    var permission = "not asked"
    var token = ""
    var registrationError = ""
    var apsEnvironment = "unknown"
    var challengeStatus = ""
    var avatarStatus = ""
    var lastResult: ProbeFinding?

    func start() async {
        apsEnvironment = Self.embeddedApsEnvironment() ?? "none (no embedded profile)"
        writeChallenge()
        writeAvatar()
        let granted = (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        permission = granted ? "granted" : "denied"
        UIApplication.shared.registerForRemoteNotifications()
        refresh()
    }

    func copyToken() { UIPasteboard.general.string = token }

    func refresh() {
        guard let dir = ProbeStore.directory("Events"),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path)
        else { return }
        let newest = names.filter { $0.hasPrefix("probe-") }.sorted().last
        guard let newest, let data = ProbeStore.read(newest, in: "Events") else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        lastResult = try? decoder.decode(ProbeFinding.self, from: data)
    }

    private func writeChallenge() {
        let challenge = UUID().uuidString
        let status = ProbeStore.writeChallenge(challenge)
        do {
            try ProbeStore.write(JSONSerialization.data(withJSONObject: ["challenge": challenge]),
                                 to: "probe.json", in: "Snapshot")
            challengeStatus = "keychain \(status == errSecSuccess ? "ok" : "error \(status)"), file ok"
        } catch {
            challengeStatus = "keychain \(status == errSecSuccess ? "ok" : "error \(status)"), file failed: \(error.localizedDescription)"
        }
    }

    /// A 256 px opaque tile with a white symbol (PLAN 5.7 avatar shape).
    private func writeAvatar() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 256, height: 256)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let config = UIImage.SymbolConfiguration(pointSize: 112, weight: .semibold)
            if let symbol = UIImage(systemName: "bell.badge.fill", withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                let origin = CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2)
                symbol.draw(at: origin)
            }
        }
        do {
            guard let png = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
            try ProbeStore.write(png, to: "probe.png", in: "Avatars")
            avatarStatus = "written (\(png.count) bytes)"
        } catch {
            avatarStatus = "failed: \(error.localizedDescription)"
        }
    }

    /// `aps-environment` from the profile embedded in the build (present in TestFlight and ad hoc builds).
    private static func embeddedApsEnvironment() -> String? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return nil }
        return entitlements["aps-environment"] as? String
    }
}
