import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct GmailDesktopClient: Codable, Equatable, Sendable {
    public let id: String
    public let secret: String

    public static func importJSON(_ data: Data) throws -> Self {
        guard data.count <= 131_072,
              let installed = try? JSONDecoder().decode(ClientFile.self, from: data).installed,
              installed.client_id.hasSuffix(".apps.googleusercontent.com"),
              installed.client_id.count < 512,
              !installed.client_secret.isEmpty, installed.client_secret.count <= 512
        else { throw GmailAuthorization.Failure.invalidClient }
        return Self(id: installed.client_id, secret: installed.client_secret)
    }

    private struct ClientFile: Decodable {
        let installed: Installed
        struct Installed: Decodable {
            let client_id: String
            let client_secret: String
        }
    }
}

public struct GmailCredential: Codable, Sendable {
    public let mailbox: String
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Date
}

public struct GmailAuthorization: Sendable {
    public static let scopes: Set<String> = [
        "https://www.googleapis.com/auth/gmail.readonly",
        "https://www.googleapis.com/auth/gmail.send",
    ]

    public enum Failure: Error, Equatable {
        case invalidClient, denied, unavailable, reauthorize, insufficientScope, invalidMailbox
    }

    private let clientID: String
    private let secret: String?
    private let request: GmailTransport.Request
    public init(client: GmailDesktopClient, request: @escaping GmailTransport.Request = GmailTransport.liveRequest) {
        clientID = client.id
        secret = client.secret
        self.request = request
    }

    public func authorizationURL(port: UInt16, state: String, challenge: String) -> URL {
        authorizationURL(redirect: Self.redirect(port), state: state, challenge: challenge)
    }

    fileprivate init(publicID: String, request: @escaping GmailTransport.Request) {
        clientID = publicID
        secret = nil
        self.request = request
    }

    fileprivate func authorizationURL(redirect: String, state: String, challenge: String) -> URL {
        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        url.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: Self.scopes.sorted().joined(separator: " ")),
            .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state), .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent select_account"),
        ]
        return url.url!
    }

    public func complete(code: String, verifier: String, port: UInt16, now: Date = .now) async throws -> GmailCredential {
        try await complete(code: code, verifier: verifier, redirect: Self.redirect(port), now: now)
    }

    fileprivate func complete(code: String, verifier: String, redirect: String, now: Date) async throws -> GmailCredential {
        let token = try await exchange([
            .init(name: "code", value: code), .init(name: "code_verifier", value: verifier),
            .init(name: "grant_type", value: "authorization_code"), .init(name: "redirect_uri", value: redirect),
        ])
        guard let scope = token.scope, Self.scopes.isSubset(of: Set(scope.split(separator: " ").map(String.init))) else {
            throw Failure.insufficientScope
        }
        guard let refresh = token.refresh_token, !refresh.isEmpty else { throw Failure.reauthorize }
        let mailbox = try await profileMailbox(accessToken: token.access_token)
        return GmailCredential(mailbox: mailbox, accessToken: token.access_token, refreshToken: refresh,
                               expiresAt: now.addingTimeInterval(TimeInterval(token.expires_in)))
    }

    func profileMailbox(accessToken: String) async throws -> String {
        var profileRequest = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile?fields=emailAddress")!,
                                        timeoutInterval: 30)
        profileRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, status) = try await request(profileRequest)
        if status == 401 { throw Failure.reauthorize }
        guard status == 200 else { throw Failure.unavailable }
        let profile = try JSONDecoder().decode(Profile.self, from: data)
        guard let mailbox = Self.normalizedMailbox(profile.emailAddress) else { throw Failure.invalidMailbox }
        return mailbox
    }

    /// Shared syntax check for profile names and stored references. Authorization
    /// still requires the address to be present in the provider's account list.
    public static func normalizedMailbox(_ address: String) -> String? {
        let mailbox = address.lowercased()
        guard mailbox.utf8.count <= 254,
              mailbox.range(of: #"^[A-Za-z0-9.!#$%&'*+/=?^_|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$"#,
                            options: .regularExpression) == (mailbox.startIndex..<mailbox.endIndex),
              !mailbox.hasSuffix("@botmails.test") else { return nil }
        return mailbox
    }

    public func refresh(_ previous: GmailCredential, now: Date = .now) async throws -> GmailCredential {
        let token = try await exchange([
            .init(name: "refresh_token", value: previous.refreshToken),
            .init(name: "grant_type", value: "refresh_token"),
        ])
        if let scope = token.scope, !Self.scopes.isSubset(of: Set(scope.split(separator: " ").map(String.init))) {
            throw Failure.insufficientScope
        }
        return GmailCredential(mailbox: previous.mailbox, accessToken: token.access_token,
                               refreshToken: token.refresh_token ?? previous.refreshToken,
                               expiresAt: now.addingTimeInterval(TimeInterval(token.expires_in)))
    }

    public static func redirect(_ port: UInt16) -> String { "http://127.0.0.1:\(port)/oauth/google" }

    private func exchange(_ fields: [URLQueryItem]) async throws -> Token {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func escape(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        let form = fields + [.init(name: "client_id", value: clientID)] + (secret.map { [URLQueryItem(name: "client_secret", value: $0)] } ?? [])
        req.httpBody = Data(form.map { "\(escape($0.name))=\(escape($0.value ?? ""))" }.joined(separator: "&").utf8)
        let (data, status) = try await request(req)
        if status == 400, (try? JSONDecoder().decode(GoogleError.self, from: data).error) == "invalid_grant" {
            throw Failure.reauthorize
        }
        guard status == 200,
              let value = try? JSONDecoder().decode(Token.self, from: data),
              value.token_type.lowercased() == "bearer", !value.access_token.isEmpty, value.expires_in > 0
        else { throw Failure.unavailable }
        return value
    }

    private struct Profile: Decodable { let emailAddress: String }
    private struct GoogleError: Decodable { let error: String }
    private struct Token: Decodable {
        let access_token: String
        let expires_in: Int
        let token_type: String
        let refresh_token: String?
        let scope: String?
    }
}

public struct GmailIOSAuthorization: Sendable {
    public let scheme: String
    private let authorization: GmailAuthorization
    private var redirect: String { scheme + ":/oauth2redirect" }

    public init(clientID: String, request: @escaping GmailTransport.Request = GmailTransport.liveRequest) throws {
        guard clientID.count < 512,
              clientID.wholeMatch(of: /[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com/) != nil
        else { throw GmailAuthorization.Failure.invalidClient }
        scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        authorization = GmailAuthorization(publicID: clientID, request: request)
    }

    public func account(for credential: GmailCredential) -> GmailAccount {
        GmailAccount(authorization: authorization, credential: credential)
    }

    public func url(state: String, challenge: String) -> URL {
        authorization.authorizationURL(redirect: redirect, state: state, challenge: challenge)
    }

    public func complete(callback: URL, state: String, verifier: String) async throws -> GmailCredential {
        guard var parts = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              let items = parts.queryItems else { throw GmailAuthorization.Failure.denied }
        parts.query = nil
        let codes = items.filter { $0.name == "code" }
        guard parts.string == redirect, !state.isEmpty,
              items.filter({ $0.name == "state" }) == [URLQueryItem(name: "state", value: state)],
              !items.contains(where: { $0.name == "error" }),
              codes.count == 1, let code = codes.first?.value, !code.isEmpty
        else { throw GmailAuthorization.Failure.denied }
        return try await authorization.complete(code: code, verifier: verifier, redirect: redirect, now: .now)
    }
}
