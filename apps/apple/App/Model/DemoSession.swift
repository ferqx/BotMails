import BotMailsCore
import Foundation
import Observation

@MainActor
@Observable
final class DemoSession {
    nonisolated static let releaseTask = "Review the release notes and flag anything missing."

    nonisolated static let researchTask = "Summarize the release research."

    private(set) var bots: [Bot]
    private let sampleChats: [ChatRecord]
    private let googleAddresses: @MainActor () throws -> [String]
    private let gmail: @MainActor () -> GmailTransport?
    private let receiptDirectory: URL?
    @ObservationIgnored private var receiptReadID: UUID?
    private(set) var receipts = ReceiptInbox()
    private(set) var mailboxes = SendingMailboxes()
    private(set) var conversations: [Conversation]
    private var addedChats: [ChatRecord] = []

    private var chatsFile: URL {
        file.deletingLastPathComponent().appendingPathComponent("chats.json")
    }

    private var botsFile: URL {
        file.deletingLastPathComponent().appendingPathComponent("bots.json")
    }

    private var draftsFile: URL {
        file.deletingLastPathComponent().appendingPathComponent("drafts.json")
    }

    private(set) var drafts = ChatDrafts()
    private(set) var draftError: String?
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    @ObservationIgnored private var draftsDirty = false

