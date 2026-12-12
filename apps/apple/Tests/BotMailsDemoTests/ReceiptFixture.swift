import BotMailsCore
import Foundation

/// Use the real journal and projection with an entirely local transport.
/// The last request gets its answer first.
struct ReceiptFixture {
    private struct Accept: MailTransport {
        func send(_ delivery: Delivery) async -> ThreadState.SendResult { .accepted }
    }

    let rows: [ConversationReceipt]
    let directory: URL
    let file: URL

    init(in root: URL, first: Conversation, second: Conversation) async throws {
        directory = root.appendingPathComponent("summaries")
        let run = directory.appendingPathComponent(UUID().uuidString)
        file = run.appendingPathComponent(ConversationReceipt.filename)
        let check = try ConversationCheck(first: first, second: second)
        let journal = try DeliveryJournal(file: run.appendingPathComponent("journal.json"))
        for step in check.steps {
            let chat = step.draft.conversationID == first.id ? first : second
            let ids = try await journal.enqueue(step.draft, in: chat)
            try await journal.dispatch(ids, using: Accept())
        }
        let sent = await journal.snapshot()
        guard sent.deliveries.count == 3 else { throw ConversationCheck.Failure.invalidJournal }
        for (delivery, step) in zip(sent.deliveries, check.steps).reversed() {
            let reply = Reply(id: "<\(UUID().uuidString)@example.test>", mailbox: delivery.sender,
                              from: delivery.recipient, references: [delivery.messageID],
                              body: step.challenge.expected, inReplyTo: delivery.messageID)
            guard try await journal.ingest(reply) else { throw ConversationCheck.Failure.invalidJournal }
        }
        rows = try check.receipts(in: await journal.snapshot())
        guard rows.count == 3 else { throw ConversationCheck.Failure.invalidJournal }
        try save(rows)
    }

    func save(_ summaries: [ConversationReceipt]) throws {
        try JSONEncoder().encode(summaries).write(to: file, options: .atomic)
    }

    private func store(_ data: Data, name: String, mime: String, reply: UUID, chat: UUID) throws -> SavedAttachment {
        let part = try JSONSerialization.data(withJSONObject: [
            "id": UUID().uuidString, "name": name, "mimeType": mime, "byteCount": data.count, "path": [0]
        ])
        let source = try JSONDecoder().decode(ReplyAttachment.self, from: part)
        return try SavedAttachment(attachment: source, data: data, replyID: reply,
                                   conversationID: chat, directory: file.deletingLastPathComponent())
    }

    var workFile: URL { file.deletingLastPathComponent().appendingPathComponent(WorkTurn.filename) }

    /// This fixture writes only synthetic summaries. No account or live archive is needed.
    func saveWorkTurns() throws -> [WorkTurn] {
        var turns = [WorkTurn]()
        let start = rows.map(\.receivedAt).max() ?? .now
        for i in 0..<4 {
            let inventory = i.isMultiple(of: 2)
            let row = rows[inventory ? 0 : 2]
            let id = UUID()
            let sent = start.addingTimeInterval(Double(i * 2 + 1))
            let parent = i < 2 ? row.id : turns[i - 2].id
            var attachments = [SavedAttachment]()
            if i == 2 {
                attachments = [try store(Data("Depot,Boxes,Cost\nNorth,12,25.05\nSouth,28,44.18\n".utf8),
                    name: "Inventory.csv", mime: "text/csv", reply: id, chat: row.conversationID)]
            } else if i == 3 {
                let text = "# Training\n\n| Topic | Instructions | Result |\n|---|---|---|\n" +
                    "| First visit | Read the handbook. | Ready |\n| Returning | Check for updates. | Ready |"
                attachments = [try store(Data(text.utf8), name: "Handbook.md", mime: "text/markdown",
                                         reply: id, chat: row.conversationID)]
            }
            let fields: [String: Any] = [
                "id": id.uuidString, "conversationID": row.conversationID.uuidString, "botID": row.botID.uuidString,
                "messageID": UUID().uuidString, "deliveryID": UUID().uuidString, "parentReplyID": parent.uuidString,
                "sentAt": sent.timeIntervalSinceReferenceDate, "receivedAt": sent.timeIntervalSinceReferenceDate + 1,
                "title": inventory ? "Inventory" : "Training",
                "request": i < 2 ? "Prepare the first draft." : "Include the second location too.",
                "response": i < 2 ? "Draft ready." : "The revised document is attached. " +
                    String(repeating: "Details are grouped by location. ", count: 5) + "End of revision.",
                "attachments": try JSONSerialization.jsonObject(with: JSONEncoder().encode(attachments))
            ]
            let raw = try JSONSerialization.data(withJSONObject: fields)
            turns.append(try JSONDecoder().decode(WorkTurn.self, from: raw))
        }
        try JSONEncoder().encode(Array(turns.reversed())).write(to: workFile, options: .atomic)
        return turns
    }

    /// Exercise the same on-disk boundary as an independently saved run.
    /// Give the two chats different contents under an identical filename.
    func saveAttachments() throws -> [SavedAttachment] {
        let encoded = try JSONEncoder().encode(rows)
        guard var records = try JSONSerialization.jsonObject(with: encoded) as? [[String: Any]] else {
            throw ConversationCheck.Failure.invalidJournal
        }
        var saved: [SavedAttachment] = []
        for index in [0, 2] {
            let row = rows[index]
            let data = Data((row.answer + "\n").utf8)
            let attachment = try store(data, name: "receipt.txt", mime: "text/plain", reply: row.id,
                                       chat: row.conversationID)
            records[index]["attachments"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([attachment]))
            saved.append(attachment)
        }
        try JSONSerialization.data(withJSONObject: records).write(to: file, options: .atomic)
        return saved
    }
}
