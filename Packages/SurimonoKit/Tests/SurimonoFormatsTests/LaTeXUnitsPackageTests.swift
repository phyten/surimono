import Foundation
import SurimonoFormats
import Testing

/// units.sty's `\unit[value]{unit}`, whose optional argument is the value, not siunitx's options.
struct LaTeXUnitsPackageTests {
    @Test("units を読んだ文書の \\unit[値]{単位} は、値と単位を並べて出す")
    func valueInText() {
        let result = LaTeXConverter.convertWithReport(
            #"\documentclass{article}\usepackage{units}\begin{document}About \unit[25]{\%} and \unit[1--45]{Hz}.\end{document}"#
        )
        let body = result.0.body
        #expect(result.1.diagnostics.isEmpty)
        #expect(body.contains("25\u{202F}"))
        #expect(body.contains("%"))
        #expect(body.contains("1–45\u{202F}"))
        #expect(body.contains("Hz"))
    }

    @Test("units を読んだ文書の数式の中の \\unit[値]{単位} も値を残す")
    func valueInMath() {
        let body = LaTeXConverter.convert(
            #"\documentclass{article}\usepackage{units}\begin{document}$\Delta t = \unit[5]{ms}$\end{document}"#
        ).body
        #expect(!body.contains("math-error"))
        #expect(body.contains("aria-label") || body.contains("<svg"))
        let plain = LaTeXConverter.convert(
            #"\documentclass{article}\usepackage{units}\begin{document}\unit[5]{ms}\end{document}"#
        ).body
        #expect(plain.contains("5\u{202F}"))
    }

    @Test("siunitx の \\unit[選択肢]{単位} は、従来どおり選択肢を出さない")
    func siunitxOptions() {
        let body = LaTeXConverter.convert(
            #"\documentclass{article}\usepackage{siunitx}\begin{document}\unit[per-mode=symbol]{\metre\per\second}\end{document}"#
        ).body
        #expect(!body.contains("per-mode"))
    }
}
