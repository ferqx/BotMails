#if os(macOS)
import BotMailsCore
import SwiftUI

struct MacChatCreationSheet: View {
    let demo: DemoSession
    let isGroup: Bool
    let onCreate: (Conversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: Set<UUID> = []
    @State private var groupName = ""
    @State private var saveError: String?

    private var selected: [Bot] {
        demo.bots.filter { selectedIDs.contains($0.id) }
    }

    private var canCreate: Bool {
        demo.ready && !demo.busy && (isGroup ? selected.count >= 2 : selected.count == 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(isGroup ? "Start group chat" : "New chat")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    MailActionIcon(symbol: "xmark")
                }
                .modifier(MailGlassActions())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("cancel-chat")
            }
            Text(isGroup ? "Choose at least 2 Bots" : "Choose a Bot")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(demo.bots) { bot in
                        botRow(bot)
                    }
                }
            }
            .frame(height: CGFloat(min(demo.bots.count, 4)) * 50)
            .background(MailSurface.chrome)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if isGroup {
                TextField("Group name (optional)", text: $groupName)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(MailSurface.chrome, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityIdentifier("new-chat-name")
            }
            if let saveError {
                Text(saveError).font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Text(verbatim: selectionSummary)
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: create) {
                    Text(isGroup ? "Create group" : "Start chat")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 32)
                        .contentShape(Capsule())
                }
                .modifier(MailGlassButton())
                .keyboardShortcut(.defaultAction)
                .disabled(!canCreate)
                .fixedSize()
                .accessibilityIdentifier("create-chat")
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(MailSurface.canvas)
    }

    private var selectionSummary: String {
        if isGroup { return selected.count == 1 ? "1 Bot selected" : "\(selected.count) Bots selected" }
        return selected.first.map { "\($0.name) selected" } ?? ""
    }

    private func botRow(_ bot: Bot) -> some View {
        let chosen = selectedIDs.contains(bot.id)
        return Button {
            if !isGroup { selectedIDs = [bot.id] }
            else if chosen { selectedIDs.remove(bot.id) }
            else { selectedIDs.insert(bot.id) }
        } label: {
            HStack(spacing: 10) {
                MailBotBadge(names: [bot.name], size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: bot.name).font(.body.weight(.medium))
                    Text(verbatim: bot.address).font(.caption)
                        .foregroundStyle(.secondary).truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer()
                Image(systemName: chosen ? (isGroup ? "checkmark.circle.fill" : "record.circle") : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(chosen ? Color.primary : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(height: 50)
            .background(Color.primary.opacity(chosen ? 0.055 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("new-chat-bot-\(bot.name)")
    }

    private func create() {
        guard canCreate else { return }
        guard let chat = demo.createConversation(title: groupName, botIDs: selectedIDs) else {
            saveError = demo.error ?? "Could not save the new chat."
            return
        }
        onCreate(chat)
    }
}
#endif
