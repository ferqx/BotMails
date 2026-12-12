@testable import BotMailsDemo
import Foundation
import Testing

@Test func csvPreservesDecimalsQuotesLineBreaksAndInertStrings() throws {
    let input = "\u{feff}Item,Cost,Note\r\n\"A, \"\"small\"\"\",2.00,\"Line 1\r\nLine 2\"\r\nB,-0.18,=1+2\r\nC,,"
    let table = try #require(DocumentTable.csv(input))
    #expect(table.fields == ["Item", "Cost", "Note"])
    #expect(table.records == [
        ["A, \"small\"", "2.00", "Line 1\r\nLine 2"],
        ["B", "-0.18", "=1+2"],
        ["C", "", ""]
    ])
}

@Test func ambiguousOrOversizedCSVUsesPlainText() {
    let small = "title,status\n"
    for input in ["", "a\nb", "a,b", ",b\n1,2", small + "A", small + "A,B,C",
                  small + "A,\"open", small + "A,\"closed\"x", small + "A,x\"x\"",
                  small + String(repeating: "A,B\n", count: 201),
                  small + "A," + String(repeating: "x", count: 128 * 1024)] {
        #expect(DocumentTable.csv(input) == nil)
    }
    #expect(DocumentTable.csv(small + String(repeating: "A,B\n", count: 200))?.records.count == 200)
    let line = Array(repeating: "a", count: 32).joined(separator: ",")
    #expect(DocumentTable.csv(line + "\n" + line)?.fields.count == 32)
    #expect(DocumentTable.csv(line + ",b\n" + line + ",b") == nil)
}

@Test func markdownKeepsScenarioFieldsAndFallsBackForUnsupportedTables() throws {
    let matrix = "| Case | Action | Expected |\n|:---|:---:|---:|\n| Open | Read | 1.00 |\n| Close | Save | |"
    let text = "# Notes\n\n" + matrix + "\n\n## Other\n" + matrix + "\nEnd"
    let table = try #require(DocumentTable.markdown(matrix.components(separatedBy: "\n")[...]))
    #expect(table.fields == ["Case", "Action", "Expected"])
    #expect(table.records == [["Open", "Read", "1.00"], ["Close", "Save", ""]])
    #expect(DocumentBlock.markdown(text) == [.line("# Notes"), .table(table), .line("## Other"),
                                              .table(table), .line("End")])
    for suffix in ["|a\\|b|c|", "|single|", "|d|e|f|"] {
        let raw = ["|a|b|", "|---|---|", suffix]
        #expect(DocumentBlock.markdown(raw.joined(separator: "\n")) == raw.map(DocumentBlock.line))
    }
}
