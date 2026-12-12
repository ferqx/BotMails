import BotMailsCore
import Foundation

extension ReplyCheck {
    /// Continue the first original in each chat. The earlier run stays
    /// immutable and each new turn gets its own submission receipt.
    static func checkContext(_ args: [String]) async throws {
        guard !MacGoogleAuthorization.isFixture else { throw Failure.arguments }
        let root = URL.applicationSupportDirectory.appendingPathComponent("BotMails")
        let base = root.appendingPathComponent(ConversationReceipt.directory)
        if args[1] == "--inspect-context" {
            guard args.count == 3, let id = UUID(uuidString: args[2]) else { throw Failure.arguments }
            try inspectContext(base.appendingPathComponent(id.uuidString))
            return
        }
        let planOnly = args[1] == "--plan-context"
        let start = args[1] == "--send-context"
        guard args.count == (planOnly ? 5 : 6), planOnly || args.last == "--use-keychain",
              let sourceID = UUID(uuidString: args[2]), let runID = UUID(uuidString: args[3]),
              sourceID != runID, args[4] == "--recipient-stdin",
              let input = readLine(), let recipient = GmailAuthorization.normalizedMailbox(input)
        else { throw Failure.arguments }
        let source = base.appendingPathComponent(sourceID.uuidString)
        let directory = base.appendingPathComponent(runID.uuidString)
        let files = FileManager.default
        if (planOnly || start) && files.fileExists(atPath: directory.path) { throw Failure.duplicateRun }
        let prior = try JSONDecoder().decode(ConversationCheck.self,
            from: Data(contentsOf: source.appendingPathComponent("plan.json")))
        let original = try DeliveryJournal.readSnapshot(at: source.appendingPathComponent("journal.json"))
        let previous = try prior.receipts(in: original)
        let exported = try JSONDecoder().decode([ConversationReceipt].self,
            from: Data(contentsOf: source.appendingPathComponent(ConversationReceipt.filename)))
        guard previous == exported else { throw Failure.invalidJournal }
        let planFile = directory.appendingPathComponent("context.json")
        let journalFile = directory.appendingPathComponent("journal.json")
        let check: ContextCheck
        if planOnly || start {
            check = try ContextCheck(sourceID: sourceID, receipts: previous)
        } else {
            check = try JSONDecoder().decode(ContextCheck.self, from: Data(contentsOf: planFile))
            guard check.sourceID == sourceID, files.fileExists(atPath: journalFile.path) else { throw Failure.invalidJournal }
            try check.validate(receipts: previous)
        }
        func route(_ step: ContextCheck.Step) throws -> Route {
            try Route.read(root: root, selection: .id(step.previous.conversationID), expectedRecipient: recipient)
        }
        let pair = try check.steps.map(route)
        guard pair[0].sender == pair[1].sender, pair.allSatisfy({ $0.botID == prior.botID })
        else { throw Failure.changedRoute }
        let parents = try check.steps.map { step -> (Delivery, Reply, String) in
            let receipt = step.previous
            guard let sent = original.deliveries.first(where: { $0.id == receipt.deliveryID }),
                  sent.sender == pair[0].sender, sent.recipient == recipient, sent.thread == nil,
                  let item = original.replies.first(where: { $0.id == receipt.id }),
                  item.deliveryID == sent.id, item.reply.inReplyTo == (sent.providerMessageID ?? sent.messageID),
                  item.reply.id.wholeMatch(of: /<[^<>\s]+>/) != nil
            else { throw Failure.invalidJournal }
            let resource = try String(contentsOf: source.appendingPathComponent(sent.id.uuidString), encoding: .utf8)
            guard resource.wholeMatch(of: /[A-Za-z0-9_-]+/) != nil else { throw Failure.invalidJournal }
            return (sent, item.reply, resource)
        }
        guard parents[0].0.subject != parents[1].0.subject, parents[0].2 != parents[1].2
        else { throw Failure.ambiguousRoute }
        report("CONTEXT_PLAN_VERIFIED chats=2 roots=A1,B1 messages=2 old_codes_in_request=0 recipient=matched")
        guard !planOnly else { return }

        report("Requesting BotMails Keychain access once")
        let account = try MacGoogleAuthorization.account(for: pair[0].sender)
        try await account.verify()
        let gmail = GmailTransport(tokens: account)
        var copies: [GmailSentCopy] = []
        for (parent, reply, resource) in parents {
            let copy = try await verifiedCopy(gmail, receipt: resource, delivery: parent)
            guard reply.inReplyTo == copy.messageID,
                  reply.gmailThreadID == nil || reply.gmailThreadID == copy.threadID else { throw Failure.wrongConversation }
            copies.append(copy)
        }
        let threads = Set(copies.map(\.threadID))
        guard threads.count == 2 else { throw Failure.ambiguousRoute }
        report("GOOGLE_PROFILE_AND_ORIGINAL_THREADS_VERIFIED distinct=2")
        if start {
            try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(check).write(to: planFile, options: .withoutOverwriting)
        }
        let journal = try DeliveryJournal(file: journalFile)
        if start {
            var ids: [UUID] = []
            for (i, step) in check.steps.enumerated() {
                let draft = ChatDraft(conversationID: pair[i].chatID, body: step.request)
                let queued = try await journal.enqueue(draft, in: pair[i].conversation,
                    replyingTo: parents[i].0, copy: copies[i], lastReply: parents[i].1)
                guard queued.count == 1, let id = queued.first,
                      let item = await journal.snapshot().deliveries.first(where: { $0.id == id }),
                      item.thread?.references == [copies[i].messageID, parents[i].1.id],
                      item.subject == parents[i].0.subject, item.thread?.gmailThreadID == copies[i].threadID
                else { throw Failure.invalidJournal }
                ids.append(id)
            }
            for (i, id) in ids.enumerated() {
                if i > 0 { try await Task.sleep(for: .seconds(12)) }
                guard try route(check.steps[i]) == pair[i] else { throw Failure.changedRoute }
                let submission = OneSubmission(gmail: gmail)
                report("SUBMITTING_CONTEXT_ONCE \(i + 1) code=\(check.steps[i].code)")
                try await journal.dispatch([id], using: submission)
                guard let receipt = await submission.receipt else {
                    let current = await journal.snapshot()
                    if current.deliveries.first(where: { $0.id == id })?.state == .notSent {
                        throw Failure.notSubmitted
                    }
                    report("UNCONFIRMED_NO_RESEND \(i + 1)")
                    throw Failure.unconfirmed
                }
                try Data(receipt.utf8).write(to: directory.appendingPathComponent(id.uuidString), options: .withoutOverwriting)
                report("GMAIL_CONTEXT_ACCEPTED \(i + 1)")
            }
        }
        let submitted = await journal.snapshot()
        guard submitted.deliveries.count == 2, submitted.messages.count == 2,
              let first = submitted.deliveries.first, let since = submitted.messages.compactMap(\.createdAt).min()
        else { throw Failure.invalidJournal }
        for (i, sent) in submitted.deliveries.enumerated() {
            guard sent.conversationID == pair[i].chatID, sent.botID == pair[i].botID,
                  sent.sender == pair[i].sender, sent.recipient == recipient, sent.body == check.steps[i].request,
                  sent.thread?.references == [copies[i].messageID, parents[i].1.id],
                  sent.thread?.gmailThreadID == copies[i].threadID else { throw Failure.invalidJournal }
            let receipt = try String(contentsOf: directory.appendingPathComponent(sent.id.uuidString), encoding: .utf8)
            let confirmed = try await verifiedCopy(gmail, receipt: receipt, delivery: sent)
            guard try await journal.recordSentCopy(confirmed) else { throw Failure.wrongConversation }
            report("CONTEXT_SENT_COPY_VERIFIED \(i + 1) subject=matched parent=matched references=matched thread=matched")
        }
        try await collectContext(check, directory: directory, gmail: gmail, journal: journal,
                                 first: first, since: since, threads: threads)
    }

