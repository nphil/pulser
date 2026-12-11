import XCTest

/// First run against the fake ntfy server and relay (`App/Testing/FakeServer.swift`): form, pairing, list, a test message.
final class FirstRunTests: XCTestCase {
    @MainActor
    func testFirstRunToListToSendTest() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fakeServer", "YES"]
        app.launch()

        let ntfyURL = app.textFields["setup.ntfy.url"]
        XCTAssertTrue(ntfyURL.waitForExistence(timeout: 30), "The first-run form did not appear")
        snap("01-first-run-empty")

        fill(ntfyURL, "https://ntfy.fake")
        fill(app.secureTextFields["setup.ntfy.token"], "tk_fake")
        fill(app.textFields["setup.relay.url"], "https://relay.fake")
        fill(app.textFields["setup.relay.code"], "ABCD-EFGH")
        fill(app.textFields["setup.topics"], "media backup")
        snap("02-first-run-filled")

        let connect = app.buttons["setup.connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        connect.tap()

        let empty = app.descendants(matching: .any)["inbox.empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 20), "The inbox did not appear after pairing")
        snap("03-list-empty")

        // "Send a test" lives in Settings > Delivery.
        app.tabBars.buttons["Settings"].tap()
        let delivery = app.descendants(matching: .any)["settings.delivery"]
        XCTAssertTrue(delivery.waitForExistence(timeout: 10))
        delivery.tap()
        let sendTest = app.buttons["inbox.sendTest"]
        XCTAssertTrue(sendTest.waitForExistence(timeout: 10), "Delivery has no Send a test button")
        sendTest.tap()
        XCTAssertEqual(app.staticTexts["inbox.testNote"].waitForExistence(timeout: 20) ? app.staticTexts["inbox.testNote"].label : "", "It arrived.")
        app.tabBars.buttons["Inbox"].tap()
        let row = app.descendants(matching: .any).matching(identifier: "inbox.row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "The test message did not arrive in the list")
        XCTAssertTrue(row.label.contains("Test from the app"), "Unexpected row: \(row.label)")
        XCTAssertFalse(app.descendants(matching: .any)["inbox.empty"].exists)
        snap("04-list-with-test-message")
    }

    /// The keychain refuses every write: setup must say so and stay open, not claim success.
    @MainActor
    func testKeychainFailureKeepsSetupOpen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fakeServer", "YES", "-failKeychain", "YES"]
        app.launch()
        let ntfyURL = app.textFields["setup.ntfy.url"]
        XCTAssertTrue(ntfyURL.waitForExistence(timeout: 30))
        fill(ntfyURL, "https://ntfy.fake")
        fill(app.textFields["setup.relay.url"], "https://relay.fake")
        fill(app.textFields["setup.relay.code"], "ABCD-EFGH")
        app.buttons["setup.connect"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["setup.error"].waitForExistence(timeout: 15), "No keychain error was shown")
        XCTAssertTrue(app.buttons["setup.connect"].exists, "Setup closed although nothing could be saved")
        XCTAssertFalse(app.buttons["inbox.sendTest"].exists)
        snap("05-keychain-failure")
    }

    @MainActor
    private func fill(_ field: XCUIElement, _ text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 10), "No field for \(text)")
        field.tap()
        field.typeText(text)
    }
}
