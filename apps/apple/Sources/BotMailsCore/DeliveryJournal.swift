import Foundation

/// Transport reports only what it can establish. An unconfirmed attempt is never safe to retry.
public protocol MailTransport: Sendable {
    func send(_ delivery: Delivery) async -> ThreadState.SendResult
}

/// The single writer for a production profile. Demo never opens this journal.
public actor DeliveryJournal {
    private struct Record: Codable {
        let version: Int
        let thread: ThreadState
    }

    public enum JournalError: Error {
        case unsupportedVersion(Int)
    }

    private let file: URL
    private var thread: ThreadState
    private var syncing = Set<String>()

    public init(file: URL) throws {
        self.file = file
        do {
            let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file))
            guard record.version == 1 else { throw JournalError.unsupportedVersion(record.version) }
            var recovered = record.thread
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

    public func send(_ body: String, in conversation: Conversation, using transport: any MailTransport) async throws {
        var next = thread
        let deliveries = next.enqueue(body, in: conversation, state: .queued)
        guard !deliveries.isEmpty else { return }
        try commit(next)
        for queued in deliveries {
            var dispatch = thread
            guard let delivery = dispatch.beginQueuedDelivery(queued.id) else { continue }
            try commit(dispatch)
            let result = await transport.send(delivery)
            // Reload the current value after suspension so other commits are not discarded.
            var current = thread
            current.finish(delivery.id, result)
            try commit(current)
        }
    }

    public func retry(_ id: UUID, using transport: any MailTransport) async throws {
        var next = thread
        guard let delivery = next.retry(id) else { return }
        try commit(next)
        let result = await transport.send(delivery)
        var current = thread
        current.finish(delivery.id, result)
        try commit(current)
    }

    @discardableResult
    public func ingest(_ reply: Reply) throws -> Bool {
        var next = thread
        guard next.ingest(reply) else { return false }
        try commit(next)
        return true
    }

    public struct SyncResult: Sendable {
        public let archived: Int
        public let failedMailboxes: [String]
    }

    /// Scans each original sending mailbox once. A failed account cannot block later accounts.
    public func sync(using transport: any ReplyTransport) async -> SyncResult {
        let routes = Dictionary(grouping: thread.deliveries.filter { $0.state != .notSent && $0.state != .queued }) {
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
                    if try ingest(reply) { archived += 1 }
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
