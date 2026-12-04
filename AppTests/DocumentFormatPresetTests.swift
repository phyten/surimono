import Foundation
import Observation
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct DocumentFormatPresetTests {
    @Test("新しい文書は形式ごとのスタイルを使い、記憶済みのスタイルを優先する")
    func openingThemeFollowsFormatButKeepsRememberedChoice() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        suite.defaults.set("standard", forKey: "theme")
        suite.defaults.set(
            ["markdown": ["printTheme": "tategaki"], "org": ["printTheme": "removed:style"]],
            forKey: "formatOpeningChoices")
        let preferences = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        func open(_ format: DocumentFormat) -> DocumentViewModel {
            DocumentViewModel(
                data: Data("A new document".utf8), fileURL: nil, format: format,
                preferences: preferences, library: library)
        }
        let markdown = open(.markdown)
        let org = open(.org)
        let other = open(.asciidoc)
        defer { for model in [markdown, org, other] { model.stop() } }
        #expect(markdown.themeID == "tategaki")
        #expect(markdown.renderSettings?.theme.id == "tategaki")
        #expect(org.themeID == "standard")
        #expect(other.themeID == "standard")

        var record = markdown.rememberedSettings
        record.themeID = "standard"
        markdown.restoreClosedDocument(record)
        #expect(markdown.themeID == "standard")
        #expect(markdown.renderSettings?.theme.id == "standard")
    }

    @Test("形式別の既定スタイルは保存されるが、共有プリセットには混ぜない")
    func openingThemePersistsSeparatelyFromReadingPreset() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let original = AppPreferences(defaults: suite.defaults)
        original.setOpeningStyleID("tategaki", for: .markdown)
        original.setOpeningStyleID("tategaki", for: .latex)
        let reopened = AppPreferences(defaults: suite.defaults)
        #expect(reopened.openingStyleID(for: .markdown) == "tategaki")
        #expect(reopened.openingStyleID(for: .latex) == nil)
        #expect(reopened.formatPresetValues(for: .markdown).opening["printTheme"] == nil)
        let preset = try #require(reopened.presets(for: .markdown).last)
        reopened.applyFormatPreset(preset)
        #expect(reopened.openingStyleID(for: .markdown) == "tategaki")
        #expect(reopened.canResetOpeningOptions(for: .markdown))
        reopened.clearOpeningOptions(for: .markdown)
        #expect(AppPreferences(defaults: suite.defaults).openingStyleID(for: .markdown) == nil)
    }

    @Test("表示設定の変更通知は、対象文書の該当する項目だけに届く")
    func observationFollowsDocumentReadingChoice() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let first = DocumentViewModel(
            data: Data("first".utf8), fileURL: nil, format: .markdown, preferences: preferences, library: library)
        let second = DocumentViewModel(
            data: Data("second".utf8), fileURL: nil, format: .markdown, preferences: preferences, library: library)
        defer {
            first.stop()
            second.stop()
        }
        final class Flag: @unchecked Sendable {
            // The mutations below and Observation's callbacks run on the main actor.
            var changed = false
        }
        let firstFormat = Flag()
        let secondFormat = Flag()
        let firstOrg = Flag()
        withObservationTracking {
            _ = first.formatReading
        } onChange: {
            firstFormat.changed = true
        }
        withObservationTracking {
            _ = second.formatReading
        } onChange: {
            secondFormat.changed = true
        }
        withObservationTracking {
            _ = first.orgDocumentReading
        } onChange: {
            firstOrg.changed = true
        }
        first.formatReading.cjkEmphasis = false
        #expect(firstFormat.changed && !firstOrg.changed && !secondFormat.changed)
        #expect(first.formatReading.cjkEmphasis == false && second.formatReading.cjkEmphasis == nil)
    }

    @Test("単独文書と合本で形式のプリセットを選択・解除しても日本語の強調指定を保つ", arguments: [false, true])
    func presetKeepsCJKOverride(inBinder: Bool) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let url = root.appendingPathComponent("chapter.md")
        let source = DocumentSource(data: Data("これは**「重要」**です".utf8), fileURL: url, format: .markdown)
        let model = DocumentViewModel(
            data: source.data, fileURL: inBinder ? nil : url, format: inBinder ? .pdf : .markdown,
            preferences: preferences, library: UserLibrary(root: root),
            settingsStore: DocumentSettingsStore(directory: root.appendingPathComponent("Settings")),
            binder: inBinder ? BinderModel(orderedURLs: [url, root.appendingPathComponent("other.csv")]) : nil)
        defer { model.stop() }
        let preset = try #require(model.availableReadingPresets(for: .markdown).first)
        model.setCJKEmphasis(false, for: .markdown)

        func verifyOverride() throws {
            #expect(model.cjkEmphasis(for: .markdown) == false)
            let settings = try #require(model.renderSettings)
            let page = inBinder ? settings.settingsForBinderChild(source) : settings
            let html = try #require(DocumentRenderer.structureHTML(of: source, reading: page.readingSettings))
            #expect(!html.contains("<strong>「重要」</strong>"))
        }

        model.applyReadingPreset(preset)
        #expect(model.appliedReadingPreset(for: .markdown)?.id == preset.id)
        try verifyOverride()
        model.setReadingPreset(nil, for: .markdown)
        #expect(model.appliedReadingPreset(for: .markdown) == nil)
        try verifyOverride()
    }

    @Test("単独文書のプリセットは保存済みの仕上げから対応する改ページ設定だけを置き換える", arguments: [DocumentFormat.markdown, .csv, .latex, .plainText])
    func restoresPresetPagination(format: DocumentFormat) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let formatDefaults = preferences.formatPresetValues(for: format)
        var values = formatDefaults
        for option in [FormatDefaultOption.keepHeadings, .keepTables, .keepCodeBlocks] where option.applies(to: format)
        {
            values.opening[option.rawValue] = "false"
        }
        let preset = try #require(preferences.saveFormatPreset(named: "Flow", for: format, values: values))
        let model = DocumentViewModel(
            data: Data("Paper".utf8), fileURL: nil, format: format, preferences: preferences,
            library: UserLibrary(root: root))
        defer { model.stop() }
        var saved = model.rememberedSettings
        var finish = PrintFinish()
        finish.breaks.keepsHeadingsWithText = true
        finish.breaks.keepsTablesWhole = true
        finish.breaks.keepsCodeBlocksWhole = true
        finish.breaks.customLine = "%%new-page%%"
        saved.printFinish = finish
        model.restoreClosedDocument(saved)
        #expect(model.printFinish == finish)

        model.applyReadingPreset(preset)

        #expect(model.appliedReadingPreset(for: format)?.id == preset.id)
        if format == .latex { finish.breaks.keepsHeadingsWithText = false }
        if format != .plainText { finish.breaks.keepsTablesWhole = false }
        if format == .markdown || format == .latex { finish.breaks.keepsCodeBlocksWhole = false }
        #expect(model.printFinish == finish)
        #expect(model.rememberedSettings.printFinish == finish)
        #expect(model.renderSettings?.finish.breaks == finish.breaks)
        #expect(preferences.formatPresetValues(for: format) == formatDefaults)

        if format == .markdown {
            model.printFinish.breaks.keepsCodeBlocksWhole = true
            let record = model.rememberedSettings
            let reopened = DocumentViewModel(
                data: Data("Paper".utf8), fileURL: nil, format: format, preferences: preferences,
                library: UserLibrary(root: root))
            defer { reopened.stop() }
            reopened.restoreClosedDocument(record)
            #expect(reopened.appliedReadingPreset(for: format)?.id == preset.id)
            #expect(reopened.printFinish.breaks.keepsCodeBlocksWhole)
            #expect(!reopened.printFinish.breaks.keepsTablesWhole)
        }
    }

    @Test("設定で保存したプリセットを単独文書に適用し、削除後も文書に記録した値を復元する")
    func standaloneSnapshot() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        prefs.setFormatDefault(.textSize, for: .markdown, to: "160")
        let saved = try #require(prefs.saveFormatPreset(named: "Large", for: .markdown))
        prefs.setFormatDefault(.textSize, for: .markdown, to: "110")
        func document() -> DocumentViewModel {
            DocumentViewModel(
                data: Data("# Paper".utf8), fileURL: nil, format: .markdown, preferences: prefs, library: library)
        }
        let first = document()
        defer { first.stop() }
        first.applyReadingPreset(saved)
        #expect(first.textScale == 1.6 && first.appliedReadingPreset(for: .markdown)?.name == "Large")
        #expect(prefs.formatDefault(.textSize, for: .markdown) == "110")
        let record = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(first.rememberedSettings))
        prefs.removeFormatPreset(saved.id, for: .markdown)
        let reopened = document()
        defer { reopened.stop() }
        reopened.restoreClosedDocument(record)
        #expect(reopened.textScale == 1.6 && reopened.appliedReadingPreset(for: .markdown)?.name == "Large")
    }

    @Test("合本では指定形式のプリセットだけを適用し、各原稿の指定と合本の面付けを保つ")
    func mixedManuscripts() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let urls = ["one.md", "two.md", "three.csv"].map { root.appendingPathComponent($0) }
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: library,
            binder: BinderModel(orderedURLs: urls))
        defer { model.stop() }
        var values = FormatPreset.Values()
        values.opening = ["textSize": "160", "printLayout": PrintLayout.b5Single.id]
        let saved = try #require(prefs.saveFormatPreset(named: "Reading", for: .markdown, values: values))
        model.setLocalOpening(.textSize, for: .csv, to: "120")
        let layout = model.layoutID
        model.applyReadingPreset(saved)
        #expect(model.layoutID == layout)
        #expect(model.appliedReadingPreset(for: .csv) == nil)
        let additional = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: library,
            binder: BinderModel(orderedURLs: urls + [root.appendingPathComponent("new.pdf")]))
        defer { additional.stop() }
        additional.takeOver(from: model)
        #expect(additional.appliedReadingPreset(for: .markdown)?.id == saved.id)
        #expect(additional.localOpening(.textSize, for: .csv) == "120")
        #expect(additional.availableReadingPresets(for: .pdf).isEmpty)
        let record = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(model.rememberedSettings))
        let reopened = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: library,
            binder: BinderModel(orderedURLs: urls.reversed()))
        defer { reopened.stop() }
        reopened.restoreClosedDocument(record)
        #expect(reopened.appliedReadingPreset(for: .markdown)?.name == "Reading")
        #expect(reopened.localOpening(.textSize, for: .csv) == "120")
        let sources = ["# Free", "---\nsurimono:\n  text-size: 135%\n---\n# Fixed", "name,count\nA,1"]
        for model in [model, reopened] {
            for mode in [ViewerMode.view, .print] {
                let paper = try #require(model.renderSettings(in: mode))
                for index in urls.indices {
                    let child = DocumentSource(
                        data: Data(sources[index].utf8), fileURL: urls[index], format: index == 2 ? .csv : .markdown)
                    #expect(paper.settingsForBinderChild(child).textScale == [1.6, 1.35, 1.2][index])
                }
            }
        }
    }

    @Test("混在合本を再開しても Org の原稿指定、HTML の整形、ソースの行番号は互いに独立する")
    func mixedFormatSpecificPresets() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let urls = ["memo.org", "table.html", "tide.swift", "notes.md"].map { root.appendingPathComponent($0) }
        func binder() -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: library,
                binder: BinderModel(orderedURLs: urls))
        }
        let first = binder()
        defer { first.stop() }
        first.applyReadingPreset(try #require(prefs.presets(for: .org).first { $0.values.org == .emacs }))
        first.applyReadingPreset(
            try #require(prefs.presets(for: .plainText).first { $0.values.sourceNumbers == .everyFive }))
        var html = FormatPreset.standard(for: .html).values
        html.htmlCleanup = try #require(library.presets.first { $0.id != prefs.presetID }).id
        let saved = try #require(prefs.saveFormatPreset(named: "Clean", for: .html, values: html))
        first.applyReadingPreset(saved)
        let record = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(first.rememberedSettings))
        prefs.removeFormatPreset(saved.id, for: .html)
        let reopened = binder()
        defer { reopened.stop() }
        reopened.restoreClosedDocument(record)
        for mode in [ViewerMode.view, .print] {
            let paper = try #require(reopened.renderSettings(in: mode))
            let org = paper.settingsForBinderChild(.init(data: Data(), format: .org)).orgReading
            #expect(org.defaults == .emacs)
            var file = OrgFileInstructions()
            let author = !org.resolve(.author, file: .init()).value
            file.record(
                author, for: .author, source: .init(fileName: nil, lineNumber: 1, rawText: "#+OPTIONS: author:nil"))
            #expect(org.resolve(.author, file: file).value == author)
            let code = DocumentSource(data: Data("let tide = 3".utf8), fileURL: urls[2], format: .plainText)
            #expect(paper.settingsForBinderChild(code).code.block.lineNumbers == .everyFive)
            #expect(paper.settingsForBinderChild(.init(data: Data(), format: .html)).preset.id == html.htmlCleanup)
            let markdown = paper.settingsForBinderChild(.init(data: Data(), format: .markdown))
            #expect(markdown.preset == paper.preset && markdown.code.block == paper.code.block)
        }
    }

    @Test("バラ画像の束で画像プリセットは選べず、明示した用紙を保つ")
    func looseImagesKeepLayout() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .image, preferences: prefs, library: UserLibrary(root: root),
            imageBundle: ImageBundleModel(urls: [
                root.appendingPathComponent("first.png"), root.appendingPathComponent("second.png"),
            ]))
        defer { model.stop() }
        model.layoutID = PrintLayout.b5Single.id
        let option = try #require(prefs.presets(for: .image).last)
        #expect(model.availableReadingPresets(for: .image).isEmpty)
        model.applyReadingPreset(option)
        let snapshot = AppliedFormatPreset(id: option.id, name: option.name, values: option.values)
        model.setReadingPreset(snapshot, for: .image)
        #expect(model.appliedReadingPreset(for: .image) == nil && model.layoutID == PrintLayout.b5Single.id)
        var old = DocumentSettings(layoutID: PrintLayout.b5Single.id)
        old.documentFormatPresets["image"] = snapshot
        model.restoreClosedDocument(old)
        #expect(model.rememberedSettings.documentFormatPresets.isEmpty && model.layoutID == PrintLayout.b5Single.id)
    }

    @Test("ハッシュ照合待ちに選んだプリセットが復元で外れると、用紙と倍率も元の形式既定に戻る")
    func restoringEarlierRecordDropsPendingPreset() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.textSize, for: .markdown, to: "110")
        var values = FormatPreset.Values()
        values.opening = ["textSize": "160", "printLayout": PrintLayout.b5Single.id]
        let saved = try #require(prefs.saveFormatPreset(named: "Just picked", for: .markdown, values: values))
        let model = DocumentViewModel(
            data: Data("# Paper".utf8), fileURL: nil, format: .markdown,
            preferences: prefs, library: UserLibrary(root: root))
        defer { model.stop() }
        let layout = model.layoutID
        model.applyReadingPreset(saved)
        #expect(model.textScale == 1.6 && model.layoutID == PrintLayout.b5Single.id)
        model.restoreClosedDocument(DocumentSettings(zoom: 1.5))
        #expect(model.appliedReadingPreset(for: .markdown) == nil && model.zoom == 1.5)
        #expect(model.textScale == 1.1 && model.layoutID == layout)
    }

    @Test("合本の Org 装飾は保存したプリセットを継承し、変更した種類だけ文書から復元する")
    func orgNotationPreset() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        var defaults = OrgReadingDefaults.surimono
        defaults.styleProgress = false
        prefs.setOrgDefaults(defaults)
        let preset = try #require(prefs.saveFormatPreset(named: "Checklist", for: .org))
        prefs.setOrgDefaults(.surimono)
        let urls = ["one.org", "two.org", "three.md"].map { root.appendingPathComponent($0) }
        func binder() -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: UserLibrary(root: root),
                binder: BinderModel(orderedURLs: urls))
        }
        let first = binder()
        defer { first.stop() }
        first.applyReadingPreset(preset)
        first.setOrgValue(false, for: .stylePriority)
        let saved = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(first.rememberedSettings))
        prefs.removeFormatPreset(preset.id, for: .org)
        let reopened = binder()
        defer { reopened.stop() }
        reopened.restoreClosedDocument(saved)
        #expect(reopened.readingChangedCount == 1)
        for mode in [ViewerMode.view, .print] {
            let parent = try #require(reopened.renderSettings(in: mode))
            for url in urls.prefix(2) {
                let child = DocumentSource(data: Data(), fileURL: url, format: .org)
                let reading = parent.settingsForBinderChild(child).orgReading
                #expect(!reading.resolve(.styleProgress, file: .init()).value)
                #expect(!reading.resolve(.stylePriority, file: .init()).value)
                #expect(reading.resolve(.styleDates, file: .init()).value)
            }
        }
        reopened.setOrgValue(true, for: .stylePriority)
        #expect(reopened.readingChangedCount == 0)
        #expect(!reopened.documentOrgDefaults.styleProgress)
        reopened.setReadingPreset(nil, for: .org)
        #expect(reopened.documentOrgDefaults.styleProgress)
        #expect(prefs.orgReadingDefaults == nil)
    }
}
