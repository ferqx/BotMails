import Foundation
import BotMailsCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct BotMailsApp: App {
    @State private var demo = DemoSession()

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
                .task { await demo.load() }
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: designWindowSize.width, height: designWindowSize.height)
        #endif
    }
}
