import BotMailsCore
import Foundation

extension ReplyCheck {
    private struct WorkSource {
        let route: Route
        let parent: Delivery
        let response: Reply
        let archiveID: UUID
        let resource: String
    }

    private struct WorkPlan: Codable {
        let sourceID: UUID
        let drafts: [ChatDraft]
    }

    private static func workSources(at root: URL, sourceID: UUID, recipient: String) throws -> [WorkSource] {
        let source = root.appendingPathComponent(ConversationReceipt.directory).appendingPathComponent(sourceID.uuidString)
        try inspectContext(source)
        let prior = try DeliveryJournal.readSnapshot(at: source.appendingPathComponent("journal.json"))
        let rows = try JSONDecoder().decode([ConversationReceipt].self,
            from: Data(contentsOf: source.appendingPathComponent(ConversationReceipt.filename)))
        let result = try rows.map { row -> WorkSource in
            let route = try Route.read(root: root, selection: .id(row.conversationID), expectedRecipient: recipient)
            guard let item = prior.deliveries.first(where: { $0.id == row.deliveryID }),
                  let entry = prior.replies.first(where: { $0.id == row.id }),
                  item.botID == route.botID, item.sender == route.sender, item.recipient == route.recipient,
                  item.conversationID == route.chatID, entry.deliveryID == item.id, item.verifiedThreadID != nil,
                  item.verifiedThreadID == entry.reply.gmailThreadID, entry.reply.inReplyTo == item.providerMessageID,
                  entry.reply.id.wholeMatch(of: /<[^<>\s]+>/) != nil else { throw Failure.changedRoute }
            let resource = try String(contentsOf: source.appendingPathComponent(item.id.uuidString), encoding: .utf8)
            return WorkSource(route: route, parent: item, response: entry.reply, archiveID: entry.id, resource: resource)
        }
        guard result.count == 2, result[0].route.botID == result[1].route.botID,
              result[0].route.sender == result[1].route.sender, result[0].route.chatID != result[1].route.chatID,
              result[0].parent.verifiedThreadID != result[1].parent.verifiedThreadID else {
            throw Failure.ambiguousRoute
        }
        return result
    }

