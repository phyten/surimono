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

    @Test("Org の SETUPFILE と INCLUDE は、読まない理由で、書いたファイル名ごとに知らせる")
    func orgDirectives() {
        let text = """
            #+TITLE: 架空の記録
            #+SETUPFILE: assets/setup.org
            #+include: "assets/part.org" :lines "1-3"
            #+begin_src org
            #+INCLUDE: "assets/in-code.org"
            #+end_src
            本文。
            """
        let found = reasons(text, format: .org)
        #expect(found == ["assets/setup.org": .unsupported, "assets/part.org": .unsupported])
    }

    @Test("ほかの形式や、場所のない文書では何も知らせない")
    func otherFormats() {
        #expect(reasons("{{absent.md}}\n", format: .plainText).isEmpty)
        #expect(
            UnreadReferences.issues(
                format: .markdown, text: "{{absent.md}}\n", document: nil, exists: { _ in false },
                permits: { _ in true }
            ).isEmpty)
    }
}
