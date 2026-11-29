import Foundation
import SurimonoFormats
import Testing

/// Arguments that set something up, which must not reach the page as words.
struct LaTeXSettingFragmentTests {
    @Test("acmart の \\setcopyright などの書誌の設定は、引数を紙面に出さない")
    func acmMetadata() {
        let result = LaTeXConverter.convertWithReport(
            #"""
            \documentclass{acmart}\setcopyright{none}\acmDOI{10.0/x}\acmConference[C '26]{Conf}{May}{Here}
            \acmBooktitle{Proceedings}\settopmatter{authorsperrow=3}
            \begin{document}\typeout{TEXTWIDTH=\the\textwidth}\message{log only}Body.\end{document}
            """#)
        let body = result.0.body
        #expect(!body.contains("none"))
        #expect(!body.contains("10.0/x"))
        #expect(!body.contains("Proceedings"))
        #expect(!body.contains("Conf"))
        #expect(!body.contains("authorsperrow"))
        #expect(!body.contains("TEXTWIDTH"))
        #expect(!body.contains("log only"))
        #expect(result.1.diagnostics.isEmpty)
        #expect(body.contains("Body."))
    }

    @Test("textpos の textblock の幅と位置は出さず、中の文だけを出す")
    func textblock() {
        let result = LaTeXConverter.convertWithReport(
            #"""
            \documentclass{article}\usepackage[absolute]{textpos}\begin{document}
            \begin{textblock*}{20cm}(1cm,25cm)
            Published somewhere.
            \end{textblock*}
            \begin{textblock}{5}[0.5,0](2,3)Note.\end{textblock}
            \end{document}
            """#)
        let body = result.0.body
        #expect(!body.contains("20cm"))
        #expect(!body.contains("(1cm"))
        #expect(!body.contains("(2,3)"))
        #expect(!body.contains("0.5,0"))
        #expect(body.contains("Published somewhere."))
        #expect(body.contains("Note."))
        #expect(result.1.diagnostics.isEmpty)
    }
}

extension LaTeXSettingFragmentTests {
    @Test("本文で \\makeatletter の下に書いた \\@ifundefined と \\let の内部名を、言葉として出さない")
    func kernelInternalsInBody() {
        let result = LaTeXConverter.convertWithReport(
            #"""
            \documentclass{article}\begin{document}
            \begingroup\makeatletter
            \@ifundefined{ifGPcolor}{\newif\ifGPcolor}{}%
            \let\gpladd\g@addto@macro
            \makeatother
            Shown.\endgroup
            \end{document}
            """#)
        let body = result.0.body
        #expect(!body.contains("ifundefined"))
        #expect(!body.contains("ifGPcolor"))
        #expect(!body.contains("addto"))
        #expect(body.contains("Shown."))
    }
}

extension LaTeXSettingFragmentTests {
    @Test("PDF の 2 ページ目以降を page= で指す画像は、1 ページ目しか出せないことをファイルごとに 1 度知らせる")
    func pdfPageOption() {
        let folder = URL(fileURLWithPath: "/surimono-tests/paper")
        let result = LaTeXConverter.convert(
            #"""
            \documentclass{article}\usepackage{graphicx}\begin{document}
            \includegraphics[page=3,width=2cm]{plots.pdf}\includegraphics[page=4]{plots.pdf}
            \includegraphics[page=1]{other.pdf}
            \end{document}
            """#,
            directory: folder,
            imageExists: { _ in true })
        let notes = result.readingIssues.filter { $0.contains("page") || $0.contains("ページ") }
        #expect(notes.count == 1)
        #expect(notes.first?.contains("plots.pdf") == true)
    }
}

extension LaTeXSettingFragmentTests {
    @Test("波括弧のない \\input xypic を 1 文字ではなく名前として読み、配布物のマクロのファイルは知らせない")
    func plainInput() {
        let source = #"\documentclass{article}\input xypic\begin{document}Body.\end{document}"#
        let result = LaTeXConverter.convert(source, directory: URL(fileURLWithPath: "/surimono-tests/paper"))
        #expect(!result.body.contains("x.tex"))
        #expect(!result.body.contains("could not be read"))
        #expect(result.readingIssues.isEmpty)
        #expect(result.body.contains("Body."))
        let local = LaTeXConverter.convert(
            #"\documentclass{article}\begin{document}\input parts Body.\end{document}"#,
            directory: URL(fileURLWithPath: "/surimono-tests/paper"),
            readFile: { $0.lastPathComponent == "parts.tex" ? Data("From parts.".utf8) : nil })
        #expect(local.body.contains("From parts."))
        #expect(local.body.contains("Body."))
    }
}
