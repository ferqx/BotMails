#if os(macOS)
import BotMailsCore
import SwiftUI
import UniformTypeIdentifiers

enum MacQuickSheet: String, Identifiable {
    case directChat, groupChat, bot, mailbox

    var id: Self { self }
}

struct MacMailboxSetupSheet: View {
    var onAuthorized: (String) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var selected: MailboxProvider?
    @State private var importingClient = false
    @State private var clientImported = false
    @State private var task: Task<Void, Never>?
    @State private var status: String?
    @State private var authorizedEmail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Add mailbox")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    MailActionIcon(symbol: "xmark")
                }
                .modifier(MailGlassActions())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("mac-add-mailbox-close")
            }
            .padding(.horizontal, 20)
            .frame(height: 58)
            Divider()
            if selected == .google && !MacGoogleAuthorization.isFixture {
                googleSetup
            } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Choose an email provider")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                VStack(spacing: 0) {
                    ForEach(MailboxProvider.allCases) { provider in
                        if provider != .google { Divider().padding(.leading, 39) }
                        Button { selected = provider } label: {
                            HStack(spacing: 11) {
                                Image(systemName: provider.symbol)
                                    .frame(width: 18)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                                Text(provider.title)
                                Spacer()
                                if selected == provider {
                                    Image(systemName: "checkmark").foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                } else {
                                    Image(systemName: "chevron.right").font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 39)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == provider ? .isSelected : [])
                        .accessibilityIdentifier("mac-mailbox-provider-\(provider.rawValue)")
                    }
                }
                .background(MailSurface.chrome, in: RoundedRectangle(cornerRadius: 11))

                Text(selected == nil
                     ? (MacGoogleAuthorization.isFixture ? "Mailbox sign-in is not available in this preview." : "Google sign-in only. Chats stay local and no mail is sent or synced.")
                     : "Sign-in for this provider is not available in this preview. No mailbox was added.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("mac-add-mailbox-unavailable")
            }
            .padding(18)
            }
        }
        .frame(width: 420)
        .background(MailSurface.canvas)
        .onDisappear { task?.cancel() }
        .fileImporter(isPresented: $importingClient, allowedContentTypes: [.json]) { result in
            do {
                try MacGoogleAuthorization.importClient(result.get())
                clientImported = true
                status = nil
            } catch let error as CocoaError where error.code == .userCancelled {
                return
            } catch {
                status = message(for: error)
            }
        }
    }

    private var googleSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("All providers", systemImage: "chevron.left") {
                task?.cancel()
                selected = nil
                authorizedEmail = nil
                status = nil
            }
            .buttonStyle(.bordered)
            .disabled(task != nil)
            Text("Authorize Google").font(.headline)
            if let authorizedEmail {
                Text(verbatim: authorizedEmail).font(.subheadline.weight(.semibold))
                Text("Select this address in Bots → Sending mailbox. Google sending and sync are unavailable in this preview.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("BotMails requests read and send access. You can assign the verified address to a bot. This preview does not send or sync email.")
                    .font(.subheadline)
                Text("Import the Desktop app OAuth client JSON from your Google Cloud project.")
                    .font(.caption).foregroundStyle(.secondary)
                Button(clientImported ? "OAuth client imported" : "Import OAuth client") {
                    importingClient = true
                }
                .disabled(task != nil || clientImported)
                if task != nil {
                    Label("Waiting for Google…", systemImage: "clock")
                    Button("Cancel authorization") {
                        task?.cancel()
                    }
                } else {
                    Button("Continue with Google", action: startGoogleAuthorization)
                        .disabled(!clientImported)
                }
            }
            if let status {
                Text(verbatim: status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .controlSize(.large)
        .padding(18)
        .onAppear {
            do { clientImported = try MacGoogleAuthorization.importedClient() != nil }
            catch { status = message(for: error) }
        }
    }

    private func startGoogleAuthorization() {
        guard task == nil else { return }
        status = nil
        task = Task { @MainActor in
            defer { task = nil }
            do {
                let address = try await MacGoogleAuthorization.authorize()
                authorizedEmail = address
                onAuthorized(address)
            } catch is CancellationError {
                status = "Authorization canceled. No mailbox was added."
            } catch {
                status = message(for: error)
            }
        }
    }

    private func message(for error: Error) -> String {
        switch error {
        case GmailAuthorization.Failure.invalidClient:
            return "Choose a Google Desktop app OAuth client JSON."
        case GmailAuthorization.Failure.insufficientScope:
            return "Google did not grant both Gmail permissions. Please try again."
        case GmailAuthorization.Failure.reauthorize:
            return "Google did not provide a renewable authorization. Please try again."
        case MacOAuthError.denied:
            return "Google authorization was not completed."
        case MacOAuthError.timeout:
            return "Google authorization timed out. Please try again."
        case MacOAuthError.keychain:
            return "BotMails could not store the Google authorization in Keychain."
        case MacOAuthError.interactionRequired:
            return "Allow BotMails to access its Google authorization in Keychain, then try again."
        case MacOAuthError.keychainRead:
            return "BotMails couldn’t read its Google authorization. Check Keychain access and try again."
        case MacOAuthError.clientInUse:
            return "This Mac already has a different authorized Google OAuth client."
        default:
            return "Google authorization could not be completed. No mailbox was added."
        }
    }
}

private enum MailboxProvider: String, CaseIterable, Identifiable {
    case google, icloud, outlook, microsoft365, yahoo, other

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .google: "Google"
        case .icloud: "iCloud"
        case .outlook: "Outlook / Hotmail / Live"
        case .microsoft365: "Microsoft 365"
        case .yahoo: "Yahoo"
        case .other: "Other (IMAP)"
        }
    }

    var symbol: String {
        switch self {
        case .google: "g.circle"
        case .icloud: "icloud"
        case .outlook: "envelope"
        case .microsoft365: "square.grid.2x2"
        case .yahoo: "y.circle"
        case .other: "server.rack"
        }
    }
}
#endif
