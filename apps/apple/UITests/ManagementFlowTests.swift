import XCTest

final class ManagementFlowTests: XCTestCase {
    #if os(macOS)
    @MainActor
    func testManagementRoutesInsideSettingsAndBotEditsSurviveRelaunch() {
        let app = fixtureApp()
        app.launch()
        let mainWindow = app.windows.containing(.any, identifier: "mac-open-settings").firstMatch
        let settings = mainWindow.buttons["mac-open-settings"]
        let sheet = mainWindow.sheets.firstMatch
        activate(settings)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        XCTAssertEqual(app.windows.count, 1)
        activate(sheet.buttons["mac-settings-category-bots"])

        let reader = element("manage-bot-Reader", in: app)
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        XCTAssertTrue(element("mac-settings-category-mailboxes", in: app).exists)
        XCTAssertTrue(element("manage-bot-add", in: app).exists)
        addCapture("BotMails macOS Bots", in: app)
        activate(reader)
        activate(element("manage-bot-edit", in: app))
        let name = app.textFields["bot-edit-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.value as? String, "Reader")
        addCapture("BotMails macOS Edit Bot", in: app)
        activate(name)
        name.typeKey("a", modifierFlags: .command)
        name.typeText("Digest")
        activate(element("bot-edit-save", in: app))
        XCTAssertTrue(element("manage-bot-Digest", in: app).waitForExistence(timeout: 10))

        activate(element("mac-settings-category-mailboxes", in: app))
        activate(element("manage-mailbox-work@botmails.test", in: app))
        XCTAssertTrue(app.staticTexts["Not connected"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Digest"].firstMatch.exists)
        addCapture("BotMails macOS Mailboxes", in: app)

        XCTAssertFalse(sheet.buttons["mac-settings-category-attachments"].exists)
        XCTAssertTrue(sheet.buttons["mac-settings-category-notifications"].exists)
        XCTAssertEqual(app.windows.count, 1)

        app.terminate()
        app.launch()
        activate(settings)
        activate(sheet.buttons["mac-settings-category-bots"])
        XCTAssertTrue(element("manage-bot-Digest", in: app).waitForExistence(timeout: 10))
    }

    @MainActor
    func testMacSettingsIsAttachedToMainWindowAndPersists() {
        let app = fixtureApp()
        app.launch()

        let mainWindow = app.windows.containing(.any, identifier: "mac-open-settings").firstMatch
        let entry = mainWindow.buttons["mac-open-settings"]
        let sheet = mainWindow.sheets.firstMatch
        let general = sheet.buttons["mac-settings-category-general"]
        let notifications = sheet.buttons["mac-settings-category-notifications"]
        let appearance = sheet.descendants(matching: .any).matching(identifier: "settings-appearance").firstMatch
        let unread = sheet.descendants(matching: .any).matching(identifier: "settings-unread-indicators").firstMatch
        let close = sheet.buttons["mac-settings-close"]

        activate(entry)
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        XCTAssertEqual(close.label, "Close")
        XCTAssertTrue(general.exists)
        XCTAssertTrue(notifications.exists)
        XCTAssertTrue(sheet.staticTexts["English"].exists)
        XCTAssertFalse(unread.exists)
        addCapture("BotMails macOS Settings General", in: app, window: mainWindow)

        activate(notifications)
        XCTAssertTrue(unread.waitForExistence(timeout: 10))
        XCTAssertFalse(appearance.exists)
        XCTAssertTrue(sheet.staticTexts["Not enabled"].exists)
        let initialUnreadValue = unread.value.map { String(describing: $0) }
        XCTAssertNotNil(initialUnreadValue)
        addCapture("BotMails macOS Settings Notifications", in: app, window: mainWindow)
        activate(unread)
        let changedUnreadValue = unread.value.map { String(describing: $0) }
        XCTAssertNotNil(changedUnreadValue)
        XCTAssertNotEqual(initialUnreadValue, changedUnreadValue)

        activate(general)
        let dark = sheet.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Dark")).firstMatch
        if dark.exists {
            activate(dark)
        } else {
            activate(appearance)
            activate(app.menuItems["Dark"].firstMatch)
        }
        activate(close)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        XCTAssertTrue(entry.isHittable)

        app.terminate()
        app.launch()
        activate(entry)
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        if dark.exists {
            XCTAssertTrue(dark.isSelected || dark.value.map { String(describing: $0) } == "1")
        } else {
            XCTAssertEqual(appearance.value as? String, "Dark")
        }
        activate(notifications)
        XCTAssertTrue(unread.waitForExistence(timeout: 10))
        XCTAssertEqual(unread.value.map { String(describing: $0) }, changedUnreadValue)
        close.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        XCTAssertTrue(entry.isHittable)
    }
    #else
    @MainActor
    func testManagementDetailsAndLocalPreferencesSurviveRelaunch() {
        let app = fixtureApp()
        app.launch()
        openMore(in: app)

        activate(element("more-bots", in: app))
        let reader = element("manage-bot-Reader", in: app)
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        XCTAssertTrue(element("manage-bot-add", in: app).exists)
        addCapture("BotMails Bots", in: app)
        activate(reader)
        let name = app.textFields["bot-edit-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        XCTAssertEqual(name.value as? String, "Reader")
        XCTAssertTrue(element("bot-edit-mailbox", in: app).exists)
        addCapture("BotMails Edit Bot", in: app)
        activate(name)
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Reader".count) + "Digest")
        activate(element("bot-edit-save", in: app))
        XCTAssertTrue(element("manage-bot-Digest", in: app).waitForExistence(timeout: 10))
        activate(app.buttons["Done"])

        activate(element("more-mailboxes", in: app))
        let work = element("manage-mailbox-work@botmails.test", in: app)
        XCTAssertTrue(work.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Not connected"].firstMatch.exists)
        addCapture("BotMails Mailboxes", in: app)
        activate(work)
        XCTAssertTrue(app.staticTexts["Digest"].waitForExistence(timeout: 10))
        activate(app.buttons["Done"])

        activate(element("more-attachments", in: app))
        XCTAssertTrue(app.staticTexts["Release notes.md"].firstMatch.waitForExistence(timeout: 10))
        activate(app.buttons["Done"])

        activate(element("more-notifications", in: app))
        let unread = element("settings-unread-indicators", in: app)
        XCTAssertTrue(unread.waitForExistence(timeout: 10))
        addCapture("BotMails Notifications", in: app)
        activate(unread)
        activate(app.buttons["Done"])

        activate(element("more-settings", in: app))
        let appearance = element("settings-appearance", in: app)
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["English"].exists)
        XCTAssertTrue(app.staticTexts["Off"].exists)
        addCapture("BotMails Settings", in: app)
        activate(appearance)
        activate(element("settings-appearance-Dark", in: app))
        activate(app.buttons["Done"])

        app.terminate()
        app.launch()
        openMore(in: app)
        XCTAssertTrue(app.staticTexts["Dark"].waitForExistence(timeout: 10))
        activate(element("more-bots", in: app))
        XCTAssertTrue(element("manage-bot-Digest", in: app).waitForExistence(timeout: 10))
        activate(app.buttons["Done"])
        activate(element("more-notifications", in: app))
        XCTAssertTrue(unread.waitForExistence(timeout: 10))
        activate(app.buttons["Done"])
        activate(element("more-settings", in: app))
        XCTAssertTrue(app.staticTexts["Off"].waitForExistence(timeout: 10))
    }

    #endif

    #if os(iOS)
    @MainActor
    private func openMore(in app: XCUIApplication) {
        activate(app.tabBars.buttons["More"])
    }
    #endif

    @MainActor
    private func addCapture(_ name: String, in app: XCUIApplication, window: XCUIElement? = nil) {
        #if os(macOS)
        let target = window ?? app.windows.containing(.any, identifier: "mac-open-settings").firstMatch
        let capture = XCTAttachment(screenshot: target.screenshot())
        #else
        let capture = XCTAttachment(screenshot: app.screenshot())
        #endif
        capture.name = name
        capture.lifetime = .keepAlways
        add(capture)
    }

    @MainActor
    private func fixtureApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BOTMAILS_UI_TEST_PROFILE"] = UUID().uuidString
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func activate(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        guard element.waitForExistence(timeout: 10) else {
            XCTFail("Missing \(element)", file: file, line: line)
            return
        }
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }
}
