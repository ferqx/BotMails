import BotMailsCore
import Foundation
import Testing

private struct AcceptCheck: MailTransport {
    func send(_ delivery: Delivery) async -> ThreadState.SendResult { .accepted }
}

private struct PairFixture {
    let bot = Bot(name: "Echo", address: "echo@example.test", sender: "member@example.test")
    var chat: Conversation { Conversation(title: "Same title", bots: [bot]) }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("journal.json")

    func prepare() async throws -> (ConversationCheck, DeliveryJournal, [Delivery]) {
        let a = chat
        let b = chat
        let check = try ConversationCheck(first: a, second: b)
        let journal = try DeliveryJournal(file: file)
        for (index, step) in check.steps.enumerated() {
            let route = step.draft.conversationID == a.id ? a : b
            let ids = try await journal.enqueue(step.draft, in: route)
            let id = try #require(ids.first)
            try await journal.dispatch(ids, using: AcceptCheck())
            #expect(try await journal.recordSentMessageID("<sent-\(index)@example.test>", for: id))
        }
        return (check, journal, await journal.snapshot().deliveries)
    }
}

@Test func sameBotSameTitleLateRepliesRemainInTheirOriginalChats() async throws {
    let fixture = PairFixture()
    defer { try? FileManager.default.removeItem(at: fixture.file.deletingLastPathComponent()) }
    let (plan, journal, routes) = try await fixture.prepare()
    let a = routes[0].conversationID
    let b = routes[2].conversationID
    #expect(a != b)
    #expect(routes[1].conversationID == a)
    #expect(Set(routes.map(\.sender)).count == 1)
    #expect(Set(routes.map(\.recipient)).count == 1)
    #expect(routes[0].subject == routes[1].subject && routes[0].subject != routes[2].subject)
    #expect(routes[1].thread?.inReplyTo == routes[0].providerMessageID)
    #expect(routes[2].thread == nil)
    for index in [2, 1, 0] {
        let route = routes[index]
        let item = plan.steps[index]
        let reply = Reply(id: "<reply-\(index)@example.test>", mailbox: route.sender, from: route.recipient,
                          references: [try #require(route.providerMessageID)],
                          body: item.challenge.expected + "\n\n> " + item.challenge.request,
                          subject: "Re: " + route.subject, inReplyTo: route.providerMessageID)
        #expect(try await journal.ingest(reply))
        #expect(try await !journal.ingest(reply))
        #expect(try plan.receipts(in: await journal.snapshot()).count == 3 - index)
    }
    let reopened = try DeliveryJournal.readSnapshot(at: fixture.file)
    let history = ChatHistory(reopened)
    #expect(history.replies[a]?.map(\.deliveryID) == [routes[1].id, routes[0].id])
    #expect(history.replies[b]?.map(\.deliveryID) == [routes[2].id])
    let receipts = try plan.receipts(in: reopened)
    #expect(receipts.map(\.conversationID) == [a, a, b])
    #expect(receipts.map(\.messageID) == plan.steps.map(\.draft.id))
    #expect(receipts.map(\.answer) == plan.steps.map(\.challenge.expected))
    #expect(receipts.allSatisfy { $0.direct })
    let summary = String(decoding: try JSONEncoder().encode(receipts), as: UTF8.self)
    #expect(!summary.contains("@") && !summary.contains(plan.steps[0].challenge.request))
}

@Test func challengeNeverSelectsTheReceivingConversation() async throws {
    let fixture = PairFixture()
    defer { try? FileManager.default.removeItem(at: fixture.file.deletingLastPathComponent()) }
    let (plan, journal, routes) = try await fixture.prepare()
    let a = routes[0]
    let b = routes[2]
    let answerForA = plan.steps[0].challenge.expected
    func response(_ id: String, parent: String?, references: [String] = [], subject: String? = nil) -> Reply {
        Reply(id: id, mailbox: a.sender, from: a.recipient, references: references, body: answerForA,
              subject: subject, inReplyTo: parent)
    }
    #expect(try await !journal.ingest(response("no-parent", parent: nil)))
    #expect(try await !journal.ingest(response("conflicting-tag", parent: a.providerMessageID, subject: b.subject)))
    #expect(try await !journal.ingest(response("cross-chat", parent: a.providerMessageID, references: [b.messageID])))
    #expect(try await journal.ingest(response("wrong-code", parent: b.providerMessageID)))
    let snapshot = await journal.snapshot()
    #expect(snapshot.replies.map(\.deliveryID) == [b.id])
    #expect(ChatHistory(snapshot).replies[a.conversationID] == nil)
    #expect(try plan.receipts(in: snapshot).isEmpty)
}

@Test func multiChatCheckRequiresTwoDistinctDirectRoutesToOneBot() {
    let fixture = PairFixture()
    let a = fixture.chat
    let changed = Bot(id: fixture.bot.id, name: "Echo", address: fixture.bot.address, sender: "other@example.test")
    let different = Bot(name: "Echo", address: fixture.bot.address, sender: fixture.bot.sender)
    for invalid in [a, Conversation(title: "Group", bots: [fixture.bot, different]),
                    Conversation(title: "Second", bots: [different]), Conversation(title: "Changed", bots: [changed])] {
        #expect(throws: ConversationCheck.Failure.invalidPair) {
            try ConversationCheck(first: a, second: invalid)
        }
    }
}
