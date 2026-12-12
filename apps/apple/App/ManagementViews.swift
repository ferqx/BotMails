import BotMailsCore
import SwiftUI

struct MailManagementSheet<Attachments: View>: View {
    let item: MailManagement
    let demo: DemoSession
    @Binding var appearance: String
    @Binding var replyAlerts: Bool
    @ViewBuilder let attachments: () -> Attachments
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            content
                .managementTitle(item.title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { doneButton }
                }
        }
        #if os(macOS)
        .frame(minWidth: 430, minHeight: 360)
        #endif
    }

    private var doneButton: some View {
        Button("Done", action: onDone)
    }

    @ViewBuilder private var content: some View {
        switch item {
        case .bots: bots
        case .mailboxes: mailboxes
        case .attachments: attachments()
        case .notifications: notifications
        case .appearance: appearanceSettings
        case .language: language
        case .settings: settings
        }
    }

    private var bots: some View {
        List {
            Section {
                ForEach(demo.bots, id: \.id) { bot in
                    NavigationLink {
                        MailBotEditor(demo: demo, bot: bot)
                    } label: {
                        HStack(spacing: 12) {
                            MailBotBadge(names: [bot.name], size: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: bot.name).font(.headline)
                                Text(verbatim: bot.address).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("manage-bot-\(bot.name)")
                }
            }
            Section {
                NavigationLink {
                    MailBotEditor(demo: demo)
                } label: {
                    Label("Add bot", systemImage: "plus")
                }
                .accessibilityIdentifier("manage-bot-add")
            }
        }
        .disabled(!demo.ready || demo.busy)
    }

    private var mailboxes: some View {
        List {
            Section {
                ForEach(DemoSession.sampleMailboxes, id: \.self) { sender in
                    NavigationLink {
                        mailboxDetail(sender)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: sender).font(.headline)
                                Text("Not connected").font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "envelope")
                        }
                    }
                    .accessibilityIdentifier("manage-mailbox-\(sender)")
                }
            } footer: {
                Text("These sample mailboxes are only used in the offline demo.")
            }
        }
    }

    private func mailboxDetail(_ sender: String) -> some View {
        let members = demo.bots.filter { $0.sender == sender }
        return List {
            Section("Sending mailbox") {
                LabeledContent("Email", value: sender)
                LabeledContent("Provider", value: "Not connected")
            }
            Section("Bots using this mailbox") {
                if members.isEmpty {
                    Text("No bots use this mailbox.").foregroundStyle(.secondary)
                }
                ForEach(members, id: \.id) { bot in
                    Label {
                        Text(verbatim: bot.name)
                    } icon: {
                        Image(systemName: "face.smiling")
                    }
                }
            }
        }
        .managementTitle("Mailbox")
        .toolbar { ToolbarItem(placement: .cancellationAction) { doneButton } }
    }

    private var notifications: some View {
        List {
            Section {
                Toggle("Unread indicators", isOn: $replyAlerts)
                    .accessibilityIdentifier("settings-unread-indicators")
            } footer: {
                Text("Show badges for unread replies in BotMails. This does not enable system notifications.")
            }
        }
    }

    private var settings: some View {
        List {
            NavigationLink {
                appearanceSettings.managementTitle("Appearance")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { doneButton } }
            } label: {
                LabeledContent("Appearance", value: appearance)
            }
            .accessibilityIdentifier("settings-appearance")
            NavigationLink {
                notifications.managementTitle("Notifications")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { doneButton } }
            } label: {
                LabeledContent("Notifications", value: replyAlerts ? "On" : "Off")
            }
            LabeledContent("Language", value: "English")
        }
    }

    private var appearanceSettings: some View {
        List {
            ForEach(["System", "Light", "Dark"], id: \.self) { option in
                Button {
                    appearance = option
                } label: {
                    HStack {
                        Text(option)
                        Spacer()
                        if appearance == option { Image(systemName: "checkmark") }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-appearance-\(option)")
                .accessibilityAddTraits(appearance == option ? .isSelected : [])
            }
        }
    }

    private var language: some View {
        List {
            Label("English", systemImage: "checkmark")
        }
    }
}

struct MailBotEditor: View {
    private let demo: DemoSession
    private let bot: Bot?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var address: String
    @State private var sender: String
    @State private var error: String?

    init(demo: DemoSession, bot: Bot? = nil) {
        self.demo = demo
        self.bot = bot
        _name = State(initialValue: bot?.name ?? "")
        _address = State(initialValue: bot?.address ?? "")
        _sender = State(initialValue: bot?.sender ?? "")
    }

    @ViewBuilder var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            fields
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                saveButton
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        #else
        fields
            .managementTitle(bot == nil ? "Add bot" : "Edit bot")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        #endif
    }

    private var fields: some View {
        Form {
            Section("Bot details") {
                TextField("Name", text: $name)
                    .accessibilityIdentifier("bot-edit-name")
                TextField("Bot email", text: $address)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("bot-edit-address")
            }
            Section {
                Picker("Sending mailbox", selection: $sender) {
                    Text("Select mailbox").tag("")
                    ForEach(DemoSession.sampleMailboxes, id: \.self) { address in
                        Text(verbatim: address).tag(address)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("bot-edit-mailbox")
            } footer: {
                Text("Only demo mailboxes are available. This choice applies to new messages. No email is sent.")
            }

            if let error {
                Text(verbatim: error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("bot-edit-error")
            }
        }
        .formStyle(.grouped)
    }

    private var saveButton: some View {
        Button("Save") { save() }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                      address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sender.isEmpty)
            .accessibilityIdentifier("bot-edit-save")
    }

    private func save() {
        do {
            try demo.saveBot(id: bot?.id, name: name, address: address, sender: sender)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension View {
    func managementTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}
