import Testing

@testable import SurimonoFormats

struct LaTeXJapaneseRunsTests {
    @Test("韓国語の文書では本文・図表の題・左寄せのセルの和文にも和文の印が付く")
    func runsOutsideNotesAndParagraphCells() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{oblivoir}
            \begin{document}
            가방の状態を確認し、前後の記録を対応させる。
            \begin{table}\caption{자료と상자の比較}
            \begin{tabular}{l}상자の記録を照らす\end{tabular}
            \end{table}
            \end{document}
            """#
        ).body
        #expect(
            body.contains(
                #"가방<span class="latex-japanese-run" lang="ja">の状態を確認し、前後の記録を対応"#
                    + #"<span class="latex-japanese-tail">させる。</span></span>"#))
        #expect(body.contains(#"자료<span class="latex-japanese-run" lang="ja">と</span>"#))
        #expect(body.contains(#"상자<span class="latex-japanese-run" lang="ja">の記録を照らす</span>"#))
    }

    @Test("XeTeX の改行の言語で韓国語にした文書でも、和文に印が付く")
    func koreanByLineBreakLocale() {
        let body = LaTeXConverter.convert(
            #"""
            \documentclass{article}
            \XeTeXlinebreaklocale "ko"
            \begin{document}
            자료の状態を確認する。
            \end{document}
            """#
        ).body
        #expect(
            body.contains(
                #"자료<span class="latex-japanese-run" lang="ja">の状態を確"#
                    + #"<span class="latex-japanese-tail">認する。</span></span>"#))
    }

    @Test("韓国語の文書の漢字だけのまとまりと、和文の文書には印を付けない")
    func leavesOtherTextAlone() {
        let korean = LaTeXConverter.convert(
            #"\documentclass{oblivoir}\begin{document}資料 번호를 記錄한다.\end{document}"#
        ).body
        #expect(!korean.contains("latex-japanese-run"))
        let japanese = LaTeXConverter.convert(
            #"\documentclass{jsarticle}\begin{document}資料の状態を確認する。\end{document}"#
        ).body
        #expect(!japanese.contains("latex-japanese-run"))
    }

    @Test("長い和文の終わりの4字は一緒に折り返す印を付け、短い和文には付けない")
    func keepsTheTailTogether() {
        let body = LaTeXConverter.convert(
            #"\documentclass{oblivoir}\begin{document}자료の条件を適用する。상자の確認。\end{document}"#
        ).body
        #expect(
            body.contains(
                #"<span class="latex-japanese-run" lang="ja">の条件を適"#
                    + #"<span class="latex-japanese-tail">用する。</span></span>"#))
        #expect(body.contains(#"<span class="latex-japanese-run" lang="ja">の確認。</span>"#))
    }
}
