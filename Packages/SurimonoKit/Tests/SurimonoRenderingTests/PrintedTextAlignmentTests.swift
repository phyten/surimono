import Foundation
import PDFKit
import Testing

@testable import SurimonoRendering

/// The DOM and printed texts are given as already folded strings; no PDF is involved.
struct PrintedTextAlignmentTests {
    private func placements(_ dom: String, _ paper: String) throws -> [Int32] {
        try PrintedTextAlignment.placements(dom: Array(dom.utf16), paper: Array(paper.utf16))
    }

    /// The printed index where each occurrence of `word` in `dom` landed, nil where it is not placed.
    private func landing(of word: String, occurrence: Int, in dom: String, _ result: [Int32]) -> Int32? {
        var from = dom.startIndex
        var found: Range<String.Index>?
        for _ in 0...occurrence {
            found = dom.range(of: word, range: from..<dom.endIndex)
            guard let found else { return nil }
            from = found.upperBound
        }
        guard let found else { return nil }
        let offset = dom.utf16.distance(from: dom.startIndex, to: found.lowerBound)
        return result[offset] >= 0 ? result[offset] : nil
    }

    @Test("印字で 1 文字欠けた語の後も、続く本文の位置が決まる")
    func lostLetterIsTolerated() throws {
        let dom = "filler line zero filler line one filler line two"
        let paper = "filer line zero filer line one filer line two"
        let result = try placements(
            dom.replacingOccurrences(of: " ", with: ""), paper.replacingOccurrences(of: " ", with: ""))
        let folded = dom.replacingOccurrences(of: " ", with: "")
        #expect(landing(of: "linetwo", occurrence: 0, in: folded, result) != nil)
        #expect(result.filter { $0 >= 0 }.count * 10 >= folded.utf16.count * 7)
    }

    @Test("繰り返す語と読み順の入れ替わりでは、別の出現に対応づけずに位置を決めない")
    func repeatedTermIsNotPlacedOnAnotherOccurrence() throws {
        // DOM: a term list whose definitions are printed after all the terms (a grid of terms and definitions),
        // then a heading-like term repeated further on.
        let dom = "firstterm" + "firstdefinition" + "repeatedterm" + "bodytwo" + "repeatedterm" + "bodytwo"
        let paper = "firstterm" + "repeatedterm" + "firstdefinition" + "bodytwo" + "repeatedterm" + "bodytwo"
        let result = try placements(dom, paper)
        let firstRepeat = landing(of: "repeatedterm", occurrence: 0, in: dom, result)
        // Placed at most on its own printed occurrence (index 9), never on the later one (index 43).
        #expect(firstRepeat == nil || firstRepeat == 9)
    }

    @Test("同じ語の見出しが隣のページにもあるときは、両方向が同じ出現に決めても見出しのページを決めない")
    func repeatedHeadingHasNoCertainPage() throws {
        let dom = Array(("opening" + "heading" + "uniquetext" + "heading" + "bodytwo" + "closing").utf16)
        let first = Array(("opening" + "uniquetext" + "heading").utf16)
        let second = Array(("bodytwo" + "heading" + "closing").utf16)
        let alignment = try PrintedTextAlignment(
            document: PDFDocument(), dom: dom, paper: first + second,
            pages: first.map { _ in 0 } + second.map { _ in 1 }, offsets: (first + second).indices.map(Int32.init))
        // The second heading's own page is the second; never the first page's occurrence.
        let page = alignment.certainPage(of: 24..<31)
        #expect(page == nil || page == 1)
        // Text found once on the pages around it still has its page.
        #expect(alignment.certainPage(of: 14..<24) == 0)
    }

    @Test("図の中の語のように本文から離れた所にある同じ語は、見出しのページを決める妨げにしない")
    func distantCopyDoesNotBlock() throws {
        let filler = String(repeating: "q", count: 12)
        let dom = Array(("intro" + "term" + "definitiontext" + "outro" + "tail").utf16)
        let first = Array(("intro" + "term" + "definitiontext").utf16)
        // A diagram's label, printed but not in the DOM's text, far from any text near the term.
        let second = Array((filler + "labelterm" + filler + "outro" + "tail").utf16)
        let alignment = try PrintedTextAlignment(
            document: PDFDocument(), dom: dom, paper: first + second,
            pages: first.map { _ in 0 } + second.map { _ in 1 }, offsets: (first + second).indices.map(Int32.init))
        #expect(alignment.certainPage(of: 5..<9) == 0)
    }

    @Test("太字の語が読み順の外に印字されて位置が決まらなくても、前後のページに1つだけある印字から語のページを決める")
    func unplacedTermIsFoundOnTheNeighbouringPages() throws {
        // A bold term of a glossary, extracted at the top of its page instead of before its definition; the same
        // word in the body is that text's own copy.
        let dom = Array(("bodyabouttheacceptedterm" + "previousdefinition" + "acceptedterm" + "itsowndefinition").utf16)
        let first = Array(("acceptedterm" + "bodyabouttheacceptedterm" + "previousdefinition").utf16)
        let second = Array("itsowndefinition".utf16)
        let alignment = try PrintedTextAlignment(
            document: PDFDocument(), dom: dom, paper: first + second,
            pages: first.map { _ in 0 } + second.map { _ in 1 }, offsets: (first + second).indices.map(Int32.init))
        let term = 42..<54
        #expect(alignment.page(of: term.lowerBound) == nil)
        #expect(alignment.unplacedPage(of: term, pages: 0...1) == 0)
        // Two loose copies on the pages leave the page unknown.
        let doubled = Array(("acceptedterm" + "acceptedterm" + "bodyabouttheacceptedterm" + "previousdefinition").utf16)
        let other = Array("itsowndefinition".utf16)
        let ambiguous = try PrintedTextAlignment(
            document: PDFDocument(), dom: dom, paper: doubled + other,
            pages: doubled.map { _ in 0 } + other.map { _ in 1 }, offsets: (doubled + other).indices.map(Int32.init))
        #expect(ambiguous.page(of: term.lowerBound) == nil)
        #expect(ambiguous.unplacedPage(of: term, pages: 0...1) == nil)
    }

    @Test("前のページの末尾と次のページの先頭に分かれた文字は、1 つの語の写しとして採らない")
    func looseCopyStaysOnOnePage() {
        let paper = Array("bodyxy".utf16)
        let owners = [Int32](repeating: -1, count: paper.count)
        let split: [Int32] = [0, 0, 0, 0, 0, 1]
        let whole: [Int32] = [0, 0, 0, 0, 1, 1]
        let term = Array("xy".utf16)[...]
        #expect(PrintedTextAlignment.looseCopy(of: term, in: paper, owners: owners, pages: split, within: 0..<6) == nil)
        #expect(PrintedTextAlignment.looseCopy(of: term, in: paper, owners: owners, pages: whole, within: 0..<6) == 4)
    }
}
