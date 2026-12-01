import Foundation
import SurimonoFormats
import Testing

/// Low-level and preamble commands that arXiv manuscripts use without printing anything of their own.
struct LaTeXCompatibilityTests {
    static func read(
        _ source: String, readFile: @escaping @Sendable (URL) -> Data? = { _ in nil },
        fileExists: @escaping @Sendable (URL) -> Bool = { _ in false }
    ) -> (html: String, unknown: [String], issues: [String]) {
        let url = URL(fileURLWithPath: "/virtual/paper/main.tex")
        let result = LaTeXConverter.convertWithReport(
            source, documentURL: url, fileExists: fileExists, readFile: readFile)
        let unknown = result.report.diagnostics.filter { [.unknownCommand, .unknownEnvironment].contains($0.kind) }
        return (result.fragment.body, unknown.map(\.name), result.fragment.readingIssues)
    }

    @Test("pdfTeX の整数の代入は値まで読み、本文に数字を残さない")
    func integerAssignments() {
        let result = Self.read(
            #"\pdfoutput=1 \pdfminorversion 5\documentclass{article}\begin{document}Alpha\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Alpha"))
        #expect(!result.html.contains("1"))
        #expect(!result.html.contains("5"))
    }

    @Test("前置きの体裁だけの命令は、引数ごと読み飛ばして知らせない")
    func preambleSettings() {
        let result = Self.read(
            #"""
            \documentclass{article}
            \IEEEoverridecommandlockouts\overrideIEEEmargins
            \DeclareMathAlphabet{\mathpzc}{OT1}{pzc}{m}{it}
            \SetMathAlphabet{\mathcal}{bold}{OMS}{cmsy}{b}{n}
            \newfont{\bigfont}{cmr10 at 20pt}
            \floatname{algorithm}{Procedure}\floatstyle{ruled}\newfloat{listing}{tbp}{lol}[section]
            \restylefloat{figure}\bibpunct{(}{)}{;}{a}{,}{,}
            \begin{document}Alpha\FloatBarrier{} beta\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Alpha"))
        #expect(!result.html.contains("Procedure"))
        #expect(!result.html.contains("cmr10"))
        #expect(!result.html.contains("pzc"))
    }

    @Test("書体の宣言 fontsize と selectfont は、寸法を本文に残さない")
    func fontSelection() {
        let result = Self.read(
            #"\documentclass{article}\begin{document}{\fontsize{9}{11}\selectfont Small} text\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Small"))
        #expect(!result.html.contains("11"))
    }

    @Test("begingroup と endgroup の中の定義は、外へ漏れない")
    func groupsScopeDefinitions() {
        let result = Self.read(
            #"""
            \documentclass{article}\newcommand{\who}{outer}
            \begin{document}\begingroup\renewcommand{\who}{inner}\who\endgroup{} and \who\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("inner and outer"))
    }

    @Test("vskip は伸び縮みも含めてグルーを読み、縦の空きにする")
    func verticalSkip() {
        let result = Self.read(
            #"\documentclass{article}\begin{document}Alpha\vskip 6pt plus 2pt minus 1pt Beta\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("latex-vspace"))
        #expect(!result.html.contains("plus"))
        #expect(result.html.contains("Beta"))
    }

    @Test("文中の @ の空き、penalty、hskip、long は字を残さない")
    func spacingPrimitives() {
        let result = Self.read(
            #"\documentclass{article}\begin{document}NASA\@. Then\penalty 10000\hskip 2em plus 1fil end.\end{document}"#
        )
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("NASA. Then"))
        #expect(!result.html.contains("10000"))
        #expect(!result.html.contains("2em"))
    }

    @Test("AtBeginDocument の中身は本文の始めに読む")
    func atBeginDocument() {
        let result = Self.read(
            #"""
            \documentclass{article}\AtBeginDocument{\renewcommand{\who}{late}}\newcommand{\who}{early}
            \begin{document}\who\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("late"))
        #expect(!result.html.contains("early"))
    }

    @Test("romannumeral は数をローマ数字の小文字で出す")
    func romanNumerals() {
        let result = Self.read(#"\documentclass{article}\begin{document}Part \romannumeral 14\relax.\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Part xiv."))
    }

    @Test("centerline は引数の文を中央に置く")
    func centerLine() {
        let result = Self.read(#"\documentclass{article}\begin{document}\centerline{Middle words}\end{document}"#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Middle words"))
        #expect(result.html.contains("center"))
    }

    @Test("IfFileExists はファイルがあるかで枝を選ぶ")
    func fileExistence() {
        let present = URL(fileURLWithPath: "/virtual/paper/here.sty")
        let result = Self.read(
            #"\documentclass{article}\begin{document}\IfFileExists{here.sty}{Yes}{No} \IfFileExists{gone.sty}{Yes}{No}\end{document}"#,
            fileExists: { $0.standardizedFileURL == present })
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("Yes No"))
    }

    @Test("IfFileExists は画像や PDF も、入力したファイルの場所から主文書の場所まで探して見つける")
    func fileExistenceOfImagesFromAnInput() {
        let present: Set<String> = ["/virtual/paper/images/flow.pdf", "/virtual/paper/latex/intro.tex"]
        let result = Self.read(
            #"\documentclass{article}\begin{document}\input{latex/intro}\end{document}"#,
            readFile: { url in
                url.standardizedFileURL.path == "/virtual/paper/latex/intro.tex"
                    ? Data(#"\IfFileExists{images/flow.pdf}{Found}{Missing}"#.utf8) : nil
            },
            fileExists: { present.contains($0.standardizedFileURL.path) })
        #expect(result.html.contains("Found"))
        #expect(!result.html.contains("Missing"))
    }

    @Test("前置きの先読みと本文の変換は、IfFileExists で同じ枝を選んで同じスタイルになる")
    func fileExistenceInThePreambleLookAhead() throws {
        let source =
            #"\documentclass{article}\IfFileExists{venue.flag}{\usepackage[final]{acl}}{}\begin{document}Body\end{document}"#
        let url = URL(fileURLWithPath: "/virtual/paper/main.tex")
        let exists: @Sendable (URL) -> Bool = { $0.standardizedFileURL.path == "/virtual/paper/venue.flag" }
        let lookAhead = LaTeXConverter.documentClassInfo(source, documentURL: url, fileExists: exists)
        let body = try #require(LaTeXConverter.convert(source, documentURL: url, fileExists: exists).latexClass)
        #expect(lookAhead.resolvedStyle?.family == .acl)
        #expect(body.resolvedStyle?.family == lookAhead.resolvedStyle?.family)
    }

    @Test("前置きの makeatletter の後の @ifundefined は、定義の有無で枝を選ぶ")
    func internalDefinitionTest() {
        let result = Self.read(
            #"""
            \documentclass{article}\makeatletter
            \@ifundefined{surimonoNothing}{\newcommand{\picked}{absent}}{\newcommand{\picked}{present}}
            \makeatother\begin{document}\picked\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("absent"))
    }

    @Test("bgroup と egroup も、中の宣言を外へ漏らさない")
    func implicitBraces() {
        let result = Self.read(
            #"""
            \documentclass{article}\newcommand{\who}{outer}
            \begin{document}\bgroup\renewcommand{\who}{inner}\who\egroup{} and \who\end{document}
            """#)
        #expect(result.unknown.isEmpty)
        #expect(result.html.contains("inner and outer"))
    }
}
