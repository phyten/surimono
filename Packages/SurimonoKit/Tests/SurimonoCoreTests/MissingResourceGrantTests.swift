import Foundation
import SurimonoFormats
import Testing

@testable import SurimonoCore

/// The folder the list offers is the one the reader then reads: allowing it finds the images.
struct MissingResourceGrantTests {
    private func write(_ files: [String: Data]) throws -> URL {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        for (name, data) in files {
            let url = root.appending(path: name)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        return root
    }

    private func convert(_ main: URL, granted: [URL]) throws -> HTMLFragment {
        LaTeXConverter.convert(
            try String(contentsOf: main, encoding: .utf8), documentURL: main,
            imageExists: { FileManager.default.fileExists(atPath: $0.path) },
            readFile: { try? Data(contentsOf: $0) }, grantedFolders: granted)
    }

    /// The issues the renderer makes of the reader's notes about images it found nowhere.
    private func issues(_ fragment: HTMLFragment) -> [PrintIssue] {
        fragment.unreadFiles.filter(\.isImage).map { file in
            var issue = PrintIssue(id: file.id, kind: .latex, detail: file.note)
            issue.unreadFile = file.id
            issue.referenceFailure = .missing
            issue.resourceURL = file.candidates.first
            issue.upwardNames = file.upwardNames
            return issue
        }
    }

    @Test("入れ子の入力と graphicspath の画像も、勧めたフォルダーを許可すると読めて行が消える")
    func offeredFolderResolvesNestedAndGraphicsPathImages() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let root = try write([
            "paper/latex/main.tex": Data(
                #"\documentclass{article}\graphicspath{{figures/}}\begin{document}\input{sections/chapter}\end{document}"#
                    .utf8),
            "paper/latex/sections/chapter.tex": Data(
                #"\includegraphics{plot.png}\includegraphics{images/fig.png}"#.utf8),
            "paper/figures/plot.png": png,
            "paper/images/fig.png": png,
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appending(path: "paper/latex/main.tex")
        let before = try convert(main, granted: [])
        let rows = MissingResourceFolders.rows(
            in: issues(before), documentURL: main, permitted: [], searchesUpward: true,
            home: URL(fileURLWithPath: "/nonexistent-home", isDirectory: true))
        let row = try #require(rows.first)
        #expect(rows.count == 1)
        #expect(row.folder.lastPathComponent == "paper")
        #expect(row.count == 2)
        let after = try convert(main, granted: [row.folder])
        #expect(issues(after).isEmpty)
        #expect(
            MissingResourceFolders.rows(
                in: issues(after), documentURL: main, permitted: [row.folder], searchesUpward: true
            ).isEmpty)
    }

    @Test("graphicspath の 2 つ目のフォルダーの画像は、1 つ目を許可しても行が残り、2 つ目で読める")
    func secondGraphicsPathFolderStaysOffered() throws {
        let root = try write([
            "paper/latex/main.tex": Data(
                #"\documentclass{article}\graphicspath{{figures/}{images/}}\begin{document}\includegraphics{plot.png}\end{document}"#
                    .utf8),
            "paper/figures/other.png": Data([0x89]),
            "paper/images/plot.png": Data([0x89, 0x50, 0x4E, 0x47]),
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appending(path: "paper/latex/main.tex")
        let figures = root.appending(path: "paper/figures", directoryHint: .isDirectory)
        let afterFigures = try convert(main, granted: [figures])
        let rows = MissingResourceFolders.rows(
            in: issues(afterFigures), documentURL: main, permitted: [figures], searchesUpward: true,
            home: URL(fileURLWithPath: "/nonexistent-home", isDirectory: true))
        let row = try #require(rows.first)
        #expect(row.folder.lastPathComponent == "images")
        #expect(issues(try convert(main, granted: [figures, row.folder])).isEmpty)
    }
}
