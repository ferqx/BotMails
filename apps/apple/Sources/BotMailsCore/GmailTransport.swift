import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Implementations must return a token verified for the requested mailbox, never a global sign-in.
public protocol GmailAccessTokens: Sendable {
    func accessToken(for mailbox: String) async throws -> String
}

public protocol ReplyTransport: Sendable {
    func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply]
}

public struct GmailTransport: MailTransport, ReplyTransport {
    public enum Failure: Error, Equatable {
        case invalidMailbox, unavailable, invalidResponse, http(Int), fileTooLarge
    }

    public typealias Request = @Sendable (URLRequest) async throws -> (Data, Int)
    private let tokens: any GmailAccessTokens
    private let request: Request

    public init(tokens: any GmailAccessTokens, request: @escaping Request = Self.liveRequest) {
        self.tokens = tokens
        self.request = request
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        return URLSession(configuration: configuration)
    }()

    public static func liveRequest(_ request: URLRequest) async throws -> (Data, Int) {
        let (body, response) = try await session.data(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        return (body, http.statusCode)
    }

    public func send(_ delivery: Delivery) async -> ThreadState.SendResult {
        await submit(delivery).result
    }

    public func sendWithMetadata(_ delivery: Delivery) async -> (ThreadState.SendResult, GmailSentCopy?) {
        let submission = await submit(delivery)
        guard let receipt = submission.receipt else { return (submission.result, nil) }
        // A metadata lookup failure cannot justify sending a second copy.
        return (submission.result, try? await sentCopy(receipt: receipt, for: delivery))
    }

    /// The opaque Gmail resource id identifies the submitted copy. It is
    /// separate from the RFC Message-ID that a reply references.
    public func submit(_ delivery: Delivery) async -> (result: ThreadState.SendResult, receipt: String?) {
        guard delivery.thread?.validForGmail != false,
              let sender = Self.mailbox(delivery.sender), let recipient = Self.mailbox(delivery.recipient),
              let token = try? await token(for: sender)
        else { return (.notStarted, nil) }
        let encoded = Data(delivery.body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        var headers = [
            "From: \(sender)", "To: \(recipient)", "Subject: \(delivery.subject)",
            "Message-ID: \(delivery.messageID)"
        ]
        if let thread = delivery.thread, let parent = thread.inReplyTo {
            headers.append("In-Reply-To: \(parent)")
            headers.append("References: " + thread.references.joined(separator: "\r\n "))
        }
        let mime = (headers + [
            "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=UTF-8", "Content-Transfer-Encoding: base64", "", encoded, "",
        ]).joined(separator: "\r\n")
        var outgoing = Self.makeRequest(mailbox: sender, path: "send", token: token)
        outgoing.httpMethod = "POST"
        let message = Outgoing(raw: Self.base64URL(Data(mime.utf8)), threadId: delivery.thread?.gmailThreadID)
        outgoing.httpBody = try? JSONEncoder().encode(message)
        outgoing.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (body, status) = try await request(outgoing)
            if status == 401 || status == 403 { return (.notStarted, nil) }
            guard (200..<300).contains(status),
                  let receipt = try? JSONDecoder().decode(Identifier.self, from: body),
                  Self.validID(receipt.id)
            else { return (.indeterminate, nil) }
            return (.accepted, receipt.id)
        } catch {
            return (.indeterminate, nil)
        }
    }

    /// Only trust the server's message identifier after checking the original
    /// sender, sole recipient and unique delivery marker on the sent copy.
    public func sentMessageID(receipt: String, for delivery: Delivery) async throws -> String {
        try await sentMetadata(receipt: receipt, for: delivery).messageID
    }

    public func sentCopy(receipt: String, for delivery: Delivery) async throws -> GmailSentCopy {
        let result = try await sentMetadata(receipt: receipt, for: delivery)
        guard let threadID = result.threadID, Self.validID(threadID) else { throw Failure.invalidResponse }
        return GmailSentCopy(deliveryID: delivery.id, messageID: result.messageID, threadID: threadID)
    }

    private func sentMetadata(receipt: String, for delivery: Delivery) async throws ->
        (messageID: String, threadID: String?) {
        guard Self.validID(receipt), let mailbox = Self.mailbox(delivery.sender),
              let recipient = Self.mailbox(delivery.recipient) else {
            throw Failure.invalidResponse
        }
        let query = [URLQueryItem(name: "format", value: "metadata")] +
            ["From", "To", "Cc", "Bcc", "Subject", "Message-ID", "In-Reply-To", "References"]
                .map { URLQueryItem(name: "metadataHeaders", value: $0) }
        let message: Message = try await get(mailbox: mailbox, path: receipt, query: query,
                                             token: try await token(for: mailbox))
        guard message.id == receipt, message.labelIds?.contains("SENT") == true,
              let payload = message.payload,
              let from = payload.header("From").only, Self.fromHeader(from) == mailbox,
              let to = payload.header("To").only, Self.fromHeader(to) == recipient,
              payload.header("Cc").isEmpty, payload.header("Bcc").isEmpty,
              payload.header("Subject").only == delivery.subject,
              let id = payload.header("Message-ID").only?.trimmingCharacters(in: .whitespacesAndNewlines),
              MailThread.validMessageID(id),
              delivery.providerMessageID == nil || delivery.providerMessageID == id,
              delivery.verifiedThreadID == nil || delivery.verifiedThreadID == message.threadId
        else { throw Failure.invalidResponse }
        if let thread = delivery.thread {
            guard thread.validForGmail, message.threadId == thread.gmailThreadID,
                  payload.header("In-Reply-To").only?.trimmingCharacters(in: .whitespacesAndNewlines) == thread.inReplyTo,
                  let references = payload.header("References").only,
                  references.split(whereSeparator: \.isWhitespace).map(String.init) == thread.references,
                  !thread.references.contains(id) else { throw Failure.invalidResponse }
        } else {
            guard payload.header("In-Reply-To").isEmpty, payload.header("References").isEmpty
            else { throw Failure.invalidResponse }
        }
        return (id, message.threadId)
    }

    public func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply] {
        try await replies(for: mailbox, from: senders, since: nil)
    }

