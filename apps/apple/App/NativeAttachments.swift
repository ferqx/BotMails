import BotMailsCore
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct NativeAttachment: Identifiable, Equatable, Sendable {
    static let byteLimit = ReplyAttachment.byteLimit
    let id: String
    let name: String
    let type: UTType
    let byteCount: Int
    private let source: Source

    private enum Source: Equatable, Sendable {
        case local(Data)
        case downloaded(Data)
        case received(SavedAttachment, directory: URL)
    }

    var isReceived: Bool {
        if case .downloaded = source { return true }
        if case .received = source { return true }
        return false
    }

    func read() throws -> Data {
        switch source {
        case .local(let data), .downloaded(let data): data
        case .received(let file, let directory): try file.read(from: directory)
        }
    }

    var sizeLabel: String {
        ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
    }

    var isMarkdown: Bool {
        ["md", "markdown", "mdown"].contains((name as NSString).pathExtension.lowercased())
    }

    var isCSV: Bool {
        type.conforms(to: .commaSeparatedText) || (name as NSString).pathExtension.lowercased() == "csv"
    }

    var symbol: String {
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        return "doc.text"
    }

    init(localFile url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentTypeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= Self.byteLimit else {
            throw CocoaError(.fileReadTooLarge)
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.byteLimit + 1) ?? Data()
        guard data.count <= Self.byteLimit else { throw CocoaError(.fileReadTooLarge) }
        self.init(id: UUID().uuidString, name: url.lastPathComponent, bytes: data, type: values.contentType ?? .data)
    }

    init(id: String, name: String, bytes: Data, type: UTType) {
        self.id = id
        self.name = name
        self.source = .local(bytes)
        self.byteCount = bytes.count
        self.type = type
    }

    init(downloaded file: ReplyAttachment, bytes: Data) {
        id = file.id.uuidString
        name = file.name
        source = .downloaded(bytes)
        byteCount = bytes.count
        type = UTType(filenameExtension: (file.name as NSString).pathExtension)
            ?? UTType(mimeType: file.mimeType) ?? .data
    }

    init(saved file: SavedAttachment, directory: URL) {
        id = "\(file.replyID.uuidString)-\(file.id.uuidString)"
        name = file.name
        source = .received(file, directory: directory)
        byteCount = file.byteCount
        let ext = (file.name as NSString).pathExtension
        type = UTType(filenameExtension: ext) ?? UTType(mimeType: file.mimeType) ?? .data
    }

    private static func fixture(_ id: String, _ name: String, _ text: String) -> Self {
        Self(id: id, name: name, bytes: Data(text.utf8), type: .plainText)
    }

    static let releaseNotes = fixture("release-notes", "Release notes.md", """
    # Release notes

    ## Ready for review
    - The release checklist is complete.
    - Verify the installation guide before publishing.

    ## Follow-up
    Add a short upgrade note for existing users.
    """)

    static let releaseBundle = [
        fixture("research-summary", "Research summary.md", """
        # Research summary

        ## Findings
        - Document the upgrade path.
        - Add a link to the installation guide.
        """),
        fixture("research-checklist", "Checklist.txt", "Check the upgrade path.\nVerify the installation guide.\n"),
        fixture("research-sources", "Sources.csv", "title,status\nInstallation guide,ready\nUpgrade notes,draft\n")
    ]
}

struct NativeAttachmentLibrary: View {
    struct Entry: Identifiable {
        let document: NativeAttachment
        let source: String
        var id: String { document.id }
    }

    let documents: [Entry]
    @State private var search = ""

    private var visibleDocuments: [Entry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return documents }
        return documents.filter {
            $0.document.name.localizedStandardContains(query) || $0.source.localizedStandardContains(query)
        }
    }

    var body: some View {
        List(visibleDocuments) { entry in
            let document = entry.document
            NavigationLink {
                NativeAttachmentPreview(document: document).navigationTitle(document.name)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: document.name)
                        .font(.body.weight(.medium)).lineLimit(2).truncationMode(.middle)
                    Text(verbatim: "\(entry.source) · \(document.sizeLabel)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(minHeight: MailStyle.actionSize, alignment: .leading)
            }
            .accessibilityIdentifier("library-file-\(document.id)")
        }
        #if os(iOS)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search files or chats")
        #else
        .searchable(text: $search, prompt: "Search files or chats")
        #endif
        .autocorrectionDisabled()
        .scrollContentBackground(.hidden)
        .background(MailSurface.chrome)
        .overlay {
            if documents.isEmpty {
                ContentUnavailableView("No attachments", systemImage: "paperclip")
            } else if visibleDocuments.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }
}

