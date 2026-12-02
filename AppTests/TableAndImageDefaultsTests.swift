import Foundation
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct TableAndImageDefaultsTests {
    private func model(_ preferences: AppPreferences, directory: URL, format: DocumentFormat) -> DocumentViewModel {
        DocumentViewModel(
            data: Data("# 題".utf8), fileURL: nil, format: format, preferences: preferences,
            library: UserLibrary(root: directory.appendingPathComponent("Library")),
            settingsStore: DocumentSettingsStore(directory: directory.appendingPathComponent("Settings")))
    }

    @Test("新しい文書は既定で表を分けて詰め、設定で表を分けないにすると新しい文書もそうなる")
    func tablesFollowTheSetting() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferences = AppPreferences(defaults: suite.defaults)
        #expect(!preferences.keepsTablesWhole)
        let before = model(preferences, directory: directory, format: .markdown)
        defer { before.stop() }
        #expect(!before.printFinish.breaks.keepsTablesWhole)
        preferences.keepsTablesWhole = true
        let after = model(preferences, directory: directory, format: .markdown)
        defer { after.stop() }
        #expect(after.printFinish.breaks.keepsTablesWhole)
        #expect(AppPreferences(defaults: suite.defaults).keepsTablesWhole)
    }

    @Test("コードを途中で分けない設定は新しく開く文書と仕上げの既定にだけ引き継ぐ")
    func codeBlockChoice() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let before = model(preferences, directory: directory, format: .markdown)
        defer { before.stop() }
        preferences.keepsCodeBlocksWhole = true
        let after = model(AppPreferences(defaults: suite.defaults), directory: directory, format: .markdown)
        defer { after.stop() }
        #expect(!before.printFinish.breaks.keepsCodeBlocksWhole)
        #expect(after.printFinish.breaks.keepsCodeBlocksWhole)
        #expect(!after.printFinish.breaks.keepsTablesWhole)
        preferences.setFinishDefaults(options: PrintOptions(), finish: before.printFinish)
        #expect(!AppPreferences(defaults: suite.defaults).keepsCodeBlocksWhole)
    }

    @Test("旧版で新しい文書の既定にした「表を途中で分けない」は、アップデートしても引き継ぐ", arguments: [true, false])
    func earlierTableChoiceCarriesOver(kept: Bool) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        var finish = PrintFinish()
        finish.breaks.keepsTablesWhole = kept
        let earlier = PrintFinishDefaults(options: PrintOptions(marginsInMillimeters: 15), finish: finish)
        suite.defaults.set(try JSONEncoder().encode(earlier), forKey: "printFinishDefaults")
        let preferences = AppPreferences(defaults: suite.defaults)
        #expect(preferences.keepsTablesWhole == kept)
        #expect(preferences.printFinish.breaks.keepsTablesWhole == kept)
        // Once chosen in Settings, the new key decides.
        preferences.keepsTablesWhole = !kept
        #expect(AppPreferences(defaults: suite.defaults).keepsTablesWhole == !kept)
    }

    @Test("ショートカットの書き出しも、縦に長い画像を 1 ページに縮める設定に従う")
    func headlessExportFollowsTallImageChoice() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let export = HeadlessExport(
            preferences: preferences, library: UserLibrary(root: directory.appendingPathComponent("Library")))
        #expect(try export.settings(format: .image, name: "tall", layoutID: nil, style: nil).splitsTallImages)
        preferences.fitsTallImagesOnOnePage = true
        #expect(try !export.settings(format: .image, name: "tall", layoutID: nil, style: nil).splitsTallImages)
    }

    @Test("縦に長い画像は既定でページに分け、設定で 1 ページに縮められる")
    func tallImagesFollowTheSetting() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let image = model(preferences, directory: directory, format: .image)
        defer { image.stop() }
        #expect(image.renderSettings?.splitsTallImages == true)
        preferences.fitsTallImagesOnOnePage = true
        #expect(image.renderSettings?.splitsTallImages == false)
    }
}
