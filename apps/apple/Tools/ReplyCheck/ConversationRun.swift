import BotMailsCore
import Foundation

extension ReplyCheck {
    /// One authorization, one receiving mailbox, one Bot and one journal for
    /// both chats. Nothing in the email asks the Bot to choose a local chat.
    static func checkConversations(_ args: [String]) async throws {
        guard !MacGoogleAuthorization.isFixture else { throw Failure.arguments }
        let root = URL.applicationSupportDirectory.appendingPathComponent("BotMails")
        let parent = root.appendingPathComponent(ConversationReceipt.directory)
        if args[1] == "--inspect-three" {
            guard args.count == 3, let id = UUID(uuidString: args[2]) else { throw Failure.arguments }
            try verifySavedRun(parent.appendingPathComponent(id.uuidString))
            return
        }
        let planOnly = args[1] == "--plan-three"
        let start = args[1] == "--send-three"
        guard args.count == (planOnly ? 6 : 7), planOnly || args.last == "--use-keychain",
              let a = UUID(uuidString: args[2]), let b = UUID(uuidString: args[3]), a != b,
              args[4] == "--recipient-stdin", let runID = UUID(uuidString: args[5]),
              let input = readLine(), let recipient = GmailAuthorization.normalizedMailbox(input) else {
            throw Failure.arguments
        }
        let directory = parent.appendingPathComponent(runID.uuidString)
        let planFile = directory.appendingPathComponent("plan.json")
        let journalFile = directory.appendingPathComponent("journal.json")
        let files = FileManager.default
        if (planOnly || start) && files.fileExists(atPath: directory.path) { throw Failure.duplicateRun }
        func routes() throws -> [Route] {
            let pair = try [a, b].map { try Route.read(root: root, selection: .id($0), expectedRecipient: recipient) }
            guard pair[0].botID == pair[1].botID, pair[0].sender == pair[1].sender else {
                throw Failure.ambiguousRoute
            }
            return pair
        }
        let pair = try routes()
        let check: ConversationCheck
        if start || planOnly {
            check = try ConversationCheck(first: pair[0].conversation, second: pair[1].conversation)
        } else {
            check = try JSONDecoder().decode(ConversationCheck.self, from: Data(contentsOf: planFile))
            try check.validate()
            guard check.botID == pair[0].botID,
                  check.steps.map(\.draft.conversationID) == [a, a, b],
                  files.fileExists(atPath: journalFile.path) else { throw Failure.invalidJournal }
        }
        report("PLAN_VERIFIED chats=2 bot=1 sender=1 recipient=matched A=2 B=1")
        guard !planOnly else { return }

        report("Requesting BotMails Keychain access once")
        let account = try MacGoogleAuthorization.account(for: pair[0].sender)
        try await account.verify()
        let gmail = GmailTransport(tokens: account)
        report("GOOGLE_PROFILE_MATCH")
        if start {
            let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
            try files.createDirectory(at: parent, withIntermediateDirectories: true, attributes: permissions)
            try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: permissions)
            try JSONEncoder().encode(check).write(to: planFile, options: .withoutOverwriting)
        }
        let journal = try DeliveryJournal(file: journalFile)
        if start {
            guard await journal.snapshot().messages.isEmpty else { throw Failure.duplicateRun }
            for (index, step) in check.steps.enumerated() {
                if index > 0 { try await Task.sleep(for: .seconds(12)) }
                guard try routes() == pair,
                      let route = pair.first(where: { $0.chatID == step.draft.conversationID })
                else { throw Failure.changedRoute }
                let ids = try await journal.enqueue(step.draft, in: route.conversation)
                guard ids.count == 1, let id = ids.first else { throw Failure.invalidJournal }
                let submission = OneSubmission(gmail: gmail)
                report("SUBMITTING_ONCE \(label(index)) code=\(step.challenge.code)")
                try await journal.dispatch(ids, using: submission)
                guard let delivery = await journal.snapshot().deliveries.first(where: { $0.id == id }) else {
                    throw Failure.invalidJournal
                }
                if delivery.state == .unknown { report("UNCONFIRMED_NO_RESEND \(label(index))"); continue }
                guard delivery.state == .sent, let receipt = await submission.receipt else {
                    throw Failure.notSubmitted
                }
                try Data(receipt.utf8).write(to: directory.appendingPathComponent(id.uuidString), options: .atomic)
                report("GMAIL_ACCEPTED \(label(index))")
                // A2 must use the verified A1 Message-ID and Gmail thread.
                // Waiting until all three are sent would create a new thread.
                if index == 0 {
                    let copy = try await verifiedCopy(gmail, receipt: receipt, delivery: delivery)
                    guard try await journal.recordSentCopy(copy) else { throw Failure.invalidJournal }
                    report("SENT_COPY_VERIFIED A1 rewritten=\(copy.messageID != delivery.messageID)")
                }
            }
        }

