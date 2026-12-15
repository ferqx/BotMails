import Foundation

/// Index a snapshot once. Arrival order affects presentation, never reply routing.
public struct ChatHistory: Sendable {
    public enum Event: Identifiable, Sendable {
        case message(ThreadState.Message)
        case reply(ThreadState.ArchivedReply, parent: ThreadState.Message)
        case receipt(ConversationReceipt)
        case workRequest(WorkTurn)
        case workReply(WorkTurn)

        public var id: UUID {
            switch self {
            case .message(let message): message.id
            case .reply(let entry, _): entry.id
            case .receipt(let receipt): receipt.id
            case .workRequest(let turn): turn.messageID
            case .workReply(let turn): turn.id
            }
        }

        public var date: Date? {
            switch self {
            case .message(let message): message.createdAt
            case .reply(let entry, let parent): entry.archivedAt ?? parent.createdAt
            case .receipt(let receipt): receipt.receivedAt
            case .workRequest(let turn): turn.sentAt
            case .workReply(let turn): turn.receivedAt
            }
        }

        public var isReply: Bool {
            switch self {
            case .message, .workRequest: false
            case .reply, .receipt, .workReply: true
            }
        }
    }

    public private(set) var deliveries: [UUID: Delivery] = [:]
    public private(set) var events: [UUID: [Event]] = [:]
    public private(set) var replies: [UUID: [ThreadState.ArchivedReply]] = [:]
    public private(set) var latestReplyChatID: UUID?

    public init(_ snapshot: ThreadState, email: ThreadState? = nil) {
        let sources = [snapshot, email].compactMap { $0 }
        for delivery in sources.flatMap(\.deliveries) { deliveries[delivery.id] = delivery }
        var parents: [UUID: ThreadState.Message] = [:]
        for message in sources.flatMap(\.messages) {
            events[message.conversationID, default: []].append(.message(message))
            for id in message.deliveryIDs { parents[id] = message }
        }
        let incoming = sources.flatMap(\.replies)
        for entry in email == nil ? incoming : incoming.sorted(by: {
            ($0.archivedAt ?? .distantPast) < ($1.archivedAt ?? .distantPast)
        }) {
            guard let parent = parents[entry.deliveryID] else { continue }
            let chatID = parent.conversationID
            latestReplyChatID = chatID
            replies[chatID, default: []].append(entry)
            events[chatID, default: []].append(.reply(entry, parent: parent))
        }
        // Older journals lack arrival dates. Keep those replies with their parent.
        for id in events.keys {
            events[id]?.sort { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
        }
    }
}