    func editDraft(_ body: String, in id: UUID) {
        guard ready, body != (drafts[id]?.body ?? "") else { return }
        drafts.edit(body, in: id)
        draftsDirty = true
        draftSave?.cancel()
        draftSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.flushDrafts()
        }
    }

    func flushDrafts() {
        guard draftsDirty else { return }
        draftSave?.cancel()
        draftSave = nil
        do {
            try drafts.save(to: draftsFile)
            draftsDirty = false
            draftError = nil
        } catch {
            draftError = "Couldn’t save drafts. Keep this app open and try again."
        }
    }

    /// The UI can show a real receipt alongside old local events without
    /// making the receipt eligible for demo reply sync, retry or attachments.
    func timeline(in id: UUID) -> [ChatHistory.Event] {
        let local = history.events[id] ?? []
        guard let live = receipts.byChat[id], !live.isEmpty else { return local }
        let rows = live.map(ChatHistory.Event.receipt)
        let tasks = (receipts.workByChat[id] ?? []).flatMap {
            [ChatHistory.Event.workRequest($0), .workReply($0)]
        }
        if local.isEmpty && tasks.isEmpty { return rows }
        return (local + rows + tasks).sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }

    func reloadReceipts() async {
        guard let receiptDirectory else { return }
        let key = UUID()
        receiptReadID = key
        let chats = conversations
        let loaded = await Task.detached(priority: .utility) {
            ReceiptInbox.load(from: receiptDirectory, chats: chats)
        }.value
        guard key == receiptReadID, loaded != receipts else { return }
        receipts = loaded
    }

    var latestReplyConversation: Conversation? {
        let local = conversations.first { $0.id == history.latestReplyChatID }
        let lastChecks = receipts.byChat.values.compactMap(\.last).map { ($0.receivedAt, $0.conversationID) }
        let lastTasks = receipts.workByChat.values.compactMap(\.last).map { ($0.receivedAt, $0.conversationID) }
        guard let newest = (lastChecks + lastTasks).max(by: { $0.0 < $1.0 }) else { return local }
        if let local, let date = history.replies[local.id]?.last?.archivedAt, date > newest.0 { return local }
        return conversations.first { $0.id == newest.1 } ?? local
    }

    func lastActivity(in id: UUID) -> Date? {
        let latest = timeline(in: id).last?.date ?? creationDates[id]
        guard let draft = drafts[id], draft.canSend else { return latest }
        return max(draft.editedAt, latest ?? .distantPast)
    }

    private var creationDates: [UUID: Date] = [:]
    private let file: URL
    private var journal: DeliveryJournal?
    private var emailJournal: DeliveryJournal?
    private let emailFile: URL
    private(set) var history = ChatHistory(ThreadState())
    private(set) var busy = false
    private(set) var ready = false
    private(set) var error: String?

    convenience init(file: URL? = nil, receiptDirectory: URL? = nil,
                     googleAddresses: @escaping @MainActor () throws -> [String] = { [] }) {
        self.init(file: file, receiptDirectory: receiptDirectory, gmail: { nil }, googleAddresses: googleAddresses)
    }

    init(file: URL? = nil, receiptDirectory: URL? = nil,
         gmail: @escaping @MainActor () -> GmailTransport?,
         googleAddresses: @escaping @MainActor () throws -> [String] = { [] }) {
        self.gmail = gmail
        self.receiptDirectory = receiptDirectory
        self.googleAddresses = googleAddresses
        let reader = Bot(id: UUID(uuidString: "E8B41004-5E5C-4319-9901-3375789DC188")!,
                         name: "Reader", address: "reader@botmails.test", sender: "work@botmails.test")
        let writer = Bot(id: UUID(uuidString: "04F63A81-C6CF-4D9C-A170-E772E0347726")!,
                         name: "Writer", address: "writer@botmails.test", sender: "personal@botmails.test")
        bots = [reader, writer]
        let initialChats = [
            Conversation(id: UUID(uuidString: "93595508-A42B-47D1-91EC-A4F79A30B37D")!,
                         title: "Release review", bots: [reader, writer]),
            Conversation(id: UUID(uuidString: "59E0F6C1-B2A7-42EF-AC9A-20E04C66ADD2")!,
                         title: "Research", bots: [reader]),
            Conversation(id: UUID(uuidString: "5BB680D8-0438-4131-AA5A-84CB4F5E6E31")!,
                         title: "Writer", bots: [writer]),
            Conversation(id: UUID(uuidString: "3612808F-238B-43D5-B5D8-671703252A91")!,
                         title: "Weekly brief", bots: [reader, writer]),
        ]
        conversations = initialChats
        sampleChats = initialChats.map {
            ChatRecord(id: $0.id, title: $0.title, botIDs: $0.bots.map(\.id))
        }
        let manager = FileManager.default
        let root = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? manager.temporaryDirectory
        if let file {
            self.file = file
        } else if let value = ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"],
           let fixtureID = UUID(uuidString: value) {
            self.file = manager.temporaryDirectory
                .appendingPathComponent("BotMailsUITests/\(fixtureID.uuidString)/journal.json")
        } else {
            self.file = root.appendingPathComponent("BotMails/OfflineDemo/journal.json")
        }
        let profile = file != nil || ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"] != nil
            ? self.file.deletingLastPathComponent() : root.appendingPathComponent("BotMails")
        emailFile = profile.appendingPathComponent("Gmail/journal.json")
    }

    func load() async {
        guard !ready, !busy else { return }
        await perform(failure: "Couldn’t open local chats. Check that your saved files are available.") {
            // One app-scoped session owns this journal; window changes do not reopen it.
            let opened = try DeliveryJournal(file: file)
            if gmail() != nil { emailJournal = try DeliveryJournal(file: emailFile) }
            journal = opened
            try restoreBots()
            try restoreConversations()
            rebuildConversations()
            let snapshot = await opened.snapshot()
            let live = await emailJournal?.snapshot()
            drafts = try ChatDrafts(file: draftsFile, messages: snapshot.messages + (live?.messages ?? []))
            if snapshot.messages.isEmpty, let group = conversations.first, group.supportsDemoDelivery {
                try await opened.send(
                    Self.releaseTask,
                    in: group, using: DemoSend(allowWriter: false)
                )
                try await opened.send(Self.researchTask, in: conversations[1], using: DemoSend(allowWriter: false))
            }
            await sync(opened)
            await reloadReceipts()
            ready = true
        }
    }

    /// Read addresses on demand so opening offline chats never requires Keychain.
    func refreshMailboxes() {
        do {
            mailboxes = SendingMailboxes(google: try googleAddresses())
        } catch {
            mailboxes = SendingMailboxes(readFailed: true)
        }
    }

    private func restoreConversations() throws {
        let path = chatsFile
        guard FileManager.default.fileExists(atPath: path.path) else { return }
        let records = try JSONDecoder().decode([ChatRecord].self, from: Data(contentsOf: path))
        let ids = Set(bots.map(\.id))
        guard Set((records + sampleChats).map(\.id)).count == records.count + sampleChats.count,
              records.allSatisfy({ !$0.botIDs.isEmpty && Set($0.botIDs).count == $0.botIDs.count &&
                  Set($0.botIDs).isSubset(of: ids) }) else { throw CocoaError(.fileReadCorruptFile) }
        addedChats = records
        for record in records { creationDates[record.id] = record.createdAt }
    }

    private func rebuildConversations() {
        conversations = (sampleChats + addedChats).compactMap { record in
            let members = record.botIDs.compactMap { id in bots.first { $0.id == id } }
            guard !members.isEmpty, members.count == record.botIDs.count else { return nil }
            return Conversation(id: record.id, title: record.title, bots: members)
        }
    }

    private func restoreBots() throws {
        let path = botsFile
        guard FileManager.default.fileExists(atPath: path.path) else { return }
        let records = try JSONDecoder().decode([BotRecord].self, from: Data(contentsOf: path))
        let ids = Set(records.map(\.id))
        guard ids.count == records.count, Set(sampleChats.flatMap(\.botIDs)).isSubset(of: ids),
              Set(records.map { $0.address.lowercased() }).count == records.count,
              records.allSatisfy(\.validBinding)
        else { throw CocoaError(.fileReadCorruptFile) }
        bots = records.map(\.bot)
    }

    @discardableResult
    func saveBot(id: UUID?, name: String, address: String, sender: String) throws -> Bot {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ready, !busy else { throw BotEditError.unavailable }
        guard !name.isEmpty, name.count <= 80 else { throw BotEditError.name }
        let valid = address.range(of: #"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#,
                                  options: .regularExpression)
        guard address.utf8.count <= 254, valid == (address.startIndex..<address.endIndex) else {
            throw BotEditError.address
        }
        let sender = sender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !sender.isEmpty else { throw BotEditError.mailbox }
        if !SendingMailboxes.demo.contains(sender) {
            // A Keychain entry may disappear while the editor is open.
            refreshMailboxes()
            guard !mailboxes.readFailed else { throw BotEditError.accountRead }
            guard mailboxes.google.contains(sender) else { throw BotEditError.unauthorized }
        }
        guard !bots.contains(where: { $0.id != id && $0.address.lowercased() == address }) else {
            throw BotEditError.duplicate
        }
        let updated = Bot(id: id ?? UUID(), name: name, address: address, sender: sender)
        var next = bots
        if let id {
            guard let index = next.firstIndex(where: { $0.id == id }) else { throw BotEditError.unavailable }
            next[index] = updated
        } else {
            next.append(updated)
        }
        do {
            try JSONEncoder().encode(next.map(BotRecord.init)).write(to: botsFile, options: .atomic)
        } catch {
            throw BotEditError.storage
        }
        bots = next
        rebuildConversations()
        return updated
    }

    private func suggestedTitle(for members: [Bot]) -> String {
        let base = members.map(\.name).joined(separator: ", ")
        let existing = Set(conversations.map { $0.title.lowercased() })
        var name = base
        var number = 2
        while existing.contains(name.lowercased()) {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }

    func createConversation(title: String, botIDs: Set<UUID>) -> Conversation? {
        guard ready, !busy else { return nil }
        let selected = bots.filter { botIDs.contains($0.id) }
        guard !selected.isEmpty, selected.count == botIDs.count else { return nil }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = ChatRecord(id: UUID(), title: name.isEmpty ? suggestedTitle(for: selected) : name,
                                botIDs: selected.map(\.id), createdAt: Date())
        do {
            // Persist the definition before exposing it to a composer or journal.
            let updated = addedChats + [record]
            try JSONEncoder().encode(updated).write(to: chatsFile, options: .atomic)
            addedChats = updated
            creationDates[record.id] = record.createdAt
            let chat = Conversation(id: record.id, title: record.title, bots: selected)
            conversations.append(chat)
            error = nil
            return chat
        } catch {
            self.error = "Could not save the new chat."
            return nil
        }
    }

    func send(_ draft: ChatDraft) async {
        guard ready, !busy, let journal, draft.canSend,
              let conversation = conversations.first(where: { $0.id == draft.conversationID }),
              conversation.supportsDemoDelivery else { return }
        await submit(draft, in: conversation, journal: journal, transport: DemoSend(allowWriter: false))
    }

    func canEmail(_ chat: Conversation) -> Bool {
        emailJournal != nil && !chat.bots.isEmpty && chat.bots.allSatisfy {
            GmailAuthorization.normalizedMailbox($0.sender) != nil &&
            GmailAuthorization.normalizedMailbox($0.address) != nil
        }
    }

    func sendEmail(_ draft: ChatDraft, confirmed chat: Conversation) async {
        guard ready, !busy, let journal = emailJournal, let transport = gmail(), canEmail(chat),
              draft.canSend, draft.conversationID == chat.id, drafts[chat.id]?.id == draft.id,
              let current = conversations.first(where: { $0.id == chat.id }),
              current.bots.elementsEqual(chat.bots, by: {
                  $0.id == $1.id && $0.sender == $1.sender && $0.address == $1.address
              }) else { return }
        refreshMailboxes()
        guard current.bots.allSatisfy({ mailboxes.google.contains($0.sender) }) else {
            error = "Reconnect the original Google mailbox. Your draft is still here."
            return
        }
        await submit(draft, in: current, journal: journal, transport: transport)
    }

    private func submit(_ draft: ChatDraft, in conversation: Conversation, journal: DeliveryJournal,
                        transport: any MailTransport) async {
        flushDrafts()
        await perform(failure: "Couldn’t save the message. Your draft is still here.") {
            let ids = try await journal.enqueue(draft, in: conversation)
            guard !ids.isEmpty else { return }
            drafts.didCommit(draft)
            draftsDirty = true
            flushDrafts()
            do {
                try await journal.dispatch(ids, using: transport)
            } catch {
                self.error = "Message saved. Reopen the app to check delivery status before retrying."
                return
            }
            if conversation.supportsDemoDelivery { await sync(journal) }
        }
    }

    func refreshEmail(in chatID: UUID) async {
        guard ready, !busy, let journal = emailJournal, let transport = gmail() else { return }
        await perform {
            let snapshot = await journal.snapshot()
            let inbox = ChatGmailInbox(transport: transport, chatID: chatID, snapshot: snapshot)
            let report = await journal.sync(using: inbox, conversationID: chatID)
            if !report.failedMailboxes.isEmpty {
                error = "Some replies couldn’t be checked. Check your connection and Google account."
            }
        }
    }

    func download(_ fileID: UUID, from replyID: UUID, in chatID: UUID) async -> Data? {
        guard ready, !busy, let transport = gmail(),
              let entry = history.replies[chatID]?.first(where: { $0.id == replyID }),
              let route = history.deliveries[entry.deliveryID],
              route.sender == entry.reply.mailbox, !SendingMailboxes.demo.contains(route.sender)
        else { return nil }
        busy = true
        error = nil
        defer { busy = false }
        do { return try await transport.download(fileID, from: entry) }
        catch GmailTransport.Failure.fileTooLarge { error = "This attachment exceeds 20 MiB." }
        catch { self.error = "Couldn’t download the original file. Check the Google account and try again." }
        return nil
    }

    func retryEmail(_ id: UUID) async {
        guard ready, !busy, let journal = emailJournal, let transport = gmail(),
              let original = history.deliveries[id], original.state == .notSent,
              !SendingMailboxes.demo.contains(original.sender) else { return }
        await perform { try await journal.retry(id, using: transport) }
    }

    func retry(_ id: UUID) async {
        guard ready, !busy, let journal, let original = history.deliveries[id],
              SendingMailboxes.demo.contains(original.sender) else { return }
        await perform {
            try await journal.retry(id, using: DemoSend(allowWriter: true))
            await sync(journal)
        }
    }

    func refresh() async {
        guard ready, !busy, let journal else { return }
        await perform { await sync(journal) }
    }

    private func sync(_ journal: DeliveryJournal) async {
        let snapshot = await journal.snapshot()
        let report = await journal.sync(using: DemoInbox(deliveries: snapshot.deliveries))
        if !report.failedMailboxes.isEmpty { error = "Couldn’t save demo replies. Refresh replies to try again." }
    }

    private func perform(failure: String = "Couldn’t save delivery status. Reopen the app to check it.",
                         _ operation: @MainActor () async throws -> Void) async {
        busy = true
        error = nil
        defer { busy = false }
        do { try await operation() }
        catch { self.error = failure }
        if let journal {
            history = ChatHistory(await journal.snapshot(), email: await emailJournal?.snapshot())
        }
    }
}

