import AppKit
import BotMailsCore
import CoreImage
import SwiftUI

extension MacOffscreen {
    func checkReceiptChats(in directory: URL) async throws {
        let file = directory.appendingPathComponent("offline/journal.json")
        let sender = "member@example.test"
        let owner = DemoSession(file: file) { [sender] }
        await owner.load()
        let bot = try owner.saveBot(id: nil, name: "Echo", address: "echo@example.test", sender: sender)
        guard let a = owner.createConversation(title: "", botIDs: [bot.id]),
              let b = owner.createConversation(title: "", botIDs: [bot.id]),
              a.title == "Echo", b.title == "Echo 2" else { throw Failure("Could not create two direct chats") }
        let fixture = try await ReceiptFixture(in: directory, first: a, second: b)
        let session = DemoSession(file: file, receiptDirectory: fixture.directory)
        await session.load()
        guard session.ready, !session.receipts.readFailed else { throw Failure("Could not reopen saved receipts") }
        let readKey = "botmails.readReplies"
        let appearanceKey = "botmails.appearance"
        preferences.removeObject(forKey: readKey)
        preferences.set("Dark", forKey: appearanceKey)
        defer {
            preferences.removeObject(forKey: readKey)
            preferences.removeObject(forKey: appearanceKey)
        }
        let root = ConversationsView(demo: session, initialSelection: a.id)
            .defaultAppStorage(preferences)
            .environment(\.accessibilityEnabled, true)
            .environment(\.scenePhase, .active)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1236, height: 704),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.wantsLayer = true
        let context = CIContext()
        defer { window.contentView = nil }

