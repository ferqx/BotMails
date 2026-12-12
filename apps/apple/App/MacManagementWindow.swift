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
    let appearance: MailAppearance
    @State private var selectedMailbox: String?
    @State private var selectedBot: UUID?
    @State private var sheet: ManagementSheet?

    private var mailbox: String {
        if let selectedMailbox, demo.mailboxes.listedAddresses(for: demo.bots).contains(selectedMailbox) {
            return selectedMailbox
        }
        return demo.mailboxes.google.first ?? "work@botmails.test"
    }

    private var mailboxSelection: Binding<String?> {
        Binding(get: { mailbox }, set: { if let value = $0 { selectedMailbox = value } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(selectedCategory.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                categoryActions
                    .controlSize(.large)
            }
            if demo.mailboxes.readFailed {
                MailboxReadError(retry: demo.refreshMailboxes)
            }
            Group {
                switch selectedCategory {
                case .mailboxes: mailboxes
                case .bots: bots
                }
            }
            .frame(maxWidth: .infinity, maxHeight: selectedCategory == .bots
                   ? max(132, CGFloat(demo.bots.count) * 40 + 48) : .infinity)
            .background(MailSurface.chrome, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            if selectedCategory == .bots {
                Text("Select a bot, then choose Edit bot to change its sending mailbox.")
                    .font(.callout)
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .padding(.horizontal, 4)
                Spacer(minLength: 0)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MailSurface.canvas)
        .task(id: selectedCategory) { demo.refreshMailboxes() }
        .sheet(item: $sheet) { item in
            switch item {
            case .bot(let bot):
                MailBotEditor(demo: demo, bot: bot)
                    .mailAppearance(appearance)
            case .mailbox:
                MacMailboxSetupSheet { address in
                    demo.refreshMailboxes()
                    selectedMailbox = address
                }
                .mailAppearance(appearance)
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
        let addresses = demo.mailboxes.listedAddresses(for: demo.bots)
        return VSplitView {
            List(addresses, id: \.self, selection: mailboxSelection) { address in
                HStack(spacing: 8) {
                    Label(address, systemImage: "envelope")
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(mailboxStatus(address))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .layoutPriority(1)
                }
                .frame(minHeight: 26)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("\(address), \(Text(mailboxStatus(address))). \(membership(for: address))"))
                .accessibilityIdentifier("manage-mailbox-\(address)")
                .tag(address)
            }
            .listStyle(.inset)
            .frame(minHeight: 88, maxHeight: max(88, CGFloat(addresses.count) * 34 + 20))

            Form {
                Section("Account") {
                    LabeledContent("Email", value: mailbox)
                    if demo.mailboxes.google.contains(mailbox) {
                        LabeledContent("Provider", value: "Google")
                        Text("Choose this address in Bots → Sending mailbox. Drafts only.")
                            .foregroundStyle(Color.primary.opacity(0.78))
                    } else if SendingMailboxes.demo.contains(mailbox) {
                        LabeledContent("Provider", value: "Not connected")
                        Text("This mailbox is only used in the offline demo.")
                            .foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Provider", value: "Google")
                        Text("This account is unavailable. Reconnect it using Add mailbox. Existing bindings are preserved.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Bots using this mailbox") {
                    let members = bots(using: mailbox)
                    if members.isEmpty {
                        Text("No bots use this mailbox.").foregroundStyle(.secondary)
                    }
                    ForEach(members) { bot in
                        LabeledContent(bot.name, value: bot.address)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("mailbox-bot-\(bot.name)")
                    }
                }
            }
            .formStyle(.grouped)
            .frame(minHeight: 160)
        }
    }

    private func mailboxStatus(_ address: String) -> LocalizedStringKey {
        if SendingMailboxes.demo.contains(address) { return "Local demo" }
        return demo.mailboxes.google.contains(address) ? "Google · Authorized" : "Google · Unavailable"
    }

    private func bots(using address: String) -> [Bot] {
        demo.bots.filter { $0.sender == address }
    }

    private func membership(for address: String) -> Text {
        let names = bots(using: address).map(\.name)
        return names.isEmpty ? Text("No bots use this mailbox.") : Text("Used by \(names.formatted())")
    }

    private var bots: some View {
        Table(demo.bots, selection: $selectedBot) {
            TableColumn("Bot") { bot in
                Text(verbatim: bot.name)
                    .frame(minHeight: 32)
                    .accessibilityIdentifier("manage-bot-\(bot.name)")
            }
            .width(min: 86, ideal: 110)
            TableColumn("Bot email", value: \.address).width(min: 135, ideal: 182)
            TableColumn("Sending mailbox") { bot in
                HStack(spacing: 4) {
                    if !demo.mailboxes.includes(bot.sender) {
                        Image(systemName: "exclamationmark.triangle")
                            .accessibilityLabel("Mailbox unavailable")
                    }
                    Text(verbatim: bot.sender).lineLimit(1).truncationMode(.middle)
                }
                .help(bot.sender)
            }
            .width(min: 135, ideal: 184)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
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