    /// A targeted reply check should not fetch the Bot's earlier messages.
    public func recentReplies(to delivery: Delivery, since date: Date, threadIDs: Set<String>? = nil) async throws -> [Reply] {
        try await replies(for: delivery.sender, from: [delivery.recipient], since: date, threadIDs: threadIDs)
    }

    public func chatReplies(mailbox: String, senders: Set<String>, since: Date,
                            threadIDs: Set<String>?, skipping known: Set<String>) async throws -> [Reply] {
        try await replies(for: mailbox, from: senders, since: since, threadIDs: threadIDs, skipping: known)
    }

    private func replies(for mailbox: String, from senders: Set<String>, since: Date?,
                         threadIDs: Set<String>? = nil, skipping known: Set<String> = []) async throws -> [Reply] {
        guard let mailbox = Self.mailbox(mailbox) else { throw Failure.invalidMailbox }
        let senders = Set(senders.compactMap(Self.mailbox))
        guard !senders.isEmpty else { return [] }
        let token = try await token(for: mailbox)
        var replies: [Reply] = []
        var next: String?
        var pages = Set<String>()
        var visited = known
        let search = "{" + senders.sorted().map { "from:\($0)" }.joined(separator: " ") + "}" +
            (since.map { " after:\(Int($0.timeIntervalSince1970))" } ?? "")
        repeat {
            var query = [URLQueryItem(name: "q", value: search)]
            // Keep ordinary sync inbox-only. A check is already scoped to one
            // sender and the submission time, so include auto-archived replies.
            if since == nil { query.append(URLQueryItem(name: "labelIds", value: "INBOX")) }
            if let next { query.append(URLQueryItem(name: "pageToken", value: next)) }
            let page: Page = try await get(mailbox: mailbox, path: "", query: query, token: token)
            for item in page.messages ?? [] where visited.insert(item.id).inserted {
                if let threadIDs, !threadIDs.contains(item.threadId ?? "") { continue }
                guard Self.validID(item.id) else { throw Failure.invalidResponse }
                let message: Message = try await get(
                    mailbox: mailbox, path: item.id, query: [URLQueryItem(name: "format", value: "full")], token: token
                )
                guard message.id == item.id, item.threadId == nil || item.threadId == message.threadId,
                      let payload = message.payload, let fromHeader = payload.header("From").only,
                      let from = Self.fromHeader(fromHeader), senders.contains(from)
                else { continue }
                let attachments = payload.attachmentList()
                let body = payload.plainText ?? (since == nil ? nil : payload.checkTextFromHTML)
                guard body != nil || !attachments.isEmpty else { continue }
                let id = payload.header("Message-ID").only?.matches(of: /<[^<>\s]+>/).only
                    .map { String($0.output) } ?? "gmail:\(item.id)"
                let parents = payload.header("In-Reply-To")
                let direct = parents.flatMap { $0.matches(of: /<[^<>\s]+>/).map { String($0.output) } }
                // A malformed or multi-parent header is not equivalent to an absent header.
                guard parents.isEmpty || (parents.count == 1 && direct.count == 1) else { continue }
                let refs = payload.header("References")
                    .flatMap { $0.matches(of: /<[^<>\s]+>/).map { String($0.output) } }
                replies.append(Reply(
                    id: id, mailbox: mailbox, from: from, references: refs, body: body ?? "",
                    subject: payload.header("Subject").joined(separator: " "), inReplyTo: direct.first,
                    gmailThreadID: message.threadId, gmailMessageID: item.id,
                    attachments: attachments.isEmpty ? nil : attachments
                ))
            }
            next = page.nextPageToken
            if let next, !pages.insert(next).inserted { throw Failure.invalidResponse }
        } while next != nil
        return replies
    }

