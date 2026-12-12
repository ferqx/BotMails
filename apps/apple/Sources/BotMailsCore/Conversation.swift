import Foundation

public struct Bot: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let address: String
    public let sender: String

    public init(id: UUID = UUID(), name: String, address: String, sender: String) {
        self.id = id
        self.name = name
        self.address = address
        self.sender = sender
    }
}

public struct Conversation: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let bots: [Bot]

    public init(id: UUID = UUID(), title: String, bots: [Bot]) {
        self.id = id
        self.title = title
        self.bots = bots
    }
}

public struct Delivery: Identifiable, Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case queued, sending, sent, notSent, unknown, replied
    }

    public let id: UUID
    public let bot: String
    public let conversationID: UUID
    public let sender: String
    public let recipient: String
    public let body: String
    public var state: State
    public let botID: UUID?
    public fileprivate(set) var thread: MailThread?
    public fileprivate(set) var providerMessageID: String?
    public fileprivate(set) var verifiedThreadID: String?
    public var rootDeliveryID: UUID { thread?.rootDeliveryID ?? id }
    public var subject: String { "[BM-\(rootDeliveryID.uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(20))]" }
    public var messageID: String { "<\(id.uuidString.lowercased())@botmails.local>" }

    fileprivate func hasMessageID(_ value: String) -> Bool {
        messageID == value || providerMessageID == value
    }
}

public struct Reply: Identifiable, Codable, Sendable {
    public let id: String
    public let mailbox: String
    public let from: String
    /// The direct parent is distinct from the References ancestry. Older journal entries omit it.
    public let inReplyTo: String?
    public let references: [String]
    public let subject: String?
    public let body: String
    public let gmailThreadID: String?
    public let gmailMessageID: String?
    public let attachments: [ReplyAttachment]?

    public init(
        id: String, mailbox: String, from: String, references: [String], body: String,
        subject: String? = nil, inReplyTo: String? = nil, gmailThreadID: String? = nil,
        gmailMessageID: String? = nil, attachments: [ReplyAttachment]? = nil
    ) {
        self.id = id
        self.mailbox = mailbox
        self.from = from
        self.inReplyTo = inReplyTo
        self.references = references
        self.subject = subject
        self.body = body
        self.gmailThreadID = gmailThreadID
        self.gmailMessageID = gmailMessageID
        self.attachments = attachments
    }
}

public struct ThreadState: Codable, Sendable {
    public struct Message: Identifiable, Codable, Sendable {
        public let id: UUID
        public let conversationID: UUID
        public let body: String
        public let deliveryIDs: [UUID]
        public let createdAt: Date?
    }

    public struct ArchivedReply: Identifiable, Codable, Sendable {
        public var id: UUID { archiveID }
        public let archiveID: UUID
        public let deliveryID: UUID
        public let reply: Reply
        public let archivedAt: Date?
    }

    public enum SendResult: Sendable {
        case accepted, notStarted, indeterminate
    }

    public private(set) var messages: [Message] = []
    public private(set) var deliveries: [Delivery] = []
    public private(set) var replies: [ArchivedReply] = []

    public init() {}

    @discardableResult
    public mutating func enqueue(_ body: String, in conversation: Conversation) -> [Delivery] {
        enqueue(body, in: conversation, state: .sending)
    }

    mutating func enqueue(_ body: String, in conversation: Conversation, state: Delivery.State,
                          messageID: UUID = UUID(), continuation: MailThread? = nil) -> [Delivery] {
        let content = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !conversation.bots.isEmpty else { return [] }
        var seen = Set<UUID>()
        let batch = conversation.bots.compactMap { bot -> Delivery? in
            guard seen.insert(bot.id).inserted else { return nil }
            let previous = deliveries.last {
                $0.conversationID == conversation.id && $0.botID == bot.id &&
                Self.address($0.sender) == Self.address(bot.sender) &&
                Self.address($0.recipient) == Self.address(bot.address) && $0.state != .notSent
            }
            let thread = previous.map { parent in
                MailThread(parent: parent, reply: replies.last { $0.deliveryID == parent.id }?.reply)
            } ?? continuation
            return Delivery(
                id: UUID(), bot: bot.name, conversationID: conversation.id,
                sender: bot.sender, recipient: bot.address, body: content, state: state,
                botID: bot.id, thread: thread
            )
        }
        messages.append(.init(
            id: messageID, conversationID: conversation.id, body: content, deliveryIDs: batch.map(\.id), createdAt: Date()
        ))
        deliveries.append(contentsOf: batch)
        return batch
    }

