@testable import BotMailsCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

private func fixtureClient() throws -> GmailDesktopClient {
    try GmailDesktopClient.importJSON(Data(
        #"{"installed":{"client_id":"fixture.apps.googleusercontent.com","client_secret":"fixture&secret+only"}}"#.utf8
    ))
}

@Test func desktopGmailUsesPKCEAndReturnsTheVerifiedProfile() async throws {
    let client = try fixtureClient()
    let auth = GmailAuthorization(client: client) { request in
        switch request.url?.host() {
        case "oauth2.googleapis.com":
            #expect(request.httpMethod == "POST")
            let sent = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            #expect(sent.contains("code=one%2Btwo%26three"))
            #expect(sent.contains("code_verifier=private-verifier"))
            #expect(sent.contains("client_secret=fixture%26secret%2Bonly"))
            return (try JSONSerialization.data(withJSONObject: [
                "access_token": "test-access", "refresh_token": "test-refresh",
                "expires_in": 3600, "token_type": "Bearer",
                "scope": GmailAuthorization.scopes.sorted().joined(separator: " "),
            ]), 200)
        case "gmail.googleapis.com":
            #expect(request.url?.path() == "/gmail/v1/users/me/profile")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-access")
            return (Data(#"{"emailAddress":"Owner@Example.Test"}"#.utf8), 200)
        default:
            Issue.record("Unexpected authorization endpoint")
            throw GmailAuthorization.Failure.unavailable
        }
    }
    let url = auth.authorizationURL(port: 49_128, state: "unguessable", challenge: "challenge")
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    #expect(url.host() == "accounts.google.com")
    #expect(query.contains(.init(name: "code_challenge_method", value: "S256")))
    #expect(query.contains(.init(name: "code_challenge", value: "challenge")))
    #expect(query.contains(.init(name: "state", value: "unguessable")))
    #expect(query.contains(.init(name: "redirect_uri", value: "http://127.0.0.1:49128/oauth/google")))
    #expect(!query.contains { $0.name == "client_secret" || $0.name == "code_verifier" })
    let result = try await auth.complete(code: "one+two&three", verifier: "private-verifier", port: 49_128)
    #expect(result.mailbox == "owner@example.test")
    #expect(result.refreshToken == "test-refresh")
}

@Test func missingScopeNeverQueriesProfile() async throws {
    let auth = GmailAuthorization(client: try fixtureClient()) { request in
        guard request.url?.host() == "oauth2.googleapis.com" else {
            Issue.record("Must reject partial grants before requesting Gmail profile")
            throw GmailAuthorization.Failure.unavailable
        }
        return (Data(#"{"access_token":"a","refresh_token":"b","expires_in":3600,"token_type":"Bearer","scope":"https://www.googleapis.com/auth/gmail.readonly"}"#.utf8), 200)
    }
    await #expect(throws: GmailAuthorization.Failure.insufficientScope) {
        try await auth.complete(code: "code", verifier: "verifier", port: 49_128)
    }
}

@Test func webOAuthConfigurationIsNotAccepted() {
    #expect(throws: GmailAuthorization.Failure.invalidClient) {
        try GmailDesktopClient.importJSON(Data(
            #"{"web":{"client_id":"fixture.apps.googleusercontent.com","client_secret":"fixture-only"}}"#.utf8
        ))
    }
}

@Test func boundGmailSessionRechecksTheProfileAfterRenewal() async throws {
    let original = GmailCredential(mailbox: "sender@example.test", accessToken: "expired",
                                   refreshToken: "fixture-refresh", expiresAt: .distantPast)
    for matches in [true, false] {
        let auth = GmailAuthorization(client: try fixtureClient()) { request in
            if request.url?.host == "oauth2.googleapis.com" {
                return (Data(#"{"access_token":"renewed","expires_in":3600,"token_type":"Bearer"}"#.utf8), 200)
            }
            #expect(request.url?.path == "/gmail/v1/users/me/profile")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer renewed")
            let address = matches ? "Sender@example.test" : "other@example.test"
            return (try JSONSerialization.data(withJSONObject: ["emailAddress": address]), 200)
        }
        let account = GmailAccount(authorization: auth, credential: original)
        await #expect(throws: GmailAuthorization.Failure.invalidMailbox) {
            try await account.accessToken(for: "other@example.test")
        }
        if matches {
            try await account.verify()
            #expect(try await account.accessToken(for: original.mailbox) == "renewed")
        } else {
            await #expect(throws: GmailAuthorization.Failure.invalidMailbox) { try await account.verify() }
        }
    }
}
