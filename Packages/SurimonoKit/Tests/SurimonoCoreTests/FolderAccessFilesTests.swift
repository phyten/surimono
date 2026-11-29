import Foundation
import Testing

@testable import SurimonoCore

@Suite("フォルダの許可を求めるファイルの名前")
struct FolderAccessFilesTests {
    private func refused(_ id: String, _ path: String) -> PrintIssue {
        var issue = PrintIssue(id: id, kind: .bibliography, detail: "")
        issue.outsideFile = "../" + (path as NSString).lastPathComponent
        issue.outsideURL = URL(fileURLWithPath: path)
        return issue
    }

    @Test("同じファイルを2か所で参照しても1件と数え、ファイル名だけを返す")
    func sameFileTwice() {
        let issues = [refused("a", "/tmp/notes/refs.bib"), refused("b", "/tmp/notes/refs.bib")]
        #expect(FolderAccessFiles.single(in: issues, isBinder: false) == "refs.bib")
    }

    @Test("別のファイルが2つあれば、名前を返さない")
    func twoFiles() {
        let issues = [refused("a", "/tmp/notes/refs.bib"), refused("b", "/tmp/notes/figure.png")]
        #expect(FolderAccessFiles.single(in: issues, isBinder: false) == nil)
    }

    @Test("合本では、別の子が同じ名前を参照していれば別件と数えて名前を返さない")
    func binderChildren() {
        let issues = [refused("x:0:a", "/tmp/notes/refs.bib"), refused("y:0:a", "/tmp/notes/refs.bib")]
        #expect(FolderAccessFiles.single(in: issues, isBinder: true) == nil)
        #expect(FolderAccessFiles.single(in: [issues[0]], isBinder: true) == "refs.bib")
    }

    @Test("ファイルの分からない画像の拒否があれば、件数が分からないので名前を返さない")
    func unnamedImage() {
        let image = PrintIssue(id: "i", kind: .image, detail: "", imageFailure: .folderAccess)
        #expect(FolderAccessFiles.single(in: [refused("a", "/tmp/refs.bib"), image], isBinder: false) == nil)
        #expect(FolderAccessFiles.single(in: [], isBinder: false) == nil)
    }

    @Test("長い名前は中ほどを省き、始めと拡張子を残す")
    func longName() throws {
        let name = String(repeating: "a", count: 30) + "-" + String(repeating: "b", count: 30) + ".bib"
        let shown = try #require(FolderAccessFiles.single(in: [refused("a", "/tmp/" + name)], isBinder: false))
        #expect(shown.count == 40)
        #expect(shown.hasPrefix("aaaa") && shown.hasSuffix("bbb.bib") && shown.contains("…"))
    }
}
