@testable import BotMailsDemo
import BotMailsCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

/// An isolated HTTP fixture that rewrites each RFC Message-ID, as a provider
/// can do, and checks the exact account selected by each operation.
private actor ThreadMailbox: GmailAccessTokens {
    struct Posted: Sendable {
        let id: String
        let parent: String?
        let references: String?
        let subject: String
        let body: String
        let threadID: String
        let reused: Bool
    }
    private(set) var posted: [Posted] = []
    private(set) var downloads: [String] = []
    private(set) var fetched: [String] = []
    private var sent: [String: Data] = [:]
    private var inbox: [String: (thread: String, json: Data)] = [:]
    private var content: [String: Data] = [:]
    private let sender = "reader@example.test"

    func accessToken(for mailbox: String) throws -> String {
        guard mailbox == sender else { throw GmailTransport.Failure.invalidMailbox }
        return "offline"
    }

    func add(_ name: String, delivery: Delivery, answer: String, file: Data, inline: Bool,
             extraParts: Bool = false, onlyFile: Bool = false) throws {
        let parent = try #require(delivery.providerMessageID)
        let threadID = try #require(delivery.verifiedThreadID)
        let headers = [
            ["name": "Message-ID", "value": "<\(name)@example.test>"],
            ["name": "Subject", "value": "Re: " + delivery.subject],
            ["name": "From", "value": delivery.recipient],
            ["name": "In-Reply-To", "value": parent],
            ["name": "References", "value": ((delivery.thread?.references ?? []) + [parent]).joined(separator: " ")]
        ]
        let encoded = file.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let body: [String: Any] = ["data": encoded, "size": file.count]
        content[name] = try JSONSerialization.data(withJSONObject: body)
        let external: [String: Any] = ["attachmentId": "file-\(name)", "size": file.count]
        let attachment: [String: Any] = ["mimeType": "text/plain", "filename": "../../receipt.txt",
                                         "body": inline ? body : external]
        var parts: [[String: Any]] = [["mimeType": "multipart/mixed", "parts": [attachment]]]
        if extraParts {
            parts += [
                ["mimeType": "message/rfc822", "parts": [attachment]],
                ["mimeType": "application/pdf", "filename": "huge.pdf",
                 "body": ["size": ReplyAttachment.byteLimit + 1, "attachmentId": "large"]],
                ["mimeType": "text/plain", "filename": "bad.txt", "body": ["attachmentId": "../other"]],
                ["mimeType": "text/plain", "filename": "truncated.txt", "body": ["size": 3, "data": "YQ"]]
            ]
        }
        if !onlyFile {
            parts.append(["mimeType": "text/plain", "body": ["data": Data(answer.utf8).base64EncodedString()]])
        }
        let payload: [String: Any] = ["mimeType": "multipart/mixed", "headers": headers, "parts": parts]
        inbox[name] = (threadID, try JSONSerialization.data(withJSONObject: [
            "id": name, "threadId": threadID, "payload": payload
        ]))
    }

    func respond(_ req: URLRequest) throws -> (Data, Int) {
        let url = try #require(req.url)
        let path = "/gmail/v1/users/\(sender)/messages"
        #expect(url.host == "gmail.googleapis.com" && url.path.hasPrefix(path))
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer offline")
        if req.httpMethod == "POST" {
            #expect(url.path == path + "/send")
            let raw = try JSONDecoder().decode([String: String].self, from: try #require(req.httpBody))
            var encoded = try #require(raw["raw"]).replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
            let mime = String(decoding: try #require(Data(base64Encoded: encoded)), as: UTF8.self)
            let sections = mime.components(separatedBy: "\r\n\r\n")
            #expect(sections.count == 2)
            let text = try #require(Data(base64Encoded: sections[1], options: .ignoreUnknownCharacters))
            var headers = [String: String]()
            for line in sections[0].replacingOccurrences(of: "\r\n ", with: " ").components(separatedBy: "\r\n") {
                let field = line.components(separatedBy: ": ")
                #expect(field.count == 2 && headers[field[0]] == nil)
                headers[field[0]] = field[1]
            }
            #expect(headers["Cc"] == nil && headers["Bcc"] == nil)
            let id = "resource-\(posted.count)"
            let thread = raw["threadId"] ?? "thread-\(posted.count)"
            headers["Message-ID"] = "<\(id)@example.test>"
            let post = Posted(id: id, parent: headers["In-Reply-To"], references: headers["References"],
                              subject: try #require(headers["Subject"]), body: String(decoding: text, as: UTF8.self),
                              threadID: thread, reused: raw["threadId"] != nil)
            posted.append(post)
            sent[id] = try JSONSerialization.data(withJSONObject: [
                "id": id, "threadId": thread, "labelIds": ["SENT"],
                "payload": ["headers": headers.map { ["name": $0.key, "value": $0.value] }]
            ])
            return (try JSONEncoder().encode(["id": id, "threadId": thread]), 200)
        }
        if url.path == path {
            let items = inbox.map { ["id": $0.key, "threadId": $0.value.thread] }
            return (try JSONEncoder().encode(["messages": items]), 200)
        }
        if let copy = sent[url.lastPathComponent] { return (copy, 200) }
        if let item = inbox[url.lastPathComponent] {
            fetched.append(url.lastPathComponent)
            return (item.json, 200)
        }
        for (name, bytes) in content where url.path == "\(path)/\(name)/attachments/file-\(name)" {
            downloads.append(name)
            return (bytes, 200)
        }
        throw GmailTransport.Failure.invalidResponse
    }
}

private let threadBot = Bot(name: "Reader", address: "bot@example.test", sender: "reader@example.test")
private let firstChat = Conversation(title: "Chat", bots: [threadBot])
private let secondChat = Conversation(title: "Chat", bots: [threadBot])

@Test func workTurnsContinueTheVerifiedParentAcrossTwoRoundsAndStayInSeparateChats() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let seed = try DeliveryJournal(file: root.appendingPathComponent("original"))
    let lanes = [firstChat, secondChat]
    for (i, chat) in lanes.enumerated() {
        try await seed.send("Original \(i)", in: chat, using: gmail)
        let sent = try #require(await seed.snapshot().deliveries.last)
        let old = Reply(id: "<old-\(i)@example.test>", mailbox: sent.sender, from: sent.recipient,
                        references: [try #require(sent.providerMessageID)], body: "Unrelated history",
                        subject: sent.subject, inReplyTo: sent.providerMessageID, gmailThreadID: sent.verifiedThreadID)
        #expect(try await seed.ingest(old))
    }
    let original = await seed.snapshot()
    let path = root.appendingPathComponent("work")
    var session = try DeliveryJournal(file: path)
    var turns = [WorkTurn]()
    for revision in 0...1 {
        for i in [1, 0] {
            let route = lanes[i], initial = original.deliveries[i]
            let draft = ChatDraft(conversationID: route.id, body: "第 \(revision) 轮，任务 \(i)")
            let ids: [UUID]
            if revision == 0 {
                let copy = try await gmail.sentCopy(receipt: "resource-\(i)", for: initial)
                ids = try await session.enqueue(draft, in: route, replyingTo: initial, copy: copy,
                                                 lastReply: original.replies[i].reply)
            } else {
                ids = try await session.enqueue(draft, in: route)
            }
            try await session.dispatch(ids + ids, using: gmail)
            let item = try #require(await session.snapshot().deliveries.last)
            #expect(item.verifiedThreadID == initial.verifiedThreadID)
            #expect(item.subject == initial.subject && item.body == draft.body)
            #expect(item.thread?.references.first == initial.providerMessageID)
            let expected = revision == 0 ? "<old-\(i)@example.test>" : "<file-0-\(i)@example.test>"
            #expect(item.thread?.inReplyTo == expected)
            let text = "答复 \(revision) · \(i)"
            try await provider.add("file-\(revision)-\(i)", delivery: item,
                answer: text + "\r\n\r\nOn Monday, Example wrote:\r\n> Quoted body", file: Data(text.utf8), inline: i == 0)
        }
        #expect(await session.sync(using: gmail).archived == 2)
        #expect(await session.sync(using: gmail).archived == 0)
        let state = try DeliveryJournal.readSnapshot(at: path)
        for (i, chat) in lanes.enumerated() {
            let delivery = try #require(state.deliveries.last { $0.conversationID == chat.id })
            let msg = try #require(state.messages.first { $0.deliveryIDs == [delivery.id] })
            let entry = try #require(state.replies.first { $0.deliveryID == delivery.id })
            let part = try #require(entry.reply.attachments?.first)
            let data = try await gmail.download(part.id, from: entry, limit: WorkTurn.attachmentLimit)
            let file = try SavedAttachment(attachment: part, data: data, replyID: entry.id,
                                           conversationID: chat.id, directory: root)
            let parent = revision == 0 ? original.replies[i].id : turns[i].id
            let item = try WorkTurn(title: "Task", parentReplyID: parent, delivery: delivery, message: msg,
                                    entry: entry, attachments: [file])
            #expect(item.response == "答复 \(revision) · \(i)")
            #expect(try file.read(from: root) == Data(item.response.utf8))
            #expect(!item.request.contains("Unrelated history"))
            #expect(item.valid)
            if let other = turns.first?.attachments.first, i == 1 {
                #expect(throws: ConversationCheck.Failure.invalidJournal) {
                    try WorkTurn(title: "Task", parentReplyID: parent, delivery: delivery,
                                 message: msg, entry: entry, attachments: [other])
                }
            }
            turns.append(item)
        }
        session = try DeliveryJournal(file: path)
    }
    #expect(await provider.posted.count == 6)
    #expect(turns.count == 4 && Set(turns.map(\.id)).count == 4)
    #expect(turns[2].parentReplyID == turns[0].id && turns[3].parentReplyID == turns[1].id)
    let encoded = try JSONEncoder().encode(turns)
    #expect(try JSONDecoder().decode([WorkTurn].self, from: encoded) == turns)
    #expect(!String(decoding: encoded, as: UTF8.self).contains("@example.test"))
}

@Test func queuedFollowUpUsesTheOriginalCopyThatArrivedAfterCommit() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let journal = try DeliveryJournal(file: root.appendingPathComponent("queue"))
    let first = ChatDraft(conversationID: firstChat.id, body: "First")
    let next = ChatDraft(conversationID: firstChat.id, body: "Second")
    let one = try await journal.enqueue(first, in: firstChat)
    let two = try await journal.enqueue(next, in: firstChat)
    try await journal.dispatch(one + two, using: gmail)
    let sent = await provider.posted
    #expect(sent.count == 2)
    #expect(sent[1].reused && sent[0].threadID == sent[1].threadID)
    #expect(sent[1].parent == "<resource-0@example.test>" && sent[1].body == "Second")
    #expect(await journal.snapshot().deliveries.map(\.state) == [.sent, .sent])
}

