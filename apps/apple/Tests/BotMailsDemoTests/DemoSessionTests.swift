import BotMailsCore
@testable import BotMailsDemo
import Foundation
import Testing

private func profile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("journal.json")
}

@MainActor private final class LinkedAccounts {
    var addresses: [String] = []
    var inaccessible = false
    private(set) var reads = 0

    func read() throws -> [String] {
        reads += 1
        if inaccessible { throw CocoaError(.fileReadNoPermission) }
        return addresses
    }
}

@Test @MainActor func newlyLinkedAddressIsAssignableAndSurvivesRelaunch() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let accounts = LinkedAccounts()
    let demo = DemoSession(file: file, googleAddresses: accounts.read)
    await demo.load()
    #expect(accounts.reads == 0)
    demo.refreshMailboxes()
    #expect(demo.mailboxes.available == SendingMailboxes.demo)

    accounts.addresses = ["TWO@example.test", "one@example.test", "two@example.test",
                          "work@botmails.test", "invalid", "invalid@example.test\n"]
    demo.refreshMailboxes()
    #expect(demo.mailboxes.available == ["one@example.test", "two@example.test"] + SendingMailboxes.demo)
    let bot = try demo.saveBot(id: nil, name: "Agent", address: "agent@example.test", sender: "TWO@example.test")
    #expect(bot.sender == "two@example.test")
    let chat = try #require(demo.createConversation(title: "", botIDs: [bot.id]))
    let saved = try String(contentsOf: file.deletingLastPathComponent().appendingPathComponent("bots.json"), encoding: .utf8)
    #expect(!saved.contains("one@example.test"))
    #expect(!saved.contains("accessToken") && !saved.contains("refreshToken"))

    let reopened = DemoSession(file: file, googleAddresses: accounts.read)
    await reopened.load()
    reopened.refreshMailboxes()
    #expect(reopened.ready)
    #expect(reopened.bots.first { $0.id == bot.id }?.sender == bot.sender)
    #expect(reopened.conversations.first { $0.id == chat.id }?.bots.first?.sender == bot.sender)
    let revised = try reopened.saveBot(id: bot.id, name: "Agent", address: bot.address, sender: "one@example.test")
    #expect(revised.sender == "one@example.test")
    #expect(reopened.conversations.first { $0.id == chat.id }?.bots.first?.sender == revised.sender)
}

@Test @MainActor func recheckAuthorizationOnSaveAndPreserveUnavailableBindings() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let accounts = LinkedAccounts()
    let sender = "linked@example.test"
    accounts.addresses = [sender]
    let demo = DemoSession(file: file, googleAddresses: accounts.read)
    await demo.load()
    let reader = try #require(demo.bots.first)
    let old = try demo.saveBot(id: reader.id, name: reader.name, address: reader.address, sender: sender)
    let before = try Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("bots.json"))
    accounts.addresses = ["other@example.test"]
    #expect(throws: BotEditError.unauthorized) {
        try demo.saveBot(id: old.id, name: "Changed", address: old.address, sender: sender)
    }
    #expect(demo.bots.first?.name == reader.name)
    #expect(!demo.mailboxes.includes(sender))
    #expect(demo.mailboxes.listedAddresses(for: demo.bots).contains(sender))

    accounts.inaccessible = true
    let reopened = DemoSession(file: file, googleAddresses: accounts.read)
    await reopened.load()
    #expect(reopened.ready)
    reopened.refreshMailboxes()
    #expect(reopened.mailboxes.readFailed)
    #expect(reopened.mailboxes.available == SendingMailboxes.demo)
    #expect(reopened.bots.first?.sender == sender)
    #expect(throws: BotEditError.accountRead) {
        try reopened.saveBot(id: old.id, name: "New name", address: old.address, sender: sender)
    }
    #expect(try Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("bots.json")) == before)
    accounts.inaccessible = false
    accounts.addresses = [sender]
    reopened.refreshMailboxes()
    #expect(reopened.mailboxes.includes(sender))
    #expect(!reopened.mailboxes.readFailed)
    try reopened.saveBot(id: old.id, name: "New name", address: old.address, sender: sender)
}

@Test @MainActor func missingMailboxSurvivesChangesToOtherBotsWithoutBeingOfferedForNewBindings() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let accounts = LinkedAccounts()
    let first = "one@example.test"
    let second = "two@example.test"
    accounts.addresses = [first, second]
    let demo = DemoSession(file: file, googleAddresses: accounts.read)
    await demo.load()
    let reader = try #require(demo.bots.first)
    let writer = try #require(demo.bots.last)
    try demo.saveBot(id: reader.id, name: reader.name, address: reader.address, sender: first)
    accounts.addresses = [second]
    #expect(throws: BotEditError.unauthorized) {
        try demo.saveBot(id: nil, name: "Guest", address: "guest@example.test", sender: first)
    }
    try demo.saveBot(id: writer.id, name: writer.name, address: writer.address, sender: second)
    let reopened = DemoSession(file: file, googleAddresses: accounts.read)
    await reopened.load()
    reopened.refreshMailboxes()
    #expect(reopened.bots.map(\.sender) == [first, second])
    #expect(reopened.mailboxes.listedAddresses(for: reopened.bots) == [second] + SendingMailboxes.demo + [first])
    #expect(!reopened.mailboxes.includes(first))
    accounts.addresses = [first, second]
    reopened.refreshMailboxes()
    #expect(reopened.mailboxes.listedAddresses(for: reopened.bots) == [first, second] + SendingMailboxes.demo)
    #expect(reopened.mailboxes.includes(first))
}

