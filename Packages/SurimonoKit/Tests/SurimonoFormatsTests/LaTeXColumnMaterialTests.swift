import Foundation
import SurimonoFormats
import Testing

/// Column specifications as arXiv tables write them: material between columns and widths of the columns.
struct LaTeXColumnMaterialTests {
    private func table(_ spec: String, _ rows: String) -> String {
        LaTeXConverter.convert("\\begin{tabular}{\(spec)}\(rows)\\end{tabular}").body
    }

    @Test("@{.} の列間の文字を左の列の末尾に出し、小数点の両側の空きを詰める")
    func decimalPoint() {
        let body = table("r@{.}l", "0&350\\\\12&5\\\\")
        #expect(body.contains(">0.</td>"))
        #expect(body.contains(">12.</td>"))
        #expect(body.contains("padding-inline-end: 0"))
        #expect(body.contains("padding-inline-start: 0"))
    }

    @Test("@{} と !{} の文字も、表の先頭なら最初の列の前に出す")
    func leadingMaterial() {
        let body = table("@{(}l@{)}!{/}l", "a&b\\\\")
        #expect(body.contains(">(a)/</td>"))
    }

    @Test("文字を持たない @{\\extracolsep{\\fill}} は、空きを詰めるだけで何も出さない")
    func extraColumnSeparation() {
        let result = LaTeXConverter.convertWithReport(
            "\\begin{tabular*}{\\textwidth}{@{\\extracolsep{\\fill}}ll}a&b\\\\\\end{tabular*}")
        #expect(result.1.diagnostics.isEmpty)
        #expect(result.0.body.contains(">a</td>"))
    }

    @Test("\\multicolumn がまたぐ列の間の文字は出さず、その指定の文字だけを出す")
    func multicolumnMaterial() {
        let body = table("r@{.}l", "\\multicolumn{2}{c}{Mean}\\\\1&5\\\\")
        #expect(body.contains(">Mean</td>"))
        #expect(body.contains(">1.</td>"))
    }
}

extension LaTeXColumnMaterialTests {
    @Test("引数を取る \\newcolumntype の列型を、引数を入れた指定として読み、幅のある段落の列にする")
    func parameterizedColumnType() {
        let body = LaTeXConverter.convert(
            #"""
            \newcolumntype{P}[1]{>{\raggedright\arraybackslash}p{#1}}
            \begin{tabular}{lP{3cm}}a&long words\\\end{tabular}
            """#
        ).body
        #expect(body.contains(#"data-latex-column="p""#))
        #expect(body.contains("width: "))
        #expect(body.contains("text-align: start"))
        #expect(!body.contains("3cm</td>"))
        #expect(body.contains(">long words</td>"))
    }

    @Test("!{\\vrule} の列間は文字として出さず、縦の罫線にする")
    func verticalRuleMaterial() {
        let body = LaTeXConverter.convert(
            #"""
            \newcolumntype{I}{!{\vrule width 0.5pt}}
            \begin{tabular}{lIl}a&b\\\end{tabular}
            """#
        ).body
        #expect(!body.contains("vrule"))
        #expect(!body.contains("width 0.5pt"))
        #expect(body.contains("border-right"))
    }
}

extension LaTeXColumnMaterialTests {
    @Test("siunitx の S[table-format=1.3] の選択肢を列の文字として読まず、1 つの列にする")
    func siunitxColumnOptions() {
        let body = LaTeXConverter.convert(
            #"\begin{tabular}{l S[table-format=1.3] S[table-format=1.3]}a&0.375&{500}\\\end{tabular}"#
        ).body
        #expect(body.components(separatedBy: "<col").count - 1 == 0)
        // Three columns, all centered after the first: none from the letters of the options.
        let cells = body.components(separatedBy: "<td").dropFirst()
        #expect(cells.count == 3)
        #expect(cells.dropFirst().allSatisfy { $0.contains("text-align: center") })
        #expect(
            LaTeXConverter.convert(#"\begin{tabular}{lS[table-format=1.3]l}a&b&c\\\end{tabular}"#).body
                .components(separatedBy: "text-align: start").count - 1 == 2)
    }
}

extension LaTeXColumnMaterialTests {
    @Test("表の前の \\footnotesize などの大きさの宣言を、欧文の表の文字にも効かせる")
    func sizeDeclarationBeforeTable() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\begin{document}
            \begin{table}\footnotesize\centering\caption{C}\begin{tabular}{l}a\\\end{tabular}\end{table}
            \begin{tabular}{l}b\\\end{tabular}
            \end{document}
            """#
        ).body
        let tables = body.components(separatedBy: "<table").dropFirst()
        #expect(tables.count == 2)
        #expect(tables.first?.prefix(200).contains("font-size: var(--latex-size-footnotesize, 0.8em)") == true)
        #expect(tables.last?.prefix(200).contains("font-size") == false)
    }
}

extension LaTeXColumnMaterialTests {
    @Test("\\resizebox の中の tabularx の \\textwidth は、行の幅ではなく本文の幅として組む")
    func tabularxInResizebox() {
        let body = LaTeXConverter.convert(
            #"\resizebox{\textwidth}{!}{\begin{tabularx}{\textwidth}{XX}a&b\\\end{tabularx}}"#
        ).body
        #expect(body.contains("width: calc(1 * var(--latex-class-width, 100%))"))
        let plain = LaTeXConverter.convert(#"\begin{tabularx}{\textwidth}{XX}a&b\\\end{tabularx}"#).body
        #expect(plain.contains("width: 100%"))
    }
}