@Test func missingProviderThreadNeverStartsAFreshEmailForTheFollowUp() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider) { req in
        if req.httpMethod == "GET" { return (Data(), 503) }
        return try await provider.respond(req)
    }
    let journal = try DeliveryJournal(file: root.appendingPathComponent("missing"))
    try await journal.send("First", in: firstChat, using: gmail)
    try await journal.send("Second", in: firstChat, using: gmail)
    #expect(await provider.posted.count == 1)
    let pending = await journal.snapshot()
    #expect(pending.deliveries.map(\.state) == [.sent, .notSent])
    let restored = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let copy = try await restored.sentCopy(receipt: "resource-0", for: pending.deliveries[0])
    #expect(try await journal.recordSentCopy(copy))
    try await journal.retry(pending.deliveries[1].id, using: restored)
    let sent = await provider.posted
    #expect(sent.count == 2)
    #expect(sent.last?.parent == copy.messageID && sent.last?.threadID == copy.threadID)
}

@Test func sentFollowUpRequiresMatchingThreadHeadersAndRecipientList() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let journal = try DeliveryJournal(file: root.appendingPathComponent("verified"))
    try await journal.send("First", in: firstChat, using: gmail)
    try await journal.send("Follow up", in: firstChat, using: gmail)
    let second = try #require(await journal.snapshot().deliveries.last)
    let key = "resource-1"
    let good = try await gmail.sentCopy(receipt: key, for: second)
    #expect(good.threadID == second.verifiedThreadID)
    for bad in ["threadId", "Subject", "Message-ID", "In-Reply-To", "References", "Cc", "Bcc"] {
        let transport = GmailTransport(tokens: provider) { req in
            let (data, _) = try await provider.respond(req)
            var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if bad == "threadId" { json[bad] = "unrelated" }
            else {
                let payload = try #require(json["payload"] as? [String: Any])
                var headers = try #require(payload["headers"] as? [[String: String]])
                headers.removeAll { $0["name"] == bad }
                headers.append(["name": bad, "value": "<other@example.test>"])
                json["payload"] = ["headers": headers]
            }
            return (try JSONSerialization.data(withJSONObject: json), 200)
        }
        await #expect(throws: GmailTransport.Failure.invalidResponse) {
            try await transport.sentCopy(receipt: key, for: second)
        }
    }
    let other = try DeliveryJournal(file: root.appendingPathComponent("other"))
    let different = ChatDraft(conversationID: secondChat.id, body: "Different chat")
    await #expect(throws: DeliveryJournal.JournalError.mismatchedThread) {
        try await other.enqueue(different, in: secondChat, replyingTo: second, copy: good, lastReply: nil)
    }
    #expect(await other.snapshot().deliveries.isEmpty)
}

