import XCTest
#if os(iOS)
import UIKit
#endif

final class ManagementFlowTests: XCTestCase {
    #if os(macOS)
    @MainActor
    func testGoogleMailboxInBothBotEditorsAndAfterRelaunch() {
        let app = fixtureApp()
        let address = "linked@example.test"
        app.launchEnvironment["BOTMAILS_UI_TEST_LINKED_GOOGLE"] = "1"
        app.launch()
        let picker = app.popUpButtons["bot-edit-mailbox"]
        let settings = app.buttons["mac-open-settings"]
        let bots = app.buttons["mac-settings-category-bots"]
        let reader = element("manage-bot-Reader", in: app)
        let edit = app.buttons["manage-bot-edit"]

        activate(element("mac-create-menu", in: app))
        activate(app.menuItems["Add Bot"])
        activate(picker)
        XCTAssertTrue(app.menuItems["work@botmails.test"].exists)
        activate(app.menuItems[address])
        XCTAssertEqual(picker.value as? String, address)
        activate(app.buttons["bot-edit-cancel"])

        activate(settings)
        activate(app.buttons["mac-settings-category-mailboxes"])
        activate(element("manage-mailbox-\(address)", in: app))
        activate(bots)
        activate(reader)
        activate(edit)
        activate(picker)
        activate(app.menuItems[address])
        activate(app.buttons["bot-edit-save"])
        XCTAssertTrue(picker.waitForNonExistence(timeout: 10))
        activate(app.buttons["mac-settings-category-mailboxes"])
        XCTAssertTrue(element("mailbox-bot-Reader", in: app).waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        activate(settings)
        activate(bots)
        activate(reader)
        activate(edit)
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertEqual(picker.value as? String, address)
    }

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
        XCTAssertTrue(element("mailbox-bot-Digest", in: app).exists)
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
        for option in ["Dark", "System", "Light", "System", "Dark"] {
            let segment = sheet.descendants(matching: .any).matching(NSPredicate(format: "label == %@", option)).firstMatch
            if segment.exists {
                activate(segment)
                XCTAssertTrue(segment.isSelected || segment.value.map { String(describing: $0) } == "1")
            } else {
                activate(appearance)
                activate(app.menuItems[option].firstMatch)
            }
            XCTAssertTrue(general.exists && sheet.staticTexts["English"].exists)
            addCapture("BotMails macOS Settings \(option)", in: app, window: mainWindow)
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
    func testGoogleBindingAndIsolatedSignIn() {
        let app = fixtureApp()
        app.launchEnvironment["BOTMAILS_UI_TEST_LINKED_GOOGLE"] = "1"
        app.launch()
        openMore(in: app)
        activate(element("more-bots", in: app))
        activate(element("manage-bot-Reader", in: app))
        activate(element("bot-edit-mailbox", in: app))
        activate(app.buttons["linked@example.test"].firstMatch)
        activate(app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                                  "bot-edit-save", "Save")).firstMatch)
        XCTAssertTrue(element("manage-bot-Reader", in: app).waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        openMore(in: app)
        activate(element("more-mailboxes", in: app))
        let account = element("manage-mailbox-linked@example.test", in: app)
        XCTAssertTrue(account.waitForExistence(timeout: 5))
        XCTAssertTrue(account.label.contains("Reader"))
        activate(element("manage-mailbox-add", in: app))
        let login = app.buttons["ios-google-sign-in"]
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        XCTAssertFalse(login.isEnabled)
    }

    @MainActor
    func testNewBotAndMailboxReassignmentSurviveRelaunch() {
        let app = fixtureApp()
        let personal = "personal@botmails.test"
        let work = "work@botmails.test"
        let editMailbox = element("bot-edit-mailbox", in: app)
        // The toolbar also exposes a container with this identifier. Only the
        // actual button reports whether choosing a sender enabled Save.
        let save = app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "bot-edit-save", "Save")
        ).firstMatch
        let bot = element("manage-bot-Scout", in: app)
        app.launch()
        openMore(in: app)
        activate(element("more-bots", in: app))
        activate(element("manage-bot-add", in: app))
        let name = app.textFields["bot-edit-name"]
        let address = app.textFields["bot-edit-address"]
        activate(name)
        name.typeText("Scout")
        activate(address)
        address.typeText("scout@example.test")
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        XCTAssertGreaterThanOrEqual(editMailbox.frame.height, 44)
        XCTAssertGreaterThan(editMailbox.frame.width, app.frame.width * 0.7)
        editMailbox.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        activate(app.buttons[personal].firstMatch)
        XCTAssertTrue(save.isEnabled)
        addCapture("BotMails Add Bot", in: app)
        activate(save)
        activate(bot)
        XCTAssertTrue(app.staticTexts["Bot email"].waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(editMailbox.frame.height, 44)
        editMailbox.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5)).tap()
        activate(app.buttons[work].firstMatch)
        activate(save)
        XCTAssertTrue(bot.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        openMore(in: app)
        activate(element("more-mailboxes", in: app))
        let newMailbox = element("manage-mailbox-\(work)", in: app)
        XCTAssertTrue(newMailbox.waitForExistence(timeout: 5))
        XCTAssertTrue(newMailbox.label.contains("Scout"))
        XCTAssertFalse(element("manage-mailbox-\(personal)", in: app).label.contains("Scout"))
        addCapture("BotMails Reassigned Mailbox", in: app)
        activate(newMailbox)
        XCTAssertTrue(app.staticTexts["Scout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Reader"].exists)
    }

    @MainActor
    func testAppearanceChangesWithoutReopeningSettings() throws {
        let app = fixtureApp()
        app.launch()
        openMore(in: app)
        activate(element("more-settings", in: app))
        activate(element("settings-appearance", in: app))
        let system = element("settings-appearance-System", in: app)
        XCTAssertTrue(system.waitForExistence(timeout: 5))
        let initiallyDark = try isDarkRow(system)
        let opposite = initiallyDark ? "Light" : "Dark"
        for option in [opposite, initiallyDark ? "Dark" : "Light", opposite, "System"] {
            let item = element("settings-appearance-\(option)", in: app)
            activate(item)
            XCTAssertTrue(item.isSelected)
            addCapture("BotMails iPhone Appearance \(option)", in: app)
            let expectedDark = option == "System" ? initiallyDark : option == "Dark"
            XCTAssertEqual(try isDarkRow(system), expectedDark, "\(option) must update the open sheet")
        }
        activate(app.buttons["Done"])
        XCTAssertTrue(app.staticTexts["System"].waitForExistence(timeout: 5))
    }

    /// The checkmark can change even if the sheet retains its previous colors.
    @MainActor
    private func isDarkRow(_ row: XCUIElement) throws -> Bool {
        let image = try XCTUnwrap(row.screenshot().image.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                              bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return try withExtendedLifetime(context) {
            let pixel = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            return Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]) < 3 * 128
        }
    }

    @MainActor
    func testAttachmentLibrarySearchByConversation() {
        let app = fixtureApp()
        app.launch()
        openMore(in: app)
        activate(element("more-attachments", in: app))
        let release = element("library-file-release-notes", in: app)
        let checklist = element("library-file-research-checklist", in: app)
        XCTAssertTrue(release.waitForExistence(timeout: 5))
        XCTAssertTrue(checklist.exists)
        addCapture("BotMails attachment sources", in: app)
        let field = app.searchFields.firstMatch
        activate(field)
        field.typeText("Research")
        XCTAssertTrue(release.waitForNonExistence(timeout: 5))
        activate(checklist)
        XCTAssertTrue(app.buttons["attachment-save"].waitForExistence(timeout: 5))
    }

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
        XCTAssertTrue(work.label.contains("Digest"))
        addCapture("BotMails Mailboxes", in: app)
        activate(work)
        XCTAssertTrue(app.staticTexts["Digest"].waitForExistence(timeout: 10))
        let provider = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value == %@", "Not connected", "Not connected")
        )
        XCTAssertTrue(provider.firstMatch.waitForExistence(timeout: 5))
        addCapture("BotMails Mailbox Detail", in: app)
        activate(app.buttons["Done"])

        activate(element("more-attachments", in: app))
        XCTAssertTrue(app.staticTexts["Release notes.md"].firstMatch.waitForExistence(timeout: 10))
        activate(app.buttons["Done"])

        activate(element("more-notifications", in: app))
        let unread = element("settings-unread-indicators", in: app)
        XCTAssertTrue(unread.waitForExistence(timeout: 10))
        addCapture("BotMails Notifications", in: app)
        activate(unread)
        XCTAssertEqual(unread.value as? String, "0")
        activate(app.buttons["Done"])

        activate(element("more-settings", in: app))
        let appearance = element("settings-appearance", in: app)
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["English"].exists)
        let notifications = app.buttons["settings-notifications"]
        XCTAssertEqual(notifications.value as? String, "Off")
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
        XCTAssertEqual(unread.value as? String, "0")
        activate(app.buttons["Done"])
        activate(element("more-settings", in: app))
        XCTAssertTrue(notifications.waitForExistence(timeout: 10))
        XCTAssertEqual(notifications.value as? String, "Off")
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