@Test @MainActor func linkedBotsNeverGetSimulatedMailOrFallbackSenders() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let sender = "linked@example.test"
    let demo = DemoSession(file: file, googleAddresses: { [sender] })
    await demo.load()
    let group = try #require(demo.conversations.first)
    let writer = try #require(group.bots.last)
    let earlier = try #require(demo.history.deliveries.values.first { $0.state == .notSent })
    let total = demo.history.deliveries.count
    demo.editDraft("Draft from before editing", in: group.id)
    let submitted = try #require(demo.drafts[group.id])
    try demo.saveBot(id: writer.id, name: writer.name, address: writer.address, sender: sender)
    #expect(!demo.conversations[0].supportsDemoDelivery)
    #expect(!demo.conversations[2].supportsDemoDelivery)
    await demo.send(submitted)
    #expect(demo.drafts[group.id]?.id == submitted.id)
    #expect(demo.history.deliveries.count == total)
    await demo.retry(earlier.id)
    #expect(demo.history.deliveries[earlier.id]?.sender == writer.sender)
    #expect(demo.history.deliveries[earlier.id]?.state == .replied)

    let direct = demo.conversations[2]
    demo.editDraft("Keep this direct draft", in: direct.id)
    let draft = try #require(demo.drafts[direct.id])
    await demo.send(draft)
    demo.flushDrafts()
    let independent = demo.conversations[1]
    demo.editDraft("Local only", in: independent.id)
    let local = try #require(demo.drafts[independent.id])
    await demo.send(local)
    #expect(demo.history.deliveries.count == total + 1)
    #expect(demo.history.deliveries.values.allSatisfy { SendingMailboxes.demo.contains($0.sender) })

    let reopened = DemoSession(file: file)
    await reopened.load()
    #expect(reopened.ready)
    #expect(reopened.drafts[group.id]?.id == submitted.id)
    #expect(reopened.drafts[direct.id]?.id == draft.id)
    #expect(reopened.history.events[direct.id] == nil)
    #expect(reopened.bots.last?.sender == sender)
    try reopened.saveBot(id: writer.id, name: writer.name, address: writer.address, sender: writer.sender)
    #expect(reopened.conversations[0].supportsDemoDelivery)
    #expect(reopened.drafts[group.id]?.id == submitted.id)
}

@Test @MainActor func unknownLegacyMailboxDoesNotBecomeGoogleByAccident() async throws {
    let file = profile()
    let root = file.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: root) }
    let demo = DemoSession(file: file, googleAddresses: { ["linked@example.test"] })
    await demo.load()
    let first = try #require(demo.bots.first)
    try demo.saveBot(id: first.id, name: first.name, address: first.address, sender: first.sender)
    let path = root.appendingPathComponent("bots.json")
    let old = try String(contentsOf: path, encoding: .utf8)
    let invalid = old.replacingOccurrences(of: first.sender, with: "linked@example.test")
    try Data(invalid.utf8).write(to: path)
    let reopened = DemoSession(file: file, googleAddresses: { ["linked@example.test"] })
    await reopened.load()
    #expect(!reopened.ready)
    #expect(reopened.error != nil)
    #expect(try Data(contentsOf: path) == Data(invalid.utf8))
}

@Test @MainActor func unreadableProfileNeverFallsBackToAnotherBinding() async throws {
    let file = profile()
    let root = file.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: root) }
    let demo = DemoSession(file: file)
    await demo.load()
    let bot = try #require(demo.bots.first)
    try demo.saveBot(id: bot.id, name: bot.name, address: bot.address, sender: "personal@botmails.test")
    let bots = root.appendingPathComponent("bots.json")
    let saved = try Data(contentsOf: bots)
    try Data("[]".utf8).write(to: bots)
    let reopened = DemoSession(file: file)
    await reopened.load()
    #expect(!reopened.ready)
    #expect(reopened.error != nil)
    #expect(reopened.createConversation(title: "", botIDs: [bot.id]) == nil)
    #expect(try Data(contentsOf: bots) == Data("[]".utf8))
    try saved.write(to: bots)
    await reopened.load()
    #expect(reopened.ready)
    #expect(reopened.conversations.first?.bots.first?.sender == "personal@botmails.test")
}

