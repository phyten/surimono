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
        preferences.defaultTextScale = 1.5
        preferences.themeID = "mincho"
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
        let chapter = DocumentSource(data: Data(), format: .markdown)
        let inherited = try #require(model.renderSettings(in: .print)).settingsForBinderChild(chapter)
        #expect(inherited.textScale == 1.5 && inherited.theme.id == "mincho")
        #expect(model.rememberedSettings.textScale == nil)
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
        let restored = binder(urls)
        defer { restored.stop() }
        restored.restoreClosedDocument(reopened.rememberedSettings)
        for mode in [ViewerMode.view, .print] {
            let page = try #require(restored.renderSettings(in: mode)).settingsForBinderChild(csv)
            #expect(page.textScale == 1.6 && page.theme.id == "mincho")
        }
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
    @Test("混在合本で選んだ形式の強調だけが変わり、保存・復元・継承後も各章を同じように読む", .timeLimit(.minutes(1)))
    func emphasisInMixedBinder() async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let body = "これは**「重要」**です"
        let inputs: [(String, DocumentFormat, String)] = [
            ("one.md", .markdown, body), ("two.md", .markdown, body + "。"),
            ("three.org", .org, "これは*「重要」*です"),
            ("four.ipynb", .notebook, #"{"nbformat":4,"cells":[{"cell_type":"markdown","source":"これは**「重要」**です"}]}"#),
            ("five.qmd", .quarto, body), ("six.Rmd", .rMarkdown, body),
        ]
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let urls = try inputs.map { name, _, text in
            let url = root.appendingPathComponent(name)
            try Data(text.utf8).write(to: url)
            return url
        }
        func binder(_ urls: [URL]) -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf, preferences: preferences, library: library,
                binder: BinderModel(orderedURLs: urls))
        }
        let model = binder(urls)
        defer { model.stop() }
        let renderer = DocumentRenderer()
        let source = try await #require(model.binder).source()
        let children = try #require(source.children)
        #expect(children.map(\.format) == inputs.map { $0.1 })
        let first = try await renderer.prepare(source, settings: #require(model.renderSettings))
        for url in urls {
            let page = try #require(first.binderDocuments[url]?.string)
            #expect(page.contains("重要") && !page.contains("*"))
        }
        model.setCJKEmphasis(false, for: .markdown)
        #expect(model.readingChangedCount == 1)
        let next = try await renderer.prepare(source, settings: #require(model.renderSettings))
        #expect(renderer.binderChildRenderCount == children.count + 2)
        for child in children {
            let url = try #require(child.fileURL)
            if child.format == .markdown {
                #expect(next.binderDocuments[url]?.string?.contains("**") == true)
            } else {
                #expect(first.binderDocuments[url] === next.binderDocuments[url])
            }
        }
        model.setCJKEmphasis(true, for: .notebook)
        preferences.formatReadingDefaults.cjkEmphasis = false
        let record = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(model.rememberedSettings))
        let restored = binder(urls.reversed())
        defer { restored.stop() }
        restored.restoreClosedDocument(record)
        #expect(restored.readingChangedCount == 2)
        for mode in [ViewerMode.view, .print] {
            let parent = try #require(restored.renderSettings(in: mode))
            for child in children {
                let settings = parent.settingsForBinderChild(child)
                let html = try #require(DocumentRenderer.structureHTML(of: child, reading: settings.readingSettings))
                #expect(html.contains("<strong>「重要」</strong>") == (child.format == .notebook))
                #expect(settings.finish.legacyTOC != nil)
            }
        }
        restored.setCJKEmphasis(nil, for: .markdown)
        restored.setCJKEmphasis(nil, for: .notebook)
        #expect(restored.readingChangedCount == 0)
        #expect(restored.rememberedSettings.localOpening.isEmpty)
    }

    @Test(
        "単独原稿は共通の既定を使い、文書で選び直した強調だけを復元する",
        arguments: [
            DocumentFormat.notebook, .org, .markdown, .quarto, .rMarkdown,
        ])
    func singleDocumentEmphasis(format: DocumentFormat) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.formatReadingDefaults.cjkEmphasis = false
        let text =
            format == .org
            ? "これは*「重要」*です"
            : format == .notebook
                ? #"{"nbformat":4,"cells":[{"cell_type":"markdown","source":"これは**「重要」**です"}]}"#
                : "これは**「重要」**です"
        let source = DocumentSource(data: Data(text.utf8), format: format)
        let model = DocumentViewModel(
            data: source.data, fileURL: nil, format: format, preferences: prefs, library: UserLibrary(root: root))
        defer { model.stop() }
        func readsEmphasis() throws -> Bool {
            let settings = try #require(model.renderSettings)
            let html = try #require(DocumentRenderer.structureHTML(of: source, reading: settings.readingSettings))
            return html.contains("<strong>「重要」</strong>")
        }
        #expect(model.offersReadingPanel)
        #expect(try !readsEmphasis())
        model.setCJKEmphasis(true, for: format)
        #expect(try readsEmphasis())
        let record = model.rememberedSettings
        model.setCJKEmphasis(nil, for: format)
        #expect(model.readingChangedCount == 0)
        #expect(try !readsEmphasis())
        model.restoreClosedDocument(record)
        #expect(model.readingChangedCount == 1)
        #expect(try readsEmphasis())
    }

    @Test("Org文書を合本にすると表示の選択を引き継ぎ、原稿指定を書き換える許可は持ち込まない")
    func binderPreservesChoicesAndLocksInstructions() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let url = root.appendingPathComponent("source.org")
        let source = DocumentViewModel(
            data: Data("#+TITLE: Workshop".utf8), fileURL: url, format: .org, preferences: preferences,
            library: library)
        defer { source.stop() }
        var settings = source.orgReading
        settings.setAllowsFileChanges(true, file: .init())
        settings.set(false, for: .author, file: .init())
        source.orgDocumentReading = settings.document
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: preferences, library: library,
            binder: BinderModel(orderedURLs: [url, root.appendingPathComponent("extra.md")]))
        defer { model.stop() }

        model.takeOver(from: source)
        #expect(source.orgDocumentReading.allowsFileChanges)
        #expect(!model.orgDocumentReading.allowsFileChanges)
        #expect(!model.orgReading.resolve(.author, file: .init()).value)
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
        source.setCJKEmphasis(false, for: .markdown)
        bound.takeOver(from: source)
        #expect(bound.cjkEmphasis(for: .markdown) == false)
        #expect(bound.formatReading.cjkEmphasis == nil)
        #expect(bound.rememberedSettings.textScale == nil)
        let settings = try #require(bound.renderSettings)
        #expect(settings.settingsForBinderChild(.init(data: Data(), format: .markdown)).textScale == 1.3)
        #expect(settings.settingsForBinderChild(.init(data: Data(), format: .csv)).textScale == prefs.defaultTextScale)
    }

}
