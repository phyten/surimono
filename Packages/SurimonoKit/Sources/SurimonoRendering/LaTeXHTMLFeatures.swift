import SurimonoCore

/// Routing facts from the actual HTML string. Custom fragments and style text share this probe with generated HTML.
struct LaTeXHTMLFeatures: Equatable {
    let nativeBreaks: Bool
    let composesLatin: Bool
    let requiresProofLines: Bool

    static let inactive = Self(nativeBreaks: false, composesLatin: false, requiresProofLines: false)

    static func detect(
        in html: String, latexFlow: Bool, composesLaTeXParagraphs: Bool, flow: PrintFlow, allowsJavaScript: Bool
    ) -> Self {
        let requiresProofLines = latexFlow && html.contains(" data-latex-review=\"proofPageLines\"")
        let composesLatin =
            (composesLaTeXParagraphs || latexFlow) && flow == .horizontal && !allowsJavaScript
            && hasLatinLines(in: html)
        let nativeBreaks = !latexFlow && html.contains("class=\"latex-pagebreak\"")
        return Self(nativeBreaks: nativeBreaks, composesLatin: composesLatin, requiresProofLines: requiresProofLines)
    }

    static func hasLatinLines(in html: String) -> Bool {
        html.contains(" data-latex-line-breaking=\"")
    }
}
