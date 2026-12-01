import Foundation
import Testing

@testable import SurimonoFormats

struct InlineTikZTests {
    private func scene(_ fragment: HTMLFragment) throws -> String {
        let match = try #require(fragment.body.range(of: #"data-scene="[^"]+""#, options: .regularExpression))
        return String(fragment.body[match])
    }

    /// The text a reader sees: the picture's kept source sits in an attribute, not on the page.
    private func visible(_ fragment: HTMLFragment) -> String {
        fragment.body.replacingOccurrences(of: #"data-source="[^"]*""#, with: "", options: .regularExpression)
    }

    @Test("短縮形の図は同じオプションの環境版と同じシーンになり、前後の本文を残す")
    func shortForm() throws {
        let body = #"\draw (0,0)--(1,1) node[right] {Test};"#
        let short = LaTeXConverter.convert(#"Before \tikz[scale=2]{"# + body + "} after.")
        let full = LaTeXConverter.convert(#"\begin{tikzpicture}[scale=2]"# + body + #"\end{tikzpicture}"#)
        #expect(try scene(short) == scene(full))
        #expect(short.body.contains("Before"))
        #expect(short.body.contains("after."))
        #expect(short.body.contains(#"\tikz[scale=2]{"#))
        #expect(short.readingIssues.isEmpty)
    }

    @Test("短縮形でも未知のTikZ命令は前後の本文と原文を残して図の代替を出す")
    func unsupportedWithSource() {
        let source = #"Before \tikz{\draw (0,0)--(1,1);\unknown;} after."#
        let fragment = LaTeXConverter.convert(source)
        #expect(!fragment.body.contains("data-scene="))
        #expect(fragment.body.contains("data-latex-picture"))
        #expect(fragment.body.contains(#"\tikz{\draw (0,0)--(1,1);\unknown;}"#))
        #expect(fragment.body.contains("Before") && fragment.body.contains("after."))
        #expect(fragment.readingIssues.contains { $0.contains(#"\unknown"#) })
    }

    @Test("波括弧のない短縮形はセミコロンまでの1命令を環境版と同じ図にし、後の本文を残す")
    func unbracedShortForm() throws {
        let command = #"\draw (0,0)--(1,1) node[right] {a;b};"#
        let short = LaTeXConverter.convert(#"Before \tikz[scale=2] "# + command + " after.")
        let full = LaTeXConverter.convert(#"\begin{tikzpicture}[scale=2]"# + command + #"\end{tikzpicture}"#)
        #expect(try scene(short) == scene(full))
        #expect(short.body.contains("Before"))
        #expect(short.body.contains("after."))
        #expect(!visible(short).contains("(0,0)--(1,1)"))
        #expect(short.readingIssues.isEmpty)
    }

    @Test("セミコロンのない波括弧なしの短縮形は段落をまたがず図の代替にする")
    func unterminatedUnbracedShortForm() {
        let fragment = LaTeXConverter.convert("Before " + #"\tikz \draw (0,0)--(1,1)"# + "\n\nKeep; this paragraph.")
        #expect(!fragment.body.contains("data-scene="))
        #expect(fragment.body.contains("data-latex-picture"))
        #expect(fragment.body.contains("Keep; this paragraph."))
    }

    @Test("閉じていない短縮形は図にせず、次の段落を読み続ける")
    func incompleteGroup() {
        let fragment = LaTeXConverter.convert("Before " + #"\tikz{\draw (0,0)--(1,1);"# + "\n\nKeep this paragraph.")
        #expect(!fragment.body.contains("data-scene="))
        #expect(fragment.body.contains("data-latex-picture"))
        #expect(fragment.body.contains("Keep this paragraph."))
    }

    @Test("オプションのあとに空行がある短縮形は、次の段落を図に取り込まない")
    func blankLineAfterOptions() {
        let fragment = LaTeXConverter.convert("Before " + #"\tikz[scale=2]"# + "\n\nKeep; this paragraph.")
        #expect(!fragment.body.contains("data-scene="))
        #expect(visible(fragment).contains("Keep; this paragraph."))
    }

    @Test("コメントだけの行は空行と数えず、その中のセミコロンでも区切らない")
    func commentLineIsNotBlank() throws {
        let command = #"\draw (0,0)"# + "\n% comment ;\n" + "--(1,0);"
        let short = LaTeXConverter.convert(#"\tikz "# + command + " after.")
        let full = LaTeXConverter.convert(#"\begin{tikzpicture}"# + command + #"\end{tikzpicture}"#)
        #expect(try scene(short) == scene(full))
        #expect(visible(short).contains("after."))
    }

    @Test("オプションの中のコメントにある閉じ角括弧では、オプションを閉じない")
    func bracketInOptionComment() throws {
        let short = LaTeXConverter.convert(#"\tikz[scale=2,% ]"# + "\n" + #"xshift=1cm]\draw (0,0)--(1,0);"#)
        let full = LaTeXConverter.convert(
            #"\begin{tikzpicture}[scale=2,xshift=1cm]\draw (0,0)--(1,0);\end{tikzpicture}"#)
        #expect(try scene(short) == scene(full))
    }

    @Test("パスの命令では、丸括弧の中のセミコロンで区切らず、図の断片を本文に出さない")
    func semicolonInNodeName() {
        let fragment = LaTeXConverter.convert(#"Before \tikz \node (a;b) {X}; after."#)
        #expect(!visible(fragment).contains("b)"))
        #expect(visible(fragment).contains("after."))
        #expect(visible(fragment).contains("Before"))
    }

    @Test("200 kB を UTF-8 で超える短縮形は、読む位置を戻して図全体の代替にする")
    func utf8Limit() {
        let wide = String(repeating: "あ", count: 66_667)
        let fragment = LaTeXConverter.convert(#"\tikz \node {"# + wide + "}; after.")
        #expect(!fragment.body.contains("data-scene="))
        #expect(fragment.body.contains("data-latex-picture"))
        // The source is read again as prose after the fallback instead of vanishing into its attribute.
        #expect(visible(fragment).contains(String(repeating: "あ", count: 1_000)))
        #expect(visible(fragment).contains("after."))
    }

    @Test("波括弧の短縮形では、閉じ波括弧が最後のパスを終える（セミコロンを書いた形と同じ図）")
    func bracedFinalPathWithoutSemicolon() throws {
        let without = LaTeXConverter.convert(#"\tikz{\draw (0,0)--(1,0)} after."#)
        let with = LaTeXConverter.convert(#"\tikz{\draw (0,0)--(1,0);} after."#)
        #expect(try scene(without) == scene(with))
        #expect(without.readingIssues.isEmpty)
        let node = LaTeXConverter.convert(#"\tikz{\draw (0,0)--(1,0); \node at (0,1) {X}}"#)
        let nodeWith = LaTeXConverter.convert(#"\tikz{\draw (0,0)--(1,0); \node at (0,1) {X};}"#)
        #expect(try scene(node) == scene(nodeWith))
    }
}
