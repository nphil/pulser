import XCTest

/// Every main screen in the two default themes at the default text size. The shots are the `screens` artifact of CI.
final class ScreenshotTests: XCTestCase {
    @MainActor
    func testDark() {
        let app = launchApp(mode: "dark")
        tour(app, "rose-pine-default")
    }

    @MainActor
    func testLight() {
        let app = launchApp(mode: "light")
        tour(app, "rose-pine-dawn-default")
    }

    /// Offline, error, loading and permission-denied states (PLAN 6.3).
    @MainActor
    func testStates() {
        var app = launchApp(extra: ["-fakeOffline", "YES"])
        if any(app, "inbox.row").waitForExistence(timeout: 40) { snap("state-offline") }
        app.terminate()

        app = launchApp(extra: ["-fakeStoreProblem", "YES"])
        if any(app, "inbox.row").waitForExistence(timeout: 40) { snap("state-error") }
        app.terminate()

        app = launchApp(extra: ["-fakeLoading", "YES"])
        if any(app, "state.loading").waitForExistence(timeout: 40) { snap("state-loading") }
        app.terminate()

        app = launchApp(extra: ["-fakeIncomplete", "YES"])
        if any(app, "inbox.row").waitForExistence(timeout: 40) {
            tab(app, "Channels")
            tap(labelled(app, "Media"), "the Media channel")
            if any(app, "channel.incomplete").waitForExistence(timeout: 10) { snap("state-history-incomplete") }
        }
        app.terminate()

        app = launchApp(extra: ["-fakePermissionDenied", "YES"])
        if any(app, "inbox.row").waitForExistence(timeout: 40) {
            tab(app, "Settings")
            tap(any(app, "settings.notifications"), "Notifications")
            if any(app, "state.permission").waitForExistence(timeout: 10) { snap("state-permission-denied") }
        }
    }

    /// Message sheets of a PDF and an image (thumbnail), and each state of a file.
    @MainActor
    func testFiles() {
        let app = launchApp()
        guard any(app, "inbox.row").waitForExistence(timeout: 40) else { return XCTFail("No inbox") }
        snap("files-01-inbox-thumbnails")
        reveal(app, labelled(app, "Plan draft"))
        tap(labelled(app, "Plan draft"), "the Cody message")
        if any(app, "message.file").waitForExistence(timeout: 10) { snap("files-02-pdf") }
        XCTAssertTrue(app.buttons["file.open"].exists, "The PDF has no Open button")
        tap(app.buttons["message.done"], "Done")
        reveal(app, labelled(app, "Someone is at the door"))
        tap(labelled(app, "Someone is at the door"), "the door message")
        if any(app, "message.file").waitForExistence(timeout: 10) { snap("files-03-image") }
        tap(app.buttons["message.done"], "Done")

        tab(app, "Channels")
        tap(labelled(app, "Backups"), "the Backups channel")
        for (title, name, button) in [
            ("Log from last night", "expired", nil), ("Archive of the week", "waiting", nil),
            ("Clip from the garage", "downloading", nil), ("Photo set", "failed", "file.retry"),
        ] as [(String, String, String?)] {
            reveal(app, labelled(app, title))
            guard tap(labelled(app, title), title) else { continue }
            if any(app, "message.file").waitForExistence(timeout: 10) { snap("files-04-\(name)") }
            if let button { XCTAssertTrue(any(app, button).exists, "\(name) shows no \(button)") }
            tap(app.buttons["message.done"], "Done")
        }
    }
}

/// The same tour with large text and Increase Contrast. CI switches Increase Contrast on in the simulator first.
final class AccessibilityScreenshotTests: XCTestCase {
    @MainActor
    func testDark() {
        tour(launchApp(mode: "dark", large: true), "rose-pine-access")
    }

    @MainActor
    func testLight() {
        tour(launchApp(mode: "light", large: true), "rose-pine-dawn-access")
    }
}

/// The inbox in every bundled theme: one launch per theme.
final class ThemeGalleryTests: XCTestCase {
    @MainActor
    func testGallery() throws {
        let path = ProcessInfo.processInfo.environment["THEMES_FILE"]
        let ids: [(String, String)] = try themeIds(path)
        for (id, mode) in ids {
            let app = launchApp(dark: mode == "dark" ? id : "rose-pine", light: mode == "light" ? id : "rose-pine-dawn", mode: mode)
            if any(app, "inbox.row").waitForExistence(timeout: 40) { snap("gallery-\(id)") } else { XCTFail("No inbox in \(id)") }
            app.terminate()
        }
    }

    private func themeIds(_ path: String?) throws -> [(String, String)] {
        guard let path else { return Self.fallback }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let object = try JSONSerialization.jsonObject(with: data)
        let list = (object as? [String: Any])?["themes"] as? [[String: Any]] ?? object as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let id = entry["id"] as? String, let mode = entry["mode"] as? String else { return nil }
            return (id, mode)
        }
    }

    private static let fallback = [("rose-pine", "dark"), ("rose-pine-dawn", "light")]
}
