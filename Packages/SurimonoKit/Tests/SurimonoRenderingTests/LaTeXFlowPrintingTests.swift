import AppKit
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing
import WebKit

@testable import SurimonoRendering

@MainActor
struct LaTeXFlowPrintingTests {
    @Test(
        "既定の book の後付は白ページを挟んで右ページから、openany では次のページから始まる",
        .timeLimit(.minutes(1)), arguments: [("", 2), ("[openany]", 1)])
    func bookBackMatterPage(_ options: String, _ page: Int) async throws {
        let tex =
            "\\documentclass\(options){book}\n\\begin{document}\n\\mainmatter\n\\chapter{Bench}Body text.\n"
            + "\\backmatter\nClosing note of the back matter.\n\\end{document}\n"
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        #expect(texts.firstIndex { $0.contains("Body text") } == 0)
        #expect(texts.firstIndex { $0.contains("Closing note") } == page)
    }

    @Test(
        "ctexbook の前付・本文章・後付が実 TeX と同じページから始まる",
        .timeLimit(.minutes(1)),
        arguments: [
            ("", [0, 2, 4, 6]), ("[openany]", [0, 2, 3, 4]), ("[oneside]", [0, 1, 2, 3]),
        ])
    func ctexBookMatterPages(_ options: String, _ pages: [Int]) async throws {
        let tex = #"""
            \documentclass\#(options){ctexbook}
            \begin{document}
            \frontmatter
            \chapter{Preface}AlphaPreface
            \mainmatter
            \chapter{Bench}BravoBench
            \chapter{Next}CharlieNext
            \backmatter
            DeltaClosing
            \end{document}
            """#
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        let markers = ["AlphaPreface", "BravoBench", "CharlieNext", "DeltaClosing"]
        #expect(markers.map { marker in texts.firstIndex { $0.contains(marker) } } == pages.map(Optional.some))
        #expect(pdf.pageCount == (pages.last ?? 0) + 1)
    }

    /// The folio printed on each page of a prepared document, or nil when the page has none.
    private func folios(_ tex: String) async throws -> [String?] {
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        let prepared = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
        return (0..<prepared.logicalDocument.pageCount).map { index in
            guard let lines = prepared.viewFurniture[index]?.lines else { return nil }
            let text = (lines.top + lines.bottom).filter { !$0.isEmpty }.joined(separator: " ")
            return text.isEmpty ? nil : text
        }
    }

    @Test("両面の ctexbook の前付は表題ページと挿んだ白ページも数え、白ページにもノンブルを刷る", .timeLimit(.minutes(1)))
    func ctexBookFrontMatterFolios() async throws {
        // xelatex with CTeX (TeX Live 2026): the title is i, the blank behind it ii, the contents iii and the
        // preface v; book.cls's \cleardoublepage leaves the blanks in the current style.
        let found = try await folios(
            #"""
            \documentclass{ctexbook}
            \title{Bench}\author{Writer}
            \begin{document}
            \frontmatter
            \maketitle
            \tableofcontents
            \chapter*{About}AboutText
            \mainmatter
            \chapter{Bench}BravoBench
            \end{document}
            """#)
        #expect(Array(found.prefix(6)) == [nil, "ii", "iii", "iv", "v", "vi"], "\(found)")
    }

    @Test(
        "白ページのノンブルは、白ページを挿んだ命令で決まる",
        .timeLimit(.minutes(1)),
        arguments: [
            // CTeX's \@endpart puts an empty page behind the part page with openright.
            ("", nil as String?),
            // With openany it inserts none; \mainmatter's \cleardoublepage does, in the current (plain) style.
            ("[openany]", "2"),
        ])
    func blankPageFollowsTheCommandThatInsertedIt(_ options: String, _ folio: String?) async throws {
        let found = try await folios(
            #"""
            \documentclass\#(options){ctexbook}
            \begin{document}
            \part{One}
            \mainmatter
            \chapter{Bench}BravoBench
            \end{document}
            """#)
        #expect(found.count >= 3)
        #expect(found.dropFirst().first == .some(folio), "\(found)")
    }

    @Test(
        "本文の途中で \\setcounter{page} を変えると、次の章の右起こしはそのノンブルの奇偶で決まる",
        .timeLimit(.minutes(1)),
        arguments: [
            // Page 1 shows 2, so the next chapter opens on folio 3 right after it, with no blank.
            (#"\chapter{First}AlphaFirst\par\setcounter{page}{2}\chapter{Second}BravoSecond"#, [0, 1]),
            // Page 1 shows 2 and the chapter runs on to folio 3, so the next one waits for folio 5 behind a blank.
            (#"\chapter{First}AlphaFirst\par\setcounter{page}{2}\newpage CarryOn\chapter{Second}BravoSecond"#, [0, 3]),
            // Set after the page ends, the number is the next page's: folio 1 is odd, so no blank.
            (#"\chapter{First}AlphaFirst\par\newpage\setcounter{page}{1}\chapter{Second}BravoSecond"#, [0, 1]),
            // \pagenumbering resets the page in hand to 1 after the 2 set before it: the next one is even.
            (
                #"\chapter{First}AlphaFirst\setcounter{page}{2}\pagenumbering{arabic}\par\chapter{Second}BravoSecond"#,
                [0, 2]
            ),
        ])
    func pageCounterBeforeChapterOpening(_ body: String, _ pages: [Int]) async throws {
        let tex = "\\documentclass{ctexbook}\n\\begin{document}\n" + body + "\n\\end{document}\n"
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        let found = ["AlphaFirst", "BravoSecond"].map { marker in texts.firstIndex { $0.contains(marker) } }
        #expect(found == pages.map(Optional.some), "\(texts)")
    }

    /// Pages read from pdflatex (scrbook) and xelatex (ctexbook, CTeX in TeX Live 2026) for the same sources: where each chapter starts, and how many pages.
    /// book.cls is left out: Surimono does not open its chapters on a right-hand page (a choice older than this test).
    nonisolated static let teXOpenings: [(String, String, [Int], Int)] = [
        (
            "{scrbook}", #"\chapter{First}AlphaFirst\chapter{Second}BravoSecond\chapter{Third}CharlieThird"#,
            [0, 2, 4], 5
        ),
        (
            "{scrbook}",
            #"\chapter{First}AlphaFirst\par\setcounter{page}{2}\chapter{Second}BravoSecond\chapter{Third}CharlieThird"#,
            [0, 1, 3], 4
        ),
        (
            "{scrbook}",
            #"\chapter{First}AlphaFirst\par\newpage\setcounter{page}{1}\chapter{Second}BravoSecond\chapter{Third}CharlieThird"#,
            [0, 1, 3], 4
        ),
        (
            "{scrbook}",
            #"\chapter{First}AlphaFirst\setcounter{page}{2}\pagenumbering{arabic}\par\chapter{Second}BravoSecond\chapter{Third}CharlieThird"#,
            [0, 2, 4], 5
        ),
        (
            "{scrbook}",
            #"\chapter{First}AlphaFirst\par\setcounter{page}{4}\newpage More\chapter{Second}BravoSecond\chapter{Third}CharlieThird"#,
            [0, 3, 5], 6
        ),
        (
            "{ctexbook}", #"\chapter{First}AlphaMark\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 2, 4], 5
        ),
        (
            "[openany]{ctexbook}", #"\chapter{First}AlphaMark\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 1, 2], 3
        ),
        (
            "[oneside]{ctexbook}", #"\chapter{First}AlphaMark\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 1, 2], 3
        ),
        (
            "{ctexbook}",
            #"\frontmatter\chapter{Preface}AlphaMark\mainmatter\chapter{Bench}BravoMark\chapter{Next}CharlieMark\backmatter DeltaMark"#,
            [0, 2, 4, 6], 7
        ),
        (
            "[openany]{ctexbook}",
            #"\frontmatter\chapter{Preface}AlphaMark\mainmatter\chapter{Bench}BravoMark\chapter{Next}CharlieMark\backmatter DeltaMark"#,
            [0, 2, 3, 4], 5
        ),
        (
            "[oneside]{ctexbook}",
            #"\frontmatter\chapter{Preface}AlphaMark\mainmatter\chapter{Bench}BravoMark\chapter{Next}CharlieMark\backmatter DeltaMark"#,
            [0, 1, 2, 3], 4
        ),
        (
            "{ctexbook}",
            #"\frontmatter\chapter{Preface}AlphaMark\newpage More\mainmatter\chapter{Bench}BravoMark\chapter{Next}CharlieMark\backmatter DeltaMark"#,
            [0, 2, 4, 6], 7
        ),
        (
            "{ctexbook}",
            #"\chapter{First}AlphaMark\par\setcounter{page}{2}\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 1, 3], 4
        ),
        (
            "{ctexbook}",
            #"\chapter{First}AlphaMark\par\newpage\setcounter{page}{1}\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 1, 3], 4
        ),
        (
            "{ctexbook}",
            #"\chapter{First}AlphaMark\setcounter{page}{2}\pagenumbering{arabic}\par\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 2, 4], 5
        ),
        (
            "{ctexbook}",
            #"\chapter{First}AlphaMark\par\setcounter{page}{4}\newpage More\chapter{Second}BravoMark\chapter{Third}CharlieMark"#,
            [0, 3, 5], 6
        ),
        (
            "[openany]{ctexbook}",
            #"\chapter{First}AlphaMark\par\setcounter{page}{2}\newpage More\chapter{Second}BravoMark\backmatter CharlieMark"#,
            [0, 2, 3], 4
        ),
    ]

    @Test(
        "右起こしのクラスの章の開始ページと白紙は、ノンブルの指定の有無によらず実 TeX と同じ",
        .timeLimit(.minutes(1)),
        arguments: teXOpenings)
    func rightOpeningMatchesTeX(_ documentClass: String, _ body: String, _ pages: [Int], _ count: Int) async throws {
        let tex = "\\documentclass" + documentClass + "\n\\begin{document}\n" + body + "\n\\end{document}\n"
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        let markers = [
            "AlphaFirst", "BravoSecond", "CharlieThird", "AlphaMark", "BravoMark", "CharlieMark", "DeltaMark",
        ]
        .filter { body.contains($0) }
        let found = markers.map { marker in texts.firstIndex { $0.contains(marker) } }
        #expect(found == pages.map(Optional.some))
        #expect(pdf.pageCount == count)
    }

    @Test("2 段組の目次の項目は、右の段の節も組んだページで見つかる", .timeLimit(.minutes(1)))
    func twoColumnOutlineFindsEveryHeading() async throws {
        let paragraph = String(
            repeating: "The folded strip keeps the rail level while the glue sets overnight. ", count: 9)
        let sections = (1...8).map { "\\section{Stage \($0) of the bench}\n\(paragraph)\n" }.joined()
        let tex =
            "\\documentclass[twocolumn]{article}\n\\title{Bench notes}\\author{Fold Desk}\n"
            + "\\begin{document}\n\\maketitle\n" + sections + "\\end{document}\n"
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        let prepared = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
        let pdf = prepared.logicalDocument
        let facts = try #require(prepared.facts)
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        let entries = facts.outlineEntries(inPageTexts: texts)
        let stages = entries.filter { $0.title.contains("Stage") }
        #expect(stages.count == 8)
        for entry in stages {
            let page = try #require(entry.pageIndex, "\(entry.title)")
            // The heading is on the page the outline names.
            #expect(
                pdf.page(at: page)?.string?.contains(entry.title.drop { !$0.isLetter }) == true,
                "\(entry.title) on \(page)")
        }
    }

    private func composedOutline(_ tex: String, adjust: (inout RenderSettings) -> Void = { _ in }) async throws -> (
        entries: [OutlineEntry], facts: DocumentFacts
    ) {
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        adjust(&settings)
        settings.applyLaTeXPage(info)
        let prepared = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
        let facts = try #require(prepared.facts)
        let pdf = prepared.logicalDocument
        return (facts.outlineEntries(inPageTexts: (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }), facts)
    }

    @Test("2 段組は見出しが組まれた段を読む画面に渡す", .timeLimit(.minutes(1)))
    func twoColumnOutlineUsesComposedPosition() async throws {
        // In standard two-column LaTeX a \newpage in the left column moves on to the right one.
        let (entries, facts) = try await composedOutline(
            #"""
            \documentclass[twocolumn]{article}
            \begin{document}
            \section{Left chapter}
            A short note on the rail.
            \newpage
            \section{Right chapter}
            A second note on the gauge.
            \end{document}
            """#)
        let left = try #require(entries.first { $0.title.contains("Left chapter") })
        let right = try #require(entries.first { $0.title.contains("Right chapter") })
        #expect(left.pageIndex == 0 && right.pageIndex == 0)
        let regions = try #require(facts.pageRegions[0])
        let leftBlock = try #require(left.region)
        let rightBlock = try #require(right.region)
        #expect(leftBlock < rightBlock)
        #expect(regions[rightBlock].left > regions[leftBlock].right)
        let fraction = try #require(right.topFraction)
        #expect((0..<0.33).contains(fraction))
        // Both columns end high on the page: opening it, the reader is in the left one.
        let pageFit = ReadingSpot(page: 0, fraction: 1.0 / 3)
        let chosen = DocumentOutline.currentChapter(in: entries, at: pageFit, tops: [:], regions: regions)
        #expect(
            chosen.map { entries[$0].title.contains("Left chapter") } == true,
            "\(regions) \(entries.map { ($0.title, $0.region, $0.topFraction) })")
    }

    @Test("右ページ起こしで白紙が入っても、段の枠は見出しと同じ仕上げ後のページに付く", .timeLimit(.minutes(1)))
    func columnRegionsFollowFinishedPages() async throws {
        let filler = String(repeating: "A line of text that fills the columns of the page. ", count: 60)
        let body = ["One", "Two", "Three"].map { "\\section{\($0)}\n" + filler }.joined(separator: "\n")
        let tex = "\\documentclass[twocolumn]{article}\n\\begin{document}\n" + body + "\n\\end{document}\n"
        let (entries, facts) = try await composedOutline(tex) { settings in
            settings.layout = .a4Duplex
            settings.finish.breaks.h1 = .rightPage
            settings.finish.breaks.h2 = .rightPage
        }
        let pages = try ["One", "Two", "Three"].map { title in
            try #require(entries.first { $0.title.contains(title) }?.pageIndex)
        }
        #expect(pages == [0, 2, 4], "\(pages)")
        #expect(Set(facts.pageRegions.keys).isSuperset(of: pages))
        #expect(facts.pageRegions[1] == nil && facts.pageRegions[3] == nil)
        for entry in entries where entry.region != nil {
            let page = try #require(entry.pageIndex)
            #expect(facts.pageRegions[page]?.indices.contains(entry.region ?? -1) == true, "\(entry.title)")
        }
    }

    @Test("全幅・2 段・全幅が 1 ページに並ぶと、右段を読んでいる間は段の後の全幅の見出しを選ばない", .timeLimit(.minutes(1)))
    func columnsBetweenFullWidthRuns() async throws {
        let (entries, facts) = try await composedOutline(
            #"""
            \documentclass{article}
            \usepackage{multicol}
            \begin{document}
            \section{Opening}
            A short opening.
            \begin{multicols}{2}
            \section{Left part}
            A note in the first column.
            \columnbreak
            \section{Right part}
            A note in the second column.
            \end{multicols}
            \section{After}
            A closing paragraph across the page.
            \end{document}
            """#)
        let regions = try #require(facts.pageRegions[0])
        let titles = ["Opening", "Left part", "Right part", "After"]
        let found = try titles.map { title in try #require(entries.firstIndex { $0.title.contains(title) }) }
        #expect(found.allSatisfy { entries[$0].pageIndex == 0 })
        let blocks = try found.map { try #require(entries[$0].region) }
        #expect(blocks == blocks.sorted() && Set(blocks).count == 4)
        // Reading the first column, its heading is the chapter: the second column's heading higher up is not yet.
        let first = regions[blocks[1]]
        let left = ReadingSpot(page: 0, fraction: first.bottom - 0.002, x: (first.left + first.right) / 2)
        #expect(DocumentOutline.currentChapter(in: entries, at: left, tops: [:], regions: regions) == found[1])
        // Reading the second column, the full-width heading below the columns has not started however high it is.
        let column = regions[blocks[2]]
        let rightTop = try #require(entries[found[2]].topFraction)
        let inside = ReadingSpot(
            page: 0, fraction: min(column.bottom, rightTop + 0.01), x: (column.left + column.right) / 2)
        #expect(DocumentOutline.currentChapter(in: entries, at: inside, tops: [:], regions: regions) == found[2])
        let afterTop = try #require(entries[found[3]].topFraction)
        let past = ReadingSpot(page: 0, fraction: afterTop + 0.01, x: 0.5)
        #expect(DocumentOutline.currentChapter(in: entries, at: past, tops: [:], regions: regions) == found[3])
    }

    @Test("議事録の小型大文字を刷った PDF から原稿の綴りで検索できる", .timeLimit(.minutes(1)))
    func proceedingsSmallCapSearch() async throws {
        let tex = #"""
            \documentclass{amsproc}\title{Fold stops}\author{Fold Desk}
            \address{Paper Workshop}\thanks{The fold bench supplied the trial strips.}
            \begin{document}\begin{abstract}Gauge spacing.\end{abstract}\maketitle
            \begin{figure}[h]\rule{12mm}{2mm}\caption{Edge}\end{figure}
            \begin{table}[h]\caption{Gap}\begin{tabular}{c}3\end{tabular}\end{table}
            \end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        for word in ["Abstract", "Figure", "Table", "Paper Workshop"] {
            #expect(pdf.findString(word, withOptions: []).count == 1)
        }

        let page = try #require(pdf.page(at: 0))
        let thanks = try #require(pdf.findString("The fold bench supplied the trial strips.", withOptions: []).first)
        // CMR8 gives this note a 147.65 PDF-point advance in the proceedings reference.
        #expect(abs(thanks.bounds(for: page).width - 147.65) < 2)
    }

