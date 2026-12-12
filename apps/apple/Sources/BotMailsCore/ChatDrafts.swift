import Foundation

/// Every edit has a new ID, even if a user changes the text and then changes it back.
/// Once submitted, that ID identifies the message in the journal.
public struct ChatDraft: Identifiable, Codable, Sendable {
    public let id: UUID
    public let conversationID: UUID
    public let body: String
    public let editedAt: Date

    public init(conversationID: UUID, body: String) {
        id = UUID()
        self.conversationID = conversationID
        self.body = body
        editedAt = Date()
    }

    public var canSend: Bool {
        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Kept outside the delivery journal so editing never rewrites message history.
public struct ChatDrafts: Sendable {
    private var values: [UUID: ChatDraft] = [:]

    public init() {}

    public init(file: URL, messages: [ThreadState.Message]) throws {
        do {
            let saved = try JSONDecoder().decode([ChatDraft].self, from: Data(contentsOf: file))
            // A quit after the journal commit but before clearing the draft must not
            // restore an already submitted message to the composer.
            let submitted = Set(messages.map(\.id))
            for draft in saved where !submitted.contains(draft.id) {
                values[draft.conversationID] = draft
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {}
    }

    public subscript(_ conversationID: UUID) -> ChatDraft? { values[conversationID] }

    public mutating func edit(_ body: String, in conversationID: UUID) {
        guard body != values[conversationID]?.body else { return }
        values[conversationID] = body.isEmpty ? nil : ChatDraft(conversationID: conversationID, body: body)
    }

    public mutating func didCommit(_ submitted: ChatDraft) {
        guard values[submitted.conversationID]?.id == submitted.id else { return }
        values[submitted.conversationID] = nil
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(values.values)).write(to: file, options: .atomic)
    }
}