    public mutating func finish(_ id: UUID, _ result: SendResult) {
        guard let index = deliveries.firstIndex(where: { $0.id == id && $0.state == .sending })
        else { return }
        switch result {
        case .accepted: deliveries[index].state = .sent
        case .notStarted: deliveries[index].state = .notSent
        case .indeterminate: deliveries[index].state = .unknown
        }
    }

    public mutating func recoverInterruptedSends() {
        for index in deliveries.indices {
            switch deliveries[index].state {
            case .queued: deliveries[index].state = .notSent
            case .sending: deliveries[index].state = .unknown
            default: break
            }
        }
    }

    /// The transport has checked the original sent copy, including its recipient
    /// and delivery marker. Never learn a new parent identifier from incoming mail.
    mutating func recordSentMessageID(_ value: String, for id: UUID) -> Bool {
        guard MailThread.validMessageID(value),
              let index = deliveries.firstIndex(where: { $0.id == id }),
              deliveries[index].state == .sent || deliveries[index].state == .replied,
              deliveries[index].providerMessageID == nil,
              !deliveries.contains(where: { $0.hasMessageID(value) }) else { return false }
        deliveries[index].providerMessageID = value
        return true
    }

    mutating func recordSentCopy(_ copy: GmailSentCopy) -> Bool {
        guard let index = deliveries.firstIndex(where: { $0.id == copy.deliveryID }),
              MailThread.validMessageID(copy.messageID), MailThread.validResourceID(copy.threadID)
        else { return false }
        let current = deliveries[index]
        guard current.state == .sent || current.state == .replied,
              current.providerMessageID == nil || current.providerMessageID == copy.messageID,
              current.verifiedThreadID == nil || current.verifiedThreadID == copy.threadID,
              current.thread == nil || current.thread?.gmailThreadID == copy.threadID,
              !deliveries.contains(where: {
                  $0.id != current.id && ($0.hasMessageID(copy.messageID) ||
                    ($0.sender == current.sender && $0.verifiedThreadID == copy.threadID &&
                     $0.rootDeliveryID != current.rootDeliveryID))
              }) else { return false }
        deliveries[index].providerMessageID = copy.messageID
        deliveries[index].verifiedThreadID = copy.threadID
        return true
    }

    mutating func beginQueuedDelivery(_ id: UUID) -> Delivery? {
        guard let index = deliveries.firstIndex(where: { $0.id == id && $0.state == .queued })
        else { return nil }
        resolveThread(beforeAttemptAt: index)
        deliveries[index].state = .sending
        return deliveries[index]
    }

    public mutating func retry(_ id: UUID) -> Delivery? {
        guard let index = deliveries.firstIndex(where: { $0.id == id && $0.state == .notSent })
        else { return nil }
        resolveThread(beforeAttemptAt: index)
        deliveries[index].state = .sending
        return deliveries[index]
    }

