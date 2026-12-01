import Foundation
import Testing

@testable import SurimonoCore

@Suite("読めなかったファイルのために許可を勧めるフォルダー")
struct MissingResourceFoldersTests {
    private let document = URL(fileURLWithPath: "/work/shots/paper/latex/main.tex")
    private let home = URL(fileURLWithPath: "/Users/someone", isDirectory: true)

    private func image(_ path: String, _ failure: PrintIssue.ImageFailure) -> PrintIssue {
        var issue = PrintIssue(id: path, kind: .image, detail: "", imageFailure: failure)
        issue.resourceURL = URL(fileURLWithPath: path)
        return issue
    }

    /// A LaTeX note about an image it found nowhere, named `name` from the document's folder.
    private func unfound(_ name: String, from folder: String = "/work/shots/paper/latex") -> PrintIssue {
        var issue = PrintIssue(id: name, kind: .latex, detail: "")
        issue.referenceFailure = .missing
        issue.resourceURL = URL(fileURLWithPath: folder + "/" + name)
        issue.upwardNames = [name]
        return issue
    }

    private func rows(_ issues: [PrintIssue], permitted: [URL] = [], searchesUpward: Bool = true)
        -> [MissingResourceFolder]
    {
        MissingResourceFolders.rows(
            in: issues, documentURL: document, permitted: permitted, searchesUpward: searchesUpward, home: home)
    }

    @Test("共通の親を持つ外のフォルダーは、その最も深い親の 1 行にまとめる")
    func sharedParentIsOneRow() {
        let result = rows([
            image("/work/shots/paper/images/a.png", .folderAccess),
            image("/work/shots/paper/images/sub/b.png", .folderAccess),
            image("/work/shots/paper/figs/c.png", .folderAccess),
        ])
        #expect(result.map(\.folder.path) == ["/work/shots/paper"])
        #expect(result.first?.files.count == 3)
    }

    @Test("同じフォルダーのファイルは、そのフォルダーの 1 行")
    func sameFolderIsItsOwnRow() {
        let result = rows([
            image("/work/shots/paper/images/a.png", .folderAccess),
            image("/work/shots/paper/images/b.png", .folderAccess),
        ])
        #expect(result.map(\.folder.path) == ["/work/shots/paper/images"])
    }

    @Test("共通の親がホームより広くなるフォルダーは別の行にする")
    func farFoldersStaySeparate() {
        let result = rows([
            image("/work/shots/paper/images/a.png", .folderAccess),
            image("/Users/someone/far/c.png", .folderAccess),
        ])
        #expect(result.map(\.folder.path) == ["/work/shots/paper/images", "/Users/someone/far"])
    }

    @Test("ホームの直下の 2 つのフォルダーはホームにまとめない")
    func neverOffersHome() {
        let result = rows([
            image("/Users/someone/one/a.png", .folderAccess),
            image("/Users/someone/two/b.png", .folderAccess),
        ])
        #expect(result.map(\.folder.path) == ["/Users/someone/one", "/Users/someone/two"])
    }

