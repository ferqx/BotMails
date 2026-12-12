import Foundation

/// A bounded, inert view of an explicitly selected exchange. No provider
/// identifiers, transport headers, account details or old mail are needed by
/// the app. A response can be correct on the wire and still need review.
public struct WorkTurn: Codable, Equatable, Identifiable, Sendable {
    public static let filename = "turns.json"
    public static let attachmentLimit = 256 * 1024
    public let id: UUID
    public let botID: UUID
    public let conversationID: UUID
    public let messageID: UUID
    public let deliveryID: UUID
    public let parentReplyID: UUID
    public let sentAt: Date
    public let receivedAt: Date
    public let title: String
    public let request: String
    public let response: String
    public let attachments: [SavedAttachment]

    public init(title: String, parentReplyID: UUID, delivery: Delivery, message: ThreadState.Message,
                entry: ThreadState.ArchivedReply, attachments: [SavedAttachment]) throws {
        let reply = entry.reply
        guard let owner = delivery.botID, let parent = delivery.providerMessageID,
              let thread = delivery.verifiedThreadID, delivery.thread?.gmailThreadID == thread,
              delivery.state == .replied, message.conversationID == delivery.conversationID,
              message.deliveryIDs == [delivery.id], entry.deliveryID == delivery.id,
              message.body == delivery.body, reply.inReplyTo == parent, reply.gmailThreadID == thread,
              ThreadState.address(reply.mailbox) == ThreadState.address(delivery.sender),
              ThreadState.address(reply.from) == ThreadState.address(delivery.recipient),
              let sent = message.createdAt, let received = entry.archivedAt,
              attachments.allSatisfy({ saved in
                  reply.attachments?.contains(where: { part in
                      saved.id == part.id && saved.name == part.name && saved.mimeType == part.mimeType
                  }) == true
              }) else { throw ConversationCheck.Failure.invalidJournal }
        id = entry.id
        botID = owner
        conversationID = message.conversationID
        messageID = message.id
        deliveryID = delivery.id
        self.parentReplyID = parentReplyID
        sentAt = sent
        receivedAt = received
        self.title = title
        request = message.body
        response = Self.newText(reply.body)
        self.attachments = attachments
        guard valid else { throw ConversationCheck.Failure.invalidJournal }
    }

    public var valid: Bool {
        Set([id, parentReplyID, messageID, deliveryID]).count == 4 && receivedAt >= sentAt &&
        !title.isEmpty && title.count <= 100 && !request.isEmpty && request.utf8.count <= 8192 &&
        response.count <= 3201 && attachments.count <= 1 &&
        attachments.allSatisfy { $0.belongs(to: id, in: conversationID) && $0.byteCount <= Self.attachmentLimit }
    }

    /// Only presentation is trimmed. Matching always uses the archived
    /// envelope, never a token, a link or an instruction inside the text.
    static func newText(_ value: String) -> String {
        var lines = [String]()
        for raw in value.prefix(16000).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(">") || line == "--" || line == "-----Original Message-----" ||
                line.hasPrefix("---------- Forwarded message") ||
                (line.hasPrefix("On ") && line.hasSuffix("wrote:")) ||
                line.hasSuffix("写道：") || line.hasSuffix("写道:") { break }
            lines.append(String(raw))
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count <= 3200 ? text : String(text.prefix(3200)) + "…"
    }
}
