import Foundation
import SwaTex
import Testing

@testable import SurimonoFormats

/// A document's math definitions are expanded before SwaTex reads a formula, so they only matter to the
/// formulas that use them, and a document can give a SwaTex name a meaning of its own.
struct MathDefinitionTests {
    private func convert(_ preamble: String, _ body: String) -> HTMLFragment {
        LaTeXConverter.convert(
            #"\documentclass{article}"# + preamble + #"\begin{document}"# + body + #"\end{document}"#)
    }

    private func formulas(_ html: String) -> Int { html.components(separatedBy: "<svg ").count - 1 }

    @Test("前置きに読めない定義があっても、それを使わない式は描く")
    func unreadableDefinitionIsLocal() {
        for preamble in [
            #"\let\Bbbk\relax"#,
            #"\def\thebibliography{\DeclareRobustCommand{\VAN}[3]{##3}\VANthebibliography}"#,
            #"\def\tablerow#1\\{#1\crcr}"#,
            #"\def\unclosedmark{x"# + "\n}",
        ] {
            let fragment = convert(preamble, #"$x+\alpha$ and $\sum_i a_i$"#)
            #expect(!fragment.body.contains("math-error"), "\(preamble)")
            #expect(formulas(fragment.body) == 2, "\(preamble)")
            #expect(!fragment.readingIssues.contains("LaTeX expansion limit reached"), "\(preamble)")
        }
        // The formula that does use it keeps its source, and says why.
        let fragment = convert(#"\def\odd{\verb|x|}\let\copied=\odd"#, #"$\copied+1$ and $x+\alpha$"#)
        #expect(fragment.body.contains(#"class="math-error">$\copied+1$"#))
        #expect(formulas(fragment.body) == 1)
    }

    @Test("SwaTex に同じ名前がある命令を文書が定義し直すと、文書の定義で描く")
    func documentMeaningWins() throws {
        let fragment = convert(
            #"""
            \newcommand{\Z}{\mathbb{Z}}\newcommand{\H}{\mathcal{H}}\renewcommand{\phi}{\varphi}
            \newcommand{\bm}[1]{\boldsymbol{#1}}\renewcommand{\leq}{\leqslant}\def\S{\mathbb{S}}
            """#,
            #"$n\in\Z$ $\H$ $\phi$ $\bm{x}$ $a\leq b$ $\S^1$"#)
        #expect(!fragment.body.contains("math-error"))
        #expect(formulas(fragment.body) == 6)
        #expect(!fragment.readingIssues.contains("LaTeX expansion limit reached"))
        // The same SVG as writing the document's meaning directly, apart from the accessible label.
        for (formula, meaning) in [
            (#"\Z"#, #"\mathbb{Z}"#), (#"\phi"#, #"\varphi"#), (#"a\leq b"#, #"a\leqslant b"#),
            (#"\bm{x}"#, #"\boldsymbol{x}"#),
        ] {
            let definitions =
                #"\def\Z{\mathbb{Z}}\def\phi{\varphi}\def\leq{\leqslant}\def\bm#1{\boldsymbol{#1}}"#
            let input = try #require(AppMathInput.prepare(formula, definitions: definitions)?.input)
            #expect(input == meaning, "\(formula)")
        }
    }

    @Test("SwaTex の命令の中で文書が定義し直した名前は、文書の意味で読む")
    func builtinTemplateUsesDocumentMeaning() throws {
        // KaTeX's \R is \mathbb{R}; a document that redefined \mathbb changes \R too, as in LaTeX.
        let input = try #require(
            AppMathInput.prepare(#"\R"#, definitions: #"\def\mathbb#1{\mathbf{#1}}"#)?.input)
        #expect(input == #"\mathbf{R}"#)
    }

    @Test("文書に定義があっても、SwaTex が知っている普通の命令を含む式は描く")
    func ordinaryCommandsWithDefinitions() {
        let fragment = convert(
            #"\newcommand{\foo}{x}"#,
            #"""
            $\foo\big(\widetilde{a}+\widehat{b}\big)$ $\dot y\notin\binom{n}{k}$ $\underset{a}{\arg\max}\,\substack{i\\j}$
            $\displaystyle\coloneqq\xrightarrow{f}$ $a\pmod{n}$ $f\colon A\to B$ $\mathscr{L}$ ${\cal C}{\bf v}$
            \begin{equation}\foo=\Bigl[\bigl(a\bigr)\Bigr]\nonumber\end{equation}
            """#)
        #expect(!fragment.body.contains("math-error"))
        #expect(formulas(fragment.body) == 9)
    }

    @Test("SwaTex にない命令のうち、同じ形の命令がある物は書き換えて描く")
    func compatibilityRewrites() throws {
        let fragment = convert(
            "",
            #"$x\mbox{ if } y$ $\mathbbm{1}$ $\mathds{R}$ $\Tilde{x}$ $\Vec{v}$ $x\textsuperscript{th}$ $x\textsubscript{i}$"#
        )
        #expect(!fragment.body.contains("math-error"))
        #expect(formulas(fragment.body) == 7)
        #expect(AppMathInput.prepare(#"\mathbbm{1}"#, definitions: "")?.input == #"\mathbb{1}"#)
        #expect(AppMathInput.prepare(#"\Tilde{x}"#, definitions: "")?.input == #"\tilde{x}"#)
        // A document's own definition of the name comes first.
        #expect(
            AppMathInput.prepare(#"\mathbbm{1}"#, definitions: #"\def\mathbbm#1{\mathbf{#1}}"#)?.input
                == #"\mathbf{1}"#)
        // physics' \abs has no fixed meaning to write it as; it keeps its source.
        #expect(convert("", #"$\abs{x}$"#).body.contains("math-error"))
    }

    @Test("引数として展開せずに読まれる位置のマクロは、SwaTex と同じ意味になるよう括って展開する")
    func unexpandedArguments() throws {
        let definitions = #"\def\half{{1}{2}}\def\word{ab}"#
        // \frac takes \half as its whole numerator, as TeX does.
        #expect(AppMathInput.prepare(#"\frac\half b"#, definitions: definitions)?.input == #"\frac{{1}{2}}b"#)
        // ^ reads its argument with expansion: only the first token of \word is raised.
        #expect(AppMathInput.prepare(#"x^\word"#, definitions: definitions)?.input == "x^ab")
        // An optional argument is looked for without expansion: a macro there is not one.
        #expect(
            AppMathInput.prepare(#"\sqrt\word"#, definitions: definitions)?.input == #"\sqrt ab"#)
        // A macro taking arguments cannot be an unexpanded argument by itself.
        #expect(AppMathInput.prepare(#"\frac\pick{a}{b}"#, definitions: #"\def\pick#1{#1}"#) == nil)
    }

    @Test("引数の中で同じマクロをもう一度使う定義は、再帰とみなさずに展開する")
    func nestedInArgument() throws {
        let definitions = #"\def\ensuremath#1{#1}\def\Q{\ensuremath{\mathcal{Q}}}\def\Qq{\ensuremath{\Q_q}}"#
        #expect(
            AppMathInput.prepare(#"\Qq\in\bigstar"#, definitions: definitions)?.input == #"\mathcal{Q}_q\in\bigstar"#)
        // A body that reaches its own name is still recursive.
        #expect(AppMathInput.prepare(#"\loopy"#, definitions: #"\def\loopy{\ensuremath{\loopy}}"#) == nil)
    }

    @Test("どの式も、定義の展開と描画の上限を超えない")
    func limitsStay() {
        let copy = #"\def\copy#1{#1#1}"#
        let deep = String(repeating: #"\copy{"#, count: 14) + "x" + String(repeating: "}", count: 14)
        #expect(AppMathInput.prepare(deep, definitions: copy) == nil)
        let long = String(repeating: "x", count: MathExpansion.maximumBytes + 1)
        #expect(AppMathInput.prepare(#"\copy{a}"# + long, definitions: copy) == nil)
        func name(_ level: Int) -> String { #"\m"# + String(repeating: "i", count: level) }
        func chain(_ depth: Int) -> String {
            (1..<depth).map { #"\def"# + name($0) + "{" + name($0 + 1) + "}" }.joined()
                + #"\def"# + name(depth) + "{x}"
        }
        #expect(AppMathInput.prepare(#"\mi"#, definitions: chain(32)) != nil)
        #expect(AppMathInput.prepare(#"\mi"#, definitions: chain(33)) == nil)
    }
}