    @Test("文書の中で見つからない画像は、上を探せる形式なら読めるフォルダーの 1 つ上に置く")
    func missingImageIsPlacedAboveTheReadableFolder() {
        let result = rows([unfound("images/a.png"), unfound("figs/c.png")])
        #expect(result.map(\.folder.path) == ["/work/shots/paper"])
        #expect(
            result.first?.files.map(\.path) == ["/work/shots/paper/images/a.png", "/work/shots/paper/figs/c.png"])
    }

    @Test("LaTeX の読めない画像の注記も、見つからない画像として数える")
    func readerNoteAboutAnImage() {
        let issue = unfound("images/a.png")
        #expect(rows([issue]).map(\.folder.path) == ["/work/shots/paper/images"])
    }

    @Test("上を探さない形式の見つからない画像は勧めない")
    func missingImageWithoutUpwardSearchIsLeftOut() {
        #expect(rows([unfound("images/a.png")], searchesUpward: false).isEmpty)
    }

    @Test("文書より上のフォルダーを許可してもまだ見つからない画像は、さらに上を勧めない")
    func missingImageStopsAfterOneStep() {
        let result = rows(
            [unfound("images/a.png")], permitted: [URL(fileURLWithPath: "/work/shots/paper", isDirectory: true)])
        #expect(result.isEmpty)
    }

    @Test("graphicspath の各フォルダーを勧め、1 つを許可しても残りは勧め続ける")
    func everyGraphicsPathFolderIsOffered() {
        var issue = unfound("plot.png")
        issue.upwardNames = ["plot.png", "figures/plot.png", "images/plot.png"]
        let all = rows([issue])
        #expect(all.map(\.folder.path) == ["/work/shots/paper"])
        #expect(all.first?.count == 1)
        let rest = rows([issue], permitted: [URL(fileURLWithPath: "/work/shots/paper/figures", isDirectory: true)])
        #expect(rest.map(\.folder.path) == ["/work/shots/paper/images"])
    }

    @Test("フォルダーを含まない名前の見つからない画像は勧めない")
    func plainMissingImageIsLeftOut() {
        #expect(rows([unfound("nothere.png")]).isEmpty)
    }

    @Test("入れ子の入力から名指した画像も、主ファイルから探す場所を勧める")
    func nestedInputUsesTheMainFolder() {
        var issue = unfound("images/fig.png", from: "/work/shots/paper/latex/sections")
        issue.upwardNames = ["images/fig.png"]
        #expect(rows([issue]).map(\.folder.path) == ["/work/shots/paper/images"])
    }

    @Test("読めるフォルダーの中のファイルは勧めない")
    func insideReadableFoldersIsLeftOut() {
        let result = rows(
            [image("/work/shots/paper/images/a.png", .folderAccess)],
            permitted: [URL(fileURLWithPath: "/work/shots/paper/images", isDirectory: true)])
        #expect(result.isEmpty)
    }

    @Test("許可で読めたファイルが消えると、残りだけの行になり、なくなれば空になる")
    func rowsFollowWhatIsLeft() {
        let all = [
            image("/work/shots/paper/images/a.png", .folderAccess),
            image("/work/shots/paper/images/b.png", .folderAccess),
            image("/Users/someone/far/c.png", .folderAccess),
        ]
        #expect(rows(all).count == 2)
        #expect(rows(Array(all.suffix(1))).map(\.folder.path) == ["/Users/someone/far"])
        #expect(rows([]).isEmpty)
    }

    @Test("同じファイルを 2 度名指ししても 1 件")
    func duplicatesCountOnce() {
        let issue = image("/work/shots/paper/images/a.png", .folderAccess)
        #expect(rows([issue, issue]).first?.files.count == 1)
    }

    @Test("文書のフォルダーの外の文献データも、その場所で数える")
    func outsideTextFile() {
        var issue = PrintIssue(id: "bib", kind: .bibliography, detail: "")
        issue.outsideFile = "../refs.bib"
        issue.outsideURL = URL(fileURLWithPath: "/work/shots/paper/refs.bib")
        #expect(rows([issue]).map(\.folder.path) == ["/work/shots/paper"])
    }

    @Test("ルート直下・ボリューム・ホームとその親は広すぎる")
    func tooBroad() {
        for path in [
            "/", "/Users", "/Volumes", "/Volumes/Disk", "/Users/someone", "/private", "/private/var", "/var",
            "/System/Volumes/Data", "/System/Volumes/Data/Users", "/System/Volumes/Data/Users/someone",
            "/System/Volumes/Preboot",
        ] {
            #expect(MissingResourceFolders.isTooBroad(URL(fileURLWithPath: path), home: home), "\(path)")
        }
        #expect(!MissingResourceFolders.isTooBroad(URL(fileURLWithPath: "/Users/someone/paper"), home: home))
        #expect(!MissingResourceFolders.isTooBroad(URL(fileURLWithPath: "/Volumes/Disk/paper"), home: home))
        #expect(
            !MissingResourceFolders.isTooBroad(
                URL(fileURLWithPath: "/System/Volumes/Data/Users/someone/paper"), home: home))
    }
}
