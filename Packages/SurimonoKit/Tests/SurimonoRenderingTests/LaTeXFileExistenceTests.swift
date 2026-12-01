import Foundation
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

/// `\IfFileExists` answers from the same folders the reader may read, so a branch cannot tell what lies outside them.
@MainActor
struct LaTeXFileExistenceTests {
    private struct Folders {
        let root: URL
        let paper: URL
        let outside: URL

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            paper = root.appendingPathComponent("paper", isDirectory: true)
            outside = root.appendingPathComponent("outside", isDirectory: true)
            for folder in [paper, outside, paper.appendingPathComponent("images/folder.pdf", isDirectory: true)] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            try Data("%PDF-1.4\n".utf8).write(to: paper.appendingPathComponent("images/flow.pdf"))
            try Data("secret".utf8).write(to: outside.appendingPathComponent("secret.txt"))
            try FileManager.default.createSymbolicLink(
                at: paper.appendingPathComponent("link.txt"),
                withDestinationURL: outside.appendingPathComponent("secret.txt"))
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    private func branches(_ tests: [String], folders: Folders) throws -> String {
        let body = tests.enumerated().map { index, path in "\\IfFileExists{\(path)}{T\(index)}{F\(index)}" }
        let tex = "\\documentclass{article}\\begin{document}" + body.joined(separator: " ") + "\\end{document}"
        let source = DocumentSource(
            data: Data(tex.utf8), fileURL: folders.paper.appendingPathComponent("main.tex"), format: .latex)
        return try DocumentRenderer.latexFragment(
            source, composition: .document, textWidthPoints: nil, access: nil, onDenied: { _ in },
            imageExists: { FileManager.default.fileExists(atPath: $0.path) }
        ).body
    }

    @Test("許可したフォルダーの中の PDF は真、フォルダーの外・外を指すリンク・フォルダーは偽になる")
    func onlyRegularFilesInsideTheFolders() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let body = try branches(
            [
                "images/flow.pdf", "../outside/secret.txt", folders.outside.path + "/secret.txt", "link.txt",
                "images/folder.pdf",
            ],
            folders: folders)
        for expected in ["T0", "F1", "F2", "F3", "F4"] {
            #expect(body.contains(expected), "\(expected)")
        }
    }

    @Test("文書の表示に使う先読みと本文の変換は、IfFileExists で同じスタイルを選ぶ")
    func lookAheadAgreesWithTheBody() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try Data().write(to: folders.paper.appendingPathComponent("venue.flag"))
        let tex =
            #"\documentclass{article}\IfFileExists{venue.flag}{\usepackage[final]{acl}}{}\begin{document}Body\end{document}"#
        let source = DocumentSource(
            data: Data(tex.utf8), fileURL: folders.paper.appendingPathComponent("main.tex"), format: .latex)
        let lookAhead = DocumentRenderer().latexClassInfo(for: source)
        let body = try DocumentRenderer.latexFragment(
            source, composition: .document, textWidthPoints: nil, access: nil, onDenied: { _ in },
            imageExists: { _ in false }
        ).latexClass
        #expect(lookAhead.resolvedStyle?.family == .acl)
        #expect(body?.resolvedStyle?.family == .acl)
    }
}
