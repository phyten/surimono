import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
struct LaTeXConferenceTitlePrintingTests {
    private let addresses =
        "ann.one@example.com, ben.two@example.com, cy.three@example.com, di.four@example.com, "
        + "ed.five@example.com, flo.six@example.com, gus.seven@example.com, hal.eight@example.com"

    @Test(
        "ACL の表題は著者欄に版面より長い行があっても紙の中央に刷り、箱の中の長い行は箱の幅で折り返す",
        .timeLimit(.minutes(1)),
        arguments: [false, true])
    func longBylineKeepsTitleOnPaper(boxed: Bool) async throws {
        // Without the box the addresses are one line wider than the page, as TeX's own overfull box would be.
        let line =
            boxed
            ? #"\begin{minipage}{0.93\textwidth}\centering\scriptsize\ttfamily \#(addresses)\end{minipage}"#
            : #"\texttt{\#(addresses.replacingOccurrences(of: " ", with: "~"))}"#
        let tex = #"""
            \documentclass[11pt]{article}
            \usepackage[final]{acl}
            \title{Short Bench Title}
            \author{Ann One \\ \#(line)}
            \begin{document}
            \maketitle
            Bench text.
            \end{document}
            """#
        let document = try await printed(tex)
        let page = try #require(document.page(at: 0))
        let paper = page.bounds(for: .mediaBox)
        let title = try #require(document.findString("Short Bench Title", withOptions: []).first)
        let author = try #require(document.findString("Ann One", withOptions: []).first)
        for box in [title.bounds(for: page), author.bounds(for: page)] {
            #expect(paper.contains(box), "\(box) \(paper)")
            // ACL's text block is centred on A4, so the title's centre is the paper's.
            #expect(abs(box.midX - paper.midX) < 3, "\(box) \(paper)")
        }
        if boxed {
            // The addresses wrap inside the box, so every one of them is printed on the paper.
            let last = try #require(document.findString("hal.eight@example.com", withOptions: []).first)
            let first = try #require(document.findString("ann.one@example.com", withOptions: []).first)
            #expect(paper.contains(last.bounds(for: page)))
            #expect(paper.contains(first.bounds(for: page)))
            // \scriptsize holds in the box rather than the style's 12pt for addresses (a 17pt glyph box).
            #expect(first.bounds(for: page).height < 14, "\(first.bounds(for: page))")
            #expect(first.bounds(for: page).midY > last.bounds(for: page).midY)
        }
    }

    @Test("ACL の同じ行で箱のない著者と箱のある著者を並べても、どちらも紙の中で重ならずに刷る", .timeLimit(.minutes(1)))
    func plainAuthorBesideBoxedAuthor() async throws {
        let tex = #"""
            \documentclass[11pt]{article}
            \usepackage[final]{acl}
            \title{Short Bench Title}
            \author{Zed Plain \\ Plain Lab \And Ann Boxed \\ \begin{minipage}{0.4\textwidth}\centering\ttfamily \#(addresses)\end{minipage}}
            \begin{document}
            \maketitle
            Bench text.
            \end{document}
            """#
        let document = try await printed(tex)
        let page = try #require(document.page(at: 0))
        let paper = page.bounds(for: .mediaBox)
        var boxes: [CGRect] = []
        for word in ["Zed Plain", "Plain Lab", "Ann Boxed"] {
            let found = try #require(document.findString(word, withOptions: []).first, "\(word)")
            boxes.append(found.bounds(for: page))
        }
        for box in boxes { #expect(paper.insetBy(dx: 50, dy: 0).contains(box), "\(box) \(paper)") }
        // The plain author sits in a column of its own, left of the boxed one, not at the page's edge.
        #expect(boxes[0].maxX < boxes[2].minX, "\(boxes)")
        #expect(abs(boxes[0].midX - boxes[1].midX) < 2, "\(boxes)")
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
