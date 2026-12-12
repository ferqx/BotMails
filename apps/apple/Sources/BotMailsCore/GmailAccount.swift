import Foundation

/// A single, account-bound session. A refreshed token has to prove its identity
/// before it can be used. The session does not write credentials to disk.
public actor GmailAccount: GmailAccessTokens {
    private let authorization: GmailAuthorization
    private var credential: GmailCredential
    private var verified = false

    public init(authorization: GmailAuthorization, credential: GmailCredential) {
        self.authorization = authorization
        self.credential = credential
    }

    public func verify() async throws {
        _ = try await accessToken(for: credential.mailbox)
    }

    public func accessToken(for mailbox: String) async throws -> String {
        guard mailbox == credential.mailbox else { throw GmailAuthorization.Failure.invalidMailbox }
        let expiring = credential.expiresAt.timeIntervalSinceNow < 90
        if verified && !expiring { return credential.accessToken }
        var candidate = credential
        if expiring { candidate = try await authorization.refresh(candidate) }
        let actual: String
        do {
            actual = try await authorization.profileMailbox(accessToken: candidate.accessToken)
        } catch GmailAuthorization.Failure.reauthorize where !expiring {
            candidate = try await authorization.refresh(candidate)
            actual = try await authorization.profileMailbox(accessToken: candidate.accessToken)
        }
        guard actual == mailbox else { throw GmailAuthorization.Failure.invalidMailbox }
        credential = candidate
        verified = true
        return candidate.accessToken
    }
}
