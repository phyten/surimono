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