    /// Two turns can be committed before the first provider acknowledgement.
    /// Resolve an incomplete link immediately before dispatch. Never replace
    /// an already verified parent, or look up the Bot's current settings.
    private mutating func resolveThread(beforeAttemptAt index: Int) {
        let item = deliveries[index]
        guard let botID = item.botID, item.thread?.gmailThreadID == nil else { return }
        func sameRoute(_ other: Delivery) -> Bool {
            other.id != item.id && item.conversationID == other.conversationID && other.botID == botID &&
                Self.address(item.sender) == Self.address(other.sender) &&
                Self.address(item.recipient) == Self.address(other.recipient)
        }
        let earlier = deliveries[..<index].last { sameRoute($0) && $0.state != .notSent }
        let established = deliveries.last { sameRoute($0) && $0.verifiedThreadID != nil }
        if let parent = earlier ?? established {
            let reply = replies.last { $0.deliveryID == parent.id }?.reply
            deliveries[index].thread = MailThread(parent: parent, reply: reply)
        } else if let root = item.thread?.rootDeliveryID, deliveries.contains(where: {
            $0.id == root && $0.state == .notSent && sameRoute($0)
        }) {
            // No provider attempt ever started for the old root.
            deliveries[index].thread = nil
        }
    }

    @discardableResult
    public mutating func ingest(_ reply: Reply) -> Bool {
        let mailbox = Self.address(reply.mailbox)
        let from = Self.address(reply.from)
        guard !mailbox.isEmpty, !from.isEmpty, !reply.id.isEmpty,
              !deliveries.contains(where: { $0.hasMessageID(reply.id) }),
              !replies.contains(where: {
                  Self.address($0.reply.mailbox) == mailbox &&
                      ($0.reply.id == reply.id ||
                       (reply.gmailMessageID != nil && $0.reply.gmailMessageID == reply.gmailMessageID))
              })
        else { return false }
        guard let index = deliveryIndex(for: reply) else { return false }
        let delivery = deliveries[index]
        guard delivery.state != .notSent, delivery.state != .queued else { return false }
        replies.append(.init(archiveID: UUID(), deliveryID: delivery.id, reply: reply, archivedAt: Date()))
        deliveries[index].state = .replied
        return true
    }

    /// Never infer a parent from local insertion order. Leave conflicting or ambiguous
    /// mail in the provider inbox; it cannot safely acknowledge any one delivery.
    private func deliveryIndex(for reply: Reply) -> Int? {
        let references = Set(reply.references)
        let referenced = deliveries.indices.filter { index in
            let delivery = deliveries[index]
            return references.contains(delivery.messageID) ||
                delivery.providerMessageID.map(references.contains) == true
        }
        let tags = Set((reply.subject ?? "").matches(
            of: /\[BM-[a-fA-F0-9]{20}\]/.ignoresCase()
        ).map { $0.output.lowercased() })
        guard tags.count <= 1 else { return nil }
        let tagged = deliveries.indices.filter { tags.contains(deliveries[$0].subject.lowercased()) }
        guard tags.isEmpty || !tagged.isEmpty else { return nil }

        let index: Int
        if let parent = reply.inReplyTo {
            guard let direct = deliveries.firstIndex(where: { $0.hasMessageID(parent) }),
                  tagged.isEmpty || tagged.contains(direct) else { return nil }
            index = direct
        } else if referenced.count == 1, let match = referenced.first {
            guard tagged.isEmpty || tagged.contains(match) else { return nil }
            index = match
        } else {
            // A thread marker alone cannot identify one of its multiple turns.
            guard referenced.isEmpty, tagged.count == 1, let match = tagged.first,
                  deliveries[match].thread == nil else { return nil }
            index = match
        }

        let mailbox = Self.address(reply.mailbox)
        let from = Self.address(reply.from)
        let chat = deliveries[index].conversationID
        if let actual = reply.gmailThreadID,
           let expected = deliveries[index].verifiedThreadID ?? deliveries[index].thread?.gmailThreadID,
           actual != expected { return nil }
        let knownParents = Set(replies.filter { references.contains($0.reply.id) }.map(\.deliveryID))
        guard !deliveries.contains(where: {
            knownParents.contains($0.id) && ($0.conversationID != chat ||
                Self.address($0.sender) != mailbox || Self.address($0.recipient) != from)
        }) else { return nil }
        guard (referenced + [index]).allSatisfy({
            let delivery = deliveries[$0]
            return delivery.conversationID == chat &&
                Self.address(delivery.sender) == mailbox &&
                Self.address(delivery.recipient) == from
        }) else { return nil }
        return index
    }

    static func address(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
