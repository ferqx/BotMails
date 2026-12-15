import Foundation

/// Transport reports only what it can establish. An unconfirmed attempt is never safe to retry.
public protocol MailTransport: Sendable {
    func send(_ delivery: Delivery) async -> ThreadState.SendResult
    func sendWithMetadata(_ delivery: Delivery) async -> (ThreadState.SendResult, GmailSentCopy?)
}

public extension MailTransport {
    func sendWithMetadata(_ delivery: Delivery) async -> (ThreadState.SendResult, GmailSentCopy?) {
        (await send(delivery), nil)
    }
}

/// A single writer per profile. The demo has its own file and transports.
public actor DeliveryJournal {
    private struct Record: Codable {
        let version: Int
        let thread: ThreadState
    }

    public enum JournalError: Error, Equatable {
        case unsupportedVersion(Int)
        case mismatchedThread
    }

    private let file: URL
    private var thread: ThreadState
    private var syncing = Set<String>()

    public init(file: URL) throws {
        self.file = file
        do {
            var recovered = try Self.readSnapshot(at: file)
            if recovered.deliveries.contains(where: { $0.state == .sending || $0.state == .queued }) {
                recovered.recoverInterruptedSends()
                try Self.write(recovered, to: file)
            }
            thread = recovered
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            thread = ThreadState()
        }
    }

    public func snapshot() -> ThreadState { thread }

    /// Readers must not recover or rewrite a journal that a live sender owns.
    public nonisolated static func readSnapshot(at file: URL) throws -> ThreadState {
        let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file))
        guard record.version == 1 else { throw JournalError.unsupportedVersion(record.version) }
        return record.thread
    }

    public func send(_ body: String, in conversation: Conversation, using transport: any MailTransport) async throws {
        let draft = ChatDraft(conversationID: conversation.id, body: body)
        let ids = try enqueue(draft, in: conversation)
        try await dispatch(ids, using: transport)
    }

    /// A nonempty return confirms that the message is durable, independent of
    /// provider acknowledgements and later reply sync.
    public func enqueue(_ draft: ChatDraft, in conversation: Conversation) throws -> [UUID] {
        try enqueue(draft, in: conversation, continuation: nil)
    }

    /// Resume a specific verified route from a different, read-only check.
    /// Only routing evidence crosses the boundary, never the earlier body.
    public func enqueue(_ draft: ChatDraft, in conversation: Conversation, replyingTo parent: Delivery,
                        copy: GmailSentCopy, lastReply: Reply?) throws -> [UUID] {
        guard conversation.bots.count == 1, let bot = conversation.bots.first,
              parent.conversationID == conversation.id, parent.id == copy.deliveryID,
              parent.botID == nil || parent.botID == bot.id,
              parent.sender == bot.sender, parent.recipient == bot.address,
              parent.state == .sent || parent.state == .replied,
              parent.providerMessageID == nil || parent.providerMessageID == copy.messageID,
              parent.verifiedThreadID == nil || parent.verifiedThreadID == copy.threadID,
              !thread.deliveries.contains(where: { $0.conversationID == conversation.id })
        else { throw JournalError.mismatchedThread }
        let link = MailThread(parent: parent, reply: lastReply, copy: copy)
        guard link.validForGmail else { throw JournalError.mismatchedThread }
        return try enqueue(draft, in: conversation, continuation: link)
    }

    private func enqueue(_ draft: ChatDraft, in conversation: Conversation, continuation: MailThread?) throws -> [UUID] {
        guard draft.conversationID == conversation.id,
              !thread.messages.contains(where: { $0.id == draft.id }) else { return [] }
        var next = thread
        let deliveries = next.enqueue(draft.body, in: conversation, state: .queued,
                                      messageID: draft.id, continuation: continuation)
        guard !deliveries.isEmpty else { return [] }
        try commit(next)
        return deliveries.map(\.id)
    }

    public func dispatch(_ queuedIDs: [UUID], using transport: any MailTransport) async throws {
        for id in queuedIDs {
            var dispatch = thread
            guard let delivery = dispatch.beginQueuedDelivery(id) else { continue }
            try commit(dispatch)
            try await transmit(delivery, using: transport)
        }
    }

    public func retry(_ id: UUID, using transport: any MailTransport) async throws {
        var next = thread
        guard let delivery = next.retry(id) else { return }
        try commit(next)
        try await transmit(delivery, using: transport)
    }

    private func transmit(_ delivery: Delivery, using transport: any MailTransport) async throws {
        let (result, copy) = await transport.sendWithMetadata(delivery)
        // Reload after the suspension. Persist an accepted submission even
        // if the provider cannot supply usable metadata for its next turn.
        var current = thread
        current.finish(delivery.id, result)
        let matched = copy.map { $0.deliveryID == delivery.id && current.recordSentCopy($0) } ?? true
        try commit(current)
        guard matched else { throw JournalError.mismatchedThread }
    }

    @discardableResult
    public func ingest(_ reply: Reply) throws -> Bool {
        var next = thread
        guard next.ingest(reply) else { return false }
        try commit(next)
        return true
    }

    /// Only the authenticated sending side may supply this identifier.
    @discardableResult
    public func recordSentMessageID(_ value: String, for id: UUID) throws -> Bool {
        var next = thread
        guard next.recordSentMessageID(value, for: id) else { return false }
        try commit(next)
        return true
    }

    @discardableResult
    public func recordSentCopy(_ copy: GmailSentCopy) throws -> Bool {
        var next = thread
        guard next.recordSentCopy(copy) else { return false }
        try commit(next)
        return true
    }

    public struct SyncResult: Sendable {
        public let archived: Int
        public let failedMailboxes: [String]
    }

    /// Scans each original sending mailbox once. A failed account cannot block later accounts.
    public func sync(using transport: any ReplyTransport, conversationID: UUID? = nil) async -> SyncResult {
        func including(_ delivery: Delivery) -> Bool {
            conversationID == nil || delivery.conversationID == conversationID
        }
        let routes = Dictionary(grouping: thread.deliveries.filter { including($0) && $0.state != .notSent && $0.state != .queued }) {
            ThreadState.address($0.sender)
        }
        var archived = 0
        var failures: [String] = []
        for mailbox in routes.keys.sorted() {
            guard syncing.insert(mailbox).inserted else { continue }
            defer { syncing.remove(mailbox) }
            let senders = Set((routes[mailbox] ?? []).map { ThreadState.address($0.recipient) })
            do {
                for reply in try await transport.replies(for: mailbox, from: senders)
                where ThreadState.address(reply.mailbox) == mailbox {
                    var next = thread
                    guard next.ingest(reply), let entry = next.replies.last,
                          routes[mailbox]?.contains(where: { $0.id == entry.deliveryID }) == true else { continue }
                    try commit(next)
                    archived += 1
                }
            } catch {
                failures.append(mailbox)
            }
        }
        return SyncResult(archived: archived, failedMailboxes: failures)
    }

    private func commit(_ next: ThreadState) throws {
        try Self.write(next, to: file)
        thread = next
    }

    private static func write(_ thread: ThreadState, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Record(version: 1, thread: thread)).write(to: file, options: .atomic)
    }
}
