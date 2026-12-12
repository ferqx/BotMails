#if os(macOS)
import SwiftUI

struct MacSettingsSheet: View {
    @Binding var appearance: String
    @Binding var replyAlerts: Bool
    let demo: DemoSession
    let viewport: CGSize
    let canvas: Color
    let chrome: Color
    @Environment(\.dismiss) private var dismiss
    @State private var section: SettingsSection = .general

    private var size: CGSize {
        CGSize(width: min(760, max(360, viewport.width - 40)),
               height: min(530, max(290, viewport.height - 54)))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                sidebar
                    .frame(width: min(183, max(124, size.width * 0.25)))
                Divider()
                if let category = section.managementCategory {
                    MacManagementPane(
                        selectedCategory: category,
                        demo: demo,
                        canvas: canvas,
                        chrome: chrome
                    )
                } else {
                    detail
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .background(canvas)
    }

    private var header: some View {
        HStack {
            Text("Settings")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.06), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("mac-settings-close")
        }
        .padding(.horizontal, 20)
        .frame(height: 55)
        .background(chrome.opacity(0.5))
    }

    private var sidebar: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(SettingsSection.allCases) { item in
                    if item == .mailboxes {
                        Divider().padding(.vertical, 6)
                    }
                    Button { section = item } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.system(size: 13, weight: section == item ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                            .padding(.horizontal, 10)
                            .background {
                                if section == item {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.primary.opacity(0.08))
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mac-settings-category-\(item.rawValue)")
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            .padding(10)
        }
        .background(chrome.opacity(0.5))
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(section.title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                VStack(spacing: 0) {
                    switch section {
                    case .general:
                        row("Appearance") {
                            if size.width >= 610 {
                                appearancePicker.pickerStyle(.segmented).frame(width: 204)
                            } else {
                                appearancePicker.pickerStyle(.menu)
                            }
                        }
                        Divider().padding(.horizontal, 14)
                        row("Language") {
                            Text("English").foregroundStyle(.secondary)
                        }
                    case .notifications:
                        row("Unread indicators") {
                            Toggle("Unread indicators", isOn: $replyAlerts)
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .accessibilityIdentifier("settings-unread-indicators")
                        }
                        Divider().padding(.horizontal, 14)
                        row("System notifications") {
                            Text("Not enabled").foregroundStyle(.secondary)
                        }
                    case .mailboxes, .bots:
                        EmptyView()
                    }
                }
                .background(chrome, in: RoundedRectangle(cornerRadius: 12))

                if section == .notifications {
                    Text("Unread indicators mark new replies inside BotMails.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
    }

    private var appearancePicker: some View {
        Picker("Appearance", selection: $appearance) {
            Text("System").tag("System")
            Text("Light").tag("Light")
            Text("Dark").tag("Dark")
        }
        .labelsHidden()
        .accessibilityIdentifier("settings-appearance")
    }

    private func row<Value: View>(_ label: LocalizedStringKey, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 4)
            value()
                .font(.system(size: 13))
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
    }
}

private enum SettingsSection: String, CaseIterable, Identifiable {
    case general, notifications, mailboxes, bots

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .notifications: "Notifications"
        case .mailboxes: "Mailboxes"
        case .bots: "Bots"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .notifications: "bell"
        case .mailboxes: "envelope"
        case .bots: "face.smiling"
        }
    }

    var managementCategory: MacManagementCategory? {
        switch self {
        case .general, .notifications: nil
        case .mailboxes: .mailboxes
        case .bots: .bots
        }
    }
}
#endif
