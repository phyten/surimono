import Foundation
import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct DocumentFolderAccessTests {
    @Test("SandboxではQuartoキャッシュの有無が不明でも、メニューからフォルダを選べる")
    func quartoOffersOptionalFolderWithoutWarning() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let preferences = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root.appendingPathComponent("Styles"))
        let quarto = DocumentViewModel(
            data: Data("# Report".utf8), fileURL: root.appendingPathComponent("report.qmd"),
            format: .quarto, preferences: preferences, library: library)
        let markdown = DocumentViewModel(
            data: Data("# Report".utf8), fileURL: root.appendingPathComponent("report.md"),
            format: .markdown, preferences: preferences, library: library)
        defer {
            quarto.stop()
            markdown.stop()
        }
        #expect(!quarto.needsFolderAccess)
        #expect(quarto.readingFigureWarnings.isEmpty)
        #expect(quarto.canOfferFolderAccess(inSandbox: true))
        #expect(!quarto.canOfferFolderAccess(inSandbox: false))
        #expect(!markdown.canOfferFolderAccess(inSandbox: true))
        quarto.useDocumentFolder(FolderAccess.Lease(url: root, release: {}))
        #expect(!quarto.canOfferFolderAccess(inSandbox: true))
    }

    @Test("既知の権限不足だけが、警告から原稿フォルダを許可できる")
    func readingWarningFolderTarget() throws {
        let doc = FileManager.default.temporaryDirectory.appendingPathComponent("report.qmd")
        var issue = PrintIssue(id: "figure", kind: .image, detail: "plot.svg", imageFailure: .other)
        issue.readingWarning = .quartoSavedFigure
        #expect(DocumentViewModel.folderAccessTarget(for: issue, fileURL: doc, fallback: nil) == nil)
        issue.imageFailure = .folderAccess
        #expect(DocumentViewModel.folderAccessTarget(for: issue, fileURL: doc, fallback: nil)?.document == doc)
    }

    @Test("窓ごとに受け取ったリースを順番に一度だけ解放する")
    func closingOnlyReleasesThisWindowLeases() throws {
        let oldWindow = DocumentFolderAccess()
        let newWindow = DocumentFolderAccess()
        let original = URL(fileURLWithPath: "/surimono-test/document", isDirectory: true)
        let assets = URL(fileURLWithPath: "/surimono-test/assets", isDirectory: true)
        let file = original.appendingPathComponent("sample.tex")
        var events: [String] = []
        oldWindow.replaceDocumentFolder(.init(url: original) { events.append("old document") })
        newWindow.replaceDocumentFolder(.init(url: original) { events.append("new document") })
        let extra = FolderAccess.Lease(url: assets) { events.append("old assets") }
        let main = try oldWindow.grant(assets, for: file, lease: extra)
        #expect(main == nil)
        oldWindow.keep([.init(url: file) { events.append("old handoff") }])

        #expect(oldWindow.readableFolders == [original, assets])
        oldWindow.close()
        oldWindow.close()
        #expect(events == ["old document", "old assets", "old handoff"])
        #expect(oldWindow.readableFolders.isEmpty)
        #expect(newWindow.readableFolders == [original])
        newWindow.close()
        #expect(events == ["old document", "old assets", "old handoff", "new document"])
    }

    @Test("同じ追加フォルダへの許可を取り直すと、古いリースだけを解放する")
    func replacesOnlyTheLeaseForTheSameAdditionalFolder() throws {
        let access = DocumentFolderAccess()
        let file = URL(fileURLWithPath: "/surimono-test/document/sample.tex")
        let assets = URL(fileURLWithPath: "/surimono-test/assets", isDirectory: true)
        var closed: [Int] = []
        for index in [1, 2] {
            let lease = FolderAccess.Lease(url: assets) { closed.append(index) }
            let primary = try access.grant(assets, for: file, lease: lease)
            #expect(primary == nil)
        }
        #expect(closed == [1])
        #expect(access.readableFolders == [assets])
        access.close()
        #expect(closed == [1, 2])
    }
}
