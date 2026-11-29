import Foundation
import SurimonoFormats
import Testing

@testable import SurimonoCore

struct UnreadReferencesTests {
    private let parent = URL(fileURLWithPath: "/Docs/notes/main.md")

    private func reasons(
        _ text: String, format: DocumentFormat = .markdown, existing: Set<String> = [],
        permits: @escaping (URL) -> Bool = { _ in true }
    ) -> [String: PrintIssue.ReferenceFailure] {
        let issues = UnreadReferences.issues(
            format: format, text: text, document: parent, exists: { existing.contains($0.path) }, permits: permits)
        #expect(issues.allSatisfy { $0.kind == .unreadReference })
        return Dictionary(uniqueKeysWithValues: issues.map { ($0.detail, $0.referenceFailure ?? .unsupported) })
    }

    @Test("Markdown の取り込みで、フォルダの外を指す参照は読まない理由で、ない参照は見つからない理由で知らせる")
    func markdownRefusedAndMissing() {
        let found = reasons(
            "# 目録\n\n{{../outside.md}}\n\n{{absent.md}}\n\n<<[chapter.md]\n\n/notes.txt\n",
            existing: ["/Docs/notes/chapter.md"])
        #expect(found == ["../outside.md": .outsideFolder, "absent.md": .missing, "notes.txt": .missing])
    }

    @Test("リンクを解決した実体がフォルダの外なら、許可の有無によらずフォルダの外として知らせ、内側なら知らせない")
    func markdownLinks() throws {
        let manager = FileManager.default
        let base = manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let folder = base.appending(path: "notes", directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: base) }
        let outside = base.appending(path: "outside.md")
        try Data("# 外\n".utf8).write(to: outside)
        try Data("# 内\n".utf8).write(to: folder.appending(path: "real.md"))
        try manager.createSymbolicLink(at: folder.appending(path: "away.md"), withDestinationURL: outside)
        try manager.createSymbolicLink(
            at: folder.appending(path: "near.md"), withDestinationURL: folder.appending(path: "real.md"))
        let document = folder.appending(path: "main.md")
        let text = "{{away.md}}\n\n{{near.md}}\n"
        let includes = try #require(MarkdownIncludes(markdown: text))
        for allowed in [true, false] {
            let issues = UnreadReferences.issues(
                format: .markdown, text: text, document: document,
                exists: { manager.fileExists(atPath: $0.path) }, permits: { _ in allowed })
            let found = issues.map { "\($0.detail)=\($0.referenceFailure?.rawValue ?? "-")" }
            #expect(found == (allowed ? ["away.md=outsideFolder"] : ["away.md=outsideFolder", "near.md=folderAccess"]))
        }
        // The binder leaves out the same file.
        #expect(includes.plan(parent: document).missing == ["away.md"])
    }

    @Test("フォルダの許可がないうちは、Markdown の取り込みを許可がない理由で知らせる")
    func markdownWithoutFolderAccess() {
        let found = reasons("{{chapter.md}}\n", existing: ["/Docs/notes/chapter.md"], permits: { _ in false })
        #expect(found == ["chapter.md": .folderAccess])
    }

    @Test("コードブロックの中の取り込みの記法と、取り込みのない文書は知らせない")
    func markdownCodeAndPlainDocuments() {
        #expect(reasons("```text\n{{absent.md}}\n<<[absent.md]\n```\n").isEmpty)
        #expect(reasons("# 本文だけ\n\n段落。\n").isEmpty)
    }

    @Test("ほかの形式や、場所のない文書では何も知らせない")
    func otherFormats() {
        #expect(reasons("{{absent.md}}\n", format: .plainText).isEmpty)
        #expect(reasons("#+INCLUDE: \"absent.org\"\n", format: .org).isEmpty)
        #expect(
            UnreadReferences.issues(
                format: .markdown, text: "{{absent.md}}\n", document: nil, exists: { _ in false },
                permits: { _ in true }
            ).isEmpty)
    }
}
