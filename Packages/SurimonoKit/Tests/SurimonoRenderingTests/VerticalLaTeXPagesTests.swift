import AppKit
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
struct VerticalLaTeXPagesTests {
    private func prepare(_ source: String, css: String = "") async throws -> PreparedRender {
        _ = NSApplication.shared
        let style = try #require(PrintThemeLibrary.load().first { $0.id == "tategaki" })
        let theme = PrintTheme(
            id: style.id, name: style.name, css: style.css + "\n" + css, formats: style.formats, flow: style.flow)
        let settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        return try await DocumentRenderer().prepare(
            DocumentSource(data: Data(source.utf8), format: .latex), settings: settings)
    }

    @Test("縦組みの tbook は章の頁の左上と偶数頁の右上にノンブル、偶数頁の左に章の柱、奇数頁の右に節の柱を刷る", .timeLimit(.minutes(1)))
    func bookHeads() async throws {
        let prepared = try await prepare(
            #"""
            \documentclass{tbook}
            \begin{document}
            \chapter{春}\section{庭}本文。
            \newpage
            \section{池}本文。
            \newpage
            \section{森}本文。
            \end{document}
            """#)
        try #require(prepared.logicalDocument.pageCount == 3)
        let first = try #require(prepared.viewFurniture[0]?.lines)
        let second = try #require(prepared.viewFurniture[1]?.lines)
        let third = try #require(prepared.viewFurniture[2]?.lines)
        #expect(first.top == ["1", "", ""] && first.bottom.allSatisfy(\.isEmpty))
        #expect(second.top[0].contains("春") && second.top[2] == "2")
        #expect(third.top[0] == "3" && third.top[2].contains("森"))
        // On the exported page the number stands above the grid, at its outer edge, inside the paper.
        let reading = try await ReadingPDFExporter.document(
            from: prepared.viewDocument, entries: [], title: "Sample", furniture: prepared.viewFurniture)
        for (index, label, outerLeft) in [(1, "2", false), (2, "3", true)] {
            let page = try #require(reading.page(at: index))
            let media = page.bounds(for: .mediaBox)
            let margins = try #require(prepared.viewFurniture[index]?.margins)
            let number = try #require(
                reading.findString(label).filter { $0.pages.first === page }.map { $0.bounds(for: page) }
                    .first { $0.minY >= media.height - margins.top })
            #expect(number.maxY <= media.height && number.minY - (media.height - margins.top) < 40)
            if outerLeft {
                #expect(abs(number.minX - margins.left) < 2)
            } else {
                #expect(abs(number.maxX - (media.width - margins.right)) < 2)
            }
        }
    }

    @Test("縦組みの tarticle は下の中央に、jlreq の縦組みは上の中央にノンブルを刷る", .timeLimit(.minutes(1)))
    func articleNumbers() async throws {
        let plain = try await prepare(#"\documentclass{tarticle}\begin{document}本文。\end{document}"#)
        #expect(plain.viewFurniture[0]?.lines.bottom == ["", "1", ""])
        let reading = try await ReadingPDFExporter.document(
            from: plain.viewDocument, entries: [], title: "Sample", furniture: plain.viewFurniture)
        let page = try #require(reading.page(at: 0))
        let margins = try #require(plain.viewFurniture[0]?.margins)
        let media = page.bounds(for: .mediaBox)
        let foot = try #require(reading.findString("1").first?.bounds(for: page))
        // Below the grid and centred under it.
        #expect(foot.maxY <= margins.bottom && foot.minY >= 0)
        #expect(abs(foot.midX - (margins.left + (media.width - margins.left - margins.right) / 2)) < 2)
        let jlreq = try await prepare(#"\documentclass[tate]{jlreq}\begin{document}本文。\end{document}"#)
        #expect(jlreq.viewFurniture[0]?.lines.top == ["", "1", ""])
    }

    @Test("縦組みの目次のページ番号は、2 桁を縦中横で刷り、横に倒さない", .timeLimit(.minutes(1)))
    func contentsNumbersAcrossTheLine() async throws {
        let prepared = try await prepare(
            #"""
            \documentclass{tarticle}
            \begin{document}
            \tableofcontents
            \newpage
            \setcounter{page}{47}
            \section{春}本文。
            \end{document}
            """#)
        let pdf = prepared.logicalDocument
        let contents = try #require(pdf.page(at: 0))
        let four = try #require(pdf.findString("4", withOptions: []).first { $0.pages.first == contents })
        let seven = try #require(pdf.findString("7", withOptions: []).first { $0.pages.first == contents })
        let (a, b) = (four.bounds(for: contents), seven.bounds(for: contents))
        // Across the line the digits sit side by side; turned sideways one would follow the other down the line.
        #expect(b.midX - a.midX > a.width * 0.5)
        #expect(abs(b.midY - a.midY) < a.height * 0.2)
    }

    @Test("縦組みの本の独立した扉は、表題の一式を紙面の左右の中ほどに置き、各行を行の中央にそろえる", .timeLimit(.minutes(1)))
    func titlePageCentred() async throws {
        let prepared = try await prepare(
            #"""
            \documentclass{tbook}
            \title{海辺の記録を読み継ぐための文書設計}\author{潮崎}\date{二〇二六年}
            \begin{document}
            \maketitle
            \chapter{春}本文。
            \end{document}
            """#)
        let pdf = prepared.logicalDocument
        let page = try #require(pdf.page(at: 0))
        let box = page.bounds(for: .mediaBox)
        func bounds(_ text: String) throws -> CGRect {
            try #require(pdf.findString(text, withOptions: []).first { $0.pages.first == page }).bounds(for: page)
        }
        let t = try bounds("海").union(try bounds("計"))
        let a = try bounds("潮").union(try bounds("崎"))
        // pTeX's titlepage: \vfil\vskip 60pt … \vfil across the columns, the center environment along each line.
        let middle = (t.maxX + a.minX) / 2
        #expect(abs(middle - box.midX) < box.width * 0.15, "title block at \(t), \(a)")
        #expect(abs(t.midY - box.midY) < box.height * 0.1)
        #expect(abs(a.midY - box.midY) < box.height * 0.1)
    }

    @Test("縦組みの本は表題と目次を別のページに置き、目次にページ番号を入れ、見出しのページを組版から知る", .timeLimit(.minutes(1)))
    func titleAndContents() async throws {
        let prepared = try await prepare(
            #"""
            \documentclass{tbook}
            \title{題}\author{著}
            \begin{document}
            \maketitle
            \tableofcontents
            \chapter{春}本文。
            \chapter{夏}本文。
            \end{document}
            """#)
        let pdf = prepared.logicalDocument
        try #require(pdf.pageCount == 4)
        #expect(pdf.page(at: 0)?.string?.contains("題") == true)
        let contents = try #require(pdf.page(at: 1)?.string)
        #expect(!contents.contains("題") && contents.contains("春"))
        #expect(!contents.contains("?"))
        let facts = try #require(prepared.facts)
        let pages = facts.headings.compactMap { $0.id.flatMap { facts.headingPages[$0] } }
        #expect(pages == [2, 3])
    }

    @Test("縦組みの見出しの最初の字が隣の行にもあっても、見出しのページを組版から知る", .timeLimit(.minutes(1)))
    func headingPageBesideTheSameCharacter() async throws {
        // Every heading and every line around it begins with the same character, so that the slack around a
        // heading's first glyph also holds that character of a neighbouring line.
        let sections = (1...24).map { n in
            "\\section{この節\(n)}\n" + (0..<3).map { _ in "この行は見出しの隣に並ぶ。" }.joined() + "\n\n"
        }.joined()
        let prepared = try await prepare("\\documentclass{tarticle}\n\\begin{document}\n\(sections)\\end{document}\n")
        let facts = try #require(prepared.facts)
        let missing = facts.headings.filter { $0.id.flatMap { facts.headingPages[$0] } == nil }.map(\.text)
        #expect(missing.isEmpty, "\(missing)")
    }

    @Test("縦組みの別行数式は行の方向に回して置き、幅の広い式が一つずつページを取らない", .timeLimit(.minutes(1)))
    func turnedFormulas() async throws {
        let long = (1...16).map { "a_{\($0)}" }.joined(separator: " + ")
        let prepared = try await prepare(
            #"""
            \documentclass{tarticle}
            \begin{document}
            前の文。
            \begin{equation} s = \#(long) \end{equation}
            \begin{equation} t = \#(long) \end{equation}
            \[ u = \#(long) \]
            後の文。
            \end{document}
            """#, css: ".surimono-vertical .math-display svg { color: #db009f; }")
        let pdf = prepared.logicalDocument
        #expect(pdf.pageCount == 1)
        let page = try #require(pdf.page(at: 0))
        let text = try #require(page.string).filter { !$0.isWhitespace }
        #expect(text.contains("前") && text.contains("後"))
        // Each number is printed once, and none for the unnumbered display.
        #expect(text.components(separatedBy: "(1)").count == 2 && text.components(separatedBy: "(2)").count == 2)
        #expect(!text.contains("(3)"))
        // The formulas' ink runs along the line and stays inside the grid.
        let ink = try #require(try PagePixels(page).bounds { r, g, b in r > g + 100 && b > g + 75 })
        let margins = try #require(prepared.viewFurniture[0]?.margins)
        let media = page.bounds(for: .mediaBox)
        #expect(ink.height > ink.width)
        #expect(ink.minX >= margins.left - 1 && ink.maxX <= media.width - margins.right + 1)
        #expect(ink.minY >= margins.top - 1 && ink.maxY <= media.height - margins.bottom + 1)
    }

    @Test("縦組みの tbook は \\frontmatter と \\mainmatter の直後が段落でもページを分け、前付と本文の番号を分ける", .timeLimit(.minutes(1)))
    func bookMatter() async throws {
        let prepared = try await prepare(
            #"""
            \documentclass{tbook}
            \begin{document}
            \frontmatter
            前付の本文。
            \mainmatter
            本文の冒頭。
            \backmatter
            後付の本文。
            \end{document}
            """#)
        let pdf = prepared.logicalDocument
        try #require(pdf.pageCount == 3)
        // Vertical pages read back one glyph at a time, so distinct characters identify the passages.
        let first = pdf.page(at: 0)?.string ?? ""
        let second = pdf.page(at: 1)?.string ?? ""
        #expect(first.contains("前") && !first.contains("冒"))
        #expect(second.contains("冒") && !second.contains("後") && pdf.page(at: 2)?.string?.contains("後") == true)
        #expect(prepared.viewFurniture[0]?.lines.top.first == "i")
        #expect(prepared.viewFurniture[1]?.lines.top.first == "1")
    }

    @Test("上下二段の縦組みで \\newpage は下段へ、\\clearpage と下段からの \\newpage は次のページへ送る", .timeLimit(.minutes(1)))
    func columnAndPageBreaks() async throws {
        func pages(_ body: String) async throws -> PDFDocument {
            try await prepare("\\documentclass[twocolumn]{tarticle}\\begin{document}\(body)\\end{document}")
                .logicalDocument
        }
        let column = try await pages("上段の本文。\\newpage 下段の本文。")
        #expect(column.pageCount == 1)
        #expect(column.page(at: 0)?.string?.contains("下") == true)
        #expect(try await pages("上段の本文。\\clearpage 次の本文。").pageCount == 2)
        let lower = try await pages("一の本文。\\newpage 二の本文。\\newpage 三の本文。")
        try #require(lower.pageCount == 2)
        #expect(lower.page(at: 1)?.string?.contains("三") == true && lower.page(at: 1)?.string?.contains("二") == false)
    }

    @Test("上下二段の縦組みで見出しの直後の \\newpage は見出しを上段に残し、本文を下段へ送る", .timeLimit(.minutes(1)))
    func headingBeforeColumnBreak() async throws {
        let prepared = try await prepare(
            #"\documentclass[twocolumn]{tarticle}\begin{document}\section{見出し}\newpage 下段の本文。\end{document}"#,
            css: ".surimono-vertical :is(h2,h3) { color: #ff0000; } .surimono-vertical p { color: #0000ff; }")
        let pdf = prepared.logicalDocument
        try #require(pdf.pageCount == 1)
        let page = try #require(pdf.page(at: 0))
        let pixels = try PagePixels(page)
        let heading = try #require(pixels.bounds { r, g, b in r > 200 && g < 80 && b < 80 })
        let body = try #require(pixels.bounds { r, g, b in b > 200 && r < 80 && g < 80 })
        let middle = page.bounds(for: .mediaBox).height / 2
        #expect(heading.maxY < middle && body.minY > middle)
    }

    @Test("縦組みでページ参照を書き込んで行が送られたら組み直し、番号を書いた原稿と同じページに段落を置く", .timeLimit(.minutes(1)))
    func referencesReflow() async throws {
        // Each reference grows from "?" to "1000" when filled, pushing the following lines across page cuts.
        func source(_ reference: String) -> String {
            let body = String(repeating: "本文", count: 20)
            let paragraphs = (1...60).map { "\(body)\(String(repeating: reference, count: 10))。M\($0)X" }
            return #"""
                \documentclass{tarticle}
                \begin{document}
                \setcounter{page}{1000}
                \section{始}\label{top}冒頭。

                \#(paragraphs.joined(separator: "\n\n"))
                \end{document}
                """#
        }
        func markers(_ pdf: PDFDocument) -> [[Int]] {
            (0..<pdf.pageCount).map { page in
                let text = (pdf.page(at: page)?.string ?? "").filter { !$0.isWhitespace }
                return (1...60).filter { text.contains("M\($0)X") }
            }
        }
        let referenced = try await prepare(source(#"\pageref{top}"#)).logicalDocument
        let written = try await prepare(source("1000")).logicalDocument
        try #require(written.pageCount > 1)
        #expect(referenced.pageCount == written.pageCount)
        #expect(markers(referenced) == markers(written))
        // Neither layout loses or repeats a paragraph.
        for pdf in [referenced, written] {
            let all = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }.joined().filter { !$0.isWhitespace }
            for index in 1...60 { #expect(all.components(separatedBy: "M\(index)X").count == 2, "M\(index)X") }
        }
        let text = (0..<referenced.pageCount).map { referenced.page(at: $0)?.string ?? "" }.joined()
        #expect(!text.contains("?"))
    }

    @Test("ページ参照の測り直しが上限に達したら、最後に切り直したページで番号を確かめ、合わなければ知らせる", .timeLimit(.minutes(1)))
    func referencePassLimit() async throws {
        let passes = VerticalPaginator.referencePasses
        VerticalPaginator.referencePasses = 1
        defer { VerticalPaginator.referencePasses = passes }
        // The one pass fills "?" with the end's page before its references push the end several pages later.
        let body = String(repeating: "本文", count: 20)
        let paragraphs = (1...60).map { _ in "\(body)\(String(repeating: #"\pageref{end}"#, count: 10))。" }
        let prepared = try await prepare(
            #"""
            \documentclass{tarticle}
            \begin{document}
            \setcounter{page}{1000}
            \#(paragraphs.joined(separator: "\n\n"))
            \section{終}\label{end}末尾。
            \end{document}
            """#)
        let pdf = prepared.logicalDocument
        #expect(prepared.issues.contains { $0.kind == PrintIssue.unresolvedLaTeXPages.kind })
        // The furniture follows the final cuts: one number for each printed page, from the declared start.
        for index in 0..<pdf.pageCount {
            #expect(prepared.viewFurniture[index]?.lines.bottom == ["", "\(1000 + index)", ""])
        }
    }

    @Test("回して置いた別行数式の右クリックの範囲は、紙の上の式の位置に重なる", .timeLimit(.minutes(1)))
    func turnedFormulaIndex() async throws {
        let prepared = try await prepare(
            #"\documentclass{tarticle}\begin{document}前の文。\[ a + b + c + d + e + f = 7 \]後の文。\end{document}"#,
            css: ".surimono-vertical .math-display svg { color: #db009f; }")
        let index = try #require(prepared.formulaIndex)
        let entries = try await index.resolve()
        let entry = try #require(entries.first { $0.formulaSource?.contains("= 7") == true })
        let page = try #require(prepared.viewDocument.page(at: entry.pageIndex))
        let ink = try #require(try PagePixels(page).bounds { r, g, b in r > g + 100 && b > g + 75 })
        let height = page.bounds(for: .mediaBox).height
        let center = CGPoint(x: ink.midX, y: height - ink.midY)
        #expect(entry.rect.contains(center))
        // The area runs along the line like the formula, not across it.
        #expect(entry.rect.height > entry.rect.width)
    }

    @Test("同じ要素に続けて入れたページの命令は、それぞれ隣の文字の位置で効く", .timeLimit(.minutes(1)))
    func adjacentPageCommands() async throws {
        let leading = try await prepare(
            #"""
            \documentclass{tarticle}
            \begin{document}
            \pagenumbering{roman}\setcounter{page}{4}
            前の本文。
            \clearpage
            後の本文。
            \end{document}
            """#)
        try #require(leading.logicalDocument.pageCount == 2)
        #expect(leading.viewFurniture[0]?.lines.bottom == ["", "iv", ""])
        #expect(leading.viewFurniture[1]?.lines.bottom == ["", "v", ""])
        let title = try await prepare(
            #"""
            \documentclass{tarticle}
            \title{題}\author{著}
            \begin{document}
            \maketitle\thispagestyle{empty}\setcounter{page}{4}\clearpage
            本文。
            \end{document}
            """#)
        try #require(title.logicalDocument.pageCount == 2)
        #expect(title.viewFurniture[0]?.lines.bottom.allSatisfy(\.isEmpty) != false)
        #expect(title.viewFurniture[1]?.lines.bottom == ["", "5", ""])
    }

    @Test("段落の途中のページの命令は、その段落の文字の位置で効く", .timeLimit(.minutes(1)))
    func inlinePageCommand() async throws {
        let body = String(repeating: "本文を続けて書く。", count: 300)
        let prepared = try await prepare(
            #"""
            \documentclass{tarticle}
            \begin{document}
            \#(body)\setcounter{page}{20}\#(body)
            \end{document}
            """#)
        let count = prepared.logicalDocument.pageCount
        try #require(count >= 2)
        // The command sits after the first half, past the first page; the page that holds it becomes 20.
        let numbers = (0..<count).map { prepared.viewFurniture[$0]?.lines.bottom[1] ?? "" }
        #expect(numbers.contains("20") && numbers.first == "1")
    }

    @Test("太字の中のページの命令は、太字が何ページ続いても命令の隣の文字があるページに効く", .timeLimit(.minutes(1)))
    func pageCommandInBold() async throws {
        let before = String(repeating: "前の本文を書く。", count: 300)
        let bold = String(repeating: "太字の本文を書く。", count: 300)
        let prepared = try await prepare(
            #"""
            \documentclass{tarticle}
            \begin{document}
            \#(before)\textbf{\setcounter{page}{20}鶴\#(bold)}
            \end{document}
            """#)
        let pdf = prepared.logicalDocument
        // The glyph right after the command identifies its page; that page takes the new number.
        let page = try #require((0..<pdf.pageCount).first { pdf.page(at: $0)?.string?.contains("鶴") == true })
        try #require(page > 0 && page < pdf.pageCount - 1)
        #expect(prepared.viewFurniture[page]?.lines.bottom == ["", "20", ""])
        #expect(prepared.viewFurniture[page - 1]?.lines.bottom == ["", "\(page)", ""])
    }

    struct CommandPlace: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        /// A glyph next to the command; the page that shows it takes the command.
        let marker: Character
        let foot: [String]
        var testDescription: String { name }
    }

    nonisolated static let filler = String(repeating: "本文を書く。", count: 300)
    nonisolated static let commandPlaces: [CommandPlace] = [
        .init(name: "段落の先頭", body: "\(filler)\n\n\\setcounter{page}{20}鶴\(filler)", marker: "鶴", foot: ["", "20", ""]),
        .init(name: "段落の中ほど", body: "\(filler)\\setcounter{page}{20}鶴\(filler)", marker: "鶴", foot: ["", "20", ""]),
        .init(name: "段落の末尾", body: "\(filler)亀\\setcounter{page}{20}\n\n\(filler)", marker: "亀", foot: ["", "20", ""]),
        .init(
            name: "太字の先頭", body: "\(filler)\\textbf{\\setcounter{page}{20}鶴\(filler)}", marker: "鶴",
            foot: ["", "20", ""]),
        .init(
            name: "隣り合う二つの命令", body: "\(filler)\\pagenumbering{roman}\\setcounter{page}{20}鶴\(filler)",
            marker: "鶴", foot: ["", "xx", ""]),
        .init(name: "文書の末尾", body: "\(filler)亀\\setcounter{page}{20}", marker: "亀", foot: ["", "20", ""]),
        .init(
            name: "段落の末尾の thispagestyle と clearpage",
            body: "\(filler)亀\\thispagestyle{empty}\\clearpage\n\(filler)", marker: "亀", foot: ["", "", ""]),
    ]

    @Test("縦組みのページの命令は、命令を含む段落の隣の文字があるページに効く", .timeLimit(.minutes(1)), arguments: commandPlaces)
    func commandPlace(_ place: CommandPlace) async throws {
        let prepared = try await prepare(
            "\\documentclass{tarticle}\\begin{document}\(place.body)\\end{document}")
        let pdf = prepared.logicalDocument
        let page = try #require(
            (0..<pdf.pageCount).first { pdf.page(at: $0)?.string?.contains(place.marker) == true })
        try #require(page > 0)
        #expect(prepared.viewFurniture[page]?.lines.bottom ?? ["", "", ""] == place.foot)
        // The page before keeps the running number.
        #expect(prepared.viewFurniture[page - 1]?.lines.bottom == ["", "\(page)", ""])
    }

    @Test("短い原稿でも段落の中・末尾のページの命令は、その段落のページに効く", .timeLimit(.minutes(1)))
    func shortCommandPlaces() async throws {
        func feet(_ body: String) async throws -> [[String]] {
            let prepared = try await prepare("\\documentclass{tarticle}\\begin{document}\(body)\\end{document}")
            return (0..<prepared.logicalDocument.pageCount).map { prepared.viewFurniture[$0]?.lines.bottom ?? [] }
        }
        #expect(try await feet(#"前の本文。\setcounter{page}{20}鶴が飛ぶ。"#) == [["", "20", ""]])
        #expect(try await feet(#"本文の末尾。\setcounter{page}{20}"#) == [["", "20", ""]])
        // The empty style belongs to the page of the paragraph it ends; the next page has the following number.
        #expect(try await feet(#"前の本文。\thispagestyle{empty}\clearpage 次の本文。"#) == [[], ["", "2", ""]])
    }
}
