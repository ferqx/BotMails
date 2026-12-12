import BotMailsCore
import Foundation

private protocol InboxItem: Identifiable, Equatable where ID == UUID {
    var messageID: UUID { get }
    var deliveryID: UUID { get }
}

extension ConversationReceipt: InboxItem {}
extension WorkTurn: InboxItem {}

/// A presentation-only index. Only the small verified summaries are read.
/// The local session never opens a live delivery journal or calls Gmail here.
struct ReceiptInbox: Sendable, Equatable {
    private(set) var byChat: [UUID: [ConversationReceipt]] = [:]
    private(set) var workByChat: [UUID: [WorkTurn]] = [:]
    private(set) var attachmentDirectories: [UUID: URL] = [:]
    private(set) var previousCodes: [UUID: String] = [:]
    private(set) var readFailed = false

    static func load(from directory: URL, chats: [Conversation]) -> ReceiptInbox {
        let manager = FileManager.default
        var inbox = ReceiptInbox()
        let runs: [URL]
        do {
            let root = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard root.isDirectory == true, root.isSymbolicLink != true else {
                throw CocoaError(.fileReadCorruptFile)
            }
            runs = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        } catch let error as CocoaError where [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
            return inbox
        } catch {
            inbox.readFailed = true
            return inbox
        }
        let owners = Dictionary(uniqueKeysWithValues: chats.compactMap { chat -> (UUID, UUID)? in
            guard chat.bots.count == 1, let bot = chat.bots.first else { return nil }
            return (chat.id, bot.id)
        })
        var records: [ConversationReceipt] = []
        var work: [WorkTurn] = []
        var folders: [UUID: URL] = [:]
        var parents: [UUID: ConversationReceipt] = [:]
        for run in runs where UUID(uuidString: run.lastPathComponent) != nil {
            let file = run.appendingPathComponent(ConversationReceipt.filename)
            do {
                let folder = try run.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard folder.isDirectory == true, folder.isSymbolicLink != true else { continue }
                let index = run.appendingPathComponent(WorkTurn.filename)
                if manager.fileExists(atPath: index.path) {
                    let turns = try read([WorkTurn].self, at: index, limit: 256 * 1024)
                    for turn in turns where owners[turn.conversationID] == turn.botID {
                        guard turn.valid else { inbox.readFailed = true; continue }
                        work.append(turn)
                        if !turn.attachments.isEmpty { folders[turn.id] = run }
                    }
                }
                guard manager.fileExists(atPath: file.path) else { continue }
                let rows = try read([ConversationReceipt].self, at: file)
                for row in rows where owners[row.conversationID] == row.botID {
                    let attachments = row.attachments ?? []
                    guard row.code.wholeMatch(of: /[0-9A-F]{8}/) != nil,
                          Set(attachments.map(\.id)).count == attachments.count,
                          attachments.allSatisfy({ $0.belongs(to: row) }) else {
                        inbox.readFailed = true
                        continue
                    }
                    if !attachments.isEmpty { folders[row.id] = run }
                    records.append(row)
                }
                if rows.contains(where: { $0.contextMatched == true }) {
                    // This metadata contains the previous summary, never an
                    // email body. A newer reply in the same chat is not proof.
                    let check = try read(ContextCheck.self, at: run.appendingPathComponent("context.json"))
                    for row in rows where row.contextMatched == true {
                        guard let step = check.steps.first(where: {
                            $0.code == row.code && $0.previous.conversationID == row.conversationID &&
                            $0.previous.botID == row.botID
                        }) else { inbox.readFailed = true; continue }
                        parents[row.id] = step.previous
                    }
                }
            } catch {
                inbox.readFailed = true
            }
        }
        let uniqueReceipts = unique(records, failed: &inbox.readFailed)
        for row in uniqueReceipts {
            inbox.byChat[row.conversationID, default: []].append(row)
            inbox.attachmentDirectories[row.id] = folders[row.id]
        }
        var known = Dictionary(uniqueKeysWithValues: uniqueReceipts.map { ($0.id, ($0.conversationID, $0.receivedAt)) })
        var used = Set(uniqueReceipts.flatMap { [$0.id, $0.messageID, $0.deliveryID] })
        let turns = unique(work, failed: &inbox.readFailed).sorted {
            ($0.receivedAt, $0.sentAt, $0.id.uuidString) < ($1.receivedAt, $1.sentAt, $1.id.uuidString)
        }
        for turn in turns {
            // A new turn can only extend a chain already known in this chat.
            let keys = [turn.id, turn.messageID, turn.deliveryID]
            guard let (chat, date) = known[turn.parentReplyID], chat == turn.conversationID,
                  date <= turn.sentAt, used.isDisjoint(with: keys) else {
                inbox.readFailed = true
                continue
            }
            used.formUnion(keys)
            known[turn.id] = (turn.conversationID, turn.receivedAt)
            inbox.workByChat[turn.conversationID, default: []].append(turn)
            inbox.attachmentDirectories[turn.id] = folders[turn.id]
        }
        for id in inbox.byChat.keys {
            inbox.byChat[id]?.sort {
                $0.receivedAt == $1.receivedAt ? $0.id.uuidString < $1.id.uuidString : $0.receivedAt < $1.receivedAt
            }
            let rows = inbox.byChat[id] ?? []
            for row in rows {
                if let prior = parents[row.id], rows.contains(prior) {
                    inbox.previousCodes[row.id] = prior.code
                }
            }
        }
        return inbox
    }

    // Reject conflicting identities consistently, regardless of directory order.
    private static func unique<T: InboxItem>(_ records: [T], failed: inout Bool) -> [T] {
        let byID = Dictionary(grouping: records, by: \.id)
        let byDelivery = Dictionary(grouping: records, by: \.deliveryID)
        let byMessage = Dictionary(grouping: records, by: \.messageID)
        var result: [T] = []
        for group in byID.values {
            guard let row = group.first, group.allSatisfy({ $0 == row }),
                  byDelivery[row.deliveryID]?.allSatisfy({ $0 == row }) == true,
                  byMessage[row.messageID]?.allSatisfy({ $0 == row }) == true else {
                failed = true
                continue
            }
            result.append(row)
        }
        return result
    }

    private static func read<T: Decodable>(_ type: T.Type, at url: URL, limit: Int = 64 * 1024) throws -> T {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              (info.fileSize ?? 0) <= limit else { throw CocoaError(.fileReadCorruptFile) }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}
