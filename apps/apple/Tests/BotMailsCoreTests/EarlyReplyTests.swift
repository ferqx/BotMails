import BotMailsCore
import Testing

@Test func matchedReplyBeforeSendAcknowledgementStaysReplied() throws {
    var state = ThreadState()
    let group = Conversation(title: "Review", bots: [
        Bot(name: "Reader", address: "bot@example.test", sender: "sender@example.test"),
    ])
    let batch = state.enqueue("Review this", in: group)
    let delivery = try #require(batch.first)
    let reply = Reply(
        id: "<fast@example.test>", mailbox: delivery.sender, from: delivery.recipient,
        references: [delivery.messageID], body: "Result"
    )
    let accepted = state.ingest(reply)
    state.finish(delivery.id, .indeterminate)
    state.recoverInterruptedSends()
    #expect(accepted)
    #expect(state.deliveries.first?.state == .replied)
    #expect(state.replies.count == 1)
}
