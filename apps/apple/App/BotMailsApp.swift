import Foundation
import BotMailsCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct BotMailsApp: App {
    #if os(macOS)
    @State private var demo = DemoSession(
        receiptDirectory: MacGoogleAuthorization.isFixture ? nil :
            URL.applicationSupportDirectory.appendingPathComponent("BotMails")
                .appendingPathComponent(ConversationReceipt.directory),
        googleAddresses: MacGoogleAuthorization.authorizedMailboxes
    )
    #else
    @State private var demo = DemoSession()
    #endif

    private let preferences: UserDefaults = {
        guard let profile = ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"],
              let id = UUID(uuidString: profile),
              let suite = UserDefaults(suiteName: "BotMailsUITests.\(id.uuidString)")
        else { return .standard }
        return suite
    }()

    #if os(macOS)
    private var designWindowSize: CGSize {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1236, height: 704)
        let width = min(1236, screen.width, screen.height * 1236 / 704)
        return CGSize(width: width, height: width * 704 / 1236)
    }
    #endif

    var body: some Scene {
        WindowGroup {
            ConversationsView(demo: demo)
                .defaultAppStorage(preferences)
                #if DEBUG
                .modifier(FixtureDisplay())
                #endif
                .task { await demo.load() }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: designWindowSize.width, height: designWindowSize.height)
        #endif
    }
}

#if DEBUG
private struct FixtureDisplay: ViewModifier {
    private let environment = ProcessInfo.processInfo.environment

    @ViewBuilder func body(content: Content) -> some View {
        if UUID(uuidString: environment["BOTMAILS_UI_TEST_PROFILE"] ?? "") != nil,
           environment["BOTMAILS_UI_TEST_ACCESSIBILITY"] == "1" {
            content.dynamicTypeSize(.accessibility1)
                .environment(\.mailOpaqueControls, true)
        } else {
            content
        }
    }
}
#endif
