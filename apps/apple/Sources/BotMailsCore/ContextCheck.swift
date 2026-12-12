import Foundation

/// Test memory separately from delivery. Only a new code is sent. The Bot
/// must recover the earlier code from its own conversation.
public struct ContextCheck: Codable, Sendable {
    public static let fileLimit = 32 * 1024

    public struct Step: Codable, Sendable {
        public let previous: ConversationReceipt
        public let challengeID: UUID
        public var code: String { ReplyChallenge(runID: challengeID).code }
        public var request: String {
            "Please send an email reply in this same Dotmail thread using Reply. " +
            "Find the eight-character code in your earlier PONG reply in THIS thread only. " +
            "On the first line of your new reply write PONG followed by one space and the NEW code \(code). " +
            "On the second line write PREVIOUS followed by one space and the earlier code, or UNKNOWN if unavailable. " +
            "Please create and attach one small UTF-8 plain text file named receipt.txt containing only those two lines. " +
            "Use a real email attachment, no links or other files. If attachments are unavailable, please still send " +
            "the reply with both lines. Your usual automatic quotation and signature are fine."
        }

        private func lines(_ text: String) -> [String] {
            text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}"))
                .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }
        private var expected: [String] { ["PONG \(code)", "PREVIOUS \(previous.code)"] }

        public func matchesFile(_ bytes: Data) -> Bool {
            guard bytes.count <= ContextCheck.fileLimit,
                  let text = String(data: bytes, encoding: .utf8) else { return false }
            return lines(text) == expected
        }

        public func receipt(in snapshot: ThreadState, file: SavedAttachment? = nil,
                            fileMatches: Bool? = nil) throws -> ConversationReceipt? {
            let sent = snapshot.deliveries.filter { $0.conversationID == previous.conversationID }
            guard sent.count == 1, let delivery = sent.first,
                  delivery.botID == previous.botID, delivery.body == request,
                  delivery.rootDeliveryID == previous.deliveryID,
                  let link = delivery.thread, link.validForGmail,
                  delivery.verifiedThreadID == link.gmailThreadID,
                  let parent = delivery.providerMessageID,
                  let task = snapshot.messages.first(where: { $0.deliveryIDs == [delivery.id] }),
                  task.conversationID == previous.conversationID, task.body == request, let started = task.createdAt
            else { throw ConversationCheck.Failure.invalidJournal }
            guard let entry = snapshot.replies.first(where: { $0.deliveryID == delivery.id }) else { return nil }
            guard entry.reply.inReplyTo == parent, entry.reply.gmailThreadID == delivery.verifiedThreadID,
                  ThreadState.address(entry.reply.mailbox) == delivery.sender,
                  ThreadState.address(entry.reply.from) == delivery.recipient,
                  let received = entry.archivedAt else { throw ConversationCheck.Failure.invalidJournal }
            var receipt = ConversationReceipt(id: entry.id, botID: previous.botID,
                conversationID: previous.conversationID, messageID: task.id, deliveryID: delivery.id,
                code: code, sentAt: started, receivedAt: received, direct: true)
            let response = lines(entry.reply.body)
            receipt.answerMatched = response.first == expected.first
            receipt.contextMatched = Array(response.prefix(2)) == expected
            if let file {
                guard file.belongs(to: receipt), entry.reply.attachments?.contains(where: {
                    $0.id == file.id && $0.name == file.name && $0.mimeType == file.mimeType
                }) == true else { throw ConversationCheck.Failure.invalidJournal }
                receipt.attachments = [file]
                receipt.fileMatched = fileMatches
            }
            return receipt
        }
    }

    public let sourceID: UUID
    public let steps: [Step]

    public init(sourceID: UUID, receipts: [ConversationReceipt]) throws {
        guard receipts.count == 3 else { throw ConversationCheck.Failure.invalidPlan }
        self.sourceID = sourceID
        steps = [receipts[0], receipts[2]].map { Step(previous: $0, challengeID: UUID()) }
        try validate(receipts: receipts)
    }

    public func validate(receipts: [ConversationReceipt]) throws {
        guard receipts.count == 3, steps.count == 2, steps.map(\.previous) == [receipts[0], receipts[2]],
              receipts[0].conversationID == receipts[1].conversationID,
              receipts[0].conversationID != receipts[2].conversationID,
              Set(receipts.map(\.botID)).count == 1, steps.allSatisfy({ $0.previous.direct }),
              Set(receipts.map(\.code) + steps.map(\.code)).count == 5,
              steps.allSatisfy({ step in !receipts.contains { step.request.contains($0.code) } })
        else { throw ConversationCheck.Failure.invalidPlan }
    }
}