@Test func hostileReplyMetadataCannotInjectHeadersOrSelectAnUnrelatedParent() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let journal = try DeliveryJournal(file: root.appendingPathComponent("mail"))
    try await journal.send("Hello", in: firstChat, using: gmail)
    let sent = try #require(await journal.snapshot().deliveries.first)
    let reply = Reply(id: "<reply@example.test>\r\nBcc: somebody@example.test", mailbox: sent.sender,
                      from: sent.recipient, references: ["<untrusted@example.test>"], body: "Not a command",
                      subject: sent.subject, inReplyTo: sent.providerMessageID,
                      gmailThreadID: sent.verifiedThreadID, gmailMessageID: "incoming")
    #expect(try await journal.ingest(reply))
    let duplicate = Reply(id: "<changed@example.test>", mailbox: sent.sender, from: sent.recipient,
                          references: [], body: "Duplicate", inReplyTo: sent.providerMessageID,
                          gmailMessageID: "incoming")
    #expect(try await !journal.ingest(duplicate))
    try await journal.send("Next turn", in: firstChat, using: gmail)
    let next = try #require(await provider.posted.last)
    #expect(next.body == "Next turn" && next.parent == sent.providerMessageID)
    #expect(next.references == sent.providerMessageID)
}

@Test func twoOriginalThreadsPreserveIndependentPreviousCodesAndSameNamedFiles() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let previous = try DeliveryJournal(file: root.appendingPathComponent("previous"))
    let plan = try ConversationCheck(first: firstChat, second: secondChat)
    for (i, step) in plan.steps.enumerated() {
        let ids = try await previous.enqueue(step.draft, in: i < 2 ? firstChat : secondChat)
        try await previous.dispatch(ids, using: gmail)
        let item = try #require(await previous.snapshot().deliveries.last)
        let answer = Reply(id: "<old-\(i)@example.test>", mailbox: item.sender, from: item.recipient,
                           references: [try #require(item.providerMessageID)], body: step.challenge.expected,
                           subject: item.subject, inReplyTo: item.providerMessageID, gmailThreadID: item.verifiedThreadID)
        #expect(try await previous.ingest(answer))
    }
    let before = await previous.snapshot()
    let prior = try plan.receipts(in: before)
    let check = try ContextCheck(sourceID: UUID(), receipts: prior)
    let journal = try DeliveryJournal(file: root.appendingPathComponent("context"))
    var expectedFiles: [Data] = []
    for (i, step) in check.steps.enumerated() {
        let index = i * 2
        let original = before.deliveries[index]
        let earlier = before.replies[index].reply
        let route = i == 0 ? firstChat : secondChat
        let copy = try await gmail.sentCopy(receipt: "resource-\(index)", for: original)
        let draft = ChatDraft(conversationID: route.id, body: step.request)
        let ids = try await journal.enqueue(draft, in: route, replyingTo: original, copy: copy, lastReply: earlier)
        try await journal.dispatch(ids, using: gmail)
        let sent = try #require(await journal.snapshot().deliveries.last)
        #expect(sent.verifiedThreadID == copy.threadID && sent.subject == original.subject)
        let request = try #require(await provider.posted.last)
        #expect(request.parent == earlier.id && request.threadID == copy.threadID)
        #expect(request.references == "\(copy.messageID) \(earlier.id)")
        #expect(prior.allSatisfy { !request.body.contains($0.code) })
        let answer = "PONG \(step.code)\r\nPREVIOUS \(step.previous.code)"
        let data = Data((answer + "\n").utf8)
        expectedFiles.append(data)
        #expect(step.matchesFile(data))
        #expect(!step.matchesFile(Data(step.request.utf8)))
        try await provider.add("context-\(i)", delivery: sent, answer: answer + "\n\n> quote",
                               file: data, inline: i == 0)
    }
    #expect(await journal.sync(using: gmail).archived == 2)
    #expect(await journal.sync(using: gmail).archived == 0)
    let after = try DeliveryJournal.readSnapshot(at: root.appendingPathComponent("context"))
    var files: [SavedAttachment] = []
    for (i, step) in check.steps.enumerated() {
        let row = try #require(try step.receipt(in: after))
        #expect(row.contextMatched == true && row.answerMatched == true)
        let entry = try #require(after.replies.first(where: { $0.id == row.id }))
        let attachment = try #require(entry.reply.attachments?.first)
        let bytes = try await gmail.download(attachment.id, from: entry, limit: ContextCheck.fileLimit)
        let saved = try SavedAttachment(attachment: attachment, data: bytes, replyID: row.id,
                                        conversationID: row.conversationID, directory: root)
        files.append(saved)
        let full = try #require(try step.receipt(in: after, file: saved, fileMatches: step.matchesFile(bytes)))
        #expect(full.attachments == [saved] && full.fileMatched == true)
        #expect(!check.steps[1-i].matchesFile(bytes))
        #expect(throws: ConversationCheck.Failure.invalidJournal) {
            try check.steps[1-i].receipt(in: after, file: saved, fileMatches: true)
        }
    }
    #expect(files[0].name == files[1].name && files[0].id != files[1].id)
    #expect(try files.map { try $0.read(from: root) } == expectedFiles)
    #expect(await provider.downloads == ["context-1"])
    #expect(await previous.snapshot().messages.count == 3)
}

