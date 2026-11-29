import Foundation
import SurimonoFormats
import Testing

/// Math commands from mathtools, physics and the astronomy classes that arXiv manuscripts use without defining.
struct LaTeXMathPackageTests {
    private func formulaFailures(_ source: String) -> Int {
        let url = URL(fileURLWithPath: "/virtual/paper/main.tex")
        let result = LaTeXConverter.convertWithReport(source, documentURL: url, readFile: { _ in nil })
        return result.report.diagnostics.filter { $0.kind == .formula }.count
            + result.report.diagnostics.filter { $0.kind == .unknownCommand }.count
    }

    @Test("mathtools の DeclarePairedDelimiter で定義した区切りの命令を数式で使える")
    func pairedDelimiter() {
        let source = #"""
            \documentclass{article}\usepackage{mathtools}
            \DeclarePairedDelimiter{\norm}{\lVert}{\rVert}\DeclarePairedDelimiter\abs{\lvert}{\rvert}
            \begin{document}$\norm{x} + \abs{y}$\end{document}
            """#
        #expect(formulaFailures(source) == 0)
    }

    @Test("physics の abs・norm・tr・dd・ev と、天文のクラスの角度の記号を描く")
    func physicsAndAstronomy() {
        let source = #"""
            \documentclass{mnras}\usepackage{physics}
            \begin{document}$\abs{x} \norm{v} \tr A \dd x \ev{H} \grad f$ and $3\arcsec$, $5\arcmin$, $2\degr$
            \end{document}
            """#
        #expect(formulaFailures(source) == 0)
    }

    @Test("displaylimits と nicefrac を数式で描く")
    func smallMathCommands() {
        let source = #"""
            \documentclass{article}\begin{document}$\sum\displaylimits_{i} x_i + \nicefrac{1}{2}$
            \end{document}
            """#
        #expect(formulaFailures(source) == 0)
    }
}
