import AppKit
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.serialized)
struct LaTeXKoreanIdeographTests {
    @Test("韓国語の明朝にない日本の新字体の漢字は、ゴシックではなく明朝で組む", .timeLimit(.minutes(1)))
    func shinjitaiFallsBackToMincho() async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{oblivoir}
            \begin{document}
            자료의 상태를 확인한다. 状態を確認し、記録を対応させる。
            \end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-plain-ko" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let paginator = WebPaginator()
        let renderer = DocumentRenderer(paginateWithResult: { request in try await paginator.paginate(request) })
        let result = try await renderer.prepare(.init(data: Data(source.utf8), format: .latex), settings: settings)
        let pdf = result.viewDocument
        // Hiragino Sans fills these characters when the serif list has no Japanese face.
        var faces: [String: String] = [:]
        for word in ["状", "対", "応", "確"] {
            let hit = try #require(pdf.findString(word).first, "\(word) not found")
            let text = try #require(hit.attributedString)
            let font = text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
            faces[word] = font?.fontName ?? "?"
        }
        #expect(faces.values.allSatisfy { !$0.contains("Sans") && !$0.contains("Gothic") }, "\(faces)")
    }

    @Test("韓国語の文書で囲った和文は、\\textsf と見出しの書体を親から受け継ぐ", .timeLimit(.minutes(1)))
    func japaneseRunsKeepTheParentFace() async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{oblivoir}
            \begin{document}
            자료의 \textsf{자료の確認} 상태.
            \end{document}
            """#
        #expect(LaTeXConverter.convert(source).body.contains("latex-japanese-run"))
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-plain-ko" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(source.utf8), format: .latex), settings: settings)
        let hit = try #require(result.viewDocument.findString("確").first)
        let text = try #require(hit.attributedString)
        let font = text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        let name = font?.fontName ?? "?"
        // The sans list of \textsf, not the Mincho of a Japanese serif.
        #expect(!name.contains("Mincho") && !name.contains("Myungjo"), "\(name)")
    }

    @Test("韓国語の段落セルで和文の字間が広がらず、脚注の内容も残る", .timeLimit(.minutes(1)))
    func japaneseCellSpacing() async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{oblivoir}
            \begin{document}
            가방 번호를 기록한다.\footnote{표본을確認します。 별도 번호로 메모를 남깁니다。}
            \begin{center}
            \begin{tabular}{r r r p{0.50\textwidth}}
            01 & 31 & 3 & 자료の状態を確認し、前後の記録を対応させる。 \\
            02 & 38 & 8 & 같은 항목은 자료의 순서만 바꿉니다。 \\
            \end{tabular}
            \end{center}
            \end{document}
            """#
        let html = LaTeXConverter.convert(source).body
        #expect(html.contains(#"자료<span class="latex-japanese-run" lang="ja">の状態を確認し"#))
        #expect(html.contains(#"표본을<span class="latex-japanese-run" lang="ja">確認します。</span>"#))
        #expect(html.contains("같은 항목은 자료의 순서만 바꿉니다。"))
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-plain-ko" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(source.utf8), format: .latex), settings: settings)
        let pdf = result.viewDocument
        let first = try #require(pdf.findString("状").first)
        let second = try #require(pdf.findString("態").first)
        let page = try #require(first.pages.first)
        let start = first.bounds(for: page)
        let end = second.bounds(for: page)
        #expect(start.width > 0 && end.width > 0)
        #expect(abs(start.midY - end.midY) < 4)
        #expect(end.minX - start.minX < start.width * 1.45)
        #expect(!pdf.findString("표본").isEmpty)
    }

    @Test("韓国語の文書の脚注で、和文の終わりの2〜3字だけを次の行に残さない", .timeLimit(.minutes(1)))
    func noLoneJapaneseTail() async throws {
        _ = NSApplication.shared
        // Notes one Korean syllable longer each: across a line's width, some would otherwise end their Japanese
        // run with a character or two on a line of their own.
        let notes = (0..<40).map { count in
            "자료\\footnote{注：" + String(repeating: "가", count: count) + " 상자 번호는 위치를 포함하지 않는다。記録札の条件を適用する。}"
        }.joined(separator: "\n\n")
        let source = "\\documentclass{oblivoir}\n\\begin{document}\n" + notes + "\n\\end{document}\n"
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-plain-ko" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(source.utf8), format: .latex), settings: settings)
        let text = (0..<result.viewDocument.pageCount).compactMap { result.viewDocument.page(at: $0)?.string }
            .joined(separator: "\n")
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.filter { $0.hasSuffix("する。") }.count >= 40)
        let lone = lines.filter { ["る。", "する。", "。"].contains($0) }
        #expect(lone.isEmpty, "\(lone)")
    }
}
