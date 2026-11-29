import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct UnreadReferenceIssueTests {
    private let settings = RenderSettings(
        layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
        preset: HTMLCleanupPreset(id: "none", name: "None"))

    private func project(_ files: [String: String], run: (URL) async throws -> Void) async throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        for (name, text) in files { try Data(text.utf8).write(to: folder.appending(path: name)) }
        try await run(folder)
    }

    private func renderer(sandboxed: Bool, html: @escaping (String) -> Void = { _ in }) -> DocumentRenderer {
        DocumentRenderer(
            isSandboxed: { sandboxed },
            paginateWithResult: { request in
                switch request.source {
                case .sandboxed(let body, _, _): html(body ?? "")
                case .html(let body, _): html(body)
                default: break
                }
                return WebPaginator.Result(document: try RenderingFixtures.pdf(count: 1))
            })
    }

    private func reasons(_ issues: [PrintIssue]) -> [String: PrintIssue.ReferenceFailure] {
        Dictionary(
            uniqueKeysWithValues: issues.filter { $0.kind == .unreadReference }.compactMap { issue in
                issue.referenceFailure.map { (issue.detail, $0) }
            })
    }

    @Test("Markdown の読めなかった取り込みと文献ファイルを、理由とともに印刷前の確認に出し、紙は原文のまま")
    func markdownReferences() async throws {
        let text = "---\nbibliography: absent.bib\n---\n# 目録\n\n{{../outside.md}}\n\n{{absent.md}}\n\n{{chapter.md}}\n"
        try await project(["main.md": text, "chapter.md": "# 章\n"]) { folder in
            var html = ""
            let source = DocumentSource(
                data: Data(text.utf8), fileURL: folder.appending(path: "main.md"), format: .markdown)
            let result = try await renderer(sandboxed: false, html: { html = $0 }).prepare(source, settings: settings)
            #expect(reasons(result.issues) == ["absent.md": .missing, "../outside.md": .outsideFolder])
            let bibliography = try #require(result.issues.first { $0.kind == .bibliography })
            #expect(bibliography.referenceFailure == .missing)
            #expect(html.contains("{{absent.md}}") && html.contains("{{../outside.md}}"))
        }
    }

    @Test("フォルダの許可がないうちは、取り込みと文献ファイルを許可がない理由で出し、許可を求める")
    func markdownWithoutFolderAccess() async throws {
        let text = "---\nbibliography: refs.bib\n---\n# 目録\n\n{{chapter.md}}\n"
        try await project(["main.md": text, "chapter.md": "# 章\n", "refs.bib": "@book{a, title={T}}"]) { folder in
            let source = DocumentSource(
                data: Data(text.utf8), fileURL: folder.appending(path: "main.md"), format: .markdown)
            let result = try await renderer(sandboxed: true).prepare(source, settings: settings)
            #expect(reasons(result.issues) == ["chapter.md": .folderAccess])
            #expect(result.issues.first { $0.kind == .bibliography }?.referenceFailure == .folderAccess)
            #expect(result.requiredFolderAccess?.path == folder.path)
        }
    }

    @Test("Org の SETUPFILE と INCLUDE は、読まない理由で印刷前の確認に出す")
    func orgDirectives() async throws {
        let text = "#+SETUPFILE: setup.org\n#+INCLUDE: \"part.org\"\n* 見出し\n本文。\n"
        try await project(["main.org": text, "part.org": "* 部\n"]) { folder in
            let source = DocumentSource(
                data: Data(text.utf8), fileURL: folder.appending(path: "main.org"), format: .org)
            let result = try await renderer(sandboxed: false).prepare(source, settings: settings)
            #expect(reasons(result.issues) == ["setup.org": .unsupported, "part.org": .unsupported])
        }
    }
}
