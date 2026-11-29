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

    @Test("表のセルの $$ の後に同じセルの文中の数式があっても、別行の数式を始めない")
    func emptyMathBeforeInlineMathInCell() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\begin{document}
            \begin{tabular}{lc}
            A & $$ $x$ \\
            B & C \\
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.components(separatedBy: "<tr").count - 1 == 2)
        #expect(!body.contains("math-block"))
        #expect(!body.contains("math-error"))
        #expect(body.contains(">C<"), "\(body)")
    }
}

struct LaTeXParagraphCellMathTests {
    @Test("段落の列（p）のセルの $$…$$ は、TeX と同じく別行の数式として組む")
    func displayMathInParagraphColumn() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\begin{document}
            \begin{tabular}{p{5cm}}
            Before $$x^2+1$$ after \\
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.contains("math-block"), "\(body)")
        #expect(!body.contains(">x^2+1"), "\(body)")
    }

    @Test("\\multicolumn で段落の列にしたセルの $$…$$ も、別行の数式として組む")
    func displayMathInParagraphMulticolumn() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\begin{document}
            \begin{tabular}{c}
            \multicolumn{1}{p{5cm}}{Before $$x^2+1$$ after} \\
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.contains("math-block"), "\(body)")
        #expect(!body.contains(">x^2+1"), "\(body)")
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

    @Test("表のセルに書いた \\verb の罫線マクロの名前は、定義の中身に置き換えない")
    func verbatimRuleMacroNameStays() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}
            \newcommand{\whline}{\noalign{\hrule height 1pt}}
            \begin{document}
            \begin{tabular}{cc}
            \whline
            Write & \verb|\whline| \\
            \whline
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.contains("\\whline"), "\(body)")
        #expect(!body.contains("hrule"))
    }

    @Test("行の区切りを含む自前の罫線マクロは、展開した区切りで行を分ける")
    func ruleMacroWithRowEndSplitsRows() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}
            \newcommand{\FirstRow}{\hline A & B \\}
            \begin{document}
            \begin{tabular}{cc}
            \FirstRow C & D \\
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.components(separatedBy: "<tr").count - 1 == 2, "\(body)")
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

    @Test("\\multicolumn の後の \\multirow は、下の行の同じ列が空なら書いた行数のまま広がる")
    func multirowAfterMulticolumnKeepsItsSpan() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\usepackage{multirow}\begin{document}
            \begin{tabular}{ccc}
            \multicolumn{2}{c}{AB} & \multirow{2}{*}{G} \\
            A & B & \\
            \end{tabular}
            \end{document}
            """#
        ).body
        #expect(body.contains(#"rowspan="2">G"#), "\(body)")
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
