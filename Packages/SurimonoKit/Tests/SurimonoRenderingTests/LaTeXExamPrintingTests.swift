import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
struct LaTeXExamPrintingTests {
    @Test("解答の途中に listing があっても、短い解答全体を一つの段に置く", .timeLimit(.minutes(1)))
    func solutionKeepsListing() async throws {
        for count in [38, 42] {
            let filler = (1...count).map { "Filler \($0) before the answer.\\par " }.joined()
            let tex = #"""
                \documentclass[a4paper,11pt,twocolumn]{exam}\usepackage{listings}\printanswers
                \begin{document}
                \#(filler)
                \begin{questions}\question Explain the record.
                \begin{solution}
                AnswerStart. The following lines record the observations.
                \begin{lstlisting}[frame=single]
                RecordStart
                RecordMiddle
                RecordEnd
                \end{lstlisting}
                AnswerEnd.
                \end{solution}\end{questions}\end{document}
                """#
            let pdf = try await printed(tex)
            let places = try ["AnswerStart", "RecordStart", "RecordEnd", "AnswerEnd"].map {
                try place(of: $0, in: pdf, columns: true)
            }
            #expect(Set(places).count == 1, "\(count) lines: \(places)")
        }
    }

    @Test("exam の小問の番号は (b) も本文と同じ行に置き、採点表の語を途中で折らない", .timeLimit(.minutes(1)))
    func partLabelsAndGradeTable() async throws {
        let questions = (1...12).map { index in
            #"\question[10] Question \#(index) about the folded strip."#
                + #"\begin{parts}\part Alpha step \#(index).\part Bravo step \#(index).\part Charlie step \#(index).\end{parts}"#
        }.joined(separator: "\n")
        let tex = #"""
            \documentclass[a4paper,11pt]{exam}
            \begin{document}
            \gradetable[h][questions]
            \begin{questions}
            """# + questions + #"""
                \end{questions}
                \end{document}
                """#
        let document = try await printed(tex)
        let rows = (0..<document.pageCount).compactMap(document.page(at:)).flatMap(lines(on:))
        for index in 1...12 {
            #expect(rows.contains { $0.hasPrefix("(b)") && $0.contains("Bravo step \(index)") }, "part (b) of \(index)")
        }
        for word in ["Question:", "Points:", "Score:", "Total"] {
            #expect(rows.contains { $0.hasPrefix(word) }, "\(word) must stay whole")
        }
    }

    @Test("小問の後の解答の空きがページに入らないときは、最後の小問と一緒に送り、\\newpage の前に空のページを作らない", .timeLimit(.minutes(2)))
    func solutionSpaceTravelsWithTheLastPart() async throws {
        var empty: [Int] = []
        var lastPages: Set<Int> = []
        // Each count of parts moves the answer space by one line, so some count puts it past the page's foot.
        for count in 24...34 {
            let parts = (1...count).map { #"\part Step \#($0) of the folded strip."# }.joined()
            let tex = #"""
                \documentclass[a4paper,11pt]{exam}
                \begin{document}
                \begin{questions}
                \question[10] Folding.
                \begin{parts}
                """# + parts + #"""
                    \end{parts}
                    \begin{solution}[28mm]
                    Hidden answer.
                    \end{solution}
                    \newpage
                    \question[10] Gluing the rail.
                    \end{questions}
                    \end{document}
                    """#
            let document = try await printed(tex)
            if let last = document.findString("Step \(count) of", withOptions: []).first?.pages.first {
                lastPages.insert(document.index(for: last))
            }
            let blank = (0..<document.pageCount).contains { index in
                (document.page(at: index)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            if blank { empty.append(count) }
        }
        #expect(lastPages.count > 1)
        #expect(empty == [])
    }

    /// The plain document uses WebKit's pagination. A footnote or two columns send it through the LaTeX flow.
    enum Route: String, CaseIterable, CustomTestStringConvertible {
        case plain, footnote, twoColumns
        var testDescription: String { rawValue }
        var options: String { self == .twoColumns ? "a4paper,11pt,twocolumn" : "a4paper,11pt" }
        var note: String { self == .footnote ? #"\footnote{Bench note.}"# : "" }
    }

    @Test(
        "ページや段の残りに入らない短い exam の解答は、連続していてもそれぞれ枠を途中で切らずに送る",
        .timeLimit(.minutes(1)), arguments: Route.allCases)
    func shortSolutionsMoveWhole(route: Route) async throws {
        var split: [String] = []
        var places: Set<String> = []
        let sentence = "The workshop records an unmatched label separately."
        // Each filler line moves the frames down by one line, so some count puts each across an edge.
        for count in stride(from: 34, through: 52, by: 3) {
            let filler = (1...count).map { "Filler line \($0) keeps the frame low.\\par " }.joined()
            // Marks such as QA1 are not hyphenated, so each stays findable as one word.
            let solutions = ["A", "B"].map { name in
                #"\begin{solution}"# + "Q\(name)1. " + Array(repeating: sentence, count: 6).joined(separator: " ")
                    + " Q\(name)2." + #"\end{solution}"#
            }.joined(separator: "\n")
            let tex = #"""
                \documentclass[\#(route.options)]{exam}
                \printanswers
                \begin{document}
                Bench text\#(route.note).
                """# + filler + #"""
                    \begin{questions}
                    \question Explain the bench record.
                    """# + solutions + #"""
                    \end{questions}
                    \end{document}
                    """#
            let document = try await printed(tex)
            for name in ["A", "B"] {
                let found = try ["Q\(name)1", "Q\(name)2"].map {
                    try place(of: $0, in: document, columns: route == .twoColumns)
                }
                places.insert(found[0])
                if found[0] != found[1] { split.append("\(count) lines: \(name) \(found)") }
            }
        }
        #expect(places.count > 1, "some filler count must move a solution")
        #expect(split == [])
    }

    @Test(
        "1 段より長い exam の解答は縮めずに行の境目で分けて続ける", .timeLimit(.minutes(1)),
        arguments: Route.allCases)
    func longSolutionSplits(route: Route) async throws {
        let marks = (1...70).map { String(format: "Q%03d", $0) }
        let text = marks.map { "\($0) The workshop records an unmatched label separately." }.joined(separator: " ")
        let tex = #"""
            \documentclass[\#(route.options)]{exam}
            \printanswers
            \begin{document}
            Bench text\#(route.note).
            \begin{questions}
            \question Explain the bench record.
            \begin{solution}
            \#(text)
            \end{solution}
            \end{questions}
            \end{document}
            """#
        let document = try await printed(tex)
        let printed = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
        #expect(printed.matches(of: /Q\d{3}/).map { String($0.output) } == marks)
        let first = try #require(document.findString("Q001", withOptions: []).first)
        let last = try #require(document.findString("Q070", withOptions: []).first)
        let firstPage = try #require(first.pages.first)
        let lastPage = try #require(last.pages.first)
        #expect(document.index(for: lastPage) > document.index(for: firstPage))
        // A whole-box shrink would reduce the type; split lines keep their natural height.
        #expect(abs(first.bounds(for: firstPage).height - last.bounds(for: lastPage).height) < 0.5)
    }

    @Test(
        "段の境目へ送った短い exam の解答は、枠の上辺と下辺と内側の空きも一緒に送る", .timeLimit(.minutes(1)),
        arguments: [Route.footnote, .twoColumns])
    func movedSolutionKeepsFrame(route: Route) async throws {
        var missing: [String] = []
        var moved = 0
        let sentence = "The workshop records an unmatched label separately."
        for count in stride(from: 34, through: 52, by: 3) {
            let filler = (1...count).map { "Filler line \($0) keeps the frame low.\\par " }.joined()
            let tex = #"""
                \documentclass[\#(route.options)]{exam}
                \printanswers
                \begin{document}
                Bench text\#(route.note).
                """# + filler + #"""
                    \begin{questions}
                    \question Explain the bench record.
                    \begin{solution}
                    QA1. \#(Array(repeating: sentence, count: 6).joined(separator: " ")) QA2.
                    \end{solution}
                    Closing text after the frame.
                    \end{questions}
                    \end{document}
                    """#
            let document = try await printed(tex)
            let open = try place(of: "QA1", in: document, columns: route == .twoColumns)
            if open != (try place(of: "Filler line \(count) ", in: document, columns: route == .twoColumns)) {
                moved += 1
            }
            let close = try place(of: "QA2", in: document, columns: route == .twoColumns)
            if open != close { missing.append("\(count) lines: QA1 \(open), QA2 \(close)") }
            let first = try #require(document.findString("QA1", withOptions: []).first)
            let last = try #require(document.findString("QA2", withOptions: []).first)
            let page = try #require(first.pages.first)
            let image = try bitmap(page)
            // Search only the frame's own column, so a rule in the neighbouring column cannot stand in.
            let width = page.bounds(for: .mediaBox).width
            let columns: ClosedRange<CGFloat> =
                route != .twoColumns
                ? 0...width : first.bounds(for: page).midX < width / 2 ? 0...width / 2 : width / 2...width
            // PDF y grows upwards; the frame's rules lie beyond the 0.5em padding around the text.
            let top = image.rule(from: first.bounds(for: page).maxY, upwards: true, across: columns)
            let bottom = image.rule(from: last.bounds(for: page).minY, upwards: false, across: columns)
            if !(top.map { $0 > 2 } ?? false) || !(bottom.map { $0 > 2 } ?? false) {
                missing.append(
                    "\(count) lines: top \(top.map { "\($0)" } ?? "none"), bottom \(bottom.map { "\($0)" } ?? "none")")
            }
        }
        #expect(moved > 0, "some filler count must move the frame")
        #expect(missing == [])
    }

    @Test(
        "枠の中の脚注まで含めると段に入らない exam の解答は、直前の見出しも数えて、行の境目で分けて組み上げる",
        .timeLimit(.minutes(1)), arguments: [false, true])
    func solutionWithFootnoteFallsBackToLines(afterHeading: Bool) async throws {
        let note = Array(repeating: "The bench note explains how each label was matched to its shelf.", count: 12)
            .joined(separator: " ")
        var fallbacks: [Int] = []
        // Around a page of solution text, some lengths fit the column with the note but not with the headings too.
        for count in stride(from: 50, through: 62, by: 1) {
            let body = (1...count).map { "QS\($0) The workshop records an unmatched label separately." }
                .joined(separator: " ")
            let tex = #"""
                \documentclass[a4paper,11pt]{exam}
                \printanswers
                \begin{document}
                \#(afterHeading ? #"\section{Bench record}\subsection{Shelf labels}\subsubsection{Matching}"# : #"\begin{questions}\question Explain the bench record."#)
                \begin{solution}
                \#(body) Closing mark\footnote{\#(note)}.
                \end{solution}
                \#(afterHeading ? "" : #"\end{questions}"#)
                \end{document}
                """#
            let info = LaTeXConverter.documentClassInfo(tex)
            let theme = try #require(
                PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
            var settings = RenderSettings(
                layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
                options: PrintOptions().defaults(for: .latex))
            settings.applyLaTeXPage(info)
            let result = try await DocumentRenderer().prepare(
                DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
            // The LaTeX flow must complete instead of falling back to the plain print.
            if result.issues.contains(where: { $0.id == "latex-flow-fallback" }) { fallbacks.append(count) }
            let text = (0..<result.logicalDocument.pageCount).compactMap { result.logicalDocument.page(at: $0)?.string }
                .joined(separator: "\n")
            #expect(text.matches(of: /QS\d+/).count == count)
        }
        #expect(fallbacks == [])
    }

    @Test("見出しに脚注があるとき、その脚注も数えて、入らない exam の解答は行の境目で分けて組み上げる", .timeLimit(.minutes(1)))
    func solutionAfterNotedHeadingFallsBackToLines() async throws {
        let note = Array(repeating: "The bench note explains how each label was matched to its shelf.", count: 12)
            .joined(separator: " ")
        var fallbacks: [Int] = []
        // Some lengths fit the column with the heading but not with the heading's own note as well.
        for count in stride(from: 58, through: 70, by: 1) {
            let body = (1...count).map { "QS\($0) The workshop records an unmatched label separately." }
                .joined(separator: " ")
            let tex = #"""
                \documentclass[a4paper,11pt]{exam}
                \printanswers
                \begin{document}
                \section[Bench]{Bench record\footnote{\#(note)}}
                \begin{solution}
                \#(body) Closing mark.
                \end{solution}
                \end{document}
                """#
            let info = LaTeXConverter.documentClassInfo(tex)
            let theme = try #require(
                PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
            var settings = RenderSettings(
                layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
                options: PrintOptions().defaults(for: .latex))
            settings.applyLaTeXPage(info)
            let result = try await DocumentRenderer().prepare(
                DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings)
            if result.issues.contains(where: { $0.id == "latex-flow-fallback" }) { fallbacks.append(count) }
        }
        #expect(fallbacks == [])
    }

    private struct Bitmap {
        let width: Int
        let height: Int
        let scale: CGFloat
        let bytes: [UInt8]

        /// Distance in points from `y` (PDF coordinates) to the first row at least 30% dark across `columns`.
        func rule(from y: CGFloat, upwards: Bool, across columns: ClosedRange<CGFloat>) -> CGFloat? {
            let start = Int((CGFloat(height) / scale - y) * scale)
            let xs = max(0, Int(columns.lowerBound * scale))..<min(width, Int(columns.upperBound * scale))
            for step in 1...Int(25 * scale) {
                let row = upwards ? start - step : start + step
                guard row >= 0, row < height else { return nil }
                var dark = 0
                for x in xs {
                    let offset = (row * width + x) * 4
                    if Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2]) < 3 * 180 { dark += 1 }
                }
                if dark * 10 > xs.count * 3 { return CGFloat(step) / scale }
            }
            return nil
        }
    }

    private func bitmap(_ page: PDFPage) throws -> Bitmap {
        let box = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2
        let width = Int(box.width * scale)
        let height = Int(box.height * scale)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { raw in
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(
                CGContext(
                    data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: context)
        }
        // CGContext rows start at the top of the buffer for this bitmap layout.
        return Bitmap(width: width, height: height, scale: scale, bytes: bytes)
    }

    /// The page and, on a two-column page, the column that hold a word.
    private func place(of word: String, in document: PDFDocument, columns: Bool) throws -> String {
        let selection = try #require(document.findString(word, withOptions: []).first, "\(word)")
        let page = try #require(selection.pages.first)
        let column = !columns ? "" : selection.bounds(for: page).midX < page.bounds(for: .mediaBox).midX ? "L" : "R"
        return "\(document.index(for: page))\(column)"
    }

    private func lines(on page: PDFPage) -> [String] {
        (page.selection(for: page.bounds(for: .mediaBox))?.selectionsByLine() ?? []).compactMap { line in
            let text = (line.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }

    private func printed(_ tex: String) async throws -> PDFDocument {
        let info = LaTeXConverter.documentClassInfo(tex)
        let theme = try #require(
            PrintThemeLibrary.load().first { $0.id == PrintThemeLibrary.defaultLaTeXStyle(for: info) })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
            options: PrintOptions().defaults(for: .latex))
        settings.applyLaTeXPage(info)
        return try await DocumentRenderer().prepare(
            DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings
        ).logicalDocument
    }
}
