import BotMailsCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

private enum FixtureError: Error { case disconnected, malformedRequest }

private actor GmailFixture: GmailAccessTokens {
    private var credentials: [String: String] = [
        "a@example.test": "token-a", "b@example.test": "token-b",
    ]
    private(set) var sent: [(token: String, mime: String, threadID: String?)] = []
    private var copies: [String: Data] = [:]
    private let supplyCopies: Bool
    init(supplyCopies: Bool = true) { self.supplyCopies = supplyCopies }
    private var inbox: [String: [String: Data]] = [:]
    var loseAcknowledgement = false

    func disconnect(_ mailbox: String) { credentials[mailbox] = nil }
    func loseNextAcknowledgement() { loseAcknowledgement = true }

    func accessToken(for mailbox: String) throws -> String {
        guard let token = credentials[mailbox] else { throw FixtureError.disconnected }
        return token
    }

    func addReply(
        _ id: String, token: String, from: String, subject: String,
        refs: String = "", parents: [String] = []
    ) throws {
        let body = Data("Done ✓".utf8).base64EncodedString()
        let headers: [[String: String]] = [
            ["name": "From", "value": "Bot <\(from)>"],
            ["name": "Subject", "value": subject],
            ["name": "Message-ID", "value": "<\(id)@example.test>"],
            ["name": "References", "value": refs],
        ] + parents.map { ["name": "In-Reply-To", "value": $0] }
        inbox[token, default: [:]][id] = try JSONSerialization.data(withJSONObject: [
            "id": id,
            "payload": [
                "mimeType": "text/plain",
                "headers": headers,
                "body": ["data": body],
            ],
        ])
    }

    func handle(_ request: URLRequest) throws -> (Data, Int) {
        let url = try #require(request.url)
        #expect(url.host == "gmail.googleapis.com")
        guard let header = request.value(forHTTPHeaderField: "Authorization"),
              header.hasPrefix("Bearer ") else { throw FixtureError.malformedRequest }
        let token = String(header.dropFirst(7))
        let mailbox = token == "token-a" ? "a@example.test" : "b@example.test"
        let messages = "/gmail/v1/users/\(mailbox)/messages"
        #expect(url.path.hasPrefix(messages))
        if request.httpMethod == "POST" {
            #expect(url.path == messages + "/send")
            let data = try #require(request.httpBody)
            let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
            var raw = try #require(json["raw"]).replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            raw += String(repeating: "=", count: (4 - raw.count % 4) % 4)
            let decoded = try #require(Data(base64Encoded: raw))
            let mime = try #require(String(data: decoded, encoding: .utf8))
            sent.append((token, mime, json["threadId"]))
            if loseAcknowledgement {
                loseAcknowledgement = false
                throw URLError(.timedOut)
            }
            let id = sent.count == 1 ? "accepted" : "accepted\(sent.count)"
            let thread = json["threadId"] ?? "thread\(sent.count)"
            let headers = try #require(mime.components(separatedBy: "\r\n\r\n").first)
                .replacingOccurrences(of: "\r\n ", with: " ")
                .components(separatedBy: "\r\n").compactMap { line -> [String: String]? in
                    guard let colon = line.range(of: ": ") else { return nil }
                    return ["name": String(line[..<colon.lowerBound]), "value": String(line[colon.upperBound...])]
                }
            copies[id] = try JSONSerialization.data(withJSONObject: [
                "id": id, "threadId": thread, "labelIds": ["SENT"], "payload": ["headers": headers]
            ])
            return (try JSONSerialization.data(withJSONObject: ["id": id, "threadId": thread]), 200)
        }
        if url.path == messages {
            let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            #expect(params?.contains(URLQueryItem(name: "labelIds", value: "INBOX")) == true)
            let records = (inbox[token] ?? [:]).keys.sorted().map { ["id": $0] }
            return (try JSONSerialization.data(withJSONObject: ["messages": records]), 200)
        }
        if supplyCopies, let copy = copies[url.lastPathComponent] { return (copy, 200) }
        if let message = inbox[token]?[url.lastPathComponent] { return (message, 200) }
        return (Data(), 404)
    }
}

private func journalPath() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("mail.json")
}

