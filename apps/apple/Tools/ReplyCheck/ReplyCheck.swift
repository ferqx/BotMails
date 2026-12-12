import BotMailsCore
import Foundation

/// Explicit, operator-initiated live check. This executable is never run by
/// XCTest, normal app startup, background verification or a build phase.
@main @MainActor
struct ReplyCheck {
    enum Failure: Error {
        case arguments, ambiguousRoute, changedRoute, duplicateRun, invalidJournal
        case notSubmitted, unconfirmed, noReply, mismatchedAnswer, wrongConversation, unlinkedAnswer
    }

    struct Route: Equatable {
        let chatID: UUID
        let chatTitle: String
        let botID: UUID
        let name: String
        let recipient: String
        let sender: String

        var conversation: Conversation {
            let bot = Bot(id: botID, name: name, address: recipient, sender: sender)
            return Conversation(id: chatID, title: chatTitle, bots: [bot])
        }

        /// Read only the user's selected route. Never open the demo journal,
        /// drafts or history, and never accept a fallback account.
        enum Selection { case named(String), id(UUID) }
        static func read(root: URL, selection: Selection, expectedRecipient: String) throws -> Route {
            struct Chat: Decodable { let id: UUID; let title: String; let botIDs: [UUID] }
            struct Entry: Decodable {
                let id: UUID
                let name, address, sender: String
                let senderProvider: String?
            }
            let folder = root.appendingPathComponent("OfflineDemo")
            let chats = try JSONDecoder().decode([Chat].self, from: Data(contentsOf: folder.appendingPathComponent("chats.json")))
            let bots = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: folder.appendingPathComponent("bots.json")))
            let matches = chats.filter { chat in
                switch selection {
                case .id(let id): chat.id == id
                case .named(let name): chat.title == name
                }
            }
            guard matches.count == 1, let chat = matches.first, chat.botIDs.count == 1 else {
                throw Failure.ambiguousRoute
            }
            let targets = bots.filter { $0.id == chat.botIDs.first }
            guard targets.count == 1, let bot = targets.first, bot.senderProvider == "google",
                  GmailAuthorization.normalizedMailbox(bot.sender) == bot.sender,
                  GmailAuthorization.normalizedMailbox(bot.address) == bot.address,
                  bot.address == expectedRecipient, bot.sender != bot.address else {
                throw Failure.ambiguousRoute
            }
            return Route(chatID: chat.id, chatTitle: chat.title, botID: bot.id, name: bot.name,
                         recipient: bot.address, sender: bot.sender)
        }
    }

    actor OneSubmission: MailTransport {
        private let gmail: GmailTransport
        private var started = false
        private(set) var receipt: String?

        init(gmail: GmailTransport) { self.gmail = gmail }

        func send(_ delivery: Delivery) async -> ThreadState.SendResult {
            guard !started else { return .indeterminate }
            started = true
            let response = await gmail.submit(delivery)
            receipt = response.receipt
            return response.result
        }
    }

    static func report(_ status: String) {
        let timestamp = Date.now.formatted(.iso8601)
        FileHandle.standardOutput.write(Data("\(timestamp) \(status)\n".utf8))
    }

    static func main() async {
        do {
            try await run()
        } catch let failure as Failure {
            report("CHECK_STOPPED \(failure)")
            exit(1)
        } catch let failure as GmailAuthorization.Failure {
            report("GOOGLE_AUTHORIZATION \(failure)")
            exit(1)
        } catch let failure as MacOAuthError {
            report("ACCOUNT_ACCESS \(failure)")
            exit(1)
        } catch let error as URLError {
            report("NETWORK_ERROR \(error.errorCode)")
            exit(1)
        } catch {
            // Do not print error descriptions, HTTP bodies or URLs containing account data.
            report("CHECK_STOPPED \(String(describing: type(of: error)))")
            exit(1)
        }
    }

    private static func run() async throws {
        let args = CommandLine.arguments
        if args.count > 1, ["--plan-work", "--send-work", "--inspect-work"].contains(args[1]) {
            try await checkWork(args)
            return
        }
        if args.count > 1, ["--plan-context", "--send-context", "--receive-context", "--inspect-context"].contains(args[1]) {
            try await checkContext(args)
            return
        }
        if args.count > 1, ["--plan-three", "--send-three", "--receive-three", "--inspect-three"].contains(args[1]) {
            try await checkConversations(args)
            return
        }
        guard args.count == 6, ["--send-once", "--receive-only"].contains(args[1]),
              !args[2].isEmpty, args[3] == "--recipient-stdin",
              let runID = UUID(uuidString: args[4]), args[5] == "--use-keychain",
              !MacGoogleAuthorization.isFixture, let input = readLine(),
              let recipient = GmailAuthorization.normalizedMailbox(input) else { throw Failure.arguments }
        let start = args[1] == "--send-once"
        let root = URL.applicationSupportDirectory.appendingPathComponent("BotMails")
        let route = try Route.read(root: root, selection: .named(args[2]), expectedRecipient: recipient)
        let parent = root.appendingPathComponent("Live/ReplyChecks")
        let directory = parent.appendingPathComponent(runID.uuidString)
        let journalURL = directory.appendingPathComponent("journal.json")
        let receiptURL = directory.appendingPathComponent("receipt")
        let files = FileManager.default
        if start && files.fileExists(atPath: directory.path) { throw Failure.duplicateRun }
        if !start && !files.fileExists(atPath: journalURL.path) { throw Failure.invalidJournal }
        let challenge = ReplyChallenge(runID: runID)
        report("ROUTE_VERIFIED requesting BotMails Keychain access")
        let account = try MacGoogleAuthorization.account(for: route.sender)
        try await account.verify()
        report("GOOGLE_PROFILE_MATCH")
        let gmail = GmailTransport(tokens: account)
        if start {
            guard try Route.read(root: root, selection: .named(args[2]), expectedRecipient: recipient) == route else {
                throw Failure.changedRoute
            }
            let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
            try files.createDirectory(at: parent, withIntermediateDirectories: true, attributes: permissions)
            // Exclusive directory creation prevents a repeated start from sending again.
            try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: permissions)
        }
        let journal = try DeliveryJournal(file: journalURL)
        var receipt: String?
        if start {
            let submission = OneSubmission(gmail: gmail)
            report("SUBMITTING_ONCE")
            try await journal.send(challenge.request, in: route.conversation, using: submission)
            receipt = await submission.receipt
            if let receipt { try Data(receipt.utf8).write(to: receiptURL, options: .atomic) }
        } else {
            receipt = try? String(contentsOf: receiptURL, encoding: .utf8)
        }
        let sent = await journal.snapshot()
        guard sent.messages.count == 1, let message = sent.messages.first, let created = message.createdAt,
              sent.deliveries.count == 1, let delivery = sent.deliveries.first,
              delivery.conversationID == route.chatID, delivery.sender == route.sender,
              delivery.recipient == route.recipient, delivery.body.contains(challenge.code) else { throw Failure.invalidJournal }
        switch delivery.state {
        case .sent, .replied: report("GMAIL_ACCEPTED")
        case .unknown, .sending: report("UNCONFIRMED_NO_RESEND")
        case .notSent, .queued: throw Failure.notSubmitted
        }
        if let receipt {
            do {
                let id = try await gmail.sentMessageID(receipt: receipt, for: delivery)
                if id != delivery.messageID {
                    if delivery.providerMessageID != id {
                        guard try await journal.recordSentMessageID(id, for: delivery.id) else { throw Failure.invalidJournal }
                    }
                    report("SENT_COPY_VERIFIED messageID=provider")
                } else {
                    report("SENT_COPY_VERIFIED messageID=original")
                }
            } catch {
                report("SENT_COPY_NOT_VERIFIED no resend")
            }
        }
        let began = ContinuousClock.now
        var misses = 0
        while began.duration(to: .now) < .seconds(1800) {
            let snapshot = await journal.snapshot()
            if let entry = snapshot.replies.first {
                let history = ChatHistory(snapshot)
                guard history.latestReplyChatID == route.chatID, entry.deliveryID == delivery.id,
                      history.replies[route.chatID]?.count == 1,
                      case .reply(_, let parent) = history.events[route.chatID]?.last,
                      parent.id == message.id else { throw Failure.wrongConversation }
                let reply = entry.reply
                let body = reply.body.trimmingCharacters(in: .whitespacesAndNewlines)
                let seconds = max(0, Int((entry.archivedAt ?? .now).timeIntervalSince(created)))
                let match = reply.inReplyTo == nil ? "references-or-subject" : "direct-parent"
                report("ROUTED_REPLY sender=matched chat=matched parent=\(match) elapsed=\(seconds)s")
                switch challenge.classify(body) {
                case .exact:
                    report("EXACT_ANSWER \(challenge.expected)")
                case .withFollowingText:
                    report("ANSWER_WITH_FOLLOWING_TEXT \(challenge.expected)")
                case .different:
                    report("UNEXPECTED_ANSWER contains_code=\(body.contains(challenge.code))")
                    throw Failure.mismatchedAnswer
                }
                return
            }
            do {
                let candidates = try await gmail.recentReplies(to: delivery, since: created)
                for reply in candidates {
                    if try await journal.ingest(reply) { break }
                    if challenge.classify(reply.body) != .different {
                        // A correct challenge answer is evidence of a reply, but
                        // cannot override missing or conflicting routing headers.
                        report("ANSWER_RECEIVED_BUT_UNLINKED has_parent=\(reply.inReplyTo != nil) has_marker=\(reply.subject?.contains(delivery.subject) == true)")
                        throw Failure.unlinkedAnswer
                    }
                }
                if !(await journal.snapshot()).replies.isEmpty { continue }
                if misses == 0 || misses.isMultiple(of: 5) {
                    report("WAITING_FOR_REPLY candidates=\(candidates.count)")
                }
            } catch let error as GmailTransport.Failure {
                report("GMAIL_READ_ERROR \(error)")
            } catch is URLError {
                report("TEMPORARY_READ_ERROR")
            }
            misses += 1
            try await Task.sleep(for: .seconds(misses < 12 ? 5 : misses < 28 ? 15 : 45))
        }
        throw Failure.noReply
    }
}
