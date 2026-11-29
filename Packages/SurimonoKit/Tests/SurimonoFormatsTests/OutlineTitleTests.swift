import Foundation
import Testing

@testable import SurimonoFormats

@Suite("目次の見出しの題")
struct OutlineTitleTests {
    private func titles(_ html: String) -> [String] {
        DocumentOutline.headings(inHTML: html).map(\.text)
    }

    /// The first table of contents in the body.
    private func contents(in body: String) throws -> Substring {
        let rest = body[try #require(body.range(of: "<nav")).lowerBound...]
        return rest[..<(try #require(rest.range(of: "</nav>"))).lowerBound]
    }

    @Test("LaTeX の tocdepth より深い見出しは、hyperref のしおりと同じく目次の見出しに入れない")
    func latexHeadingsPastContentsDepth() {
        let source = """
            \\documentclass{article}
            \\begin{document}
            \\section{Alpha}\\paragraph{Question.} Body.
            \\setcounter{tocdepth}{1}
            \\section{Beta}\\subsection{Gamma} Body.
            \\end{document}
            """
        #expect(titles(LaTeXConverter.convert(source).body) == ["1 Alpha", "2 Beta"])
    }

    @Test("Org の見出しのタグ・作業の語・優先度は題に入れず、進み具合は残す")
    func orgTagsLeftOut() {
        let source = """
            * TODO [#A] 印刷の準備 [2/4] :sample:print:
            ** NEXT 持ち物 :list:
            ** 表紙の絵 :art:
            """
        #expect(titles(OrgConverter.convert(source).body) == ["印刷の準備 [2/4]", "持ち物", "表紙の絵"])
    }

    @Test("Org の作業の語と優先度は、ページの文字と照らす見出しの文字には残す")
    func orgKeywordsPrinted() {
        let heading = DocumentOutline.headings(inHTML: OrgConverter.convert("* TODO 印刷の準備").body).first
        #expect(heading?.text == "印刷の準備")
        #expect(heading?.printedText == "TODO 印刷の準備")
    }

    @Test("Org の見出しのタグを読まない設定でも、題は同じ")
    func orgTagsOff() {
        let body = OrgConverter.convert("#+OPTIONS: tags:nil\n* NEXT 持ち物 :list:").body
        #expect(titles(body) == ["持ち物"])
    }

    @Test("Markdown の見出しの脚注の番号は題に入れず、ページの文字と照らす文字には残す")
    func markdownFootnoteLeftOut() {
        let body = MarkdownConverter.convert("## 保存場所の変更[^1]\n\n本文\n\n[^1]: 注の文。").body
        let heading = DocumentOutline.headings(inHTML: body).first
        #expect(heading?.text == "保存場所の変更")
        #expect(heading?.printedText == "保存場所の変更1")
    }

    @Test("見出しのリンクは文字だけを題に残す")
    func linkWordsKept() {
        #expect(titles("<h2 id=\"a\"><a href=\"#b\">付録</a>へ戻る</h2>") == ["付録へ戻る"])
    }

    @Test("見出しの数式は題では読める文字になり、照らす文字では式の所を印にする")
    func formulaInTitle() {
        let body = MarkdownConverter.convert("## 収録条件 $n\\neq0$ の確認\n\n本文").body
        let heading = DocumentOutline.headings(inHTML: body).first
        #expect(heading?.text == "収録条件 n≠0 の確認")
        #expect(heading?.printedText == "収録条件 \u{FFF9}n\\neq0\u{FFFB} の確認")
    }

    @Test("Markdown の目次の項目に、見出しの数式を見出しと同じ形で入れる")
    func markdownContentsKeepFormula() throws {
        let body = MarkdownConverter.convert("[TOC]\n\n## 収録条件 $n\\neq0$\n\n本文\n\n## 保存\n\n本文").body
        #expect(try contents(in: body).contains("<svg"))
        #expect(DocumentOutline.sourceContentsEntries(inHTML: body) == ["収録条件 \u{FFF9}n\\neq0\u{FFFB}", "保存"])
    }

    @Test("front matter の toc の目次は、文書の始めの # の表題の後に置く")
    func markdownLeadAfterTitle() throws {
        let body = MarkdownConverter.convert("---\ntoc: true\n---\n# 表題\n\n## 一\n\n本文\n\n## 二\n\n本文").body
        let title = try #require(body.range(of: "</h1>"))
        let nav = try #require(body.range(of: "<nav"))
        #expect(title.upperBound <= nav.lowerBound)
    }

    @Test("LaTeX の紙の目次の項目には見出しの脚注を入れず、見出しの中のリンクは文字だけにする")
    func latexContentsWithoutNotesAndLinks() throws {
        let body = LaTeXConverter.convert(
            """
            \\documentclass{article}\\begin{document}\\tableofcontents
            \\section{はじめに}\\label{s1}本文
            \\section{注を含む見出し\\footnote{注の文。}}本文
            \\section{\\hyperref[s1]{最初の説明へ戻る}}本文
            \\end{document}
            """
        ).body
        let nav = try contents(in: body)
        #expect(!nav.contains("footnote-ref"))
        #expect(nav.components(separatedBy: "<a ").count - 1 == 3)
        #expect(
            DocumentOutline.sourceContentsEntries(inHTML: body) == ["1 はじめに", "2 注を含む見出し", "3 最初の説明へ戻る"])
        #expect(titles(body) == ["1 はじめに", "2 注を含む見出し", "3 最初の説明へ戻る"])
    }

    @Test("LaTeX の紙の目次は短い題を使い、引用の文字を残してリンクと ID を持ち込まない")
    func latexContentsShortTitleCitationLabel() throws {
        let body = LaTeXConverter.convert(
            """
            \\documentclass{article}\\begin{document}\\tableofcontents
            \\section[短い題]{長い題\\footnote{注の文。}}\\label{s1}本文
            \\section{\\protect\\cite{k}を読む}本文は\\ref{s1}を見る。
            \\begin{thebibliography}{9}\\bibitem{k} 架空の文献。\\end{thebibliography}
            \\end{document}
            """
        ).body
        let nav = try contents(in: body)
        #expect(DocumentOutline.sourceContentsEntries(inHTML: body) == ["1 短い題", "2 [1]を読む"])
        #expect(nav.components(separatedBy: "<a ").count - 1 == 2)
        #expect(!nav.contains(" id="))
        #expect(body.contains("href=\"#sec-1\""), "the reference still reaches the section")
    }

    @Test("アプリで足した Markdown の先頭の目次にも、見出しの数式を見出しと同じ形で入れる")
    func addedLeadContentsKeepFormula() throws {
        var reading = FormatReadingSettings()
        reading.document.set(.outline(present: true, depth: .levels(3)), for: .tableOfContents, format: .markdown)
        let body = MarkdownConverter.convert("## 収録条件 $n\\neq0$\n\n本文\n\n## 保存\n\n本文", reading: reading).body
        #expect(try contents(in: body).contains("<svg"))
    }

    @Test("先頭の目次は、コメントの中の h1 を見出しと数えず、大文字の H1 の表題の後に置く")
    func leadAfterTitleReadsElements() throws {
        let nav = "<nav class=\"toc\"></nav>"
        let commented = HTMLFragment.placingLead(nav, in: "<h1>表題</h1>\n<!-- <h1>例</h1> -->\n<h2>本文</h2>")
        #expect(commented.hasPrefix("<h1>表題</h1>\n<nav"))
        let upper = HTMLFragment.placingLead(nav, in: "<H1 id=\"t\">表題</H1><h2>本文</h2>")
        #expect(upper == "<H1 id=\"t\">表題</H1>" + nav + "<h2>本文</h2>")
        let two = HTMLFragment.placingLead(nav, in: "<h1>一</h1><h1>二</h1>")
        #expect(two.hasPrefix(nav))
    }

    @Test("目次の項目のHTMLは、見出しの中の脚注の印と ID を持ち込まない")
    func contentsHTMLLeavesNotesAndIDs() {
        let html = DocumentOutline.contentsHTML(
            ofHeading: "<em id=\"x\">題</em><sup class=\"footnote-ref\"><a href=\"#fn-1\" id=\"fnref-1\">1</a></sup>")
        #expect(html == "<em>題</em>")
    }

    @Test("Org の本文の目次の項目にも、見出しのタグを入れない")
    func orgContentsTagsLeftOut() {
        let body = OrgConverter.convert("#+OPTIONS: toc:t tags:t\n* 前提 :scope:\n** 関係 :evidence:art:\n* 結び").body
        #expect(DocumentOutline.sourceContentsEntries(inHTML: body) == ["前提", "関係", "結び"])
    }

    @Test("LaTeX の節の番号と題の間に空白を入れる")
    func latexNumberSpaced() {
        let body = LaTeXConverter.convert(
            "\\documentclass{article}\\begin{document}\\section{はじめに}本文\\subsection{冊数}本文\\end{document}"
        ).body
        #expect(titles(body) == ["1 はじめに", "1.1 冊数"])
    }

    @Test(
        "和文の章は「第1章 題」の形になり、縦組みのクラスでも同じ",
        arguments: [("jreport", "第 1 章 はじめに"), ("tbook", "第1章 はじめに"), ("jlreq", "第 1 章 はじめに")])
    func japaneseChapters(documentClass: String, expected: String) {
        let body = LaTeXConverter.convert(
            "\\documentclass{\(documentClass)}\\begin{document}\\chapter{はじめに}本文\\end{document}"
        ).body
        #expect(titles(body).first == expected)
    }

    @Test(
        "しおりの数式は TeX の原文でなく、記号と添字の文字で読める",
        arguments: [
            ("n \\ne 0", "n≠0"), ("\\alpha+\\beta", "α+β"), ("x_1\\ne x_2", "x₁≠x₂"), ("x^{2}", "x²"),
            ("\\frac{a}{b}", "a/b"), ("\\sin x", "sin x"), ("\\text{if } a \\le b", "if a≤b"),
            ("\\mathrm{d}t_{ij}", "dtᵢⱼ"), ("\\left( a \\right)", "(a)"), ("x_{\\max}", "xₘₐₓ"), ("a_{\\beta}", "a_β"),
        ])
    func formulaReadable(source: String, expected: String) {
        #expect(MathPlainText.text(ofSource: source) == expected)
    }

    @Test("HTML の見出しに手で書いた注の印（※1 の上付き）は題に入れず、ほかの上付きは上付きの文字で残す")
    func handWrittenNoteMarkLeftOut() {
        let html = "<h2 id=\"b\">1 見出し x<sup>2</sup> <a href=\"#c\">付録へ</a><sup>※1</sup></h2>"
        let heading = DocumentOutline.headings(inHTML: html).first
        #expect(heading?.text == "1 見出し x² 付録へ")
        #expect(heading?.printedText == "1 見出し x2 付録へ※1")
    }

    @Test("字間を空けて組む番号（縦組みの「付 録」）は、題では空けずに読む")
    func spacedJapaneseNumberJoined() {
        let html = #"<h2 id="a"><span class="secnum">付 録<span class="explicit-tcy">A</span></span>照合に使う付録</h2>"#
        let heading = DocumentOutline.headings(inHTML: html).first
        #expect(heading?.text == "付録A 照合に使う付録")
        #expect(heading?.printedText.hasPrefix("付 録A") == true)
    }

    @Test("上付きの文字に置き換えられない上付きは、もとの文字のまま題に残す")
    func superscriptWithoutUnicodeForm() {
        let heading = DocumentOutline.headings(inHTML: "<h2>Area<sup>(n)</sup> and m<sup>th</sup></h2>").first
        #expect(heading?.text == "Area⁽ⁿ⁾ and mth")
    }

    @Test("Org の番号つき見出しで作業の語と優先度を外した跡は、空白 1 つになる")
    func orgKeywordGapCollapsed() {
        let source = "#+TODO: 準備 | 完了\n#+OPTIONS: num:t\n* 準備 [#A] 移動前の照合 :棚:\n本文"
        #expect(titles(OrgConverter.convert(source).body) == ["1. 移動前の照合"])
    }

    @Test("長すぎる・入れ子の深すぎる・閉じていない数式は読める文字にせず、原文のまま題にする")
    func formulaLimits() {
        let long = String(repeating: "x+", count: 5_000) + "x"
        #expect(MathPlainText.text(ofSource: long) == nil)
        let deep = String(repeating: "{", count: 2_000) + "x" + String(repeating: "}", count: 2_000)
        #expect(MathPlainText.text(ofSource: deep) == nil)
        #expect(MathPlainText.text(ofSource: "{x") == nil)
        // Few characters, many bytes: one letter with ten thousand combining marks.
        #expect(MathPlainText.text(ofSource: "x" + String(repeating: "\u{301}", count: 10_000)) == nil)
        let html = "<h2>式 <span class=\"math math-inline\"><svg aria-label=\"\(long)\"></svg></span></h2>"
        #expect(titles(html) == ["式 " + long])
    }

    @Test(
        "意味の変わる数式（根指数・アクセント・書体で別の記号になるもの）は原文のまま題にする",
        arguments: ["\\sqrt[3]{x}", "\\hat{x}", "\\mathbb{R}", "\\vec{v}", "\\overline{z}", "\\unknowncommand x"])
    func formulaMeaningKept(source: String) {
        #expect(MathPlainText.text(ofSource: source) == nil)
    }

    @Test("数式でない SVG の代替の文字は、そのまま題にする")
    func plainSVGLabelKept() {
        #expect(titles("<h2>図 <svg role=\"img\" aria-label=\"x_1 chart\"></svg></h2>") == ["図 x_1 chart"])
    }

    @Test("上付きの * や † は記号として題に残し、※ と番号の注の印だけを外す")
    func onlyNoteMarksLeftOut() {
        #expect(titles("<h2>A<sup>*</sup> search</h2>") == ["A* search"])
        #expect(titles("<h2>Adjoint A<sup>†</sup></h2>") == ["Adjoint A†"])
        #expect(titles("<h2>題<sup>※1</sup></h2><h2>題二<sup>*2</sup></h2>") == ["題", "題二"])
    }

    @Test(
        "根号と分数の引数が 2 字以上なら括弧で囲み、範囲を変えない",
        arguments: [
            ("\\sqrt{2x}", "√(2x)"), ("\\frac{1}{2x}", "1/(2x)"), ("\\frac{ab}{c}", "(ab)/c"),
            ("\\sqrt{x}", "√x"), ("\\frac{a}{b}", "a/b"),
        ])
    func rootAndFractionScope(source: String, expected: String) {
        #expect(MathPlainText.text(ofSource: source) == expected)
    }

    @Test("見出しの全角空白は題に残し、まとめるのは半角の空白・タブ・改行だけ")
    func ideographicSpaceKept() {
        #expect(titles("<h2>第一章\u{3000}\u{3000}始まり</h2>") == ["第一章\u{3000}\u{3000}始まり"])
        #expect(titles("<h2>A \t\n B</h2>") == ["A B"])
        #expect(titles(OrgConverter.convert("* TODO 準備\u{3000}照合").body) == ["準備\u{3000}照合"])
    }
}
