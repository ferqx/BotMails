#if os(macOS)
import BotMailsCore
import SwiftUI

enum MacManagementCategory: String, CaseIterable, Identifiable {
    case mailboxes, bots

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .mailboxes: "Mailboxes"
        case .bots: "Bots"
        }
    }
}

struct MacManagementPane: View {
    let selectedCategory: MacManagementCategory
    let demo: DemoSession
    let canvas: Color
    let chrome: Color
    @State private var mailbox = "work@botmails.test"
    @State private var selectedBot: UUID?
    @State private var authorizedGoogle: [String] = []
    @State private var sheet: ManagementSheet?

    private var mailboxSelection: Binding<String?> {
        Binding(get: { mailbox }, set: { if let value = $0 { mailbox = value } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(selectedCategory.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                categoryActions
            }
            Group {
                switch selectedCategory {
                case .mailboxes: mailboxes
                case .bots: bots
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(chrome, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(canvas)
        .task { refreshGoogleAccounts() }
        .sheet(item: $sheet, onDismiss: refreshGoogleAccounts) { item in
            switch item {
            case .bot(let bot):
                MailBotEditor(demo: demo, bot: bot)
                    .frame(minWidth: 380, minHeight: 260)
            case .mailbox:
                MacMailboxSetupSheet(canvas: canvas, chrome: chrome)
            }
        }
    }

    @ViewBuilder private var categoryActions: some View {
        switch selectedCategory {
        case .mailboxes:
            Button("Add mailbox", systemImage: "plus") { sheet = .mailbox }
                .accessibilityIdentifier("manage-mailbox-add")
        case .bots:
            Button {
                guard let bot = demo.bots.first(where: { $0.id == selectedBot }) else { return }
                sheet = .bot(bot)
            } label: {
                Label("Edit bot", systemImage: "pencil")
            }
            .disabled(selectedBot == nil || !demo.ready || demo.busy)
            .accessibilityIdentifier("manage-bot-edit")

            Button {
                sheet = .bot(nil)
            } label: {
                Label("Add bot", systemImage: "plus")
            }
            .disabled(!demo.ready || demo.busy)
            .accessibilityIdentifier("manage-bot-add")
        }
    }

    private var mailboxes: some View {
        VSplitView {
            List(DemoSession.sampleMailboxes + authorizedGoogle, id: \.self, selection: mailboxSelection) { address in
                let isGoogle = authorizedGoogle.contains(address)
                HStack(spacing: 8) {
                    Label(address, systemImage: "envelope")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(isGoogle ? "Google · Authorized only" : "Local demo")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .layoutPriority(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("manage-mailbox-\(address)")
                .tag(address)
            }
            .listStyle(.inset)
            .frame(minHeight: 90, idealHeight: 110)

            Form {
                Section("Account") {
                    LabeledContent("Email", value: mailbox)
                    if authorizedGoogle.contains(mailbox) {
                        LabeledContent("Provider", value: "Google")
                        Text("Authorized only. This account cannot send, sync, or be assigned to a bot yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Provider", value: "Not connected")
                        Text("This mailbox is only used in the offline demo.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Bots using this mailbox") {
                    let members = demo.bots.filter { $0.sender == mailbox }
                    if members.isEmpty {
                        Text("No bots use this mailbox.").foregroundStyle(.secondary)
                    }
                    ForEach(members) { bot in
                        LabeledContent(bot.name, value: bot.address)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 160)
        }
    }

    private func refreshGoogleAccounts() {
        authorizedGoogle = (try? MacGoogleAuthorization.authorizedMailboxes()) ?? []
    }

    private var bots: some View {
        Table(demo.bots, selection: $selectedBot) {
            TableColumn("Bot") { bot in
                Text(verbatim: bot.name)
                    .accessibilityIdentifier("manage-bot-\(bot.name)")
            }
            .width(min: 86, ideal: 110)
            TableColumn("Email", value: \.address).width(min: 135, ideal: 182)
            TableColumn("Sending mailbox", value: \.sender).width(min: 135, ideal: 184)
        }
        .tableStyle(.inset)
    }

}

private enum ManagementSheet: Identifiable {
    case bot(Bot?), mailbox

    var id: String {
        switch self {
        case .bot(let bot): bot?.id.uuidString ?? "add-bot"
        case .mailbox: "add-mailbox"
        }
    }
}
#endif
