import Foundation
import Testing

@testable import SurimonoFormats

struct LaTeXStackedTextTests {
    @Test("shortstack は行を重ねた一つの箱になり、位置の指定で揃え方が変わる")
    func shortstack() {
        let fragment = LaTeXConverter.convert(#"A \shortstack{top\\bottom} B \shortstack[l]{x\\longer}"#)
        #expect(fragment.readingIssues.isEmpty)
        let style = "display: inline-block; text-indent: 0; text-align: "
        #expect(fragment.body.contains(#"<span class="latex-shortstack" style="\#(style)center">top<br>bottom</span>"#))
        #expect(fragment.body.contains(#"<span class="latex-shortstack" style="\#(style)start">x<br>longer</span>"#))
    }

    @Test("図のラベル全体の shortstack は、行を分けたラベルとして描く")
    func shortstackLabel() {
        let fragment = LaTeXConverter.convert(
            #"\begin{tikzpicture}\node[draw] (a) {A};\node[right] at (a.east) {\shortstack{one\\two}};\end{tikzpicture}"#
        )
        #expect(fragment.readingIssues.isEmpty)
        #expect(fragment.body.contains(#"class="tikz-block""#))
    }

    @Test("ifmmode は本文では偽の枝を選ぶ")
    func ifmmode() {
        let fragment = LaTeXConverter.convert(#"\newcommand\unit{\ifmmode\mathrm{m}\else m\fi}Length 3\unit."#)
        #expect(fragment.readingIssues.isEmpty)
        #expect(fragment.body.contains("Length 3m."))
    }
}