        func node(_ id: String, column: CGFloat) -> AnyObject? {
            guard !window.isVisible, !window.isKeyWindow else { return nil }
            if let element = find(id, in: view) { return element }
            for y in stride(from: 68.0, to: view.bounds.maxY - 70, by: 8.0) {
                let point = window.convertPoint(toScreen: view.convert(CGPoint(x: column, y: y), to: nil))
                if let element = view.accessibilityHitTest(point) as AnyObject?,
                   element.accessibilityIdentifier?() == id { return element }
            }
            return nil
        }
        func open(_ chat: Conversation) throws {
            guard node("conversation-" + chat.title, column: 98)?.accessibilityPerformPress?() == true else {
                throw Failure("Could not switch to \(chat.title)")
            }
        }
        func check(_ name: String, selected: Conversation, read: Int) async throws {
            try await Task.sleep(for: .milliseconds(360))
            view.layoutSubtreeIfNeeded()
            try capture(name, view: view, window: window, renderLayers: true)
            guard find("chat-gmail-receipts", in: view) != nil,
                  find("chat-draft-only", in: view) != nil,
                  find("send-message", in: view)?.isAccessibilityEnabled?() == false else {
                throw Failure("Incorrect receipt header or composer state in \(name)")
            }
            let bounds = window.convertToScreen(view.convert(view.bounds, to: nil))
            var regions: [(String, CGRect)] = []
            for row in fixture.rows {
                let element = node("gmail-receipt-\(row.id.uuidString)", column: 485)
                guard (element != nil) == (row.conversationID == selected.id) else {
                    throw Failure("Unexpected receipt visibility for \(name) in \(selected.title)")
                }
                guard let element else { continue }
                guard let frame = element.accessibilityFrame?(), bounds.contains(frame) else {
                    throw Failure("Receipt clipped in \(name)")
                }
                let x = frame.minX - bounds.minX
                let y = bounds.maxY - frame.maxY
                regions.append(("answer", CGRect(x: x, y: y + frame.height / 2 - 11,
                                                width: min(175, frame.width), height: 22)))
                regions.append(("timestamps", CGRect(x: x, y: y + frame.height - 33,
                                                    width: frame.width, height: 23)))
            }
            try checkTextContrast(name, width: bounds.width, regions: regions, context: context,
                                  dark: preferences.string(forKey: appearanceKey) == "Dark")
            let stored = preferences.string(forKey: readKey) ?? ""
            let seen = Set(stored.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
            guard seen == Set(fixture.rows.prefix(read).map(\.id)) else {
                throw Failure("\(name) marked \(seen.count) receipts read, expected \(read)")
            }
        }

        try await check("Receipts-A", selected: a, read: 2)
        session.editDraft("Keep this in the first chat", in: a.id)
        preferences.set("Light", forKey: appearanceKey)
        try open(b)
        try await check("Receipts-B", selected: b, read: 3)
        guard session.drafts[b.id] == nil else { throw Failure("Draft leaked into second chat") }
        session.editDraft("Second draft", in: b.id)
        try open(a)
        try await check("Receipts-Return", selected: a, read: 3)
        window.setContentSize(NSSize(width: 820, height: 520))
        try await check("Receipts-Narrow", selected: a, read: 3)
        guard session.drafts[a.id]?.body == "Keep this in the first chat",
              session.drafts[b.id]?.body == "Second draft",
              session.history.events[a.id] == nil, session.history.events[b.id] == nil else {
            throw Failure("Receipts changed drafts or entered the demo journal")
        }
        print("Same Bot receipts passed A → B → A, visible 2/1/2, read 2/3/3, independent drafts, send disabled")

        window.setContentSize(NSSize(width: 1236, height: 704))
        let saved = try fixture.saveAttachments()
        await session.reloadReceipts()
        for (index, document) in saved.enumerated() {
            let row = fixture.rows[index * 2]
            if index == 1 { try open(b) }
            try await Task.sleep(for: .milliseconds(350))
            view.layoutSubtreeIfNeeded()
            guard find("attachment-save", in: view) == nil,
                  let folder = session.receipts.attachmentDirectories[row.id],
                  node("receipt-attachment-\(saved[1 - index].replyID.uuidString)", column: 485) == nil,
                  let card = node("receipt-attachment-\(row.id.uuidString)", column: 485),
                  let frame = card.accessibilityFrame?(), frame.height >= 36,
                  card.accessibilityPerformPress?() == true else { throw Failure("Wrong chat attachment \(index)") }
            try await Task.sleep(for: .milliseconds(410))
            view.layoutSubtreeIfNeeded()
            let label = index == 0 ? "Attachment-A" : "Attachment-B"
            try capture(label, view: view, window: window, renderLayers: true)
            guard let save = find("attachment-save", in: view),
                  save.isAccessibilityEnabled?() == true, let frame = save.accessibilityFrame?(),
                  min(frame.height, frame.width) >= 36 else { throw Failure("No enabled save button for \(label)") }
            let native = NativeAttachment(saved: document, directory: folder)
            let original = try OriginalAttachment(bytes: native.read())
            let target = directory.appendingPathComponent(label)
            try original.original.write(to: target, options: .atomic, originalContentsURL: nil)
            guard try Data(contentsOf: target) == Data((row.answer + "\n").utf8) else {
                throw Failure("Incorrect exported contents for \(label)")
            }
        }
        let damaged = saved[0]
        let path = fixture.file.deletingLastPathComponent()
            .appendingPathComponent("attachments/\(damaged.replyID.uuidString)/\(damaged.id.uuidString)")
        try Data(repeating: 0, count: damaged.byteCount).write(to: path, options: .atomic)
        try open(a)
        try await Task.sleep(for: .milliseconds(320))
        guard node("receipt-attachment-\(damaged.replyID.uuidString)", column: 485)?
            .accessibilityPerformPress?() == true else { throw Failure("Could not reopen attachment") }
        try await Task.sleep(for: .milliseconds(410))
        view.layoutSubtreeIfNeeded()
        try capture("Attachment-Damaged", view: view, window: window, renderLayers: true)
        guard find("attachment-save", in: view)?.isAccessibilityEnabled?() == false,
              find("attachment-read-error", in: view) != nil else {
            throw Failure("Damaged file must not be shown or exported")
        }
        print("Two same-name file previews and byte-for-byte exports passed. Damaged file blocked.")

        try fixture.save(fixture.rows)
        let tasks = try fixture.saveWorkTurns()
        await session.reloadReceipts()
        guard !session.receipts.readFailed else { throw Failure("Could not load work exchanges") }
        func value(of element: AnyObject?) -> String? {
            let result: Any? = element?.accessibilityValue?()
            return (result as? String) ?? element?.accessibilityLabel?()
        }
        // Selectable text in the inspector can expose a native value without
        // retaining its SwiftUI identifier. Read the visible column in this view.
        func inspectorValues(column: CGFloat) -> Set<String> {
            guard !window.isVisible, !window.isKeyWindow else { return [] }
            var values = Set<String>()
            for y in stride(from: 115.0, to: view.bounds.maxY - 20, by: 6.0) {
                let point = window.convertPoint(toScreen: view.convert(CGPoint(x: column, y: y), to: nil))
                if let text = value(of: view.accessibilityHitTest(point) as AnyObject?) { values.insert(text) }
            }
            return values
        }
        func segmentedControl(_ view: NSView) -> NSSegmentedControl? {
            if let picker = view as? NSSegmentedControl, picker.segmentCount == 2 { return picker }
            for child in view.subviews {
                if let result = segmentedControl(child) { return result }
            }
            return nil
        }
        for (index, chat) in [(3, b), (2, a)] {
            let turn = tasks[index]
            let other = tasks[5 - index]
            let id = turn.id.uuidString
            preferences.set(index == 2 ? "Light" : "Dark", forKey: appearanceKey)
            try open(chat)
            try await Task.sleep(for: .milliseconds(450))
            view.layoutSubtreeIfNeeded()
            guard find("attachment-save", in: view) == nil,
                  node("receipt-attachment-" + other.id.uuidString, column: 485) == nil,
                  let expand = node("work-expand-" + id, column: 485),
                  let bounds = expand.accessibilityFrame?(), bounds.height >= 36,
                  expand.accessibilityPerformPress?() == true else {
                throw Failure("Incorrect task or unavailable expansion in \(chat.title)")
            }
            try await Task.sleep(for: .milliseconds(240))
            view.layoutSubtreeIfNeeded()
            guard value(of: node("work-message-" + id, column: 485)) == turn.response,
                  node("work-expand-" + id, column: 485)?.accessibilityPerformPress?() == true else {
                throw Failure("Could not expand and collapse response in \(chat.title)")
            }
            try await Task.sleep(for: .milliseconds(240))
            guard node("receipt-attachment-" + id, column: 485)?.accessibilityPerformPress?() == true else {
                throw Failure("Could not open task document in \(chat.title)")
            }
            try await Task.sleep(for: .milliseconds(450))
            view.layoutSubtreeIfNeeded()
            guard find("attachment-save", in: view)?.isAccessibilityEnabled?() == true,
                  !window.isVisible, !window.isKeyWindow else { throw Failure("Task export unavailable") }
            if index == 2 {
                guard let picker = segmentedControl(view), picker.window === window,
                      picker.selectedSegment == 0, let action = picker.action, let target = picker.target,
                      inspectorValues(column: 1200).contains("25.05") else {
                    throw Failure("Missing first CSV record")
                }
                picker.selectedSegment = 1
                guard picker.sendAction(action, to: target) else { throw Failure("Could not switch CSV record") }
                try await Task.sleep(for: .milliseconds(320))
                view.layoutSubtreeIfNeeded()
                try capture("Work-CSV", view: view, window: window, renderLayers: true)
                let visible = inspectorValues(column: 1200)
                guard visible.contains("44.18"), !visible.contains("25.05") else {
                    throw Failure("Stale CSV record")
                }
            } else {
                try capture("Work-Markdown", view: view, window: window, renderLayers: true)
                let visible = inspectorValues(column: 950)
                guard ["First visit", "Read the handbook.", "Returning", "Check for updates."].allSatisfy(visible.contains) else {
                    throw Failure("Missing Markdown scenario")
                }
            }
            guard let folder = session.receipts.attachmentDirectories[turn.id], let saved = turn.attachments.first,
                  let bytes = try OriginalAttachment(bytes: NativeAttachment(saved: saved, directory: folder).read())
                    .original.regularFileContents, bytes == (try saved.read(from: folder)),
                  session.drafts[chat.id] != nil, session.history.events[chat.id] == nil else {
                throw Failure("Task preview changed its document or demo data")
            }
        }
        print("Two same-Bot task threads passed with expansion, Markdown sections, CSV record change and original bytes.")
    }
}