#if os(iOS)
/// Present the selected files together with the cover, including on first open.
struct AttachmentPresentation: Identifiable {
    let id = UUID()
    let documents: [NativeAttachment]
}

struct AttachmentBrowser: View {
    let documents: [NativeAttachment]
    @State private var selected: NativeAttachment?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let document = selected ?? (documents.count == 1 ? documents.first : nil) {
                    NativeAttachmentPreview(document: document)
                } else {
                    List(documents) { document in
                        Button { selected = document } label: {
                            NativeAttachmentRow(document: document).frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("attachment-item-\(document.id)")
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(MailSurface.chrome)
            .navigationTitle("Attachments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Back", systemImage: "chevron.left") {
                        if selected != nil { selected = nil } else { dismiss() }
                    }
                    .accessibilityIdentifier("attachment-back")
                }
            }
        }
    }
}

struct MobileChatDetails: View {
    let demo: DemoSession
    @State private var downloaded: NativeAttachment?
    private var replies: [ThreadState.ArchivedReply] {
        (demo.history.replies[conversation.id] ?? []).filter { $0.reply.attachments?.isEmpty == false }
    }
    let conversation: Conversation
    let documents: [NativeAttachment]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(conversation.bots) { bot in
                        HStack {
                            MailBotBadge(names: [bot.name], size: 32)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: bot.name).font(.headline)
                                Text(verbatim: bot.address).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text(verbatim: conversation.title) }
                footer: {
                    if demo.canEmail(conversation) {
                        Text("Each Bot receives a separate email from its assigned mailbox.")
                    } else if conversation.supportsDemoDelivery {
                        Text("Local demo. No email is sent.")
                    } else {
                        Text("Draft only. Check the sending mailboxes and Bot addresses.")
                    }
                }
                Section("Attachments") {
                    ForEach(replies) { entry in
                        ForEach(entry.reply.attachments ?? []) { file in
                            Button {
                                Task {
                                    if let bytes = await demo.download(file.id, from: entry.id, in: conversation.id) {
                                        downloaded = NativeAttachment(downloaded: file, bytes: bytes)
                                    }
                                }
                            } label: {
                                Label { Text(verbatim: file.name) } icon: { Image(systemName: "arrow.down.circle") }
                            }
                            .disabled(demo.busy)
                        }
                    }
                    if !replies.isEmpty, let error = demo.error { Text(error) }
                    if documents.isEmpty && replies.isEmpty {
                        Text("No attachments in this chat.").foregroundStyle(.secondary)
                    }
                    ForEach(documents) { document in
                        NavigationLink {
                            NativeAttachmentPreview(document: document)
                                .navigationTitle(document.name)
                        } label: { NativeAttachmentRow(document: document) }
                        .accessibilityIdentifier("chat-file-\(document.id)")
                    }
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { downloaded != nil },
                set: { if !$0 { downloaded = nil } }
            )) {
                if let downloaded {
                    NativeAttachmentPreview(document: downloaded).navigationTitle(downloaded.name)
                }
            }
            .navigationTitle("Chat details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("close-chat-details")
                }
            }
        }
    }
}
#endif

struct NativeAttachmentRow: View {
    let document: NativeAttachment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: document.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: document.name)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    sizeLabel
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 7)
            } else {
                Text(verbatim: document.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 5)
                sizeLabel
            }
        }
        .contentShape(Rectangle())
    }

    private var sizeLabel: some View {
        Text(verbatim: document.sizeLabel)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize()
    }
}

struct NativeAttachmentPreview: View {
    let document: NativeAttachment
    @State private var exporting = false
    @State private var exportFailed = false
    @State private var loaded: (id: String, bytes: Data)?
    @State private var loadFailed = false
    @State private var reload = UUID()

