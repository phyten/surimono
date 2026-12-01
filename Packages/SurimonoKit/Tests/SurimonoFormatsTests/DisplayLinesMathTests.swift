import SwaTex
import Testing

@testable import SurimonoFormats

struct DisplayLinesMathTests {
    @Test(
        "\\displaylines の外側の \\cr を行の区切りにして、各行を中央にそろえた複数行の式にする",
        arguments: [#"\displaylines{a\cr b}"#, #"\displaylines{a\cr b\cr}"#])
    func unnumberedRows(source: String) throws {
        let html = try #require(MathRenderer.html(source, display: true))
        #expect(html.contains("<svg"))
        let input = try #require(AppMathInput.prepare(source, definitions: "")?.input)
        let expected = #"\begin{gathered}a\\b\end{gathered}"#
        #expect(try svg(input) == svg(expected))
    }

    @Test(
        "\\displaylines の角括弧で始まる行は行間の指定にならず、角括弧も中身もそのまま組む",
        arguments: [
            (#"\displaylines{a=b\cr [x]=y}"#, #"\begin{gathered}a=b\\\lbrack x]=y\end{gathered}"#),
            (#"\displaylines{a=b\cr[x]=y}"#, #"\begin{gathered}a=b\\\lbrack x]=y\end{gathered}"#),
            (#"\displaylines{a\cr b\cr [2pt]=c}"#, #"\begin{gathered}a\\b\\\lbrack 2pt]=c\end{gathered}"#),
        ])
    func rowStartingWithBracket(source: String, expected: String) throws {
        let input = try #require(AppMathInput.prepare(source, definitions: "")?.input)
        #expect(try svg(input) == svg(expected))
    }

    @Test(
        "\\displaylines の行頭の命令が角括弧に展開されても行間の指定にならない",
        arguments: [
            (
                #"\newcommand{\interval}[2]{[#1,#2]}"#, #"\displaylines{a\cr \interval{0}{1}}"#,
                #"\begin{gathered}a\\\lbrack 0,1]\end{gathered}"#
            ),
            (
                #"\newcommand{\iv}{[0,1]}"#, #"\displaylines{a\cr \iv}"#,
                #"\begin{gathered}a\\\lbrack 0,1]\end{gathered}"#
            ),
        ])
    func rowStartingWithMacroBracket(definitions: String, source: String, expected: String) throws {
        let input = try #require(AppMathInput.prepare(source, definitions: definitions)?.input)
        #expect(try svg(input) == svg(expected))
    }

    @Test("\\displaylines の中の行列の行の区切りは変えない")
    func nestedEnvironment() throws {
        let source = #"\displaylines{\begin{matrix}a&b\\c&d\end{matrix}\cr e}"#
        let expected = #"\begin{gathered}\begin{matrix}a&b\\c&d\end{matrix}\\e\end{gathered}"#
        let input = try #require(AppMathInput.prepare(source, definitions: "")?.input)
        #expect(try svg(input) == svg(expected))
    }

    @Test("文書の $$ の中の \\displaylines は \\hfill と利用者の命令があっても読み取りの問題にならない")
    func displayInDocumentWithFill() {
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

    @Test("文書が定義した \\displaylines を内蔵の読み方より優先する")
    func documentDefinitionTakesPriority() throws {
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
