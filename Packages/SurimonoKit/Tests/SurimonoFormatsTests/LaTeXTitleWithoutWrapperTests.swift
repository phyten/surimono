import Foundation
import SurimonoFormats
import Testing

/// Title blocks written without the wrapper the template uses.
struct LaTeXTitleWithoutWrapperTests {
    @Test("ICML の \\icmltitle 一式を \\twocolumn[...] で囲まずに書いても、表題・著者・所属を出す")
    func icmlWithoutTwocolumn() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}\usepackage[accepted]{icml2024}
            \begin{document}\onecolumn
            \icmltitle{A Quiet Title}
            \icmlsetsymbol{equal}{*}
            \begin{icmlauthorlist}\icmlauthor{Ann Writer}{equal,inst}\icmlauthor{Bo Reader}{inst}\end{icmlauthorlist}
            \icmlaffiliation{inst}{Example Institute}
            \printAffiliationsAndNotice{\icmlEqualContribution}
            \begin{abstract}Short.\end{abstract}
            \section{Intro}Text.
            \end{document}
            """#
        ).body
        #expect(body.contains("latex-front-title"))
        #expect(body.contains("A Quiet Title"))
        #expect(body.contains("Ann Writer"))
        #expect(body.contains("Example Institute"))
        #expect(body.components(separatedBy: "A Quiet Title").count - 1 >= 1)
        let title = body.range(of: "A Quiet Title")
        let abstract = body.range(of: "Short.")
        #expect(title != nil && abstract != nil && title!.lowerBound < abstract!.lowerBound)
    }
}

extension LaTeXTitleWithoutWrapperTests {
    @Test("AASTeX は \\maketitle がなくても、abstract の始まりで表題・著者・所属を出す")
    func aastexAtAbstract() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass[12pt,preprint]{aastex}\begin{document}
            \title{A Star Near Here}\author{Ann Writer}\affil{Example Observatory}
            \begin{abstract}Short.\end{abstract}
            \section{Introduction}Text.
            \end{document}
            """#
        ).body
        #expect(body.contains("latex-front-title"))
        #expect(body.contains("Ann Writer"))
        #expect(body.contains("Example Observatory"))
        let title = body.range(of: "A Star Near Here")
        let abstract = body.range(of: "Short.")
        #expect(title != nil && abstract != nil && title!.lowerBound < abstract!.lowerBound)
        #expect(body.components(separatedBy: "A Star Near Here").count - 1 == 1)
    }
}

extension LaTeXTitleWithoutWrapperTests {
    @Test("AASTeX の deluxetable を、題・見出しの行・本文の行・注のある表として組む")
    func deluxetable() {
        let result = LaTeXConverter.convertWithReport(
            #"""
            \documentclass{aastex}\begin{document}
            \begin{deluxetable}{lcc}
            \tabletypesize{\small}\tablewidth{0pc}\tablenum{1}
            \tablecaption{Measured Things\label{tab1}}
            \tablehead{\colhead{Name} & \colhead{Value} & \colhead{Error}}
            \startdata
            A & $1.0\tablenotemark{a}$ & 0.1 \\
            B & 2.0 & \nodata \\
            \enddata
            \tablenotetext{a}{From the first run.}
            \end{deluxetable}
            See Table~\ref{tab1}.
            \end{document}
            """#)
        let body = result.0.body
        #expect(result.1.diagnostics.isEmpty)
        #expect(body.contains("latex-tabular"))
        #expect(body.contains("Measured Things"))
        #expect(body.contains(">Name</"))
        #expect(body.contains(">B</td>"))
        #expect(body.contains("From the first run."))
        #expect(!body.contains("startdata"))
        #expect(!body.contains("lcc"))
        #expect(body.components(separatedBy: "<tr").count - 1 == 3)
    }
}

extension LaTeXTitleWithoutWrapperTests {
    @Test("学会のスタイルの英語の原稿が kotex を読んでも、名称を韓国語にせず学会の体裁のままにする")
    func koreanPackageInConferencePaper() {
        let fragment = LaTeXConverter.convert(
            #"""
            \documentclass[11pt]{article}\usepackage[final]{acl}\usepackage{kotex}
            \begin{document}\begin{figure}x\caption{One}\end{figure}\end{document}
            """#)
        #expect(fragment.language != "ko")
        #expect(fragment.body.contains("Figure"))
        #expect(!fragment.body.contains("그림"))
    }
}