    private var bytes: Data? { loaded?.id == document.id ? loaded?.bytes : nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                NativeAttachmentRow(document: document)
                Button { exporting = true } label: {
                    MailActionIcon(symbol: document.isReceived ? "arrow.down.to.line" : "square.and.arrow.up")
                }
                .buttonStyle(MailInlineActionStyle())
                .disabled(bytes == nil)
                .help("Save original")
                .accessibilityLabel("Save original")
                .accessibilityIdentifier("attachment-save")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            Divider()
            Group {
                if let bytes {
                    preview(bytes)
                } else if loadFailed {
                    ContentUnavailableView {
                        Label("Couldn’t open the file", systemImage: "doc.badge.ellipsis")
                    } description: {
                        Text("The saved copy is missing or has changed.")
                    } actions: {
                        Button("Try again") { reload = UUID() }
                            .buttonStyle(.bordered).controlSize(.large)
                    }
                    .accessibilityIdentifier("attachment-read-error")
                } else {
                    ProgressView("Opening file…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(MailSurface.chrome)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("attachment-preview")
        .task(id: document.id + reload.uuidString) {
            loadFailed = false
            loaded = nil
            do {
                let file = document
                let data = try await Task.detached(priority: .userInitiated) { try file.read() }.value
                guard !Task.isCancelled else { return }
                loaded = (file.id, data)
            } catch {
                if !Task.isCancelled { loadFailed = true }
            }
        }
        .fileExporter(isPresented: $exporting, document: bytes.map(OriginalAttachment.init(bytes:)),
                      contentType: OriginalAttachment.exportType(for: document), defaultFilename: document.name) { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                exportFailed = true
            }
        }
        .alert("Could not save the file", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func preview(_ bytes: Data) -> some View {
        if document.type.conforms(to: .pdf), let pdf = PDFDocument(data: bytes) {
            NativePDFPreview(document: pdf)
        } else if document.type.conforms(to: .image), let image = decodedImage(bytes) {
            GeometryReader { proxy in
                image.resizable().scaledToFit()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .accessibilityLabel(document.name)
            }
        } else if (document.isCSV || document.isMarkdown || document.type.conforms(to: .text)),
                  bytes.count <= 512 * 1024,
                  let text = String(data: bytes, encoding: .utf8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if document.isCSV, let table = DocumentTable.csv(text) {
                        DocumentTablePreview(table: table, isCSV: true)
                    } else if document.isMarkdown {
                        ForEach(Array(DocumentBlock.markdown(text).enumerated()), id: \.offset) { _, block in
                            switch block {
                            case .line(let line): markdownLine(line).lineSpacing(4).textSelection(.enabled)
                            case .table(let table): DocumentTablePreview(table: table, isCSV: false)
                            }
                        }
                    } else {
                        Text(verbatim: text).font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(document.isCSV ? 16 : 20)
            }
            .id(document.id)
        } else {
            ContentUnavailableView("Preview unavailable", systemImage: "doc",
                                   description: Text("Save the original to open it in another app."))
        }
    }

    private func decodedImage(_ bytes: Data) -> Image? {
        #if os(macOS)
        NSImage(data: bytes).map { Image(nsImage: $0) }
        #else
        UIImage(data: bytes).map { Image(uiImage: $0) }
        #endif
    }

    private func markdownLine(_ line: String) -> Text {
        let heading = line.prefix { $0 == "#" }
        if (1...6).contains(heading.count), line.dropFirst(heading.count).first == " " {
            return Text(verbatim: String(line.dropFirst(heading.count + 1)))
                .font(heading.count == 1 ? .title2.bold() : .headline)
        }
        if line.hasPrefix("- ") { return documentText("• " + String(line.dropFirst(2))) }
        return documentText(line)
    }
}

/// Format inline emphasis only. Avoid link destinations, images, embedded
/// HTML and active content. Literal URLs remain selectable text.
private func documentText(_ line: String) -> Text {
    guard line.utf8.count <= 8192, !line.contains("["), !line.contains("<"),
          line.contains("**") || line.contains("\u{60}"),
          var value = try? AttributedString(markdown: line,
              options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
        return Text(verbatim: line)
    }
    value.link = nil
    return Text(value)
}

private struct DocumentTablePreview: View {
    let table: DocumentTable
    let isCSV: Bool
    @State private var selected = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var compactTitles: Bool {
        guard !dynamicTypeSize.isAccessibilitySize, table.records.count <= 4 else { return false }
        let titles = table.records.map { $0[0] }
        return Set(titles).count == titles.count && titles.reduce(0, { $0 + $1.count }) <= 14 &&
            titles.allSatisfy { !$0.isEmpty && $0.count <= 7 && !$0.contains(where: \.isNewline) }
    }

    var body: some View {
        if isCSV {
            if table.records.count > 1 { recordSelector }
            if table.records.indices.contains(selected) {
                let row = table.records[selected]
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(table.fields.indices, id: \.self) { index in
                        if index > 0 { Divider() }
                        let label = Text(verbatim: table.fields[index]).foregroundStyle(.secondary)
                        let value = Text(verbatim: row[index]).monospacedDigit()
                            .accessibilityIdentifier("table-value-\(index)")
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                label
                                Spacer(minLength: 0)
                                value
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                label
                                value
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                    }
                }
                .textSelection(.enabled)
            }
        } else {
            ForEach(table.records.indices, id: \.self) { record in
                let row = table.records[record]
                VStack(alignment: .leading, spacing: 8) {
                    documentText(row[0]).font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("table-heading-\(record)")
                    ForEach(table.fields.indices.dropFirst(), id: \.self) { index in
                        Text(verbatim: table.fields[index]).font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                        documentText(row[index]).lineSpacing(4)
                    }
                    Divider().padding(.top, 5)
                }
                .textSelection(.enabled)
            }
        }
    }

    private func recordTitle(_ index: Int) -> String {
        guard table.records.indices.contains(index) else { return table.fields[0] }
        let title = table.records[index][0]
        let short = title.prefix(60).split(whereSeparator: \.isNewline).joined(separator: " ")
        return "\(index + 1). \(short)\(title.count > 60 ? "…" : "")"
    }

    @ViewBuilder private var recordSelector: some View {
        #if os(macOS)
        if compactTitles {
            picker(compact: true).pickerStyle(.segmented).labelsHidden().controlSize(.large)
                .accessibilityIdentifier("table-record")
        } else {
            picker(compact: false).pickerStyle(.menu).labelsHidden().controlSize(.large)
                .accessibilityIdentifier("table-record")
        }
        #else
        Menu {
            picker(compact: false).pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: recordTitle(selected)).lineLimit(2)
                Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
            }
            .padding(.horizontal, 16)
            .frame(minHeight: MailStyle.actionSize)
            .background(.quaternary, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: table.fields[0]))
        .accessibilityValue(Text(verbatim: recordTitle(selected)))
        .accessibilityIdentifier("table-record")
        #endif
    }

    private func picker(compact: Bool) -> some View {
        Picker(selection: $selected) {
            ForEach(table.records.indices, id: \.self) { index in
                Text(verbatim: compact ? table.records[index][0] : recordTitle(index)).tag(index)
            }
        } label: { Text(verbatim: table.fields[0]) }
    }
}

struct OriginalAttachment: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    static let writableContentTypes: [UTType] = [.data, .plainText, .utf8PlainText, .commaSeparatedText,
        .pdf, .jpeg, .png, .gif, .tiff, .heic, .webP] +
        ["md", "markdown", "mdown"].compactMap { UTType(filenameExtension: $0) }
    let bytes: Data

    static func exportType(for file: NativeAttachment) -> UTType {
        let ext = (file.name as NSString).pathExtension
        let type = UTType(filenameExtension: ext) ?? file.type
        return writableContentTypes.contains(type) ? type : .data
    }

    init(bytes: Data) { self.bytes = bytes }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.bytes = bytes
    }

    var original: FileWrapper { FileWrapper(regularFileWithContents: bytes) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { original }
}

#if os(macOS)
private struct NativePDFPreview: NSViewRepresentable {
    let document: PDFDocument

    func makeNSView(context: Context) -> PDFView { PDFView() }

    func updateNSView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        view.document = document
        view.autoScales = true
    }
}
#else
private struct NativePDFPreview: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView { PDFView() }

    func updateUIView(_ view: PDFView, context: Context) {
        guard view.document !== document else { return }
        view.document = document
        view.autoScales = true
    }
}
#endif
