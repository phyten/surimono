import Foundation
import Testing

@testable import SurimonoFormats

struct LaTeXFloatCommandTests {
    @Test("captionof は図表の外でもその種類の番号の付いたキャプションになる")
    func captionOf() {
        let fragment = LaTeXConverter.convert(
            #"""
            \begin{figure}\caption{First}\end{figure}
            \begin{minipage}{5cm}\captionof{figure}{Second}\label{f:two}\end{minipage}
            \begin{minipage}{5cm}\captionof{table}[Short]{Data}\end{minipage}
            \captionof*{figure}{Plain}
            See \ref{f:two}.
            """#)
        #expect(fragment.readingIssues.isEmpty)
        #expect(fragment.body.contains("Figure 2"))
        #expect(fragment.body.contains("Second"))
        #expect(fragment.body.contains("Table 1"))
        #expect(fragment.body.contains("Plain"))
        #expect(!fragment.body.contains("Figure 3"))
        #expect(fragment.body.contains(">2</a>."))
    }

    @Test("ContinuedFloat の後のキャプションは前と同じ番号を使う")
    func continuedFloat() {
        let fragment = LaTeXConverter.convert(
            #"""
            \begin{figure}\caption{Part one}\end{figure}
            \begin{figure}\ContinuedFloat\caption{Part two}\end{figure}
            \begin{figure}\caption{Next}\end{figure}
            """#)
        #expect(fragment.readingIssues.isEmpty)
        #expect(fragment.body.components(separatedBy: "Figure 1").count - 1 == 2)
        #expect(fragment.body.contains("Figure 2"))
    }

    @Test("横向きの図表は通常の図表として読み、balance は何も刷らない")
    func sidewaysAndBalance() {
        let fragment = LaTeXConverter.convert(
            #"\begin{sidewaystable}\caption{Wide}\end{sidewaystable}\begin{sidewaysfigure}\caption{Tall}\end{sidewaysfigure}\balance End"#
        )
        #expect(fragment.readingIssues.isEmpty)
        #expect(fragment.body.contains(#"data-latex-float="table""#))
        #expect(fragment.body.contains(#"data-latex-float="figure""#))
        #expect(fragment.body.contains("Table 1"))
        #expect(fragment.body.contains("Figure 1"))
    }
}
