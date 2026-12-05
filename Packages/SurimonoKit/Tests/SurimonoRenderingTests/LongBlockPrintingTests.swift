import AppKit
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct LongBlockPrintingTests {
    @Test("用紙の残りに収まらず次のページへ移った表は、1行で読める各行の高さがそろう", .timeLimit(.minutes(1)))
    func movedTableRowHeights() async throws {
        let mincho = try #require(PrintThemeLibrary.load().first { $0.id == "mincho" })
        let theme = PrintTheme(
            id: mincho.id, name: mincho.name, css: mincho.css + "\nh1 + p { height: 630px; }")
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        settings.options.marginsInMillimeters = 15
        settings.finish.breaks.keepsTablesWhole = true
        let identifiers = (1...16).map { String(format: "A%02d", $0) }
        let rows = identifiers.enumerated().map { index, id in
            let site = index.isMultiple(of: 2) ? "観測の結果欄" : "砂丘"
            let note = index.isMultiple(of: 4) ? "西の丘に設置した風速計の表示と測定した記録を読み合わせる" : "未記入の欄と再調査の時刻を記録する"
            return "| \(id) | \(site) | \(note) | 未記入 |"
        }
        let org = ["* 観測区画", "", "準備の記録。", "", "| 符号 | 観測点 | 観測項目 | 記録 |", "|---+---+---+---|"] + rows
        let source = DocumentSource(data: Data(org.joined(separator: "\n").utf8), format: .org)
        let pdf = try await DocumentRenderer().render(source, settings: settings).logicalDocument
        try #require(pdf.pageCount == 2)
        let page = try #require(pdf.page(at: 1))
        let positions = try identifiers.map { id in
            try #require(pdf.findString(id).first { $0.pages.first == page }).bounds(for: page).midY
        }
        let pitches = zip(positions, positions.dropFirst()).map(-)
        let spread = try #require(pitches.max()) - #require(pitches.min())
        #expect(spread < 1, "行間 \(pitches)")
    }

    @Test("長表の分割後に次の見出しを送っても、分割前に送った見出しは本文と一緒に残る", .timeLimit(.minutes(1)))
    func keepsBreaksUsedForCuts() async throws {
        let rows = (1...40).map { "<tr><td>Row\($0)X</td></tr>" }.joined()
        let html = """
            <!doctype html><style>
            * { margin:0; padding:0; font:16px/20px monospace }
            .lead, table + table ~ .tail { height:350px; display:flex; align-items:flex-end }
            .tail { break-before:page }
            p { orphans:3; widows:3 } table { border-collapse:collapse } td { height:26px }
            </style>
            <div class="lead">Prologue</div><h2>FirstHeading</h2><p>FirstBody<br>Second line<br>Third line</p>
            <table>\(rows)</table>
            <div class="tail">Epilogue</div><h2>LastHeading</h2><p>LastBody<br>Another line<br>Final line</p>
            """
        let paginator = WebPaginator()
        paginator.headingKeepLimits.extraPasses = 1
        let pdf = try await paginator.paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 320, height: 300),
            margins: .uniform(millimeters: 0), allowsJavaScript: false, blockBreaks: .init(),
            keepsHeadingsWithText: true
        ).document
        let pages = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        #expect(paginator.headingKeepReports.last?.extraPrints == 1)
        for prefix in ["First", "Last"] {
            let page = try #require(pages.first { $0.contains(prefix + "Heading") })
            #expect(page.contains(prefix + "Body"))
        }
        let all = pages.joined()
        for n in 1...40 { #expect(all.ranges(of: "Row\(n)X").count == 1) }
    }

    @Test("表の測定印刷が時間切れでも完了を待ち、測定リンクを除いた全行を本印刷で返す", .timeLimit(.minutes(1)))
    func expiredProbePrintsCleanPages() async throws {
        let paginator = WebPaginator()
        paginator.printTimeout = .seconds(1)
        var events: [String] = []
        paginator.didStartPrinting = { _ in
            events.append("start")
            // Cross the first deadline before the native operation can deliver its completion.
            if events.count == 1 { Thread.sleep(forTimeInterval: 1.1) }
        }
        paginator.didFinishPrinting = { events.append("finish") }
        let rows = (1...80).map { "<tr><td>Row\($0)X</td></tr>" }.joined()
        var rules = PageBreakRules()
        rules.repeatsTableHeaders = false
        let pdf = try await paginator.paginateWithResult(
            .html("<table><thead><tr><th>Station</th></tr></thead><tbody>\(rows)</tbody></table>", baseURL: nil),
            pageSize: PaperSize.a4.size,
            margins: .uniform(millimeters: 20), allowsJavaScript: false, blockBreaks: rules,
            keepsHeadingsWithText: true
        ).document
        #expect(events == ["start", "finish", "start", "finish"])
        #expect(paginator.openSessionCount == 0)
        try #require(pdf.pageCount > 1)
        let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0) }
        #expect(pages.first?.string?.contains("Station") == true)
        #expect(pages.dropFirst().allSatisfy { $0.string?.contains("Station") == false })
        let text = pages.compactMap(\.string).joined()
        for row in 1...80 { #expect(text.ranges(of: "Row\(row)X").count == 1) }
        for annotation in pages.flatMap(\.annotations) {
            let url = annotation.url ?? (annotation.action as? PDFActionURL)?.url
            #expect(url?.absoluteString.hasPrefix("surimono-block-") != true)
        }
    }

    @Test(
        "同じ観測手帳で見出しの下から表・コードが始まり、続く用紙にも上下罫と全行を刷る", .timeLimit(.minutes(1)),
        arguments: [(true, true), (true, false), (false, true)])
    func fieldNotes(table: Bool, repeats: Bool) async throws {
        let url = try #require(
            Bundle.module.url(
                forResource: table ? "field-table" : "field-code", withExtension: table ? "qmd" : "md",
                subdirectory: "Fixtures"))
        let source = DocumentSource(data: try Data(contentsOf: url), format: table ? .quarto : .markdown)
        let standard = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        // Color existing strokes only. Text, headings and vertical rules cannot satisfy a horizontal run.
        let colors = """
            th, td, pre { border-top-color: #ef0088 !important; border-bottom-color: #ef0088 !important; }
            """
        let theme = PrintTheme(id: standard.id, name: standard.name, css: standard.css + "\n" + colors)
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: HTMLCleanupPreset(id: "none", name: "None"))
        settings.code = CodeStyle(block: CodeBlockOptions(frame: .rule, lineNumbers: .all))
        settings.finish.breaks.repeatsTableHeaders = repeats
        let last = table ? 24 : 32
        func token(_ n: Int) -> String { String(format: table ? "T%02dX" : "C%02dX", n) }
        let renderer = DocumentRenderer()
        let split = try await renderer.prepare(source, settings: settings)
        let sheets = try await renderer.composeSheet(for: split).sheetDocument
        for pdf in [split.logicalDocument, sheets] {
            try #require(pdf.pageCount == 2)
            var all: [Int] = []
            for index in 0..<2 {
                let page = try #require(pdf.page(at: index))
                let text = try #require(page.string).filter { !$0.isWhitespace }
                let rows = (1...last).filter { text.contains(token($0)) }
                try #require(rows.count >= 2, "page \(index + 1): \(text)")
                for row in rows {
                    #expect(text.ranges(of: token(row)).count == 1)
                    if !table { #expect(text.contains(String(format: "E%02dX", row))) }
                }
                if !table, let n = rows.first {
                    let row = try #require(pdf.findString(token(n)).first { $0.pages.first == page }).bounds(for: page)
                    let numbers = pdf.findString(String(n)).filter { $0.pages.first == page }
                    #expect(
                        numbers.contains { selection in
                            let gutter = selection.bounds(for: page)
                            return gutter.maxX < row.minX && abs(gutter.midY - row.midY) < row.height / 2
                        }, "継続した行番号 \(n)")
                }
                all += rows
                if index == 0 { #expect(text.contains(table ? "浜辺の観測一覧" : "集計の手順")) }
                let hasHeader = table && (repeats || index == 0)
                if table { #expect(text.ranges(of: "観測番号").count == (hasHeader ? 1 : 0)) }
                let first = hasHeader ? "観測番号" : token(try #require(rows.first))
                if !table, index > 0 { try assertNumber(try #require(rows.first), beside: first, on: page) }
                let finalRow = try #require(rows.last)
                // A wrapped source line ends at its last token, which can be several baselines below its first.
                let lastText = table ? token(finalRow) : String(format: "E%02dX", finalRow)
                try assertRules(on: page, first: first, last: lastText, measuresCodePadding: !table)
            }
            #expect(all == Array(1...last))
        }
        settings.finish.breaks.keepsTablesWhole = table
        settings.finish.breaks.keepsCodeBlocksWhole = !table
        let kept = try await renderer.prepare(source, settings: settings).logicalDocument
        try #require(kept.pageCount == 2)
        #expect(kept.page(at: 0)?.string?.contains(token(1)) == false)
        let next = try #require(kept.page(at: 1)?.string)
        #expect(next.contains(table ? "浜辺の観測一覧" : "集計の手順"))
        #expect(next.contains(token(1)) && next.contains(token(last)))
    }

    @Test("長表の直後のコードも見出しと同じ用紙で始まり、本文の範囲を使い切る", .timeLimit(.minutes(1)))
    func adjacentLongBlocks() async throws {
        func fixture(_ name: String, extension ext: String) throws -> String {
            let url = try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
            return try String(contentsOf: url, encoding: .utf8)
        }
        let table = try fixture("field-table", extension: "qmd")
        let code = try fixture("field-code", extension: "md")
        let start = try #require(code.range(of: "## 集計の手順")).lowerBound
        let text = table + "\n\n" + String(code[start...])
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        settings.code = CodeStyle(block: CodeBlockOptions(frame: .rule, lineNumbers: .all))
        let document = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(text.utf8), format: .quarto), settings: settings
        ).logicalDocument
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0) }
        #expect(pages.contains { $0.string?.contains("C32X") == true })
        for (index, page) in pages.enumerated() {
            let text = try #require(page.string) as NSString
            let printed = text as String
            #expect(!printed.contains("{#tbl-coast}"))
            #expect(!printed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            for (heading, first) in [("浜辺の観測一覧", "T01X"), ("集計の手順", "C01X")] where printed.contains(heading) {
                #expect(printed.contains(first))
            }
            guard index < pages.count - 1 else { continue }
            let matches = printed.matches(of: /(?:T|C)\d\dX/)
            let last = try #require(matches.last)
            let bounds = try #require(page.selection(for: text.range(of: String(last.output)))).bounds(for: page)
            let bottom = settings.options.margins.bottom * 72 / 25.4
            // This fixture has single text lines and table rows. Allow two spare rows, including the closing stroke.
            #expect(bounds.minY - page.bounds(for: .mediaBox).minY - bottom < 65)
        }
    }

    @Test("折り返す本文の後でも長いOrg表は各ページに見出しを刷り、長すぎるコードは節見出しの下から始まる", .timeLimit(.minutes(1)))
    func orgBlocksAfterWrappedParagraphs() async throws {
        let notes = (1...31).map {
            "第\($0)区。" + String(repeating: "水位と風向を記し、川辺の測点を順に見回った。", count: 7)
        }.joined(separator: "\n\n")
        let table = (1...19).map { String(format: "| T%02dX | 晴れ |", $0) }.joined(separator: "\n")
        let code = (1...76).map { String(format: "let C%02dX = %d", $0, $0) }.joined(separator: "\n")
        let manuscript = """
            * 川辺の巡回記録

            \(notes)

            ** 巡回表
            | Station | 天気 |
            |---+---|
            \(table)

            ** 集計手順
            #+begin_src swift
            \(code)
            #+end_src
            """
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "labnote" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        settings.options.margins = .uniform(15)
        settings.finish.breaks.keepsCodeBlocksWhole = true
        let source = DocumentSource(data: Data(manuscript.utf8), format: .org)
        let pdf = try await DocumentRenderer().prepare(source, settings: settings).logicalDocument
        let pages = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        let tablePages = pages.filter { $0.firstMatch(of: /T[0-9]{2}X/) != nil }
        try #require(tablePages.count >= 2)
        for page in tablePages { #expect(page.contains("Station")) }
        let heading = try #require(pages.first { $0.contains("集計手順") })
        #expect(heading.contains("C01X"))
    }

    @Test("結合セルでつながった行を同じ紙面に置き、複数段の列見出しを続きの紙面にも刷る", .timeLimit(.minutes(1)))
    func joinedRows() async throws {
        let rows = (1...30).map { n in
            "<tr><td rowspan='2'>島\(n)</td><td>A\(n)X</td></tr><tr><td>B\(n)X</td></tr>"
        }.joined()
        let html = """
            ## 巡回記録

            <table><thead><tr><th colspan='2'>海岸地区</th></tr><tr><th>島名</th><th>地点</th></tr></thead>
            <tbody>\(rows)</tbody></table>
            """
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(html.utf8), format: .markdown), settings: settings
        ).logicalDocument
        try #require(pdf.pageCount > 1)
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        for text in texts {
            #expect(text.ranges(of: "海岸地区").count == 1)
            #expect(text.ranges(of: "島名").count == 1)
        }
        for n in 1...30 {
            let first = try #require(texts.firstIndex { $0.contains("A\(n)X") })
            #expect(texts[first].contains("B\(n)X"))
            for prefix in ["A", "B"] { #expect(texts.joined().ranges(of: "\(prefix)\(n)X").count == 1) }
        }
    }

    @Test("短い表とコードの直前の見出しを孤立させず、各ブロックを同じ紙面に収める", .timeLimit(.minutes(1)))
    func shortBlocksStayWithHeadings() async throws {
        let sections = (1...19).map { n in
            let block =
                n.isMultiple(of: 2)
                ? "| Reading |\n| --- |\n| Start\(n)X |\n| End\(n)X |"
                : "```\nStart\(n)X\nEnd\(n)X\n```"
            return "Paragraph \(n).\n\n## Section\(n)X\n\n" + block
        }
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(sections.joined(separator: "\n\n").utf8), format: .markdown), settings: settings
        ).logicalDocument
        try #require(pdf.pageCount > 1)
        let pages = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        for n in 1...19 {
            let heading = try #require(pages.first { $0.contains("Section\(n)X") })
            #expect(heading.contains("Start\(n)X"))
            #expect(heading.contains("End\(n)X"))
        }
    }

    @Test("LaTeX の段組みで longtable の結合行を分けず、浮動 listing と tabular の全行を一枚に置く", .timeLimit(.minutes(1)))
    func latexProtectedBlocks() async throws {
        let article = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let rows = (1...83).map { n in
            #"\multirow{2}{*}{Island\#(n)} & A\#(n)X \\ & B\#(n)X \\"#
        }.joined(separator: "\n")
        let floatingCode = (1...7).map { "Float\($0)X" }.joined(separator: "\n")
        let tex = #"""
            \documentclass{article}
            \usepackage{longtable,multirow,listings}
            \begin{document}
            \begin{longtable}{ll}Island & Station\\\endhead
            \#(rows)
            \end{longtable}
            \begin{lstlisting}[float,caption={FloatingCode}]
            \#(floatingCode)
            \end{lstlisting}
            \begin{table}\centering\begin{tabular}{l}TabStart\\TabMiddle\\TabEnd\\\end{tabular}
            \caption{FixedTable}\end{table}
            \end{document}
            """#
        let settings = RenderSettings(layout: .a4Single, theme: article, preset: .init(id: "none", name: "None"))
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let pages = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        try #require(pages.count > 1)
        for n in 1...83 {
            let first = try #require(pages.first { $0.contains("A\(n)X") })
            #expect(first.contains("B\(n)X"))
        }
        let listing = try #require(pages.first { $0.contains("Float1X") })
        #expect(listing.contains("Float7X"))
        #expect(listing.contains("FloatingCode"))
        let table = try #require(pages.first { $0.contains("TabStart") })
        #expect(table.contains("TabEnd"))
        #expect(table.contains("FixedTable"))
    }

    @Test("行番号なしの長い色付きコメントは折り返しても各ソース行の先頭と末尾が同じ用紙に残る", .timeLimit(.minutes(1)))
    func unnumberedWrappedLines() async throws {
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        let rows = (1...60).map { "S\($0)X " + String(repeating: "風を記録。", count: 20) + " E\($0)X" }
        let source = "## 風の記録\n\n```swift\n/*\n" + rows.joined(separator: "\n") + "\n*/\n```"
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(source.utf8), format: .markdown), settings: settings
        ).logicalDocument
        try #require(pdf.pageCount > 1)
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        for n in 1...60 {
            let first = try #require(texts.firstIndex { $0.contains("S\(n)X") })
            #expect(texts[first].contains("E\(n)X"))
            #expect(texts.joined().ranges(of: "E\(n)X").count == 1)
        }
    }

    @Test("LaTeX の行番号付き listing はページ境界に実線を刷り、各コード行を一度だけ残す", .timeLimit(.minutes(1)))
    func latexListing() async throws {
        let article = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let theme = PrintTheme(
            id: article.id, name: article.name,
            css: article.css + "\npre { border-color: #ef0088 !important; outline-color: #ef0088 !important; }",
            formats: article.formats)
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        settings.options.latexMargins = .style
        let rows = (1...100).map { String(format: "L%03dX = %d", $0, $0) }.joined(separator: "\n")
        let tex = #"""
            \documentclass{article}\usepackage{listings}\begin{document}
            \section{Observations}
            \begin{lstlisting}[frame=single,numbers=left]
            \#(rows)
            \end{lstlisting}
            \clearpage End
            \end{document}
            """#
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        var all: [Int] = []
        var count = 0
        for index in 0..<pdf.pageCount {
            let page = try #require(pdf.page(at: index))
            let text = try #require(page.string)
            let numbers = (1...100).filter { text.contains(String(format: "L%03dX", $0)) }
            guard let first = numbers.first, let last = numbers.last else { continue }
            count += 1
            for n in numbers { #expect(text.ranges(of: String(format: "L%03dX", n)).count == 1) }
            if index > 0 { try assertNumber(first, beside: String(format: "L%03dX", first), on: page) }
            try assertRules(on: page, first: String(format: "L%03dX", first), last: String(format: "L%03dX", last))
            all += numbers
        }
        #expect(count >= 2)
        #expect(all == Array(1...100))
    }

    private func assertNumber(_ number: Int, beside token: String, on page: PDFPage) throws {
        let text = try #require(page.string) as NSString
        let source = try #require(page.selection(for: text.range(of: token))).bounds(for: page)
        let numberRange = text.range(of: "(?m)^[ \\t]*\(number)[ \\t]*$", options: .regularExpression)
        try #require(numberRange.location != NSNotFound)
        let gutter = try #require(page.selection(for: numberRange)).bounds(for: page)
        #expect(gutter.maxX < source.minX)
        #expect(abs(gutter.midY - source.midY) < 4)
    }

    private func assertRules(
        on page: PDFPage, first: String, last: String, measuresCodePadding: Bool = false
    ) throws {
        let box = page.bounds(for: .mediaBox)
        let width = Int(box.width * 2)
        let height = Int(box.height * 2)
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: 2, y: 2)
        page.draw(with: .mediaBox, to: context)
        defer { withExtendedLifetime(context) {} }
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let text = try #require(page.string) as NSString
        func textBounds(_ token: String) throws -> CGRect {
            let range = text.range(of: token)
            try #require(range.location != NSNotFound)
            return try #require(page.selection(for: range)).bounds(for: page)
        }
        func hasRule(_ rows: Range<Int>) -> Bool {
            for y in rows.clamped(to: 0..<height) {
                var run = 0
                for x in 0..<width {
                    let offset = (y * width + x) * 4
                    let red = Int(bytes[offset])
                    if red - Int(bytes[offset + 1]) > 48 && red - Int(bytes[offset + 2]) > 20 {
                        run += 1
                        if run > 60 { return true }
                    } else {
                        run = 0
                    }
                }
            }
            return false
        }
        let firstBounds = try textBounds(first)
        let lastBounds = try textBounds(last)
        if measuresCodePadding {
            // Check the Markdown code padding from the selectable line's edge. Its selection
            // height can change across PDFKit versions and is not part of the padding.
            let top = Int(((box.maxY - firstBounds.maxY) * 2).rounded(.up))
            let bottom = Int(((box.maxY - lastBounds.minY) * 2).rounded(.down))
            let clearance = 24  // 12 pt at the bitmap's 2 px/pt.
            #expect(hasRule((top - clearance)..<top), "上罫 \(first)")
            #expect(hasRule(bottom..<(bottom + clearance)), "下罫 \(last)")
        } else {
            let top = Int((box.maxY - firstBounds.midY) * 2)
            let bottom = Int((box.maxY - lastBounds.midY) * 2)
            #expect(hasRule((top - 36)..<top), "上罫 \(first)")
            #expect(hasRule((bottom + 1)..<(bottom + 37)), "下罫 \(last)")
        }
    }
}
