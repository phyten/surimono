import Foundation
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct BinderReadingSettingsTests {
    @Test("合本内の形式ごとの選択を文書記録に復元し、同形式の章だけに適用する")
    func scopedOverrides() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let urls = ["one.md", "two.csv", "three.md", "four.org", "five.swift"].map { root.appendingPathComponent($0) }
        func binder(_ order: [URL]) -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf, preferences: preferences, library: library,
                binder: BinderModel(orderedURLs: order))
        }
        let model = binder(urls)
        defer { model.stop() }
        #expect(model.offersReadingPanel)
        let snapshot = MenuSnapshot(version: 0, content: .init(model: model, preferences: preferences))
        let menuRow = try #require(
            DocumentMenuDescriptor.rows(for: .view, in: snapshot).first { $0.operation == .viewReadingSettings })
        #expect(menuRow.isEnabled && menuRow.checked == false)
        #expect(model.readingFormats.map(\.format) == [.markdown, .csv, .org, .plainText])
        #expect(model.readingFormats.map(\.count) == [2, 1, 1, 1])
        preferences.setFormatDefault(.textSize, for: .csv, to: "130")
        model.setLocalOpening(.textSize, for: .markdown, to: "145")
        model.setLocalOpening(.printLayout, for: .markdown, to: PrintLayout.b5Single.id)
        #expect(model.localOpening(.printLayout, for: .markdown) == nil)
        model.formatReading.setPreserveBreaks(false, for: .markdown)
        model.setOrgValue(false, for: .author)
        preferences.setFormatDefault(.blockNumbers, for: .markdown, to: "all")
        model.codeBlock.frame = .rule
        let chapter = DocumentSource(data: Data(), format: .markdown)
        #expect(try #require(model.renderSettings).settingsForBinderChild(chapter).code.block.lineNumbers == .all)
        model.setCodeLineNumbers(.none)
        #expect(model.inheritsBinderValue(.blockNumbers))
        model.storeReadingOption("sourceNumbers", for: .plainText, value: "everyFive")
        let code = DocumentSource(data: Data("let depth = 2".utf8), fileURL: urls[4], format: .plainText)
        let codeSettings = try #require(model.renderSettings)
        #expect(codeSettings.memberOpening[.plainText]?.blockNumbers == nil)
        #expect(codeSettings.settingsForBinderChild(code).code.block.lineNumbers == .everyFive)
        #expect(try #require(model.renderSettings).settingsForBinderChild(chapter).code.block.lineNumbers == .none)
        let record = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(model.rememberedSettings))
        let reopened = binder(urls.reversed())
        defer { reopened.stop() }
        reopened.restoreClosedDocument(record)
        #expect(reopened.localOpening(.textSize, for: .markdown) == "145")
        #expect(preferences.formatDefault(.textSize, for: .markdown) == nil)
        #expect(reopened.inheritsBinderValue(.blockNumbers))
        reopened.setLocalOpening(.blockNumbers, for: .markdown, to: "everyFive")
        #expect(
            try #require(reopened.renderSettings).settingsForBinderChild(chapter).code.block.lineNumbers == .everyFive)
        reopened.setLocalOpening(.blockNumbers, for: .markdown, to: nil)
        reopened.followMemberCodeNumbers()
        #expect(!reopened.inheritsBinderValue(.blockNumbers))
        #expect(try #require(reopened.renderSettings).settingsForBinderChild(chapter).code.block.lineNumbers == .all)
        #expect(reopened.codeBlock.frame == .rule)
        for mode in [ViewerMode.view, .print] {
            reopened.mode = mode
            let settings = try #require(reopened.renderSettings)
            let org = DocumentSource(data: Data(), fileURL: urls[3], format: .org)
            let orgSettings = settings.settingsForBinderChild(org).orgReading
            #expect(orgSettings.resolve(.author, file: .init()).value == false)
            var file = OrgFileInstructions()
            file.record(true, for: .author, source: .init(fileName: nil, lineNumber: 1, rawText: "#+OPTIONS: author:t"))
            #expect(orgSettings.resolve(.author, file: file).value)
            let markdown = DocumentSource(data: Data(), fileURL: urls[0], format: .markdown)
            let reading = settings.settingsForBinderChild(markdown).formatReading
            #expect(reading.resolve(.preserveBreaks, for: .markdown)?.isChanged == true)
            for url in urls.prefix(3) {
                let format: DocumentFormat = url.pathExtension == "csv" ? .csv : .markdown
                let child = DocumentSource(data: Data(), fileURL: url, format: format)
                #expect(settings.settingsForBinderChild(child).textScale == (format == .csv ? 1.3 : 1.45))
            }
            let manuscript = DocumentSource(
                data: Data("---\nsurimono:\n  text-size: 175%\n---\nBody".utf8), fileURL: urls[0], format: .markdown)
            #expect(settings.settingsForBinderChild(manuscript).textScale == 1.75)
        }
        reopened.setTextScale(1.6)
        let csv = DocumentSource(data: Data(), format: .csv)
        #expect(try #require(reopened.renderSettings).settingsForBinderChild(csv).textScale == 1.6)
        #expect(reopened.rememberedSettings.textScale == 1.6)
        #expect(reopened.inheritsBinderValue(.textSize))
        #expect(reopened.inheritedMemberTextScale(for: .csv) == 1.6)
        reopened.followMemberTextSizes()
        #expect(reopened.rememberedSettings.textScale == nil && !reopened.inheritsBinderValue(.textSize))
        #expect(reopened.inheritedMemberTextScale(for: .csv) == 1.3)
        reopened.setLocalOpening(.textSize, for: .csv, to: "155")
        #expect(try #require(reopened.renderSettings).settingsForBinderChild(csv).textScale == 1.55)
        reopened.setLocalOpening(.textSize, for: .markdown, to: nil)
        #expect(reopened.localOpening(.textSize, for: .markdown) == nil)
    }
    @Test("単独文書の形式既定やサイズと無関係な保存は合本の明示サイズにならない")
    func takeOverTextScale() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.textSize, for: .markdown, to: "130")
        let library = UserLibrary(root: root)
        let source = DocumentViewModel(
            data: Data(), fileURL: nil, format: .markdown, preferences: prefs, library: library)
        defer { source.stop() }
        source.restoreClosedDocument(.init(layoutID: PrintLayout.b5Single.id))
        let urls = ["one.md", "two.csv"].map { root.appendingPathComponent($0) }
        let bound = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: library,
            binder: BinderModel(orderedURLs: urls))
        defer { bound.stop() }
        bound.takeOver(from: source)
        #expect(bound.rememberedSettings.textScale == nil)
        let settings = try #require(bound.renderSettings)
        #expect(settings.settingsForBinderChild(.init(data: Data(), format: .markdown)).textScale == 1.3)
        #expect(settings.settingsForBinderChild(.init(data: Data(), format: .csv)).textScale == prefs.defaultTextScale)
    }

}
