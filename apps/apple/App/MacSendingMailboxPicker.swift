#if os(macOS)
import AppKit
import SwiftUI

/// Keep provider headings and unavailable bindings out of the selectable rows.
struct MacSendingMailboxPicker: NSViewRepresentable {
    let mailboxes: SendingMailboxes
    @Binding var selection: String

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.controlSize = .large
        popup.alignment = .right
        popup.autoenablesItems = false
        popup.cell?.lineBreakMode = .byTruncatingMiddle
        popup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        popup.setAccessibilityLabel("Sending mailbox")
        popup.setAccessibilityIdentifier("bot-edit-mailbox")
        popup.target = context.coordinator
        popup.action = #selector(Coordinator.selectMailbox(_:))
        return popup
    }

    func updateNSView(_ popup: NSPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.selection = $selection
        let unavailable = !selection.isEmpty && !mailboxes.includes(selection) ? selection : nil
        if coordinator.google != mailboxes.google || coordinator.unavailable != unavailable {
            let menu = NSMenu()
            menu.autoenablesItems = false
            func option(_ value: String, title: String? = nil, enabled: Bool = true) {
                let item = menu.addItem(withTitle: title ?? value, action: nil, keyEquivalent: "")
                item.representedObject = value
                item.isEnabled = enabled
            }
            option("", title: "Select mailbox")
            if !mailboxes.google.isEmpty || unavailable != nil {
                menu.addItem(.sectionHeader(title: "Google"))
                for address in mailboxes.google { option(address) }
                if let unavailable {
                    option(unavailable, title: "\(unavailable) · Unavailable", enabled: false)
                }
                menu.addItem(.separator())
                menu.addItem(.sectionHeader(title: "Local demo"))
            }
            for address in SendingMailboxes.demo { option(address) }
            popup.menu = menu
            coordinator.google = mailboxes.google
            coordinator.unavailable = unavailable
        }
        popup.selectItem(at: popup.indexOfItem(withRepresentedObject: selection))
        popup.toolTip = selection.isEmpty ? nil : selection
    }

    @MainActor final class Coordinator: NSObject {
        var selection: Binding<String>
        var google: [String]?
        var unavailable: String?

        init(selection: Binding<String>) { self.selection = selection }

        @objc func selectMailbox(_ popup: NSPopUpButton) {
            guard let item = popup.selectedItem, item.isEnabled,
                  let address = item.representedObject as? String else { return }
            selection.wrappedValue = address
        }
    }
}
#endif
