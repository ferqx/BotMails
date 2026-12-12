import CryptoKit
import Foundation

/// A MIME part locator in one archived message. The identifier is local,
/// so two files with the same name never share a cache key.
public struct ReplyAttachment: Codable, Identifiable, Sendable, Equatable {
    public static let byteLimit = 20 * 1024 * 1024
    public let id: UUID
    public let name: String
    public let mimeType: String
    public let byteCount: Int?
    let path: [Int]
    let remoteID: String?

    init(name: String, mimeType: String, byteCount: Int?, path: [Int], remoteID: String?) {
        id = UUID()
        self.name = Self.safeFilename(name)
        self.mimeType = mimeType.lowercased()
        self.byteCount = byteCount
        self.path = path
        self.remoteID = remoteID
    }

    static func safeFilename(_ value: String) -> String {
        let leaf = value.components(separatedBy: CharacterSet(charactersIn: "/\\:")).last ?? ""
        let clean = leaf.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format
        }
        let result = String(clean).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty, !result.hasPrefix("."), result.utf8.count <= 240 else { return "Attachment" }
        return result
    }
}

/// A read-only descriptor. Cache paths use UUIDs only. File bytes, mail
/// headers and Gmail resource ids are never exported in receipts.json.
public struct SavedAttachment: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let replyID: UUID
    public let conversationID: UUID
    public let name: String
    public let mimeType: String
    public let byteCount: Int
    private let digest: Data

    public init(attachment: ReplyAttachment, data: Data, replyID: UUID, conversationID: UUID,
                directory: URL) throws {
        guard data.count <= ReplyAttachment.byteLimit,
              attachment.byteCount == nil || data.count == attachment.byteCount,
              ReplyAttachment.safeFilename(attachment.name) == attachment.name
        else { throw CocoaError(.fileReadCorruptFile) }
        id = attachment.id
        self.replyID = replyID
        self.conversationID = conversationID
        name = attachment.name
        mimeType = attachment.mimeType
        byteCount = data.count
        digest = Data(SHA256.hash(data: data))
        let target = try url(in: directory, create: true)
        if !FileManager.default.fileExists(atPath: target.path) {
            try data.write(to: target, options: .withoutOverwriting)
        }
        _ = try read(from: directory)
    }

    public func belongs(to receipt: ConversationReceipt) -> Bool {
        belongs(to: receipt.id, in: receipt.conversationID)
    }

    public func belongs(to reply: UUID, in chat: UUID) -> Bool {
        reply == replyID && chat == conversationID &&
            ReplyAttachment.safeFilename(name) == name && (0...ReplyAttachment.byteLimit).contains(byteCount)
    }

    public func read(from directory: URL) throws -> Data {
        let target = try url(in: directory, create: false)
        let attributes = try target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true,
              attributes.fileSize == byteCount, (0...ReplyAttachment.byteLimit).contains(byteCount)
        else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: target)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: byteCount + 1) ?? Data()
        guard data.count == byteCount, Data(SHA256.hash(data: data)) == digest else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    private func url(in directory: URL, create: Bool) throws -> URL {
        var folder = directory
        for component in ["", "attachments", replyID.uuidString] {
            if !component.isEmpty {
                folder = folder.appendingPathComponent(component, isDirectory: true)
                if create {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                            attributes: [.posixPermissions: 0o700])
                }
            }
            let attributes = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard attributes.isDirectory == true, attributes.isSymbolicLink != true else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        return folder.appendingPathComponent(id.uuidString)
    }
}
