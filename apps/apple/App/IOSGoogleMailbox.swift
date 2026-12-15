#if os(iOS)
import AuthenticationServices
import BotMailsCore
import CryptoKit
import Security
import SwiftUI

enum IOSGoogleMailbox {
    #if DEBUG
    static var simulateMail: Bool {
        let env = ProcessInfo.processInfo.environment
        return UUID(uuidString: env["BOTMAILS_UI_TEST_PROFILE"] ?? "") != nil &&
            env["BOTMAILS_UI_TEST_SIMULATE_MAIL"] == "1"
    }
    #endif
    static var fixture: Bool { ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_PROFILE"] != nil }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.ferqx.botmails.ios.google"]
    }

    static func addresses() throws -> [String] {
        if fixture {
            #if DEBUG
            if simulateMail || ProcessInfo.processInfo.environment["BOTMAILS_UI_TEST_LINKED_GOOGLE"] == "1" {
                return ["linked@example.test"]
            }
            #endif
            return []
        }
        var request = query
        request[kSecReturnAttributes as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let rows = result as? [[String: Any]] else {
            throw GmailAuthorization.Failure.unavailable
        }
        return rows.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    struct Grant: Codable {
        let clientID: String
        let credential: GmailCredential
    }

    static func account(for mailbox: String) throws -> GmailAccount {
        guard !fixture else { throw GmailAuthorization.Failure.unavailable }
        var request = query
        request[kSecAttrAccount as String] = mailbox
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { throw GmailAuthorization.Failure.reauthorize }
        let grant = try JSONDecoder().decode(Grant.self, from: data)
        guard grant.credential.mailbox == mailbox else { throw GmailAuthorization.Failure.invalidMailbox }
        return try GmailIOSAuthorization(clientID: grant.clientID).account(for: grant.credential)
    }

    static func store(_ grant: Grant) throws {
        guard !fixture else { throw GmailAuthorization.Failure.unavailable }
        var key = query
        key[kSecAttrAccount as String] = grant.credential.mailbox
        let fields: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(grant),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(key as CFDictionary, fields as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound,
              SecItemAdd(key.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess
        else { throw GmailAuthorization.Failure.unavailable }
    }
}

struct IOSGoogleSetup: View {
    let demo: DemoSession
    @Environment(\.webAuthenticationSession) private var session
    @AppStorage("googleIOSClientID") private var clientID = ""
    @State private var busy = false
    @State private var notice = ""

    var body: some View {
        Form {
            Section {
                TextField("iOS OAuth client ID", text: $clientID)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(busy || IOSGoogleMailbox.fixture)
            } footer: {
                Text("Use the public iOS client ID for com.ferqx.botmails. Never enter a client secret.")
            }
            Section {
                Button("Sign in with Google") { Task { await authorize() } }
                    .disabled(busy || IOSGoogleMailbox.fixture || clientID.isEmpty)
                    .accessibilityIdentifier("ios-google-sign-in")
                if busy { ProgressView() }
                if !notice.isEmpty { Text(verbatim: notice) }
            } footer: {
                Text("Google will ask for Gmail read and send access. Confirm each email in chat. Refresh replies to retrieve matching messages and tap a file to download it.")
            }
        }
        .navigationTitle("Google")
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
    }

    private func authorize() async {
        guard !busy, !IOSGoogleMailbox.fixture else { return }
        busy = true
        defer { busy = false }
        notice = ""
        do {
            let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
            let auth = try GmailIOSAuthorization(clientID: id)
            let state = UUID().uuidString
            let verifier = UUID().uuidString + UUID().uuidString
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            let callback = try await session.authenticate(using: auth.url(state: state, challenge: challenge),
                                                          callbackURLScheme: auth.scheme)
            let credential = try await auth.complete(callback: callback, state: state, verifier: verifier)
            try Task.checkCancellation()
            try IOSGoogleMailbox.store(.init(clientID: id, credential: credential))
            demo.refreshMailboxes()
            notice = "Connected \(credential.mailbox). Choose this address in Bots."
        } catch GmailAuthorization.Failure.invalidClient {
            notice = "Check the iOS client ID ending in .apps.googleusercontent.com."
        } catch {
            notice = "Sign-in didn’t finish. Check the client ID, Gmail permissions and Keychain access."
        }
    }
}
#endif

#if os(iOS)
/// One short-lived account cache per user action. Re-read grants after reconnecting.
actor IOSGmailTokens: GmailAccessTokens {
    private var accounts: [String: GmailAccount] = [:]

    func accessToken(for mailbox: String) async throws -> String {
        let account = try accounts[mailbox] ?? IOSGoogleMailbox.account(for: mailbox)
        accounts[mailbox] = account
        return try await account.accessToken(for: mailbox)
    }
}
#endif

#if DEBUG && os(iOS)
/// The simulated provider never calls URLSession or Keychain.
private struct PhoneFixtureToken: GmailAccessTokens {
    func accessToken(for mailbox: String) async throws -> String { "fixture" }
}

enum PhoneMailFixture {
    static var transport: GmailTransport {
        GmailTransport(tokens: PhoneFixtureToken()) { request in
            let path = request.url?.path ?? ""
            let payload: [String: Any]
            let bytes = Data("Sample content".utf8)
            if request.httpMethod == "POST" {
                try await PhoneFixtureSubject.shared.record(request.httpBody ?? Data())
                payload = ["id": "sent"]
            } else if path.hasSuffix("/sent") {
                let headers = [["name": "From", "value": "linked@example.test"],
                               ["name": "To", "value": "bot@example.test"],
                               ["name": "Subject", "value": await PhoneFixtureSubject.shared.value ?? ""],
                               ["name": "Message-ID", "value": "<sent@example.test>"]]
                payload = ["id": "sent", "threadId": "thread", "labelIds": ["SENT"], "payload": ["headers": headers]]
            } else if path.hasSuffix("/messages") {
                payload = ["messages": [["id": "reply", "threadId": "thread"]]]
            } else if path.hasSuffix("/reply") {
                guard let subject = await PhoneFixtureSubject.shared.value else { throw GmailTransport.Failure.unavailable }
                let headers = [["name": "From", "value": "bot@example.test"],
                               ["name": "Subject", "value": subject],
                               ["name": "Message-ID", "value": "<reply@example.test>"]]
                let parts: [[String: Any]] = [
                    ["mimeType": "text/plain", "body": ["data": Data("Report ready".utf8).base64EncodedString()]],
                    ["mimeType": "text/plain", "filename": "report.txt",
                     "body": ["size": bytes.count, "attachmentId": "report"]]
                ]
                payload = ["id": "reply", "threadId": "thread",
                           "payload": ["headers": headers, "mimeType": "multipart/mixed", "parts": parts]]
            } else if path.hasSuffix("/attachments/report") {
                payload = ["size": bytes.count, "data": bytes.base64EncodedString()]
            } else { throw GmailTransport.Failure.invalidResponse }
            return (try JSONSerialization.data(withJSONObject: payload), 200)
        }
    }
}

private actor PhoneFixtureSubject {
    static let shared = PhoneFixtureSubject()
    private(set) var value: String?
    func record(_ data: Data) throws {
        let raw = try JSONDecoder().decode([String: String].self, from: data)["raw"] ?? ""
        var encoded = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        encoded += String(repeating: "=", count: (4 - encoded.count % 4) % 4)
        let mime = String(decoding: Data(base64Encoded: encoded) ?? Data(), as: UTF8.self)
        value = mime.components(separatedBy: "\r\n").first(where: { $0.hasPrefix("Subject: ") })
            .map { String($0.dropFirst(9)) }
    }
}
#endif
