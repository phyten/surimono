import Testing

@testable import SurimonoFormats

struct LaTeXJapaneseRunsTests {
    @Test("韓国語の文書では本文・図表の題・左寄せのセルの和文も和文として折り返せる")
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
        #expect(body.contains(#"가방<span class="latex-japanese-run" lang="ja">の状態を確認し、前後の記録を対応させる。</span>"#))
        #expect(body.contains(#"자료<span class="latex-japanese-run" lang="ja">と</span>"#))
        #expect(body.contains(#"상자<span class="latex-japanese-run" lang="ja">の記録を照らす</span>"#))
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
}