    @Test("前付の次の左ページを白紙にして本文章の右下を一に戻す", .timeLimit(.minutes(1)))
    func matterOpeningAndFolio() async throws {
        let tex = #"""
            \documentclass{scrbook}\begin{document}
            \frontmatter\chapter{Preface}Fold the gauge.
            \mainmatter\chapter{Bench}Set the stop.\newpage Check again.
            \backmatter\addchap{Register}Store the card.\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-report" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexFurniture = .style
        let output = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
        #expect(output.logicalDocument.pageCount == 5)
        #expect(output.viewFurniture[0]?.lines.bottom == ["", "", "i"])
        let blank = try #require(output.logicalDocument.page(at: 1))
        #expect((blank.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(output.viewFurniture[1]?.lines.isEmpty ?? true)
        #expect(output.viewFurniture[2]?.lines.bottom == ["", "", "1"])
        #expect(output.viewFurniture[3]?.lines.top == ["1\u{2002}Bench", "", ""])
        #expect(output.viewFurniture[4]?.lines.bottom == ["", "", "3"])
    }

    @Test("\\clearpage の後の \\setcounter{page} で付けた番号から、次の章の右ページ起こしを決める", .timeLimit(.minutes(1)))
    func setPageCounterDecidesOpening() async throws {
        let tex = #"""
            \documentclass{scrbook}\begin{document}
            \mainmatter\chapter{Bench}Set the stop.\clearpage\setcounter{page}{3}Check again.
            \chapter{Next}Final card.\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-report" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let texts = (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        // Page 3 is followed by page 4, a verso: the chapter opens after a blank page, on page 5.
        #expect(texts.firstIndex { $0.contains("Check again") } == 1)
        #expect(texts.firstIndex { $0.contains("Final card") } == 3, "\(texts)")
    }

