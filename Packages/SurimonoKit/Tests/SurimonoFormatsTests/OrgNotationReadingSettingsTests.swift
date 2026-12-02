import Foundation
import Testing

@testable import SurimonoFormats

struct OrgNotationReadingSettingsTests {
    private let plain = """
        {"styleTodo":false,"styleTags":false,"styleDates":false,"stylePriority":false,"styleProgress":false}
        """

    private func document(_ json: String) throws -> OrgDocumentReadingSettings {
        try JSONDecoder().decode(OrgDocumentReadingSettings.self, from: Data(json.utf8))
    }

    @Test("装飾の選択は原稿の表示指定と独立して保存・継承・復元できる")
    func resolveStyles() throws {
        let old = try JSONDecoder().decode(OrgReadingDefaults.self, from: Data("{}".utf8))
        #expect(old == .surimono)
        let choices = try document(plain)
        let file = try #require(OrgConverter.convert("#+OPTIONS: todo:t p:nil pri:t").orgInstructions)
        var settings = OrgReadingSettings(defaults: old, document: choices)
        #expect(choices.changedCount(file: file) == 5)
        #expect(choices.optionsLine == nil)
        let effective = settings.effectiveDefaults(file: file)
        #expect(effective.changedIDs(from: .surimono).count == 6)
        let promoted = settings.effectiveDefaults(file: file, documentOnly: true)
        #expect(promoted.changedIDs(from: .surimono).count == 5)
        #expect(try JSONDecoder().decode(OrgReadingDefaults.self, from: JSONEncoder().encode(promoted)) == promoted)
        settings = OrgReadingSettings(defaults: promoted)
        #expect(settings.effectiveDefaults(file: file) == effective)
        #expect(
            try JSONDecoder().decode(OrgDocumentReadingSettings.self, from: JSONEncoder().encode(choices)) == choices)
    }
    @Test("装飾の行はファイルでロックされず、変更件数とコピー内容が表示の指定と混ざらない")
    func appearanceHasNoOrgSyntax() throws {
        let group = OrgReadingGroup.notationStyling
        let rows = ReadingCatalogue.rows(for: .org).filter { group.settings.contains($0.id) }
        #expect(
            rows.count == 5
                && rows.allSatisfy { $0.id.token == nil && $0.copySyntax.isEmpty && $0.instructions.isEmpty })
        #expect(group.isFoldable)
        var file = try #require(OrgConverter.convert("#+OPTIONS: todo:nil styleTodo:t").orgInstructions)
        file.record(false, for: .styleTodo, source: .init(fileName: nil, lineNumber: 1, rawText: "styleTodo:nil"))
        var settings = OrgReadingSettings()
        #expect(settings.resolve(.todo, file: file).isLocked)
        #expect(!settings.resolve(.styleTodo, file: file).isLocked)
        settings.set(false, for: .styleTodo, file: file)
        settings.set(false, for: .styleTags, file: file)
        settings.set(false, for: .tables, file: file)
        #expect(group.counts(in: settings, file: file).changed == 2)
        #expect(group.counts(in: settings, file: file).file == 0)
        #expect(settings.document.optionsLine == "#+OPTIONS: |:nil")
        settings.set(true, for: .styleTodo, file: file)
        #expect(settings.resolve(.styleTodo, file: file).layer == .app)
        #expect(settings.resolve(.styleTags, file: file).layer == .document)
        #expect(group.counts(in: settings, file: file).changed == 1)
        for format in DocumentFormat.allCases where format != .org {
            #expect(ReadingCatalogue.rows(for: format).allSatisfy { !group.settings.contains($0.id) })
        }
    }
}
