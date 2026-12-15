import Foundation
import XCTest

final class ConversationFlowTests: XCTestCase {
    #if os(iOS)
    @MainActor
    func testEmailConfirmationRefreshAndDownload() {
        let app = fixtureApp()
        app.launchEnvironment["BOTMAILS_UI_TEST_SIMULATE_MAIL"] = "1"
        app.launch()
        openChats(in: app)
        activate(element("conversation-Test inbox", in: app))
        let composer = element("message-composer", in: app)
        activate(composer)
        composer.typeText("Send a report")
        activate(app.buttons["send-message"])
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.staticTexts["linked@example.test → bot@example.test"].waitForExistence(timeout: 5))
        activate(alert.buttons["Cancel"])
        XCTAssertTrue(app.buttons["send-message"].isEnabled)
        activate(app.buttons["send-message"])
        activate(alert.buttons["Send"])
        XCTAssertTrue(app.staticTexts["Send a report"].waitForExistence(timeout: 10))
        activate(app.buttons["refresh-gmail"].firstMatch)
        XCTAssertTrue(app.staticTexts["Report ready"].waitForExistence(timeout: 10))
        activate(app.buttons["report.txt"].firstMatch)
        XCTAssertTrue(app.buttons["attachment-save"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Sample content"].firstMatch.waitForExistence(timeout: 10))
        activate(app.buttons["attachment-back"])
        activate(element("conversation-actions", in: app))
        activate(element("chat-details", in: app))
        let details = element("close-chat-details", in: app)
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        activate(app.buttons["report.txt"].firstMatch)
        XCTAssertTrue(app.buttons["attachment-save"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Sample content"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testComposerSendUsesFullNativeTapTarget() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Release review", in: app))

        let composer = element("message-composer", in: app)
        let attach = app.buttons["composer-attach"]
        let send = app.buttons["send-message"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertTrue(attach.exists)
        XCTAssertFalse(send.isEnabled)
        for button in [attach, send] {
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        }
        addCapture("BotMails iPhone composer empty", in: app)

        activate(composer)
        let message = "Composer edge tap"
        composer.typeText(message)
        XCTAssertTrue(send.isEnabled)
        XCTAssertTrue(send.isHittable)
        XCTAssertGreaterThanOrEqual(send.frame.width, 44)
        XCTAssertGreaterThanOrEqual(send.frame.height, 44)
        addCapture("BotMails iPhone composer ready to send", in: app)

        send.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.50)).tap()
        XCTAssertTrue(app.staticTexts[message].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(identifier: message).count, 1)
        XCTAssertFalse(send.isEnabled)
    }
    #endif

