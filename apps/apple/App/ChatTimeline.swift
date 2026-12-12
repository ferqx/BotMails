import BotMailsCore
import SwiftUI

struct ChatTimeline<Message: View, Reply: View, Files: View>: View {
    let events: [ChatHistory.Event]
    let previousCodes: [UUID: String]
    let participants: String
    let supportsDemoDelivery: Bool
    let canRead: Bool
    let onRead: (Set<UUID>) -> Void
    @ViewBuilder let message: (ThreadState.Message) -> Message
    @ViewBuilder let reply: (ThreadState.ArchivedReply, ThreadState.Message) -> Reply
    @ViewBuilder let files: (UUID, [SavedAttachment]) -> Files

    @State private var visibleReplies: Set<UUID> = []
    @State private var atBottom = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lastMessageID: UUID? {
        events.last { if case .message = $0 { true } else { false } }?.id
    }

    var body: some View {
        let starts = dayStarts
        GeometryReader { viewport in
            let height = viewport.size.height
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 18) {
                        ForEach(events) { event in
                            if let date = event.date, starts.contains(event.id) {
                                Text(Calendar.current.isDateInToday(date) ? "Today" :
                                     date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 13).padding(.vertical, 6)
                                    .background(Color.secondary.opacity(0.09), in: Capsule())
                                    .accessibilityAddTraits(.isHeader)
                            }
                            switch event {
                            case .message(let item):
                                message(item)
                            case .reply(let entry, let parent):
                                readable(id: entry.id, height: height) {
                                    reply(entry, parent)
                                }
                            case .receipt(let receipt):
                                readable(id: receipt.id, height: height) {
                                    ReceiptBubble(receipt: receipt, participant: participants,
                                                  previousCode: previousCodes[receipt.id])
                                    files(receipt.id, receipt.attachments ?? [])
                                }
                            case .workRequest(let turn):
                                WorkMessage(turn: turn, participant: participants, incoming: false)
                            case .workReply(let turn):
                                readable(id: turn.id, height: height) {
                                    WorkMessage(turn: turn, participant: participants, incoming: true)
                                    files(turn.id, turn.attachments)
                                }
                            }
                        }
                        Color.clear.frame(height: 1).id("latest-message")
                    }
                    .frame(maxWidth: 950)
                    #if os(macOS)
                    .padding(.horizontal, viewport.size.width < 460 ? 14 : 34)
                    .padding(.top, 24).padding(.bottom, 18)
                    #else
                    .padding(.horizontal, 16).padding(.vertical, 18)
                    #endif
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height, alignment: .top)
                    .onGeometryChange(for: Bool.self) { geometry in
                        geometry.frame(in: .scrollView).maxY <= height + 28
                    } action: { atBottom = $0 }
                }
                .defaultScrollAnchor(events.first?.id == lastMessageID ? .top : .bottom)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: lastMessageID) { _, _ in proxy.scrollTo("latest-message", anchor: .bottom) }
                .onChange(of: events.last?.id) { _, _ in
                    if atBottom && canRead { proxy.scrollTo("latest-message", anchor: .bottom) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !atBottom && !events.isEmpty {
                        Button {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                proxy.scrollTo("latest-message", anchor: .bottom)
                            }
                        } label: {
                            MailActionIcon(symbol: "arrow.down")
                        }
                        .modifier(MailGlassActions())
                        .accessibilityLabel("Jump to latest")
                        .accessibilityIdentifier("jump-to-latest")
                        .padding(12)
                    }
                }
                .overlay {
                    if events.isEmpty {
                        ContentUnavailableView {
                            Label("No messages yet", systemImage: "bubble.left")
                        } description: {
                            Text(verbatim: participants).fontWeight(.semibold)
                            if supportsDemoDelivery { Text("Try this chat locally. No email is sent.") }
                        }
                    }
                }
            }
        }
        .onChange(of: visibleReplies) { _, ids in
            if canRead { onRead(ids) }
        }
        .onChange(of: canRead) { _, active in
            if active { onRead(visibleReplies) }
        }
    }

    private func readable<Content: View>(id: UUID, height: CGFloat,
                                         @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 18) { content() }
            .onGeometryChange(for: Bool.self) { geometry in
                let frame = geometry.frame(in: .scrollView)
                let visible = min(frame.maxY, height) - max(0, frame.minY)
                return visible >= min(44, frame.height) && visible > 0
            } action: { visible in
                if visible { visibleReplies.insert(id) }
                else { visibleReplies.remove(id) }
            }
            .onDisappear { visibleReplies.remove(id) }
    }

    private var dayStarts: Set<UUID> {
        var previous: Date?
        var ids = Set<UUID>()
        for event in events {
            guard let date = event.date else { continue }
            if previous.map({ Calendar.current.isDate($0, inSameDayAs: date) }) != true {
                ids.insert(event.id)
            }
            previous = date
        }
        return ids
    }
}

