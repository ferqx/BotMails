import BotMailsCore
import Foundation

/// Only mailbox identities cross the provider boundary. A cached address can
/// identify a saved binding, but it cannot authorize a new one.
struct SendingMailboxes {
    static let demo = ["personal@botmails.test", "work@botmails.test"]

    let google: [String]
    let readFailed: Bool

    init(google: [String] = [], readFailed: Bool = false) {
        self.google = Array(Set(google.compactMap(GmailAuthorization.normalizedMailbox))).sorted()
        self.readFailed = readFailed
    }

    var available: [String] { google + Self.demo }

    func includes(_ address: String) -> Bool {
        Self.demo.contains(address) || google.contains(address)
    }

    /// Keep a missing binding visible so users can recover or explicitly change it.
    func listedAddresses(for bots: [Bot]) -> [String] {
        let missing = Set(bots.map(\.sender)).subtracting(available)
        return available + missing.sorted()
    }
}

extension Conversation {
    var supportsDemoDelivery: Bool {
        !bots.isEmpty && bots.allSatisfy { SendingMailboxes.demo.contains($0.sender) }
    }
}
