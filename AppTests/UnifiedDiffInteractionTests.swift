import Foundation
import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct UnifiedDiffInteractionTests {
    @Test("同じページ内の次・前の変更へ順に移り、最後では止まる", .timeLimit(.minutes(1)))
    func stepsToEachOutlineEntry() async throws {
        let suite = TestDefaultsSuite()
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: folder)
        }
        let patch = """
            diff --git a/settings.txt b/settings.txt
            --- a/settings.txt
            +++ b/settings.txt
            @@ -40 +40 @@ first
            -old first
            +new first
            @@ -63 +63 @@ second
            -old second
            +new second
            """
        let source = Data(patch.utf8)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "sample.patch")
        try source.write(to: file)
        let model = DocumentViewModel(
            data: source, fileURL: file, format: .plainText, preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: folder), settingsStore: DocumentSettingsStore(directory: folder))
        defer { model.stop() }
        model.start()
        for _ in 0..<300 where model.outlineEntries.count != 3 || !model.canNavigateReading {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(model.outlineEntries.count == 3)
        #expect(model.outlineEntries.map(\.pageIndex) == [0, 0, 0])
        model.goToOutlineEntry(model.outlineEntries[1])
        #expect(model.currentOutlineEntry == 1)
        #expect(!model.canStepDiffChange(forward: false))
        model.stepDiffChange(forward: true)
        #expect(model.currentOutlineEntry == 2)
        #expect(!model.canStepDiffChange(forward: true))
        model.stepDiffChange(forward: false)
        #expect(model.currentOutlineEntry == 1)

        model.viewOptions.transition = .scroll
        model.paper.onManualScroll?()
        model.readingSpot = ReadingSpot(page: 0, fraction: 0.95)
        #expect(model.currentOutlineEntry == 2)
        model.stepDiffChange(forward: false)
        #expect(model.currentOutlineEntry == 1)
    }
}
