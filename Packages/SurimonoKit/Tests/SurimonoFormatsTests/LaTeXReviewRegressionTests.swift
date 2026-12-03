import Foundation
import SurimonoFormats
import Testing

struct LaTeXReviewRegressionTests {
    private func body(_ source: String) -> String { LaTeXConverter.convert(source).body }

    @Test(
        "用紙を指定しない原稿は読むPDFにも選択中の用紙を使う",
        arguments: [
            #"\documentclass{article}\usepackage{graphicx}"#, #"\documentclass{book}\usepackage{hyperref}"#,
            #"\documentclass{report}\usepackage{tikz,pgfplots,lscape}"#,
            #"\documentclass{article}\usepackage[margin=23mm]{geometry}"#,
            #"\documentclass[conference]{IEEEtran}"#, #"\documentclass{memoir}"#,
            #"\documentclass[preprint]{elsarticle}"#,
        ])
    func inheritedPaper(_ preamble: String) throws {
        let info = try #require(LaTeXConverter.convert(preamble + #"\begin{document}Ink.\end{document}"#).latexClass)
        #expect(info.declaredPaperSize == nil)
    }

    @Test(
        "読むPDFの用紙はクラス・geometry・レジスター・学会書式による指定を区別する",
        arguments: [
            (#"\documentclass[letterpaper]{article}"#, 612.0, 792.0),
            (#"\documentclass[a5paper]{book}"#, 419.528, 595.276),
            (#"\documentclass{article}\usepackage[b5paper]{geometry}"#, 498.898, 708.661),
            (#"\documentclass{article}\usepackage{geometry}\geometry{papersize={500bp,700bp}}"#, 500, 700),
            (#"\documentclass{article}\usepackage[paperwidth=518bp,paperheight=678bp]{geometry}"#, 518, 678),
            (#"\documentclass{article}\paperwidth=510bp\setlength{\paperheight}{720bp}"#, 510, 720),
            (#"\documentclass[a4paper]{article}\pdfpagewidth=700bp\pdfpageheight=500bp"#, 700, 500),
            (
                #"\documentclass{article}\PassOptionsToPackage{a5paper}{geometry}\usepackage{geometry}"#, 419.528,
                595.276
            ),
            (
                #"\documentclass[a4paper]{article}\pdfpagewidth=\paperheight\pdfpageheight=\paperwidth"#, 841.890,
                595.276
            ),
            (#"\documentclass{article}\usepackage{neurips_2026}"#, 612, 792),
            (#"\documentclass{article}\usepackage{acl}"#, 595.276, 841.890),
        ])
    func declaredPaper(_ example: (String, Double, Double)) throws {
        let size = try #require(
            LaTeXConverter.convert(example.0 + #"\begin{document}Ink.\end{document}"#).latexClass?.declaredPaperSize)
        #expect(abs(size.width - example.1) < 0.01)
        #expect(abs(size.height - example.2) < 0.01)
    }

    @Test("見出しの題の中のラベルはその見出しの番号とリンク先を指す")
    func labelsInsideHeadings() {
        let html = body(
            #"""
            \documentclass{book}\begin{document}
            \part{部\label{p}}\chapter{章\label{c}}
            \section{前}\section{導入\label{s}}\subsection{細目\label{ss}}
            \ref{p}/\ref{c}/\ref{s}/\ref{ss}
            \end{document}
            """#)
        #expect(
            html.contains(
                "<a class=\"latex-number-ref\" href=\"#part-1\">I</a>/<a class=\"latex-number-ref\" href=\"#sec-1\">1</a>"
            ))
        #expect(
            html.contains(
                "<a class=\"latex-number-ref\" href=\"#sec-1-2\">1.2</a>/<a class=\"latex-number-ref\" href=\"#sec-1-2-1\">1.2.1</a>"
            ))
    }

    @Test("図と表の題の中のラベルはその図と表の独立した番号を指す")
    func labelsInsideCaptions() {
        let html = body(
            #"""
            \section{前}\section{後}
            \begin{figure}\caption{図\label{f1}}\end{figure}
            \begin{table}\caption{表\label{t1}}\end{table}
            \begin{figure}\caption[短い題]{次の図\label{f2}}\end{figure}
            \ref{f1}/\ref{t1}/\ref{f2}
            """#)
        #expect(
            html.contains(
                "<a class=\"latex-number-ref\" href=\"#fig-1\">1</a>/<a class=\"latex-number-ref\" href=\"#tab-1\">1</a>/<a class=\"latex-number-ref\" href=\"#fig-2\">2</a>"
            ))
    }

    @Test("定理の補足題の中のラベルは現在の定理の番号を指す")
    func labelsInsideTheoremNotes() {
        let html = body(
            #"""
            \newtheorem{thm}{定理}[section]\section{前}\section{後}
            \begin{thm}[最初\label{t1}]本文\end{thm}
            \begin{thm}[次\label{t2}]本文\end{thm}
            \ref{t1}/\ref{t2}
            """#)
        #expect(
            html.contains(
                "<a class=\"latex-number-ref\" href=\"#thm-1\">2.1</a>/<a class=\"latex-number-ref\" href=\"#thm-2\">2.2</a>"
            ))
    }

    @Test(
        "enumitem の設定キーを番号の書式として印刷しない",
        arguments: [
            "noitemsep", "nosep", "nolistsep", "leftmargin=*", "itemsep=0pt", "topsep=0pt", "parsep=0pt",
            "partopsep=0pt", "labelsep=1em", "labelwidth=2em", "itemindent=0pt", "align=left", "wide",
            "resume", "series", "ref", "font", "before", "after", "leftmargin", "itemsep", "start",
            "topsep", "parsep", "partopsep", "labelsep", "labelwidth", "itemindent", "align",
            "noitemsep,nosep", "a1", "ii", "plain", "label=literal",
        ])
    func enumerateSettingsKeepDefaultNumbers(options: String) {
        let html = body("\\begin{enumerate}[\(options)]\\item 甲\\item 乙\\end{enumerate}")
        #expect(html.contains("<span class=\"item-label\">1.</span>甲"))
        #expect(html.contains("<span class=\"item-label\">2.</span>乙"))
    }

    @Test(
        "enumerate の短い書式は番号文字一つと前後の記号だけを読む",
        arguments: [("a)", "a)"), ("(i)", "(i)"), ("1.", "1."), ("A.", "A."), ("{[I]}", "[I]")])
    func shortEnumerateLabels(example: (String, String)) {
        let html = body("\\begin{enumerate}[\(example.0)]\\item 甲\\end{enumerate}")
        #expect(html.contains("<span class=\"item-label\">\(example.1)</span>甲"))
    }

    @Test("enumitem の label と start は余白の指定と一緒でも読む")
    func explicitEnumerateLabels() {
        let html = body("\\begin{enumerate}[noitemsep,label=(\\roman*),start=3,leftmargin=*]\\item 甲\\end{enumerate}")
        #expect(html.contains("<span class=\"item-label\">(iii)</span>甲"))
    }

    @Test(
        "リスト中の URL のパーセントとエスケープしたパーセントを保ち次の項目を分ける",
        arguments: ["url", "href", "path", "nolinkurl"], ["%20", "\\%20"])
    func percentInListURLs(command: String, percent: String) {
        let link = "\\\(command){https://example.com/a\(percent)b}" + (command == "href" ? "{リンク}" : "")
        let html = body("\\begin{itemize}\\item \(link)\n\\item 次\\end{itemize}後")
        if command == "nolinkurl" {
            #expect(!html.contains("href="))
            #expect(
                html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).contains(
                    "https://example.com/a%20b"))
        } else {
            #expect(html.contains("https://example.com/a%20b"))
        }
        #expect(
            html.contains(
                "</li>\n<li><span class=\"latex-item-mark\">•</span>次</li>\n</ul>\n<p class=\"latex-noindent\">後</p>"))
    }

    @Test("グループ内の URL はコメントを始めず href の表示名と通常の本文ではコメントを消す")
    func groupedURLAndComments() {
        let html = body(
            #"""
            \begin{itemize}\item \textbf{\url{https://example.com/a%20b}}
            \item \href{https://example.com/a%20b}{表% コメント
            示}\item 百\% % コメント
            \item 次\end{itemize}
            """#)
        #expect(html.contains("<strong><a class=\"latex-url\" href=\"https://example.com/a%20b\">"))
        #expect(html.contains("<a href=\"https://example.com/a%20b\">表示</a>"))
        #expect(
            html.contains(
                "<li><span class=\"latex-item-mark\">•</span>百%</li>\n<li><span class=\"latex-item-mark\">•</span>次</li>"
            ))
        #expect(!html.contains("コメント"))
    }

    @Test("伸縮列のない表は位置指定を本文に出さず自然幅の列を揃える", arguments: ["tabular*", "tabularx", "tabulary"])
    func tablesWithWidth(environment: String) {
        let html = body("\\begin{\(environment)}{\\textwidth}[t]{lcr}左 & 中 & 右\\end{\(environment)}")
        #expect(
            html == "<table class=\"latex-tabular\"><tbody>\n"
                + "<tr><td style=\"text-align: start\">左</td><td style=\"text-align: center\">中</td>"
                + "<td style=\"text-align: end\">右</td></tr>\n</tbody></table>\n")
    }

    @Test("回り込み図表は行数と位置とはみ出しと幅を本文に出さない")
    func wrappedFloats() {
        let html = body(
            #"""
            \begin{wrapfigure}{r}{0.4\textwidth}図の本文\caption{図題\label{f}}\end{wrapfigure}
            \begin{wraptable}[8]{L}[1em]{0.5\textwidth}表の本文\caption{表題\label{t}}\end{wraptable}
            \ref{f}/\ref{t}
            """#)
        #expect(html.contains("<figure class=\"latex-figure\">\n<p>図の本文</p>"))
        #expect(html.contains("<figure class=\"latex-table\">\n<p>表の本文</p>"))
        #expect(
            html.contains(
                "<a class=\"latex-number-ref\" href=\"#fig-1\">1</a>/<a class=\"latex-number-ref\" href=\"#tab-1\">1</a>"
            ))
        #expect(!html.contains("0.4"))
        #expect(!html.contains("1em"))
    }

    @Test("longtable の題と最初の見出しを一度だけ出し継続用の見出し・脚と最終ページの脚を区別する")
    func longtableCaptionAndSections() {
        let html = body(
            #"""
            \documentclass{jsarticle}\begin{document}
            \begin{table}\caption{前の表}\end{table}
            \begin{longtable}[c]{lr}
            \caption{長い表\label{lt}}\\
            名前 & 数\\\endfirsthead
            繰り返す見出し & 数\\\endhead
            途中の脚注 & 続く\\\endfoot
            最後の脚注 & 終わり\\\endlastfoot
            甲 & 1\\乙 & 2\\
            \end{longtable}
            \begin{figure}\caption{図}\end{figure}\ref{lt}
            \end{document}
            """#)
        #expect(
            html.contains(
                "<figcaption id=\"tab-2\"><span class=\"latex-caption-label\">表<span class=\"latex-xkanjiskip\"> </span>2</span>: 長い表</figcaption>"
            ))
        #expect(html.contains("<th style=\"text-align: start\">名前</th><th style=\"text-align: end\">数</th>"))
        #expect(html.contains("<td style=\"text-align: start\">甲</td><td style=\"text-align: end\">1</td>"))
        #expect(html.contains("最後の脚注"))
        #expect(html.contains("data-latex-repeat-head hidden"))
        #expect(html.contains("繰り返す見出し"))
        #expect(html.contains("data-latex-repeat-foot hidden"))
        #expect(html.contains("途中の脚注"))
        #expect(html.components(separatedBy: "<tr>").count == 7)
        #expect(html.contains("<a class=\"latex-number-ref\" href=\"#tab-2\">2</a>"))
        #expect(html.contains("<span class=\"latex-caption-label\">図<span class=\"latex-xkanjiskip\"> </span>1</span>"))
    }

    @Test("長表の継続見出しの表題は同じ番号を使い、空の短縮題を表目次に加えない")
    func continuingCaption() {
        let html = body(
            #"""
            \listoftables
            \begin{longtable}{ll}\caption{Initial}\\\endfirsthead
            \caption[]{Continuation}\\\endhead A&B\\\end{longtable}
            \begin{table}\caption{Next table}\end{table}
            """#)
        #expect(html.contains(#"data-latex-repeat-head hidden>"#))
        #expect(html.contains(#"colspan="2"><figure><figcaption"#))
        #expect(html.contains("Table 1</span>: Continuation"))
        #expect(html.contains("Table 2</span>: Next table"))
        #expect(html.components(separatedBy: "Continuation").count == 2)
    }

    @Test("longtable の初回だけの見出しと、見出しを持たない継続罫を区別する")
    func firstHeadOnly() {
        let first = body(#"\begin{longtable}{l}First\\\endfirsthead A\\\end{longtable}"#)
        #expect(first.contains("data-latex-paged-table"))
        #expect(!first.contains("data-latex-repeat-first"))
        #expect(!first.contains("data-latex-repeat-head"))
        let rule = body(#"\begin{longtable}{l}First\\\endfirsthead \hline\endhead A\\\end{longtable}"#)
        #expect(rule.contains("data-latex-repeat-head hidden"))
        #expect(rule.contains("data-latex-rule-only"))
    }

    @Test("longtable は endhead だけでも先頭を見出しにし境界だけの空行を出さない")
    func longtableSingleHead() {
        let html = body("\\begin{longtable}{l}名前\\\\\\endhead\\endfoot\\endlastfoot 甲\\\\\\end{longtable}")
        #expect(html.contains("<th style=\"text-align: start\">名前</th>"))
        #expect(html.contains("<td style=\"text-align: start\">甲</td>"))
        #expect(html.components(separatedBy: "<tr>").count == 3)
    }

    @Test("節の下の番号付き見出しと定理の見出し名の中のラベルも現在の番号を指す")
    func labelsInsideDeeperHeadingsAndTheoremTitle() {
        let html = body(
            #"""
            \section{節}\subsection{小節}\subsubsection{細節\label{deep}}
            \newtheorem{thm}{定理\label{title}}\begin{thm}本文\end{thm}
            \ref{deep}/\ref{title}
            """#)
        #expect(
            html.contains(
                "<a class=\"latex-number-ref\" href=\"#sec-1-1-1\">1.1.1</a>/<a class=\"latex-number-ref\" href=\"#thm-1\">1</a>"
            ))
    }

    @Test("URL 内のエスケープした波括弧と項目や環境の文字は構造を変えない")
    func structuralCharactersInsideURL() {
        let html = body(
            #"""
            \begin{itemize}\item \url {https://example.com/a%20\}b/\item/\end{itemize}}
            \item 次\end{itemize}後
            """#)
        #expect(html.contains("https://example.com/a%20}b/item/end{itemize}"))
        #expect(
            html.contains(
                "</li>\n<li><span class=\"latex-item-mark\">•</span>次</li>\n</ul>\n<p class=\"latex-noindent\">後</p>"))
    }

    @Test(
        "コード環境のパーセントや項目名はそのまま保って次の項目を分ける",
        arguments: ["verbatim", "lstlisting", "minted"])
    func codeEnvironmentsRemainOpaque(environment: String) {
        let language = environment == "minted" ? "{text}" : ""
        let html = body(
            "\\begin{itemize}\\item \\begin{\(environment)}\(language)\n"
                + "% \\item \\end{itemize}\n\\end{\(environment)}\n\\item 次\\end{itemize}")
        #expect(html.contains("% \\item \\end{itemize}"))
        #expect(html.contains("<li><span class=\"latex-item-mark\">•</span>次</li>"))
        #expect(html.components(separatedBy: "<li>").count == 3)
    }

    @Test("longtable の境界は行末にも書けてコードやコメント中の同名コマンドでは区切らない")
    func longtableBoundariesAtRowEnds() {
        let html = body(
            #"""
            \begin{longtable}{l}
            名前\endhead
            % \endfirsthead
            \verb|\endhead|\\甲\\
            \end{longtable}
            """#)
        #expect(html.contains("<th style=\"text-align: start\">名前</th>"))
        #expect(html.contains("<td style=\"text-align: start\"><code>\\endhead</code></td>"))
        #expect(html.contains("<td style=\"text-align: start\">甲</td>"))
        #expect(html.components(separatedBy: "<tr>").count == 4)
    }

    @Test("longtable は見出しを thead に置き最終行だけに脚の罫線を引く")
    func longtableFooterRule() {
        let html = body(
            #"""
            \begin{longtable}{l}
            \hline\hline 名前\\\endhead
            \midrule\endfoot
            \bottomrule\endlastfoot
            甲\\乙\\
            \end{longtable}
            """#)
        #expect(html.contains("<thead>\n<tr><th style=\"text-align: start\" class=\"latex-top-double\">名前"))
        #expect(html.contains("<td style=\"text-align: start\">甲</td>"))
        #expect(html.contains("class=\"latex-bottom-heavy\">乙</td>"))
        #expect(html.components(separatedBy: "latex-bottom-heavy").count == 2)
        let fallback = body(#"\begin{longtable}{l}\hline\hline\endfoot 甲\\\end{longtable}"#)
        #expect(fallback.contains("class=\"latex-bottom-double\">甲</td>"))
    }
}
