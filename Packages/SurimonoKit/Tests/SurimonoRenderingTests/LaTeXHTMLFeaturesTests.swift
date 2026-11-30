import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

struct LaTeXHTMLFeaturesTests {
    @Test("生成HTML・入力HTML・テーマ文字列で従来と同じ組版の印を拾う")
    func legacyParity() throws {
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let sources = [
            HTMLDocumentBuilder.build(
                fragment: HTMLFragment(body: #"<div class="latex-pagebreak">Break</div>"#), format: .latex,
                theme: theme),
            HTMLDocumentBuilder.build(
                fragment: HTMLFragment(body: "<p>Body</p>"), format: .markdown, theme: theme,
                finish: #"/* data-latex-review="proofPageLines" data-latex-line-breaking="cm" */"#),
            #"<body data-latex-review="proofPageLines" data-latex-line-breaking="cm"> <div class="latex-pagebreak">"#,
            #"<body data-latex-review='proofPageLines' data-latex-line-breaking='cm'> <div class='latex-pagebreak'>"#,
            #"<div class="latex-pagebreak extra">not the exact former trigger</div>"#,
            "",
        ]
        for html in sources {
            let latin = html.contains(" data-latex-line-breaking=\"")
            #expect(LaTeXHTMLFeatures.hasLatinLines(in: html) == latin)
            for latexFlow in [false, true] {
                for paragraphs in [false, true] {
                    for flow: PrintFlow in [.horizontal, .vertical] {
                        for allowsJavaScript in [false, true] {
                            let features = LaTeXHTMLFeatures.detect(
                                in: html, latexFlow: latexFlow, composesLaTeXParagraphs: paragraphs,
                                flow: flow, allowsJavaScript: allowsJavaScript)
                            #expect(features.nativeBreaks == (!latexFlow && html.contains("class=\"latex-pagebreak\"")))
                            #expect(
                                features.composesLatin
                                    == ((paragraphs || latexFlow) && flow == .horizontal && !allowsJavaScript && latin))
                            #expect(
                                features.requiresProofLines
                                    == (latexFlow && html.contains(" data-latex-review=\"proofPageLines\"")))
                        }
                    }
                }
            }
        }
    }
}
