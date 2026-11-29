import Foundation
import SurimonoFormats
import Testing

/// arXiv sources often carry the `.bbl` that BibTeX wrote, without the `.bib` it was made from.
struct LaTeXGeneratedBibliographyTests {
    private static let bbl = #"""
        \begin{thebibliography}{2}
        \providecommand{\natexlab}[1]{#1}
        \bibitem[Writer(2020)]{writer}
        A.~Writer.
        \newblock Quiet things.
        \bibitem[Reader and Teller(2021)]{reader}
        B.~Reader and C.~Teller.
        \newblock Loud things.
        \end{thebibliography}
        """#

    private func read(
        _ source: String, files: [String: String]
    ) -> (html: String, issues: [String], unknown: [String]) {
        let stored = files.mapValues { Data($0.utf8) }
        let result = LaTeXCompatibilityTests.read(
            source, readFile: { stored[$0.standardizedFileURL.lastPathComponent] })
        return (result.html, result.issues, result.unknown)
    }

    private let manuscript = #"""
        \documentclass{article}\usepackage{natbib}
        \begin{document}As \citet{writer} and \citep{reader} say.
        \bibliographystyle{plainnat}\bibliography{refs}\end{document}
        """#

    @Test(".bib がなく主ファイルと同じ名前の .bbl があれば、その文献表で引用を解く")
    func readsBblWithoutBib() {
        let result = read(manuscript, files: ["main.bbl": Self.bbl])
        #expect(result.issues.isEmpty)
        #expect(result.unknown.isEmpty)
        #expect(!result.html.contains("latex-missing"))
        #expect(result.html.contains("Quiet things."))
        #expect(result.html.contains("Writer"))
        #expect(result.html.contains("href=\"#bib-1-2\""))
    }

    @Test(".bib が読めれば、.bbl があっても .bib から文献表を作る")
    func prefersReadableBib() {
        let bib =
            "@article{writer, author={Writer, A.}, title={From the database}, year={2020}}\n"
            + "@article{reader, author={Reader, B.}, title={Also the database}, year={2021}}\n"
        let result = read(manuscript, files: ["main.bbl": Self.bbl, "refs.bib": bib])
        #expect(result.issues.isEmpty)
        #expect(result.html.contains("From the database"))
        #expect(!result.html.contains("Quiet things."))
    }

    @Test("ほかの名前の .bbl は読まず、.bib が読めないことを知らせる")
    func ignoresOtherBbl() {
        let result = read(manuscript, files: ["other.bbl": Self.bbl])
        #expect(result.issues.contains { $0.contains("refs.bib") })
        #expect(!result.html.contains("Quiet things."))
    }

    @Test("\\bibliography に拡張子 .bbl を付けて書いても、主ファイルと同じ名前の .bbl で引用を解く")
    func bblNamedWithExtension() {
        let source = manuscript.replacingOccurrences(of: #"\bibliography{refs}"#, with: #"\bibliography{main.bbl}"#)
        let result = read(source, files: ["main.bbl": Self.bbl])
        #expect(result.issues.isEmpty)
        #expect(!result.html.contains("latex-missing"))
        #expect(result.html.contains("Quiet things."))
    }

    @Test("harvard 形式の \\harvarditem を、natbib と同じく著者と年の項目として読む")
    func harvardItems() {
        let list = #"""
            \begin{thebibliography}{xx}
            \harvarditem{Writer \harvardand\ Teller}{2020}{writer}
            Writer, A. \harvardand\ Teller, C. \harvardyearleft 2020\harvardyearright, Quiet things.
            \harvarditem[Reader et~al.]{Reader, Teller \harvardand\ Writer}{2021}{reader}
            Reader, B. \harvardyearleft 2021\harvardyearright, Loud things.
            \end{thebibliography}
            """#
        // A journal's own `.bst`, whose name says nothing about how it cites.
        let source = manuscript.replacingOccurrences(of: "{plainnat}", with: "{journal_own}")
        let result = read(source, files: ["main.bbl": list])
        #expect(result.issues.isEmpty)
        #expect(result.unknown.isEmpty)
        #expect(!result.html.contains("latex-missing"))
        #expect(!result.html.contains("harvard"))
        #expect(result.html.contains("Writer &amp; Teller"))
        #expect(result.html.contains("Reader et"))
        #expect(result.html.contains("(2020)"))
        #expect(result.html.contains("Loud things."))
        // Every entry carries an author-year label, so natbib cites by name and year, not by number.
        #expect(result.html.contains("latex-author-year"))
    }

    @Test("biblatex が書いた .bbl は文献表として読まない")
    func ignoresBiblatexData() {
        let data =
            #"\refsection{0}\datalist[entry]{nty/global//global/global}\entry{writer}{article}{}\endentry\enddatalist\endrefsection"#
        let result = read(manuscript, files: ["main.bbl": data])
        #expect(result.issues.contains { $0.contains("refs.bib") })
    }

    @Test("mnras.bst の citeauthoryear のラベルから、著者と年の引用を作る")
    func authorYearLabelMacro() {
        let list = #"""
            \begin{thebibliography}{}
            \makeatletter\relax\makeatother
            \bibitem[\protect\citeauthoryear{Writer, Reader \& Teller}{Writer et~al.}{2020}]{writer}
            Writer A., Reader B., Teller C., 2020, \mn@doi [MNRAS] {10.0000/example}
            \end{thebibliography}
            """#
        let source = #"""
            \documentclass[usenatbib]{mnras}\begin{document}As \citet{writer} say.\bibliography{refs}\end{document}
            """#
        let result = read(source, files: ["main.bbl": list])
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Writer et"))
        #expect(result.html.contains("2020"))
        #expect(result.html.contains("doi:"))
        #expect(!result.html.contains("citeauthoryear"))
    }
}

extension LaTeXGeneratedBibliographyTests {
    @Test("同じ著者の繰り返しを示す \\bysame を罫として出し、未知の命令にしない")
    func bysame() {
        let result = LaTeXConverter.convertWithReport(
            #"\begin{thebibliography}{1}\bibitem{a}A.~Writer, One.\bibitem{b}\bysame, Two.\end{thebibliography}"#)
        #expect(result.1.diagnostics.isEmpty)
        #expect(result.0.body.contains("\u{2014}\u{2014}\u{2014}, Two."))
    }
}
