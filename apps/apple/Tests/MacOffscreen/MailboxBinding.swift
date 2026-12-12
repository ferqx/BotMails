import AppKit
import BotMailsCore
import CoreImage
import SwiftUI

extension MacOffscreen {
    func checkMailboxBinding(file: URL) async throws {
        let address = "linked@example.test"
        let second = "other.account.with.a.long.address.for.the.bot.editor@organization.example.test"
        let session = DemoSession(file: file, googleAddresses: { [second, address] })
        await session.load()
        guard session.ready, let reader = session.bots.first else { throw Failure("Could not open fixture bot") }
        try await checkEditor("Bot-Add", session: session, bot: nil, choices: [address, second])
        try await checkEditor("Bot-Mailbox", session: session, bot: reader, choices: [address, second], select: address)
        guard session.bots.first?.sender == address else { throw Failure("Save did not update the Bot") }

        #if DEBUG
        guard MacGoogleAuthorization.isFixture else { throw Failure("Missing isolated profile") }
        setenv("BOTMAILS_UI_TEST_LINKED_GOOGLE", "1", 1)
        defer { unsetenv("BOTMAILS_UI_TEST_LINKED_GOOGLE") }
        let reopened = DemoSession(file: file, googleAddresses: MacGoogleAuthorization.authorizedMailboxes)
        #else
        let reopened = DemoSession(file: file, googleAddresses: { [address] })
        #endif
        await reopened.load()
        guard reopened.ready, let updated = reopened.bots.first, updated.sender == address else {
            throw Failure("The linked mailbox was lost on reopen")
        }
        try await checkMailboxDetails(reopened, bot: updated)
        try await checkEditor("Bot-Reopened", session: reopened, bot: updated, choices: [address], dark: false)
        try await checkDraftOnlyChat(reopened)
        let missing = DemoSession(file: file)
        await missing.load()
        guard missing.ready, missing.bots.first?.sender == address else { throw Failure("Lost unavailable binding") }
        try await checkEditor("Bot-Unavailable", session: missing, bot: missing.bots.first, choices: [])

        var reads = 0
        let locked = DemoSession(file: file) {
            reads += 1
            guard reads > 1 else { throw CocoaError(.fileReadNoPermission) }
            return [address]
        }
        await locked.load()
        try await checkEditor("Bot-ReadError", session: locked, bot: locked.bots.first, choices: [], retry: true)
        print("Mailbox checks passed for add, edit, save, reopen, membership, draft-only chat, unavailable bindings and retry")
    }

    private func checkMailboxDetails(_ session: DemoSession, bot: Bot) async throws {
        let root = MacSettingsSheet(appearance: .constant(.dark), replyAlerts: .constant(true),
                                    demo: session, viewport: CGSize(width: 1236, height: 704))
            .environment(\.accessibilityEnabled, true)
            .defaultAppStorage(preferences)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        try await Task.sleep(for: .milliseconds(300))
        view.layoutSubtreeIfNeeded()
        // Hidden scroll views can omit their rows from accessibilityChildren.
        // Hit-test the view's own columns without moving the pointer.
        func hit(_ id: String, column: CGFloat) -> AnyObject? {
            guard !window.isVisible, !window.isKeyWindow else { return nil }
            if let node = find(id, in: view) { return node }
            for y in stride(from: 55.0, to: view.bounds.maxY, by: 8.0) {
                let point = window.convertPoint(toScreen: view.convert(CGPoint(x: column, y: y), to: nil))
                if let target = view.accessibilityHitTest(point) as AnyObject?, target.accessibilityIdentifier?() == id {
                    return target
                }
            }
            return nil
        }
        guard hit("mac-settings-category-mailboxes", column: 60)?.accessibilityPerformPress?() == true else {
            throw Failure("Missing Mailboxes section")
        }
        try await Task.sleep(for: .milliseconds(350))
        view.layoutSubtreeIfNeeded()
        try capture("Settings-Mailboxes", view: view, window: window, renderLayers: true)
        let row = hit("manage-mailbox-\(bot.sender)", column: 250)
        let value: Any? = row?.accessibilityValue?()
        let membership = (value as? String) ?? row?.accessibilityLabel?()
        guard session.mailboxes.google.contains(bot.sender),
              membership?.contains(bot.name) == true else {
            throw Failure("The mailbox row does not announce its saved Bot")
        }
        guard hit("mac-settings-category-bots", column: 60)?.accessibilityPerformPress?() == true else {
            throw Failure("Could not return to Bots from Mailboxes")
        }
        try await Task.sleep(for: .milliseconds(350))
        view.layoutSubtreeIfNeeded()
        try capture("Settings-Bots", view: view, window: window, renderLayers: true)
        guard hit("manage-bot-add", column: 692)?.isAccessibilityEnabled?() == true,
              hit("manage-bot-edit", column: 600)?.isAccessibilityEnabled?() == false else {
            throw Failure("Expected Add bot to be available and Edit bot to require a selection")
        }
    }

