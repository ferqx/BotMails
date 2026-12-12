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
    static let sampleMailboxes = ["personal@botmails.test", "work@botmails.test"]
    private(set) var conversations: [Conversation]
    private var addedChats: [ChatRecord] = []

    private var chatsFile: URL {
        file.deletingLastPathComponent().appendingPathComponent("chats.json")
    }

    private var botsFile: URL {
        file.deletingLastPathComponent().appendingPathComponent("bots.json")
    }

    var latestReplyConversation: Conversation? {
        guard let reply = state.replies.last,
              let message = state.messages.first(where: { $0.deliveryIDs.contains(reply.deliveryID) })
        else { return nil }
        return conversations.first { $0.id == message.conversationID }
    }
    private let file: URL
    private var journal: DeliveryJournal?
    private(set) var state = ThreadState()
    private(set) var busy = false
    private(set) var ready = false
    private(set) var error: String?

    init() {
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
        if let value = ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"],
           let fixtureID = UUID(uuidString: value) {
            file = manager.temporaryDirectory
                .appendingPathComponent("BotMailsUITests/\(fixtureID.uuidString)/journal.json")
        } else {
            file = root.appendingPathComponent("BotMails/OfflineDemo/journal.json")
        }
    }

    func load() async {
        guard !ready, !busy else { return }
        await perform {
            // One app-scoped session owns this journal; window changes do not reopen it.
            let opened = try DeliveryJournal(file: file)
            journal = opened
            restoreBots()
            rebuildConversations()
            let snapshot = await opened.snapshot()
            if snapshot.messages.isEmpty, let group = conversations.first {
                try await opened.send(
                    Self.releaseTask,
                    in: group, using: DemoSend(allowWriter: false)
                )
                try await opened.send(Self.researchTask, in: conversations[1], using: DemoSend(allowWriter: false))
            }
            await sync(opened)
            restoreConversations()
            ready = true
        }
    }

    private func restoreConversations() {
        let path = chatsFile
        guard FileManager.default.fileExists(atPath: path.path) else { return }
        do {
            let data = try Data(contentsOf: path)
            let records = try JSONDecoder().decode([ChatRecord].self, from: data)
            addedChats = records
            rebuildConversations()
        } catch {
            self.error = "Could not restore saved chat names."
        }
    }

    private func rebuildConversations() {
        conversations = (sampleChats + addedChats).compactMap { record in
            let members = record.botIDs.compactMap { id in bots.first { $0.id == id } }
            guard !members.isEmpty, members.count == record.botIDs.count else { return nil }
            return Conversation(id: record.id, title: record.title, bots: members)
        }
    }

    private func restoreBots() {
        let path = botsFile
        guard FileManager.default.fileExists(atPath: path.path) else { return }
        do {
            let records = try JSONDecoder().decode([BotRecord].self, from: Data(contentsOf: path))
            let ids = Set(records.map(\.id))
            guard ids.count == records.count, Set(bots.map(\.id)).isSubset(of: ids),
                  Set(records.map { $0.address.lowercased() }).count == records.count,
                  records.allSatisfy({ Self.sampleMailboxes.contains($0.sender) })
            else { throw CocoaError(.fileReadCorruptFile) }
            bots = records.map(\.bot)
        } catch {
            self.error = "Could not restore saved bots."
        }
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
        guard Self.sampleMailboxes.contains(sender) else { throw BotEditError.mailbox }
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

    func isCustomChat(_ id: UUID) -> Bool {
        addedChats.contains { $0.id == id }
    }

    func createConversation(title: String, botIDs: Set<UUID>) -> Conversation? {
        guard ready, !busy else { return nil }
        let selected = bots.filter { botIDs.contains($0.id) }
        guard !selected.isEmpty else { return nil }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = ChatRecord(id: UUID(), title: name.isEmpty ? selected.map(\.name).joined(separator: ", ") : name,
                                botIDs: selected.map(\.id))
        do {
            // Persist the definition before exposing it to a composer or journal.
            let updated = addedChats + [record]
            try JSONEncoder().encode(updated).write(to: chatsFile, options: .atomic)
            addedChats = updated
            let chat = Conversation(id: record.id, title: record.title, bots: selected)
            conversations.append(chat)
            error = nil
            return chat
        } catch {
            self.error = "Could not save the new chat."
            return nil
        }
    }

    func send(_ body: String, in conversation: Conversation) async -> Bool {
        guard ready, !busy, let journal,
              let conversation = conversations.first(where: { $0.id == conversation.id }) else { return false }
        await perform {
            try await journal.send(body, in: conversation, using: DemoSend(allowWriter: false))
            await sync(journal)
        }
        return error == nil
    }

    func retry(_ id: UUID) async {
        guard ready, !busy, let journal else { return }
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
        if !report.failedMailboxes.isEmpty { error = "Could not save demo replies." }
    }

    private func perform(_ operation: @MainActor () async throws -> Void) async {
        busy = true
        error = nil
        defer { busy = false }
        do { try await operation() }
        catch { self.error = "Could not open or save the demo conversation." }
        if let journal { state = await journal.snapshot() }
    }
}

private struct DemoSend: MailTransport {
    let allowWriter: Bool

    func send(_ delivery: Delivery) async -> ThreadState.SendResult {
        delivery.recipient == "writer@botmails.test" && !allowWriter ? .notStarted : .accepted
    }
}

private struct DemoInbox: ReplyTransport {
    let deliveries: [Delivery]

    func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply] {
        deliveries.filter {
            $0.sender == mailbox && senders.contains($0.recipient) && ($0.state == .sent || $0.state == .replied)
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
}


private struct BotRecord: Codable {
    let id: UUID
    let name: String
    let address: String
    let sender: String

    init(_ bot: Bot) {
        id = bot.id
        name = bot.name
        address = bot.address
        sender = bot.sender
    }

    var bot: Bot { Bot(id: id, name: name, address: address, sender: sender) }
}

enum BotEditError: LocalizedError {
    case unavailable, name, address, mailbox, duplicate, storage

    var errorDescription: String? {
        switch self {
        case .unavailable: "The bot list isn’t ready. Try again."
        case .name: "Enter a name of up to 80 characters."
        case .address: "Enter a valid bot email address."
        case .mailbox: "Select a sending mailbox."
        case .duplicate: "A bot with this email address already exists."
        case .storage: "Could not save the bot. Try again."
        }
    }
}
