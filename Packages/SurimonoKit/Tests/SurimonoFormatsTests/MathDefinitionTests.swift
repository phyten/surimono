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
            #"$x\mbox{ if } y$ $\mathbbm{E}$ $\mathds{R}$ $\Tilde{x}$ $\Vec{v}$ $x\textsuperscript{th}$ $x\textsubscript{i}$"#
        )
        #expect(!fragment.body.contains("math-error"))
        #expect(formulas(fragment.body) == 7)
        #expect(AppMathInput.prepare(#"\mathbbm{R}"#, definitions: "")?.input == #"\mathbb{R}"#)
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

    @Test("マクロが任意引数の閉じ括弧を作る式は、引数の境界が変わるので原文で示す")
    func generatedOptionalCloser() {
        #expect(AppMathInput.prepare(#"\sqrt[\idx]{x}"#, definitions: #"\def\idx{2]}"#) == nil)
        // A bracket inside braces, or one the formula itself writes, keeps the boundary.
        #expect(AppMathInput.prepare(#"\sqrt[\idx]{x}"#, definitions: #"\def\idx{{2]}}"#) != nil)
        #expect(AppMathInput.prepare(#"\sqrt[\idx]{x}"#, definitions: #"\def\idx{3}"#)?.input == #"\sqrt[3]{x}"#)
    }

    @Test("\\char の数字に続くマクロは、文字コードに取り込まれうるので原文で示す")
    func charOperand() {
        let digit = #"\def\digit{1}"#
        for formula in [#"\char"41\digit"#, #"\char65\digit"#, #"\char'101\digit"#, #"\char`\digit"#] {
            #expect(AppMathInput.prepare(formula, definitions: digit) == nil, "\(formula)")
        }
        #expect(AppMathInput.prepare(#"\char65 x\digit"#, definitions: digit) != nil)
    }

    @Test("\\providecommand は LaTeX の命令を保ち、SwaTex だけの便宜の名前には文書の定義を入れる")
    func provideKeepsOnlyLaTeXNames() {
        #expect(
            AppMathInput.prepare(#"\epsilon"#, definitions: #"\providecommand{\epsilon}{\varepsilon}"#)?.input
                == #"\epsilon"#)
        #expect(
            AppMathInput.prepare(#"\R"#, definitions: #"\providecommand{\R}{\mathcal{R}}"#)?.input == #"\mathcal{R}"#)
        let markdown = MarkdownConverter.convert(#"$\providecommand{\R}{\mathcal{R}}\R$"#).body
        #expect(markdown.contains("KaTeX_Caligraphic"))
    }

    @Test("\\let で写した組み込みの本文には、あとで文書が定義し直した名前も届く")
    func letCopiesTemplateBody() {
        let definitions = #"\let\oldR\R\def\mathbb#1{\mathbf{#1}}\def\R{X}"#
        #expect(AppMathInput.prepare(#"\oldR+\R"#, definitions: definitions)?.input == #"\mathbf{R}+X"#)
        var index = MathDefinitions()
        index.app.append(#"\let\oldR=\R "#)
        index.app.append(#"\def\mathbb#1{\mathbf{#1}}"#)
        #expect(index.preamble(for: #"\oldR"#)?.contains(#"\mathbf"#) == true)
    }

    @Test("アプリの展開は、選んだ定義も複写と同じ 64 KiB の累計予算に数える")
    func preambleCountsTowardWork() {
        let filler = #"\def\pad{"# + String(repeating: "y", count: 58_000) + "}"
        let copy = #"\def\copy#1{#1#1#1#1#1#1#1#1}"#
        let call = #"\copy{"# + String(repeating: "x", count: 900) + "}"
        #expect(AppMathInput.prepare(call, definitions: copy) != nil)
        #expect(AppMathInput.prepare(call, definitions: filler + copy) == nil)
    }

    @Test("\\mathbbm・\\mathds・\\mathbb の数字は Unicode の二重線の数字で描き、大文字は二重線の書体、ほかは原文で示す")
    func doubleStruckOnlyWhereDrawn() throws {
        let html = try #require(MathRenderer.html(#"\mathbbm{R}"#, display: false))
        #expect(html.contains("KaTeX_AMS"))
        for (formula, digit) in [
            (#"\mathbbm{1}"#, "\u{1D7D9}"), (#"\mathds 0"#, "\u{1D7D8}"), (#"\mathbb{2}"#, "\u{1D7DA}"),
            (#"x\mathbb { 9 }"#, "\u{1D7E1}"),
        ] {
            let html = try #require(MathRenderer.html(formula, display: false), "\(formula)")
            // The bundled math fonts have no double-struck digits; STIX Two Math, which macOS has, draws them.
            #expect(html.contains(">" + digit + "</text>") && html.contains("STIX Two Math"), "\(formula)")
        }
        #expect(MathRenderer.html(#"\mathds{x}"#, display: false) == nil)
        // A document's own meaning comes first, and \mathbb of a letter is SwaTex's own.
        #expect(AppMathInput.prepare(#"\mathbb{1}"#, definitions: #"\def\mathbb#1{#1}"#)?.input == "1")
        #expect(AppMathInput.prepare(#"\mathbb{R}"#, definitions: "")?.input == #"\mathbb{R}"#)
    }

    @Test("引数の位置に置いたマクロも、区切り・分数・区切り付きの定義でマクロを書き下した式と同じ画像になる")
    func macrosAtArgumentPositions() throws {
        func svg(_ input: String) -> String? {
            guard let parsed = try? parseLaTeX(input) else { return nil }
            return MathRenderer.renderParsed(parsed, source: "f", original: "f", display: true)
        }
        let definitions = #"\def\lb{(}\def\rb{)}\def\half{\frac12}\def\pick#1;{[#1]}"#
        for (formula, written) in [
            (#"\left\lb x\right\rb"#, #"\left( x\right)"#), (#"{\half\over b}"#, #"{\frac12\over b}"#),
            (#"{a\above 1pt\half}"#, #"{a\above 1pt\frac12}"#), (#"\pick y;+1"#, "[y]+1"),
        ] {
            let input = try #require(AppMathInput.prepare(formula, definitions: definitions)?.input, "\(formula)")
            #expect(svg(input) != nil && svg(input) == svg(written), "\(formula)")
        }
    }
}
