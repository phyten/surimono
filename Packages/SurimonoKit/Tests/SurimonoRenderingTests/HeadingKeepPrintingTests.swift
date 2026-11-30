import Foundation
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

/// Headings on WebKit's own pages: each is checked by where its text and the text after it are printed, never by a
/// page number, so that the tests hold for any WebKit that keeps headings better by itself.
@MainActor
@Suite(.serialized)
struct HeadingKeepPrintingTests {
    private func settings() throws -> RenderSettings {
        let themes = try PrintThemeLibrary.load()
        return RenderSettings(
            layout: .a4Single, theme: try #require(themes.first { $0.id == "standard" }),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
    }

    /// Variants that each start a page of their own (`\newpage`) with a block of `k` lines before a heading, so that
    /// for some `k` the heading falls at the foot of the page whatever the exact line height, and a correction in one
    /// variant cannot move another. Each heading, the first word of its text and its third line carry a token of their own.
    private func variants(_ range: ClosedRange<Int>, heading: (Int) -> String) -> String {
        range.map { k in
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
            let words = (0..<120).map { "word\($0 % 10)" }.joined(separator: " ")
            // The first three lines of the text are broken by hand, so that its third line, which `p { orphans: 3 }`
            // asks to share the heading's page, carries a token of its own whatever the line width.
            let opening = "HKB\(k)x first line\\\nsecond line\\\nHKT\(k)x third line\\\n"
            return "\(filler)\n\n\(heading(k))\n\n\(opening)\(words)\n"
        }.joined(separator: "\n\\newpage\n\n")
    }

    private let lines = 30...75

    private func render(
        _ markdown: String, settings: RenderSettings, mode: HeadingKeepPasses.Mode = .correct,
        configure: (WebPaginator) -> Void = { _ in }
    ) async throws -> (PDFDocument, WebPaginator) {
        let paginator = WebPaginator()
        paginator.headingKeepMode = mode
        configure(paginator)
        let renderer = DocumentRenderer(paginateWithResult: { try await paginator.paginate($0) })
        let prepared = try await renderer.prepare(
            DocumentSource(data: Data(markdown.utf8), format: .markdown), settings: settings)
        return (prepared.logicalDocument, paginator)
    }

    /// The page of each token, read from the printed text.
    private func page(of token: String, in document: PDFDocument) -> Int? {
        (0..<document.pageCount).first { document.page(at: $0)?.string?.contains(token) == true }
    }

    private func separated(in document: PDFDocument) -> [Int] {
        lines.filter { n in
            // The contract of `HeadingKeep.Follow.text(requiredLines:)`: as many lines as `orphans` asks share the
            // heading's page.
            guard let heading = page(of: "HKH\(n)x", in: document), let text = page(of: "HKT\(n)x", in: document)
            else { return true }
            return heading != text
        }
    }

    @Test("見出しを測るだけのときは、ページの文字で数えたのと同じ数の見出しを離れたと見つける", .timeLimit(.minutes(1)))
    func detectionAgreesWithPageText() async throws {
        let text = variants(lines) { "## Heading HKH\($0)x" }
        let (document, paginator) = try await render(text, settings: try settings(), mode: .detect)
        let report = try #require(paginator.headingKeepReports.last)
        let initial = try #require(report.initial)
        #expect(report.extraPrints == 0)
        #expect(initial.groups == lines.count)
        #expect(initial.unmeasuredCount == 0)
        #expect(initial.separated == separated(in: document).count)
    }

    @Test("組み直した後は、どの見出しも本文の最初の 3 行と同じページにある", .timeLimit(.minutes(1)))
    func headingsShareTheirPage() async throws {
        let text = variants(lines) { "## Heading HKH\($0)x" }
        let (document, paginator) = try await render(text, settings: try settings())
        #expect(separated(in: document).isEmpty)
        let report = try #require(paginator.headingKeepReports.last)
        #expect(report.extraPrints <= 2)
        #expect(report.final?.separated == 0)
    }

    @Test("続けて並んだ見出しは、上の見出しから本文まで同じページに置く", .timeLimit(.minutes(1)))
    func consecutiveHeadingsMoveTogether() async throws {
        let text = variants(lines) { "## Part HKP\($0)x\n\n### Heading HKH\($0)x" }
        let (document, _) = try await render(text, settings: try settings())
        for k in lines {
            let part = page(of: "HKP\(k)x", in: document)
            #expect(part != nil && part == page(of: "HKH\(k)x", in: document))
            #expect(part != nil && part == page(of: "HKT\(k)x", in: document))
        }
    }

    @Test("コードの上のファイル名は、コードの 1 行目と同じページに置く", .timeLimit(.minutes(1)))
    func codeFileNameStaysWithCode() async throws {
        let text = lines.map { k in
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
            return "\(filler)\n\n```swift title=\"HKF\(k)x.swift\"\nlet first = \"HKC\(k)x\"\nlet second = 2\n```\n"
        }.joined(separator: "\n\\newpage\n\n")
        let (document, _) = try await render(text, settings: try settings())
        let apart = lines.filter { k in
            let name = page(of: "HKF\(k)x", in: document)
            return name == nil || name != page(of: "HKC\(k)x", in: document)
        }
        #expect(apart == [])
    }

    @Test("行の間で分ける表の見出し行は、最初のデータの行と同じページに置く", .timeLimit(.minutes(1)))
    func tableHeaderStaysWithItsFirstRow() async throws {
        let text = lines.map { k in
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
            let rows = (0..<8).map { "| \($0 == 0 ? "HKR\(k)x" : "row \($0)") | value \($0) |" }.joined(separator: "\n")
            return
                "\(filler)\n\nThe table below lists the values.\n\n| Name HKH\(k)x | Value |\n| --- | --- |\n\(rows)\n"
        }.joined(separator: "\n\\newpage\n\n")
        let (document, _) = try await render(text, settings: try settings())
        let apart = lines.filter { k in
            let header = page(of: "HKH\(k)x", in: document)
            return header == nil || header != page(of: "HKR\(k)x", in: document)
        }
        #expect(apart == [])
    }

    @Test("見出しの直後の、見出し行が 2 段の表は、見出しと最初のデータの行を同じページに置く", .timeLimit(.minutes(1)))
    func headingKeepsTwoRowTableHeaderWithFirstRow() async throws {
        let text = lines.map { k in
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
            let rows = (0..<8).map { "<tr><td>\($0 == 0 ? "HKR\(k)x" : "row \($0)")</td><td>v</td></tr>" }.joined()
            let table =
                "<table><thead><tr><th colspan=\"2\">Group</th></tr><tr><th>Name</th><th>Value</th></tr></thead>"
                + "<tbody>\(rows)</tbody></table>"
            return "\(filler)\n\n## Heading HKH\(k)x\n\n\(table)\n"
        }.joined(separator: "\n\\newpage\n\n")
        let (document, _) = try await render(text, settings: try settings())
        let apart = lines.filter { k in
            let heading = page(of: "HKH\(k)x", in: document)
            return heading == nil || heading != page(of: "HKR\(k)x", in: document)
        }
        #expect(apart == [])
    }

    @Test("見出しの直後の、長い題と 2 段の見出し行の付いた表（Org の #+CAPTION の形）は、見出しと最初のデータの行を同じページに置く", .timeLimit(.minutes(1)))
    func headingKeepsCaptionedTableWithFirstRow() async throws {
        let text = lines.map { k in
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
            let rows = (0..<8).map { "<tr><td>\($0 == 0 ? "HKR\(k)x" : "row \($0)")</td><td>v</td></tr>" }.joined()
            let caption = "Table \(k): the values recorded for each fictional item over the whole observation period"
            let table =
                "<figure class=\"org-figure org-table\"><figcaption>\(caption)</figcaption>"
                + "<table><thead><tr><th colspan=\"2\">Group</th></tr><tr><th>Name</th><th>Value</th></tr></thead>"
                + "<tbody>\(rows)</tbody></table></figure>"
            return "\(filler)\n\n## Heading HKH\(k)x\n\n\(table)\n"
        }.joined(separator: "\n\\newpage\n\n")
        let (document, _) = try await render(text, settings: try settings())
        let apart = lines.filter { k in
            let heading = page(of: "HKH\(k)x", in: document)
            return heading == nil || heading != page(of: "HKR\(k)x", in: document)
        }
        #expect(apart == [])
    }

    @Test("見出しと図を紹介する短い 1 文は、後ろの図と同じページへ送る", .timeLimit(.minutes(1)))
    func shortIntroductionGoesWithItsPicture() async throws {
        let text = lines.map { k in
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
            let picture =
                ##"<div><svg width="300" height="260"><rect width="300" height="260" fill="#ccc"/></svg></div>"##
            return "\(filler)\n\n## Figure HKH\(k)x\n\nThe chart below sorts the boxes HKI\(k)x.\n\n\(picture)\n\n"
                + "After the chart HKA\(k)x.\n"
        }.joined(separator: "\n\\newpage\n\n")
        let (document, _) = try await render(text, settings: try settings())
        let apart = try lines.filter { k in
            guard let index = page(of: "HKH\(k)x", in: document), index == page(of: "HKI\(k)x", in: document),
                let page = document.page(at: index),
                let intro = document.findString("HKI\(k)x", withOptions: []).first
            else { return true }
            // The grey picture is drawn below the introduction on the heading's page.
            let box = page.bounds(for: .mediaBox)
            let below = intro.bounds(for: page).minY - 2
            return try #require(PageInk.marks(on: page, from: box.minY + 20, to: below, inside: box)) == false
        }
        #expect(apart == [])
    }

    @Test("見出しの直後の 1 行だけの段落は見出しと一緒に送り、その次の本文の最初の行と同じページに置く", .timeLimit(.minutes(1)))
    func oneLineIntroductionGoesWithTheTextAfterIt() async throws {
        let text = variants(lines) { "## Heading HKH\($0)x\n\nOne line that states the problem HKI\($0)x." }
        let (document, _) = try await render(text, settings: try settings())
        let apart = lines.filter { k in
            let heading = page(of: "HKH\(k)x", in: document)
            return heading == nil || heading != page(of: "HKI\(k)x", in: document)
                || heading != page(of: "HKB\(k)x", in: document)
        }
        #expect(apart == [])
    }

    @Test("見出しの直後の 1 行の段落の次が下の階層の見出しなら、同じ節の本文として一緒に送る", .timeLimit(.minutes(1)))
    func oneLineIntroductionGoesWithItsSubsection() async throws {
        let text = variants(lines) {
            "## Heading HKH\($0)x\n\nOne line that states the problem HKI\($0)x.\n\n### Sub HKS\($0)x"
        }
        let (document, _) = try await render(text, settings: try settings())
        let apart = lines.filter { k in
            let heading = page(of: "HKH\(k)x", in: document)
            return heading == nil || heading != page(of: "HKS\(k)x", in: document)
                || heading != page(of: "HKB\(k)x", in: document)
        }
        #expect(apart == [])
    }

    @Test("見出しと 1 行の段落がページに収まり、次が同じ節の本文でない（次の見出し・文末の脚注）なら送らない", .timeLimit(.minutes(1)))
    func oneLineParagraphBeforeOtherSectionStays() async throws {
        let endings = [
            "## Next HKN@K@x\n\nThe next section begins here.",
            #"<section class="footnotes"><ol><li><p>A note of variant @K@.</p></li></ol></section>"#,
        ]
        for ending in endings {
            let text = lines.map { k in
                let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\\n")
                let after = ending.replacingOccurrences(of: "@K@", with: "\(k)")
                return "\(filler)\n\n## Heading HKH\(k)x\n\nOne line that states the problem HKI\(k)x.\n\n\(after)\n"
            }.joined(separator: "\n\\newpage\n\n")
            let (plain, _) = try await render(text, settings: try settings(), mode: .detect)
            let (kept, _) = try await render(text, settings: try settings())
            // Where the heading and its line already end the page of the filler above them, the correction leaves
            // them there.
            let moved = lines.filter { k in
                let filler = "line \(k - 1) of variant \(k)."
                guard let heading = page(of: "HKH\(k)x", in: plain), heading == page(of: "HKI\(k)x", in: plain),
                    heading == page(of: filler, in: plain)
                else { return false }
                return page(of: "HKH\(k)x", in: kept) != page(of: filler, in: kept)
            }
            #expect(moved == [], "\(ending.prefix(12))")
        }
    }

    @Test("Notebook の短いコードのセルは、その出力と同じページに置く", .timeLimit(.minutes(1)))
    func notebookInputStaysWithItsOutput() async throws {
        func cell(_ type: String, _ source: String, outputs: String? = nil) -> String {
            let text = source.replacingOccurrences(of: "\"", with: "\\\"")
            let tail =
                outputs.map {
                    #", "execution_count": 1, "outputs": [{"output_type": "stream", "name": "stdout", "text": ["\#($0)\n"]}]"#
                } ?? ""
            return #"{"cell_type": "\#(type)", "metadata": {}, "source": ["\#(text)"]\#(tail)}"#
        }
        var cells: [String] = []
        for k in lines {
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\n\\n")
            cells.append(cell("markdown", filler))
            cells.append(cell("code", "print('HKC\(k)x')", outputs: "HKO\(k)x"))
            cells.append(cell("markdown", "\\\\newpage"))
        }
        let notebook =
            #"{"nbformat": 4, "nbformat_minor": 5, "metadata": {"language_info": {"name": "python"}}, "cells": ["#
            + cells.joined(separator: ",") + "]}"
        let paginator = WebPaginator()
        let renderer = DocumentRenderer(paginateWithResult: { try await paginator.paginate($0) })
        let document = try await renderer.prepare(
            DocumentSource(data: Data(notebook.utf8), format: .notebook), settings: try settings()
        ).logicalDocument
        let apart = lines.filter { k in
            let input = page(of: "HKC\(k)x", in: document)
            return input == nil || input != page(of: "HKO\(k)x", in: document)
        }
        #expect(apart == [], "\(apart.count) / \(lines.count) pages \(document.pageCount)")
    }

    /// A notebook of the cells as JSON objects, printed with the standard theme.
    private func renderNotebook(
        _ cells: [String], mode: HeadingKeepPasses.Mode = .correct
    ) async throws -> PDFDocument {
        let notebook =
            #"{"nbformat": 4, "nbformat_minor": 5, "metadata": {"language_info": {"name": "python"}}, "cells": ["#
            + cells.joined(separator: ",") + "]}"
        let paginator = WebPaginator()
        paginator.headingKeepMode = mode
        let renderer = DocumentRenderer(paginateWithResult: { try await paginator.paginate($0) })
        return try await renderer.prepare(
            DocumentSource(data: Data(notebook.utf8), format: .notebook), settings: try settings()
        ).logicalDocument
    }

    private func markdownCell(_ source: String) -> String {
        #"{"cell_type": "markdown", "metadata": {}, "source": ["\#(source)"]}"#
    }

    @Test("Notebook の出力が見出しで始まっても、短いコードのセルはその出力と同じページに置く", .timeLimit(.minutes(1)))
    func notebookInputStaysWithMarkdownOutput() async throws {
        var cells: [String] = []
        for k in lines {
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\n\\n")
            cells.append(markdownCell(filler))
            let output =
                ###"[{"output_type": "display_data", "metadata": {}, "data": {"text/markdown": ["## Result HKO\###(k)x\n\nThe result reads well."]}}]"###
            cells.append(
                #"{"cell_type": "code", "metadata": {}, "execution_count": 1, "source": ["show('HKC\#(k)x')"], "outputs": \#(output)}"#
            )
            cells.append(markdownCell("\\\\newpage"))
        }
        let document = try await renderNotebook(cells)
        let apart = lines.filter { k in
            let input = page(of: "HKC\(k)x", in: document)
            return input == nil || input != page(of: "HKO\(k)x", in: document)
        }
        #expect(apart == [], "\(apart.count) / \(lines.count) pages \(document.pageCount)")
    }

    @Test("出力のない Notebook のコードのセルは、次の Markdown のセルと組にしない", .timeLimit(.minutes(1)))
    func notebookInputWithoutOutputStays() async throws {
        var cells: [String] = []
        for k in lines {
            let filler = (0..<k).map { "Filler line \($0) of variant \(k)." }.joined(separator: "\\n\\n")
            cells.append(markdownCell(filler))
            cells.append(
                #"{"cell_type": "code", "metadata": {}, "execution_count": 1, "source": ["setup('HKC\#(k)x')"], "outputs": []}"#
            )
            let words = (0..<120).map { "word\($0 % 10)" }.joined(separator: " ")
            cells.append(markdownCell("Next cell HKN\(k)x \(words)"))
            cells.append(markdownCell("\\\\newpage"))
        }
        let plain = try await renderNotebook(cells, mode: .detect)
        let kept = try await renderNotebook(cells)
        // Where the input already shares the page of the filler above it, the correction leaves it there.
        let moved = lines.filter { k in
            let filler = "line \(k - 1) of variant \(k)."
            guard let input = page(of: "HKC\(k)x", in: plain), input == page(of: filler, in: plain) else {
                return false
            }
            return page(of: "HKC\(k)x", in: kept) != page(of: filler, in: kept)
        }
        #expect(moved == [])
    }

    @Test("見出しのための組み直しは、最初の印刷と同じ期限の中で組み、組むたびに時間を延ばさない", .timeLimit(.minutes(1)))
    func correctionsShareOneDeadline() async throws {
        let text = variants(lines) { "## Heading HKH\($0)x" }
        let (_, paginator) = try await render(text, settings: try settings())
        let report = try #require(paginator.headingKeepReports.last)
        try #require(report.extraPrints > 0)
        #expect(paginator.printDeadlines.count == 1 + report.extraPrints)
        #expect(paginator.printDeadlines.allSatisfy { $0 != nil && $0 == paginator.printDeadlines.first })
    }

    @Test("離れた見出しのない文書は一度だけ組む", .timeLimit(.minutes(1)))
    func keptDocumentPrintsOnce() async throws {
        let text = "## Heading\n\n" + (0..<6).map { "Paragraph \($0) of a short document." }.joined(separator: "\n\n")
        let (document, paginator) = try await render(text, settings: try settings())
        #expect(document.pageCount == 1)
        #expect(paginator.printStartCount == 1)
        #expect(paginator.headingKeepReports.last?.extraPrints == 0)
    }

    @Test("見出しを本文と離さない設定を切ると、見出しを測らない", .timeLimit(.minutes(1)))
    func switchedOff() async throws {
        var settings = try settings()
        settings.finish.breaks.keepsHeadingsWithText = false
        let (_, paginator) = try await render(variants(30...31) { "## Heading HKH\($0)x" }, settings: settings)
        #expect(paginator.headingKeepReports.isEmpty)
    }

    @Test("補正の印刷が期限に達しても、組めた最初の版で返す", .timeLimit(.minutes(1)))
    func failedCorrectionPrintKeepsTheFirstPrint() async throws {
        let text = variants(lines) { "## Heading HKH\($0)x" }
        let (detected, _) = try await render(text, settings: try settings(), mode: .detect)
        let (document, paginator) = try await render(text, settings: try settings()) { paginator in
            paginator.headingKeepFault = { step in
                if step == .print { throw WebPaginator.PaginationError.timedOut }
            }
        }
        let report = try #require(paginator.headingKeepReports.last)
        try #require((report.initial?.separated ?? 0) > 0)
        #expect(report.failed)
        #expect(report.final == report.initial)
        #expect(document.pageCount == detected.pageCount)
        #expect(separated(in: document) == separated(in: detected))
    }

    @Test("前の版に戻すための改ページの書き換えが期限に達しても、組めた版で返す", .timeLimit(.minutes(1)))
    func failedRestoreKeepsAPrintedVersion() async throws {
        let text = variants(lines) { "## Heading HKH\($0)x" }
        var applies = 0
        let (document, paginator) = try await render(text, settings: try settings()) { paginator in
            // Every added break looks as if it left most of a page empty, so the passes go back to the first print.
            var limits = HeadingKeep.Limits()
            limits.maximumPrecedingSpace = -1
            paginator.headingKeepLimits = limits
            paginator.headingKeepFault = { step in
                guard step == .apply else { return }
                applies += 1
                if applies == 2 { throw WebPaginator.PaginationError.timedOut }
            }
        }
        let report = try #require(paginator.headingKeepReports.last)
        try #require((report.initial?.separated ?? 0) > 0)
        #expect(report.failed)
        #expect(report.breaks.isEmpty)
        #expect(document.pageCount > 0)
    }

    @Test("設定で無視した改ページの印の後の本文も、見出しと一緒に置く本文として測る", .timeLimit(.minutes(1)))
    func ignoredPageBreakMarkerIsNotABreak() async throws {
        var settings = try settings()
        settings.finish.breaks.ignoredSyntaxes = [.pagebreak]
        let text = "## Heading\n\n<!-- pagebreak -->\n\nThe text that the heading introduces.\n"
        let (_, paginator) = try await render(text, settings: settings, mode: .detect)
        let initial = try #require(paginator.headingKeepReports.last?.initial)
        #expect(initial.groups == 1)
        #expect(initial.alone == 0)
        #expect(initial.together == 1)
    }

    @Test("LaTeX で前の版に戻ったときも、本文中のページ参照と目次の番号は刷ったページと合う", .timeLimit(.minutes(1)))
    func latexReturnKeepsReferencesTrue() async throws {
        let themes = try PrintThemeLibrary.load()
        // Plain sections of varied length (a page break would send the text to the LaTeX compositor); the first
        // pattern that leaves a heading at the foot of a page is used.
        for step in [7, 11, 13, 17] {
            let body = (0..<36).map { n in
                let sentence = "The measured value stays within the agreed band for this sample."
                let text = Array(repeating: sentence, count: 1 + (n * step) % 9).joined(separator: " ")
                return "\\section{Heading HKH\(n)x}\n\(text)\n"
            }.joined(separator: "\n")
            let tex = """
                \\documentclass{article}
                \\begin{document}
                \\tableofcontents
                See page \\pageref{sec:last} for the end.

                \(body)
                \\section{Last}\\label{sec:last}
                Done.
                \\end{document}
                """
            let source = DocumentSource(data: Data(tex.utf8), format: .latex)
            let info = DocumentRenderer().latexClassInfo(for: source)
            var settings = try settings()
            settings.theme = try #require(themes.first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
            let paginator = WebPaginator()
            // Every added break looks as if it left most of a page empty, so the passes go back to the first print.
            var limits = HeadingKeep.Limits()
            limits.maximumPrecedingSpace = -1
            paginator.headingKeepLimits = limits
            let renderer = DocumentRenderer(paginateWithResult: { try await paginator.paginate($0) })
            let document = try await renderer.prepare(source, settings: settings.forReadingLaTeX(info))
                .logicalDocument
            let report = try #require(paginator.headingKeepReports.last)
            guard (report.initial?.separated ?? 0) > 0 else { continue }
            #expect(report.reused)
            let texts = (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" }
            let last = try #require(texts.indices.last { $0 > 0 && texts[$0].contains("Last") })
            let reference = try #require(texts.joined(separator: "\n").firstMatch(of: /See page (\d+)/))
            #expect(Int(reference.1) == last + 1)
            // The contents can run over more than one page, and only its lines end with a page number; a section's
            // heading is its token's last occurrence.
            for line in texts.joined(separator: "\n").split(separator: "\n") {
                guard let entry = line.firstMatch(of: /Heading (HKH\d+x)\D*?(\d+)$/) else { continue }
                let found = texts.indices.last { texts[$0].contains(String(entry.1)) }
                #expect(found.map { $0 + 1 } == Int(entry.2))
            }
            return
        }
        Issue.record("No pattern left a heading at the foot of a page")
    }
}