    @MainActor
    func testGroupSendRetryAndDraftIsolation() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)

        activate(element("conversation-Release review", in: app))

        #if os(macOS)
        if #available(macOS 15.0, *) {
            XCTAssertTrue(element("mac-conversation-header", in: app).waitForExistence(timeout: 10))
        }
        #endif
        let initialRetry = element("retry-Writer", in: app)
        XCTAssertTrue(initialRetry.waitForExistence(timeout: 10))
        assertActionSize(initialRetry)
        XCTAssertTrue(element("conversation-participants", in: app).exists)
        #if os(macOS)
        let window = app.windows.firstMatch.frame
        let heading = element("mac-conversation-header", in: app).frame
        let composerFrame = element("message-composer", in: app).frame
        XCTAssertGreaterThan(window.width, 0)
        XCTAssertEqual((heading.minX - window.minX) / window.width, 420.0 / 1236.0, accuracy: 0.035)
        XCTAssertLessThan((heading.minY - window.minY) / window.height, 0.085)
        XCTAssertEqual((window.maxY - composerFrame.midY) / window.width, 61.0 / 1236.0, accuracy: 0.02)
        #endif
        let attachment = element("release-attachment", in: app)
        XCTAssertTrue(attachment.waitForExistence(timeout: 10))
        #if os(macOS)
        XCTAssertLessThanOrEqual(attachment.frame.height, 40)
        #else
        XCTAssertGreaterThanOrEqual(attachment.frame.height, 44)
        XCTAssertLessThanOrEqual(attachment.frame.height, 46)
        #endif
        addCapture("BotMails Figma conversation state", in: app)
        activate(attachment)
        let save = app.buttons["attachment-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        assertActionSize(save)
        #if os(macOS)
        XCTAssertTrue(element("message-composer", in: app).exists)
        activate(app.buttons["attachment-close"])
        #else
        activate(app.buttons["attachment-back"])
        #endif
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        activate(initialRetry)
        let localDemo = element("chat-local-demo", in: app)
        XCTAssertTrue(localDemo.waitForExistence(timeout: 10))
        XCTAssertEqual(localDemo.label.isEmpty ? localDemo.value as? String : localDemo.label, "Local demo")
        XCTAssertTrue(app.staticTexts["Demo reply: the draft is ready for review."].waitForExistence(timeout: 10))
        XCTAssertTrue(initialRetry.waitForNonExistence(timeout: 10))

        let composer = element("message-composer", in: app)
        let send = element("send-message", in: app)
        XCTAssertFalse(send.isEnabled)
        assertActionSize(send)
        assertActionSize(element("composer-attach", in: app))
        assertActionSize(element("conversation-search", in: app))
        assertActionSize(element("conversation-actions", in: app))
        activate(composer)
        composer.typeText("Group review check")
        activate(send)
        XCTAssertTrue(app.staticTexts["Group review check"].waitForExistence(timeout: 10))
        XCTAssertTrue(element("retry-Writer", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(send.isEnabled)

        activate(composer)
        composer.typeText("Unsent group draft")
        try openReader(in: app)
        let directComposer = element("message-composer", in: app)
        XCTAssertTrue(directComposer.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Group review check"].exists)
        XCTAssertFalse(send.isEnabled)
        activate(directComposer)
        directComposer.typeText("Direct review check")
        activate(send)
        XCTAssertTrue(app.staticTexts["Direct review check"].waitForExistence(timeout: 10))
        XCTAssertFalse(element("retry-Writer", in: app).exists)

        try backToList(in: app, detail: "Research")
        activate(element("conversation-Release review", in: app))
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        XCTAssertEqual(composer.value as? String, "Unsent group draft")
        XCTAssertFalse(app.staticTexts["Direct review check"].exists)

        addCapture("BotMails native group conversation", in: app)
    }


    @MainActor
    func testMultipleAttachmentsNavigateAndPreserveConversation() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Research", in: app))

        let bundle = element("attachment-bundle", in: app)
        XCTAssertTrue(bundle.waitForExistence(timeout: 10))
        activate(bundle)
        let summary = app.buttons["attachment-item-research-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["attachment-item-research-checklist"].exists)
        addCapture("BotMails attachment list", in: app)
        activate(summary)
        let save = app.buttons["attachment-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        #if os(macOS)
        XCTAssertTrue(element("message-composer", in: app).exists)
        let otherTab = app.buttons["attachment-tab-research-checklist"]
        XCTAssertTrue(otherTab.exists)
        activate(otherTab)
        XCTAssertTrue(app.staticTexts["Check the upgrade path.\nVerify the installation guide.\n"].waitForExistence(timeout: 10))
        #endif
        addCapture("BotMails attachment preview", in: app)
        activate(app.buttons["attachment-back"])
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        #if os(macOS)
        activate(app.buttons["attachment-close"])
        #else
        let sources = app.buttons["attachment-item-research-sources"]
        XCTAssertTrue(sources.waitForExistence(timeout: 10))
        activate(sources)
        let picker = element("table-record", in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(picker.frame.height, 44)
        XCTAssertGreaterThanOrEqual(picker.frame.width, 44)
        let status = app.staticTexts["table-value-1"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "ready")
        activate(picker)
        let second = app.buttons["2. Upgrade notes"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        activate(second)
        XCTAssertTrue(status.wait(for: \.label, toEqual: "draft", timeout: 5))
        XCTAssertEqual(app.staticTexts["table-value-0"].label, "Upgrade notes")
        XCTAssertTrue(save.isEnabled)
        addCapture("BotMails CSV record", in: app)
        activate(app.buttons["attachment-back"])
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        activate(app.buttons["attachment-back"])
        #endif
        XCTAssertTrue(bundle.waitForExistence(timeout: 10))
        XCTAssertTrue(summary.waitForNonExistence(timeout: 10))
    }

    #if os(macOS)
    @MainActor
    func testChatDetailsOnlyShowsAttachmentsForTheCurrentChat() {
        let app = fixtureApp()
        app.launch()
        let research = element("conversation-Research", in: app)
        let release = element("conversation-Release review", in: app)
        let details = app.buttons["mac-chat-details"]
        let checklist = app.buttons["mac-chat-file-research-checklist"]
        let releaseNotes = app.buttons["mac-chat-file-release-notes"]
        let preview = element("attachment-preview", in: app)
        let composer = element("message-composer", in: app)

        activate(research)
        activate(composer)
        composer.typeText("Keep the Research draft")
        activate(details)
        XCTAssertTrue(checklist.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["mac-chat-file-research-summary"].exists)
        XCTAssertFalse(releaseNotes.exists)
        XCTAssertEqual(checklist.label, "Checklist.txt")
        XCTAssertLessThanOrEqual(checklist.frame.height, 32, "Detail list rows stay compact")
        XCTAssertLessThanOrEqual(checklist.frame.width, 240)
        addCapture("BotMails macOS Chat Details", in: app)
        activate(checklist)
        XCTAssertTrue(app.buttons["attachment-save"].waitForExistence(timeout: 10))
        addCapture("BotMails macOS Chat Details Preview", in: app)
        activate(app.buttons["mac-chat-details-back"])
        XCTAssertTrue(checklist.waitForExistence(timeout: 10))
        activate(checklist)
        XCTAssertTrue(preview.waitForExistence(timeout: 10))

        activate(release)
        XCTAssertTrue(preview.waitForNonExistence(timeout: 10))
        activate(details)
        XCTAssertTrue(releaseNotes.waitForExistence(timeout: 10))
        XCTAssertFalse(checklist.exists)
        activate(research)
        XCTAssertEqual(composer.value as? String, "Keep the Research draft")
    }
    #endif

    @MainActor
    func testReopenRetainsSentTaskAndOneReply() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Research", in: app))
        let composer = element("message-composer", in: app)
        activate(composer)
        composer.typeText("Persisted direct task")
        activate(element("send-message", in: app))
        let task = app.staticTexts["Persisted direct task"]
        let reply = app.staticTexts["Demo reply: add a short upgrade note before publishing."]
        XCTAssertTrue(task.waitForExistence(timeout: 10))
        XCTAssertTrue(reply.waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Research", in: app))
        XCTAssertTrue(task.waitForExistence(timeout: 10))
        XCTAssertTrue(reply.waitForExistence(timeout: 10))
        activate(element("conversation-actions", in: app))
        #if os(macOS)
        activate(app.menuItems["Refresh demo replies"])
        #else
        activate(app.buttons["Refresh demo replies"].exists ? app.buttons["Refresh demo replies"] : element("sync-replies", in: app))
        #endif
        XCTAssertEqual(app.staticTexts.matching(identifier: "Persisted direct task").count, 1)
        XCTAssertEqual(app.staticTexts.matching(identifier: "Demo reply: add a short upgrade note before publishing.").count, 1)
    }

    @MainActor
    func testSearchFiltersConversationList() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        #if os(iOS)
        activate(element("toggle-chat-search", in: app))
        #endif
        let search = element("chat-search", in: app)
        activate(search)
        search.typeText("writer")
        XCTAssertTrue(element("conversation-Release review", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("conversation-Research", in: app).waitForNonExistence(timeout: 10))
        activate(app.buttons["Clear search"])
        XCTAssertTrue(element("conversation-Research", in: app).waitForExistence(timeout: 10))
    }

    @MainActor
    func testGroupFilterAndListPreview() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)

        let group = element("conversation-Release review", in: app)
        let direct = element("conversation-Research", in: app)
        XCTAssertTrue(group.waitForExistence(timeout: 10))
        XCTAssertTrue(direct.exists)
        #if os(macOS)
        selectFilter("Groups", in: app)
        #else
        activate(element("chat-filter-groups", in: app))
        #endif
        XCTAssertTrue(direct.waitForNonExistence(timeout: 10))
        XCTAssertTrue(group.exists)
        #if os(macOS)
        selectFilter("All", in: app)
        #else
        activate(element("chat-filter-all", in: app))
        #endif
        XCTAssertTrue(direct.waitForExistence(timeout: 10))

        XCTAssertTrue(app.staticTexts["Pinned"].exists || app.staticTexts["PINNED"].exists)
        addCapture("BotMails native conversation list", in: app)
    }

    @MainActor
    func testHomeMoreAndCreatePersistentChat() {
        let app = fixtureApp()
        app.launch()
        #if os(macOS)
        XCTAssertFalse(element("mail-section-home", in: app).exists)
        XCTAssertFalse(element("mail-section-chats", in: app).exists)
        XCTAssertFalse(element("mail-section-manage", in: app).exists)
        #endif
        XCTAssertTrue(element("mail-home-title", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("home-new-chat", in: app).exists)
        XCTAssertFalse(element("home-composer", in: app).exists)
        XCTAssertFalse(element("message-composer", in: app).exists)
        #if os(iOS)
        XCTAssertFalse(app.buttons["new-chat"].exists)
        #endif
        addCapture("BotMails native Home", in: app)
        #if os(macOS)
        let releaseReview = element("conversation-Release review", in: app)
        activate(releaseReview)
        let composer = element("message-composer", in: app)
        activate(composer)
        composer.typeText("Keep this draft")
        let mainWindow = app.windows.containing(.any, identifier: "mac-open-settings").firstMatch
        activate(mainWindow.buttons["mac-open-settings"])
        let settings = mainWindow.sheets.firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        activate(settings.buttons["mac-settings-category-mailboxes"])
        XCTAssertTrue(app.staticTexts["work@botmails.test"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.windows.count, 1)
        activate(settings.buttons["mac-settings-close"])
        XCTAssertTrue(settings.waitForNonExistence(timeout: 10))
        XCTAssertTrue(composer.isHittable)
        XCTAssertEqual(composer.value as? String, "Keep this draft")
        XCTAssertEqual(element("mac-conversation-header", in: app).label, "Release review")
        #else
        activate(app.tabBars.buttons["More"])
        XCTAssertTrue(element("more-bots", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("more-attachments", in: app).exists)
        XCTAssertTrue(element("more-notifications", in: app).exists)
        addCapture("BotMails native More", in: app)
        activate(element("more-mailboxes", in: app))
        XCTAssertTrue(app.staticTexts["work@botmails.test"].waitForExistence(timeout: 10))
        activate(app.buttons["Done"])
        #endif

        #if os(iOS)
        openChats(in: app)
        #endif
        #if os(iOS)
        let newChat = app.buttons["new-chat"]
        XCTAssertTrue(newChat.waitForExistence(timeout: 10))
        let searchButton = app.buttons["toggle-chat-search"]
        XCTAssertTrue(searchButton.exists)
        assertActionSize(newChat)
        assertActionSize(searchButton)
        XCTAssertLessThanOrEqual(searchButton.frame.maxX, newChat.frame.minX + 1)
        XCTAssertEqual(newChat.frame.midY, searchButton.frame.midY, accuracy: 8)
        XCTAssertGreaterThan(newChat.frame.midX, searchButton.frame.midX)
        addCapture("BotMails native Chats toolbar", in: app)
        #endif
        openNewChatChooser(in: app)
        let name = element("new-chat-name", in: app)
        activate(name)
        name.typeText("Acceptance chat")
        let reader = app.buttons["new-chat-bot-Reader"]
        let create = app.buttons["create-chat"]
        XCTAssertFalse(create.isEnabled)
        activate(reader)
        #if os(macOS)
        XCTAssertFalse(create.isEnabled, "A group requires at least two bots")
        activate(app.buttons["new-chat-bot-Writer"])
        #endif
        XCTAssertTrue(create.isEnabled)
        activate(create)
        XCTAssertTrue(element("message-composer", in: app).waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        openChats(in: app)
        #if os(iOS)
        activate(element("toggle-chat-search", in: app))
        #endif
        let restoredSearch = element("chat-search", in: app)
        activate(restoredSearch)
        restoredSearch.typeText("Acceptance chat")
        XCTAssertTrue(element("conversation-Acceptance chat", in: app).waitForExistence(timeout: 10))
    }


    @MainActor
    func testConversationHeaderSearch() {
        let app = fixtureApp()
        app.launchArguments += ["-botmails.appearance", "Dark"]
        app.launch()
        openChats(in: app)
        activate(element("conversation-Release review", in: app))
        let searchButton = element("conversation-search", in: app)
        let options = element("conversation-actions", in: app)
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10))
        XCTAssertTrue(options.exists)
        assertActionSize(searchButton)
        assertActionSize(options)
        let searchFrame = searchButton.frame
        let optionsFrame = options.frame
        XCTAssertEqual(searchFrame.maxX, optionsFrame.minX, accuracy: 0.5)
        XCTAssertEqual(searchFrame.midY, optionsFrame.midY, accuracy: 0.5)
        XCTAssertEqual(searchFrame.width, optionsFrame.width, accuracy: 0.5)
        addCapture("BotMails dark conversation toolbar", in: app)
        #if os(macOS)
        let details = app.buttons["mac-chat-details"]
        XCTAssertTrue(details.exists)
        XCTAssertEqual(details.frame.midY, searchButton.frame.midY, accuracy: 5)
        XCTAssertEqual(options.frame.midY, details.frame.midY, accuracy: 5)
        XCTAssertLessThan(details.frame.midX, searchButton.frame.midX)
        XCTAssertLessThan(searchButton.frame.midX, options.frame.midX)
        let window = app.windows.firstMatch.frame
        let title = element("mac-conversation-header", in: app).frame
        XCTAssertGreaterThan(options.frame.midX, window.minX + window.width * 0.90)
        XCTAssertGreaterThan(details.frame.minX, title.maxX)
        XCTAssertEqual(options.frame.midY, title.midY, accuracy: 22)
        #endif
        #if os(macOS)
        // Start from the composer rather than relying on the initial focus.
        activate(element("message-composer", in: app))
        // A real click on the header must focus the field; clicking the field
        // afterward would mask a no-op in the header.
        searchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        XCTAssertTrue(element("chat-search", in: app).waitForExistence(timeout: 10))
        app.typeText("research")
        #else
        // A drag out of the left half must not activate Search or the neighboring menu.
        let center = CGVector(dx: 0.5, dy: 0.5)
        searchButton.coordinate(withNormalizedOffset: center)
            .press(forDuration: 1, thenDragTo: app.coordinate(withNormalizedOffset: center))
        XCTAssertFalse(element("chat-search", in: app).exists)
        XCTAssertFalse(element("chat-details", in: app).exists)
        XCTAssertEqual(searchButton.frame, searchFrame)
        XCTAssertEqual(options.frame, optionsFrame)
        addCapture("BotMails conversation toolbar after cancel", in: app)
        searchButton.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let search = element("chat-search", in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        activate(search)
        search.typeText("research")
        #endif
        XCTAssertTrue(element("conversation-Research", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("conversation-Release review", in: app).waitForNonExistence(timeout: 10))
    }

    #if os(macOS)
    @MainActor
    func testMacChromeMenusAndDetailsRespondToPointer() {
        let app = fixtureApp()
        app.launch()
        activate(element("conversation-Research", in: app))
        let center = CGVector(dx: 0.5, dy: 0.5)
        addCapture("BotMails macOS system toolbar before interaction", in: app)

        let create = element("mac-create-menu", in: app)
        guard create.waitForExistence(timeout: 10) else { return XCTFail("Missing Create menu") }
        create.coordinate(withNormalizedOffset: center).click()
        XCTAssertTrue(app.menuItems["New chat"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])

        let options = element("conversation-actions", in: app)
        guard options.waitForExistence(timeout: 10) else { return XCTFail("Missing conversation options") }
        let optionsBeforeDetails = options.frame.midX
        options.coordinate(withNormalizedOffset: center).click()
        XCTAssertTrue(app.menuItems["Refresh demo replies"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])

        let details = app.buttons["mac-chat-details"]
        guard details.waitForExistence(timeout: 10) else { return XCTFail("Missing chat details") }
        details.coordinate(withNormalizedOffset: center).click()
        let close = app.buttons["mac-chat-details-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertLessThan(options.frame.midX, optionsBeforeDetails - 30,
                          "Chat actions should follow the conversation edge, not the window")
        XCTAssertLessThan(options.frame.maxX, close.frame.minX)
        addCapture("BotMails macOS Chat details opened from header", in: app)
        details.coordinate(withNormalizedOffset: center).click()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }
    #endif

    @MainActor
    func testNewChatSelectedGlassState() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        #if os(macOS)
        activate(element("conversation-Release review", in: app))
        #endif
        openNewChatChooser(in: app)
        let create = app.buttons["create-chat"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        XCTAssertFalse(create.isEnabled)
        addCapture("BotMails glass new chat unselected", in: app)
        activate(app.buttons["cancel-chat"])
        XCTAssertTrue(create.waitForNonExistence(timeout: 10))
        openNewChatChooser(in: app)
        activate(element("new-chat-bot-Reader", in: app))
        #if os(macOS)
        activate(app.buttons["new-chat-bot-Writer"])
        #endif
        XCTAssertTrue(create.isEnabled)
        addCapture("BotMails glass new chat selected", in: app)
    }

    @MainActor
    func testChatsNewChatOpensBotPickerWithoutSending() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        openNewChatChooser(in: app)
        let reader = app.buttons["new-chat-bot-Reader"]
        let create = app.buttons["create-chat"]
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        #if os(iOS)
        addCapture("BotMails native New Chat glass sheet", in: app)
        #endif
        XCTAssertFalse(create.isEnabled)
        activate(reader)
        #if os(macOS)
        activate(app.buttons["new-chat-bot-Writer"])
        #endif
        XCTAssertTrue(create.isEnabled)
        activate(create)
        XCTAssertTrue(element("message-composer", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("send-message", in: app).isEnabled)
    }

    #if os(macOS)
    @MainActor
    func testMacNewChatsWithSameBotKeepIndependentDrafts() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        let plus = element("mac-create-menu", in: app)
        let create = app.buttons["create-chat"]
        let reader = app.buttons["new-chat-bot-Reader"]
        let composer = element("message-composer", in: app)
        let send = element("send-message", in: app)
        let header = element("mac-conversation-header", in: app)

        let search = element("chat-search", in: app)
        activate(search)
        search.typeText("writer")
        activate(plus)
        activate(app.menuItems["New chat"])
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        XCTAssertFalse(create.isEnabled)
        XCTAssertFalse(element("new-chat-name", in: app).exists)
        activate(app.buttons["new-chat-bot-Writer"])
        activate(reader)
        XCTAssertTrue(create.isEnabled)
        addCapture("BotMails macOS New chat single selection", in: app)
        activate(create)
        XCTAssertTrue(create.waitForNonExistence(timeout: 10))
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        XCTAssertEqual(header.label, "Reader")
        XCTAssertEqual(element("conversation-participants", in: app).label, "Reader")
        XCTAssertTrue(element("conversation-Reader", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(send.isEnabled)
        activate(composer)
        composer.typeText("First chat draft")
        XCTAssertTrue(send.isEnabled)

        activate(plus)
        activate(app.menuItems["New chat"])
        XCTAssertTrue(reader.waitForExistence(timeout: 10))
        XCTAssertFalse(create.isEnabled)
        activate(reader)
        activate(create)
        XCTAssertTrue(create.waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("conversation-Reader 2", in: app).waitForExistence(timeout: 10))
        XCTAssertEqual(header.label, "Reader 2")
        XCTAssertEqual(element("conversation-participants", in: app).label, "Reader")
        XCTAssertFalse(send.isEnabled)
        activate(element("conversation-Reader", in: app))
        XCTAssertEqual(composer.value as? String, "First chat draft")
    }

    @MainActor
    func testMacCreateMenuAndMailboxProviders() {
        let app = fixtureApp()
        app.launch()
        let plus = element("mac-create-menu", in: app)
        activate(plus)
        XCTAssertTrue(app.menuItems["New chat"].exists)
        XCTAssertTrue(app.menuItems["Start group chat"].exists)
        XCTAssertTrue(app.menuItems["Add Bot"].exists)
        XCTAssertTrue(app.menuItems["Add mailbox"].exists)
        addCapture("BotMails macOS Create menu", in: app)

        activate(app.menuItems["Add Bot"])
        XCTAssertTrue(app.textFields["bot-edit-name"].waitForExistence(timeout: 10))
        activate(app.buttons["bot-edit-cancel"])
        activate(plus)
        activate(app.menuItems["Add mailbox"])
        assertMailboxProviders(in: app)

        activate(app.buttons["mac-open-settings"])
        activate(app.buttons["mac-settings-category-mailboxes"])
        activate(app.buttons["manage-mailbox-add"])
        assertMailboxProviders(in: app)
        XCTAssertTrue(app.buttons["manage-mailbox-add"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func assertMailboxProviders(in app: XCUIApplication) {
        let providers = ["google", "icloud", "outlook", "microsoft365", "yahoo", "other"]
            .map { app.buttons["mac-mailbox-provider-" + $0] }
        XCTAssertTrue(providers[0].waitForExistence(timeout: 10))
        for (current, next) in zip(providers, providers.dropFirst()) {
            XCTAssertTrue(next.exists)
            XCTAssertLessThan(current.frame.midY, next.frame.midY)
        }
        XCTAssertFalse(app.textFields["mac-add-mailbox-email"].exists)
        let fixtureNotice = app.staticTexts["mac-add-mailbox-unavailable"]
        XCTAssertEqual(fixtureNotice.label, "Mailbox sign-in is not available in this preview.")
        addCapture("BotMails macOS Add mailbox providers", in: app)
        activate(providers[0])
        XCTAssertTrue(fixtureNotice.label.contains("No mailbox was added"))
        XCTAssertFalse(app.staticTexts["Authorize Google"].exists)
        XCTAssertFalse(app.buttons["Import OAuth client"].exists)
        activate(app.buttons["mac-add-mailbox-close"])
        XCTAssertTrue(providers[0].waitForNonExistence(timeout: 10))
    }
    #endif

    @MainActor
    func testDraftFilterRelaunchAndCommit() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Research", in: app))
        let composer = element("message-composer", in: app)
        activate(composer)
        composer.typeText("Draft 734")
        try backToList(in: app, detail: "Research")
        selectFilter("Drafts", in: app)
        XCTAssertTrue(element("conversation-Research", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(element("conversation-Release review", in: app).exists)
        addCapture("BotMails saved drafts", in: app)
        app.terminate()
        app.launch()
        activate(element("home-resume", in: app))
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        XCTAssertEqual(composer.value as? String, "Draft 734")
        activate(element("send-message", in: app))
        XCTAssertTrue(app.staticTexts["Draft 734"].waitForExistence(timeout: 5))
        try backToList(in: app, detail: "Research")
        selectFilter("Drafts", in: app)
        XCTAssertTrue(element("reset-chat-filters", in: app).waitForExistence(timeout: 5))
        activate(element("reset-chat-filters", in: app))
        XCTAssertTrue(element("conversation-Release review", in: app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testUnreadOnlyClearsTheOpenedChat() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        selectFilter("Unread", in: app)
        let group = element("conversation-Release review", in: app)
        let research = element("conversation-Research", in: app)
        XCTAssertFalse(element("conversation-Writer", in: app).exists)
        activate(group)
        XCTAssertTrue(element("release-attachment", in: app).waitForExistence(timeout: 5))
        try backToList(in: app, detail: "Release review")
        XCTAssertTrue(group.waitForNonExistence(timeout: 5))
        activate(research)
        XCTAssertTrue(element("attachment-bundle", in: app).waitForExistence(timeout: 5))
        try backToList(in: app, detail: "Research")
        XCTAssertTrue(element("reset-chat-filters", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(research.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func selectFilter(_ name: String, in app: XCUIApplication) {
        activate(element("chat-filter-menu", in: app))
        #if os(iOS)
        activate(app.buttons[name].firstMatch)
        #else
        activate(app.menuItems[name].firstMatch)
        #endif
    }

    #if os(iOS)
    #if targetEnvironment(simulator)
    @MainActor
    func testExportOriginalFromPreviewToFiles() throws {
        // The background script owns this fresh simulator and deletes it on
        // exit. Never place an export on a developer's existing device.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?
            .hasPrefix("BotMails Checks ") == true, "Requires the disposable background simulator")
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Research", in: app))
        activate(element("attachment-bundle", in: app))
        activate(app.buttons["attachment-item-research-checklist"])
        let text = app.staticTexts["Check the upgrade path.\nVerify the installation guide.\n"]
        XCTAssertTrue(text.waitForExistence(timeout: 8))
        let export = app.buttons["attachment-save"]
        XCTAssertTrue(export.isEnabled)
        activate(export)
        // The Files picker uses the simulator's language independently of the app.
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "保存", "儲存"])).firstMatch
        let ready = save.waitForExistence(timeout: 10)
        addCapture("BotMails Files export", in: app)
        guard ready else {
            XCTFail("Save is missing from the system export panel")
            return
        }
        activate(save)
        XCTAssertTrue(save.waitForNonExistence(timeout: 10))
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
    #endif

    @MainActor
    func testSameBotRepliesStayInTheirOwnChatsAfterRelaunch() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        let composer = element("message-composer", in: app)
        let answer = "Demo reply: add a short upgrade note before publishing."
        func startChat() {
            openNewChatChooser(in: app)
            activate(app.buttons["new-chat-bot-Reader"])
            activate(app.buttons["create-chat"])
            XCTAssertTrue(composer.waitForExistence(timeout: 10))
            XCTAssertFalse(app.staticTexts[answer].firstMatch.exists)
        }
        func send(_ body: String, count: Int) {
            activate(composer)
            composer.typeText(body)
            activate(element("send-message", in: app))
            XCTAssertTrue(app.staticTexts[body].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts.matching(identifier: answer).element(boundBy: count - 1)
                .waitForExistence(timeout: 5))
        }
        startChat()
        send("First task A1", count: 1)
        send("Second task A2", count: 2)
        try backToList(in: app, detail: "Reader")
        startChat()
        send("Separate task B1", count: 1)
        try backToList(in: app, detail: "Reader 2")
        app.terminate()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Reader", in: app))
        XCTAssertTrue(app.staticTexts["Second task A2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["First task A1"].exists)
        XCTAssertFalse(app.staticTexts["Separate task B1"].exists)
        XCTAssertEqual(app.staticTexts.matching(identifier: answer).count, 2)
        addCapture("BotMails same Bot first chat", in: app)
        try backToList(in: app, detail: "Reader")
        activate(element("conversation-Reader 2", in: app))
        XCTAssertTrue(app.staticTexts["Separate task B1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["First task A1"].exists || app.staticTexts["Second task A2"].exists)
        XCTAssertEqual(app.staticTexts.matching(identifier: answer).count, 1)
        addCapture("BotMails same Bot second chat", in: app)
    }

    @MainActor
    func testPressAndDragAwayKeepsDraftAndDoesNotSend() {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        let center = CGVector(dx: 0.5, dy: 0.5)
        let away = app.coordinate(withNormalizedOffset: center)
        let create = app.buttons["new-chat"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        let search = app.buttons["toggle-chat-search"]
        let searchFrame = search.frame
        let createFrame = create.frame
        addCapture("BotMails before pressing new chat", in: app)
        create.coordinate(withNormalizedOffset: center).press(forDuration: 1, thenDragTo: away)
        XCTAssertFalse(app.buttons["create-chat"].exists)
        XCTAssertFalse(element("chat-search", in: app).exists)
        XCTAssertEqual(search.frame, searchFrame)
        XCTAssertEqual(create.frame, createFrame)

        activate(element("conversation-Research", in: app))
        let input = element("message-composer", in: app)
        let send = app.buttons["send-message"]
        XCTAssertFalse(send.isEnabled)
        let text = "Send only on release"
        activate(input)
        input.typeText(text)
        XCTAssertTrue(send.isEnabled)
        assertActionSize(send)
        let sendFrame = send.frame
        addCapture("BotMails before pressing send", in: app)
        send.coordinate(withNormalizedOffset: center).press(forDuration: 1, thenDragTo: away)
        XCTAssertEqual(input.value as? String, text)
        XCTAssertTrue(send.isEnabled)
        XCTAssertFalse(app.staticTexts[text].exists)
        XCTAssertEqual(send.frame, sendFrame)
        send.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts[text].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: text).count, 1)
        XCTAssertFalse(send.isEnabled)
    }

    @MainActor
    func testChatDetailsShowsCurrentFilesAndReturnsToDraft() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("conversation-Research", in: app))
        let composer = element("message-composer", in: app)
        activate(composer)
        composer.typeText("Local draft")
        // Exercise the menu side of the shared edge, next to the Search target.
        element("conversation-actions", in: app)
            .coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        activate(element("chat-details", in: app))
        let file = element("chat-file-research-checklist", in: app)
        XCTAssertTrue(file.waitForExistence(timeout: 5))
        XCTAssertFalse(element("chat-file-release-notes", in: app).exists)
        addCapture("BotMails iPhone Chat details", in: app)
        activate(file)
        XCTAssertTrue(app.buttons["attachment-save"].waitForExistence(timeout: 5))
        activate(app.navigationBars.firstMatch.buttons.firstMatch)
        activate(element("close-chat-details", in: app))
        XCTAssertEqual(composer.value as? String, "Local draft")
    }

    @MainActor
    func testGroupSelectionCancelAndDefaultTitle() throws {
        let app = fixtureApp()
        app.launch()
        openChats(in: app)
        activate(element("chat-filter-groups", in: app))
        openNewChatChooser(in: app)
        let reader = app.buttons["new-chat-bot-Reader"]
        let writer = app.buttons["new-chat-bot-Writer"]
        activate(reader)
        activate(writer)
        XCTAssertTrue(element("new-chat-summary", in: app).label.contains("2 Bots"))
        activate(reader)
        activate(writer)
        XCTAssertFalse(app.buttons["create-chat"].isEnabled)
        activate(app.buttons["cancel-chat"])
        XCTAssertFalse(element("conversation-Writer", in: app).exists)
        openNewChatChooser(in: app)
        activate(writer)
        activate(app.buttons["create-chat"])
        XCTAssertTrue(element("message-composer", in: app).waitForExistence(timeout: 10))
        try backToList(in: app, detail: "Writer 2")
        XCTAssertTrue(element("conversation-Writer 2", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(element("conversation-Writer", in: app).exists)
    }

    @MainActor
    func testAccessibleTypeAndDarkAppearance() {
        let app = fixtureApp()
        app.launchArguments += ["-botmails.appearance", "Dark"]
        app.launchEnvironment["BOTMAILS_UI_TEST_ACCESSIBILITY"] = "1"
        app.launch()
        openChats(in: app)
        let group = element("conversation-Release review", in: app)
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(group.frame.height, 78)
        addCapture("BotMails accessibility chat list", in: app)
        activate(group)
        let composer = element("message-composer", in: app)
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        let send = element("send-message", in: app)
        XCTAssertGreaterThanOrEqual(send.frame.height, 44)
        XCTAssertLessThanOrEqual(composer.frame.maxX, send.frame.minX + 1)
        addCapture("BotMails accessibility conversation", in: app)
    }
    #endif

    @MainActor
    private func assertActionSize(_ control: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        #if os(macOS)
        let minimum: CGFloat = 36
        #else
        let minimum: CGFloat = 44
        #endif
        let frame = control.frame
        // Coordinate conversions can report 43.99999999999999 for a 44 pt control.
        XCTAssertGreaterThanOrEqual(frame.width + 0.001, minimum, "\(control.identifier) width", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.height + 0.001, minimum, "\(control.identifier) height", file: file, line: line)
    }

    @MainActor
    private func openNewChatChooser(in app: XCUIApplication) {
        #if os(macOS)
        activate(element("mac-create-menu", in: app))
        activate(app.menuItems["Start group chat"])
        #else
        activate(element("new-chat", in: app))
        #endif
    }

    @MainActor
    private func openChats(in app: XCUIApplication) {
        #if os(iOS)
        activate(app.tabBars.buttons["Chats"])
        #endif
    }

    @MainActor
    private func addCapture(_ name: String, in app: XCUIApplication) {
        #if os(macOS)
        let capture = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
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
    private func openReader(in app: XCUIApplication) throws {
        try backToList(in: app, detail: "Release review")
        activate(element("conversation-Research", in: app))
    }

    @MainActor
    private func backToList(in app: XCUIApplication, detail: String) throws {
        #if os(iOS)
        let bar = app.navigationBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.staticTexts[detail].exists || bar.identifier == detail)
        activate(bar.buttons.firstMatch)
        #endif
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        #if os(iOS)
        // A toolbar container may inherit its first child's identifier.
        if ["conversation-search", "conversation-actions", "toggle-chat-search", "new-chat",
            "chat-filter-menu"].contains(identifier) {
            return app.buttons[identifier].firstMatch
        }
        #endif
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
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
