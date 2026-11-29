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
}
