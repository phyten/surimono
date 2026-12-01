import AppKit
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.serialized)
struct QuartoTablePrintingTests {
    @Test("Quarto の短い表は題と一緒に1ページに収め、表への参照は表の先頭のページへ移る", .timeLimit(.minutes(1)))
    func shortTableStaysWithItsCaption() async throws {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let rows = (1...6).map { "| Row\($0) | \($0) |" }.joined(separator: "\n")
        // Filler of different lengths moves the table across the foot of the first page.
        for filler in stride(from: 20, through: 44, by: 3) {
            let text = (0..<filler).map { "Filler paragraph \($0) of the bench." }.joined(separator: "\n\n")
            let source =
                "See @tbl-bench.\n\n" + text + "\n\n| Head | Count |\n|---|--:|\n" + rows
                + "\n\n: Bench table {#tbl-bench}\n\nAfter the table.\n"
            let result = try await DocumentRenderer().prepare(
                .init(data: Data(source.utf8), format: .quarto), settings: settings)
            let pdf = result.viewDocument
            func page(_ word: String) throws -> Int {
                let hit = try #require(pdf.findString(word).first, "\(word)")
                let page = try #require(hit.pages.first)
                return pdf.index(for: page)
            }
            let caption = try page("Bench table")
            #expect(try page("Head") == caption, "filler \(filler)")
            #expect(try page("Row6") == caption, "filler \(filler)")
            // The link to the table lands on the page where its caption and header are.
            let link = try #require(
                (0..<pdf.pageCount).lazy.compactMap { pdf.page(at: $0) }.flatMap(\.annotations).first {
                    $0.destination != nil || ($0.action as? PDFActionGoTo) != nil
                }, "filler \(filler)")
            let destination = try #require(link.destination ?? (link.action as? PDFActionGoTo)?.destination)
            let target = try #require(destination.page)
            #expect(pdf.index(for: target) == caption, "filler \(filler)")
        }
    }
}
