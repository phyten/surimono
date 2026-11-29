import Foundation
import Testing

@testable import SurimonoFormats

/// Limits and numbering found in review of the picture environment, the EPS stand-ins and continued floats.
struct LaTeXFigureReviewTests {
    @Test("picture の \\multiput が作る文字量は、作る前に上限で止めて図全体を代わりにする")
    func multiputOutputLimit() {
        let label = String(repeating: "x", count: 10_000)
        let body = "(10,10)\\multiput(0,0)(1,0){400}{\(label)}"
        #expect(throws: TikZError.self) { try LaTeXPictureEnvironment.tikz(body, unitLength: "1pt") }
    }

    @Test("picture の計算した座標が大きすぎるときは、落ちずに図全体を代わりにする")
    func hugeCoordinate() {
        let fragment = LaTeXConverter.convert(
            #"\setlength{\unitlength}{100cm}\begin{picture}(1,1)\put(0,0){\line(0.000001,1000000){1000000}}\end{picture}"#
        )
        #expect(!fragment.body.contains(#"class="tikz-block""#))
        #expect(fragment.body.contains("data-latex-picture data-issue"))
    }

    @Test("ContinuedFloat で続く図は、小図の文字と図の番号を前の図から続ける")
    func continuedSubfigures() {
        let fragment = LaTeXConverter.convert(
            #"""
            \begin{figure}\begin{subfigure}{3cm}\caption{one}\label{s1}\end{subfigure}\begin{subfigure}{3cm}\caption{two}\label{s2}\end{subfigure}\end{figure}
            \begin{figure}\ContinuedFloat\begin{subfigure}{3cm}\caption{three}\label{s3}\end{subfigure}\end{figure}
            \begin{figure}\ContinuedFloat\begin{subfigure}{3cm}\caption{four}\label{s4}\end{subfigure}\caption{Whole}\label{whole}\end{figure}
            \begin{figure}\caption{After}\end{figure}
            Refs \ref{s2}, \ref{s3}, \ref{s4}, \ref{whole}.
            """#)
        #expect(fragment.body.contains("Figure 1"))
        #expect(fragment.body.contains("Figure 2"))
        #expect(!fragment.body.contains("Figure 3"))
        let refs = fragment.body.matches(of: />(\d+[a-z]?)<\/a>/).map { String($0.1) }
        #expect(refs == ["1b", "1c", "1d", "1"])
    }

    @Test("キャプションのない続きの図表の ContinuedFloat は、次の図表へ持ち越さない")
    func continuedFloatStaysInside() {
        let fragment = LaTeXConverter.convert(
            #"\begin{table}\ContinuedFloat\end{table}\begin{table}\caption{Next}\end{table}"#)
        #expect(fragment.body.contains("Table 1"))
        #expect(!fragment.body.contains("Table 0"))
    }

    @Test("括弧の中で変えた unitlength は、括弧を出ると元に戻る")
    func unitLengthGroup() throws {
        let fragment = LaTeXConverter.convert(
            #"{\setlength{\unitlength}{1cm}}\begin{picture}(2,1)\put(0,0){\line(1,0){2}}\end{picture}"#)
        #expect(fragment.body.contains("&quot;x&quot;:&quot;2pt&quot;"))
        #expect(!fragment.body.contains("2cm"))
    }

    @Test("to の曲げは後の指定が勝ち、曲げと角度の混在や looseness だけの指定は図を退ける")
    func toOptionOrder() throws {
        let scene = try TikZParser.scene(#"\draw[bend left] (0,0) to[bend right] (1,0);"#, styles: "", colors: [:]) {
            $0
        }
        let items = try #require(scene["items"] as? [[String: Any]])
        let ops = try #require(items.first?["ops"] as? [[String: Any]])
        let style = try #require(ops[1]["style"] as? [String: Any])
        #expect(style["bend right"] as? Double == 30)
        #expect(style["bend left"] == nil)
        for source in [
            #"\draw (0,0) to[looseness=2] (1,0);"#, #"\draw (0,0) to[bend left, in=30] (1,0);"#,
            #"\draw[out=10] (0,0) to[bend right] (1,0);"#,
        ] {
            #expect(throws: TikZError.self, "\(source)") {
                try TikZParser.scene(source, styles: "", colors: [:]) { $0 }
            }
        }
    }

    @Test("図の外の captionof の図の後の ContinuedFloat は、その図の番号を続ける")
    func continuedAfterCaptionOf() {
        let fragment = LaTeXConverter.convert(
            #"""
            \begin{figure}\begin{subfigure}{3cm}\caption{one}\end{subfigure}\caption{First}\end{figure}
            \begin{minipage}{5cm}\captionof{figure}{Second}\end{minipage}
            \begin{figure}\ContinuedFloat\begin{subfigure}{3cm}\caption{more}\label{more}\end{subfigure}\caption{Second, continued}\label{cont}\end{figure}
            Refs \ref{more}, \ref{cont}.
            """#)
        let refs = fragment.body.matches(of: />(\d+[a-z]?)<\/a>/).map { String($0.1) }
        #expect(refs == ["2a", "2"])
    }
}
