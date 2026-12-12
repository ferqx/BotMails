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
    private(set) var sent: [(token: String, mime: String)] = []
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
            sent.append((token, mime))
            if loseAcknowledgement {
                loseAcknowledgement = false
                throw URLError(.timedOut)
            }
            return (Data(#"{"id":"accepted"}"#.utf8), 200)
        }
        if url.path == messages {
            let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            #expect(params?.contains(URLQueryItem(name: "labelIds", value: "INBOX")) == true)
            let records = (inbox[token] ?? [:]).keys.sorted().map { ["id": $0] }
            return (try JSONSerialization.data(withJSONObject: ["messages": records]), 200)
        }
        if let message = inbox[token]?[url.lastPathComponent] { return (message, 200) }
        return (Data(), 404)
    }
}

private func journalPath() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("mail.json")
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
    try await fixture.addReply("later-b", token: "token-b", from: b.address, subject: latestB.subject)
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
