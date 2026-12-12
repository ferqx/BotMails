import BotMailsCore
import Foundation
import Testing

private let a = Bot(name: "A", address: "bot@example.test", sender: "one@example.test")
private let b = Bot(name: "B", address: "bot@example.test", sender: "two@example.test")
private let group = Conversation(title: "Release", bots: [a, b, a])

@Test func groupUsesEachBoundMailboxWithoutSharingHistory() {
    var state = ThreadState()
    let previous = state.enqueue("previous message", in: group)
    let batch = state.enqueue(" new task ", in: group)
    #expect(batch.count == 2)
    #expect(state.messages.count == 2)
    #expect(batch.map(\.sender) == [a.sender, b.sender])
    #expect(batch.map(\.body) == ["new task", "new task"])
    #expect(Set((batch + previous).map(\.messageID)).count == 4)
    let empty = state.enqueue(" \n", in: group)
    #expect(empty.isEmpty)
}

@Test func onlyConfirmedNotStartedCanRetry() throws {
    var state = ThreadState()
    let batch = state.enqueue("Task", in: group)
    state.finish(batch[0].id, .notStarted)
    state.recoverInterruptedSends()
    let retryCandidate = state.retry(batch[0].id)
    let retry = try #require(retryCandidate)
    #expect(retry.messageID == batch[0].messageID)
    #expect(retry.sender == a.sender)
    let duplicateRetry = state.retry(retry.id)
    let unknownRetry = state.retry(batch[1].id)
    #expect(duplicateRetry == nil)
    #expect(unknownRetry == nil)
    #expect(state.deliveries[1].state == .unknown)
}

@Test func repliesRequireOriginalMailboxBotAndUnambiguousThread() {
    var state = ThreadState()
    let batch = state.enqueue("Task", in: group)
    let next = state.enqueue("Another task", in: Conversation(title: "Other conversation", bots: [a]))
    for delivery in batch + next { state.finish(delivery.id, .accepted) }
    func reply(_ mailbox: String, from: String = a.address, _ refs: [String]) -> Reply {
        Reply(id: "<reply@example.test>", mailbox: mailbox, from: from, references: refs, body: "Result")
    }
    let wrongMailbox = state.ingest(reply(b.sender, [batch[0].messageID]))
    let wrongBot = state.ingest(reply(a.sender, from: "other@example.test", [batch[0].messageID]))
    let ambiguousThread = state.ingest(reply(a.sender, [batch[0].messageID, next[0].messageID]))
    #expect(!wrongMailbox)
    #expect(!wrongBot)
    #expect(!ambiguousThread)
    let valid = reply(a.sender.uppercased(), [batch[0].messageID])
    let accepted = state.ingest(valid)
    let duplicate = state.ingest(valid)
    #expect(accepted)
    #expect(!duplicate)
    #expect(state.replies.map(\.deliveryID) == [batch[0].id])
    #expect(state.deliveries[1].state == .sent)
}

@Test func archivedThreadRoundTrips() throws {
    var state = ThreadState()
    let item = try #require(state.enqueue("Task", in: group).first)
    state.finish(item.id, .indeterminate)
    let archived = state.ingest(Reply(
        id: "<reply@example.test>", mailbox: item.sender, from: item.recipient,
        references: [item.messageID], body: "Done"
    ))
    #expect(archived)
    let restored = try JSONDecoder().decode(ThreadState.self, from: JSONEncoder().encode(state))
    #expect(restored.deliveries[0].state == .replied)
    #expect(restored.replies.first?.reply.body == "Done")
}

@Test func ambiguousReferencesDoNotAcknowledgeTheNewestMessage() throws {
    var state = ThreadState()
    let first = try #require(state.enqueue("First", in: group).first)
    let latest = try #require(state.enqueue("Latest", in: group).first)
    state.finish(first.id, .accepted)
    state.finish(latest.id, .accepted)
    let archived = state.ingest(Reply(
        id: "<chain@example.test>", mailbox: a.sender, from: a.address,
        references: [first.messageID, latest.messageID], body: "Latest result"
    ))
    #expect(!archived)
    #expect(state.replies.isEmpty)
    #expect(state.deliveries.filter { $0.sender == a.sender }.allSatisfy { $0.state == .sent })
}

@Test func directParentRequiresConsistentChatMailboxBotAndMarker() throws {
    var state = ThreadState()
    let chat = Conversation(title: "One", bots: [a])
    let first = try #require(state.enqueue("First", in: chat).first)
    let later = try #require(state.enqueue("Later", in: chat).first)
    let other = try #require(state.enqueue("Other", in: Conversation(title: "Two", bots: [a])).first)
    for delivery in [first, later, other] { state.finish(delivery.id, .accepted) }

    func reply(
        parent: String? = nil, references: [String] = [], subject: String? = nil,
        mailbox: String = a.sender, from: String = a.address
    ) -> Reply {
        Reply(
            id: "<reply@example.test>", mailbox: mailbox, from: from,
            references: references, body: "Answer to first", subject: subject, inReplyTo: parent ?? first.messageID
        )
    }
    for invalid in [
        reply(references: [other.messageID]), reply(subject: later.subject),
        reply(mailbox: b.sender), reply(from: "other@example.test"),
        reply(parent: "<unknown@example.test>", references: [first.messageID]),
    ] {
        let archived = state.ingest(invalid)
        #expect(!archived)
    }
    #expect(state.replies.isEmpty)
    #expect(state.deliveries.allSatisfy { $0.state == .sent })
    let archived = state.ingest(reply(references: [later.messageID, first.messageID]))
    #expect(archived)
    #expect(state.replies.first?.deliveryID == first.id)
    #expect(state.deliveries.map(\.state) == [.replied, .sent, .sent])
}

@Test func oldReplyWithoutDirectParentStillDecodes() throws {
    let old = #"{"id":"<old@example.test>","mailbox":"one@example.test","from":"bot@example.test","references":["<task@example.test>"],"body":"Done"}"#
    let reply = try JSONDecoder().decode(Reply.self, from: Data(old.utf8))
    #expect(reply.inReplyTo == nil)
    #expect(reply.references == ["<task@example.test>"])
}