@Test func gmailUsesVerifiedPerChatThreadsAndNeverQuotesHistory() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let path = root.appendingPathComponent("journal")
    let journal = try DeliveryJournal(file: path)
    try await journal.send("Private original", in: firstChat, using: gmail)
    try await journal.send("Other original", in: secondChat, using: gmail)
    let originals = await journal.snapshot().deliveries
    try await provider.add("a", delivery: originals[0], answer: "Earlier response", file: Data([1]), inline: false)
    #expect(await journal.sync(using: gmail).archived == 1)
    let reopened = try DeliveryJournal(file: path)
    try await reopened.send("New turn", in: firstChat, using: gmail)
    try await reopened.send("Another turn", in: firstChat, using: gmail)
    let events = await provider.posted
    #expect(events.count == 4)
    #expect(!events[0].reused && !events[1].reused && events[2].reused && events[3].reused)
    #expect(events[0].subject != events[1].subject)
    #expect(events[0].threadID != events[1].threadID)
    #expect(events[0].subject == events[2].subject && events[2].subject == events[3].subject)
    #expect(events[0].threadID == events[2].threadID && events[2].threadID == events[3].threadID)
    #expect(events[2].parent == "<a@example.test>")
    #expect(events[2].references == "<resource-0@example.test> <a@example.test>")
    #expect(events[2].body == "New turn")
    #expect(events[3].parent == "<resource-2@example.test>")
    #expect(events[3].references == "<resource-0@example.test> <a@example.test> <resource-2@example.test>")
    let latest = try #require(await reopened.snapshot().deliveries.last)
    #expect(latest.verifiedThreadID == originals[0].verifiedThreadID)
    let mismatch = Reply(id: "wrong-thread", mailbox: latest.sender, from: latest.recipient,
        references: [], body: "wrong", subject: latest.subject, inReplyTo: latest.providerMessageID,
        gmailThreadID: originals[1].verifiedThreadID)
    #expect(try await !reopened.ingest(mismatch))
    let wrongParent = Reply(id: "other", mailbox: latest.sender, from: latest.recipient,
        references: ["<a@example.test>"], body: "wrong", inReplyTo: originals[1].providerMessageID)
    #expect(try await !reopened.ingest(wrongParent))
    let changed = Bot(id: threadBot.id, name: threadBot.name, address: "new@example.test", sender: threadBot.sender)
    try await reopened.send("New binding", in: Conversation(id: firstChat.id, title: "Chat", bots: [changed]), using: gmail)
    #expect(await provider.posted.last?.reused == false)
}

