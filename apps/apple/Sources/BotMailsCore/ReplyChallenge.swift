import Foundation

/// The expected answer never appears verbatim in the request. Quoting the
/// original request alone must not count as a successful response.
public struct ReplyChallenge: Sendable {
    public let code: String

    public init(runID: UUID) {
        code = String(runID.uuidString.prefix(8))
    }

    public var request: String {
        "Please send an email reply to this message using Dotmail’s normal Reply action. " +
        "On the first line of your reply, write PONG followed by one space and the code \(code). " +
        "Dotmail’s automatic quotation of the original message and any signature are fine. Please send the reply with those defaults."
    }

    public var expected: String { "PONG \(code)" }

    public enum Answer: Equatable, Sendable { case exact, withFollowingText, different }

    public func classify(_ body: String) -> Answer {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == expected { return .exact }
        if text.split(whereSeparator: \.isNewline).first?.trimmingCharacters(in: .whitespaces) == expected {
            return .withFollowingText
        }
        return .different
    }
}
