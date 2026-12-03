import Foundation
import Testing

@testable import Surimono

@MainActor
struct DocumentPDFExportTests {
    @Test("確定済みPDFを保存し、準備時と書き込み時のどちらの原本も上書きしない")
    func savesFrozenPDFAndProtectsBothOriginalSets() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("closed-original.pdf")
        let current = root.appendingPathComponent("later-original.pdf")
        let destination = root.appendingPathComponent("output.pdf")
        let firstData = TestFixtures.pdf("Closed original")
        let laterData = TestFixtures.pdf("Later original")
        try firstData.write(to: old)
        try laterData.write(to: current)
        let bytes = TestFixtures.pdf("Frozen output", pages: 2)
        let export = DocumentPDFExport()
        export.freeze(.reading(bytes), protecting: [old])
        let chosen = try #require(export.pending)

        for original in [old, current] {
            do {
                try export.write(chosen, to: original, alsoProtecting: [current])
                Issue.record("Attempted to overwrite a protected source without rejection")
            } catch let error as CocoaError {
                #expect(error.code == .fileWriteNoPermission)
            }
        }
        #expect(try Data(contentsOf: old) == firstData)
        #expect(try Data(contentsOf: current) == laterData)
        try export.write(chosen, to: destination, alsoProtecting: [current])
        #expect(try Data(contentsOf: destination) == bytes)
        export.clearSelection()
        #expect(export.pending == nil && export.protectedAtPreparation.isEmpty)
    }
}