    private static func collectContext(_ check: ContextCheck, directory: URL, gmail: GmailTransport,
                                       journal: DeliveryJournal, first: Delivery, since: Date,
                                       threads: Set<String>) async throws {
        let began = ContinuousClock.now
        var completed: [UUID: ConversationReceipt] = [:]
        var reads = 0
        while began.duration(to: .now) < .seconds(1800) {
            do {
                let replies = try await gmail.recentReplies(to: first, since: since, threadIDs: threads)
                let state = await journal.snapshot()
                for reply in replies where state.deliveries.contains(where: {
                    $0.providerMessageID == reply.inReplyTo && $0.verifiedThreadID == reply.gmailThreadID
                }) {
                    try await journal.ingest(reply)
                }
                let current = await journal.snapshot()
                for (i, step) in check.steps.enumerated() where completed[step.previous.conversationID] == nil {
                    guard let receipt = try step.receipt(in: current),
                          let entry = current.replies.first(where: { $0.id == receipt.id }) else { continue }
                    let parts = entry.reply.attachments ?? []
                    var saved: SavedAttachment?
                    var matches: Bool?
                    // No signature images or unrelated parts. Only the one
                    // requested test file is eligible for an explicit fetch.
                    let eligible = parts.filter { $0.name.lowercased() == "receipt.txt" &&
                        ["text/plain", "application/octet-stream"].contains($0.mimeType) &&
                        ($0.byteCount ?? 0) <= ContextCheck.fileLimit }
                    if eligible.count == 1, let part = eligible.first {
                        let bytes = try await gmail.download(part.id, from: entry, limit: ContextCheck.fileLimit)
                        let file = try SavedAttachment(attachment: part, data: bytes, replyID: receipt.id,
                                                       conversationID: receipt.conversationID, directory: directory)
                        matches = try step.matchesFile(file.read(from: directory))
                        saved = file
                    }
                    let row = try step.receipt(in: current, file: saved, fileMatches: matches)
                    completed[receipt.conversationID] = row
                    let summaries = check.steps.compactMap { completed[$0.previous.conversationID] }
                    try JSONEncoder().encode(summaries).write(to: directory.appendingPathComponent(ConversationReceipt.filename),
                                                             options: .atomic)
                    report("CONTEXT_REPLY \(i + 1) direct=true answer=\(receipt.answerMatched == true) prior=\(receipt.contextMatched == true) parts=\(parts.count) file_saved=\(saved != nil) file_matched=\(matches == true)")
                }
                if completed.count == 2 { try inspectContext(directory); return }
            } catch let error as GmailTransport.Failure {
                report("CONTEXT_RECEIVE_ERROR \(error)")
            } catch is URLError { report("TEMPORARY_READ_ERROR") }
            reads += 1
            if reads.isMultiple(of: 6) { report("CONTEXT_WAITING replies=\(completed.count) reads=\(reads)") }
            try await Task.sleep(for: .seconds(reads < 24 ? 5 : 20))
        }
        throw Failure.noReply
    }

