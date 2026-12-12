import BotMailsCore
import Foundation
import Testing

private actor TransportProbe: MailTransport {
    var calls: [Delivery] = []
    let file: URL

    init(file: URL) { self.file = file }

    func send(_ delivery: Delivery) async -> ThreadState.SendResult {
        calls.append(delivery)
        return (try? Data(contentsOf: file)) != nil ? .accepted : .notStarted
    }
}

private struct OfflineInbox: ReplyTransport {
    func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply] {
        throw URLError(.notConnectedToInternet)
    }
}

@Test func syncFailureDoesNotReinstateASubmittedDraft() async throws {
    let (file, chat) = fixture()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let journal = try DeliveryJournal(file: file)
    let transport = TransportProbe(file: file)
    var drafts = ChatDrafts()
    drafts.edit("Committed", in: chat.id)
    let draft = try #require(drafts[chat.id])
    let ids = try await journal.enqueue(draft, in: chat)
    drafts.didCommit(draft)
    try await journal.dispatch(ids, using: transport)
    let result = await journal.sync(using: OfflineInbox())
    #expect(result.failedMailboxes == ["team@example.test"])
    #expect(drafts[chat.id] == nil)
    let reopened = try DeliveryJournal(file: file)
    #expect(await reopened.snapshot().messages.map(\.id) == [draft.id])
    #expect(try await reopened.enqueue(draft, in: chat).isEmpty)
    #expect(await transport.calls.count == 1)
}

private func fixture() -> (URL, Conversation) {
    let file = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
        .appendingPathComponent("journal.json")
    return (file, Conversation(title: "Ship", bots: [
        Bot(name: "Reviewer", address: "review@example.test", sender: "team@example.test"),
    ]))
}

@Test func committedDraftIsNeverRestoredOrDispatchedTwice() async throws {
    let (file, chat) = fixture()
    let folder = file.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: folder) }
    let draftsFile = folder.appendingPathComponent("drafts.json")
    let journal = try DeliveryJournal(file: file)
    var drafts = ChatDrafts()
    drafts.edit("  \n", in: chat.id)
    let whitespace = try #require(drafts[chat.id])
    #expect(!whitespace.canSend)
    #expect(try await journal.enqueue(whitespace, in: chat).isEmpty)
    drafts.edit("One task", in: chat.id)
    try drafts.save(to: draftsFile)
    let submitted = try #require(drafts[chat.id])
    let other = Conversation(title: chat.title, bots: chat.bots)
    #expect(try await journal.enqueue(submitted, in: other).isEmpty)
    let ids = try await journal.enqueue(submitted, in: chat)
    #expect(ids.count == 1)
    #expect(try await journal.enqueue(submitted, in: chat).isEmpty)
    let snapshot = await journal.snapshot()
    #expect(snapshot.deliveries.first?.state == .queued)
    let restored = try ChatDrafts(file: draftsFile, messages: snapshot.messages)
    #expect(restored[chat.id] == nil)
    let probe = TransportProbe(file: file)
    try await journal.dispatch(ids + ids, using: probe)
    #expect(await probe.calls.count == 1)
}

@Test func commitBeforeDispatchAndRestoreAfterReopen() async throws {
    let (file, group) = fixture()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let journal = try DeliveryJournal(file: file)
    let probe = TransportProbe(file: file)
    try await journal.send("Review", in: group, using: probe)
    let first = try DeliveryJournal(file: file)
    let outgoing = await first.snapshot()
    let delivery = try #require(outgoing.deliveries.first)
    #expect(delivery.state == .sent)
    #expect(delivery.sender == "team@example.test")
    let reply = Reply(
        id: "<reply@example.test>", mailbox: delivery.sender, from: delivery.recipient,
        references: [delivery.messageID], body: "Done"
    )
    let accepted = try await first.ingest(reply)
    #expect(accepted)
    let second = try DeliveryJournal(file: file)
    let duplicate = try await second.ingest(reply)
    #expect(!duplicate)
    let restored = await second.snapshot()
    #expect(restored.replies.count == 1)
    try await second.retry(delivery.id, using: probe)
    let attempts = await probe.calls
    #expect(attempts.count == 1)
}

@Test func failedWriteNeverCallsTransport() async throws {
    let (file, group) = fixture()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let journal = try DeliveryJournal(file: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
    let probe = TransportProbe(file: file)
    do {
        try await journal.send("Review", in: group, using: probe)
        Issue.record("Expected durable write to fail")
    } catch {
        let attempts = await probe.calls
        #expect(attempts.isEmpty)
        let snapshot = await journal.snapshot()
        #expect(snapshot.messages.isEmpty)
    }
}

private actor DispatchGate: MailTransport {
    private var entered: CheckedContinuation<Void, Never>?
    private var unblock: CheckedContinuation<Void, Never>?
    private(set) var attempts: [Delivery] = []

    func send(_ delivery: Delivery) async -> ThreadState.SendResult {
        attempts.append(delivery)
        if attempts.count == 1 {
            await withCheckedContinuation { continuation in
                unblock = continuation
                entered?.resume()
                entered = nil
            }
        }
        return .accepted
    }

    func waitForFirstDispatch() async {
        if !attempts.isEmpty { return }
        await withCheckedContinuation { entered = $0 }
    }

    func release() {
        unblock?.resume()
        unblock = nil
    }
}

@Test func coldRecoveryOnlyRetriesRecipientsNeverDispatched() async throws {
    let (file, _) = fixture()
    let directory = file.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: directory) }
    let group = Conversation(title: "Ship", bots: [
        Bot(name: "A", address: "a@example.test", sender: "one@example.test"),
        Bot(name: "B", address: "b@example.test", sender: "two@example.test"),
    ])
    let journal = try DeliveryJournal(file: file)
    let transport = DispatchGate()
    let sending = Task { try await journal.send("Review", in: group, using: transport) }
    await transport.waitForFirstDispatch()
    let atInterruption = await journal.snapshot()
    let attempts = await transport.attempts
    // Copy the real on-disk state while the first adapter call is suspended.
    // The reopened journal is isolated from the original writer so their writes cannot race.
    let coldFile = directory.appendingPathComponent("cold.json")
    let copied = Result { try FileManager.default.copyItem(at: file, to: coldFile) }
    await transport.release()
    try await sending.value
    try copied.get()
    #expect(attempts.map(\.bot) == ["A"])
    #expect(atInterruption.deliveries.map(\.state) == [.sending, .queued])

    let reopened = try DeliveryJournal(file: coldFile)
    let snapshot = await reopened.snapshot()
    #expect(snapshot.deliveries.map(\.state) == [.unknown, .notSent])
    let a = try #require(snapshot.deliveries.first)
    let b = try #require(snapshot.deliveries.last)
    let retry = TransportProbe(file: coldFile)
    try await reopened.retry(a.id, using: retry)
    try await reopened.retry(b.id, using: retry)
    let calls = await retry.calls
    #expect(calls.map(\.messageID) == [b.messageID])
    #expect(calls.map(\.sender) == ["two@example.test"])
    #expect(await reopened.snapshot().deliveries.map(\.state) == [.unknown, .sent])
}
