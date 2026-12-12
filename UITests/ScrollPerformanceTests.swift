import XCTest

/// How smoothly the two long lists scroll: 500 messages over 24 channels (`-perfFixtures YES`), flung hard up and down while Xcode
/// measures the scroll deceleration and the hitches. The simulator draws at 60 Hz on a CPU, so the numbers only compare one build
/// with the next; the real measure is on the phone (docs/DEVICE-TEST.md, D25). The app's own scroll monitor (Settings > Diagnostics)
/// is on too, and its lines (frame times per gesture) are written next to the screenshots as `scroll-<surface>.txt`.
final class ScrollPerformanceTests: XCTestCase {
    @MainActor
    func testInboxFling() throws { try fling(tab: nil, surface: "Inbox") }

    @MainActor
    func testChannelsFling() throws { try fling(tab: "Channels", surface: "Channels") }

    @MainActor
    private func fling(tab name: String?, surface: String) throws {
        let app = launchApp(fixtures: false, extra: ["-perfFixtures", "YES", "-diag.scroll", "YES"])
        XCTAssertTrue(any(app, "inbox.row").waitForExistence(timeout: 60), "The inbox did not show the 500 fixture messages")
        if let name { tab(app, name) }
        Thread.sleep(forTimeInterval: 2)

        let options = XCTMeasureOptions()
        options.iterationCount = 6
        measure(
            metrics: [XCTOSSignpostMetric.scrollDecelerationMetric, XCTHitchMetric(application: app), XCTClockMetric()],
            options: options
        ) {
            app.swipeUp(velocity: .fast)
            app.swipeUp(velocity: .fast)
            app.swipeUp(velocity: .fast)
            app.swipeDown(velocity: .fast)
            app.swipeDown(velocity: .fast)
            app.swipeDown(velocity: .fast)
        }

        // What the app's own monitor saw.
        tab(app, "Settings")
        if tap(any(app, "settings.diagnostics"), "the diagnostics page") {
            let lines = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' fps ' OR label CONTAINS 'p95'")).allElementsBoundByIndex.map(\.label)
            XCTAssertFalse(lines.isEmpty, "The scroll monitor recorded nothing")
            let text = lines.joined(separator: "\n")
            print("scroll monitor, \(surface):\n\(text)")
            if let directory = ProcessInfo.processInfo.environment["SCREENS_DIR"] {
                try? text.write(toFile: "\(directory)/scroll-\(surface).txt", atomically: true, encoding: .utf8)
            }
        }
    }
}
