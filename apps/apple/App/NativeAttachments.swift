import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct NativeAttachment: Identifiable, Equatable {
    static let byteLimit = 20 * 1024 * 1024
    let id: String
    let name: String
    let bytes: Data
    let type: UTType

    var sizeLabel: String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes.count), countStyle: .file)
    }

    var isMarkdown: Bool {
        ["md", "markdown", "mdown"].contains((name as NSString).pathExtension.lowercased())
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
        self.bytes = bytes
        self.type = type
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

    static let fixtures = [releaseNotes] + releaseBundle
}

struct NativeAttachmentLibrary: View {
    let documents: [NativeAttachment]
    let chrome: Color
    @State private var search = ""

    private var visibleDocuments: [NativeAttachment] {
        guard !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return documents }
        return documents.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        List(visibleDocuments) { document in
            NavigationLink {
                NativeAttachmentPreview(document: document).navigationTitle(document.name)
            } label: {
                NativeAttachmentRow(document: document)
            }
        }
        .searchable(text: $search, prompt: "Search files")
        .scrollContentBackground(.hidden)
        .background(chrome)
        .overlay {
            if documents.isEmpty {
                ContentUnavailableView("No attachments", systemImage: "paperclip")
            } else if visibleDocuments.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
    }
}

struct NativeAttachmentRow: View {
    let document: NativeAttachment

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: document.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(verbatim: document.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 5)
            Text(verbatim: document.sizeLabel)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .contentShape(Rectangle())
    }
}

struct NativeAttachmentPreview: View {
    let document: NativeAttachment
    @State private var exporting = false
    @State private var exportFailed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                NativeAttachmentRow(document: document)
                Button { exporting = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(minWidth: 28, minHeight: 36)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Save original")
                .accessibilityIdentifier("attachment-save")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            Divider()
            preview.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityIdentifier("attachment-preview")
        .fileExporter(isPresented: $exporting, document: OriginalAttachment(bytes: document.bytes),
                      contentType: document.type, defaultFilename: document.name) { result in
            if case .failure = result { exportFailed = true }
        }
        .alert("Could not save the file", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var preview: some View {
        if document.type.conforms(to: .pdf), let pdf = PDFDocument(data: document.bytes) {
            NativePDFPreview(document: pdf)
        } else if document.type.conforms(to: .image), let image = decodedImage {
            GeometryReader { proxy in
                image.resizable().scaledToFit()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .accessibilityLabel(document.name)
            }
        } else if (document.isMarkdown || document.type.conforms(to: .text)),
                  document.bytes.count <= 512 * 1024,
                  let text = String(data: document.bytes, encoding: .utf8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if document.isMarkdown {
                        ForEach(Array(text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()),
                                id: \.offset) { _, line in
                            markdownLine(String(line))
                        }
                    } else {
                        Text(verbatim: text).font(.system(.body, design: .monospaced))
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
            }
        } else {
            ContentUnavailableView("Preview unavailable", systemImage: "doc",
                                   description: Text("Save the original to open it in another app."))
        }
    }

    private var decodedImage: Image? {
        #if os(macOS)
        NSImage(data: document.bytes).map { Image(nsImage: $0) }
        #else
        UIImage(data: document.bytes).map { Image(uiImage: $0) }
        #endif
    }

    private func markdownLine(_ line: String) -> Text {
        let heading = line.prefix { $0 == "#" }
        if (1...6).contains(heading.count), line.dropFirst(heading.count).first == " " {
            return Text(verbatim: String(line.dropFirst(heading.count + 1)))
                .font(heading.count == 1 ? .title2.bold() : .headline)
        }
        if line.hasPrefix("- ") { return Text(verbatim: "• " + String(line.dropFirst(2))) }
        return Text(verbatim: line)
    }
}

private struct OriginalAttachment: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let bytes: Data

    init(bytes: Data) { self.bytes = bytes }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.bytes = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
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