    /// Fetch only a part belonging to an already matched, archived response.
    /// Inline parts are read from the same message by MIME path. External
    /// part ids are scoped to the original Gmail message and its account.
    public func download(_ id: UUID, from entry: ThreadState.ArchivedReply,
                         limit: Int = ReplyAttachment.byteLimit) async throws -> Data {
        let reply = entry.reply
        guard let mailbox = Self.mailbox(reply.mailbox), let resource = reply.gmailMessageID,
              Self.validID(resource), let file = reply.attachments?.first(where: { $0.id == id }),
              (0...ReplyAttachment.byteLimit).contains(limit) else { throw Failure.invalidResponse }
        if let size = file.byteCount {
            guard size >= 0 else { throw Failure.invalidResponse }
            guard size <= limit else { throw Failure.fileTooLarge }
        }
        let body: Part.Body
        if let remote = file.remoteID {
            guard Self.validID(remote) else { throw Failure.invalidResponse }
            body = try await get(mailbox: mailbox, path: "\(resource)/attachments/\(remote)",
                                 query: [], token: try await token(for: mailbox))
        } else {
            let message: Message = try await get(
                mailbox: mailbox, path: resource, query: [URLQueryItem(name: "format", value: "full")],
                token: try await token(for: mailbox))
            guard message.id == resource, message.threadId == reply.gmailThreadID,
                  var part = message.payload, let from = part.header("From").only,
                  Self.fromHeader(from) == ThreadState.address(reply.from) else { throw Failure.invalidResponse }
            for index in file.path {
                guard let parts = part.parts, parts.indices.contains(index) else { throw Failure.invalidResponse }
                part = parts[index]
            }
            guard part.isFile, ReplyAttachment.safeFilename(part.filename ?? "") == file.name,
                  (part.mimeType ?? "application/octet-stream").lowercased() == file.mimeType,
                  let inline = part.body, inline.attachmentId == nil else { throw Failure.invalidResponse }
            body = inline
        }
        guard var encoded = body.data else { throw Failure.invalidResponse }
        guard encoded.utf8.count <= ((limit + 2) / 3) * 4 else { throw Failure.fileTooLarge }
        encoded = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.utf8.count % 4) % 4)
        guard let bytes = Data(base64Encoded: encoded), bytes.count <= limit,
              file.byteCount == nil || file.byteCount == bytes.count,
              body.size == nil || body.size == bytes.count else { throw Failure.invalidResponse }
        return bytes
    }

    private func token(for mailbox: String) async throws -> String {
        let value = try await tokens.accessToken(for: mailbox)
        guard !value.isEmpty, !value.contains(where: { $0.isWhitespace || $0.isNewline })
        else { throw Failure.unavailable }
        return value
    }

    private func get<T: Decodable>(mailbox: String, path: String, query: [URLQueryItem], token: String) async throws -> T {
        let (body, status) = try await request(Self.makeRequest(mailbox: mailbox, path: path, query: query, token: token))
        guard (200..<300).contains(status) else { throw Failure.http(status) }
        return try JSONDecoder().decode(T.self, from: body)
    }

    private static func makeRequest(mailbox: String, path: String, query: [URLQueryItem] = [], token: String) -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "gmail.googleapis.com"
        components.path = "/gmail/v1/users/\(mailbox)/messages" + (path.isEmpty ? "" : "/\(path)")
        components.queryItems = query.isEmpty ? nil : query
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var result = URLRequest(url: components.url!, timeoutInterval: 30)
        result.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return result
    }

    private static func validID(_ id: String) -> Bool {
        MailThread.validResourceID(id)
    }

    private static func mailbox(_ value: String) -> String? {
        let value = ThreadState.address(value)
        guard value.utf8.count <= 254,
              value.wholeMatch(of: /[a-z0-9.!%_+-]+@[a-z0-9.-]+\.[a-z]{2,63}/) != nil else { return nil }
        return value
    }

    private static func fromHeader(_ value: String) -> String? {
        if let address = mailbox(value) { return address }
        guard let match = value.wholeMatch(of: /[^<>,\r\n]*<([^<>\s]+)>\s*/) else { return nil }
        return mailbox(String(match.1))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private struct Outgoing: Encodable { let raw: String; let threadId: String? }
    private struct Identifier: Decodable { let id: String; let threadId: String? }
    private struct Page: Decodable { let messages: [Identifier]?; let nextPageToken: String? }
    private struct Message: Decodable {
        let id: String?
        let threadId: String?
        let labelIds: [String]?
        let payload: Part?
    }
    private struct Part: Decodable {
        struct Header: Decodable { let name: String; let value: String }
        struct Body: Decodable { let data: String?; let attachmentId: String?; let size: Int? }
        let mimeType: String?
        let headers: [Header]?
        let filename: String?
        let body: Body?
        let parts: [Part]?

        func header(_ name: String) -> [String] {
            (headers ?? []).filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }.map(\.value)
        }

        var isFile: Bool {
            !(filename ?? "").isEmpty || header("Content-Disposition").contains {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("attachment")
            }
        }

        func attachmentList(path: [Int] = []) -> [ReplyAttachment] {
            guard path.count <= 24 else { return [] }
            if isFile {
                guard let body, body.attachmentId != nil || body.data != nil else { return [] }
                return [ReplyAttachment(name: filename ?? "", mimeType: mimeType ?? "application/octet-stream",
                                        byteCount: body.size, path: path, remoteID: body.attachmentId)]
            }
            guard mimeType?.lowercased() != "message/rfc822" else { return [] }
            return (parts ?? []).enumerated().flatMap { index, part in
                part.attachmentList(path: path + [index])
            }
        }

        var plainText: String? {
            guard !isFile, mimeType?.lowercased() != "message/rfc822" else { return nil }
            if mimeType?.lowercased() == "text/plain" { return decodedBody }
            return (parts ?? []).lazy.compactMap(\.plainText).first
        }

        private var decodedBody: String? {
            guard let data = body?.data else { return nil }
            var base64 = data.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
            return Data(base64Encoded: base64).flatMap { String(data: $0, encoding: .utf8) }
        }

        /// A short plain-text fallback for HTML-only checks. Never render the
        /// email, fetch linked resources or evaluate scripts from a message.
        var checkTextFromHTML: String? {
            guard !isFile, mimeType?.lowercased() != "message/rfc822" else { return nil }
            if mimeType?.lowercased() == "text/html", let html = decodedBody, html.utf8.count <= 256 * 1024 {
                return html
                    .replacingOccurrences(of: #"(?is)<(head|script|style)\b[^>]*>.*?</\1\s*>"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"(?i)<(?:br\b|/?p\b|/?div\b|/?blockquote\b)[^>]*>"#, with: "\n", options: .regularExpression)
                    .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .replacingOccurrences(of: "\u{00a0}", with: " ")
            }
            return (parts ?? []).lazy.compactMap(\.checkTextFromHTML).first
        }
    }
}

private extension Collection {
    var only: Element? { count == 1 ? first : nil }
}