    static func inspectContext(_ directory: URL) throws {
        let check = try JSONDecoder().decode(ContextCheck.self,
            from: Data(contentsOf: directory.appendingPathComponent("context.json")))
        let source = directory.deletingLastPathComponent().appendingPathComponent(check.sourceID.uuidString)
        let prior = try JSONDecoder().decode(ConversationCheck.self,
            from: Data(contentsOf: source.appendingPathComponent("plan.json")))
        let previous = try DeliveryJournal.readSnapshot(at: source.appendingPathComponent("journal.json"))
        try check.validate(receipts: prior.receipts(in: previous))
        let snapshot = try DeliveryJournal.readSnapshot(at: directory.appendingPathComponent("journal.json"))
        let rows = try JSONDecoder().decode([ConversationReceipt].self,
            from: Data(contentsOf: directory.appendingPathComponent(ConversationReceipt.filename)))
        guard rows.count == 2, snapshot.deliveries.count == 2, snapshot.messages.count == 2,
              snapshot.replies.count == 2,
              Set(snapshot.deliveries.compactMap(\.verifiedThreadID)).count == 2,
              Set(rows.map(\.conversationID)).count == 2, Set(rows.map(\.id)).count == 2
        else { throw Failure.invalidJournal }
        for (step, row) in zip(check.steps, rows) {
            guard let original = previous.deliveries.first(where: { $0.id == step.previous.deliveryID }),
                  let previousReply = previous.replies.first(where: { $0.id == step.previous.id }),
                  let sent = snapshot.deliveries.first(where: { $0.id == row.deliveryID }),
                  sent.sender == original.sender, sent.recipient == original.recipient,
                  sent.subject == original.subject, sent.thread?.references == [
                      original.providerMessageID ?? original.messageID, previousReply.reply.id
                  ] else { throw Failure.wrongConversation }
            let file = row.attachments?.first
            let matched = try file.map { try step.matchesFile($0.read(from: directory)) }
            guard try step.receipt(in: snapshot, file: file, fileMatches: matched) == row else {
                throw Failure.wrongConversation
            }
        }
        let answers = rows.filter { $0.answerMatched == true }.count
        let matchedContexts = rows.filter { $0.contextMatched == true }.count
        let files = rows.filter { $0.fileMatched == true }.count
        report("CONTEXT_REOPEN chats=2 direct=2 answers=\(answers) prior=\(matchedContexts) verified_files=\(files)")
        guard answers == 2, matchedContexts == 2, files == 2 else { throw Failure.mismatchedAnswer }
    }
}
