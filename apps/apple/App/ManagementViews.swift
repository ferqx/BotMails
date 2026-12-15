import BotMailsCore
import SwiftUI

struct MailManagementSheet<Attachments: View>: View {
    let item: MailManagement
    let demo: DemoSession
    @Binding var appearance: MailAppearance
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
                ForEach(demo.mailboxes.listedAddresses(for: demo.bots), id: \.self) { sender in
                    let names = demo.bots.filter { $0.sender == sender }.map(\.name)
                    let summary = names.isEmpty ? "No bots use this mailbox." : names.formatted()
                    NavigationLink {
                        mailboxDetail(sender)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: sender).font(.headline)
                                Text(verbatim: summary)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.primary.opacity(0.78))
                                    .lineLimit(2)
                            }
                        } icon: {
                            Image(systemName: "envelope")
                        }
                    }
                    .accessibilityLabel(Text(verbatim: "\(sender), \(summary)"))
                    .accessibilityIdentifier("manage-mailbox-\(sender)")
                }
            } header: {
                Text("Sender accounts")
            } footer: {
                Text("Google accounts stay on this device. Demo mailboxes simulate messages locally.")
                    .foregroundStyle(Color.primary.opacity(0.78))
            }
            #if os(iOS)
            Section {
                NavigationLink("Add Google mailbox") { IOSGoogleSetup(demo: demo) }
                    .accessibilityIdentifier("manage-mailbox-add")
                if demo.mailboxes.readFailed { MailboxReadError { demo.refreshMailboxes() } }
            }
            #endif
        }
        .onAppear { demo.refreshMailboxes() }
    }

    private func mailboxDetail(_ sender: String) -> some View {
        let members = demo.bots.filter { $0.sender == sender }
        return List {
            Section("Sending mailbox") {
                LabeledContent("Email", value: sender)
                LabeledContent("Provider", value: SendingMailboxes.demo.contains(sender) ? "Local demo" : (demo.mailboxes.google.contains(sender) ? "Google" : "Unavailable"))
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
                HStack {
                    Button { replyAlerts.toggle() } label: {
                        Text("Unread indicators")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    Toggle("Unread indicators", isOn: $replyAlerts)
                        .labelsHidden()
                        .accessibilityIdentifier("settings-unread-indicators")
                }
            } header: {
                Text("In-app notifications")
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
                LabeledContent("Appearance", value: appearance.rawValue)
            }
            .accessibilityIdentifier("settings-appearance")
            NavigationLink {
                notifications.managementTitle("Notifications")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { doneButton } }
            } label: {
                LabeledContent("Notifications", value: replyAlerts ? "On" : "Off")
            }
            .accessibilityLabel("Notifications")
            .accessibilityValue(replyAlerts ? "On" : "Off")
            .accessibilityIdentifier("settings-notifications")
            LabeledContent("Language", value: "English")
        }
    }

    private var appearanceSettings: some View {
        List {
            ForEach(MailAppearance.allCases, id: \.self) { option in
                Button {
                    appearance = option
                } label: {
                    HStack {
                        Text(option.rawValue)
                        Spacer()
                        if appearance == option { Image(systemName: "checkmark") }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-appearance-\(option.rawValue)")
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
    @Environment(\.colorSchemeContrast) private var contrast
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
            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("bot-edit-cancel")
                Spacer()
                saveButton
                    .buttonStyle(.borderedProminent)
                    .tint(MailStyle.confirmation)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .overlay {
                Text(bot == nil ? "Add bot" : "Edit bot")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            Divider()
            fields
            if demo.mailboxes.readFailed {
                MailboxReadError(retry: reload)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            if let error {
                validationMessage(error)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
        }
        .frame(minWidth: 440, idealWidth: 480, minHeight: 292)
        .background(MailSurface.canvas)
        .onAppear { demo.refreshMailboxes() }
        #else
        fields
            .onAppear { demo.refreshMailboxes() }
            .managementTitle(bot == nil ? "Add bot" : "Edit bot")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        #endif
    }

    private var fields: some View {
        Form {
            #if os(macOS)
            Section {
                nameField
                addressField
            }
            #else
            Section { nameField } header: { fieldLabel("Name") }
            Section { addressField } header: { fieldLabel("Bot email") }
            #endif
            Section {
                #if os(macOS)
                LabeledContent("Sending mailbox") {
                    MacSendingMailboxPicker(mailboxes: demo.mailboxes, selection: $sender)
                        .frame(width: 248)
                }
                #else
                mailboxMenu
                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                #endif
            } header: {
                #if os(iOS)
                fieldLabel("Sending mailbox")
                #endif
            } footer: {
                VStack(alignment: .leading, spacing: 3) { mailboxGuidance }
                    .foregroundStyle(Color.primary.opacity(contrast == .increased ? 1 : 0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }

            #if os(iOS)
            if demo.mailboxes.readFailed { MailboxReadError(retry: reload) }
            if let error { validationMessage(error) }
            #endif
        }
        .formStyle(.grouped)
        .onChange(of: sender) { _, _ in error = nil }
    }

    #if os(iOS)
    private var mailboxMenu: some View {
        let label = sender.isEmpty ? Text("Select mailbox") : Text(verbatim: sender)
        return Menu {
            Picker("Sending mailbox", selection: $sender) {
                Text("Select mailbox").tag("")
                if !sender.isEmpty && !demo.mailboxes.includes(sender) {
                    Text(verbatim: sender).tag(sender).disabled(true)
                }
                if !demo.mailboxes.google.isEmpty {
                    Section("Google") {
                        ForEach(demo.mailboxes.google, id: \.self) { Text(verbatim: $0).tag($0) }
                    }
                }
                Section("Local demo") {
                    ForEach(SendingMailboxes.demo, id: \.self) { Text(verbatim: $0).tag($0) }
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack {
                label.lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sending mailbox")
        .accessibilityValue(label)
        .accessibilityIdentifier("bot-edit-mailbox")
    }

    private func fieldLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(Color.primary.opacity(contrast == .increased ? 1 : 0.78))
    }
    #endif

    @ViewBuilder private var mailboxGuidance: some View {
        if !sender.isEmpty && !demo.mailboxes.includes(sender) {
            if demo.mailboxes.readFailed {
                Text("Can’t verify \(sender) right now. Your changes haven’t been saved.")
            } else {
                Text("\(sender) is unavailable. Your saved mailbox won’t change unless you choose another and save.")
            }
        } else {
            if demo.mailboxes.google.contains(sender) {
                #if os(iOS)
                Text("Use a real Bot email address. You’ll confirm the recipients before sending. Mixed demo and Google chats keep drafts only.")
                #else
                Text("Chats with this bot save drafts only. This preview can’t send or sync Google mail.")
                #endif
            } else if !demo.mailboxes.google.isEmpty {
                Text("Choose your address under Google. Demo mailboxes simulate messages locally.")
            } else {
                Text("Demo mailboxes simulate messages locally. No email is sent.")
            }
            if bot != nil {
                Text("Earlier deliveries keep their original mailbox.")
            }
        }
    }

    private var nameField: some View {
        TextField("Name", text: $name, prompt: Text("Bot name"))
            .accessibilityIdentifier("bot-edit-name")
    }

    private var addressField: some View {
        TextField("Bot email", text: $address, prompt: Text(verbatim: "bot@example.test"))
            #if os(iOS)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
            .accessibilityIdentifier("bot-edit-address")
    }

    private func validationMessage(_ message: String) -> some View {
        Text(verbatim: message)
            .font(.callout)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("bot-edit-error")
    }

    private var saveButton: some View {
        Button("Save") { save() }
            .disabled(!demo.ready || demo.busy || !demo.mailboxes.includes(sender) ||
                      name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                      address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("bot-edit-save")
    }

    private func reload() {
        error = nil
        demo.refreshMailboxes()
    }

    private func save() {
        do {
            try demo.saveBot(id: bot?.id, name: name, address: address, sender: sender)
            dismiss()
        } catch BotEditError.accountRead, BotEditError.unauthorized {
            // The refreshed account list already shows the reason beside the picker.
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct MailboxReadError: View {
    let retry: () -> Void

    var body: some View {
        HStack {
            Text("Couldn’t load Google accounts. Check Keychain access.")
                .font(.callout)
            Spacer()
            Button("Retry", action: retry)
                .controlSize(.large)
                .accessibilityIdentifier("reload-google-mailboxes")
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