private struct DemoSend: MailTransport {
    let allowWriter: Bool

    func send(_ delivery: Delivery) async -> ThreadState.SendResult {
        guard SendingMailboxes.demo.contains(delivery.sender) else { return .notStarted }
        return delivery.recipient == "writer@botmails.test" && !allowWriter ? .notStarted : .accepted
    }
}

private struct DemoInbox: ReplyTransport {
    let deliveries: [Delivery]

    func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply] {
        guard SendingMailboxes.demo.contains(mailbox) else { return [] }
        return deliveries.filter {
            $0.sender == mailbox && senders.contains($0.recipient) && $0.state == .sent
        }.map { delivery in
            Reply(
                id: "demo-\(delivery.id.uuidString)", mailbox: mailbox, from: delivery.recipient,
                references: [delivery.messageID],
                body: replyBody(for: delivery)
            )
        }
    }
    private func replyBody(for delivery: Delivery) -> String {
        if delivery.recipient != "reader@botmails.test" { return "Demo reply: the draft is ready for review." }
        if delivery.body == DemoSession.releaseTask {
            return "Add an upgrade note and clarify which changes require a restart."
        }
        if delivery.body == DemoSession.researchTask { return "Summary is ready." }
        return "Demo reply: add a short upgrade note before publishing."
    }
}