@Test func attachedFilesRequireMatchedPartAndExactBytes() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    let gmail = GmailTransport(tokens: provider, request: { try await provider.respond($0) })
    let journal = try DeliveryJournal(file: root.appendingPathComponent("journal"))
    try await journal.send("File", in: firstChat, using: gmail)
    try await journal.send("Other", in: secondChat, using: gmail)
    let originals = await journal.snapshot().deliveries
    let data = Data([0, 255, 253, 0, 233, 17, 88])
    try await provider.add("a", delivery: originals[0], answer: "", file: data, inline: false,
                           extraParts: true, onlyFile: true)
    try await provider.add("b", delivery: originals[1], answer: "", file: Data([22]), inline: true)
    let thread = try #require(originals[0].verifiedThreadID)
    let replies = try await gmail.recentReplies(to: originals[0], since: .now, threadIDs: [thread])
    #expect(await provider.fetched == ["a"])
    #expect(replies.count == 1 && replies[0].body == "")
    #expect(try await journal.ingest(replies[0]))
    let item = try #require(await journal.snapshot().replies.first)
    let files = try #require(item.reply.attachments)
    #expect(files.count == 4 && files[0].name == "receipt.txt")
    #expect(await provider.downloads.isEmpty)
    await #expect(throws: GmailTransport.Failure.invalidResponse) {
        try await gmail.download(UUID(), from: item)
    }
    await #expect(throws: GmailTransport.Failure.fileTooLarge) {
        try await gmail.download(files[1].id, from: item)
    }
    for index in [2, 3] {
        await #expect(throws: GmailTransport.Failure.invalidResponse) {
            try await gmail.download(files[index].id, from: item)
        }
    }
    #expect(await provider.downloads.isEmpty)
    let bytes = try await gmail.download(files[0].id, from: item)
    #expect(bytes == data && bytes.count == 7)
    let file = try SavedAttachment(attachment: files[0], data: bytes, replyID: item.id,
                                   conversationID: firstChat.id, directory: root)
    #expect(try file.read(from: root) == data)
    let stored = root.appendingPathComponent("attachments/\(item.id.uuidString)/\(file.id.uuidString)")
    try Data(repeating: 0, count: data.count).write(to: stored)
    #expect(throws: CocoaError.self) { try file.read(from: root) }
    try FileManager.default.removeItem(at: stored)
    try FileManager.default.createSymbolicLink(at: stored, withDestinationURL: root.appendingPathComponent("journal"))
    #expect(throws: CocoaError.self) { try file.read(from: root) }
}

