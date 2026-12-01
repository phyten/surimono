import Foundation
import SurimonoFormats
import Testing

/// The confined reads in the app itself, where the Data volume's spelling of a folder can be reached.
struct FirmlinkedReadTests {
    @Test("Data ボリューム経由で書いた許可のフォルダーからも、中のファイルを確かめて読める")
    func confinedReadsThroughDataSpelling() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            .resolvingSymlinksInPath()
        try manager.createDirectory(at: folder.appendingPathComponent("images"), withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent("images/a.png")
        try Data([0x89, 0x50]).write(to: file)
        let dataRoot = URL(fileURLWithPath: "/System/Volumes/Data" + URL.lexicalPath(folder.path), isDirectory: true)
        try #require(manager.fileExists(atPath: dataRoot.path))
        #expect(ConfinedFile.isRegularFile(dataRoot.appendingPathComponent("images/a.png"), withinAny: [dataRoot]))
        #expect(ConfinedFile.isRegularFile(file, withinAny: [dataRoot]))
        #expect(try ConfinedFile.read(file, within: ConfinedFile.canonicalPath(dataRoot)) == Data([0x89, 0x50]))
    }
}
