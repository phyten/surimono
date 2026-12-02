import AppKit
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OrgHeadingLayoutTests {
    private func render(_ manuscript: String, themeID: String) async throws -> PDFDocument {
        _ = NSApplication.shared
        let theme = try #require(try PrintThemeLibrary.load().first { $0.id == themeID })
        let source = DocumentSource(data: Data(manuscript.utf8), format: .org)
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        return try await DocumentRenderer().prepare(source, settings: settings).logicalDocument
    }

    @Test("小説の短い章見出しは花と同じページに出る")
    func keepsFleuronWithChapter() async throws {
        let chapters = (1...60).map { "* TODO 第\($0)章" }.joined(separator: "\n")
        let document = try await render("#+TITLE: 小説\n#+OPTIONS: toc:nil num:nil\n" + chapters, themeID: "novel")
        #expect(document.pageCount > 1)
        var flowers = 0
        for index in 0..<document.pageCount {
            let text = try #require(document.page(at: index)?.string)
            let count = text.filter { $0 == "❦" }.count
            #expect(count == text.components(separatedBy: "TODO").count - 1, "ページ \(index + 1)")
            flowers += count
        }
        #expect(flowers == 60)
    }

    @Test("小説で一枚を超える章見出しは花から末尾まで改ページして読める")
    func fragmentsOversizedChapter() async throws {
        let words = (1...400).map { String(format: "WORD%03d", $0) }
        let manuscript = "#+TITLE: 小説\n#+OPTIONS: toc:nil num:nil\n* " + words.joined(separator: " ")
        let document = try await render(manuscript, themeID: "novel")
        #expect(document.pageCount > 1)
        let pages = try (0..<document.pageCount).map { index in try #require(document.page(at: index)?.string) }
        #expect(pages.allSatisfy { $0.contains("WORD") })
        #expect(pages.first?.contains("❦") == true)
        let printed = pages.joined(separator: " ").split(whereSeparator: \.isWhitespace).filter { $0.hasPrefix("WORD") }
        #expect(printed.map(String.init) == words)
    }
}
