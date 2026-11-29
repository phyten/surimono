import AppKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.serialized)
struct LaTeXBibliographyLabelTests {
    @Test("CVPR の文献で、項目の番号は 1 行目の本文と同じ基線に置き、本文はぶら下げの位置から始める", .timeLimit(.minutes(1)))
    func composedEntryKeepsLabelOnFirstBaseline() async throws {
        _ = NSApplication.shared
        let entry = """
            author = {Fictional Archive Unit},
            title = {Occlusion patterns in invented paper-window scenes and their careful notes},
            publisher = {Invented Press}, year = {2041}
            """
        let bib = "@book{a,\n\(entry)}\n@book{b,\n\(entry)}\n"
        let source = #"""
            \documentclass{article}\usepackage[review]{cvpr}
            \begin{document}
            Text \cite{a,b}.
            \bibliographystyle{unsrt}\bibliography{refs}
            \end{document}
            """#
        let fragment = LaTeXConverter.convert(
            source, directory: URL(fileURLWithPath: "/surimono-tests/bib"),
            readFile: { $0.lastPathComponent == "refs.bib" ? Data(bib.utf8) : nil })
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let html = HTMLDocumentBuilder.build(fragment: fragment, format: .latex, theme: theme)
        // The first word's left edge against the entry's hanging edge, and the bottom of the label's glyphs
        // against the bottom of that word, in CSS px.
        let probe =
            try LaTeXFlowPaginator.latinLineScript() + #"""
                document.body.style.width = '240px';
                document.body.getBoundingClientRect(); await document.fonts.ready;
                latinCompose(document.body);
                const range = document.createRange();
                const items = [...document.querySelectorAll('ol.latex-numbered > li')];
                return JSON.stringify(items.map(li => {
                    const label = li.querySelector('.bib-label');
                    range.selectNodeContents(label);
                    const mark = range.getBoundingClientRect();
                    const walk = document.createTreeWalker(li, NodeFilter.SHOW_TEXT);
                    for (let n = walk.nextNode(); n; n = walk.nextNode()) {
                        if (label.contains(n) || !n.data.trim()) continue;
                        const start = n.data.search(/\S/);
                        range.setStart(n, start); range.setEnd(n, start + 1);
                        const glyph = range.getBoundingClientRect();
                        return [li.hasAttribute('data-flow-latin'), +(glyph.left - li.getBoundingClientRect().left).toFixed(2),
                            +(glyph.bottom - mark.bottom).toFixed(2)];
                    }
                    return null;
                }));
                """#
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: PaperSize.a4.size, margins: .uniform(millimeters: 20),
            allowsJavaScript: false, preparationScript: probe, timeout: .seconds(15))
        let json = try #require(result.preparationResult)
        let items = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[Any]], "\(json)")
        #expect(items.count == 2, "\(json)")
        for item in items {
            let indent = try #require(item[1] as? Double, "\(json)")
            let shift = try #require(item[2] as? Double, "\(json)")
            #expect(abs(indent) <= 0.5, "\(json)")
            #expect(abs(shift) <= 0.5, "\(json)")
        }
    }
}