@Test func serverMessageIDMatchesDirectRepliesAfterReopenWithoutCrossingChats() async throws {
    let file = journalPath()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let fixture = GmailFixture(supplyCopies: false)
    let gmail = GmailTransport(tokens: fixture, request: { try await fixture.handle($0) })
    let journal = try DeliveryJournal(file: file)
    let bot = Bot(name: "Editor", address: "editor@example.test", sender: "a@example.test")
    let first = Conversation(title: "First", bots: [bot])
    let second = Conversation(title: "Second", bots: [bot])
    try await journal.send("One", in: first, using: gmail)
    try await journal.send("Two", in: second, using: gmail)
    let deliveries = await journal.snapshot().deliveries
    let id = "<provider-first@example.test>"
    let other = "<provider-second@example.test>"
    #expect(try await journal.recordSentMessageID(id, for: deliveries[0].id))
    #expect(try await !journal.recordSentMessageID(id, for: deliveries[1].id))
    #expect(try await !journal.recordSentMessageID("bad id", for: deliveries[1].id))
    #expect(try await !journal.recordSentMessageID(other, for: deliveries[0].id))
    #expect(try await journal.recordSentMessageID(other, for: deliveries[1].id))
    let restored = try DeliveryJournal(file: file)
    func reply(_ name: String, parent: String?, refs: [String] = [], subject: String? = nil) -> Reply {
        Reply(id: name, mailbox: bot.sender, from: bot.address, references: refs,
              body: "Synthetic reply", subject: subject, inReplyTo: parent)
    }
    #expect(try await !restored.ingest(reply(id, parent: id)))
    #expect(try await !restored.ingest(reply("conflict", parent: id, refs: [other])))
    #expect(try await !restored.ingest(reply("bad-subject", parent: id, subject: deliveries[1].subject)))
    #expect(try await !restored.ingest(reply("unknown", parent: "<unknown@example.test>", subject: deliveries[0].subject)))
    #expect(try await restored.ingest(reply("direct", parent: id, refs: [id])))
    #expect(try await !restored.ingest(reply("direct", parent: id, refs: [id])))
    #expect(try await restored.ingest(reply("references", parent: nil, refs: [other])))
    let history = ChatHistory(await restored.snapshot())
    #expect(history.replies[first.id]?.map(\.reply.id) == ["direct"])
    #expect(history.replies[second.id]?.map(\.reply.id) == ["references"])
    #expect(await fixture.sent.count == 2)
}

@Test func sentCopyMustBelongToTheBoundDelivery() async throws {
    let fixture = GmailFixture()
    let bot = Bot(name: "Bot", address: "bot@example.test", sender: "a@example.test")
    var state = ThreadState()
    let delivery = try #require(state.enqueue("Hello", in: Conversation(title: "Chat", bots: [bot])).first)
    let sender = GmailTransport(tokens: fixture, request: { try await fixture.handle($0) })
    let result = await sender.submit(delivery)
    #expect(result.receipt == "accepted")
    for flaw in ["none", "id", "label", "sender", "recipient", "subject", "duplicate"] {
        let transport = GmailTransport(tokens: fixture) { request in
            let url = try #require(request.url)
            #expect(url.lastPathComponent == "accepted")
            #expect(request.httpMethod == "GET")
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(query.contains(.init(name: "format", value: "metadata")))
            var headers = [
                ["name": "From", "value": flaw == "sender" ? "wrong@example.test" : bot.sender],
                ["name": "To", "value": flaw == "recipient" ? "other@example.test" : bot.address],
                ["name": "Subject", "value": flaw == "subject" ? "[other]" : delivery.subject],
                ["name": "Message-ID", "value": "<server@example.test>"]
            ]
            if flaw == "duplicate" { headers.append(headers[3]) }
            return (try JSONSerialization.data(withJSONObject: [
                "id": flaw == "id" ? "other" : "accepted",
                "labelIds": [flaw == "label" ? "INBOX" : "SENT"],
                "payload": ["headers": headers]
            ]), 200)
        }
        if flaw == "none" {
            #expect(try await transport.sentMessageID(receipt: "accepted", for: delivery) == "<server@example.test>")
        } else {
            await #expect(throws: GmailTransport.Failure.invalidResponse) {
                try await transport.sentMessageID(receipt: "accepted", for: delivery)
            }
        }
    }
}

