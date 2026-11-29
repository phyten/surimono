import SurimonoCore
import Testing

struct LaTeXParagraphCellTests {
    @Test("LaTeX のスタイルでは、幅を決めた段落の列の数や語を文字の間で割らない")
    func paragraphCellsKeepWords() throws {
        let themes = try PrintThemeLibrary.load()
        for id in ["latex-article", "latex-report"] {
            let theme = try #require(themes.first { $0.id == id })
            #expect(
                theme.css.contains(
                    "table.latex-tabular :is(th, td)[data-latex-column] { --latex-cell-align: baseline; white-space: normal; overflow-wrap: normal; }"
                ))
        }
    }
}