    @Test("標準書籍の部扉と章扉は組版領域を基準にして番号と題を置く", .timeLimit(.minutes(1)))
    func bookOpeningPositions() async throws {
        let tex =
            #"\documentclass[openany]{book}\begin{document}\part{Upper valley}\chapter{Spillway}Water.\end{document}"#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-report" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        #expect(pdf.pageCount == 2)
        func top(_ text: String, page: Int) throws -> CGFloat {
            let p = try #require(pdf.page(at: page))
            return try #require(pdf.findString(text).first).bounds(for: p).maxY
        }
        // Corpus 003 uses the same text block on both sheets, so the stock offset cancels.
        let part = try top("Part I", page: 0)
        let chapter = try top("Chapter 1", page: 1)
        #expect(abs(chapter - part - 103) < 6)
        #expect(abs(try chapter - top("Spillway", page: 1) - 47) < 3)
    }

    @Test("欧文文献の斜体は項目の送りを広げず、ページ下の二つの脚注は小さな送りで並ぶ", .timeLimit(.minutes(1)))
    func bibliographyAndFootnotePitch() async throws {
        let tex = #"""
            \documentclass{article}\begin{document}Notes\footnote[7]{ALPHANOTE} and more\footnote[8]{BETANOTE}.
            \begin{thebibliography}{9}\bibitem{a}ALPHABOOK, \emph{Italic}.
            \bibitem{b}BETABOOK, \emph{Second}.\end{thebibliography}\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let page = try #require(pdf.page(at: 0))
        func top(_ text: String) throws -> CGFloat {
            let hit = pdf.findString(text).first { $0.pages.first == page }
            return try #require(hit, "1ページ目に「\(text)」が見つかりません").bounds(for: page).maxY
        }
        let bookPitch = try top("ALPHABOOK") - top("BETABOOK")
        let first = try top("ALPHANOTE")
        let second = try top("BETANOTE")
        #expect(abs(bookPitch - 19.92) < 0.7)
        #expect(abs(first - second - 9.46) < 0.6)
        func rise(_ number: String, at note: CGFloat) throws -> CGFloat {
            let marks = pdf.findString(number).map { $0.bounds(for: page) }.filter { abs($0.maxY - note) < 8 }
            #expect(marks.count == 1, "脚注本文に対応する番号「\(number)」を1つ印刷する")
            return try #require(marks.first, "脚注番号「\(number)」が見つかりません").maxY - note
        }
        let firstRise = try rise("7", at: first)
        let secondRise = try rise("8", at: second)
        #expect(firstRise > 0 && secondRise > 0)
        #expect(abs(firstRise - secondRise) < 0.5)
    }

    @Test("和文記事の目次と次頁の無番号節で見出しの高さがそろう", .timeLimit(.minutes(1)))
    func japaneseContentsOpening() async throws {
        let tex = #"""
            \documentclass[a4paper,11pt]{ltjsarticle}\usepackage[margin=25mm]{geometry}
            \begin{document}\tableofcontents\clearpage\section*{目次}\section{観察}本文。\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-plain-ja" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let titles = pdf.findString("目次")
        #expect(titles.count == 2)
        let tops = titles.compactMap { title in title.pages.first.map { title.bounds(for: $0).maxY } }
        #expect(tops.count == 2)
        if let first = tops.first, let last = tops.last { #expect(abs(first - last) < 2) }
    }

    @Test("和文目次の黒い点は最終行の番号と同じ基準線に並び番号箱の手前で一周期ずつ終わる", .timeLimit(.minutes(1)), arguments: [false, true])
    func printedJapaneseLeader(report: Bool) async throws {
        let heading = report ? "朝の採光" : "折り目の位置"
        let tex =
            report
            ? #"""
            \documentclass[10pt,oneside,a4paper]{ltjsreport}\linespread{1.15}
            \begin{document}\tableofcontents\chapter{実験}\section{朝の採光}本文。\end{document}
            """#
            : #"""
            \documentclass[11pt,a4paper]{ltjsarticle}\usepackage[margin=25mm]{geometry}
            \begin{document}\tableofcontents\clearpage\appendix\section{実験}\subsection{折り目の位置}本文。\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-plain-ja" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let (pdf, route) = try await renderContents(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
        let page = try #require(pdf.page(at: 0))
        let body = try #require(pdf.findString(heading).compactMap { $0.pages.first }.first { $0 !== page })
        #expect(
            page.annotations.contains { (($0.action as? PDFActionGoTo)?.destination ?? $0.destination)?.page === body })
        let title = try #require(pdf.findString(heading).first { $0.pages.first == page }).bounds(for: page)
        try checkLeader(
            page, title: title, startX: title.maxX + 1, count: report ? 45 : nil,
            diameter: report ? 7...10 : 8...11, pitch: report ? 7.75 : 8.49, lastDistance: report ? 18.78 : 22.14,
            route: route)
    }

