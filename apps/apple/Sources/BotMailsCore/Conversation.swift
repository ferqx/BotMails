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
    public var subject: String { "[BM-\(id.uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(20))]" }
    public var messageID: String { "<\(id.uuidString.lowercased())@botmails.local>" }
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

    public init(
        id: String, mailbox: String, from: String, references: [String], body: String,
        subject: String? = nil, inReplyTo: String? = nil
    ) {
        self.id = id
        self.mailbox = mailbox
        self.from = from
        self.inReplyTo = inReplyTo
        self.references = references
        self.subject = subject
        self.body = body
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

    mutating func enqueue(_ body: String, in conversation: Conversation, state: Delivery.State) -> [Delivery] {
        let content = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !conversation.bots.isEmpty else { return [] }
        var seen = Set<UUID>()
        let batch = conversation.bots.compactMap { bot -> Delivery? in
            guard seen.insert(bot.id).inserted else { return nil }
            return Delivery(
                id: UUID(), bot: bot.name, conversationID: conversation.id,
                sender: bot.sender, recipient: bot.address, body: content, state: state
            )
        }
        messages.append(.init(
            id: UUID(), conversationID: conversation.id, body: content, deliveryIDs: batch.map(\.id), createdAt: Date()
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

    mutating func beginQueuedDelivery(_ id: UUID) -> Delivery? {
        guard let index = deliveries.firstIndex(where: { $0.id == id && $0.state == .queued })
        else { return nil }
        deliveries[index].state = .sending
        return deliveries[index]
    }

    public mutating func retry(_ id: UUID) -> Delivery? {
        guard let index = deliveries.firstIndex(where: { $0.id == id && $0.state == .notSent })
        else { return nil }
        deliveries[index].state = .sending
        return deliveries[index]
    }

    @discardableResult
    public mutating func ingest(_ reply: Reply) -> Bool {
        let mailbox = Self.address(reply.mailbox)
        let from = Self.address(reply.from)
        guard !mailbox.isEmpty, !from.isEmpty, !reply.id.isEmpty,
              !replies.contains(where: { Self.address($0.reply.mailbox) == mailbox && $0.reply.id == reply.id })
        else { return false }
        guard let index = deliveryIndex(for: reply) else { return false }
        let delivery = deliveries[index]
        guard delivery.state != .notSent, delivery.state != .queued, reply.id != delivery.messageID else { return false }
        replies.append(.init(archiveID: UUID(), deliveryID: delivery.id, reply: reply))
        deliveries[index].state = .replied
        return true
    }

    /// Never infer a parent from local insertion order. Leave conflicting or ambiguous
    /// mail in the provider inbox; it cannot safely acknowledge any one delivery.
    private func deliveryIndex(for reply: Reply) -> Int? {
        let references = Set(reply.references)
        let referenced = deliveries.indices.filter { references.contains(deliveries[$0].messageID) }
        let tags = Set((reply.subject ?? "").matches(
            of: /\[BM-[a-fA-F0-9]{20}\]/.ignoresCase()
        ).map { $0.output.lowercased() })
        guard tags.count <= 1 else { return nil }
        let tagged = deliveries.indices.filter { tags.contains(deliveries[$0].subject.lowercased()) }
        guard tagged.count == tags.count else { return nil }

        let index: Int
        if let parent = reply.inReplyTo {
            guard let direct = deliveries.firstIndex(where: { $0.messageID == parent }),
                  tagged.isEmpty || tagged.first == direct else { return nil }
            index = direct
        } else if let tag = tagged.first {
            index = tag
        } else {
            guard referenced.count == 1, let match = referenced.first else { return nil }
            index = match
        }

        let mailbox = Self.address(reply.mailbox)
        let from = Self.address(reply.from)
        let chat = deliveries[index].conversationID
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