private struct WorkMessage: View {
    let turn: WorkTurn
    let participant: String
    let incoming: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var expanded = false
    @ScaledMetric(relativeTo: .body) private var messageSize: CGFloat = 15

    private var summary: String {
        let text = incoming ? turn.response : turn.request
        let limit = incoming ? 165 : 88
        if text.count <= limit { return text }
        let start = text.prefix(limit)
        if let end = start.lastIndex(where: { $0 == "。" || $0.isNewline }),
           start.distance(from: start.startIndex, to: end) > limit / 2 {
            return String(start[...end]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(start) + "…"
    }

    var body: some View {
        let text = incoming ? turn.response : turn.request
        let preview = summary
        let id = (incoming ? turn.id : turn.messageID).uuidString
        let outgoing = colorScheme == .dark ? Color(white: 0.23) : Color(red: 0.922, green: 0.922, blue: 0.898)
        return HStack(alignment: .top, spacing: 12) {
            if incoming {
                MailBotBadge(names: [participant], size: 36)
                    .padding(.top, 5).accessibilityHidden(true)
            } else {
                Spacer(minLength: 38)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: incoming ? participant : turn.title)
                        .fontWeight(.semibold)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(incoming ? turn.receivedAt : turn.sentAt, style: .time).monospacedDigit().fixedSize()
                }
                .font(.body)
                .foregroundStyle(Color.primary.opacity(0.78))
                Text(verbatim: text.isEmpty ? (turn.attachments.isEmpty ? "No reply text" : "Attachment received")
                    : (expanded ? text : preview))
                    .font(.system(size: messageSize))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("work-message-\(id)")
                if preview != text {
                    Button { expanded.toggle() } label: {
                        Label(expanded ? "Show less" : "Show full message",
                              systemImage: expanded ? "chevron.up" : "chevron.down")
                            .font(.body.weight(.medium)).frame(minHeight: MailStyle.actionSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(MailInlineActionStyle())
                    .accessibilityIdentifier("work-expand-\(id)")
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: incoming ? 545 : 495, alignment: .leading)
            .background(incoming ? MailSurface.chrome.color(for: colorScheme) : outgoing,
                        in: RoundedRectangle(cornerRadius: 20))
            if incoming { Spacer(minLength: 0) }
        }
    }
}

private struct ReceiptBubble: View {
    let receipt: ConversationReceipt
    let participant: String
    let previousCode: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MailBotBadge(names: [participant], size: 36)
                .padding(.top, 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Text(verbatim: participant).fontWeight(.semibold).lineLimit(1)
                    Label("Matched reply", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.primary.opacity(0.76))
                        .fixedSize()
                }
                .font(.body)
                Text(verbatim: receipt.answer)
                    .font(.system(.title2, design: .monospaced, weight: .medium))
                    .textSelection(.enabled)
                if let matched = receipt.contextMatched {
                    Group {
                        if matched, let previousCode {
                            Label("In reply to PONG \(previousCode)", systemImage: "arrowshape.turn.up.left")
                        } else {
                            Label(matched ? "Previous code matched" : "Previous code not confirmed",
                                  systemImage: matched ? "link" : "questionmark.circle")
                        }
                    }
                    .font(.body)
                    .foregroundStyle(Color.primary.opacity(0.80))
                    .fixedSize(horizontal: false, vertical: true)
                    if receipt.attachments?.isEmpty != false {
                        Label("Test file unavailable", systemImage: "paperclip")
                            .font(.body).foregroundStyle(.secondary)
                    } else if receipt.fileMatched == false {
                        Label("File contents didn’t match", systemImage: "exclamationmark.triangle")
                            .font(.body).foregroundStyle(.secondary)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) {
                        sentTime
                        Image(systemName: "arrow.forward").imageScale(.small).accessibilityHidden(true)
                        receivedTime
                    }.fixedSize()
                    VStack(alignment: .leading, spacing: 3) {
                        sentTime
                        receivedTime
                    }
                }
                .font(.body.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.76))
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(MailSurface.chrome.color(for: colorScheme), in: RoundedRectangle(cornerRadius: 20))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gmail-receipt-\(receipt.id.uuidString)")
            Spacer(minLength: 0)
        }
    }

    private var time: Date.FormatStyle { .dateTime.hour().minute().second() }

    @ViewBuilder private var sentTime: some View {
        if Calendar.current.isDate(receipt.sentAt, inSameDayAs: receipt.receivedAt) {
            Text("Queued \(receipt.sentAt, format: time)")
        } else {
            Text("Queued \(receipt.sentAt, format: time.month().day())")
        }
    }

    private var receivedTime: some View {
        Text("Received \(receipt.receivedAt, format: time)")
    }
}
