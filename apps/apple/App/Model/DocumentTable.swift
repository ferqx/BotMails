import Foundation

/// Small text tables are easier to read one record at a time in the narrow
/// inspector. Preserve the original strings, including decimal precision.
struct DocumentTable: Sendable, Equatable {
    let fields: [String]
    let records: [[String]]

    private init?(_ rows: [[String]]) {
        guard let first = rows.first, (2...32).contains(first.count),
              (2...201).contains(rows.count), first.allSatisfy({ !$0.isEmpty }),
              rows.allSatisfy({ $0.count == first.count }) else { return nil }
        fields = first
        records = Array(rows.dropFirst())
    }

    /// A malformed or very large CSV falls back to the plain-text preview.
    /// Never interpret formula-like cells, links or markup as commands.
    static func csv(_ text: String) -> Self? {
        guard text.utf8.count <= 128 * 1024 else { return nil }
        enum State { case field, quoted, afterQuote }
        var state: State = .field
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        func finishField() {
            row.append(field)
            field = ""
            state = .field
        }
        func finishRow() {
            finishField()
            if row != [""] { rows.append(row) }
            row = []
        }
        for ch in text.dropFirst(text.first == "\u{feff}" ? 1 : 0) {
            guard rows.count <= 201, row.count < 32 else { return nil }
            if state == .quoted {
                if ch == "\"" { state = .afterQuote } else { field.append(ch) }
            } else if ch == "," {
                finishField()
            } else if ch.isNewline {
                finishRow()
            } else if ch == "\"" {
                if state == .afterQuote { field.append(ch) }
                else if !field.isEmpty { return nil }
                state = .quoted
            } else {
                guard state == .field else { return nil }
                field.append(ch)
            }
        }
        guard state != .quoted else { return nil }
        if !row.isEmpty || !field.isEmpty || state == .afterQuote { finishRow() }
        return DocumentTable(rows)
    }

    static func markdown(_ lines: ArraySlice<String>) -> Self? {
        guard (3...202).contains(lines.count) else { return nil }
        var rows: [[String]] = []
        for line in lines {
            guard line.hasPrefix("|"), line.hasSuffix("|"), !line.contains("\\|") else { return nil }
            rows.append(line.dropFirst().dropLast().split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) })
        }
        let separators = rows.remove(at: 1)
        guard separators.count == rows[0].count,
              separators.allSatisfy({ $0.wholeMatch(of: /:?-{3,}:?/) != nil }) else { return nil }
        return DocumentTable(rows)
    }
}

enum DocumentBlock: Sendable, Equatable {
    case line(String)
    case table(DocumentTable)

    static func markdown(_ text: String) -> [Self] {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var blocks: [Self] = []
        var i = 0
        while i < lines.count {
            if lines[i].hasPrefix("|") {
                var end = i + 1
                while end < lines.count && lines[end].hasPrefix("|") { end += 1 }
                if let table = DocumentTable.markdown(lines[i..<end]) { blocks.append(.table(table)) }
                else { blocks.append(contentsOf: lines[i..<end].map(Self.line)) }
                i = end
            } else {
                if !lines[i].isEmpty { blocks.append(.line(lines[i])) }
                i += 1
            }
        }
        return blocks
    }
}
