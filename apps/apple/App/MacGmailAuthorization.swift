#if os(macOS)
import AppKit
import BotMailsCore
import CryptoKit
import Foundation
@preconcurrency import Network
import Security
import UniformTypeIdentifiers

@MainActor
enum MacGoogleAuthorization {
    static var isFixture: Bool { ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"] != nil }

    static func importClient(_ url: URL) throws {
        guard !isFixture else { throw MacOAuthError.unavailable }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 131_073) ?? Data()
        let client = try GmailDesktopClient.importJSON(data)
        var payload = try load()
        if payload.client != client {
            guard payload.credentials.isEmpty else { throw MacOAuthError.clientInUse }
            payload = SecurePayload(client: client, credentials: [:])
            try store(payload)
        }
    }

    static func importedClient() throws -> GmailDesktopClient? {
        try load().client
    }

    static func authorizedMailboxes() throws -> [String] {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if UUID(uuidString: environment["BOTMAILS_UI_TEST_PROFILE"] ?? "") != nil,
           environment["BOTMAILS_UI_TEST_LINKED_GOOGLE"] == "1" {
            return ["linked@example.test"]
        }
        #endif
        return try load().credentials.keys.sorted()
    }

    /// Read the app's authorization once. Keep subsequent verification, token
    /// renewal and reply polling in the same account-scoped session.
    static func account(for mailbox: String) throws -> GmailAccount {
        guard !isFixture else { throw MacOAuthError.unavailable }
        let payload = try load()
        guard let client = payload.client, let credential = payload.credentials[mailbox],
              credential.mailbox == mailbox else { throw MacOAuthError.unavailable }
        return GmailAccount(authorization: GmailAuthorization(client: client), credential: credential)
    }

    static func authorize() async throws -> String {
        guard !isFixture, let client = try importedClient() else { throw MacOAuthError.unavailable }
        let state = try randomString()
        let verifier = try randomString()
        let challenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let authorization = GmailAuthorization(client: client)
        let receiver = try LoopbackGoogleCallback(state: state)
        defer { receiver.stop() }
        let callback = try await withThrowingTaskGroup(of: CallbackResult.self) { group in
            group.addTask {
                var port: UInt16?
                for try await event in receiver.events {
                    switch event {
                    case .listening(let number):
                        port = number
                        let url = authorization.authorizationURL(port: number, state: state, challenge: challenge)
                        let opened = await MainActor.run { NSWorkspace.shared.open(url) }
                        guard opened else { throw MacOAuthError.unavailable }
                    case .code(let value):
                        guard let port else { throw MacOAuthError.unavailable }
                        return CallbackResult(code: value, port: port)
                    }
                }
                throw CancellationError()
            }
            group.addTask {
                try await Task.sleep(for: .seconds(180))
                throw MacOAuthError.timeout
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
        try Task.checkCancellation()
        let credential = try await authorization.complete(code: callback.code, verifier: verifier, port: callback.port)
        try Task.checkCancellation()
        var payload = try load()
        guard payload.client == client else { throw MacOAuthError.unavailable }
        payload.credentials[credential.mailbox] = credential
        try store(payload)
        return credential.mailbox
    }

    private struct CallbackResult: Sendable { let code: String; let port: UInt16 }

    private struct SecurePayload: Codable {
        var client: GmailDesktopClient?
        var credentials: [String: GmailCredential]
    }

    private static let keychain: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.ferqx.botmails.google-desktop",
        kSecAttrAccount as String: "oauth",
    ]

    private static func load() throws -> SecurePayload {
        guard !isFixture else { return SecurePayload(client: nil, credentials: [:]) }
        var query = keychain
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &value)
        if result == errSecItemNotFound { return SecurePayload(client: nil, credentials: [:]) }
        if result == errSecInteractionNotAllowed { throw MacOAuthError.interactionRequired }
        guard result == errSecSuccess else { throw MacOAuthError.keychainRead(result) }
        guard let data = value as? Data else { throw MacOAuthError.keychain }
        return try JSONDecoder().decode(SecurePayload.self, from: data)
    }

    private static func store(_ value: SecurePayload) throws {
        guard !isFixture else { throw MacOAuthError.unavailable }
        let data = try JSONEncoder().encode(value)
        let updated = SecItemUpdate(keychain as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return }
        if updated != errSecItemNotFound { throw MacOAuthError.keychain }
        var fields = keychain
        fields[kSecValueData as String] = data
        guard SecItemAdd(fields as CFDictionary, nil) == errSecSuccess else { throw MacOAuthError.keychain }
    }

    private static func randomString() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw MacOAuthError.unavailable }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

enum MacOAuthError: Error {
    case unavailable, keychain, interactionRequired, timeout, denied, clientInUse
    case keychainRead(OSStatus)
}

private final class LoopbackGoogleCallback: @unchecked Sendable {
    enum Event: Sendable { case listening(UInt16), code(String) }
    let events: AsyncThrowingStream<Event, Error>
    private let listener: NWListener
    private let continuation: AsyncThrowingStream<Event, Error>.Continuation

    init(state: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let stream = AsyncThrowingStream<Event, Error>.makeStream(bufferingPolicy: .bufferingOldest(4))
        events = stream.stream
        continuation = stream.continuation
        let continuation = self.continuation
        let queue = DispatchQueue(label: "BotMails.GoogleLoopback")
        listener.stateUpdateHandler = { [weak listener] status in
            switch status {
            case .ready:
                if let port = listener?.port?.rawValue, port > 0 {
                    continuation.yield(.listening(port))
                } else {
                    continuation.finish(throwing: MacOAuthError.unavailable)
                }
            case .failed:
                continuation.finish(throwing: MacOAuthError.unavailable)
            case .cancelled:
                continuation.finish()
            default:
                break
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            Self.receive(connection, buffered: Data(), state: state, continuation: continuation)
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener.cancel()
        continuation.finish()
    }

    private static func receive(
        _ connection: NWConnection,
        buffered: Data,
        state: String,
        continuation: AsyncThrowingStream<Event, Error>.Continuation
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { data, _, complete, error in
            let request = buffered + (data ?? Data())
            guard error == nil, request.count <= 16_384 else { connection.cancel(); return }
            guard request.range(of: Data("\r\n\r\n".utf8)) != nil else {
                if complete { connection.cancel(); return }
                receive(connection, buffered: request, state: state, continuation: continuation)
                return
            }
            guard let line = String(data: request, encoding: .utf8)?.components(separatedBy: "\r\n").first else {
                respond(connection, valid: false)
                return
            }
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/oauth/google?"),
                  let target = URLComponents(string: String(parts[1])), target.path == "/oauth/google",
                  let query = target.queryItems,
                  query.filter({ $0.name == "state" }).map(\.value) == [Optional(state)]
            else { respond(connection, valid: false); return }

            let codes = query.filter { $0.name == "code" }
            let errors = query.filter { $0.name == "error" }
            if codes.count == 1, errors.isEmpty, let code = codes[0].value, !code.isEmpty {
                respond(connection, valid: true)
                continuation.yield(.code(code))
                continuation.finish()
            } else if codes.isEmpty, errors.count == 1 {
                respond(connection, valid: true)
                continuation.finish(throwing: MacOAuthError.denied)
            } else {
                respond(connection, valid: false)
            }
        }
    }

    private static func respond(_ connection: NWConnection, valid: Bool) {
        let body = valid ? "Return to BotMails to finish setup." : "This callback is not valid."
        let status = valid ? "200 OK" : "400 Bad Request"
        let message = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        connection.send(content: Data(message.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
#endif
