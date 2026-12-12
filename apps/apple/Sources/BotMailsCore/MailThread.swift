import Foundation

/// Gmail's message resource, RFC Message-ID and thread id are distinct.
/// Only metadata fetched from the authenticated sender's sent copy can
/// supply an anchor for an outbound Gmail reply.
public struct GmailSentCopy: Equatable, Sendable {
    public let deliveryID: UUID
    public let messageID: String
    public let threadID: String
}

/// One email conversation per local chat, Bot and immutable mailbox pair.
/// Keep the root across turns. Never copy a remote References header,
/// subject, recipient or quoted message into an outgoing message.
public struct MailThread: Codable, Equatable, Sendable {
    public let rootDeliveryID: UUID
    public let references: [String]
    public let gmailThreadID: String?
    public var inReplyTo: String? { references.last }

    static func validMessageID(_ value: String) -> Bool {
        value.utf8.count <= 900 && value.wholeMatch(of: /<[\x21-\x3B\x3D\x3F-\x7E]+>/) != nil
    }

    static func validResourceID(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 1024 && value.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil
    }

    var validForGmail: Bool {
        guard let gmailThreadID, Self.validResourceID(gmailThreadID),
              !references.isEmpty, references.count <= 32,
              Set(references).count == references.count else { return false }
        return references.allSatisfy(Self.validMessageID)
    }

    init(parent: Delivery, reply: Reply?, copy: GmailSentCopy? = nil) {
        rootDeliveryID = parent.rootDeliveryID
        gmailThreadID = copy?.threadID ?? parent.verifiedThreadID
        let parentID = copy?.messageID ?? parent.providerMessageID ?? parent.messageID
        var chain = parent.thread?.references ?? []
        chain.append(parentID)
        // Continue through a known Bot response. A synthetic fallback id,
        // unrelated address or unverified ancestor cannot become a mail header.
        if let reply, reply.inReplyTo == parentID,
           ThreadState.address(reply.mailbox) == ThreadState.address(parent.sender),
           ThreadState.address(reply.from) == ThreadState.address(parent.recipient),
           reply.gmailThreadID == nil || reply.gmailThreadID == gmailThreadID,
           Self.validMessageID(reply.id), !chain.contains(reply.id) {
            chain.append(reply.id)
        }
        // Keep the root and the nearest parents when the conversation is long.
        if chain.count > 32 { chain.removeSubrange(1..<(chain.count - 31)) }
        references = chain
    }
}
