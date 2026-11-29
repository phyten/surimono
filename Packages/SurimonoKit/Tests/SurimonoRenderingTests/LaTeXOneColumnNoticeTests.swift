import Foundation
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
struct LaTeXOneColumnNoticeTests {
    @Test("1 段組の ICML の原稿でも、所属と同等貢献の注を 1 ページ目に刷る", .timeLimit(.minutes(1)))
    func oneColumnAffiliationNotice() async throws {
        let source = #"""
            \documentclass{article}\usepackage[accepted]{icml2024}
            \begin{document}\onecolumn
            \icmltitle{A Quiet Title}
            \icmlsetsymbol{equal}{*}
            \begin{icmlauthorlist}\icmlauthor{Ann Writer}{equal,inst}\icmlauthor{Bo Reader}{inst}\end{icmlauthorlist}
            \icmlaffiliation{inst}{Example Institute}
            \printAffiliationsAndNotice{\icmlEqualContribution}
            \begin{abstract}Short.\end{abstract}
            \section{Intro}Text of the paper.
            \end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let fragment = LaTeXConverter.convert(source)
        let html = HTMLDocumentBuilder.build(fragment: fragment, format: .latex, theme: theme)
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: PaperSize.letter.size, margins: .uniform(millimeters: 20),
            allowsJavaScript: false, composesLaTeXParagraphs: true, latexFlow: true, timeout: .seconds(20))
        let data = try #require(result.document.dataRepresentation())
        let pdf = try #require(PDFDocument(data: data))
        let text = try #require(pdf.page(at: 0)?.string)
        #expect(text.contains("A Quiet Title"))
        #expect(text.contains("Example Institute"))
        #expect(text.contains("Equal contribution"))
    }
}
