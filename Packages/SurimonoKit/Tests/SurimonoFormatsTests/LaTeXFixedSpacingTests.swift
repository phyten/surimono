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
            #"\thickmuskip=2mu plus 1mu a=b"#, #"\thickmuskip=2mu PLUS 1mu a=b"#,
            #"\medmuskip=2mu Minus 1mu a+b"#, #"a=\thickmuskip=2mu b"#,
            #"\medmuskip=19mu a+b"#, #"\medmuskip=2mu a\:b"#,
        ])
    func unsupportedAssignmentLeavesParsingAlone(_ formula: String) {
        #expect(LaTeXFixedMathSpacing.splitLeadingAssignments(formula) == nil)
    }

    @Test(
        "組み込みのマクロが固定の空きに展開される命令とは混ぜず、式全体を原文で示す",
        arguments: [
            #"\thickmuskip=0mu a\iff b"#, #"\thickmuskip=0mu a\implies b"#,
            #"\thickmuskip=0mu a\impliedby b"#, #"\medmuskip=0mu a\bmod b"#,
        ])
    func refusesMacrosThatExpandToExplicitSpacing(_ formula: String) {
        #expect(
            MathRenderer.html(formula, display: false, macros: "", rowNumberHTML: [], allowFixedLaTeXSpacing: true)
                == nil)
    }

    @Test(
        "伸縮成分は大文字小文字やマクロで書いても数式の文字にせず、式全体を原文で示す",
        arguments: [
            (#"\medmuskip=2mu PLUS 1mu a+b"#, ""),
            (#"\medmuskip=2mu \glueTail a+b"#, #"\def\glueTail{plus 1mu\relax}"#),
            (#"\thickmuskip=2mu \glueTail a=b"#, #"\newcommand{\glueTail}{ MINUS 1mu}"#),
        ])
    func refusesStretchComponents(_ formula: String, macros: String) {
        // The same shape with an ordinary macro renders, so the refusal comes from the stretch.
        #expect(
            MathRenderer.html(
                #"\medmuskip=2mu \glueTail a+b"#, display: false, macros: #"\newcommand{\glueTail}{x}"#,
                rowNumberHTML: [], allowFixedLaTeXSpacing: true) != nil)
        #expect(
            MathRenderer.html(
                formula, display: false, macros: macros, rowNumberHTML: [], allowFixedLaTeXSpacing: true) == nil)
    }

    @Test("文書がレジスタ名を命令として定義していれば、代入として読まずに通常どおり展開する")
    func documentDefinitionOfRegisterNameIsExpanded() throws {
        let macros = #"\def\medmuskip{m}"#
        let svg = try #require(
            MathRenderer.html(
                #"\medmuskip=2mu a+b"#, display: false, macros: macros, rowNumberHTML: [],
                allowFixedLaTeXSpacing: true))
        let plain = try #require(MathRenderer.html("m=2mu a+b", display: false))
        let width = #/viewBox="0 0 ([0-9.]+) /#
        #expect(svg.firstMatch(of: width)?.output.1 == plain.firstMatch(of: width)?.output.1)
        #expect(LaTeXFixedMathSpacing.split(#"\medmuskip=2mu a+b"#, definitions: macros) == nil)
        #expect(LaTeXFixedMathSpacing.split(#"\medmuskip=2mu a+b"#, definitions: "") != nil)
    }

    @Test(
        "TeX が細い間隔にする Op–Op と Punct–Rel は、固定の間隔を指定しても幅が変わらない",
        arguments: [
            (#"\medmuskip=0mu \sin\cos x"#, #"\sin\cos x"#, false),
            (#"\thickmuskip=0mu a,=,"#, "a,=,", false),
            (#"\medmuskip=0mu a+b"#, "a+b", true),
            (#"\thickmuskip=0mu a=b"#, "a=b", true),
        ])
    func keepsThinSpacingPairs(_ fixed: String, plain: String, narrower: Bool) throws {
        let width = #/viewBox="0 0 ([0-9.]+) /#
        let fixedSVG = try #require(
            MathRenderer.html(fixed, display: false, macros: "", rowNumberHTML: [], allowFixedLaTeXSpacing: true))
        let plainSVG = try #require(MathRenderer.html(plain, display: false))
        let fixedWidth = try #require(fixedSVG.firstMatch(of: width).flatMap { Double($0.output.1) })
        let plainWidth = try #require(plainSVG.firstMatch(of: width).flatMap { Double($0.output.1) })
        if narrower {
            #expect(fixedWidth < plainWidth)
        } else {
            #expect(fixedWidth == plainWidth)
        }
    }
}