    static func checkWork(_ args: [String]) async throws {
        guard !MacGoogleAuthorization.isFixture else { throw Failure.arguments }
        let root = URL.applicationSupportDirectory.appendingPathComponent("BotMails")
        let base = root.appendingPathComponent(ConversationReceipt.directory)
        if args[1] == "--inspect-work" {
            guard args.count == 3, let id = UUID(uuidString: args[2]) else { throw Failure.arguments }
            try inspectWork(base.appendingPathComponent(id.uuidString))
            return
        }
        let planOnly = args[1] == "--plan-work"
        guard args.count == (planOnly ? 5 : 6), planOnly || args.last == "--use-keychain",
              let sourceID = UUID(uuidString: args[2]), let id = UUID(uuidString: args[3]), id != sourceID,
              args[4] == "--recipient-stdin", let input = readLine(),
              let recipient = GmailAuthorization.normalizedMailbox(input) else { throw Failure.arguments }
        let directory = base.appendingPathComponent(id.uuidString)
        guard !FileManager.default.fileExists(atPath: directory.path) else { throw Failure.duplicateRun }
        let inputs = try workSources(at: root, sourceID: sourceID, recipient: recipient)
        let drafts = WorkBrief.allCases.map { ChatDraft(conversationID: inputs[$0.lane].route.chatID, body: $0.request) }
        let plan = WorkPlan(sourceID: sourceID, drafts: drafts)
        guard drafts.count == 4, Set(drafts.map(\.id)).count == 4,
              Set(WorkBrief.allCases.map(\.filename)).count == 4 else { throw Failure.invalidJournal }
        report("WORK_PLAN_VERIFIED roots=2 bot=1 recipient=matched office=2 research=2")
        guard !planOnly else { return }
        report("Requesting BotMails Keychain access once")
        let account = try MacGoogleAuthorization.account(for: inputs[0].route.sender)
        try await account.verify()
        let gmail = GmailTransport(tokens: account)
        var originals: [GmailSentCopy] = []
        for input in inputs {
            let copy = try await verifiedCopy(gmail, receipt: input.resource, delivery: input.parent)
            guard copy.threadID == input.parent.verifiedThreadID, copy.messageID == input.response.inReplyTo
            else { throw Failure.wrongConversation }
            originals.append(copy)
        }
        report("WORK_GOOGLE_PROFILE_AND_BOTH_PARENTS_VERIFIED")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(plan).write(to: directory.appendingPathComponent("work.json"), options: .withoutOverwriting)
        let journal = try DeliveryJournal(file: directory.appendingPathComponent("journal.json"))
        var rows: [Int: WorkTurn] = [:]
        var submitted = Set<Int>()
        let start = ContinuousClock.now
        var lastSubmission: ContinuousClock.Instant?
        var polls = 0
        while start.duration(to: .now) < .seconds(2700) {
            // Follow-ups are predetermined. Only the receipt of the correct
            // direct reply can unlock the next step in that same lane.
            for (i, brief) in WorkBrief.allCases.enumerated() where !submitted.contains(i) {
                if i >= 2 && rows[i - 2] == nil { continue }
                let input = inputs[brief.lane]
                let route = input.route
                if let lastSubmission {
                    try await ContinuousClock().sleep(until: lastSubmission.advanced(by: .seconds(12)))
                }
                guard try Route.read(root: root, selection: .id(route.chatID), expectedRecipient: recipient) == route
                else { throw Failure.changedRoute }
                let draft = drafts[i]
                let ids: [UUID]
                let expectedParent: String
                if i < 2 {
                    expectedParent = input.response.id
                    ids = try await journal.enqueue(draft, in: route.conversation, replyingTo: input.parent,
                        copy: originals[brief.lane], lastReply: input.response)
                } else {
                    guard let row = rows[i - 2],
                          let parent = await journal.snapshot().replies.first(where: { $0.id == row.id }) else {
                        throw Failure.wrongConversation
                    }
                    expectedParent = parent.reply.id
                    ids = try await journal.enqueue(draft, in: route.conversation)
                }
                guard ids.count == 1, let deliveryID = ids.first,
                      let queued = await journal.snapshot().deliveries.first(where: { $0.id == deliveryID }),
                      queued.subject == input.parent.subject, queued.body == brief.request,
                      queued.thread?.gmailThreadID == originals[brief.lane].threadID,
                      queued.thread?.inReplyTo == expectedParent,
                      queued.thread?.references.first == input.parent.thread?.references.first,
                      queued.sender == route.sender, queued.recipient == recipient,
                      submitted.insert(i).inserted, submitted.count <= 4 else { throw Failure.wrongConversation }
                let transport = OneSubmission(gmail: gmail)
                report("WORK_SUBMITTING_ONCE \(brief.rawValue)")
                try await journal.dispatch(ids, using: transport)
                lastSubmission = .now
                guard let resource = await transport.receipt else {
                    if await journal.snapshot().deliveries.first(where: { $0.id == deliveryID })?.state == .notSent {
                        throw Failure.notSubmitted
                    }
                    report("WORK_UNCONFIRMED_NO_RESEND \(brief.rawValue)")
                    throw Failure.unconfirmed
                }
                try Data(resource.utf8).write(to: directory.appendingPathComponent(deliveryID.uuidString),
                                              options: .withoutOverwriting)
                report("WORK_ACCEPTED \(brief.rawValue)")
                let copy = try await verifiedCopy(gmail, receipt: resource, delivery: queued)
                guard copy.threadID == originals[brief.lane].threadID,
                      try await journal.recordSentCopy(copy) else { throw Failure.wrongConversation }
                report("WORK_SENT_COPY_VERIFIED \(brief.rawValue) subject=matched parent=matched thread=matched")
            }

            do {
                let snapshot = await journal.snapshot()
                guard let first = snapshot.deliveries.first, let since = snapshot.messages.compactMap(\.createdAt).min()
                else { throw Failure.invalidJournal }
                let candidates = try await gmail.recentReplies(to: first, since: since,
                    threadIDs: Set(originals.map(\.threadID)))
                for reply in candidates {
                    guard let target = snapshot.deliveries.first(where: {
                        $0.providerMessageID == reply.inReplyTo && $0.verifiedThreadID == reply.gmailThreadID
                    }), !snapshot.replies.contains(where: { $0.deliveryID == target.id }) else { continue }
                    if try await journal.ingest(reply) {
                        report("WORK_DIRECT_REPLY thread=matched parent=matched parts=\(reply.attachments?.count ?? 0)")
                    }
                }
                let current = await journal.snapshot()
                for (i, brief) in WorkBrief.allCases.enumerated() where rows[i] == nil && submitted.contains(i) {
                    guard let message = current.messages.first(where: { $0.id == drafts[i].id }),
                          let delivery = current.deliveries.first(where: { $0.id == message.deliveryIDs.first }),
                          let entry = current.replies.first(where: { $0.deliveryID == delivery.id }) else { continue }
                    let stored = try await saveWorkDocument(brief, entry: entry, chat: message.conversationID,
                                                            gmail: gmail, directory: directory)
                    let parent = i < 2 ? inputs[brief.lane].archiveID : rows[i - 2]?.id
                    guard let parent else { throw Failure.wrongConversation }
                    let item = try WorkTurn(title: brief.title, parentReplyID: parent, delivery: delivery,
                        message: message, entry: entry, attachments: stored)
                    rows[i] = item
                    try JSONEncoder().encode(drafts.indices.compactMap { rows[$0] }).write(
                        to: directory.appendingPathComponent(WorkTurn.filename), options: .atomic)
                    report("WORK_ARCHIVED \(brief.rawValue) characters=\(item.response.count) files=\(stored.count) bytes=\(stored.first?.byteCount ?? 0)")
                }
                if rows.count == 4 { try inspectWork(directory); return }
            } catch let error as GmailTransport.Failure {
                report("WORK_READ_ERROR \(error)")
            } catch is URLError {
                report("WORK_TEMPORARY_READ_ERROR")
            }
            polls += 1
            if polls.isMultiple(of: 6) { report("WORK_WAITING sent=\(submitted.count) archived=\(rows.count)") }
            if !submitted.contains(2) && rows[0] != nil || !submitted.contains(3) && rows[1] != nil { continue }
            try await Task.sleep(for: .seconds(polls < 48 ? 8 : 16))
        }
        throw Failure.noReply
    }

