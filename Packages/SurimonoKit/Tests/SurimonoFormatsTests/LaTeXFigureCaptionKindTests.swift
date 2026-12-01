import Testing

@testable import SurimonoFormats

struct LaTeXFigureCaptionKindTests {
    @Test("子図題には印を付け、図の主な図題と図の中の表の題とは id の接頭辞で分かれる")
    func onlyMainFigureCaptions() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}
            \usepackage{subcaption,caption}
            \begin{document}
            \begin{figure}
            \begin{subfigure}{0.4\linewidth}\rule{1cm}{1cm}\caption{Left part}\end{subfigure}
            \begin{minipage}{0.4\linewidth}\rule{1cm}{1cm}\captionof{table}{Side table}\end{minipage}
            \begin{minipage}{0.4\linewidth}\rule{1cm}{1cm}\caption{Whole figure}\end{minipage}
            \end{figure}
            \end{document}
            """#
        ).body
        func caption(containing text: String) -> String? {
            body.components(separatedBy: "<figcaption").first { $0.contains(text) }.map {
                String($0.prefix { $0 != ">" })
            }
        }
        #expect(caption(containing: "Left part")?.contains(#"class="latex-subcaption""#) == true)
        #expect(caption(containing: "Whole figure")?.contains(#"id="fig-"#) == true)
        #expect(caption(containing: "Whole figure")?.contains("latex-subcaption") == false)
        #expect(caption(containing: "Side table")?.contains(#"id="tab-"#) == true)
        let starred = LaTeXConverter.convert(
            #"""
            \begin{figure}
            \begin{minipage}{0.4\linewidth}\rule{1cm}{1cm}\caption*{Plain figure}\end{minipage}
            \end{figure}
            \begin{table}\caption*{Plain table}\end{table}
            """#
        ).body
        #expect(starred.contains("<figcaption data-latex-figure-caption>Plain figure</figcaption>"))
        #expect(starred.contains("<figcaption>Plain table</figcaption>"))
    }
}
