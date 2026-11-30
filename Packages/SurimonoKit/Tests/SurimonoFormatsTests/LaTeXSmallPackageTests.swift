import Foundation
import SurimonoFormats
import Testing

/// Commands from small packages that arXiv manuscripts and their generated bibliographies use.
struct LaTeXSmallPackageTests {
    private func read(_ source: String) -> (html: String, unknown: [String]) {
        let result = LaTeXCompatibilityTests.read(source)
        return (result.html, result.unknown)
    }

    private func document(_ body: String, preamble: String = "") -> String {
        "\\documentclass{article}" + preamble + "\\begin{document}" + body + "\\end{document}"
    }

    @Test("xspace は語の前では空白を入れ、句読点の前では入れない")
    func xspace() {
        let result = read(
            document(#"\eg cats and \eg, dogs."#, preamble: #"\usepackage{xspace}\newcommand{\eg}{e.g.\xspace}"#))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("e.g. cats and e.g., dogs."))
    }

    @Test("natbib の citealt・newcite・citenum と REVTeX の onlinecite は、文献の番号に解決する")
    func citationAliases() {
        let result = read(
            document(
                #"""
                See \citealt{a}, \newcite{a}, \citenum{a} and \onlinecite{a}.
                \begin{thebibliography}{9}\bibitem{a} A. Writer, Some work.\end{thebibliography}
                """#, preamble: #"\usepackage{natbib}"#))
        #expect(result.unknown.isEmpty)
        #expect(!result.html.contains("latex-missing"))
        #expect(result.html.components(separatedBy: "href=\"#bib-1-1\"").count == 5)
    }

    @Test("生成された文献表の書式の命令は、中の文だけを残す")
    func generatedBibliographyMarkup() {
        let result = read(
            document(
                #"""
                \begin{thebibliography}{9}
                \bibitem[{Writer(2020{\natexlab{a}})}]{a}\BibitemOpen\bibfield{author}{\bibinfo{author}{\bibfnamefont{A.}~\bibnamefont{Writer}}},
                \enquote{\bibinfo{title}{Quiet things}}, \urlprefix\url{https://example.org/x}\BibitemShut{NoStop}
                \end{thebibliography}
                """#))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("A.&nbsp;Writer") || result.html.contains("A.\u{00A0}Writer"))
        #expect(result.html.contains("“Quiet things”"))
        #expect(result.html.contains("URL "))
        #expect(!result.html.contains("NoStop"))
        #expect(!result.html.contains(">author<"))
    }

    @Test("orcidlink は ORCID の値へのリンクにし、外の画像を読まない")
    func orcidLink() {
        let result = read(document(#"A. Writer\orcidlink{0000-0002-1825-0097}"#))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("href=\"https://orcid.org/0000-0002-1825-0097\""))
        #expect(!result.html.contains("<img"))
    }

    @Test("pifont の ding は、確かめた番号だけを記号にする")
    func dingbats() {
        let result = read(document(#"Done \ding{51}, failed \ding{55}, star \ding{72}."#))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Done ✓, failed ✗, star ★."))
        #expect(read(document(#"\ding{200}"#)).unknown == [#"\ding"#])
    }

    @Test("IEEEtran の段落頭の飾り文字と会員の肩書きは、文字を残す")
    func ieeeText() {
        let result = read(document(#"\IEEEPARstart{T}{his} paper by A. Lee, \IEEEmembership{Member, IEEE}."#))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("This paper"))
        #expect(result.html.contains("Member, IEEE"))
    }

    @Test("soul の下線、略記、引用符の命令を読む")
    func textMarks() {
        let result = read(document(#"\ul{Key} words, Lee \etal{} said \lq so\rq."#))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("<u>Key</u> words"))
        #expect(result.html.contains("et al."))
        #expect(result.html.contains("‘so’"))
    }

    @Test("文書の体裁だけの設定命令は引数ごと読み飛ばす")
    func moreSettings() {
        let result = read(
            document(
                #"Text.\boldmath\doublespace"#,
                preamble: #"""
                    \NeedsTeXFormat{LaTeX2e}[1995/12/01]\DeclareGraphicsExtensions{.pdf,.png}
                    \DeclareCaptionStyle{ruled}{labelfont=bf}\pdfinfo{/Title (X)}\mathtoolsset{showonlyrefs}
                    \useunder{\uline}{\ul}{}\externaldocument[S-]{supplement}\tikzstyle{box}=[draw, thick]
                    \copyrightyear{2026}\acmYear{2026}\acmISBN{000}\pacs{00.00}
                    """#))
        #expect(result.unknown.isEmpty)
        #expect(!result.html.contains("Title"))
        #expect(!result.html.contains("draw"))
    }

    @Test("AASTeX の ion は元素と電離の段階を並べる")
    func ion() {
        let result = read(#"\documentclass{aastex631}\begin{document}Lines of \ion{Fe}{ii}.\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Fe\u{2009}II") || result.html.contains("Fe&#8201;II"))
    }

    @Test("subtable と大きさの環境は中身を読む")
    func environments() {
        let result = read(
            document(
                #"\begin{table}\begin{subtable}{0.4\textwidth}Cell\caption{Part}\end{subtable}\end{table}\begin{small}Tiny words\end{small}\begin{centering}Mid\end{centering}"#
            ))
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Cell"))
        #expect(result.html.contains("Tiny words"))
        #expect(result.html.contains("Mid"))
    }

    @Test("subcaption の subref は、図の番号を付けずに子図の文字だけを引く")
    func subref() {
        let result = read(
            document(
                #"\begin{figure}\begin{subfigure}{0.4\textwidth}X\caption{Part}\label{f:a}\end{subfigure}\caption{All}\end{figure}See \subref{f:a}.\suppressfloats[t]"#
            ))
        #expect(result.unknown.isEmpty)
        #expect(!result.html.contains("f:a"))
        #expect(result.html.contains(">a</a>."))
        #expect(!result.html.contains("[t]"))
    }

    @Test("bbding の丸印とバツ印の命令は、表の欄で記号の文字になる")
    func bbdingMarks() {
        let body = LaTeXConverter.convert(
            #"\documentclass{article}\usepackage{bbding}\begin{document}\begin{tabular}{cc}\Checkmark & \XSolid\\ \CheckmarkBold & \XSolidBrush\end{tabular}\end{document}"#
        ).body
        #expect(body.contains("✓") && body.contains("✖") && body.contains("✔") && body.contains("✘"))
    }
}