    private static func saveWorkDocument(_ brief: WorkBrief, entry: ThreadState.ArchivedReply, chat: UUID,
                                         gmail: GmailTransport, directory: URL) async throws -> [SavedAttachment] {
        let eligible = (entry.reply.attachments ?? []).filter { brief.eligible($0) }
        let expected = eligible.filter { $0.name.lowercased() == brief.filename }
        let candidates = expected.isEmpty ? eligible : expected
        guard candidates.count == 1, let part = candidates.first else { return [] }
        let data = try await gmail.download(part.id, from: entry, limit: WorkTurn.attachmentLimit)
        guard !data.isEmpty, !data.contains(0), String(data: data, encoding: .utf8) != nil else { return [] }
        return [try SavedAttachment(attachment: part, data: data, replyID: entry.id,
                                    conversationID: chat, directory: directory)]
    }

    private static func inspectWork(_ directory: URL) throws {
        let plan = try JSONDecoder().decode(WorkPlan.self, from: Data(contentsOf: directory.appendingPathComponent("work.json")))
        let source = directory.deletingLastPathComponent().appendingPathComponent(plan.sourceID.uuidString)
        let seeds = try JSONDecoder().decode([ConversationReceipt].self,
            from: Data(contentsOf: source.appendingPathComponent(ConversationReceipt.filename)))
        let prior = try DeliveryJournal.readSnapshot(at: source.appendingPathComponent("journal.json"))
        let state = try DeliveryJournal.readSnapshot(at: directory.appendingPathComponent("journal.json"))
        let rows = try JSONDecoder().decode([WorkTurn].self, from: Data(contentsOf: directory.appendingPathComponent(WorkTurn.filename)))
        guard seeds.count == 2, seeds[0].conversationID != seeds[1].conversationID,
              seeds[0].botID == seeds[1].botID, plan.drafts.count == 4, rows.count == 4,
              state.messages.count == 4, state.deliveries.count == 4, state.replies.count == 4,
              Set(rows.map(\.id)).count == 4, Set(rows.map(\.messageID)).count == 4,
              Set(state.deliveries.compactMap(\.verifiedThreadID)).count == 2 else { throw Failure.invalidJournal }
        for (i, brief) in WorkBrief.allCases.enumerated() {
            let row = rows[i], seed = seeds[brief.lane]
            let earlier = i < 2 ? prior : state
            let previousID = i < 2 ? seed.id : rows[i - 2].id
            guard let previous = earlier.replies.first(where: { $0.id == previousID }),
                  let original = earlier.deliveries.first(where: { $0.id == previous.deliveryID }),
                  let providerID = original.providerMessageID,
                  let sent = state.deliveries.first(where: { $0.id == row.deliveryID }),
                  let message = state.messages.first(where: { $0.id == row.messageID }),
                  let entry = state.replies.first(where: { $0.id == row.id }),
                  row.botID == seed.botID, row.conversationID == seed.conversationID,
                  sent.sender == original.sender, sent.recipient == original.recipient,
                  sent.verifiedThreadID == original.verifiedThreadID, sent.subject == original.subject,
                  sent.thread?.references == (original.thread?.references ?? []) + [providerID, previous.reply.id],
                  plan.drafts[i].id == message.id, plan.drafts[i].body == message.body,
                  plan.drafts[i].conversationID == message.conversationID,
                  try WorkTurn(title: brief.title, parentReplyID: previousID, delivery: sent, message: message,
                               entry: entry, attachments: row.attachments) == row else { throw Failure.wrongConversation }
            for file in row.attachments { _ = try file.read(from: directory) }
        }
        report("WORK_REOPEN_VERIFIED chats=2 turns=4 direct=4 files=\(rows.flatMap(\.attachments).count)")
    }
}
