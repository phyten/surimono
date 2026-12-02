import Foundation
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct MemberReadingValuesTests {
    @Test("形式ごとの表示値は紙面と一致し、同じ形式に異なる原稿指定があるときだけ複数の値を示す")
    func mixedManuscripts() async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let urls = ["free.md", "fixed.md", "table.csv"].map { root.appendingPathComponent($0) }
        let texts = ["# Free", "---\ntoc: true\nsurimono:\n  text-size: 120%\n---\n# Fixed", "x,y\nA,1"]
        let input = Dictionary(uniqueKeysWithValues: zip(urls, texts))
        let binder = BinderModel(orderedURLs: urls, read: { url, _ in Data((input[url] ?? "").utf8) })
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: UserLibrary(root: root),
            binder: binder)
        defer { model.stop() }
        model.start()
        for _ in 0..<500 where model.result?.memberInstructions.count != urls.count {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.result?.memberInstructions.count == urls.count)
        model.applyReadingPreset(try #require(prefs.presets(for: .csv).last))
        #expect(model.fallbackMemberValue(.keepTables, for: .csv) == "true")
        let paper = try #require(model.renderSettings)
        #expect(
            paper.settingsForBinderChild(.init(data: Data(texts[2].utf8), format: .csv)).finish.breaks.keepsTablesWhole)
        #expect(model.fallbackMemberValue(.textSize, for: .markdown) == "100")
        let scales = model.manuscriptValues(
            for: .markdown, specified: { $0.hasTextSize },
            value: {
                $0.textScale ?? model.inheritedMemberTextScale(for: .markdown)
            })
        #expect(scales == [1, 1.2])
        let contents = model.manuscriptValues(
            for: .markdown, specified: { $0.reading.contains(.tableOfContents) },
            value: {
                $0.contents.hasInstructions
            })
        #expect(contents == [false, true])
    }
}
