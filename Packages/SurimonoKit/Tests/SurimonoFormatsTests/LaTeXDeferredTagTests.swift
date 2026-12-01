import Testing

@testable import SurimonoFormats

struct LaTeXDeferredTagTests {
    @Test("前方参照が数式本体と式番号の両方にある行を組む")
    func forwardRowTag() {
        let result = LaTeXConverter.convert(
            #"""
            \begin{align}
              x &= \ref{next}\tag{See \eqref{next}}
            \end{align}
            \begin{equation}y=1\label{next}\end{equation}
            Text \eqref{next}.
            """#)
        #expect(result.readingIssues.isEmpty)
        #expect(result.body.contains(#"See \text{(1)}"#))
        #expect(result.body.contains("latex-row-number"))
        #expect(result.body.contains(#"class="latex-number-ref""#))
        #expect(!result.body.contains("\u{E000}"))
    }

    @Test("数式と番号の参照に、使用位置で指定されたCref名が残る")
    func typedReferenceInMathAndTag() {
        let result = LaTeXConverter.convert(
            #"""
            \Crefname{equation}{Claim}{Claims}
            $x+\Cref{next}$
            \begin{align}x&=1\tag{\Cref{next}}\end{align}
            \Crefname{equation}{Later}{Laters}
            \begin{equation}y=1\label{next}\end{equation}
            """#)
        #expect(result.readingIssues.isEmpty)
        #expect(result.body.contains(#"\text{Claim (1)}"#))
        #expect(!result.body.contains(#"\text{Later (1)}"#))
        #expect(!result.body.contains("\u{E000}"))
    }
}
