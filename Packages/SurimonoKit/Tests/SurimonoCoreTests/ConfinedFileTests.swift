import Foundation
import SurimonoCore
import Testing

struct ConfinedFileTests {
    private final class Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let inside: URL
        let outside: URL

        init() throws {
            inside = root.appendingPathComponent("inside")
            outside = root.appendingPathComponent("outside")
            try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            try Data("外".utf8).write(to: outside.appendingPathComponent("secret.md"))
        }

        func remove() { try? FileManager.default.removeItem(at: root) }
        var canonicalInside: String { (try? ConfinedFile.canonicalPath(inside)) ?? "" }
    }

    @Test("ルートの下のファイルを読む")
    func readsInside() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let file = fixture.inside.appendingPathComponent("a.md")
        try Data("中".utf8).write(to: file)
        #expect(try ConfinedFile.read(file, within: fixture.canonicalInside) == Data("中".utf8))
    }

    @Test("ルートの外を指すリンクは読まない")
    func refusesLink() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let link = fixture.inside.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: fixture.outside.appendingPathComponent("secret.md"))
        #expect(throws: (any Error).self) { try ConfinedFile.read(link, within: fixture.canonicalInside) }
    }

    @Test("途中のフォルダーがルートの外へのリンクなら読まない")
    func refusesLinkedFolder() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let folder = fixture.inside.appendingPathComponent("sub")
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: fixture.outside)
        #expect(throws: (any Error).self) {
            try ConfinedFile.read(folder.appendingPathComponent("secret.md"), within: fixture.canonicalInside)
        }
    }

    @Test("ルートの中を指すリンクは読む")
    func allowsInnerLink() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let file = fixture.inside.appendingPathComponent("a.md")
        try Data("中".utf8).write(to: file)
        let link = fixture.inside.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(try ConfinedFile.read(link, within: fixture.canonicalInside) == Data("中".utf8))
    }

    @Test("同じ名前で始まる隣のフォルダーはルートの下に数えない")
    func refusesSiblingWithSamePrefix() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let sibling = fixture.root.appendingPathComponent("inside-2")
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        let file = sibling.appendingPathComponent("a.md")
        try Data("隣".utf8).write(to: file)
        #expect(throws: (any Error).self) { try ConfinedFile.read(file, within: fixture.canonicalInside) }
    }

    @Test("確かめた後にリンクへ差し替えられても、確かめた記述子の中身を読む")
    func readsCheckedDescriptor() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let file = fixture.inside.appendingPathComponent("a.md")
        try Data("確かめた中身".utf8).write(to: file)
        let data = try ConfinedFile.read(file, within: fixture.canonicalInside) {
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createSymbolicLink(
                at: file, withDestinationURL: fixture.outside.appendingPathComponent("secret.md"))
        }
        #expect(data == Data("確かめた中身".utf8))
    }

    @Test("通常のファイルでないものは読まない")
    func refusesDirectory() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let folder = fixture.inside.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try ConfinedFile.read(folder, within: fixture.canonicalInside) }
    }

    @Test("上限を超えるファイルは読まない")
    func refusesLargeFile() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let file = fixture.inside.appendingPathComponent("a.md")
        try Data(repeating: 0x61, count: 11).write(to: file)
        #expect(throws: (any Error).self) {
            try ConfinedFile.read(file, within: fixture.canonicalInside, maximumSize: 10)
        }
    }

    @Test("開いたものがルートの下の通常ファイルのときだけ、読まずに真を返す")
    func regularFileWithoutReading() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let file = fixture.inside.appendingPathComponent("a.pdf")
        try Data("%PDF".utf8).write(to: file)
        try FileManager.default.createDirectory(
            at: fixture.inside.appendingPathComponent("folder"), withIntermediateDirectories: true)
        // A folder on the way that leads outside: what opens is judged, not the path as written.
        try FileManager.default.createSymbolicLink(
            at: fixture.inside.appendingPathComponent("way"), withDestinationURL: fixture.outside)
        let roots = [fixture.inside]
        #expect(ConfinedFile.isRegularFile(file, withinAny: roots))
        #expect(!ConfinedFile.isRegularFile(fixture.inside.appendingPathComponent("folder"), withinAny: roots))
        #expect(!ConfinedFile.isRegularFile(fixture.outside.appendingPathComponent("secret.md"), withinAny: roots))
        #expect(!ConfinedFile.isRegularFile(fixture.inside.appendingPathComponent("way/secret.md"), withinAny: roots))
        #expect(!ConfinedFile.isRegularFile(fixture.inside.appendingPathComponent("missing.pdf"), withinAny: roots))
        #expect(
            !ConfinedFile.isRegularFile(fixture.inside.appendingPathComponent("../outside/secret.md"), withinAny: roots)
        )
    }

    /// Set once a writer's blocking open of a FIFO returns, which happens only when something opens it to read.
    private final class Opened: @unchecked Sendable {
        // Every access goes through `lock`.
        private let lock = NSLock()
        private var stored = false
        var value: Bool { lock.withLock { stored } }
        func set() { lock.withLock { stored = true } }
    }

    @Test("ルートの外の候補は開かずに偽を返し、ルートの中の FIFO も開かない")
    func refusesOutsideWithoutOpening() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        for (folder, name) in [(fixture.outside, "pipe"), (fixture.inside, "pipe")] {
            let pipe = folder.appendingPathComponent(name)
            #expect(mkfifo(pipe.path, 0o600) == 0)
            // A writer's open waits until a reader opens the FIFO; if the check opened it, the writer would go on.
            let opened = Opened()
            let writer = Thread {
                let descriptor = Darwin.open(pipe.path, O_WRONLY)
                opened.set()
                if descriptor >= 0 { Darwin.close(descriptor) }
            }
            writer.start()
            Thread.sleep(forTimeInterval: 0.1)
            #expect(!ConfinedFile.isRegularFile(pipe, withinAny: [fixture.inside]))
            Thread.sleep(forTimeInterval: 0.3)
            #expect(!opened.value, "\(name) in \(folder.lastPathComponent) was opened")
            // Release the writer by opening the read end, and stop waiting for it after a few seconds either way.
            let reader = Darwin.open(pipe.path, O_RDONLY | O_NONBLOCK)
            let deadline = Date().addingTimeInterval(5)
            while !opened.value, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            if reader >= 0 { Darwin.close(reader) }
            #expect(opened.value, "the writer on \(name) did not finish")
        }
    }
}
