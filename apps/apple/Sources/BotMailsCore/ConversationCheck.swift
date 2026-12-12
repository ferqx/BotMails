import Foundation

/// One shared set of outstanding deliveries to the same Bot. A challenge
/// checks the result of routing. It must never be used to decide the route.
public struct ConversationCheck: Codable, Sendable {
    public enum Failure: Error { case invalidPair, invalidPlan, invalidJournal }

    public struct Step: Codable, Sendable {
        public let challengeID: UUID
        public let draft: ChatDraft
        public var challenge: ReplyChallenge { ReplyChallenge(runID: challengeID) }
    }

    public let botID: UUID
    public let steps: [Step]

    public init(first: Conversation, second: Conversation) throws {
        guard first.id != second.id, first.bots.count == 1, second.bots.count == 1,
              let bot = first.bots.first, let other = second.bots.first,
              bot.id == other.id, bot.sender == other.sender, bot.address == other.address,
              bot.sender != bot.address else { throw Failure.invalidPair }
        botID = bot.id
        steps = [first, first, second].map { chat in
            let id = UUID()
            let body = ReplyChallenge(runID: id).request
            return Step(challengeID: id, draft: ChatDraft(conversationID: chat.id, body: body))
        }
        try validate()
    }

    public func validate() throws {
        guard steps.count == 3,
              steps[0].draft.conversationID == steps[1].draft.conversationID,
              steps[0].draft.conversationID != steps[2].draft.conversationID,
              Set(steps.map(\.draft.id)).count == steps.count,
              Set(steps.map(\.challenge.code)).count == steps.count,
              steps.allSatisfy({ $0.draft.body == $0.challenge.request }) else { throw Failure.invalidPlan }
    }

    /// Index the actual routed history first, then verify each response against
    /// the specific parent task. Multiple deliveries or duplicate replies
    /// cannot inflate the verified count.
    public func receipts(in snapshot: ThreadState) throws -> [ConversationReceipt] {
        try validate()
        let history = ChatHistory(snapshot)
        let drafts = Set(steps.map(\.draft.id))
        guard snapshot.messages.count == snapshot.deliveries.count,
              Set(snapshot.messages.map(\.id)).count == snapshot.messages.count,
              snapshot.messages.allSatisfy({ drafts.contains($0.id) }) else { throw Failure.invalidJournal }
        var results: [ConversationReceipt] = []
        for step in steps {
            let draft = step.draft
            guard let message = snapshot.messages.first(where: { $0.id == draft.id }) else { continue }
            guard message.body == draft.body, message.conversationID == draft.conversationID,
                  let sent = message.createdAt, message.deliveryIDs.count == 1,
                  let id = message.deliveryIDs.first, let delivery = history.deliveries[id],
                  delivery.conversationID == draft.conversationID, delivery.body == draft.body
            else { throw Failure.invalidJournal }
            let events = history.events[draft.conversationID] ?? []
            for event in events {
                guard case .reply(let entry, let parent) = event, parent.id == draft.id else { continue }
                let reply = entry.reply
                guard entry.deliveryID == id, delivery.state == .replied,
                      ThreadState.address(reply.mailbox) == ThreadState.address(delivery.sender),
                      ThreadState.address(reply.from) == ThreadState.address(delivery.recipient),
                      let received = entry.archivedAt else { throw Failure.invalidJournal }
                guard step.challenge.classify(reply.body) != .different else { continue }
                results.append(ConversationReceipt(
                    id: entry.id, botID: botID, conversationID: draft.conversationID,
                    messageID: draft.id, deliveryID: id,
                    code: step.challenge.code, sentAt: sent, receivedAt: received,
                    direct: reply.inReplyTo == (delivery.providerMessageID ?? delivery.messageID)
                ))
                break
            }
        }
        guard Set(results.map(\.id)).count == results.count,
              Set(results.map(\.deliveryID)).count == results.count else { throw Failure.invalidJournal }
        return results
    }
}

/// Read-only summary for the matching chat. There are no credentials, email
/// addresses, quoted messages or free-form email content in this projection.
public struct ConversationReceipt: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let botID: UUID
    public let conversationID: UUID
    public let messageID: UUID
    public let deliveryID: UUID
    public let code: String
    public let sentAt: Date
    public let receivedAt: Date
    public let direct: Bool
    public internal(set) var answerMatched: Bool?
    public internal(set) var contextMatched: Bool?
    public internal(set) var attachments: [SavedAttachment]?
    public internal(set) var fileMatched: Bool?

    public var answer: String { answerMatched == false ? "Reply received" : "PONG \(code)" }
    public static let directory = "Live/ConversationChecks"
    public static let filename = "receipts.json"
}
