import SwaTex
import Testing

@testable import SurimonoFormats

struct DisplayLinesMathTests {
    @Test(arguments: [#"\displaylines{a\cr b}"#, #"\displaylines{a\cr b\cr}"#])
    func unnumberedRows(source: String) throws {
        let html = try #require(MathRenderer.html(source, display: true))
        #expect(html.contains("<svg"))
        let input = try #require(AppMathInput.prepare(source, definitions: "")?.input)
        let expected = #"\begin{gathered}a\\b\end{gathered}"#
        #expect(try svg(input) == svg(expected))
    }

    @Test func nestedEnvironment() throws {
        let source = #"\displaylines{\begin{matrix}a&b\\c&d\end{matrix}\cr e}"#
        let expected = #"\begin{gathered}\begin{matrix}a&b\\c&d\end{matrix}\\e\end{gathered}"#
        let input = try #require(AppMathInput.prepare(source, definitions: "")?.input)
        #expect(try svg(input) == svg(expected))
    }

    @Test func displayInDocumentWithFill() {
        let source = #"""
            \documentclass{article}
            \newcommand{\norm}[1]{\lVert #1 \rVert}
            \begin{document}
            $$\displaylines{\norm{x}^2\hfill \cr\hfill {}\leq\norm{y}^2.}$$
            \end{document}
            """#
        let page = LaTeXConverter.convert(source)
        #expect(page.readingIssues.isEmpty)
        #expect(page.body.contains("<svg"))
    }

    @Test func documentDefinitionTakesPriority() throws {
        let source = #"\displaylines{x}"#
        let input = try #require(
            AppMathInput.prepare(source, definitions: #"\def\displaylines#1{#1+1}"#)?.input)
        #expect(try svg(input) == svg("x+1"))
    }

    private func svg(_ input: String) throws -> String {
        try #require(
            MathRenderer.renderParsed(parseLaTeX(input), source: "f", original: "f", display: true))
    }
}
