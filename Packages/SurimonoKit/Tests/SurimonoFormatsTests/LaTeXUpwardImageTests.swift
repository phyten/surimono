import Foundation
import Testing

@testable import SurimonoFormats

/// An image named from the top of an arXiv upload, read from a main file one folder down.
struct LaTeXUpwardImageTests {
    private let source = #"\documentclass{article}\begin{document}\includegraphics{images/fig.png}\end{document}"#

    private func convert(granted: [URL], in folder: URL) -> (body: String, asked: [URL]) {
        let asked = AskedFiles()
        let main = folder.appending(path: "paper/latex/main.tex")
        let fragment = LaTeXConverter.convert(
            source, documentURL: main,
            imageExists: {
                asked.add($0)
                return FileManager.default.fileExists(atPath: $0.path)
            }, grantedFolders: granted)
        return (fragment.body, asked.urls)
    }

    private func makeUpload() throws -> URL {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        try manager.createDirectory(at: folder.appending(path: "paper/latex"), withIntermediateDirectories: true)
        try manager.createDirectory(at: folder.appending(path: "paper/images"), withIntermediateDirectories: true)
        try Data("main".utf8).write(to: folder.appending(path: "paper/latex/main.tex"))
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: folder.appending(path: "paper/images/fig.png"))
        return folder
    }

    @Test("許可がなければ主ファイルのフォルダーより上を探さない")
    func noGrantLooksNowhereAbove() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = convert(granted: [], in: folder)
        let latex = folder.appending(path: "paper/latex").standardizedFileURL.path + "/"
        #expect(result.asked.allSatisfy { $0.standardizedFileURL.path.hasPrefix(latex) })
        #expect(!result.body.contains("../images/fig.png"))
    }

    @Test("上のフォルダーを許可すると、投稿の最上位から書いた画像を見つける")
    func grantedParentFindsImage() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = convert(granted: [folder.appending(path: "paper")], in: folder)
        #expect(result.body.contains(#"src="../images/fig.png""#))
    }

    @Test("画像のフォルダーだけを許可しても見つける")
    func grantedImageFolderFindsImage() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = convert(granted: [folder.appending(path: "paper/images")], in: folder)
        #expect(result.body.contains(#"src="../images/fig.png""#))
    }

    @Test("読めない画像の注記は、TeX が読むはずだった場所を画像として残す")
    func unreadImageKeepsItsExpectedPlace() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let main = folder.appending(path: "paper/latex/main.tex")
        let fragment = LaTeXConverter.convert(
            source, documentURL: main, imageExists: { FileManager.default.fileExists(atPath: $0.path) })
        let unread = try #require(fragment.unreadFiles.first)
        #expect(unread.isImage)
        #expect(unread.candidates == [folder.appending(path: "paper/latex/images/fig.png").lexicallyStandardized])
        #expect(fragment.body.contains("data-unread-file=\"\(unread.id)\""))
    }

    @Test("パスの . と .. は名前だけで解き、/private を残す")
    func lexicalStandardizing() {
        let url = URL(fileURLWithPath: "/private/tmp/paper/latex/./../images/a.png")
        #expect(url.lexicallyStandardized.path == "/private/tmp/paper/images/a.png")
    }

    @Test("/tmp と /private/tmp は同じ場所として比べる")
    func privateFolderSpellings() {
        #expect(URL(fileURLWithPath: "/tmp/paper/../a.png").lexicallyStandardized.path == "/private/tmp/a.png")
    }

    @Test("/tmp と書いた許可でも、/private/tmp の主ファイルの上を探す")
    func grantSpelledThroughTmp() {
        let candidates = LaTeXFileLookup.upwardCandidates(
            ["images/a.png"], mainFolder: URL(fileURLWithPath: "/private/tmp/demo/paper/latex", isDirectory: true),
            granted: [URL(fileURLWithPath: "/tmp/demo/paper", isDirectory: true)])
        #expect(candidates.map(\.url.path) == ["/tmp/demo/paper/images/a.png"])
    }

    @Test("許可したフォルダーの中のリンクが外を指していても、その先は探さない")
    func linkOutOfTheGrantIsNotFollowed() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = FileManager.default
        let outside = folder.appending(path: "outside")
        try manager.createDirectory(at: outside, withIntermediateDirectories: true)
        try manager.moveItem(at: folder.appending(path: "paper/images"), to: outside.appending(path: "images"))
        try manager.createSymbolicLink(
            at: folder.appending(path: "paper/images"), withDestinationURL: outside.appending(path: "images"))
        let result = convert(granted: [folder.appending(path: "paper")], in: folder)
        #expect(!result.body.contains("../images/fig.png"))
        #expect(!result.asked.contains { $0.path.hasSuffix("paper/images/fig.png") })
    }

    @Test("読めない画像の注記は、上で探す名前を graphicspath ごとに残す")
    func unreadImageKeepsItsUpwardNames() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fragment = LaTeXConverter.convert(
            #"\documentclass{article}\graphicspath{{figs/}}\begin{document}\includegraphics{plot.png}\end{document}"#,
            documentURL: folder.appending(path: "paper/latex/main.tex"),
            imageExists: { FileManager.default.fileExists(atPath: $0.path) })
        #expect(fragment.unreadFiles.first?.upwardNames == ["plot.png", "figs/plot.png"])
    }

    @Test("Data ボリューム経由で許可したフォルダーは、その表記のまま探す")
    func dataVolumeGrantIsSearchedAsSpelled() {
        let candidates = LaTeXFileLookup.upwardCandidates(
            ["images/a.png"], mainFolder: URL(fileURLWithPath: "/Users/x/paper/latex", isDirectory: true),
            granted: [URL(fileURLWithPath: "/System/Volumes/Data/Users/x/paper", isDirectory: true)])
        #expect(candidates.map(\.url.path) == ["/System/Volumes/Data/Users/x/paper/images/a.png"])
    }

    @Test(".. で上る名前は上で探さない")
    func climbingNamesAreNotSearchedUpward() {
        #expect(
            LaTeXFileLookup.upwardCandidates(
                ["../figs/plot.png", "./plot.png"],
                mainFolder: URL(fileURLWithPath: "/u/paper/latex", isDirectory: true),
                granted: [URL(fileURLWithPath: "/u", isDirectory: true)]
            ).map(\.url.path) == ["/u/paper/plot.png", "/u/plot.png"])
    }

    @Test("注記に残す上の名前は、.. で上る名前と ./ を除く")
    func unreadImageUpwardNamesSkipClimbing() throws {
        let folder = try makeUpload()
        defer { try? FileManager.default.removeItem(at: folder) }
        let fragment = LaTeXConverter.convert(
            #"\documentclass{article}\graphicspath{{../figs/}{./pics/}}\begin{document}\includegraphics{plot.png}\end{document}"#,
            documentURL: folder.appending(path: "paper/latex/main.tex"),
            imageExists: { FileManager.default.fileExists(atPath: $0.path) })
        #expect(fragment.unreadFiles.first?.upwardNames == ["plot.png", "pics/plot.png"])
    }

    @Test("/tmp/.. はディスクと同じく /private")
    func aliasBeforeDots() {
        #expect(URL.lexicalPath("/tmp/..") == "/private")
    }

    @Test("Data ボリューム経由の表記もふだんの表記にそろえる")
    func dataVolumeSpelling() {
        #expect(URL.lexicalPath("/System/Volumes/Data/Users/a/./b/../c") == "/Users/a/c")
        #expect(URL.lexicalPath("/var/folders/x") == "/private/var/folders/x")
    }

    @Test("上の候補は許可したフォルダーの中だけで、近い順")
    func upwardCandidatesStayInsideGrants() {
        let main = URL(fileURLWithPath: "/u/paper/latex", isDirectory: true)
        let candidates = LaTeXFileLookup.upwardCandidates(
            ["images/a.png", "../../../outside.png"], mainFolder: main,
            granted: [URL(fileURLWithPath: "/u", isDirectory: true)])
        #expect(candidates.map(\.url.path) == ["/u/paper/images/a.png", "/u/images/a.png"])
    }

    @Test("許可がなければ上の候補を作らない")
    func upwardCandidatesNeedAGrant() {
        let main = URL(fileURLWithPath: "/u/paper/latex", isDirectory: true)
        #expect(LaTeXFileLookup.upwardCandidates(["images/a.png"], mainFolder: main, granted: []).isEmpty)
    }
}
