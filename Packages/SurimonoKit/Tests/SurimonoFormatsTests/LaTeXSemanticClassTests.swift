import Foundation
import Testing

@testable import SurimonoFormats

/// Journal classes that are read for their meaning: the title block, abstract and acknowledgements, shown in
/// the generic layout without claiming the journal's own look.
struct LaTeXSemanticClassTests {
    private func read(_ source: String) -> (html: String, unknown: [String], recognition: LaTeXRecognition?) {
        let url = URL(fileURLWithPath: "/virtual/paper/main.tex")
        let result = LaTeXConverter.convertWithReport(source, documentURL: url, readFile: { _ in nil })
        let unknown = result.report.diagnostics.filter { [.unknownCommand, .unknownEnvironment].contains($0.kind) }
        return (result.fragment.body, unknown.map(\.name), result.fragment.latexClass?.recognition)
    }

    @Test("authblk の著者と所属は、番号で結んで表題に出す")
    func authblk() {
        let result = read(
            #"""
            \documentclass{article}\usepackage{authblk}
            \title{On Things}\author[1]{Ann Lee}\author[1,2]{Bo Kim}
            \affil[1]{First University}\affil[2]{Second Institute}
            \begin{document}\maketitle Body.\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Ann Lee"))
        #expect(result.html.contains("Bo Kim"))
        #expect(
            result.html.contains(
                "<p class=\"latex-front-affiliation\"><sup class=\"latex-front-mark\">1</sup> First University</p>"))
        #expect(result.html.contains("<sup class=\"latex-front-mark\">1,2</sup>"))
    }

    @Test("Springer Nature のクラスは、著者・所属・要旨・キーワードを命令から読み、意味で読んだと示す")
    func springerNature() {
        let source = #"""
            \documentclass[pdflatex,sn-mathphys-num]{sn-jnl}
            \begin{document}
            \title{On Things}
            \author*[1]{\fnm{Ann} \sur{Lee}}\email{ann@example.org}
            \author[1]{\fnm{Bo} \sur{Kim}}\equalcont{These authors contributed equally.}
            \affil*[1]{\orgdiv{Department}, \orgname{Example University}, \orgaddress{\city{Town}, \country{Land}}}
            \abstract{A short summary.}\keywords{alpha, beta}
            \maketitle
            \section{Intro} Body.
            \bmhead{Acknowledgements} Thanks.
            \end{document}
            """#
        let result = read(source)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Ann Lee"))
        #expect(result.html.contains("Bo Kim"))
        #expect(result.html.contains("Department, Example University, Town, Land"))
        #expect(result.html.contains("latex-front-abstract"))
        #expect(result.html.contains("A short summary."))
        #expect(result.html.contains("Acknowledgements"))
        #expect(
            result.recognition
                == .interpreted(
                    name: .init("Springer Nature"),
                    source: #"\documentclass[pdflatex,sn-mathphys-num]{sn-jnl}"#))
    }

    @Test("AASTeX の著者は呼ぶたびに足し、略誌名と謝辞を読む")
    func aastex() {
        let result = read(
            #"""
            \documentclass[twocolumn]{aastex631}
            \shorttitle{Things}\shortauthors{Lee et al.}
            \begin{document}
            \title{On Things}\author{Ann Lee}\affiliation{First Observatory}
            \author{Bo Kim}\affiliation{Second Observatory}\correspondingauthor{Ann Lee}\email{ann@example.org}
            \begin{abstract}A summary.\end{abstract}\keywords{stars}
            \maketitle
            Seen in \apj{} and \mnras.
            \acknowledgments We thank the night.
            \software{SomeCode}
            \end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Ann Lee"))
        #expect(result.html.contains("Bo Kim"))
        #expect(result.html.contains("Second Observatory"))
        #expect(result.html.contains("Seen in ApJ and MNRAS."))
        #expect(result.html.contains("Acknowledgments"))
        #expect(result.html.contains("We thank the night."))
        #expect(result.html.contains("SomeCode"))
        #expect(!result.html.contains("Lee et al."))
        if case .interpreted(let name, _) = result.recognition {
            #expect(name.text(japanese: false) == "AASTeX")
        } else {
            Issue.record("AASTeX should be read for its meaning")
        }
    }

    @Test("MNRAS の号と頁の指定と終わりの印は本文に出さない")
    func mnras() {
        let result = read(
            #"""
            \documentclass[fleqn,usenatbib]{mnras}\pubyear{2024}\pagerange{\pageref{firstpage}--\pageref{lastpage}}
            \title[Short]{On Things}\author[A. Lee]{Ann Lee$^{1}$\\$^{1}$First Observatory}
            \begin{document}\maketitle\begin{abstract}A summary.\end{abstract}
            Compare \aap{} results.\bsp\label{lastpage}\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Compare A&amp;A results."))
        #expect(!result.html.contains("2024"))
    }

    @Test("A&A の構造化した要旨は、5 つの段の見出しを付ける")
    func astronomyAbstract() {
        let result = read(
            #"""
            \documentclass{aa}\title{On Things}\author{Ann Lee\inst{1}}\institute{First Observatory}
            \abstract{Setting.}{Goal.}{Way.}{Finding.}{End.}\keywords{stars}
            \begin{document}\maketitle Body.
            \begin{acknowledgements}Thanks to all.\end{acknowledgements}\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("<em>Context.</em> Setting."))
        #expect(result.html.contains("<em>Conclusions.</em> End."))
        #expect(result.html.contains("Acknowledgements"))
        #expect(result.html.contains("Thanks to all."))
    }

    @Test("略誌名は天文のクラスの外では知らない命令のまま")
    func abbreviationsNeedAstronomy() {
        let result = read(#"\documentclass{article}\begin{document}In \apj.\end{document}"#)
        #expect(result.unknown == [#"\apj"#])
    }

    @Test("標準のクラスでも And で区切った著者は別の著者にする")
    func andSeparatesAuthors() {
        let result = read(
            #"\documentclass{article}\title{T}\author{Ann Lee \And Bo Kim}\begin{document}\maketitle\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.components(separatedBy: "latex-front-author").count == 3)
    }

    @Test("acknowledgments 環境は見出しの付いた節にする")
    func acknowledgmentsEnvironment() {
        let result = read(
            #"\documentclass{revtex4-2}\begin{document}Body.\begin{acknowledgments}We thank you.\end{acknowledgments}\end{document}"#
        )
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Acknowledgments"))
        #expect(result.html.contains("We thank you."))
    }

    @Test("既存のクラスの認識は変わらない")
    func faithfulClassesStay() {
        let result = read(#"\documentclass{llncs}\begin{document}Body.\end{document}"#)
        #expect(result.recognition == .recognised(name: .init("LNCS"), detail: nil, source: #"\documentclass{llncs}"#))
    }

    @Test("REVTeX の PACS の番号は表題の区画に出す")
    func pacsNumbers() {
        let result = read(
            #"\documentclass{revtex4-1}\begin{document}\title{T}\author{A}\begin{abstract}S.\end{abstract}\pacs{05.45.-a}\maketitle Body.\end{document}"#
        )
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("PACS numbers: 05.45.-a"))
    }
}
