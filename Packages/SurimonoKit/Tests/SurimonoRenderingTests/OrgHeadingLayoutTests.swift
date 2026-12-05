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

    @Test("状態札のある見出しが折り返しても、本文の一行目と二行目の位置は通常見出しとそろう")
    func wrappedHeadingLines() async throws {
        let middle = Array(repeating: "原稿", count: 14).joined(separator: " ")
        func linePositions(prefix: String) async throws -> [CGFloat] {
            let pdf = try await render("** \(prefix)図表 \(middle) 印刷", themeID: "standard")
            let page = try #require(pdf.page(at: 0))
            return try ["図表", "印刷"].map { word in
                try RenderingFixtures.searchBounds(word, on: page, in: pdf, stage: "wrapped heading").midY
            }
        }
        let ordinary = try await linePositions(prefix: "")
        let task = try await linePositions(prefix: "NEXT ")
        #expect(ordinary[0] - ordinary[1] > 10)
        for (before, after) in zip(ordinary, task) { #expect(abs(before - after) < 0.5) }
    }

    @Test("優先度を伴う括弧印と校正印は、PDFの同じ行で見出しより先に置く", arguments: ["haiku", "thesis"])
    func rankedStatusStaysWithItsHeading(themeID: String) async throws {
        let pdf = try await render(
            """
            #+TITLE: 見本市の準備
            #+OPTIONS: toc:nil num:nil pri:t
            * TODO 値札を用意する :販売:準備:
            * IN-PROGRESS 受付の当番を決める :受付:
            * NEXT [#A] 用紙を数える [2/3] :印刷:
            * WAITING 会場からの返事 :連絡:
            * SOMEDAY 冬の夜市を企画する
            * REVIEW [#2] 校正刷りを見る :校正:print:
            """, themeID: themeID)
        // The Haiku theme's decorative horizontal stroke can be extracted as U+0336.
        let extracted = try #require(pdf.page(at: 0)?.string)
        let text = String(extracted.unicodeScalars.filter { $0.value != 0x0336 })
            .precomposedStringWithCompatibilityMapping
            .filter { !$0.isWhitespace && $0 != "\0" }
        #expect(text.contains("NEXT】[#A]用紙を数える"))
        #expect(text.contains("REVIEW"))
        #expect(text.contains("[#2]校正刷りを見る"))
        if themeID == "thesis" { #expect(text.contains("REVIEW[#2]校正刷りを見る")) }

        // Haiku's overlaid line can make PDFKit visit the badge last in its page-wide text
        // stream, although its selectable text is drawn in order on the heading line.
        let page = try #require(pdf.page(at: 0))
        func bounds(_ token: String) throws -> CGRect {
            // Use the page's own text and indices. Older PDFKit versions can omit decorated
            // runs from the search index even when the page text and position are available.
            let separator = #"[\s\x{0000}\x{0336}]*"#
            let pattern = token.map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: separator)
            let range = (extracted as NSString).range(of: pattern, options: .regularExpression)
            try #require(range.location != NSNotFound, "PDFの文字範囲: \(token)")
            let selection = try #require(page.selection(for: range), "PDFの選択: \(token)")
            let rect = selection.bounds(for: page)
            try #require(!rect.isEmpty, "PDFの選択範囲: \(token)")
            return rect
        }
        let badge = try bounds("REVIEW")
        let priority = try bounds("[#2]")
        let heading = try bounds("校正刷り")
        #expect(badge.maxX <= priority.minX)
        #expect(priority.maxX <= heading.minX)
        #expect(abs(badge.midY - priority.midY) < 3)
        #expect(abs(priority.midY - heading.midY) < 3)
    }

    @Test("括弧意匠のタグは横組みも縦組みも中黒の前後が均等に空く", arguments: ["academic", "tategaki"])
    func centersTagSeparator(themeID: String) async throws {
        let document = try await render("#+TITLE: 見本市\n* TODO 値札を用意する :販売:準備:", themeID: themeID)
        let page = try #require(document.page(at: 0))
        func bounds(_ word: String) throws -> CGRect {
            let selection = try #require(document.findString(word, withOptions: []).first, "\(word)")
            return selection.bounds(for: page)
        }
        let first = try bounds("売")
        let dot = try bounds("・")
        let second = try bounds("準")
        let center = themeID == "tategaki" ? dot.midY : dot.midX
        let between = themeID == "tategaki" ? (first.minY + second.maxY) / 2 : (first.maxX + second.minX) / 2
        #expect(abs(center - between) < 1)

        let single = try await render("#+TITLE: 見本市\n* TODO 値札を用意する :販売:", themeID: themeID)
        let singlePage = try #require(single.page(at: 0))
        let selection = try #require(single.findString("売", withOptions: []).first)
        let alone = selection.bounds(for: singlePage)
        let baselineShift = themeID == "tategaki" ? first.midX - alone.midX : first.midY - alone.midY
        #expect(abs(baselineShift) < 1)
    }

    @Test("縦組みで和文タグと横倒しの英字タグの間に中黒を一つ刷る")
    func separatesMixedTags() async throws {
        let document = try await render("#+TITLE: 見本市\n* 刷りを見る :校正:print:", themeID: "tategaki")
        let page = try #require(document.page(at: 0))
        let text = try #require(page.string)
        #expect(text.filter { $0 == "・" }.count == 1)
        let first = try #require(document.findString("正", withOptions: []).first).bounds(for: page)
        let dot = try #require(document.findString("・", withOptions: []).first).bounds(for: page)
        let second = try #require(document.findString("p", withOptions: []).first).bounds(for: page)
        #expect(abs(dot.midX - first.midX) < 1)
        #expect(second.maxY < dot.midY && dot.midY < first.minY)
    }

    @Test("括弧意匠で一行を超えるタグ列は各タグを順に折り返す")
    func wrapsTagList() async throws {
        let tags = (1...24).map { String(format: "label%02d", $0) }
        let manuscript = "#+TITLE: 見本市\n* TODO 展示 :" + tags.joined(separator: ":") + ":"
        let document = try await render(manuscript, themeID: "academic")
        let page = try #require(document.page(at: 0))
        let bounds = try tags.map { word in
            try #require(document.findString(word, withOptions: []).first).bounds(for: page)
        }
        let first = try #require(bounds.first)
        let last = try #require(bounds.last)
        #expect(last.midY < first.midY - 5)
        for (previous, next) in zip(bounds, bounds.dropFirst()) {
            #expect(next.midY < previous.midY - 1 || (abs(next.midY - previous.midY) <= 1 && next.minX > previous.maxX))
        }
        #expect(bounds.allSatisfy { page.bounds(for: .mediaBox).contains($0) })
        let text = try #require(page.string)
        #expect(text.filter { $0 == "・" }.count == tags.count - 1)
    }
}
