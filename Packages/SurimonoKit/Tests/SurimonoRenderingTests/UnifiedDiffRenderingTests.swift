import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct UnifiedDiffRenderingTests {
    @Test("差分の目次は表示名ではなく同じ紙面のファイルと変更行を指し、行番号はコピーされない")
    func measuresFileAndHunkAnchors() async throws {
        let patch = """
            diff --git a/config.txt b/config.txt
            --- a/config.txt
            +++ b/config.txt
            @@ -12340,2 +56780,2 @@ first
            -before value
            +after value
             context
            @@ -12355 +56795 @@ second
            -before second
            +after second
            """
        let url = URL(fileURLWithPath: "/tmp/surimono-fixtures/settings.patch")
        let source = DocumentSource(data: Data(patch.utf8), fileURL: url, format: .plainText)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        let result = try await DocumentRenderer().render(source, settings: settings)
        let entries = try #require(result.facts).outlineEntries(inPageTexts: [])
        #expect(entries.map(\.level) == [1, 2, 2])
        #expect(entries.map(\.pageIndex) == [0, 0, 0])
        #expect(entries.first?.title == "config.txt")
        let positions = entries.compactMap(\.topFraction)
        #expect(positions.count == 3)
        #expect(positions == positions.sorted())
        #expect(Set(positions).count == 3)
        let text = result.logicalDocument.string ?? ""
        #expect(text.contains("-before value"))
        #expect(text.contains("+after value"))
        #expect(text.contains("context"))
        #expect(!text.contains("12341"))
        #expect(!text.contains("56781"))
    }
}
