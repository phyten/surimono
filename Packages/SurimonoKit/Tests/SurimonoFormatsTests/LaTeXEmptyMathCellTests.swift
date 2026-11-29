import Foundation
import Testing

@testable import SurimonoFormats

struct LaTeXEmptyMathCellTests {
    @Test("表のセルの $$ は TeX と同じく空の数式で、行と列をまたいで数式を始めない")
    func emptyMathInCell() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\begin{document}
            \begin{tabular}{lcc}
            $f_{1}$ & $64.43$ & $$ \\
            $f_{2}$ & $57.17$ & $$ \\
            \end{tabular}
            \end{document}
            """#
        ).body
        let rows = body.components(separatedBy: "<tr").count - 1
        #expect(rows == 2)
        #expect(!body.contains("math-error"))
        #expect(!body.contains("latex-unsupported"))
    }
}

struct LaTeXDeluxeEmptyCellTests {
    @Test("deluxetable の最初の行は、見出しの後のコメントと空の数式の列があっても欠けない")
    func firstRowAfterCommentedHead() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{aastex}\begin{document}
            \begin{deluxetable}{lcc}
            \tablecaption{Frequencies}
            \tablehead{
            \colhead{}   &
            \colhead{Frequency}      &
            \colhead{Comment} &
            %\colhead{Mode Id.($sl;pl$)}
            }
            \startdata
            $f_{1}$    & $64.43390$ & $$ \\
            $f_{2}$    & $57.17794$ & $$ \\
            \enddata
            \end{deluxetable}
            \end{document}
            """#
        ).body
        #expect(body.contains("64.43390"))
        #expect(body.contains("57.17794"))
        #expect(!body.contains("latex-unsupported"))
    }
}

struct LaTeXNoalignRuleTests {
    @Test("\\noalign で太さを変える自前の罫線の後でも、\\multirow を読んで数字と * を刷らない")
    func multirowAfterNoalignRule() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\usepackage{multirow}
            \newlength\savedwidth
            \newcommand\whline{\noalign{\global\savedwidth\arrayrulewidth
                                        \global\arrayrulewidth 1pt}%
                               \hline
                               \noalign{\global\arrayrulewidth\savedwidth}}
            \begin{document}
            \begin{tabular}{cc}
            \whline
            \multirow{2}{*}{Dataset-ICDAR}
            &A\\
            &B\\
            \whline
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(!body.contains("2*"), "\(body)")
        #expect(body.contains("rowspan=\"2\""))
    }
}

struct LaTeXOverlongMultirowTests {
    @Test("書いた行より多い \\multirow は、次の行の自分の文字の上で止まり、その文字を消さない")
    func multirowStopsAtTheNextLabel() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\usepackage{multirow}\begin{document}
            \begin{tabular}{cc}
            \multirow{3}{*}{First}
            &A\\
            &B\\
            \hline
            \multirow{2}{*}{Second}
            &C\\
            &D\\
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.contains("Second"))
        #expect(body.contains(#"rowspan="2">First"#))
    }
}

struct LaTeXElsevierTimesTests {
    @Test("elsarticle の times オプションは、クラスと同じく本文を Times で組む")
    func timesOption() {
        let times = LaTeXConverter.convert(
            #"\documentclass[preprint,times]{elsarticle}\begin{document}x\end{document}"#)
        let plain = LaTeXConverter.convert(#"\documentclass[preprint]{elsarticle}\begin{document}x\end{document}"#)
        #expect(times.latexClass?.mainFontName == "Times New Roman")
        #expect(plain.latexClass?.mainFontName != "Times New Roman")
    }
}
