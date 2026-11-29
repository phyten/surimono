import Foundation
import SurimonoFormats
import Testing

/// Review of the arXiv fixes: bounds on column types and between-column material, Harvard entries, deluxetable
/// captions and labels.
struct LaTeXReviewRound377Tests {
    @Test("引数付きの列型は宣言した数の群を読み、使わない引数を列として読まない")
    func declaredColumnArguments() {
        let body = LaTeXConverter.convert(
            #"""
            \newcolumntype{Z}[2]{p{#1}}
            \begin{tabular}{Z{2cm}{rrr}}a&b\\\end{tabular}
            """#
        ).body
        // The second group is the type's unused argument, not an `r` column for `b`.
        #expect(!body.contains("text-align: end"))
        #expect(body.contains(#"data-latex-column="p""#))
    }

    @Test("大きく広がる列型は、置き換える前に上限で断り、すぐに読み終える", .timeLimit(.minutes(1)))
    func columnTypeBudget() {
        let uses = String(repeating: "#1", count: 2000)
        let argument = String(repeating: "c", count: 200_000)
        let repeated = String(repeating: "A", count: 30_000)
        let start = Date()
        let body = LaTeXConverter.convert(
            "\\newcolumntype{Q}[1]{\(uses)}\\newcolumntype{A}{l}"
                + "\\begin{tabular}{Q{\(argument)}}a\\\\\\end{tabular}"
                + "\\begin{tabular}{\(repeated)}b\\\\\\end{tabular}"
        ).body
        #expect(Date().timeIntervalSince(start) < 5)
        #expect(body.contains(">b</td>"))
    }

    @Test("列の間の文字を行ごとに刷る分も展開の上限に数え、上限で止めて知らせる", .timeLimit(.minutes(1)))
    func materialBudget() {
        let material = String(repeating: "x", count: 4000)
        let rows = String(repeating: "1&2\\\\\n", count: 2000)
        let result = LaTeXConverter.convert(
            "\\documentclass{article}\\begin{document}\\begin{tabular}{l@{\(material)}l}\(rows)\\end{tabular}\\end{document}"
        )
        #expect(result.body.utf8.count < 4_000_000)
        #expect(!result.readingIssues.isEmpty)
    }

    @Test("\\harvarditem の著者名の中の \\harvarditem を項目として読み直さない（深い入れ子でも落ちない）", .timeLimit(.minutes(1)))
    func harvardNamesDoNotRecurse() {
        let depth = 20_000
        let nested = String(repeating: #"\harvarditem{"#, count: depth) + "x" + String(repeating: "}", count: depth)
        let list = "\\begin{thebibliography}{1}\\harvarditem{\(nested)}{2020}{k}Text.\\end{thebibliography}"
        let result = LaTeXConverter.convert(
            "\\documentclass{article}\\usepackage{natbib}\\begin{document}\\citet{k}\(list)\\end{document}")
        #expect(result.body.contains("Text."))
    }

    @Test("natbib の \\harvardand の既定は and で、agsm と kluwer の形式のときだけ & にする")
    func harvardAndDefault() {
        func entry(_ style: String) -> String {
            LaTeXConverter.convert(
                #"""
                \documentclass{article}\usepackage{natbib}\begin{document}\citet{k}
                \bibliographystyle{\#(style)}
                \begin{thebibliography}{1}\harvarditem{Writer \harvardand\ Teller}{2020}{k}Text.\end{thebibliography}
                \end{document}
                """#
            ).body
        }
        #expect(entry("plainnat").contains("Writer and Teller"))
        #expect(entry("agsm").contains("Writer &amp; Teller"))
        #expect(entry("kluwer").contains("Writer &amp; Teller"))
    }

    @Test("deluxetable の題の後の \\label は、その表の番号とアンカーを指す。コメントの指定は効かない")
    func deluxetableLabelAndComments() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{aastex}\begin{document}
            \section{One}\label{sec:one}
            \begin{deluxetable}{lc}
            %\tabletypesize{\tiny}
            \tablecaption{Second Table}
            \label{tab:second}
            \tablehead{\colhead{A} & \colhead{B}}
            \startdata
            x & 1 \\
            \enddata
            \end{deluxetable}
            See Table~\ref{tab:second}.
            \end{document}
            """#
        ).body
        #expect(!body.contains("latex-size-tiny"))
        let anchor = try? #require(
            body.firstMatch(of: /<figcaption id="([^"]+)"[^>]*><span class="latex-caption-label">Table 1/))
        let id = anchor.map { String($0.1) }
        #expect(id != nil)
        if let id { #expect(body.contains("href=\"#\(id)\">1</a>")) }
    }
}

extension LaTeXReviewRound377Tests {
    @Test("列型の大きさは UTF-8 のバイト数で確かめ、少ない文字でもバイトで上限を超える引数は断る")
    func columnTypeBytes() {
        // One character on screen, about 10,000 bytes: a base letter and its combining marks.
        let heavy = "a" + String(repeating: "\u{0301}", count: 5000)
        let uses = String(repeating: "#1", count: 10)
        let body = LaTeXConverter.convert(
            "\\newcolumntype{Q}[1]{r\(uses)}\\begin{tabular}{Q{\(heavy)}}x\\\\\\end{tabular}"
        ).body
        #expect(!body.contains("text-align: end"))
        let light = LaTeXConverter.convert(
            "\\newcolumntype{Q}[1]{r\(uses)}\\begin{tabular}{Q{a}}x\\\\\\end{tabular}"
        ).body
        #expect(light.contains("text-align: end"))
    }

    @Test("列の間の文字から作った HTML（数式の SVG）の量も行ごとに上限に数える", .timeLimit(.minutes(1)))
    func materialOutputBudget() {
        let rows = String(repeating: "1&2\\\\\n", count: 3000)
        let result = LaTeXConverter.convert(
            "\\documentclass{article}\\begin{document}\\begin{tabular}{l@{$x+y+z$}l}\(rows)\\end{tabular}\\end{document}"
        )
        #expect(result.body.utf8.count < 3_000_000)
        #expect(!result.readingIssues.isEmpty)
    }
}
