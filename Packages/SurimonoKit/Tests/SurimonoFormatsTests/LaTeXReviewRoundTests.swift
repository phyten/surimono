import Foundation
import Testing

@testable import SurimonoFormats

/// The cases the review of the arXiv classes found: authors, arguments, table notes and generated bibliographies.
struct LaTeXReviewRoundTests {
    private func read(
        _ source: String, files: [String: String] = [:]
    ) -> (html: String, unknown: [String], issues: [String]) {
        let stored = files.mapValues { Data($0.utf8) }
        let url = URL(fileURLWithPath: "/virtual/paper/main.tex")
        let result = LaTeXConverter.convertWithReport(
            source, documentURL: url, readFile: { stored[$0.standardizedFileURL.lastPathComponent] })
        let unknown = result.report.diagnostics.filter { [.unknownCommand, .unknownEnvironment].contains($0.kind) }
        return (result.fragment.body, unknown.map(\.name), result.fragment.readingIssues)
    }

    @Test("LIPIcs の著者は 5 つの引数を読み、全員と所属を表題に出す")
    func lipicsAuthors() {
        let result = read(
            #"""
            \documentclass{lipics-v2021}\title{On Things}
            \author{Ann Lee}{First University, Town}{ann@example.org}{https://orcid.org/0000-0002-1825-0097}{}
            \author{Bo Kim}{Second Institute \and \url{https://example.org}}{bo@example.org}{}{Grant 1}
            \begin{document}\maketitle Body.\end{document}
            """#)
        #expect(result.html.contains("Ann Lee"))
        #expect(result.html.contains("Bo Kim"))
        #expect(result.html.contains("First University, Town"))
        #expect(result.html.contains("Second Institute"))
        #expect(!result.html.contains("Body.Bo"))
    }

    @Test("IFAC の複数の著者は、ラベルで共有の所属に結ぶ")
    func ifacAuthors() {
        let result = read(
            #"""
            \documentclass{ifacconf}\begin{document}\begin{frontmatter}\title{On Things}
            \author[First]{Ann Lee}\author[First]{Bo Kim}\author[Second]{Cy Wu}
            \address[First]{First University}\address[Second]{Second Institute}
            \end{frontmatter}Body.\end{document}
            """#)
        for name in ["Ann Lee", "Bo Kim", "Cy Wu", "First University", "Second Institute"] {
            #expect(result.html.contains(name), "\(name)")
        }
        #expect(result.html.contains("<sup class=\"latex-front-mark\">a</sup>"))
        #expect(result.html.contains("<sup class=\"latex-front-mark\">b</sup>"))
    }

    @Test("引数を取らない命令の直後の角括弧は本文に残す")
    func bracketsAfterArgumentlessCommand() {
        let result = read(#"\documentclass{article}\begin{document}Here\FloatBarrier [note] stays.\end{document}"#)
        #expect(result.html.contains("[note] stays."))
    }

    @Test("値の欠けた整数の代入は、次の命令を食べずに知らせる")
    func incompleteIntegerAssignment() {
        let result = read(#"\documentclass{article}\begin{document}\pdfoutput= \section{Kept}Body.\end{document}"#)
        #expect(result.html.contains("Kept"))
        #expect(result.unknown == [#"\pdfoutput"#])
    }

    @Test("item のない表注も、オプションを除いて文章を残す")
    func tableNotesWithoutItems() {
        let result = read(
            #"""
            \documentclass{article}\begin{document}\begin{table}\begin{tabular}{c}x\end{tabular}
            \begin{tablenotes}[flushleft]Values are means.\end{tablenotes}
            \begin{tablenotes}Lead text. \item[a] First note.\end{tablenotes}\end{table}\end{document}
            """#)
        #expect(result.html.contains("Values are means."))
        #expect(!result.html.contains("flushleft"))
        #expect(result.html.contains("Lead text."))
        #expect(result.html.contains("First note."))
    }

    @Test(".bbl はコメントの中の境界を選ばず、環境の外の命令を本文に読まない")
    func bblBoundaries() {
        let bbl = #"""
            % \end{thebibliography} in a comment
            \begin{thebibliography}{1}
            \bibitem{writer} A. Writer, Quiet things.
            \end{thebibliography}
            \section{Leaked}
            % \end{thebibliography}
            """#
        let result = read(
            #"\documentclass{article}\begin{document}See \cite{writer}.\bibliography{refs}\end{document}"#,
            files: ["main.bbl": bbl])
        #expect(result.html.contains("Quiet things."))
        #expect(!result.html.contains("Leaked"))
        #expect(!result.html.contains("latex-missing"))
    }

    @Test("大きな .bbl も、読めたら文献表を出し、黙って何も出さないことはない")
    func largeBblIsNotDroppedSilently() {
        // The style's preamble before the first entry is long; it is charged once when the file is read.
        let padding = "%" + String(repeating: "x", count: 1_100_000) + "\n"
        let bbl =
            "\\begin{thebibliography}{1}\n" + padding
            + "\\bibitem{writer} A. Writer, Quiet things.\n\\end{thebibliography}\n"
        let result = read(
            #"\documentclass{article}\begin{document}See \cite{writer}.\bibliography{refs}\end{document}"#,
            files: ["main.bbl": bbl])
        #expect(result.html.contains("Quiet things.") || result.issues.contains { $0.contains("refs.bib") })
    }

    @Test("入力した先で本文が始まるときも、AtBeginDocument の中身を読む")
    func atBeginDocumentInInput() {
        let body = #"\begin{document}\who\end{document}"#
        let result = read(
            #"\documentclass{article}\newcommand{\who}{early}\AtBeginDocument{\renewcommand{\who}{late}}\input{body}"#,
            files: ["body.tex": body])
        #expect(result.html.contains("late"))
    }

    @Test("IFAC のラベル付きの thanks は、ラベルの語を刷らずに thanksref の注にする")
    func ifacLabelledThanks() {
        let result = read(
            #"""
            \documentclass{ifacconf}\begin{document}\begin{frontmatter}
            \title{On Things\thanksref{footnoteinfo}}
            \thanks[footnoteinfo]{Funded by a grant.}
            \author[First]{Ann Lee}\address[First]{First University}
            \end{frontmatter}Body.\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Funded by a grant."))
        #expect(!result.html.contains("footnoteinfo"))
    }

    @Test("acmart の received の段階の指定は、本文に残さず知らせもしない")
    func receivedWithStage() {
        let result = read(
            #"\documentclass{article}\begin{document}\received{1 May}\received[revised]{2 June}Body.\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(!result.html.contains("revised"))
    }
}
