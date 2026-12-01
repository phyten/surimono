import Foundation
import Testing

@testable import SurimonoFormats

struct InlineTikZTests {
    @Test("短縮形の図は同じオプションの環境版と同じシーンになり、前後の本文を残す")
    func shortForm() throws {
        let body = #"\draw (0,0)--(1,1) node[right] {Test};"#
        let short = LaTeXConverter.convert(#"Before \tikz[scale=2]{"# + body + "} after.")
        let full = LaTeXConverter.convert(#"\begin{tikzpicture}[scale=2]"# + body + #"\end{tikzpicture}"#)
        func scene(_ fragment: HTMLFragment) throws -> String {
            let match = try #require(fragment.body.range(of: #"data-scene="[^"]+""#, options: .regularExpression))
            return String(fragment.body[match])
        }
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
        func scene(_ fragment: HTMLFragment) throws -> String {
            let match = try #require(fragment.body.range(of: #"data-scene="[^"]+""#, options: .regularExpression))
            return String(fragment.body[match])
        }
        #expect(try scene(short) == scene(full))
        #expect(short.body.contains("Before"))
        #expect(short.body.contains("after."))
        #expect(!short.body.contains("(0,0)--(1,1)</p>"))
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
}