private struct ChatRecord: Codable {
    let id: UUID
    let title: String
    let botIDs: [UUID]
    var createdAt: Date?
}


private struct BotRecord: Codable {
    private enum Provider: String, Codable { case google }

    let id: UUID
    let name: String
    let address: String
    let sender: String
    private let senderProvider: Provider?

    init(_ bot: Bot) {
        id = bot.id
        name = bot.name
        address = bot.address
        sender = bot.sender
        senderProvider = SendingMailboxes.demo.contains(sender) ? nil : .google
    }

    var validBinding: Bool {
        switch senderProvider {
        case .none: SendingMailboxes.demo.contains(sender)
        case .google: GmailAuthorization.normalizedMailbox(sender) == sender
        }
    }

    var bot: Bot { Bot(id: id, name: name, address: address, sender: sender) }
}

enum BotEditError: LocalizedError {
    case unavailable, name, address, mailbox, accountRead, unauthorized, duplicate, storage

    var errorDescription: String? {
        switch self {
        case .unavailable: "The bot list isn’t ready. Try again."
        case .name: "Enter a name of up to 80 characters."
        case .address: "Enter a valid bot email address."
        case .mailbox: "Select a sending mailbox."
        case .accountRead: "Couldn’t verify Google accounts. Check Keychain access and try again."
        case .unauthorized: "This Google account is unavailable. Reconnect it or select another mailbox."
        case .duplicate: "A bot with this email address already exists."
        case .storage: "Could not save the bot. Try again."
        }
    }
}

/// Search only the original routes of this chat, including archived replies.
/// Avoid fetching message bodies for unrelated threads or already archived items.
private struct ChatGmailInbox: ReplyTransport {
    let transport: GmailTransport
    let chatID: UUID
    let snapshot: ThreadState

    func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply] {
        let routes = snapshot.deliveries.filter {
            $0.conversationID == chatID && $0.sender == mailbox && senders.contains($0.recipient) &&
                $0.state != .notSent && $0.state != .queued
        }
        let ids = Set(routes.map(\.id))
        let first = snapshot.messages.filter { !ids.isDisjoint(with: $0.deliveryIDs) }
            .compactMap(\.createdAt).min() ?? .distantPast
        let threads = routes.compactMap { $0.verifiedThreadID ?? $0.thread?.gmailThreadID }
        let known = Set(snapshot.replies.filter { $0.reply.mailbox == mailbox }.compactMap { $0.reply.gmailMessageID })
        return try await transport.chatReplies(mailbox: mailbox, senders: senders,
            since: first.addingTimeInterval(-300), threadIDs: threads.count == routes.count ? Set(threads) : nil,
            skipping: known)
    }
}
