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
        case invalidMailbox, unavailable, invalidResponse, http(Int)
    }

    public typealias Request = @Sendable (URLRequest) async throws -> (Data, Int)
    private let tokens: any GmailAccessTokens
    private let request: Request

    public init(tokens: any GmailAccessTokens, request: @escaping Request = Self.liveRequest) {
        self.tokens = tokens
        self.request = request
    }

    public static func liveRequest(_ request: URLRequest) async throws -> (Data, Int) {
        let (body, response) = try await URLSession.shared.data(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        return (body, http.statusCode)
    }

    public func send(_ delivery: Delivery) async -> ThreadState.SendResult {
        guard let sender = Self.mailbox(delivery.sender), let recipient = Self.mailbox(delivery.recipient),
              let token = try? await token(for: sender)
        else { return .notStarted }
        let encoded = Data(delivery.body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        let mime = [
            "From: \(sender)", "To: \(recipient)", "Subject: \(delivery.subject)",
            "Message-ID: \(delivery.messageID)", "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=UTF-8", "Content-Transfer-Encoding: base64", "", encoded, "",
        ].joined(separator: "\r\n")
        var outgoing = Self.makeRequest(mailbox: sender, path: "send", token: token)
        outgoing.httpMethod = "POST"
        outgoing.httpBody = try? JSONEncoder().encode(Outgoing(raw: Self.base64URL(Data(mime.utf8))))
        outgoing.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (body, status) = try await request(outgoing)
            if status == 401 || status == 403 { return .notStarted }
            guard (200..<300).contains(status),
                  let receipt = try? JSONDecoder().decode(Identifier.self, from: body),
                  !receipt.id.isEmpty
            else { return .indeterminate }
            return .accepted
        } catch {
            return .indeterminate
        }
    }

    public func replies(for mailbox: String, from senders: Set<String>) async throws -> [Reply] {
        guard let mailbox = Self.mailbox(mailbox) else { throw Failure.invalidMailbox }
        let senders = Set(senders.compactMap(Self.mailbox))
        guard !senders.isEmpty else { return [] }
        let token = try await token(for: mailbox)
        var replies: [Reply] = []
        var next: String?
        var pages = Set<String>()
        var visited = Set<String>()
        let search = "{" + senders.sorted().map { "from:\($0)" }.joined(separator: " ") + "}"
        repeat {
            let query = [
                URLQueryItem(name: "q", value: search),
                URLQueryItem(name: "labelIds", value: "INBOX"),
            ] + (next.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            let page: Page = try await get(mailbox: mailbox, path: "", query: query, token: token)
            for item in page.messages ?? [] where visited.insert(item.id).inserted {
                guard item.id.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil else { throw Failure.invalidResponse }
                let message: Message = try await get(
                    mailbox: mailbox, path: item.id, query: [URLQueryItem(name: "format", value: "full")], token: token
                )
                guard let payload = message.payload, let fromHeader = payload.header("From").only,
                      let from = Self.fromHeader(fromHeader), senders.contains(from),
                      let body = payload.plainText
                else { continue }
                let id = payload.header("Message-ID").only?.matches(of: /<[^<>\s]+>/).only
                    .map { String($0.output) } ?? "gmail:\(item.id)"
                let parents = payload.header("In-Reply-To")
                let direct = parents.flatMap { $0.matches(of: /<[^<>\s]+>/).map { String($0.output) } }
                // A malformed or multi-parent header is not equivalent to an absent header.
                guard parents.isEmpty || (parents.count == 1 && direct.count == 1) else { continue }
                let refs = payload.header("References")
                    .flatMap { $0.matches(of: /<[^<>\s]+>/).map { String($0.output) } }
                replies.append(Reply(
                    id: id, mailbox: mailbox, from: from, references: refs, body: body,
                    subject: payload.header("Subject").joined(separator: " "), inReplyTo: direct.first
                ))
            }
            next = page.nextPageToken
            if let next, !pages.insert(next).inserted { throw Failure.invalidResponse }
        } while next != nil
        return replies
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
        var result = URLRequest(url: components.url!, timeoutInterval: 30)
        result.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return result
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

    private struct Outgoing: Encodable { let raw: String }
    private struct Identifier: Decodable { let id: String }
    private struct Page: Decodable { let messages: [Identifier]?; let nextPageToken: String? }
    private struct Message: Decodable { let payload: Part? }
    private struct Part: Decodable {
        struct Header: Decodable { let name: String; let value: String }
        struct Body: Decodable { let data: String? }
        let mimeType: String?
        let headers: [Header]?
        let filename: String?
        let body: Body?
        let parts: [Part]?

        func header(_ name: String) -> [String] {
            (headers ?? []).filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }.map(\.value)
        }

        var plainText: String? {
            guard (filename ?? "").isEmpty, mimeType?.lowercased() != "message/rfc822" else { return nil }
            if mimeType?.lowercased() == "text/plain", let data = body?.data {
                var base64 = data.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
                return Data(base64Encoded: base64).flatMap { String(data: $0, encoding: .utf8) }
            }
            return (parts ?? []).lazy.compactMap(\.plainText).first
        }
    }
}

private extension Collection {
    var only: Element? { count == 1 ? first : nil }
}