    @Test("伝統的和文書籍と KOMA の目次は本文幅を基準に黒い丸を並べ番号箱の手前で止める", .timeLimit(.minutes(1)), arguments: [false, true])
    func bookContentsLeader(koma: Bool) async throws {
        let corpus = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            .appendingPathComponent("Snapshots/corpus/latex")
        let file = corpus.appendingPathComponent(koma ? "109-scrbook-parts/main.tex" : "112-ltjbook-chapters/main.tex")
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == (koma ? "latex-report" : "latex-plain-ja") })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let (pdf, route) = try await renderContents(
            DocumentSource(data: try Data(contentsOf: file), format: .latex), settings: settings)
        let page = try #require(pdf.page(at: 2))
        if !koma {
            // PDFKit can infer different horizontal spacing between the Japanese label and its numeral.
            // Use the opener's spelling for both searches: a reader must be able to find both occurrences.
            let opener = try #require(pdf.page(at: 4))
            let text = try #require(opener.string)
            let range = try #require(
                text.range(of: #"第\h*1\h*章"#, options: .regularExpression),
                "\(route) p5 \(text.prefix(180).debugDescription)")
            let label = String(text[range])
            for target in [page, opener] {
                let bounds = try RenderingFixtures.searchBounds(label, on: target, in: pdf, stage: "chapter")
                #expect(target.bounds(for: .cropBox).contains(bounds))
            }
        }
        let chapter = try #require(pdf.findString(koma ? "The sliding strip" : "基壇").first { $0.pages.first == page })
        let bounds = chapter.bounds(for: page)
        let crop = try grayCrop(
            page, origin: CGPoint(x: 250, y: bounds.minY), width: 600, height: Int(bounds.height * 6), scale: 6)
        let pixels = try #require(crop.data).assumingMemoryBound(to: UInt8.self)
        #expect((0..<(crop.bytesPerRow * crop.height)).allSatisfy { pixels[$0] > 200 })
        // The KOMA dot centred at x = 250.42 pt crosses x = 250. Start in the gap to measure its full diameter.
        let titles = koma ? ["Cutting the slot", "Checking the edge"] : ["台の角", "台紙の裏"]
        let rows = try titles.map { text in
            try #require(pdf.findString(text).first { $0.pages.first == page }).bounds(for: page)
        }
        // PDFKit's two text boxes can overlap (16.2 pt boxes on a 13.6 pt pitch in specimen 109).
        // The neighbouring digit must not contribute ink to this row's baseline.
        let divider = (rows[0].midY + rows[1].midY) / 2
        let paper = page.bounds(for: .mediaBox)
        let rises = try rows.enumerated().map { index, title in
            try checkLeader(
                page, title: title, startX: koma ? 247 : 223, count: 25,
                diameter: koma ? 8...11 : 7...10, pitch: koma ? 8.49 : 7.75, lastDistance: koma ? 19.44 : 17.22,
                route: route, row: index == 0 ? divider...paper.maxY : paper.minY...divider)
        }
        // Both rows have the same rise in the references. Allow one 600-dpi pixel for each sampled edge.
        #expect(abs(rises[0] - rises[1]) <= 0.24, "行ごとの基準線からの高さ(pt)=\(rises)")
    }

    private func renderContents(_ source: DocumentSource, settings: RenderSettings) async throws -> (
        PDFDocument, String
    ) {
        let paginator = WebPaginator()
        var plans: [String] = []
        // Record the actual rows handed to Quartz, including the DOM point used to find each folio.
        paginator.flowEvaluator = { view, script, arguments, reply in
            view.callAsyncJavaScript(script, arguments: arguments, in: nil, in: WebPaginator.preparationWorld) {
                result in
                if arguments["offsets"] != nil, case .success(let rows as String) = result { plans.append(rows) }
                reply(result)
            }
        }
        let renderer = DocumentRenderer(paginateWithResult: { request in try await paginator.paginate(request) })
        let result = try await renderer.prepare(source, settings: settings)
        let pdf = result.logicalDocument
        let route = "PDF=\(pdf.pageCount)ページ、問題=\(result.issues.map(\.id))、点と番号の描画計画=\(plans.joined())"
        #expect(!result.issues.contains { $0.id == "latex-flow-fallback" }, "\(route)")
        return (pdf, route)
    }

    @discardableResult
    private func checkLeader(
        _ page: PDFPage, title: CGRect, startX: CGFloat, count: Int?, diameter: ClosedRange<Int>,
        pitch: Double, lastDistance: Double, route: String, row: ClosedRange<CGFloat>? = nil
    ) throws -> Double {
        // Sample one complete row at 600 dpi, including the ink of its final digit.
        let scale = 600.0 / 72
        let width = Int(ceil((page.bounds(for: .mediaBox).maxX - startX) * scale))
        let bottomY = max(title.minY - 2, row?.lowerBound ?? -CGFloat.infinity)
        let topY = min(title.maxY + 2, row?.upperBound ?? CGFloat.infinity)
        try #require(topY > bottomY)
        let height = Int(ceil((topY - bottomY) * scale))
        let ctx = try grayCrop(
            page, origin: CGPoint(x: startX, y: bottomY),
            width: width, height: height, scale: scale)
        let pixels = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        let columns = (0..<width).filter { x in (0..<height).contains { y in pixels[y * width + x] < 32 } }
        var runs: [Range<Int>] = []
        for x in columns {
            if runs.last?.upperBound == x {
                let start = runs.removeLast().lowerBound
                runs.append(start..<(x + 1))
            } else {
                runs.append(x..<(x + 1))
            }
        }
        let numberInk = runs.popLast()
        let digit = try #require(numberInk)
        let dot = try #require(runs.last)
        if let count {
            #expect(runs.count == count, "title=\(title) cropX=\(startX) last=\(dot) digit=\(digit) \(route)")
        } else {
            // TeX admits the first full leader box after the title. Its count can change when
            // the title's advance crosses a pitch boundary. The other end is pinned to the folio below.
            let first = try #require(runs.first)
            let center = startX + CGFloat(first.lowerBound + first.upperBound) / (2 * scale)
            let gap = center - pitch / 2 - title.maxX
            #expect(
                gap >= -1 / scale && gap < pitch + 1 / scale,
                "titleEnd=\(title.maxX) firstBoxGap=\(gap) dots=\(runs.count)")
        }
        #expect(
            runs.allSatisfy { diameter.contains($0.count) },
            "点の幅(px)=\(runs.map(\.count))、先頭=\(String(describing: runs.first))、切り出し x=\(startX) pt")
        for (a, b) in zip(runs, runs.dropFirst()) {
            #expect(abs(Double(b.lowerBound - a.lowerBound) / scale - pitch) < 0.3)
        }
        let distance = Double(digit.lowerBound + digit.upperBound - dot.lowerBound - dot.upperBound) / (2 * scale)
        #expect(abs(distance - lastDistance) < 0.6, "最後の点から番号まで=\(distance) pt、期待=\(lastDistance) pt")
        func inkRows(_ span: Range<Int>) -> [Int] {
            (0..<height).filter { y in span.contains { x in pixels[y * width + x] < 64 } }
        }
        let ink = inkRows(dot)
        let top = try #require(ink.first)
        let bottom = try #require(ink.last)
        let baseline = try #require(inkRows(digit).last)
        let rise = Double(2 * baseline - top - bottom) / (2 * scale)
        // The references put the dot centre 0.54 pt (LuaTeX-ja classes) to 0.84 pt (KOMA) above the baseline. The
        // background that draws the dots lands on the device grid, which moves it by up to a third of a point.
        #expect(
            (0.1...1.2).contains(rise),
            "title=\(title) dot=\(dot) y=\(top)...\(bottom) digit=\(digit) baseline=\(baseline) rise=\(rise)pt \(route)"
        )
        return rise
    }

    @Test("標準記事の引用段落と脚注の二行には別々の基準線間隔を使う", .timeLimit(.minutes(1)))
    func quoteAndFootnotePitch() async throws {
        let tex = #"""
            \documentclass{article}\begin{document}
            \begin{quote}Quartz\par Slate\end{quote}
            Card\footnote{Footfirst\\Footlast}.\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex),
            settings: .init(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        ).logicalDocument
        let page = try #require(pdf.page(at: 0))
        func top(_ text: String) throws -> CGFloat {
            try #require(pdf.findString(text).first).bounds(for: page).maxY
        }
        // Reference 035 uses twelve points of baseline plus four of parsep; 001 uses the footnotesize strut.
        #expect(abs(try top("Quartz") - top("Slate") - 15.94) < 1.2)
        #expect(abs(try top("Footfirst") - top("Footlast") - 9.50) < 1.2)
    }

    @Test("AMS の小型大文字の見出しとタイプライターのコードを PDF から単語で検索できる", .timeLimit(.minutes(1)))
    func searchableListingAndSmallCaps() async throws {
        let tex = #"""
            \documentclass{amsart}\usepackage{listings}\begin{document}
            \section{Bench trial}
            \begin{lstlisting}[basicstyle=\small\ttfamily]
            first
            middle
            last
            \end{lstlisting}\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        for word in ["Bench", "middle"] {
            #expect(pdf.findString(word, withOptions: .caseInsensitive).count == 1, "「\(word)」を一語として検索できる")
        }
    }

    @Test("単段記事のコード枠は右余白に出た縦罫まで印刷する", .timeLimit(.minutes(1)))
    func listingRightRule() async throws {
        let tex = #"""
            \documentclass{article}\usepackage{listings}
            \begin{document}\section*{Counting folds}
            \begin{lstlisting}[basicstyle=\small\ttfamily,numbers=left,frame=single,caption={A rack}]
            first
            middle
            last
            \end{lstlisting}
            \end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let page = try #require(pdf.page(at: 0))
        let middle = try #require(pdf.findString("middle").first).bounds(for: page)
        let caption = try #require(pdf.findString("A rack").first).bounds(for: page)
        let first = try #require(pdf.findString("first").first).bounds(for: page)
        // Corpus 034 has 16.5 PDF points between the caption and the first source line.
        #expect(abs(caption.maxY - first.maxY - 16.5) < 3)
        // The 10pt article measure is 345 TeX points. Only the frame can paint past it mid-line.
        let edge = Int(middle.minX + 345 * 72 / 72.27)
        let samples = try (edge + 1...edge + 6).map { try RenderingFixtures.pixel(page, x: $0, y: Int(middle.midY))[0] }
        #expect(samples.contains { $0 < 230 })
    }

    @Test(
        "本文書体の x 高で節から引用と通常段落への基準線間隔が変わる", .timeLimit(.minutes(1)),
        arguments: [("Times New Roman", 22.20, 33.53), ("Hiragino Mincho ProN", 24.28, 36.69)])
    func sectionBaselines(_ fixture: (String, Double, Double)) async throws {
        let (font, after, before) = fixture
        let fragment = LaTeXConverter.convert(
            #"""
            \documentclass{article}\setmainfont{\#(font)}\begin{document}
            \begin{abstract}ABSTRACTEND\end{abstract}\tableofcontents
            \section{FIRSTMARK}\begin{quote}QUOTEBASE\end{quote}
            \section{NEXTMARK}TEXTBASE
            \end{document}
            """#)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let html = HTMLDocumentBuilder.build(fragment: fragment, format: .latex, theme: theme)
        // PDFKit selections can share the entire line's bounds across runs of different sizes.
        // An empty inline block exposes the actual baseline without changing the text metrics.
        let measure = """
            function baseline(selector) {
              const marker = document.createElement('i');
              marker.style.cssText = 'display:inline-block;width:0;height:0;vertical-align:baseline';
              document.querySelector(selector).prepend(marker);
              const y = marker.getBoundingClientRect().top;
              marker.remove();
              return y / \(WebPaginator.printPixelsPerPoint);
            }
            return JSON.stringify([
              baseline('blockquote p') - baseline('#sec-1'),
              baseline('#sec-2 + p') - baseline('#sec-2'),
              baseline('.latex-contents-title') - baseline('.abstract p:last-child')
            ]);
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: PaperSize.a4.size, margins: .uniform(millimeters: 20),
            allowsJavaScript: false, preparationScript: measure, latexPageNumbers: fragment.latexClass?.pageNumbers,
            latexFlow: true)
        #expect(result.issues.isEmpty)
        let json = try #require(result.preparationResult)
        let gaps = try JSONDecoder().decode([Double].self, from: Data(json.utf8))
        try #require(gaps.count == 3)
        for (gap, expected) in zip(gaps, [after, after, before]) { #expect(abs(gap - expected) < 1.2) }
    }

    @Test("校正の各ページに行ごとの番号を一から振り、行送りと右余白を広げても本文を検索できる", .timeLimit(.minutes(1)))
    func proofPages() async throws {
        let lines = #"\noindent First proof line\\Second proof line\par\begin{flushright}Right edge\end{flushright}"#
        let tex =
            #"\documentclass[a4paper,twoside]{article}\usepackage[left=25mm,right=35mm]{geometry}\begin{document}\#(lines)\clearpage\#(lines)\end{document}"#
        let source = DocumentSource(data: Data(tex.utf8), format: .latex)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let renderer = DocumentRenderer()
        let normal = try await renderer.prepare(source, settings: settings).logicalDocument
        settings.latexComposition = .proof
        let proof = try await renderer.prepare(source, settings: settings).logicalDocument
        try #require(normal.pageCount == 2 && proof.pageCount == 2)

        func rect(_ phrase: String, in pdf: PDFDocument, page: PDFPage) throws -> CGRect {
            try RenderingFixtures.searchBounds(phrase, on: page, in: pdf, stage: pdf === proof ? "proof" : "normal")
        }
        func inkArea(for digit: Int) throws -> Int {
            let context = try #require(
                CGContext(
                    data: nil, width: 48, height: 48, bitsPerComponent: 8, bytesPerRow: 48,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 48, height: 48))
            context.scaleBy(x: 4, y: 4)
            context.textPosition = CGPoint(x: 2, y: 2)
            let type = try #require(NSFont(name: "Helvetica", size: 7 * 72 / 72.27))
            let string = NSAttributedString(
                string: String(digit), attributes: [.font: type, .foregroundColor: NSColor.black])
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            return (0..<(48 * 48)).filter { bytes[$0] < 100 }.count
        }
        let areas = try [1, 2, 3].map(inkArea)
        for index in 0..<2 {
            let original = try #require(normal.page(at: index))
            let page = try #require(proof.page(at: index))
            let first = try rect("First proof line", in: proof, page: page)
            let second = try rect("Second proof line", in: proof, page: page)
            let before = try rect("First proof line", in: normal, page: original)
            let pitch = before.midY - (try rect("Second proof line", in: normal, page: original)).midY
            #expect(abs(first.midY - second.midY - 1.5 * pitch) < 2)
            #expect(abs(first.minX - before.minX) < 2)
            let end = try rect("Right edge", in: proof, page: page)
            let oldEnd = try rect("Right edge", in: normal, page: original)
            #expect(abs(oldEnd.maxX - end.maxX - 40 * 72 / 25.4) < 2)
            #expect(page.string?.contains("First proof line") == true)
            #expect(page.string?.contains(where: { $0.isNumber }) == false)

            // Stop three points before the first word so a serif protruding into the margin is not counted.
            let scale = 4.0
            let width = 68
            let height = Int(page.bounds(for: .mediaBox).height * scale)
            let ctx = try grayCrop(
                page, origin: CGPoint(x: first.minX - 20, y: 0), width: width, height: height, scale: scale)
            let pixels = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
            var labels: [[Int]] = []
            var rightEdges: [Int] = []
            var previous = -2
            for y in 0..<height {
                let ink = (0..<width).filter { pixels[y * width + $0] < 100 }
                guard let rightmost = ink.last else { continue }
                if y != previous + 1 {
                    labels.append([])
                    rightEdges.append(rightmost)
                }
                rightEdges[labels.count - 1] = max(rightEdges[labels.count - 1], rightmost)
                labels[labels.count - 1].append(ink.count)
                previous = y
            }
            try #require(labels.count == 3)
            for (i, rows) in labels.enumerated() {
                #expect((6...9).contains(20 - Double(rightEdges[i]) / scale))
                // The bitmap begins at the top of the page. Font hinting and the verso's subpixel
                // origin can shift the outline by a few pixels at this resolution.
                // The digit is the right one when its ink is close to the reference digit's: the
                // three digits differ from each other by far more than this allowance.
                let allowance = max(40, areas[i] / 5)
                #expect(abs(rows.reduce(0, +) - areas[i]) < allowance, "ink \(rows.reduce(0, +)) for \(areas[i])")
            }
        }
    }

    @Test("原稿指定と選んだ二段組で、段間・段頭の図・脚注・本文の順序がそろう", .timeLimit(.minutes(1)), arguments: [false, true])
    func columns(chosen: Bool) async throws {
        let source = DocumentSource(
            data: Data(
                #"""
                \documentclass[a4paper\#(chosen ? "" : ",twocolumn")]{article}
                \usepackage[margin=20mm]{geometry}\setlength{\columnsep}{10pt}
                \begin{document}
                \noindent LEFTSTART\footnote{NOTEBOTTOM}\par
                \begin{figure}[t]\centering FLOATTOP\end{figure}
                \columnbreak\noindent RIGHTSTART\par
                \clearpage\noindent LASTPAGE\end{document}
                """#.utf8), format: .latex)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.latexComposition = chosen ? .twoColumn : .document
        let rendered = try await DocumentRenderer().prepare(source, settings: settings)
        let pdf = rendered.logicalDocument
        #expect(pdf.pageCount == 2)
        let page = try #require(pdf.page(at: 0))
        func rect(_ word: String) throws -> CGRect {
            let matches = pdf.findString(word, withOptions: [])
            try #require(matches.count == 1)
            let selection = try #require(matches.first)
            #expect(selection.pages.first == page)
            return selection.bounds(for: page)
        }
        let left = try rect("LEFTSTART")
        let right = try rect("RIGHTSTART")
        let note = try rect("NOTEBOTTOM")
        let figure = try rect("FLOATTOP")
        let textWidth = page.bounds(for: .mediaBox).width - 2 * 20 * 72 / 25.4
        #expect(abs(right.minX - left.minX - (textWidth + 10 * 72 / 72.27) / 2) < 3)
        #expect(abs(right.midY - figure.midY) < 5)
        #expect(figure.midY > left.midY && figure.minX < right.minX)
        #expect(note.minX < right.minX && abs(note.minY - 20 * 72 / 25.4) < 8)
        let text = try #require(page.string)
        let words = text.components(separatedBy: .whitespacesAndNewlines).joined()
        // PDFKit reads a line that spans both column tops (the float, then the right column's first line) before
        // the left column, and does the same with the PDF real LaTeX makes of this page. Within a column the order
        // is ours: the top float, the text, then the note.
        let ordered = try #require(words.range(of: "FLOATTOP.*LEFTSTART.*NOTEBOTTOM", options: .regularExpression))
        #expect(!words[ordered].isEmpty)
        #expect(words.contains("RIGHTSTART"))
        #expect(pdf.page(at: 1)?.string?.contains("LASTPAGE") == true)
    }

    @Test(
        "表題が表の前でも後でも学会誌の本文との間隔を印刷 PDF に残す", .timeLimit(.minutes(1)),
        arguments: ["[conference]{IEEEtran}", "{llncs}", "[sigconf]{acmart}"])
    func tableCaptionSpacing(declaration: String) async throws {
        let fragment = LaTeXConverter.convert(
            #"""
            \documentclass\#(declaration)
            \begin{document}
            \begin{table}[H]\centering\caption{UPPER}\label{t:u}\begin{tabular}{l}ALPHA\end{tabular}\end{table}
            \begin{table}[H]\centering\begin{tabular}{l}ROWONE\\BETA\end{tabular}\caption{LOWER}\end{table}
            \end{document}
            """#)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let html = HTMLDocumentBuilder.build(fragment: fragment, format: .latex, theme: theme)
        let paginator = WebPaginator()
        var backingScale: CGFloat?
        paginator.inspectPrintLayout = { view in backingScale = view.window?.backingScaleFactor }
        let result = try await paginator.paginateWithResult(
            .html(html, baseURL: nil), pageSize: PaperSize.a4.size, margins: .uniform(millimeters: 20),
            allowsJavaScript: false, latexFlow: true)
        #expect(result.issues.isEmpty)
        let pdf = result.document
        let page = try #require(pdf.page(at: 0))
        func bounds(_ token: String) throws -> CGRect {
            let match = try #require(pdf.findString(token).first)
            try #require(match.pages.first == page)
            return match.bounds(for: page)
        }
        let upperGap = try bounds("UPPER").minY - bounds("ALPHA").maxY
        let scale = try #require(backingScale)
        // WebKit snaps each painted baseline to half a device pixel on either side.
        // Retain the original 1x limits; on Retina the two endpoints can move by one pixel in total.
        let rounding = scale > 1 ? 1 / (scale * WebPaginator.printPixelsPerPoint) : 0
        let ieee = declaration.contains("IEEEtran")
        // The IEEE caption number is its own line, immediately below the table.
        let lowerCaption = try bounds(ieee ? "TABLE II" : "LOWER")
        let lastRow = try bounds("BETA")
        if ieee || declaration == "{llncs}" {
            // Both classes put the skip below the caption even when the source places it below the table.
            let rowPitch = try bounds("ROWONE").midY - lastRow.midY
            #expect(abs(rowPitch - (ieee ? 8.97 : 10.96)) < 1)
            #expect(abs(lastRow.midY - lowerCaption.midY - (ieee ? 8.01 : 10.51)) < 2)
            #expect(upperGap > (ieee ? 3 : 7 - rounding), "上の間隔=\(upperGap) pt、倍率=\(scale)、丸め幅=\(rounding) pt")
            if ieee {
                let labelPitch = try lowerCaption.midY - bounds("LOWER").midY
                #expect((7.5...11.5).contains(labelPitch))
            }
        } else {
            let lowerGap = lastRow.minY - lowerCaption.maxY
            for gap in [upperGap, lowerGap] {
                #expect(((9 - rounding)...20).contains(gap), "間隔=\(gap) pt、倍率=\(scale)、丸め幅=\(rounding) pt")
            }
        }
    }

    @Test("段組みの両側で先頭見出しの十五ポイントの外余白を落とし、内側の空きは残す", .timeLimit(.minutes(1)))
    func headingAtColumnTop() async throws {
        let html = """
            <style>h2 {font:16px/20px monospace;margin:18.75px 0 0;padding-top:5px}p{margin:0}</style>
            <p>Intro</p><div data-latex-columns="2" data-latex-balance="true">
            <h2>Left</h2><p>Body</p><template data-latex-break="column"></template><h2>Right</h2><p>Body</p></div>
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 320, height: 210),
            margins: .uniform(millimeters: 10), allowsJavaScript: false, latexFlow: true)
        let pdf = result.document
        let first = try #require(pdf.page(at: 0))
        let left = try #require(pdf.findString("Left").first).bounds(for: first)
        let right = try #require(pdf.findString("Right").first).bounds(for: first)
        let intro = try #require(pdf.findString("Intro").first).bounds(for: first)
        #expect(result.issues.isEmpty && pdf.pageCount == 1)
        #expect(right.minX - left.minX > 100 && abs(left.maxY - right.maxY) < 1)
        #expect(intro.minY - left.maxY < 10)
    }

    @Test("三ポイントの行送りと九ミリの段落間の空きを実寸で刷る", .timeLimit(.minutes(1)))
    func verticalSpace() async throws {
        let source = DocumentSource(
            data: Data(
                #"\documentclass{article}\begin{document}LineA\\[3pt]LineB\\LineC\par\vspace{9mm}LineD\clearpage End\end{document}"#
                    .utf8), format: .latex)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let result = try await DocumentRenderer().prepare(source, settings: settings)
        let pdf = result.logicalDocument
        let page = try #require(pdf.page(at: 0))
        let y = try ["LineA", "LineB", "LineC", "LineD"].map {
            try #require(pdf.findString($0).first).bounds(for: page).maxY
        }
        #expect(abs((y[0] - y[1]) - (y[1] - y[2]) - 3 * 72 / 72.27) < 0.25)
        #expect(abs(y[1] - y[2] - 11.955) < 0.6)
        #expect(abs(y[2] - y[3] - 37.467) < 0.6)
    }

    @Test("段とページをまたぐ一段落の単語を、一語ずつ元の順に選択できる", .timeLimit(.minutes(1)))
    func readingOrder() async throws {
        let tokens = (0..<320).map { String(format: "word%03d", $0) }
        let html =
            "<style>body{font:12px/18px monospace}p{margin:0}</style>"
            + "<template data-latex-columns=\"2\" data-latex-rule=\"0\"></template><p>" + tokens.joined(separator: " ")
            + "</p>"
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 310, height: 200),
            margins: .uniform(millimeters: 5), allowsJavaScript: false, latexFlow: true)
        #expect(result.issues.isEmpty)
        #expect(result.document.pageCount > 1)
        let text = try #require(result.document.string)
        #expect(text.matches(of: /word[0-9]{3}/).map { String($0.output) } == tokens)
    }

    @Test("段とページの切れ目でハイフンで切った語も前半を刷り、続きの行を段の左端から始める", .timeLimit(.minutes(1)))
    func hyphenatedWordAtColumnBreak() async throws {
        // Words longer than half a column make almost every browser line end inside a word,
        // so several of the column and page cuts below fall on an automatic hyphen.
        let words = [
            "counterrevolutionaries", "electroencephalographic", "incomprehensibilities", "internationalization",
            "uncharacteristically", "institutionalization", "disproportionately", "representationalism",
        ]
        let text = (0..<160).map { words[$0 % words.count] }.joined(separator: " ")
        // The paragraph indent is inherited by anything measured inside the paragraph.
        let (pdf, issues) = try await twoColumnPages(text, style: "p{text-indent:2em}")
        #expect(issues.isEmpty)
        #expect(pdf.pageCount > 1)
        // The text layer keeps every letter in reading order; a cut hyphen reads like any other line-end hyphen.
        let printed = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        #expect(printed.replacing("-\n", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ") == text)
        let columns = try (0..<pdf.pageCount).flatMap { index in
            try (0..<2).map { try printedColumn(pdf, page: index, column: $0) }
        }
        // The case under test: a word divided both between the two columns and between pages.
        let divided = columns.dropLast().map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("-") }
        #expect(divided.enumerated().contains { $0.offset % 2 == 0 && $0.element }, "段の切れ目=\(divided)")
        #expect(divided.enumerated().contains { $0.offset % 2 == 1 && $0.element }, "ページの切れ目=\(divided)")
        // Every line of the one justified paragraph starts at the column edge; a hidden first
        // half of a word would push its continuation about four letters to the right.
        let gap = 10 * 72 / 72.27
        let edges = [
            Self.flowMargin,
            Self.flowPage.width - Self.flowMargin - (Self.flowPage.width - 2 * Self.flowMargin - gap) / 2,
        ]
        for (index, column) in columns.enumerated() where !column.lineStarts.isEmpty {
            let shifted = column.lineStarts.dropFirst(index == 0 ? 1 : 0).filter { abs($0 - edges[index % 2]) > 1.5 }
            #expect(
                shifted.isEmpty,
                "\(index / 2 + 1)ページ\(index % 2 + 1)段目で左端からずれた行の始まり(pt)=\(shifted)、左端=\(edges[index % 2])")
        }
    }

    @Test(
        "ハイフンなしで切れた長い英字列や和文は、段とページの切れ目でもハイフンを足さずに全文を刷る", .timeLimit(.minutes(1)),
        arguments: ["overflow-wrap:anywhere", "overflow-wrap:break-word", "word-break:break-word", "japanese"])
    func unhyphenatedBreakAtColumnBreak(variant: String) async throws {
        // A run of one letter has no dictionary hyphenation point; each run is longer than a column.
        let text =
            variant == "japanese"
            ? String(repeating: "紙の端で折り返した和文の行が次の段へ続く。", count: 60)
            : (0..<50).map { _ in String(repeating: "x", count: 70) }.joined(separator: " ")
        let style = variant == "japanese" ? "" : "p{\(variant)}"
        let (pdf, issues) = try await twoColumnPages(text, style: style, language: variant == "japanese" ? "ja" : "en")
        // An emergency break survives the split by itself, so these stay in two columns.
        #expect(issues.isEmpty)
        #expect(pdf.pageCount > 1)
        let printed = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined()
        #expect(!printed.contains("-") && !printed.contains("\u{2010}"), "元にないハイフンを刷った")
        #expect(printed.filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
    }

    @Test("分けた本文が切片の外へ動いたら、一段で全文を刷り直して確認に出す", .timeLimit(.minutes(1)))
    func splitTextLeavingItsSlice() async throws {
        let text = (0..<220).map { "paper\($0)" }.joined(separator: " ")
        // Only the last piece of the divided paragraph matches once it is split. Its wider letters
        // run past the end of the last slice while every character keeps its owner.
        let (pdf, issues) = try await twoColumnPages(text, style: "p>span:last-child{letter-spacing:4px}")
        #expect(issues.contains { $0.id == "latex-flow-fallback" })
        let printed = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        #expect(printed.replacing("-\n", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ") == text)
    }

    private static let flowPage = CGSize(width: 360, height: 240)
    private static let flowMargin = 5 * 72 / 25.4

    private func twoColumnPages(_ text: String, style: String, language: String = "en") async throws -> (
        PDFDocument, [PrintIssue]
    ) {
        let html =
            "<style>body{font:12px/18px Times,serif}p{margin:0;text-align:justify;-webkit-hyphens:auto;hyphens:auto}"
            + style + "</style><div data-latex-columns=\"2\" data-latex-rule=\"0\"><p lang=\"\(language)\">"
            + text + "</p></div>"
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: Self.flowPage, margins: .uniform(millimeters: 5),
            allowsJavaScript: false, latexFlow: true)
        return (result.document, result.issues)
    }

    /// The column's text and the left end of each printed line, in page points.
    private func printedColumn(_ pdf: PDFDocument, page index: Int, column: Int) throws -> (
        text: String, lineStarts: [CGFloat]
    ) {
        let page = try #require(pdf.page(at: index))
        let left = column == 0 ? Self.flowMargin : Self.flowPage.width / 2
        let width = Self.flowPage.width / 2 - Self.flowMargin
        let height = Self.flowPage.height - 2 * Self.flowMargin
        let text = page.selection(for: CGRect(x: left, y: Self.flowMargin, width: width, height: height))?.string ?? ""
        let scale: CGFloat = 4
        let ctx = try grayCrop(
            page, origin: CGPoint(x: left, y: Self.flowMargin), width: Int(width * scale),
            height: Int(height * scale), scale: scale)
        let pixels = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
        var starts: [Int] = []
        var inLine = false
        for y in 0..<ctx.height {
            let ink = (0..<ctx.width).first { pixels[y * ctx.bytesPerRow + $0] < 128 }
            if let ink {
                if inLine { starts[starts.count - 1] = min(starts[starts.count - 1], ink) } else { starts.append(ink) }
            }
            inLine = ink != nil
        }
        return (text, starts.map { left + CGFloat($0) / scale })
    }

    @Test("脚注が用紙より長い場合は元の本文と注を一段で刷り、確認に理由を出す", .timeLimit(.minutes(1)))
    func fallback() async throws {
        let html =
            "<p>BODY<sup class=\"footnote-ref\"><a href=\"#fn-1\">1</a></sup></p>"
            + "<section class=\"footnotes\"><ol><li id=\"fn-1\"><div style=\"height:400px\">LONGNOTE</div></li></ol></section>"
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 310, height: 200),
            margins: .uniform(millimeters: 5), allowsJavaScript: false, latexFlow: true)
        #expect(result.issues.contains { $0.id == "latex-flow-fallback" })
        #expect(result.document.string?.contains("LONGNOTE") == true)
        #expect(result.document.string?.contains("BODY") == true)
    }

    @Test("応答が途絶えた段の測定から時間内に戻り、新しい一段の文書を刷る", .timeLimit(.minutes(1)))
    func droppedMeasurementReply() async throws {
        let paginator = WebPaginator()
        var started: ContinuousClock.Instant?
        var attempts = 0
        paginator.flowEvaluator = { _, _, _, _ in
            attempts += 1
            started = .now
            // Simulate a recycled content process dropping the measurement reply.
        }
        let html =
            ##"<body class="format-latex"><nav class="toc"><ul><li><a href="#dest">Index</a></li></ul></nav><h2 id="dest">CONTROL</h2></body>"##
        let result = try await paginator.paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 310, height: 200),
            margins: .uniform(millimeters: 5), allowsJavaScript: false, latexPageNumbers: .init(), latexFlow: true,
            timeout: .seconds(2))
        let elapsed = try #require(started).duration(to: .now)
        #expect(attempts == 1)
        #expect(elapsed < .seconds(8))
        #expect(result.issues.filter { $0.id == "latex-flow-fallback" }.count == 1)
        #expect(!result.issues.contains { $0.id == "latex-page-references" })
        #expect(result.document.pageCount == 1)
        let text = try #require(result.document.string)
        #expect(text.contains("CONTROL") && text.contains("1") && !text.contains("?"))
        #expect(paginator.openSessionCount == 0)
    }

    nonisolated static func timingSource(pages count: Int) -> String {
        let columns = count == 12 ? "[twocolumn]" : ""
        let line = String(repeating: "A paragraph for measuring the column width and the selectable text. ", count: 8)
        let pages = (1...count).map { i in
            "Section \(i). \(line)\\footnote{Note \(i).}\\par " + (count == 12 ? "\\columnbreak " : "") + line
        }
        return "\\documentclass\(columns){article}\\begin{document}" + pages.joined(separator: "\\clearpage ")
            + "\\end{document}"
    }

    @Test("十二ページの二段論文と百ページの脚注付き本文を計時する", .timeLimit(.minutes(1)), arguments: [12, 100])
    func timing(count: Int) async throws {
        let fragment = LaTeXConverter.convert(Self.timingSource(pages: count))
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let html = HTMLDocumentBuilder.build(fragment: fragment, format: .latex, theme: theme)
        let directory = ProcessInfo.processInfo.environment["SURIMONO_LATEX_TIMING_DIR"].flatMap {
            $0.isEmpty ? nil : $0
        }
        let paginator = WebPaginator()
        paginator.collectsLatinLineDiagnostics = directory != nil
        let start = ContinuousClock.now
        let result = try await paginator.paginateWithResult(
            .html(html, baseURL: nil), pageSize: PaperSize.a4.size,
            margins: .uniform(millimeters: 20), allowsJavaScript: false, latexFlow: true)
        let elapsed = start.duration(to: .now)
        if let directory {
            let json = try #require(paginator.latinLineDiagnostics)
            let data = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            let milliseconds = try #require(data["milliseconds"] as? Double)
            let components = elapsed.components
            let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
            let folder = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let timing: [String: Any] = [
                "requestedPages": count, "pages": result.document.pageCount, "compositionMilliseconds": milliseconds,
                "elapsedSeconds": seconds, "composed": try #require(data["composed"] as? Int),
                "fallbacks": try #require(data["fallbacks"] as? Int),
            ]
            try JSONSerialization.data(withJSONObject: timing, options: [.prettyPrinted, .sortedKeys])
                .write(to: folder.appendingPathComponent("timing-\(count).json"), options: .atomic)
        }
        #expect(result.issues.isEmpty)
        #expect(result.document.pageCount == count)
        // Wall-clock budgets with room for a shared CI runner, which took 4.8 s where a desk Mac takes 1.5 s.
        // They catch a layout that stopped being linear, not a slow machine.
        #expect(elapsed < .seconds(count == 12 ? 12 : 60), "組版時間 \(elapsed)")
    }
}

