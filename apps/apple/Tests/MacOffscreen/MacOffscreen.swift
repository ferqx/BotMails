import AppKit
import BotMailsCore
import SwiftUI

/// Exercises the actual SwiftUI views without launching the desktop app. All
/// accessibility actions target elements owned by the unshown hosting view.
@main @MainActor
struct MacOffscreen {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    static func main() async {
        do {
            let application = NSApplication.shared
            if application.activationPolicy() != .prohibited {
                application.setActivationPolicy(.prohibited)
            }
            guard application.activationPolicy() == .prohibited else {
                throw Failure("Could not disable foreground activation")
            }
            let profile = UUID().uuidString
            setenv("BOTMAILS_UI_TEST_PROFILE", profile, 1)
            let suite = "BotMailsUITests." + profile
            guard let preferences = UserDefaults(suiteName: suite) else { throw Failure("Missing test preferences") }
            defer { preferences.removePersistentDomain(forName: suite) }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(profile)
            defer { try? FileManager.default.removeItem(at: directory) }
            let demo = DemoSession(file: directory.appendingPathComponent("journal.json"))
            await demo.load()
            guard demo.ready, demo.error == nil else { throw Failure("Could not load offline fixtures") }
            let destination = ProcessInfo.processInfo.environment["BOTMAILS_OFFSCREEN_OUTPUT"] ?? "DerivedData/MacOffscreen"
            let output = URL(fileURLWithPath: destination, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let checks = MacOffscreen(demo: demo, preferences: preferences, output: output)
            try await checks.check("Home", chat: nil)
            try await checks.check("Conversation", chat: 0)
            try await checks.check("Dark", chat: 0, dark: true)
            try await checks.check("Opaque", chat: 0, opaque: true)
            try await checks.check("Wide", width: 1476, chat: 0)
            try await checks.check("Narrow", width: 820, height: 520, chat: 1, dark: true, opaque: true)
            try await checks.check("Empty", width: 900, height: 560, chat: 2)
            try await checks.checkSheets()
            try await checks.checkSettingsAppearance()
            try await checks.checkMailboxBinding(file: directory.appendingPathComponent("binding/journal.json"))
            try await checks.checkReceiptChats(in: directory.appendingPathComponent("receipts"))
            print("Passed macOS offscreen checks. Captures saved to \(output.path)")
        } catch {
            print("macOS offscreen check failed. \(error)")
            exit(1)
        }
    }

    let demo: DemoSession
    let preferences: UserDefaults
    let output: URL

    private func checkSheets() async throws {
        guard MacGoogleAuthorization.isFixture else { throw Failure("Missing isolated profile") }
        for dark in [false, true] {
            let suffix = dark ? "-Dark" : ""
            try await checkControls("NewChat" + suffix, dark: dark, ids: ["cancel-chat": 36, "create-chat": 28]) {
                MacChatCreationSheet(demo: demo, isGroup: true) { _ in }
            }
            let ids: [String: CGFloat] = ["mac-add-mailbox-close": 36, "mac-mailbox-provider-google": 36]
            try await checkControls("AddMailbox" + suffix, dark: dark, ids: ids) {
                MacMailboxSetupSheet()
            }
        }
        try await checkControls("Preview", ids: ["attachment-save": 36]) {
            NativeAttachmentPreview(document: .releaseNotes).frame(width: 330, height: 480)
        }
    }

    private func checkControls<Content: View>(_ name: String, dark: Bool = false, ids: [String: CGFloat],
                                             @ViewBuilder content: () -> Content) async throws {
        let root = content()
            .environment(\.accessibilityEnabled, true)
            .environment(\.mailOpaqueControls, true)
            .environment(\.colorScheme, dark ? .dark : .light)
            .defaultAppStorage(preferences)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        defer { window.contentView = nil }
        try await Task.sleep(for: .milliseconds(150))
        view.layoutSubtreeIfNeeded()
        try capture(name, view: view, window: window)
        for (id, minimum) in ids {
            guard let frame = find(id, in: view)?.accessibilityFrame?(),
                  min(frame.height, frame.width) >= minimum else {
                throw Failure("Missing or undersized \(id) in \(name)")
            }
            print(id, frame.size)
        }
    }

    func capture(_ name: String, view: NSView, window: NSWindow, group: CGRect? = nil, renderLayers: Bool = false) throws {
        guard !window.isVisible, !window.isKeyWindow, window.contentView === view else {
            throw Failure("Expected an unshown test window")
        }
        #if compiler(>=6.2)
        if #available(macOS 26, *), group != nil || renderLayers,
           try captureGlass(name, group: group, view: view, window: window) {
            return
        }
        #endif
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw Failure("Invalid offscreen window for \(name)")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw Failure("Could not capture \(name)")
        }
        try data.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
    }

