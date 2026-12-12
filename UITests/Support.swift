import UIKit
import XCTest

/// Helpers shared by the screenshot tests. The app is launched against the fake servers with the fixture messages of the
/// design mocks (`App/Testing/Fixtures.swift`) and one theme per slot.
extension XCTestCase {
    @MainActor
    func launchApp(
        dark: String = "rose-pine", light: String = "rose-pine-dawn", mode: String = "dark", large: Bool = false,
        fixtures: Bool = true, extra: [String] = []
    ) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        var arguments = [
            "-fakeServer", "YES",
            "-theme.matchSystem", "NO", "-theme.fixedMode", mode, "-theme.dark", dark, "-theme.light", light,
        ]
        if fixtures { arguments += ["-fixtures", "YES"] }
        if large { arguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        app.launchArguments = arguments + extra
        app.launch()
        return app
    }

    @MainActor
    func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The first element whose label contains `text`.
    @MainActor
    func labelled(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Taps `element` when it shows up; says so in the results when it does not, and goes on.
    @MainActor
    @discardableResult
    func tap(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 10) -> Bool {
        guard element.waitForExistence(timeout: timeout) else {
            XCTFail("\(what) did not appear")
            return false
        }
        element.tap()
        return true
    }

    @MainActor
    func tab(_ app: XCUIApplication, _ name: String) {
        tap(app.tabBars.buttons[name], "the \(name) tab")
    }

    /// Swipes up until `element` is on screen (a lazy list only builds what it shows).
    @MainActor
    func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        var tries = 0
        while !(element.exists && element.isHittable), tries < 8 {
            app.swipeUp()
            tries += 1
        }
    }

    /// An assertion that says whether it held, so a screen's remaining steps can depend on it.
    @discardableResult
    func XCTAssertTrueReturning(_ condition: Bool, _ message: String) -> Bool {
        XCTAssertTrue(condition, message)
        return condition
    }

    @MainActor
    func back(_ app: XCUIApplication) {
        let bar = app.navigationBars.firstMatch
        if bar.buttons.firstMatch.exists { bar.buttons.firstMatch.tap() }
    }

    /// Lets the screen settle, then attaches the shot to the results and, when the runner has SCREENS_DIR set
    /// (CI passes TEST_RUNNER_SCREENS_DIR), writes it there.
    @MainActor
    func snap(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SCREENS_DIR"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
    }

    /// Every main screen once: the tour the screenshot tests run per theme and text size.
    @MainActor
    func tour(_ app: XCUIApplication, _ prefix: String) {
        func shot(_ name: String) { snap("\(prefix)-\(name)") }
        guard any(app, "inbox.row").waitForExistence(timeout: 40) else {
            XCTFail("The inbox did not show messages")
            return
        }
        shot("01-inbox")

        // The message sheet and its file.
        reveal(app, labelled(app, "Reply finished"))
        tap(labelled(app, "Reply finished"), "the Cody message")
        if any(app, "message.sheet").waitForExistence(timeout: 10) { shot("02-message") }
        tap(app.buttons["message.done"], "Done")

        // A message with a picture, and the picture full screen.
        let door = labelled(app, "Someone is at the door")
        reveal(app, door)
        if tap(door, "the door-camera message") {
            if any(app, "file.picture").waitForExistence(timeout: 10) {
                shot("02b-message-picture")
                any(app, "file.picture").tap()
                if any(app, "image.viewer").waitForExistence(timeout: 10) { shot("02c-viewer") }
                tap(any(app, "viewer.close"), "the viewer's close button")
            }
            tap(app.buttons["message.done"], "Done")
        }
        for _ in 0..<8 where !any(app, "inbox.filter.important").isHittable { app.swipeDown() }

        tap(any(app, "inbox.filter.important"), "the Important filter")
        shot("03-inbox-important")
        tap(any(app, "inbox.filter.all"), "the All filter")

        // Channels, one channel, its menus and sheets.
        tab(app, "Channels")
        if any(app, "channels.tile").waitForExistence(timeout: 10) { shot("04-channels") }
        tap(labelled(app, "Uptime"), "the Uptime channel")
        if any(app, "channel.hero").waitForExistence(timeout: 10) { shot("05-channel") }
        tap(any(app, "channel.bell"), "the bell")
        shot("06-channel-bell-menu")
        tap(app.buttons["Mute for 1 hour"], "Mute for 1 hour")
        tap(any(app, "channel.menu"), "the more menu")
        shot("07-channel-menu")
        tap(app.buttons["Customise"], "Customise")
        if any(app, "customise.preview").waitForExistence(timeout: 10) { shot("08-customise") }
        tap(app.buttons["Cancel"], "Cancel")
        tap(any(app, "channel.menu"), "the more menu")
        tap(app.buttons["Alert rules"], "Alert rules")
        if any(app, "rules.done").waitForExistence(timeout: 10) { shot("09-alert-rules") }
        tap(app.buttons["Cancel"], "Cancel")
        back(app)

        // Search.
        tab(app, "Search")
        shot("10-search-empty")
        let field = app.searchFields.firstMatch
        if XCTAssertTrueReturning(field.waitForExistence(timeout: 10), "The search field did not appear on the Search tab") {
            field.tap()
            field.typeText("Plex")
            shot("10-search")
            // The keyboard hides the tab bar; put it away and leave the search before the next tab.
            if app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
            let close = app.buttons["Close"]
            if !app.tabBars.buttons["Settings"].isHittable, close.exists { close.tap() }
        }

        // Settings and its pages.
        tab(app, "Settings")
        shot("11-settings")
        for (id, name) in [
            ("settings.servers", "servers"), ("settings.delivery", "delivery"), ("settings.notifications", "notifications"),
            ("settings.appearance", "appearance"), ("settings.data", "data"), ("settings.diagnostics", "diagnostics"),
            ("settings.about", "about"),
        ] {
            guard tap(any(app, id), "the \(name) page") else { continue }
            shot("12-\(name)")
            if name == "appearance" {
                app.swipeUp()
                shot("12-appearance-light-themes")
            }
            back(app)
        }
    }
}
