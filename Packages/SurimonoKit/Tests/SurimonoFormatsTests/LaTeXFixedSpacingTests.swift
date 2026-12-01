import Foundation
import Testing

@testable import SurimonoFormats

struct LaTeXFixedSpacingTests {
    @Test("局所的な固定間隔をSVGで描き、隣の数式には影響させない")
    func convertsPrefixedFormulaWithoutLeakingToNext() throws {
        let body = LaTeXConverter.convert(
            #"\documentclass{article}\begin{document}$\medmuskip=2mu \thickmuskip=2mu a+b=c$ and $a+b=c$\end{document}"#
        ).body
        let normal = try #require(MathRenderer.html("a+b=c", display: false))
        let match = #/<svg[^>]*viewBox="0 0 ([0-9.]+) [0-9.]+"/#
        let widths = try body.matches(of: match).map { try #require(Double($0.output.1)) }
        let normalHit = try #require(normal.firstMatch(of: match))
        let normalWidth = try #require(Double(normalHit.output.1))
        #expect(widths.count == 2)
        if widths.count == 2 {
            #expect(widths[0] < widths[1])
            #expect(widths[1] == normalWidth)
        }
        #expect(body.contains(#"aria-label="\medmuskip=2mu \thickmuskip=2mu a+b=c""#))
    }

    @Test("指定した固定間隔を行の幅に合わせて伸ばさない")
    func doesNotStretchFixedSpacing() throws {
        let svg = try #require(
            MathRenderer.html(
                #"\medmuskip=4mu a+b=c"#, display: false, macros: "", rowNumberHTML: [],
                allowFixedLaTeXSpacing: true))
        let standard = try #require(MathRenderer.html("a+b=c", display: false))
        #expect(!svg.contains("data-math-glue"))
        #expect(standard.contains("data-math-glue"))
    }

    @Test("文書マクロが追加した明示的な空きは、局所指定との混在を断る")
    func declinesMacroThatIntroducesExplicitSpacing() {
        #expect(
            MathRenderer.html(
                #"\medmuskip=2mu a\mygap b"#, display: false,
                macros: #"\newcommand{\mygap}{\:}"#, rowNumberHTML: [],
                allowFixedLaTeXSpacing: true) == nil)
    }

    @Test(
        "書き換えられない指定は既存の処理に任せる",
        arguments: [
            #"\thickmuskip=2mu plus 1mu a=b"#, #"a=\thickmuskip=2mu b"#,
            #"\medmuskip=19mu a+b"#, #"\medmuskip=2mu a\:b"#,
        ])
    func unsupportedAssignmentLeavesParsingAlone(_ formula: String) {
        #expect(LaTeXFixedMathSpacing.splitLeadingAssignments(formula) == nil)
    }
}
