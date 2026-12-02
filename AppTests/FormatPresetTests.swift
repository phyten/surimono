import Foundation
import SurimonoCore
import SurimonoFormats
import Testing

@testable import Surimono

@MainActor
struct FormatPresetTests {
    @Test("全形式の組込には異なる有効値があり、標準に戻せる", arguments: DocumentFormat.allCases)
    func builtIns(format: DocumentFormat) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        let presets = prefs.presets(for: format)
        let standard = try #require(presets.first)
        let alternative = try #require(presets.last)
        #expect(standard.values != alternative.values)
        #expect(presets.allSatisfy { $0.isBuiltIn && $0.format == format })
        prefs.applyFormatPreset(alternative)
        #expect(prefs.formatPresetValues(for: format) == alternative.values)
        prefs.applyFormatPreset(standard)
        #expect(prefs.formatPresetValues(for: format) == standard.values)
    }

    @Test("Orgタスク一覧では無指定の予定・期限・終了・優先度を表示し、原稿で非表示にした項目は隠す")
    func orgTaskList() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        let taskList = try #require(prefs.presets(for: .org).first { $0.id == "org.task-list" })
        prefs.applyFormatPreset(taskList)
        let settings = try #require(prefs.orgReadingDefaults)
        let source = """
            * TODO [#A] 貸出 [1/2] :books:
            SCHEDULED: <2026-11-17 Tue> DEADLINE: <2026-11-20 Fri> CLOSED: [2026-11-19 Thu]
            """
        let output = OrgConverter.convert(source, defaults: settings).body
        for marker in ["org-scheduled", "org-deadline", "org-closed", "org-priority", "TODO", "books", "1/2"] {
            #expect(output.contains(marker))
        }
        let locked = OrgConverter.convert("#+OPTIONS: p:nil pri:nil\n" + source, defaults: settings).body
        for defaults in [OrgReadingDefaults.surimono, .emacs] {
            let standard = OrgConverter.convert(source, defaults: defaults).body
            for marker in ["org-scheduled", "org-deadline", "org-closed", "org-priority"] {
                #expect(!standard.contains(marker))
                #expect(!locked.contains(marker))
            }
        }
        #expect(DocumentFormat.allCases.filter { $0 != .org }.allSatisfy { prefs.presets(for: $0).count == 2 })
    }

    @Test("利用者版は明示保存でだけ変わり、改名・削除は適用済み値を変えない")
    func customLifecycle() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.applyFormatPreset(try #require(prefs.presets(for: .org).first { $0.values.org == .emacs }))
        #expect(prefs.orgReadingDefaults == .emacs)
        let saved = try #require(prefs.saveFormatPreset(named: "書類", for: .org))
        prefs.setFormatDefault(.textSize, for: .org, to: "135")
        #expect(prefs.selectedFormatPreset(for: .org).values == saved.values)
        #expect(prefs.overwriteFormatPreset(saved.id, for: .org))
        let loaded = AppPreferences(defaults: suite.defaults)
        #expect(loaded.selectedFormatPreset(for: .org).values.opening["textSize"] == "135")
        #expect(loaded.renameFormatPreset(saved.id, for: .org, to: "編集部"))
        #expect(loaded.removeFormatPreset(saved.id, for: .org))
        #expect(loaded.orgReadingDefaults == .emacs)
        #expect(loaded.formatDefault(.textSize, for: .org) == "135")
        #expect(!loaded.removeFormatPreset(loaded.selectedFormatPreset(for: .org).id, for: .org))
    }

    @Test("形式別の読み方は対象形式だけを置換し、文書内指示のロック解除を持ち出さない")
    func readingIsolation() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.formatReadingDefaults.set(
            .outline(present: true, depth: .levels(2)), for: .tableOfContents, format: .markdown)
        prefs.formatReadingDefaults.set(
            .outline(present: true, depth: .levels(3)), for: .tableOfContents, format: .quarto)
        prefs.formatReadingDefaults.cjkEmphasis = false
        let sibling = prefs.formatReadingDefaults.restricted(to: [.quarto])
        prefs.formatReadingDefaults.setAllowsFileChanges(true, for: .markdown)
        let preset = try #require(prefs.saveFormatPreset(named: "目次", for: .markdown))
        #expect(!preset.values.reading.allowsFileChanges(for: .markdown))
        #expect(preset.values.reading.cjkEmphasis == nil)
        var scopedValues = preset.values
        scopedValues.reading.cjkEmphasis = true
        #expect(!scopedValues.isValid(for: .markdown))
        #expect(prefs.formatReadingDefaults.allowsFileChanges(for: .markdown))
        prefs.applyFormatPreset(try #require(prefs.presets(for: .markdown).first))
        #expect(prefs.formatPresetValues(for: .markdown).reading.isEmpty)
        #expect(prefs.formatReadingDefaults.allowsFileChanges(for: .markdown))
        prefs.applyFormatPreset(preset)
        #expect(prefs.formatReadingDefaults.restricted(to: [.quarto]) == sibling)
        #expect(prefs.formatPresetValues(for: .markdown).reading == preset.values.reading)
        #expect(prefs.formatReadingDefaults.allowsFileChanges(for: .markdown))
    }

    @Test("変更した既定を保ちながら元の組込や利用者版を複製できる")
    func duplicateWithEdits() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        let builtIn = try #require(prefs.presets(for: .org).last)
        prefs.applyFormatPreset(builtIn)
        let saved = try #require(prefs.saveFormatPreset(named: "最初", for: .org))
        prefs.setFormatDefault(.textSize, for: .org, to: "150")
        for (index, source) in [builtIn, saved].enumerated() {
            let copy = try #require(prefs.saveFormatPreset(named: "写し\(index)", for: .org, values: source.values))
            #expect(copy.values == source.values)
            #expect(prefs.selectedFormatPreset(for: .org).id == saved.id)
            #expect(prefs.formatDefault(.textSize, for: .org) == "150")
        }
    }

    @Test("読み込み・名称の衝突・置換は現在の既定とWebの実行許可を保つ", arguments: [false, true])
    func importIsolation(allowsJavaScript: Bool) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.allowsJavaScript = allowsJavaScript
        let available = Set(try HTMLCleanupPresetLibrary.load().presets.map(\.id))
        for preset in prefs.presets(for: .html) {
            #expect(available.contains(try #require(preset.values.htmlCleanup)))
        }
        let incoming = try FormatPreset.read(
            FormatPreset.archive(try #require(prefs.presets(for: .html).last)), for: .html)
        #expect(!prefs.importFormatPreset(incoming, named: incoming.name))
        #expect(prefs.importFormatPreset(incoming, named: "見開き"))
        #expect(!prefs.importFormatPreset(incoming, named: "見開き"))
        #expect(prefs.formatDefault(.printLayout, for: .html) == nil)
        let saved = try #require(prefs.presets(for: .html).last)
        prefs.applyFormatPreset(saved)
        #expect(prefs.openingDefaults(for: .html).layoutID == PrintLayout.a4TwoUp.id)
        #expect(prefs.allowsJavaScript == allowsJavaScript)
        let archive = try FormatPreset.archive(saved)
        let standard = try #require(prefs.presets(for: .html).first)
        let changed = try FormatPreset.read(FormatPreset.archive(standard), for: .html)
        #expect(prefs.importFormatPreset(changed, named: saved.name, replacing: saved.id))
        #expect(prefs.openingDefaults(for: .html).layoutID == PrintLayout.a4TwoUp.id)
        #expect(prefs.selectedFormatPreset(for: .html).values == standard.values)
        #expect(try FormatPreset.read(archive, for: .html).values == saved.values)
        #expect(prefs.allowsJavaScript == allowsJavaScript)
    }

    @Test("持出し用のJSONを開いている原稿へ書き戻さない")
    func originalProtection() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("work.json")
        let source = Data("untouched".utf8)
        try source.write(to: original)
        let data = try FormatPreset.archive(FormatPreset.standard(for: .csv))
        #expect(throws: CocoaError.self) { try SettingSetFiles.write(data, to: original, protecting: [original]) }
        #expect(try Data(contentsOf: original) == source)
    }

    @Test("形式情報と実値を持つJSONを往復しても従来の設定セットと混同しない")
    func archives() throws {
        let preset = try #require(FormatPreset.builtIns(for: .org).last)
        let data = try FormatPreset.archive(preset)
        #expect(try FormatPreset.read(data, for: .org).values == preset.values)
        #expect(throws: (any Error).self) { try FormatPreset.read(data, for: .pdf) }
        #expect(throws: (any Error).self) { try PrintSettingSetArchive.decode(data) }
        let printData = try PrintSettingSetArchive.encode(PrintSettingSet.builtIns(language: "en"))
        #expect(throws: (any Error).self) { try FormatPreset.read(printData, for: .org) }
    }
}