        let submitted = await journal.snapshot()
        guard submitted.deliveries.count == 3,
              submitted.deliveries.allSatisfy({ $0.sender == pair[0].sender && $0.recipient == recipient }),
              let since = submitted.messages.compactMap(\.createdAt).min(),
              let first = submitted.deliveries.first else { throw Failure.invalidJournal }
        _ = try check.receipts(in: submitted)
        for (index, delivery) in submitted.deliveries.enumerated()
            where delivery.state == .sent && delivery.verifiedThreadID == nil {
            guard let receipt = try? String(contentsOf: directory.appendingPathComponent(delivery.id.uuidString),
                                            encoding: .utf8) else { continue }
            let copy = try await verifiedCopy(gmail, receipt: receipt, delivery: delivery)
            guard try await journal.recordSentCopy(copy) else { throw Failure.invalidJournal }
            report("SENT_COPY_VERIFIED \(label(index)) rewritten=\(copy.messageID != delivery.messageID)")
        }
        let outbound = await journal.snapshot()
        let began = ContinuousClock.now
        var announced = Set<UUID>()
        var reads = 0
        while began.duration(to: .now) < .seconds(1800) {
            do {
                // A single search across both chats. Only the mail headers and
                // immutable delivery routes decide where each response belongs.
                let candidates = try await gmail.recentReplies(to: first, since: since)
                for candidate in candidates { try await journal.ingest(candidate) }
                reads += 1
            } catch let error as GmailTransport.Failure {
                report("GMAIL_READ_ERROR \(error)")
            } catch is URLError {
                report("TEMPORARY_READ_ERROR")
            }
            let current = await journal.snapshot()
            let received = try check.receipts(in: current)
            if received.count != announced.count {
                try JSONEncoder().encode(received).write(
                    to: directory.appendingPathComponent(ConversationReceipt.filename), options: .atomic)
            }
            for receipt in received where announced.insert(receipt.id).inserted {
                guard let index = check.steps.firstIndex(where: { $0.draft.id == receipt.messageID }) else {
                    throw Failure.wrongConversation
                }
                let elapsed = Int(receipt.receivedAt.timeIntervalSince(receipt.sentAt))
                report("VERIFIED \(label(index)) code=\(receipt.code) direct=\(receipt.direct) elapsed=\(elapsed)s")
            }
            if received.count == 3 {
                if outbound.replies.isEmpty {
                    try verifyLateReply(check, outbound: outbound, arrived: current, receipts: received)
                }
                try verifySavedRun(directory)
                return
            }
            if reads.isMultiple(of: 6) {
                report("WAITING_FOR_REPLIES matched=\(current.replies.count) verified=\(received.count) reads=\(reads)")
            }
            try await Task.sleep(for: .seconds(reads < 24 ? 5 : 20))
        }
        throw Failure.noReply
    }

    private static func label(_ index: Int) -> String { ["A1", "A2", "B1"][index] }

    static func verifiedCopy(_ gmail: GmailTransport, receipt: String, delivery: Delivery) async throws -> GmailSentCopy {
        for attempt in 1...3 {
            do { return try await gmail.sentCopy(receipt: receipt, for: delivery) }
            catch {
                if attempt == 3 { throw error }
                try await Task.sleep(for: .seconds(2))
            }
        }
        throw Failure.invalidJournal
    }

    private static func verifyLateReply(_ check: ConversationCheck, outbound: ThreadState,
                                        arrived: ThreadState, receipts: [ConversationReceipt]) throws {
        var replay = outbound
        for item in receipts.reversed() {
            guard let reply = arrived.replies.first(where: { $0.id == item.id })?.reply,
                  replay.ingest(reply), !replay.ingest(reply),
                  replay.replies.last?.deliveryID == item.deliveryID else { throw Failure.wrongConversation }
        }
        guard try check.receipts(in: replay).map(\.messageID) == receipts.map(\.messageID) else {
            throw Failure.wrongConversation
        }
        report("MEMORY_REPLAY B1,A2,A1 late_parent=matched duplicates=0")
    }

    private static func verifySavedRun(_ directory: URL) throws {
        let check = try JSONDecoder().decode(ConversationCheck.self,
            from: Data(contentsOf: directory.appendingPathComponent("plan.json")))
        let saved = try DeliveryJournal.readSnapshot(at: directory.appendingPathComponent("journal.json"))
        let receipts = try check.receipts(in: saved)
        let exported = try JSONDecoder().decode([ConversationReceipt].self,
            from: Data(contentsOf: directory.appendingPathComponent(ConversationReceipt.filename)))
        let history = ChatHistory(saved)
        guard receipts.count == 3, receipts == exported, saved.replies.count == receipts.count,
              history.replies.count == 2,
              history.replies[check.steps[0].draft.conversationID]?.count == 2,
              history.replies[check.steps[2].draft.conversationID]?.count == 1 else {
            throw Failure.wrongConversation
        }
        if saved.deliveries.contains(where: { $0.botID != nil }) {
            let ordered = try receipts.map { row -> Delivery in
                guard let item = saved.deliveries.first(where: { $0.id == row.deliveryID }),
                      item.verifiedThreadID != nil, item.botID == check.botID else { throw Failure.invalidJournal }
                return item
            }
            guard ordered[0].verifiedThreadID == ordered[1].verifiedThreadID,
                  ordered[0].verifiedThreadID != ordered[2].verifiedThreadID,
                  ordered[1].thread?.inReplyTo == ordered[0].providerMessageID,
                  ordered[0].subject == ordered[1].subject, ordered[0].subject != ordered[2].subject
            else { throw Failure.wrongConversation }
            report("THREADS_VERIFIED A1+A2 and B1")
        } else {
            report("LEGACY_RUN independent_subjects=true")
        }
        report("REOPEN_VERIFIED chats=2 A=2 B=1 direct=\(receipts.filter(\.direct).count) misrouted=0 duplicates=0")
    }
}