    private func checkDraftOnlyChat(_ session: DemoSession) async throws {
        guard let group = session.conversations.first, !group.supportsDemoDelivery else {
            throw Failure("Expected a group with a linked member")
        }
        session.editDraft("Keep this draft", in: group.id)
        let root = ConversationsView(demo: session, initialSelection: group.id)
            .environment(\.accessibilityEnabled, true)
            .defaultAppStorage(preferences)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 560),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        try await Task.sleep(for: .milliseconds(300))
        view.layoutSubtreeIfNeeded()
        try capture("Chat-DraftOnly", view: view, window: window, renderLayers: true)
        guard find("chat-draft-only", in: view) != nil,
              find("send-message", in: view)?.isAccessibilityEnabled?() == false,
              session.drafts[group.id]?.canSend == true else {
            throw Failure("Draft-only status or send protection missing in the mixed chat")
        }
    }

    private func checkEditor(_ name: String, session: DemoSession, bot: Bot?, choices: [String],
                             select: String? = nil, dark: Bool = true, retry: Bool = false) async throws {
        let root = MailBotEditor(demo: session, bot: bot)
            .environment(\.accessibilityEnabled, true)
            .defaultAppStorage(preferences)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        // Save dismisses the root editor. Keep its test window alive through cleanup.
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        defer { window.contentView = nil }
        try await Task.sleep(for: .milliseconds(300))
        view.layoutSubtreeIfNeeded()
        try capture(name, view: view, window: window, renderLayers: true)
        func picker(in node: NSView) -> NSPopUpButton? {
            if let button = node as? NSPopUpButton, button.accessibilityIdentifier() == "bot-edit-mailbox" {
                return button
            }
            for child in node.subviews {
                if let result = picker(in: child) { return result }
            }
            return nil
        }
        let sender = bot?.sender ?? ""
        let enabled = choices + SendingMailboxes.demo
        let headings = !choices.isEmpty || (!sender.isEmpty && !enabled.contains(sender)) ? ["Google", "Local demo"] : []
        let visible = window.convertToScreen(view.convert(view.bounds, to: nil))
        guard let popup = picker(in: view), popup.window === window,
              visible.contains(popup.accessibilityFrame()),
              popup.itemArray.filter(\.isSectionHeader).map(\.title) == headings,
              popup.selectedItem?.representedObject as? String == sender,
              popup.itemArray.filter(\.isEnabled).compactMap({ $0.representedObject as? String }) == [""] + enabled,
              let cancel = find("bot-edit-cancel", in: view)?.accessibilityFrame?(),
              visible.contains(cancel), cancel.height >= 28,
              let save = find("bot-edit-save", in: view),
              let frame = save.accessibilityFrame?(), visible.contains(frame), frame.height >= 28,
              cancel.maxX < frame.minX, cancel.midY == frame.midY,
              save.isAccessibilityEnabled?() == enabled.contains(sender) else {
            throw Failure("Incorrect mailbox choices, selection or Save state in \(name)")
        }
        let row = visible.maxY - popup.accessibilityFrame().midY
        var regions = [
            ("editor title", CGRect(x: visible.width / 2 - 42, y: 15, width: 84, height: 26)),
            ("mailbox label", CGRect(x: 26, y: row - 11, width: 120, height: 22)),
            ("mailbox guidance", CGRect(x: 26, y: row + 26, width: visible.width - 52, height: 24))
        ]
        if enabled.contains(sender) {
            regions.append(("selected address", CGRect(x: visible.width - 240, y: row - 11, width: 168, height: 22)))
        }
        try checkTextContrast(name, width: visible.width, regions: regions, context: CIContext(), dark: dark)
        if retry {
            guard session.mailboxes.readFailed,
                  find("reload-google-mailboxes", in: view)?.accessibilityPerformPress?() == true else {
                throw Failure("No way to retry reading the account list")
            }
            try await Task.sleep(for: .milliseconds(200))
            view.layoutSubtreeIfNeeded()
            try capture(name + "-Recovered", view: view, window: window, renderLayers: true)
            guard !session.mailboxes.readFailed, session.mailboxes.includes(sender),
                  popup.titleOfSelectedItem == sender, popup.selectedItem?.isEnabled == true,
                  find("bot-edit-save", in: view)?.isAccessibilityEnabled?() == true else {
                throw Failure("Retry failed to restore the saved selection")
            }
        }
        guard let select else { return }
        guard !window.isVisible, !window.isKeyWindow,
              let item = popup.item(withTitle: select), item.isEnabled,
              let action = popup.action, let target = popup.target else {
            throw Failure("Missing option or action in the unshown editor")
        }
        popup.select(item)
        guard popup.sendAction(action, to: target) else {
            throw Failure("Could not select the authorized mailbox")
        }
        try await Task.sleep(for: .milliseconds(200))
        view.layoutSubtreeIfNeeded()
        try capture(name + "-Selected", view: view, window: window, renderLayers: true)
        guard popup.titleOfSelectedItem == select,
              find("bot-edit-save", in: view)?.accessibilityPerformPress?() == true else {
            throw Failure("Could not save the selected mailbox")
        }
        try await Task.sleep(for: .milliseconds(150))
    }
}
