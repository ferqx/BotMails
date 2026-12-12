import BotMailsCore
@testable import BotMailsDemo
import Foundation
import Testing

@Test @MainActor func workTurnsReopenUnderTheirOriginalChatWithoutChangingDrafts() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("offline/journal.json")
    let sender = "member@example.test"
    let session = DemoSession(file: file, receiptDirectory: root.appendingPathComponent("summaries")) { [sender] }
    await session.load()
    let bot = try session.saveBot(id: nil, name: "Echo", address: "echo@example.test", sender: sender)
    let a = try #require(session.createConversation(title: "Project", botIDs: [bot.id]))
    let b = try #require(session.createConversation(title: "Project", botIDs: [bot.id]))
    session.editDraft("Keep this draft", in: b.id)
    session.flushDrafts()
    let original = try Data(contentsOf: file)
    let fixture = try await ReceiptFixture(in: root, first: a, second: b)
    let turns = try fixture.saveWorkTurns()
    await session.reloadReceipts()
    let expected = session.receipts
    #expect(!expected.readFailed)
    #expect(expected.workByChat[a.id] == [turns[0], turns[2]])
    #expect(expected.workByChat[b.id] == [turns[1], turns[3]])
    #expect(expected.attachmentDirectories.count == 2)
    #expect(session.timeline(in: a.id).suffix(4).map(\.id) ==
            [turns[0].messageID, turns[0].id, turns[2].messageID, turns[2].id])
    #expect(session.timeline(in: b.id).suffix(4).map(\.isReply) == [false, true, false, true])
    #expect(session.latestReplyConversation?.id == b.id)
    #expect(session.lastActivity(in: a.id) == turns[2].receivedAt)
    try JSONEncoder().encode(turns + turns).write(to: fixture.workFile)
    let reopened = DemoSession(file: file, receiptDirectory: fixture.directory) {
        Issue.record("Reloading a task must not read account credentials")
        return []
    }
    await reopened.load()
    #expect(reopened.receipts == expected)
    #expect(reopened.drafts[a.id] == nil && reopened.drafts[b.id]?.body == "Keep this draft")
    #expect(reopened.history.events[a.id] == nil && reopened.history.events[b.id] == nil)
    #expect(try Data(contentsOf: file) == original)
}

@Test func tasksRejectForeignParentsSwappedDocumentsConflictsAndInvalidDates() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let bot = Bot(name: "Echo", address: "echo@example.test", sender: "member@example.test")
    let a = Conversation(title: "First", bots: [bot])
    let b = Conversation(title: "Second", bots: [bot])
    let fixture = try await ReceiptFixture(in: root, first: a, second: b)
    let turns = try fixture.saveWorkTurns()
    let data = try JSONEncoder().encode(turns)
    let records = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    func check(_ rows: [[String: Any]]) throws {
        try JSONSerialization.data(withJSONObject: rows).write(to: fixture.workFile, options: .atomic)
        let loaded = ReceiptInbox.load(from: fixture.directory, chats: [a, b])
        #expect(loaded.readFailed && loaded.workByChat[a.id] == [turns[0]])
        #expect(loaded.workByChat[b.id] == [turns[1], turns[3]])
        #expect(loaded.attachmentDirectories[turns[2].id] == nil)
        #expect(loaded.attachmentDirectories[turns[3].id] != nil)
    }
    var bad = records
    bad[2]["parentReplyID"] = turns[1].id.uuidString
    try check(bad)
    bad = records
    bad[2]["attachments"] = records[3]["attachments"]
    try check(bad)
    bad = records
    bad[2]["sentAt"] = records[0]["sentAt"]
    try check(bad)
    bad = records
    bad[2]["messageID"] = records[2]["id"]
    try check(bad)
    bad = records
    bad[2]["receivedAt"] = records[0]["receivedAt"]
    try check(bad)
    bad = records
    bad[2]["response"] = "Conflicting revision."
    try check(bad + [records[2]])
    try JSONEncoder().encode(turns).write(to: fixture.workFile)
    let removed = ReceiptInbox.load(from: fixture.directory, chats: [b])
    #expect(!removed.readFailed && removed.workByChat[a.id] == nil)
    #expect(removed.workByChat[b.id] == [turns[1], turns[3]])
}

@Test func attachmentDirectoryRequiresBothReceiptAndChatIdentity() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let bot = Bot(name: "Echo", address: "echo@example.test", sender: "sender@example.test")
    let a = Conversation(title: "Echo", bots: [bot])
    let b = Conversation(title: "Echo", bots: [bot])
    let fixture = try await ReceiptFixture(in: root, first: a, second: b)
    let files = try fixture.saveAttachments()
    let inbox = ReceiptInbox.load(from: fixture.directory, chats: [a, b])
    #expect(!inbox.readFailed && inbox.attachmentDirectories.count == 2)
    #expect(inbox.byChat[a.id]?.compactMap(\.attachments).first == [files[0]])
    #expect(inbox.byChat[b.id]?.compactMap(\.attachments).first == [files[1]])
    let original = try Data(contentsOf: fixture.file)
    var raw = try #require(JSONSerialization.jsonObject(with: original) as? [[String: Any]])
    raw[0]["attachments"] = raw[2]["attachments"]
    try JSONSerialization.data(withJSONObject: raw).write(to: fixture.file)
    let swapped = ReceiptInbox.load(from: fixture.directory, chats: [a, b])
    #expect(swapped.readFailed)
    #expect(swapped.attachmentDirectories[files[0].replyID] == nil)
    #expect(swapped.byChat[a.id]?.compactMap(\.attachments).isEmpty == true)
    #expect(swapped.byChat[b.id]?.compactMap(\.attachments).first == [files[1]])
}