    private func check(_ name: String, width: CGFloat = 1236, height: CGFloat = 704,
                       chat: Int?, dark: Bool = false, opaque: Bool = false) async throws {
        preferences.set(dark ? "Dark" : "Light", forKey: "botmails.appearance")
        defer { preferences.removeObject(forKey: "botmails.appearance") }
        let selected = chat.map { demo.conversations[$0].id }
        let root = ConversationsView(demo: demo, initialSelection: selected)
            .defaultAppStorage(preferences)
            .environment(\.accessibilityEnabled, true)
            .environment(\.mailOpaqueControls, opaque)
            .environment(\.scenePhase, .active)
        let view = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.wantsLayer = true
        defer { window.contentView = nil }

        func element(_ id: String, present: Bool = true) async throws -> AnyObject? {
            for _ in 0..<50 {
                try await Task.sleep(for: .milliseconds(30))
                view.layoutSubtreeIfNeeded()
                let match = find(id, in: view)
                if (match != nil) == present { return match }
            }
            throw Failure("\(name) expected \(id) to be \(present ? "present" : "absent")")
        }

        func press(_ id: String) async throws {
            guard let target = try await element(id), target.accessibilityPerformPress?() == true else {
                throw Failure("Could not activate \(id)")
            }
        }

        _ = try await element("mac-open-settings")
        guard view.bounds.size == CGSize(width: width, height: height) else {
            throw Failure("Unexpected size for \(name)")
        }
        guard let selected else {
            try capture(name, view: view, window: window)
            return
        }
        func checkHeader() async throws -> CGRect {
            guard let heading = try await element("mac-conversation-header")?.accessibilityFrame?(),
                  let details = try await element("mac-chat-details")?.accessibilityFrame?(),
                  let search = try await element("conversation-search")?.accessibilityFrame?(),
                  let menu = try await element("conversation-actions")?.accessibilityFrame?() else {
                throw Failure("Missing \(name) chat header")
            }
            let target = CGSize(width: 36, height: 36)
            guard heading.width > 40, heading.maxX <= details.minX,
                  [details, search, menu].allSatisfy({ $0.size == target && $0.midY == search.midY }),
                  search.minX - details.maxX == 6, search.maxX == menu.minX else {
                throw Failure("Invalid \(name) chat header \(heading), \(details), \(search), \(menu)")
            }
            return search.union(menu)
        }
        let original = try await checkHeader()
        try capture(name, view: view, window: window, group: opaque ? nil : original)
        if name == "Conversation" { print("Search and More", original.size) }
        for id in ["mac-create-menu", "composer-attach", "send-message", "chat-filter-menu"] {
            guard let target = try await element(id), let rect = target.accessibilityFrame?() else {
                throw Failure("Missing \(id) bounds")
            }
            if name == "Conversation" { print(id, rect.size) }
            let minimum: CGFloat = id == "chat-filter-menu" ? 32 : 36
            guard rect.width >= minimum, rect.height >= minimum else {
                throw Failure("\(id) too small at \(rect.size)")
            }
        }
        let draft = "Draft for \(name)"
        demo.editDraft(draft, in: selected)
        try await press("mac-chat-details")
        guard let close = try await element("mac-chat-details-close")?.accessibilityFrame?(),
              min(close.width, close.height) >= 32 else { throw Failure("Inspector close button too small") }
        let shifted = try await checkHeader()
        try capture(name + "-Details", view: view, window: window, group: opaque ? nil : shifted)
        guard shifted.maxX < original.minX else {
            throw Failure("Toolbar did not move with the inspector")
        }
        try await press("mac-chat-details-close")
        _ = try await element("mac-chat-details-close", present: false)
        guard try await checkHeader() == original else {
            throw Failure("Toolbar did not return to its original frame")
        }
        guard demo.drafts[selected]?.body == draft else { throw Failure("Inspector lost \(name) draft") }
        demo.editDraft("", in: selected)
        if name == "Empty" {
            let initialFrame = try await element("send-message")?.accessibilityFrame?()
            demo.editDraft("Offline submission", in: selected)
            guard let send = try await element("send-message"),
                  let bounds = send.accessibilityFrame?(), bounds == initialFrame else {
                throw Failure("Enabling the glass send action changed its target")
            }
            try await press("send-message")
            for _ in 0..<50 where demo.busy || demo.drafts[selected] != nil {
                try await Task.sleep(for: .milliseconds(30))
            }
            guard demo.history.events[selected]?.count == 1, demo.drafts[selected] == nil else {
                throw Failure("Send control did not commit exactly once")
            }
            try capture(name + "-Sent", view: view, window: window, group: original)
        }
    }

    func find(_ id: String, in node: AnyObject) -> AnyObject? {
        if node.accessibilityIdentifier?() == id { return node }
        for child in node.accessibilityChildren?() ?? [] {
            if let found = find(id, in: child as AnyObject) { return found }
        }
        return nil
    }
}
