import BotMailsCore
import Foundation
import Testing

@Test func quotedTaskDoesNotQualifyAsTheAnswer() {
    let challenge = ReplyChallenge(runID: UUID())
    #expect(!challenge.request.contains(challenge.expected))
    #expect(challenge.classify(challenge.request) == .different)
    #expect(challenge.classify("> \(challenge.expected)") == .different)
    #expect(challenge.classify("Unrelated reply\n\n\(challenge.expected)") == .different)
    #expect(challenge.classify("PONG wrong-code") == .different)
    #expect(challenge.classify("\n \(challenge.expected)\r\n") == .exact)
    #expect(challenge.classify("\(challenge.expected)\r\n\r\n> \(challenge.request)") == .withFollowingText)
    #expect(challenge.classify("\(challenge.expected)\n\n--\nSignature") == .withFollowingText)
}