extension LaTeXFlowPrintingTests {
    private func grayCrop(_ page: PDFPage, origin: CGPoint, width: Int, height: Int, scale: CGFloat) throws -> CGContext
    {
        let ctx = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -origin.x, y: -origin.y)
        ctx.drawPDFPage(try #require(page.pageRef))
        return ctx
    }

    @Test("長表を行単位で測っても、原稿が指定した表後の空きが次の本文に一度だけ加わる", .timeLimit(.minutes(1)), arguments: [false, true])
    func longTablePostSkip(split: Bool) async throws {
        let info = LaTeXConverter.documentClassInfo(#"\documentclass{ltjsarticle}"#)
        let themeID = PrintThemeLibrary.defaultLaTeXStyle(for: info)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let renderer = DocumentRenderer()
        func distance(post: Int) async throws -> CGFloat {
            let tex = #"""
                \documentclass{ltjsarticle}\usepackage{longtable}
                \setlength{\LTpost}{\#(post)pt}
                \begin{document}
                Before.\footnote{A note.}
                \begin{longtable}{l}
                FirstRow\\MiddleRow\\LastRow\\
                \end{longtable}
                \noindent AfterTable.
                \end{document}
                """#
            let source = DocumentSource(data: Data(tex.utf8), format: .latex)
            var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
            var prepared = try await renderer.prepare(source, settings: settings)
            if split {
                let id = try #require(prepared.diagrams.first { $0.kind == .table }?.blockID)
                settings.blockBreakOverrides[id] = .split
                prepared = try await renderer.prepare(source, settings: settings)
                #expect(prepared.diagrams.contains { $0.blockID == id && $0.blockRule == .split })
            }
            let pdf = prepared.logicalDocument
            let row = try #require(pdf.findString("LastRow").first)
            let after = try #require(pdf.findString("AfterTable").first)
            let page = try #require(row.pages.first)
            try #require(after.pages.first == page)
            return row.bounds(for: page).midY - after.bounds(for: page).midY
        }
        let zero = try await distance(post: 0)
        let spaced = try await distance(post: 24)
        #expect(abs(spaced - zero - 24 * 72 / 72.27) < 1, "LTpost 0pt / 24pt: \(zero) / \(spaced)")
    }

    @Test("短い longtable は一体にしても表の前の伸縮量と各行の印刷位置を保つ", .timeLimit(.minutes(1)))
    func shortTableMeasurement() async throws {
        let tex = #"""
            \documentclass{ltjsarticle}\begin{document}
            Before the record.\footnote{A note.}
            \begin{longtable}{l}
            Header\\\endhead
            More\\\endfoot\endlastfoot
            RecordOne\\RecordTwo\\
            \end{longtable}
            After the record.
            \end{document}
            """#
        let info = LaTeXConverter.documentClassInfo(tex)
        let themeID = PrintThemeLibrary.defaultLaTeXStyle(for: info)
        let article = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let settings = RenderSettings(layout: .a4Single, theme: article, preset: .init(id: "none", name: ""))
        var positions: [[CGFloat]] = []
        var preShrinks: [[CGFloat]] = []
        for grouped in [false, true] {
            var measurements: [[CGFloat]] = []
            let paginator = WebPaginator()
            paginator.inspectFlowPlan = { measurement, _ in
                measurements.append(measurement.segments.flatMap(\.items).compactMap(\.tablePreShrink))
            }
            let renderer = DocumentRenderer(paginateWithResult: { request in
                var request = request
                if !grouped { request.blockBreaks = nil }
                return try await paginator.paginate(request)
            })
            let pdf = try await renderer.prepare(
                DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
            )
            .logicalDocument
            // Both the paper and its graphic-action geometry can run the compositor.
            let first = try #require(measurements.first)
            #expect(measurements.allSatisfy { $0 == first })
            preShrinks.append(first)
            try #require(pdf.pageCount == 1)
            let page = try #require(pdf.page(at: 0))
            positions.append(
                try ["Header", "RecordOne", "RecordTwo"].map { token in
                    try #require(pdf.findString(token).first).bounds(for: page).midY
                })
        }
        try #require(preShrinks.count == 2)
        try #require(preShrinks[0].count == 1 && preShrinks[0][0] > 0)
        #expect(preShrinks[0] == preShrinks[1])
        for (rows, whole) in zip(positions[0], positions[1]) { #expect(abs(rows - whole) < 1) }
    }

    @Test("長表の最終横罫は継続見出しの罫と同じ太さで刷る", .timeLimit(.minutes(1)))
    func closingTableRule() async throws {
        let rows = (1...40).map { "Record\($0) \\\\" }.joined(separator: "\n")
        let tex = #"""
            \documentclass{article}\usepackage{longtable}\setlength{\textheight}{120mm}\begin{document}
            \begin{longtable}{l}FIRSTHEAD\\\hline\endfirsthead
            NEXTHEAD\\\hline\endhead NEXTFOOT\\\endfoot\hline\endlastfoot
            \#(rows)
            \end{longtable}\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        let page = try #require(pdf.page(at: pdf.pageCount - 1))
        let firstPage = try #require(pdf.page(at: 0))
        func rulePixels(below text: String, on page: PDFPage) throws -> Int {
            let selection = try #require(pdf.findString(text).first { $0.pages.first == page }, "対象ページに「\(text)」が必要")
            let box = selection.bounds(for: page)
            // Sample inside tabcolsep, where the rule crosses the gutter and the glyphs do not.
            let ctx = try grayCrop(
                page, origin: CGPoint(x: box.minX - 3, y: box.midY - 12), width: 1,
                height: 200, scale: 1200.0 / 72)
            let pixels = try #require(ctx.data).assumingMemoryBound(to: UInt8.self)
            return (0..<ctx.height).filter { pixels[$0 * ctx.bytesPerRow] < 150 }.count
        }
        let first = try rulePixels(below: "FIRSTHEAD", on: firstPage)
        let head = try rulePixels(below: "NEXTHEAD", on: page)
        let last = try rulePixels(below: "Record40", on: page)
        // The default .4 TeX point occupies 6.64 pixels at 1200 dpi.
        #expect([first, head, last].allSatisfy { (6...7).contains($0) })
        #expect(abs(head - last) <= 1)
    }

    @Test(
        "長表は指定した継続見出しと送りの脚を改ページ時だけ刷る", .timeLimit(.minutes(1)),
        arguments: [(true, true), (true, false), (false, true), (false, false)])
    func continuedTable(distinctEnds: Bool, repeats: Bool) async throws {
        let rows = (1...65).map { "Entry\($0) \\\\" }.joined(separator: "\n")
        let first = distinctEnds ? #"FIRSTHEAD\\\endfirsthead "# : ""
        let last = distinctEnds ? #" LASTFOOT\\\endlastfoot"# : ""
        let tex = #"""
            \documentclass{article}\setlength{\textheight}{120mm}\begin{document}
            \begin{longtable}{l}\#(first)NEXTHEAD\\\endhead
            NEXTFOOT\\\endfoot\#(last)
            \#(rows)
            \end{longtable}\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.finish.breaks.repeatsTableHeaders = repeats
        settings.options.latexMargins = .style
        let pdf = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
        #expect(pdf.pageCount == 3)
        var entries: [Int] = []
        for i in 0..<pdf.pageCount {
            let text = try #require(pdf.page(at: i)?.string)
            entries += text.matches(of: /Entry([0-9]+)/).compactMap { Int($0.1) }
            #expect(text.contains("FIRSTHEAD") == (distinctEnds && i == 0))
            #expect(text.contains("NEXTHEAD") == (i == 0 ? !distinctEnds : repeats))
            #expect(text.contains("NEXTFOOT") == (!distinctEnds || i < pdf.pageCount - 1))
            #expect(text.contains("LASTFOOT") == (distinctEnds && i == pdf.pageCount - 1))
        }
        #expect(entries == Array(1...65))
    }
}

@MainActor
struct LaTeXFlowFallbackHeadingTests {
    @Test("段組みの組版を頼むときも、組めずに一段で刷り直す場合のために、見出しを本文と同じページに送る指定を渡す", .timeLimit(.minutes(1)))
    func fallbackKeepsHeadings() async throws {
        let tex =
            "\\documentclass{article}\n\\begin{document}\n\\section{Opening}Body text.\\footnote{A note.}\n\\end{document}\n"
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        var requests: [(flow: Bool, keeps: Bool)] = []
        let renderer = DocumentRenderer(paginateWithResult: { request in
            requests.append((request.latexFlow, request.keepsHeadingsWithText))
            return try await WebPaginator().paginate(request)
        })
        _ = try await renderer.prepare(DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
        let flow = try #require(requests.first { $0.flow })
        #expect(flow.keeps)
    }
}