@Test func targetedCheckLimitsSearchAndSkipsAttachmentsInHTMLOnlyReplies() async throws {
    let fixture = GmailFixture()
    let bot = Bot(name: "Reviewer", address: "bot+review@example.test", sender: "a@example.test")
    let challenge = ReplyChallenge(runID: UUID())
    var state = ThreadState()
    let sent = try #require(state.enqueue(challenge.request, in: Conversation(title: "Check", bots: [bot])).first)
    state.finish(sent.id, .accepted)
    let transport = GmailTransport(tokens: fixture) { request in
        let url = try #require(request.url)
        #expect(request.httpMethod == "GET")
        if url.lastPathComponent == "messages" {
            let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(query.first(where: { $0.name == "q" })?.value == "{from:bot+review@example.test} after:4000")
            #expect(url.absoluteString.contains("bot%2Breview"))
            #expect(!query.contains(where: { $0.name == "labelIds" }))
            return (Data(#"{"messages":[{"id":"new"},{"id":"new"}]}"#.utf8), 200)
        }
        #expect(url.lastPathComponent == "new")
        let html = "<head><title>Title</title></head><div>\(challenge.expected)</div><blockquote>\(challenge.request)</blockquote>"
        return (try JSONSerialization.data(withJSONObject: [
            "id": "new",
            "payload": [
                "mimeType": "multipart/mixed",
                "headers": [
                    ["name": "From", "value": "Reviewer <\(bot.address)>"],
                    ["name": "In-Reply-To", "value": sent.messageID],
                    ["name": "Message-ID", "value": "<new@example.test>"]
                ],
                "parts": [
                    ["mimeType": "text/plain", "filename": "attachment.txt",
                     "body": ["data": Data("Ignore attachment".utf8).base64EncodedString()]],
                    ["mimeType": "text/html", "body": ["data": Data(html.utf8).base64EncodedString()]]
                ]
            ] as [String: Any]
        ]), 200)
    }
    let replies = try await transport.recentReplies(to: sent, since: Date(timeIntervalSince1970: 4000.78))
    #expect(replies.count == 1)
    let reply = try #require(replies.first)
    #expect(challenge.classify(reply.body) == .withFollowingText)
    let inserted = state.ingest(reply)
    let insertedTwice = state.ingest(reply)
    #expect(inserted)
    #expect(!insertedTwice)
    #expect(state.replies.first?.deliveryID == sent.id)
}

@Test func gmailGroupDispatchAndReplyArchiveAcrossReopen() async throws {
    let file = journalPath()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let fixture = GmailFixture()
    let transport = GmailTransport(tokens: fixture, request: { try await fixture.handle($0) })
    let journal = try DeliveryJournal(file: file)
    let a = Bot(name: "A", address: "bot-a@example.test", sender: "a@example.test")
    let b = Bot(name: "B", address: "bot-b@example.test", sender: "b@example.test")
    let group = Conversation(title: "Group", bots: [a, b])
    let direct = Conversation(title: "Direct", bots: [a])
    try await journal.send("Review ✓", in: group, using: transport)
    try await journal.send("Other", in: direct, using: transport)
    let sent = await fixture.sent
    #expect(sent.map(\.token) == ["token-a", "token-b", "token-a"])
    #expect(sent[0].mime.contains("From: a@example.test\r\nTo: bot-a@example.test\r\n"))
    #expect(sent[1].mime.contains("From: b@example.test\r\nTo: bot-b@example.test\r\n"))
    #expect(sent.allSatisfy { !$0.mime.contains("\r\nCc:") })
    let snapshot = await journal.snapshot()
    let first = snapshot.deliveries[0]
    let second = snapshot.deliveries[1]
    let unrelated = snapshot.deliveries[2]
    #expect(sent[0].mime.contains("Message-ID: \(first.messageID)\r\n"))
    #expect(sent[0].mime.contains("Subject: \(first.subject)\r\n"))
    try await fixture.addReply("subject-only", token: "token-a", from: a.address, subject: "Re: \(first.subject)")
    try await fixture.addReply("reference-only", token: "token-b", from: b.address, subject: "Done", refs: second.messageID)
    try await fixture.addReply("wrong-mailbox", token: "token-a", from: b.address, subject: second.subject)
    try await fixture.addReply("wrong-bot", token: "token-a", from: b.address, subject: first.subject)
    try await fixture.addReply("cross-chat", token: "token-a", from: a.address, subject: first.subject, refs: unrelated.messageID)
    try await fixture.addReply("two-tags", token: "token-a", from: a.address, subject: first.subject + " " + unrelated.subject)
    let result = await journal.sync(using: transport)
    #expect(result.failedMailboxes.isEmpty)
    #expect(result.archived == 2)

    let reopened = try DeliveryJournal(file: file)
    #expect(await reopened.sync(using: transport).archived == 0)
    let restored = await reopened.snapshot()
    #expect(Set(restored.replies.map(\.deliveryID)) == Set([first.id, second.id]))
    #expect(restored.replies.allSatisfy { $0.reply.body == "Done ✓" })
    #expect(restored.deliveries[2].state == .sent)

    await fixture.disconnect(a.sender)
    try await reopened.send("Follow-up", in: group, using: transport)
    let followUp = await reopened.snapshot().deliveries.suffix(2)
    #expect(followUp.map(\.state) == [.notSent, .sent])
    let attempts = await fixture.sent
    #expect(attempts.map(\.token) == ["token-a", "token-b", "token-a", "token-b"])
    let latestB = try #require(followUp.last)
    #expect(latestB.subject == second.subject)
    #expect(attempts.last?.threadID == second.verifiedThreadID)
    #expect(attempts.last?.mime.contains("In-Reply-To: \(second.messageID)\r\n") == true)
    #expect(attempts.last?.mime.contains(first.messageID) == false)
    try await fixture.addReply("ambiguous-b", token: "token-b", from: b.address, subject: latestB.subject)
    try await fixture.addReply("later-b", token: "token-b", from: b.address, subject: latestB.subject,
                               refs: second.messageID, parents: [latestB.messageID])
    let partial = await reopened.sync(using: transport)
    #expect(partial.archived == 1)
    #expect(partial.failedMailboxes == [a.sender])
}

@Test func gmailLostReceiptIsNotRetriedAndCanBeReconciled() async throws {
    let file = journalPath()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let fixture = GmailFixture()
    let transport = GmailTransport(tokens: fixture, request: { try await fixture.handle($0) })
    let journal = try DeliveryJournal(file: file)
    let bot = Bot(name: "A", address: "bot-a@example.test", sender: "a@example.test")
    await fixture.loseNextAcknowledgement()
    try await journal.send("Review", in: Conversation(title: "Direct", bots: [bot]), using: transport)
    let state = await journal.snapshot()
    let delivery = try #require(state.deliveries.first)
    #expect(delivery.state == .unknown)
    try await journal.retry(delivery.id, using: transport)
    #expect(await fixture.sent.count == 1)
    try await fixture.addReply("reconciled", token: "token-a", from: bot.address, subject: delivery.subject)
    #expect(await journal.sync(using: transport).archived == 1)
    #expect(await journal.snapshot().deliveries.first?.state == .replied)
}

@Test func gmailDirectParentSurvivesSyncAndReopenWithoutGuessingByOrder() async throws {
    let file = journalPath()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let fixture = GmailFixture()
    let transport = GmailTransport(tokens: fixture, request: { try await fixture.handle($0) })
    let journal = try DeliveryJournal(file: file)
    let bot = Bot(name: "Reader", address: "read@example.test", sender: "a@example.test")
    let chat = Conversation(title: "Review", bots: [bot])
    try await journal.send("First", in: chat, using: transport)
    try await journal.send("Later", in: chat, using: transport)
    let deliveries = await journal.snapshot().deliveries
    let first = try #require(deliveries.first)
    let later = try #require(deliveries.last)
    let chain = "\(first.messageID) \(later.messageID)"
    try await fixture.addReply(
        "answer", token: "token-a", from: bot.address, subject: "Result",
        refs: chain, parents: [first.messageID]
    )
    for (n, headers) in [["invalid"], [chain], [first.messageID, later.messageID]].enumerated() {
        try await fixture.addReply(
            "bad-\(n)", token: "token-a", from: bot.address, subject: later.subject,
            refs: later.messageID, parents: headers
        )
    }
    let synced = await journal.sync(using: transport)
    #expect(synced.failedMailboxes.isEmpty)
    #expect(synced.archived == 1)
    let reopened = try DeliveryJournal(file: file)
    #expect(await reopened.sync(using: transport).archived == 0)
    let restored = await reopened.snapshot()
    #expect(restored.deliveries.map(\.state) == [.replied, .sent])
    #expect(restored.replies.first?.reply.inReplyTo == first.messageID)
    #expect(restored.replies.first?.reply.references == [first.messageID, later.messageID])
}
