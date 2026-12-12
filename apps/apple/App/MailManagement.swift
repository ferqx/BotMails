import SwiftUI

enum MailManagement: String, Identifiable {
    case bots, mailboxes, attachments, notifications, appearance, language, settings

    static let tiles: [Self] = [.bots, .mailboxes, .attachments, .notifications]
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .bots: "Bots"
        case .mailboxes: "Mailboxes"
        case .attachments: "Attachments"
        case .notifications: "Notifications"
        case .appearance: "Appearance"
        case .language: "Language"
        case .settings: "Settings"
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .bots: "Your assistants"
        case .mailboxes: "Sending addresses"
        case .attachments: "Files from replies"
        case .notifications: "Unread badges"
        default: ""
        }
    }

    var symbol: String {
        switch self {
        case .bots: "face.smiling"
        case .mailboxes: "envelope"
        case .attachments: "doc.text"
        case .notifications: "bell"
        case .appearance, .settings: "slider.horizontal.3"
        case .language: "globe"
        }
    }

    var tint: Color {
        switch self {
        case .bots: Color(red: 0.47, green: 0.32, blue: 0.58)
        case .mailboxes: Color(red: 0.29, green: 0.44, blue: 0.27)
        case .attachments: Color(red: 0.65, green: 0.35, blue: 0.12)
        case .notifications: Color(red: 0.29, green: 0.46, blue: 0.63)
        default: .secondary
        }
    }
}

struct MailDocument: Identifiable {
    let name: String
    let body: String

    var id: String { name }

    static let releaseNotes = Self(name: "Release notes.md", body: """
        # Release notes

        - Added pinned chats and unread indicators.
        - Added a standalone preview for local Markdown attachments.

        ## Before publishing

        - Add an upgrade note.
        - Clarify which changes require a restart.
        """)
}
