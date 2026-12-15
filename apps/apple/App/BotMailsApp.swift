import Foundation
import BotMailsCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct BotMailsApp: App {
    @State private var demo = DemoSession(
        receiptDirectory: ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"] != nil ? nil :
            URL.applicationSupportDirectory.appendingPathComponent("BotMails")
                .appendingPathComponent(ConversationReceipt.directory),
        gmail: {
            #if os(iOS)
            #if DEBUG
            if IOSGoogleMailbox.simulateMail { return PhoneMailFixture.transport }
            #endif
            if !IOSGoogleMailbox.fixture { return GmailTransport(tokens: IOSGmailTokens()) }
            #endif
            return nil
        },
        googleAddresses: {
            #if os(macOS)
            try MacGoogleAuthorization.authorizedMailboxes()
            #else
            try IOSGoogleMailbox.addresses()
            #endif
        }
    )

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
                .task {
                    await demo.load()
                    #if DEBUG && os(iOS)
                    if IOSGoogleMailbox.simulateMail, !demo.conversations.contains(where: { $0.title == "Test inbox" }),
                       let bot = try? demo.saveBot(id: nil, name: "Test Bot", address: "bot@example.test",
                                                  sender: "linked@example.test") {
                        _ = demo.createConversation(title: "Test inbox", botIDs: [bot.id])
                    }
                    #endif
                }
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
