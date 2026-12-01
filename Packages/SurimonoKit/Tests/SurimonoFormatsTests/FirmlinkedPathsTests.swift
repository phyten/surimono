import Foundation
import Testing

@testable import SurimonoFormats

@Suite("Data ボリュームの別表記")
struct FirmlinkedPathsTests {
    @Test("ファームリンクのフォルダーだけを、Data ボリューム経由の表記からふだんの表記にそろえる")
    func onlyFirmlinkedFoldersAreAliases() {
        #expect(FirmlinkedPaths.comparable("/System/Volumes/Data/Users/a/b") == "/Users/a/b")
        #expect(FirmlinkedPaths.comparable("/System/Volumes/Data/usr/local/x") == "/usr/local/x")
        #expect(FirmlinkedPaths.comparable("/System/Volumes/Data/usr/bin") == "/System/Volumes/Data/usr/bin")
        #expect(URL.lexicalPath("/System/Volumes/Data/usr") == "/System/Volumes/Data/usr")
        #expect(URL.lexicalPath("/System/Volumes/Data/usr") != URL.lexicalPath("/usr"))
    }

    @Test("Data ボリューム経由の許可したフォルダーの中に、ふだんの表記で開いたファイルがあると分かる")
    func insideAcrossSpellings() {
        #expect(FirmlinkedPaths.path("/Users/a/paper/x.png", isInside: "/System/Volumes/Data/Users/a/paper"))
        #expect(!FirmlinkedPaths.path("/usr/bin/x", isInside: "/System/Volumes/Data/usr"))
    }

    // SwiftPM's test sandbox may hide the Data volume's own spelling; the app's tests run the same check too.
    @Test(
        "Data ボリューム経由で書いたフォルダーからも、中のファイルを確かめて読める",
        .enabled(if: FileManager.default.fileExists(atPath: "/System/Volumes/Data/private/var")))
    func confinedReadsThroughDataSpelling() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        try manager.createDirectory(at: folder.appending(path: "images"), withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appending(path: "images/a.png")
        try Data([0x89, 0x50]).write(to: file)
        let dataRoot = URL(fileURLWithPath: "/System/Volumes/Data" + URL.lexicalPath(folder.path), isDirectory: true)
        try #require(manager.fileExists(atPath: dataRoot.path))
        #expect(ConfinedFile.isRegularFile(dataRoot.appending(path: "images/a.png"), withinAny: [dataRoot]))
        #expect(ConfinedFile.isRegularFile(file, withinAny: [dataRoot]))
        let root = try ConfinedFile.canonicalPath(dataRoot)
        #expect(try ConfinedFile.read(file, within: root) == Data([0x89, 0x50]))
    }
}