@Test @MainActor func sameTitleReceiptsAreScopedAcrossReloadDraftsAndReopen() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("offline/journal.json")
    let directory = root.appendingPathComponent("summaries")
    let sender = "member@example.test"
    var accountReads = 0
    let session = DemoSession(file: file, receiptDirectory: directory) {
        accountReads += 1
        return [sender]
    }
    await session.load()
    #expect(!session.receipts.readFailed && accountReads == 0)
    let bot = try session.saveBot(id: nil, name: "Echo", address: "echo@example.test", sender: sender)
    let a = try #require(session.createConversation(title: "Meeting", botIDs: [bot.id]))
    let b = try #require(session.createConversation(title: "Meeting", botIDs: [bot.id]))
    let c = try #require(session.createConversation(title: "Meeting", botIDs: [bot.id]))
    let original = try Data(contentsOf: file)
    let fixture = try await ReceiptFixture(in: root, first: a, second: b)
    let rows = fixture.rows
    try fixture.save([rows[2]])
    await session.reloadReceipts()
    #expect(session.timeline(in: a.id).isEmpty)
    #expect(session.timeline(in: b.id).map(\.id) == [rows[2].id])
    #expect(session.latestReplyConversation?.id == b.id)
    #expect(session.lastActivity(in: b.id) == rows[2].receivedAt)
    session.editDraft("First draft", in: a.id)
    session.editDraft("Other draft", in: b.id)
    session.flushDrafts()
    try fixture.save(rows + rows)
    await session.reloadReceipts()
    await session.reloadReceipts()
    #expect(!session.receipts.readFailed)
    #expect(session.timeline(in: a.id).map(\.id) == [rows[1].id, rows[0].id])
    #expect(session.timeline(in: a.id).allSatisfy { $0.isReply })
    #expect(session.timeline(in: c.id).isEmpty)
    #expect(session.latestReplyConversation?.id == a.id)
    #expect(session.history.events[a.id] == nil && session.history.events[b.id] == nil)
    #expect(accountReads == 1)
    await session.send(try #require(session.drafts[b.id]))
    await session.refresh()
    let fresh = DemoSession(file: file, receiptDirectory: directory) {
        Issue.record("Opening saved receipts must not access account credentials")
        return []
    }
    await fresh.load()
    #expect(fresh.ready && fresh.receipts == session.receipts)
    #expect(fresh.timeline(in: b.id).map(\.id) == [rows[2].id])
    #expect(fresh.drafts[a.id]?.body == "First draft")
    #expect(fresh.drafts[b.id]?.body == "Other draft")
    #expect(try Data(contentsOf: file) == original)
    let isolated = DemoSession(file: file)
    await isolated.load()
    #expect(isolated.timeline(in: a.id).isEmpty && isolated.timeline(in: b.id).isEmpty)
}

@Test func receiptIndexRejectsConflictsAndRequiresMatchingBotAndDirectChat() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let bot = Bot(name: "Echo", address: "echo@example.test", sender: "sender@example.test")
    let a = Conversation(title: "First", bots: [bot])
    let b = Conversation(title: "Second", bots: [bot])
    let other = Bot(name: "Echo", address: "other@example.test", sender: bot.sender)
    let fixture = try await ReceiptFixture(in: root, first: a, second: b)
    let rows = fixture.rows
    let mismatched = Conversation(id: a.id, title: a.title, bots: [other])
    let group = Conversation(id: b.id, title: b.title, bots: [bot, other])
    #expect(ReceiptInbox.load(from: fixture.directory, chats: [mismatched, group]).byChat.isEmpty)
    let copy = fixture.directory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
    let duplicate = copy.appendingPathComponent(ConversationReceipt.filename)
    try FileManager.default.copyItem(at: fixture.file, to: duplicate)
    func load() -> ReceiptInbox { ReceiptInbox.load(from: fixture.directory, chats: [a, b]) }
    let valid = load()
    #expect(!valid.readFailed && valid.byChat[a.id]?.count == 2 && valid.byChat[b.id]?.count == 1)
    let record = try JSONEncoder().encode([rows[0]])
    let conflict = String(decoding: record, as: UTF8.self)
        .replacingOccurrences(of: a.id.uuidString, with: b.id.uuidString)
    try Data(conflict.utf8).write(to: duplicate, options: .atomic)
    let result = load()
    #expect(result.readFailed)
    #expect(result.byChat[a.id] == [rows[1]])
    #expect(result.byChat[b.id] == [rows[2]])
    try Data("broken".utf8).write(to: duplicate, options: .atomic)
    #expect(load().readFailed && load().byChat == valid.byChat)
    try FileManager.default.removeItem(at: duplicate)
    try FileManager.default.createSymbolicLink(at: duplicate, withDestinationURL: fixture.file)
    #expect(load().readFailed && load().byChat == valid.byChat)
}
