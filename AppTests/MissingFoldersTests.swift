import Foundation
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

/// The list of folders to allow for a LaTeX document whose images lie outside the folder it may read.
@MainActor
@Suite("許可するフォルダの一覧")
struct MissingFoldersTests {
    private struct Fixture {
        let model: DocumentViewModel
        let root: URL
        let suite: TestDefaultsSuite
    }

    /// Writes `files` under a fresh folder and opens `paper/latex/main.tex` without laying out real pages.
    private func open(_ files: [String: Data]) throws -> Fixture {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .resolvingSymlinksInPath()
        for (name, data) in files {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let file = root.appendingPathComponent("paper/latex/main.tex")
        let renderer = DocumentRenderer(
            isSandboxed: { false },
            paginateWithResult: { _ in
                WebPaginator.Result(document: try #require(PDFDocument(data: TestFixtures.pdf("Text"))))
            })
        let model = DocumentViewModel(
            data: try Data(contentsOf: file), fileURL: file, format: .latex,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root),
            renderer: renderer)
        return Fixture(model: model, root: root, suite: suite)
    }

    private func close(_ fixture: Fixture) {
        fixture.model.stop()
        try? FileManager.default.removeItem(at: fixture.root)
        fixture.suite.remove()
    }

    private func latex(_ body: String) -> Data {
        Data((#"\documentclass{article}\usepackage{graphicx}\begin{document}"# + body + #"\end{document}"#).utf8)
    }

    private func waitUntil(
        _ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), sourceLocation: sourceLocation)
    }

    @Test("フォルダを含まない名前の見つからない画像では、一覧も許可の入口も出さない", .timeLimit(.minutes(1)))
    func plainMissingImageOffersNothing() async throws {
        let fixture = try open(["paper/latex/main.tex": latex(#"\includegraphics{nothere.png}"#)])
        defer { close(fixture) }
        fixture.model.render()
        try await waitUntil { fixture.model.isUpToDate }
        #expect(fixture.model.missingFolders.isEmpty)
        #expect(!fixture.model.needsFolderAccess)
    }

    @Test("上のフォルダの画像は 1 行で勧め、許可すると読めて一覧と帯の入口が消える", .timeLimit(.minutes(1)))
    func grantClearsRowsAndNotice() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let fixture = try open([
            "paper/latex/main.tex": latex(#"\includegraphics{images/a.png}\includegraphics{figs/c.png}"#),
            "paper/images/a.png": png, "paper/figs/c.png": png,
        ])
        defer { close(fixture) }
        let model = fixture.model
        model.render()
        try await waitUntil { model.isUpToDate && !model.missingFolders.isEmpty }
        let paper = fixture.root.appendingPathComponent("paper", isDirectory: true)
        #expect(model.missingFolders.map(\.folder.lastPathComponent) == ["paper"])
        #expect(model.missingFolders.first?.files.count == 2)
        #expect(model.needsFolderAccess && model.showsFolderAccessOnBand)
        model.isMissingFoldersPresented = true

        try model.grantFolder(paper, covering: [], lease: FolderAccess.Lease(url: paper, release: {}))
        try await waitUntil { model.isUpToDate && model.missingFolders.isEmpty && model.printIssues.isEmpty }
        #expect(!model.needsFolderAccess && !model.showsFolderAccessOnBand)
        #expect(!model.isMissingFoldersPresented)
    }

    @Test("上のフォルダを許可してもない画像は、さらに上を勧めずに入口を消す", .timeLimit(.minutes(1)))
    func stopsAfterOneStep() async throws {
        let fixture = try open(["paper/latex/main.tex": latex(#"\includegraphics{images/gone.png}"#)])
        defer { close(fixture) }
        let model = fixture.model
        model.render()
        try await waitUntil { model.isUpToDate && !model.missingFolders.isEmpty }
        let paper = fixture.root.appendingPathComponent("paper", isDirectory: true)
        try model.grantFolder(paper, covering: [], lease: FolderAccess.Lease(url: paper, release: {}))
        try await waitUntil { model.isUpToDate && model.readableFolders.contains(paper) }
        #expect(model.missingFolders.isEmpty)
        #expect(!model.needsFolderAccess)
    }

    @Test("開発用に続けて許可した文書の外の 2 つのフォルダは、どちらも読める", .timeLimit(.minutes(1)))
    func debugGrantsStandTogether() throws {
        let fixture = try open(["paper/latex/main.tex": latex("Text")])
        defer { close(fixture) }
        let first = fixture.root.appendingPathComponent("shared/a", isDirectory: true)
        let second = fixture.root.appendingPathComponent("shared/b", isDirectory: true)
        for folder in [first, second] {
            try fixture.model.grantFolder(folder, covering: [], lease: FolderAccess.Lease(url: folder, release: {}))
        }
        #expect(fixture.model.readableFolders == [first, second])
    }
}