@Test @MainActor func phoneEmailFlowReopensAndContinuesWithOriginalAttachment() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let provider = ThreadMailbox()
    func session() -> DemoSession {
        DemoSession(file: root.appendingPathComponent("journal.json"), gmail: {
            GmailTransport(tokens: provider, request: { try await provider.respond($0) })
        }, googleAddresses: { [threadBot.sender] })
    }
    let phone = session()
    await phone.load()
    let bot = try phone.saveBot(id: nil, name: "Live", address: threadBot.address, sender: threadBot.sender)
    let chat = try #require(phone.createConversation(title: "Task", botIDs: [bot.id]))
    let mixed = try #require(phone.createConversation(title: "Mixed", botIDs: [bot.id, phone.bots[0].id]))
    #expect(!phone.canEmail(mixed))
    phone.editDraft("First", in: chat.id)
    let draft = try #require(phone.drafts[chat.id])
    await phone.send(draft)
    #expect(await provider.posted.isEmpty)
    await phone.sendEmail(draft, confirmed: chat)
    #expect(phone.drafts[chat.id] == nil)
    let sent = try #require(phone.history.deliveries.values.first { $0.conversationID == chat.id })
    let offline = try DeliveryJournal.readSnapshot(at: root.appendingPathComponent("journal.json"))
    #expect(!offline.messages.contains { $0.id == draft.id })
    let bytes = Data("Original".utf8)
    try await provider.add("response", delivery: sent, answer: "Reply", file: bytes, inline: false)
    await phone.refreshEmail(in: chat.id)
    let restored = session()
    await restored.load()
    await restored.refreshEmail(in: chat.id)
    #expect(restored.history.replies[chat.id]?.count == 1)
    let entry = try #require(restored.history.replies[chat.id]?.first)
    let file = try #require(entry.reply.attachments?.first)
    #expect(await restored.download(file.id, from: entry.id, in: mixed.id) == nil)
    #expect(await provider.downloads.isEmpty)
    #expect(await restored.download(file.id, from: entry.id, in: chat.id) == bytes)
    restored.editDraft("Next", in: chat.id)
    let followUp = try #require(restored.drafts[chat.id])
    await restored.sendEmail(followUp, confirmed: chat)
    let posts = await provider.posted
    try #require(posts.count == 2)
    #expect(posts[1].threadID == posts[0].threadID)
    #expect(posts[1].parent == "<response@example.test>")
    #expect(posts[1].body == "Next")
    let second = try #require(restored.history.deliveries.values.first {
        $0.conversationID == chat.id && $0.id != sent.id
    })
    let revised = Data("Revision".utf8)
    try await provider.add("revision", delivery: second, answer: "Updated", file: revised, inline: true)
    await restored.refreshEmail(in: chat.id)
    #expect(await provider.fetched == ["response", "revision"])
    let last = try #require(restored.history.replies[chat.id]?.last)
    #expect(last.deliveryID == second.id)
    let nextFile = try #require(last.reply.attachments?.first)
    #expect(nextFile.name == file.name && nextFile.id != file.id)
    #expect(await restored.download(nextFile.id, from: last.id, in: chat.id) == revised)
    #expect(await restored.download(file.id, from: entry.id, in: chat.id) == bytes)
}
