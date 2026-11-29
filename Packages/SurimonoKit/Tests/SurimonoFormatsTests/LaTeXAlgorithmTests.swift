import Foundation
import SurimonoFormats
import Testing

/// Pseudocode from the algorithm, algorithmic, algorithmicx (algpseudocode) and algorithm2e packages.
struct LaTeXAlgorithmTests {
    private func read(_ source: String) -> (html: String, unknown: [String]) {
        let result = LaTeXCompatibilityTests.read(source)
        return (result.html, result.unknown)
    }

    private func document(_ body: String, preamble: String = "") -> String {
        "\\documentclass{article}" + preamble + "\\begin{document}" + body + "\\end{document}"
    }

    /// The printed lines of the pseudocode, as plain text, with their nesting depth and number.
    private func lines(_ html: String) -> [(depth: Int, number: String, text: String)] {
        let pattern = #"<div class="latex-pseudocode-line"[^>]*data-depth="(\d+)"[^>]*>(.*?)</div>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return []
        }
        let range = NSRange(html.startIndex..., in: html)
        return regex.matches(in: html, range: range).compactMap { match in
            guard let depth = Range(match.range(at: 1), in: html), let body = Range(match.range(at: 2), in: html)
            else { return nil }
            let inner = String(html[body])
            var number = ""
            if let start = inner.range(of: #"<span class="latex-pseudocode-number">"#),
                let end = inner[start.upperBound...].range(of: "</span>")
            {
                number = String(inner[start.upperBound..<end.lowerBound])
            }
            let text = inner.replacingOccurrences(
                of: #"<span class="latex-pseudocode-number">[^<]*</span>"#,
                with: "", options: .regularExpression
            )
            .replacingOccurrences(of: #"<span class="latex-pseudocode-comment">"#, with: " ")
            .replacingOccurrences(of: #"<svg.*?</svg>"#, with: "∑", options: [.regularExpression])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return (Int(html[depth]) ?? -1, number, text)
        }
    }

    @Test("algpseudocode の手続きは、番号・字下げ・太字のキーワード・注釈のある行になる")
    func algpseudocode() throws {
        let result = read(
            document(
                #"""
                \begin{algorithm}
                \caption{Running total}\label{alg:total}
                \begin{algorithmic}[1]
                \Require a count $n$
                \State $s \gets 0$
                \For{$i = 1$ to $n$}
                  \State $s \gets s + i$ \Comment{add one term}
                \EndFor
                \State \Return $s$
                \end{algorithmic}
                \end{algorithm}
                See Algorithm~\ref{alg:total}.
                """#, preamble: #"\usepackage{algorithm}\usepackage{algpseudocode}"#))
        #expect(result.unknown.isEmpty)
        let printed = lines(result.html)
        try #require(printed.count == 6)
        #expect(printed.map(\.depth) == [0, 0, 0, 1, 0, 0])
        #expect(printed.map(\.number) == ["", "1:", "2:", "3:", "4:", "5:"])
        #expect(printed[0].text == "Require: a count ∑")
        #expect(printed[2].text == "for ∑ to ∑ do")
        #expect(printed[3].text.hasSuffix("▷ add one term"))
        #expect(printed[4].text == "end for")
        #expect(printed[5].text == "return ∑")
        #expect(result.html.contains(#"<b class="latex-pseudocode-keyword">for</b>"#))
        #expect(result.html.contains("<figure class=\"latex-algorithm latex-algorithm-ruled\""))
        #expect(result.html.contains(">Algorithm 1</span>"))
        #expect(result.html.contains("Running total"))
        #expect(!result.html.contains("$"))
        let id = result.html.range(of: #"<figcaption id="([^"]+)""#, options: .regularExpression).map {
            String(result.html[$0].dropFirst(16).dropLast())
        }
        #expect(id.map { result.html.contains("href=\"#\($0)\">1</a>") } == true)
    }

    @Test("ruled のアルゴリズムは、本文の後に書いたキャプションも上に置く")
    func ruledCaptionOnTop() {
        let result = read(
            document(
                #"\begin{algorithm}\begin{algorithmic}\State step\end{algorithmic}\caption{Late title}\end{algorithm}"#,
                preamble: #"\usepackage{algorithm}\usepackage{algpseudocode}"#))
        let caption = result.html.range(of: "Late title")
        let body = result.html.range(of: "latex-pseudocode-line")
        #expect(caption != nil && body != nil)
        if let caption, let body { #expect(caption.lowerBound < body.lowerBound) }
    }

    @Test("algorithmic の大文字の命令は、分岐と反復の入れ子を同じ形で組む")
    func algorithmicUppercase() throws {
        let result = read(
            document(
                #"""
                \begin{algorithmic}[1]
                \REQUIRE input
                \ENSURE output
                \STATE a
                \IF{c}
                \STATE b
                \ELSIF{d}
                \STATE e
                \ELSE
                \STATE f
                \ENDIF
                \WHILE{w}
                \STATE g \COMMENT{note}
                \ENDWHILE
                \REPEAT
                \STATE h
                \UNTIL{u}
                \FORALL{x}
                \STATE k
                \ENDFOR
                \RETURN r
                \end{algorithmic}
                """#, preamble: #"\usepackage{algorithmic}"#))
        #expect(result.unknown.isEmpty)
        let printed = lines(result.html)
        #expect(
            printed.map(\.text) == [
                "Require: input", "Ensure: output", "a", "if c then", "b", "else if d then", "e", "else", "f",
                "end if", "while w do", "g {note}", "end while", "repeat", "h", "until u", "for all x do", "k",
                "end for", "return r",
            ])
        #expect(printed.map(\.depth) == [0, 0, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0])
        try #require(printed.count == 20)
        #expect(printed[2].number == "1:")
        #expect(printed.last?.number == "18:")
    }

    @Test("noend を指定すると、ブロックの終わりの行を出さない")
    func noEnd() {
        let result = read(
            document(
                #"\begin{algorithmic}\For{x}\State y\EndFor\State z\end{algorithmic}"#,
                preamble: #"\usepackage[noend]{algpseudocode}"#))
        #expect(lines(result.html).map(\.text) == ["for x do", "y", "z"])
    }

    @Test("algrenewcommand で変えたキーワードと algtext* で消した終わりの行に従う")
    func renamedKeywords() {
        let result = read(
            document(
                #"\begin{algorithmic}\Require data\While{go}\State step\EndWhile\end{algorithmic}"#,
                preamble: #"""
                    \usepackage{algpseudocode}
                    \algrenewcommand\algorithmicrequire{\textbf{Input:}}
                    \algtext*{EndWhile}
                    """#))
        #expect(result.unknown.isEmpty)
        #expect(lines(result.html).map(\.text) == ["Input: data", "while go do", "step"])
    }

    @Test("手続き・関数・呼び出しは、名前を小型大文字にして引数を括弧で示す")
    func procedures() {
        let result = read(
            document(
                #"""
                \begin{algorithmic}
                \Procedure{Merge}{$a, b$}
                \State \Call{Sort}{$a$}
                \EndProcedure
                \end{algorithmic}
                """#, preamble: #"\usepackage{algpseudocode}"#))
        #expect(result.unknown.isEmpty)
        let printed = lines(result.html)
        #expect(printed.map(\.text) == ["procedure Merge(∑)", "Sort(∑)", "end procedure"])
        #expect(result.html.contains(#"<span class="latex-pseudocode-name">Merge</span>"#))
    }

    @Test("番号の付いた行の label は、その行の番号を指す")
    func lineLabels() {
        let result = read(
            document(
                #"""
                \begin{algorithmic}[1]
                \State first
                \State second\label{line:two}
                \end{algorithmic}
                Line~\ref{line:two}.
                """#, preamble: #"\usepackage{algpseudocode}"#))
        #expect(result.html.contains(">2</a>"))
        #expect(!result.html.contains("latex-missing"))
    }

    @Test("algorithm2e の手続きは、セミコロンの行末と波括弧のブロックを読む")
    func algorithm2e() {
        let result = read(
            document(
                #"""
                \begin{algorithm}
                \KwIn{a list $L$}
                \KwOut{an index}
                \eIf{$L$ is empty}{
                  \Return{none}\;
                }{
                  \ForEach{$x \in L$}{
                    check $x$\;
                  }
                }
                \caption{Search}\label{alg:search}
                \end{algorithm}
                Algorithm~\ref{alg:search}.
                """#, preamble: #"\usepackage[ruled,linesnumbered]{algorithm2e}"#))
        #expect(result.unknown.isEmpty)
        let printed = lines(result.html)
        #expect(
            printed.map(\.text) == [
                "Input: a list ∑", "Output: an index", "if ∑ is empty then", "return none;", "else",
                "foreach ∑ do", "check ∑;", "end", "end",
            ])
        #expect(printed.map(\.depth) == [0, 0, 0, 1, 0, 1, 2, 1, 0])
        #expect(printed.map(\.number) == ["", "", "1", "2", "3", "4", "5", "6", "7"])
        #expect(result.html.contains(">Algorithm 1:</span>"))
        let caption = result.html.range(of: "Search")
        let body = result.html.range(of: "latex-pseudocode-line")
        if let caption, let body { #expect(caption.lowerBound < body.lowerBound) }
        #expect(result.html.contains(">1</a>"))
    }

    @Test("algorithm2e の SetKw 系で決めたキーワード・関数・手続きと DontPrintSemicolon に従う")
    func algorithm2eDefinitions() {
        let result = read(
            document(
                #"""
                \begin{algorithm}
                \DontPrintSemicolon
                \SetKwInOut{Given}{Given}
                \SetKwFunction{FMerge}{Merge}
                \SetKwProg{Proc}{Procedure}{:}{end}
                \SetKw{Break}{break}
                \Given{two lists}
                \Proc{\FMerge{$a$, $b$}}{
                  \uIf{$a$ empty}{\Break\;}
                  \ElseIf{$b$ empty}{take $a$\;}
                  \Else{merge\;}
                }
                \end{algorithm}
                """#, preamble: #"\usepackage[vlined]{algorithm2e}"#))
        #expect(result.unknown.isEmpty)
        let printed = lines(result.html)
        #expect(
            printed.map(\.text) == [
                "Given: two lists", "Procedure Merge(∑, ∑):", "if ∑ empty then", "break", "else if ∑ empty then",
                "take ∑", "else", "merge",
            ])
        #expect(printed.map(\.depth) == [0, 0, 1, 2, 1, 2, 1, 2])
        #expect(result.html.contains("latex-pseudocode-vlined"))
    }

    @Test("plain の algorithm2e は、キャプションを本文の下に置く")
    func algorithm2ePlainCaption() {
        let result = read(
            document(
                #"\begin{algorithm}\caption{Early title}x\;\end{algorithm}"#,
                preamble: #"\usepackage{algorithm2e}"#))
        let caption = result.html.range(of: "Early title")
        let body = result.html.range(of: "latex-pseudocode-line")
        #expect(caption != nil && body != nil)
        if let caption, let body { #expect(body.lowerBound < caption.lowerBound) }
    }

    @Test("algorithm2e の float の中の algorithmic は、algorithmic として読む")
    func algorithmicInsideAlgorithm2e() {
        let result = read(
            document(
                #"\begin{algorithm}\caption{Mixed}\begin{algorithmic}\STATE one\FOR{i}\STATE two\ENDFOR\end{algorithmic}\end{algorithm}"#,
                preamble: #"\usepackage[ruled]{algorithm2e}\usepackage{algorithmic}"#))
        #expect(result.unknown.isEmpty)
        #expect(lines(result.html).map(\.text) == ["one", "for i do", "two", "end for"])
    }

    @Test("読めない algorithmicx の定義と行の中の未知の命令は、知らせて本文を残す")
    func unknownPartsAreReported() {
        let result = read(
            document(
                #"""
                \begin{algorithmic}
                \State \mystery{kept words}
                \end{algorithmic}
                """#,
                preamble: #"\usepackage{algpseudocode}"#
                    + #"\algdef{SE}[DOWHILE]{Do}{doWhile}{\algorithmicdo}[1]{\algorithmicwhile\ #1}"#))
        #expect(result.unknown.contains("\\mystery"))
        #expect(result.unknown.contains("\\algdef"))
        #expect(result.html.contains("kept words"))
    }

    @Test("閉じない深い入れ子と対のない終わりの命令でも、止まらずに行を組む")
    func deepAndUnbalancedNesting() {
        let opens = String(repeating: "\\If{c}\\State x ", count: 3_000)
        let result = read(
            document(
                "\\begin{algorithmic}\\EndFor\\State top " + opens + "\\end{algorithmic}",
                preamble: #"\usepackage{algpseudocode}"#))
        let printed = lines(result.html)
        #expect(printed.first?.text == "end for")
        #expect(printed.first?.depth == 0)
        #expect(printed.count > 100)
        let braces = String(repeating: "\\If{c}{", count: 2_000) + String(repeating: "}", count: 2_000)
        let second = read(
            document("\\begin{algorithm}" + braces + "\\end{algorithm}", preamble: #"\usepackage{algorithm2e}"#))
        #expect(second.html.contains("latex-pseudocode"))
    }

    @Test("中括弧で囲んだ文と、ほかの命令の引数の中の注釈と KwTo も、擬似コードとして読む")
    func statementsInsideGroups() {
        let result = read(
            document(
                #"""
                \begin{algorithmic}
                \FOR{x}
                { \STATE inner }
                \ENDFOR
                \end{algorithmic}
                \begin{algorithmic}
                \For{y} \Wrap{\Comment{note}}
                \EndFor
                \end{algorithmic}
                \begin{algorithm}\For{$i$ \KwTo $n$}{step\;}\end{algorithm}
                """#,
                preamble: #"\usepackage{algorithmic}\usepackage{algcompatible}\usepackage{algorithm2e}"#
                    + #"\newcommand{\Wrap}[1]{#1}"#))
        #expect(result.unknown.isEmpty)
        #expect(lines(result.html).map(\.text).contains("inner"))
        #expect(result.html.contains("▷ note"))
        #expect(lines(result.html).map(\.text).contains("for ∑ to ∑ do"))
    }

    @Test("文字の大きさの環境で囲んだ algorithm2e の文も、擬似コードとして読む")
    func statementsInsideSizeEnvironment() {
        let result = read(
            document(
                #"\begin{algorithm}\begin{small}\KwIn{data}\While{busy}{wait\;}\end{small}\end{algorithm}"#,
                preamble: #"\usepackage{algorithm2e}"#))
        #expect(result.unknown.isEmpty)
        #expect(lines(result.html).map(\.text) == ["Input: data", "while busy do", "wait;", "end"])
    }

    @Test("algorithm2e で決めた関数は次のアルゴリズムでも使え、DontPrintSemicolon はその環境だけに効く")
    func algorithm2eScopes() {
        let result = read(
            document(
                #"""
                \begin{algorithm}\DontPrintSemicolon\SetKwFunction{FSort}{Sort}\FSort{$a$}\;\end{algorithm}
                \begin{algorithm}\FSort{$b$}\;\end{algorithm}
                """#, preamble: #"\usepackage{algorithm2e}"#))
        #expect(result.unknown.isEmpty)
        #expect(lines(result.html).map(\.text) == ["Sort(∑)", "Sort(∑);"])
    }

    @Test("自分を呼ぶ文のマクロは、行の数の上限で止めて残りを原文で示す")
    func selfExpandingStatement() {
        let start = ContinuousClock.now
        let result = read(
            document(
                #"\begin{algorithmic}\s\end{algorithmic}After."#,
                preamble: #"\usepackage{algpseudocode}\newcommand{\s}{\State x\s}"#))
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(lines(result.html).count <= 10_002)
        #expect(result.html.contains("After."))
    }

    @Test("algorithmic を閉じた後の float の label は、最後の行ではなくアルゴリズムの番号を指す")
    func labelAfterNumberedListing() {
        let result = read(
            document(
                #"""
                \begin{algorithm}
                \caption{Search}
                \begin{algorithmic}[1]
                \State first
                \State second\label{line:second}
                \end{algorithmic}
                \label{alg:search}
                \end{algorithm}
                Algorithm~\ref{alg:search} and line~\ref{line:second}.
                """#, preamble: #"\usepackage{algorithm}\usepackage{algpseudocode}"#))
        #expect(result.html.contains("Algorithm&nbsp;<a class=\"latex-number-ref\" href=\"#alg-1\">1</a>"))
        #expect(result.html.contains("line&nbsp;<a class=\"latex-number-ref\" href=\"#alg-line-2\">2</a>"))
    }

    @Test(
        "自分を呼ぶ SetKw 系の定義は、展開の予算で止めて原文を示す",
        arguments: [
            (#"\SetKwData{D}{\D\D\D\D}"#, #"\D\;"#, "\\D"),
            (#"\SetKw{K}{\K\K\K\K}"#, #"\K\;"#, "\\K"),
            (#"\SetKwInput{I}{\I{y}\I{z}}"#, #"\I{x}\;"#, "\\I"),
        ])
    func selfReferringDefinitions(definition: String, use: String, shown: String) {
        let start = ContinuousClock.now
        let result = LaTeXCompatibilityTests.read(
            document(
                "\\begin{algorithm}" + use + "\\end{algorithm}After.",
                preamble: "\\usepackage{algorithm2e}" + definition))
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(result.html.contains("After."))
        #expect(result.html.contains(shown))
        #expect(!result.issues.isEmpty)
    }

    @Test("長い SetKw 系の定義を何度も使っても、展開の文字数の上限で止めて後ろの本文を読む")
    func longDefinitionsAreCharged() {
        let long = String(repeating: "word ", count: 20_000)
        let uses = String(repeating: "\\D\\K\\F{a}\\C{b}", count: 30)
        let result = read(
            document(
                "\\begin{algorithm}" + uses + "\\;\\end{algorithm}After.",
                preamble: "\\usepackage{algorithm2e}\\SetKwData{D}{" + long + "}\\SetKw{K}{" + long
                    + "}\\SetKwFunction{F}{" + long + "}\\SetKwComment{C}{" + long + "}{}"))
        #expect(result.html.contains("After."))
        #expect(result.html.utf8.count < 2_600_000)
    }

    @Test("数式の中のコメントにある $ では数式を閉じない")
    func dollarInsideMathComment() {
        let result = read(
            document(
                "\\begin{algorithm}set $a % note $\n+ b$ here\\;next\\;\\end{algorithm}",
                preamble: #"\usepackage{algorithm2e}"#))
        let printed = lines(result.html).map(\.text)
        #expect(printed.count == 2)
        #expect(printed.first?.hasSuffix("here;") == true)
        #expect(printed.last == "next;")
    }

    @Test("BlankLine と閉じないブロックも行とブロックの上限で止め、残りを原文で示す")
    func blankLinesAndOpenBlocksAreLimited() {
        let start = ContinuousClock.now
        let blanks = String(repeating: "\\BlankLine", count: 30_000)
        let first = read(
            document(
                "\\begin{algorithm}" + blanks + "\\end{algorithm}After.", preamble: #"\usepackage{algorithm2e}"#))
        #expect(lines(first.html).count <= 10_001)
        #expect(first.html.contains("After."))
        let opens = String(repeating: "\\Loop ", count: 3_000) + String(repeating: "\\EndIf ", count: 200_000)
        let second = read(
            document(
                "\\begin{algorithmic}" + opens + "\\end{algorithmic}Later.",
                preamble: #"\usepackage[noend]{algpseudocode}"#))
        #expect(second.html.contains("Later."))
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test("algorithm2e の数式の中の \\; は行の終わりにしない")
    func semicolonInsideMath() {
        let result = read(
            document(
                #"\begin{algorithm}set $a \; b$ and \(c \; d\)\;\end{algorithm}"#,
                preamble: #"\usepackage{algorithm2e}"#))
        #expect(lines(result.html).map(\.text) == ["set ∑ and ∑;"])
    }

    @Test("構文を定義する algorithm2e の命令は、読まずに知らせる")
    func syntaxDefinitionsAreReported() {
        let result = read(
            document(
                #"\begin{algorithm}x\;\end{algorithm}"#,
                preamble: #"\usepackage{algorithm2e}\SetKwSwitch{Sw}{Cs}{Ot}{switch}{do}{case}{other}{end}{end}"#))
        #expect(result.unknown.contains("\\SetKwSwitch"))
    }

    @Test("algorithm2e の SetKwIF・SetKwRepeat・SetKwComment で組み込みの語を付け替える")
    func renamedAlgorithm2eKeywords() {
        let result = read(
            document(
                #"""
                \begin{algorithm}
                \eIf{c}{a\;}{b\;}
                \Repeat{u}{r\;}
                \Note{look}
                \end{algorithm}
                """#,
                preamble: #"""
                    \usepackage{algorithm2e}
                    \SetKwIF{If}{ElseIf}{Else}{si}{alors}{sinon si}{sinon}{fin si}
                    \SetKwRepeat{Repeat}{répéter}{jusqu'à}
                    \SetKwComment{Note}{(* }{ *)}
                    """#))
        #expect(result.unknown.isEmpty)
        #expect(
            lines(result.html).map(\.text) == [
                "si c alors", "a;", "sinon", "b;", "fin si", "répéter", "r;", "jusqu’à u", "(* look *)",
            ])
    }
}