@Test @MainActor func draftWriteFailureCanBeRetriedWithoutDiscardingEdits() async throws {
    let file = profile()
    let root = file.deletingLastPathComponent()
    defer { try? FileManager.default.removeItem(at: root) }
    let demo = DemoSession(file: file)
    await demo.load()
    let chat = try #require(demo.conversations.last)
    let drafts = root.appendingPathComponent("drafts.json")
    try FileManager.default.createDirectory(at: drafts, withIntermediateDirectories: true)
    demo.editDraft("Keep me", in: chat.id)
    demo.flushDrafts()
    #expect(demo.draftError != nil)
    #expect(demo.drafts[chat.id]?.body == "Keep me")
    try FileManager.default.removeItem(at: drafts)
    demo.flushDrafts()
    #expect(demo.draftError == nil)
    let reopened = DemoSession(file: file)
    await reopened.load()
    #expect(reopened.drafts[chat.id]?.body == "Keep me")
}

@Test @MainActor func independentChatsAndDraftsSurviveRelaunch() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let demo = DemoSession(file: file)
    await demo.load()
    let writer = try #require(demo.bots.last)
    let first = try #require(demo.createConversation(title: " ", botIDs: [writer.id]))
    let second = try #require(demo.createConversation(title: "", botIDs: [writer.id]))
    #expect(first.title == "Writer 2")
    #expect(second.title == "Writer 3")
    #expect(demo.createConversation(title: "", botIDs: [writer.id, UUID()]) == nil)
    #expect(demo.history.events[first.id] == nil)
    #expect(demo.history.events[second.id] == nil)
    demo.editDraft("First\n行二 ", in: first.id)
    demo.editDraft("Second", in: second.id)
    demo.flushDrafts()

    let reopened = DemoSession(file: file)
    await reopened.load()
    #expect(reopened.conversations.suffix(2).map(\.id) == [first.id, second.id])
    #expect(reopened.drafts[first.id]?.body == "First\n行二 ")
    #expect(reopened.drafts[second.id]?.body == "Second")
    let submitted = try #require(reopened.drafts[first.id])
    await reopened.send(submitted)
    await reopened.send(submitted)

    let final = DemoSession(file: file)
    await final.load()
    #expect(final.drafts[first.id] == nil)
    #expect(final.drafts[second.id]?.body == "Second")
    #expect(final.history.events[first.id]?.map(\.id) == [submitted.id])
    #expect(final.history.events[second.id] == nil)
}

@Test @MainActor func laterEditWithIdenticalTextSurvivesCommit() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let demo = DemoSession(file: file)
    await demo.load()
    let chat = try #require(demo.conversations.first)
    demo.editDraft("Work", in: chat.id)
    let submitted = try #require(demo.drafts[chat.id])
    demo.editDraft("Work again", in: chat.id)
    demo.editDraft("Work", in: chat.id)
    await demo.send(submitted)
    #expect(demo.drafts[chat.id]?.body == "Work")
    #expect(demo.drafts[chat.id]?.id != submitted.id)
    let reopened = DemoSession(file: file)
    await reopened.load()
    #expect(reopened.drafts[chat.id]?.body == "Work")
    reopened.editDraft("", in: chat.id)
    reopened.flushDrafts()
    let cleared = DemoSession(file: file)
    await cleared.load()
    #expect(cleared.drafts[chat.id] == nil)
}

@Test @MainActor func failedLocalCommitPreservesTheDraft() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let demo = DemoSession(file: file)
    await demo.load()
    let chat = try #require(demo.conversations.last)
    demo.editDraft("Try again", in: chat.id)
    let submitted = try #require(demo.drafts[chat.id])
    try FileManager.default.removeItem(at: file)
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
    await demo.send(submitted)
    #expect(demo.error != nil)
    #expect(demo.history.events[chat.id] == nil)
    #expect(demo.drafts[chat.id]?.id == submitted.id)
    try FileManager.default.removeItem(at: file)
    await demo.send(submitted)
    #expect(demo.error == nil)
    #expect(demo.drafts[chat.id] == nil)
}

@Test @MainActor func retryKeepsOriginalBindingAndSurfacesLateReply() async throws {
    let file = profile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let demo = DemoSession(file: file)
    await demo.load()
    let group = try #require(demo.conversations.first)
    let writer = try #require(group.bots.last)
    let original = try #require(demo.history.deliveries.values.first { $0.state == .notSent })
    try demo.saveBot(id: writer.id, name: "Editor", address: "editor@botmails.test", sender: "work@botmails.test")
    demo.editDraft("Another task", in: group.id)
    let draft = try #require(demo.drafts[group.id])
    await demo.send(draft)
    await demo.retry(original.id)
    #expect(demo.history.deliveries[original.id]?.sender == writer.sender)
    #expect(demo.history.deliveries[original.id]?.recipient == writer.address)
    #expect(demo.history.deliveries[original.id]?.state == .replied)
    #expect(demo.history.deliveries.values.contains { $0.recipient == "editor@botmails.test" && $0.sender == "work@botmails.test" })
    guard case .reply(let entry, let parent) = demo.history.events[group.id]?.last else {
        Issue.record("Expected a late reply")
        return
    }
    #expect(entry.deliveryID == original.id)
    #expect(parent.body == DemoSession.releaseTask)
    #expect(demo.latestReplyConversation?.id == group.id)
}
