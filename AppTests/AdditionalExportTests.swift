import AppKit
import Darwin
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct AdditionalExportTests {
    @Test("原本のない文書の共有先が二度求めても同じ読むためのPDFを渡し、文書を閉じると一時ファイルを片付ける")
    func shareReadingFile() async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = DocumentViewModel(
            data: TestFixtures.pdf("Example", pages: 2), fileURL: nil, format: .pdf,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        for _ in 0..<200 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        let share = try #require(model.makeReadingShare())
        model.readingShare = share
        var results: [Result<URL, Error>] = []
        share.load(Progress(totalUnitCount: 1)) { results.append($0) }
        share.load(Progress(totalUnitCount: 1)) { results.append($0) }
        let deadline = ContinuousClock.now + .seconds(5)
        while results.count < 2 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(results.count == 2)
        let first = try results[0].get()
        #expect(try results[1].get() == first)
        #expect(PDFDocument(url: first)?.pageCount == 2)
        model.stop()
        #expect(!FileManager.default.fileExists(atPath: first.path))
    }

    @Test("共有用PDFの要求を片方だけ取り消しても、もう片方に同じ生成処理からPDFが届く")
    func cancelOneShareRequest() async throws {
        let bytes = TestFixtures.pdf("Remaining request")
        var resume: CheckedContinuation<Void, Never>?
        var starts = 0
        let share = ReadingPDFShare(name: "Remaining.pdf", protectedURLs: []) {
            starts += 1
            await withCheckedContinuation { resume = $0 }
            try Task.checkCancellation()
            return bytes
        }
        defer {
            share.cancel()
            resume?.resume()
        }
        let first = Progress(totalUnitCount: 1)
        let second = Progress(totalUnitCount: 1)
        var cancelled: [Result<URL, Error>] = []
        var remaining: [Result<URL, Error>] = []
        share.load(first) { cancelled.append($0) }
        share.load(second) { remaining.append($0) }
        try await ShortcutMenuBaselineTests.waitForMenu { resume != nil }
        first.cancel()
        try await ShortcutMenuBaselineTests.waitForMenu { !cancelled.isEmpty }
        #expect(remaining.isEmpty)
        resume?.resume()
        resume = nil
        try await ShortcutMenuBaselineTests.waitForMenu { !remaining.isEmpty }
        #expect(starts == 1)
        try #require(cancelled.count == 1 && remaining.count == 1)
        #expect(throws: CancellationError.self) { try cancelled[0].get() }
        let file = try remaining[0].get()
        #expect(try Data(contentsOf: file) == bytes)
        #expect(second.completedUnitCount == 1)
        share.cancel()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("遅延共有中に別の文書が開閉しても、元の窓のPDFを返す", arguments: [true, false])
    func lateShareIgnoresChangesInOtherWindows(otherRemainsOpen: Bool) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let firstURL = root.appendingPathComponent("First.pdf")
        let original = TestFixtures.pdf("First window", pages: 2)
        try original.write(to: firstURL)
        let secondURL = root.appendingPathComponent("Other.pdf")
        try TestFixtures.pdf("Another window").write(to: secondURL)
        let model = DocumentViewModel(
            data: original, fileURL: firstURL, format: .pdf,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        try await ShortcutMenuBaselineTests.waitForMenu { model.canExportReadingPDF }

        let other = NSDocument()
        other.fileURL = secondURL
        let registry = NSDocumentController.shared
        if !otherRemainsOpen { registry.addDocument(other) }
        defer { if registry.documents.contains(other) { registry.removeDocument(other) } }
        let share = try #require(model.makeReadingShare())
        model.readingShare = share
        if otherRemainsOpen { registry.addDocument(other) } else { registry.removeDocument(other) }
        #expect(model.protectedSourceURLs.contains(secondURL) == otherRemainsOpen)
        let output = await withCheckedContinuation { continuation in
            share.load(Progress(totalUnitCount: 1)) { continuation.resume(returning: $0) }
        }
        #expect(PDFDocument(url: try output.get())?.pageCount == 2)
    }

    @Test("PDF準備から保存までに開閉した別窓の原本は、別名であっても上書きしない", arguments: [true, false])
    func readingPDFProtectsSourceThatClosesAroundPreparation(openAtStart: Bool) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let protecting = root.appendingPathComponent("Original.pdf")
        let destination = root.appendingPathComponent("Alternate.pdf")
        let original = TestFixtures.pdf("Other window")
        try original.write(to: protecting)
        try fm.linkItem(at: protecting, to: destination)
        let output = TestFixtures.pdf("Prepared output", pages: 2)
        let model = DocumentViewModel(
            data: output, fileURL: nil, format: .pdf,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        try await ShortcutMenuBaselineTests.waitForMenu { model.canExportReadingPDF }
        let other = NSDocument()
        other.fileURL = protecting
        let registry = NSDocumentController.shared
        if openAtStart { registry.addDocument(other) }
        defer { if registry.documents.contains(other) { registry.removeDocument(other) } }
        let didPrepare = await model.beginReadingPDFExport { _, _ in
            await Task.yield()
            if openAtStart { registry.removeDocument(other) } else { registry.addDocument(other) }
            return output
        }
        try #require(didPrepare)
        if !openAtStart { registry.removeDocument(other) }
        #expect(!model.protectedSourceURLs.contains(protecting))
        model.completePDFExport(to: destination)
        #expect(model.outputError != nil)
        #expect(try Data(contentsOf: destination) == original)
        #expect(try Data(contentsOf: protecting) == original)
    }

    @Test("遅れて共有用PDFを求められても、閉じた文書のモデルを保持せずデータを渡さない")
    func lateShareRequestAfterClose() async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        weak var released: DocumentViewModel?
        let share: ReadingPDFShare
        do {
            let model = DocumentViewModel(
                data: TestFixtures.pdf("Late request"), fileURL: nil, format: .pdf,
                preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
            defer { model.stop() }
            model.render()
            try await ShortcutMenuBaselineTests.waitForMenu { model.canExportReadingPDF }
            share = try #require(model.makeReadingShare())
            released = model
        }
        try await ShortcutMenuBaselineTests.waitForMenu { released == nil }
        // Keep the actual producer alive as a delayed service would, without opening a picker.
        let result = await withCheckedContinuation { continuation in
            share.load(Progress(totalUnitCount: 1)) { continuation.resume(returning: $0) }
        }
        #expect(throws: CancellationError.self) { try result.get() }
    }

    @Test("共有の取り消しと文書終了は生成中の作業を取り消し、それぞれの要求へ一度だけ答える", arguments: [true, false])
    func cancelSharing(stoppingDocument: Bool) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .plainText,
            preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: root))
        var started = false
        var cancelled = false
        let share = ReadingPDFShare(name: "Cancel.pdf", protectedURLs: []) {
            started = true
            defer { cancelled = Task.isCancelled }
            try await Task.sleep(for: .seconds(30))
            return Data()
        }
        model.readingShare = share
        let progress = Progress(totalUnitCount: 1)
        var results: [Result<URL, Error>] = []
        share.load(progress) { results.append($0) }
        let deadline = ContinuousClock.now + .seconds(5)
        while !started && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(started)
        if stoppingDocument { model.stop() } else { progress.cancel() }
        while !cancelled && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(cancelled)
        model.stop()
        try #require(results.count == 1)
        #expect(throws: CancellationError.self) { try results[0].get() }
    }

    @Test("数式のコピーは展開前の原文だけをテキストとして渡す")
    func formulaSource() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .markdown,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        let board = NSPasteboard(name: .init("SurimonoTests.formula.\(UUID())"))
        defer { board.releaseGlobally() }
        let source = #"\begin{align}\葉 &= 2\end{align}"#
        let formula = RenderedDiagram(number: 1, pageIndex: 0, rect: .zero, svg: "<svg/>", formulaSource: source)
        model.exportDiagram(formula, action: .copySource, pasteboard: board)
        #expect(board.pasteboardItems?.map(\.types) == [[.string]])
        #expect(board.string(forType: .string) == source)
    }

    @Test("PNGの出力先は新規の連番フォルダで既存ファイルを上書きしない")
    func folders() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try await ExportFiles.publishPNGFolder(
            in: root, name: "Sample", canPublish: { _ in true }, populate: { _ in })
        let second = try await ExportFiles.publishPNGFolder(
            in: root, name: "Sample", canPublish: { _ in true }, populate: { _ in })
        #expect(first.lastPathComponent == "Sample")
        #expect(second.lastPathComponent == "Sample 2")
        #expect(ExportFiles.pageName("Sample", index: 0, count: 120) == "Sample-001.png")
        #expect(ExportFiles.pageName("Sample", index: 0, count: 2) == "Sample-01.png")
    }

    @Test("PNGの完成フォルダと各ページの権限は従来の書き出しと同じ")
    func readingImagesPreservePermissions() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        let legacy = root.appendingPathComponent("Legacy")
        #expect(Darwin.mkdir(legacy.path, 0o700) == 0)
        let data = TestFixtures.png(red: 0.5)
        let page = "Page-01.png"
        try data.write(to: legacy.appendingPathComponent(page), options: .withoutOverwriting)
        let published = try await ExportFiles.publishPNGFolder(
            in: root, name: "New", canPublish: { _ in true },
            populate: { write in try write(page, data) })
        func permissions(_ url: URL) throws -> NSNumber {
            try #require(fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)
        }
        #expect(try permissions(published) == permissions(legacy))
        #expect(
            try permissions(published.appendingPathComponent(page)) == permissions(legacy.appendingPathComponent(page)))
    }

    @Test("PNGは読むページを新しいフォルダへ書き出し元ファイルを保護する", .timeLimit(.minutes(1)))
    func readingImages() async throws {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let original = TestFixtures.pdf("Example", pages: 2)
        let source = root.appendingPathComponent("Example.pdf")
        try original.write(to: source)
        let model = DocumentViewModel(
            data: original, fileURL: source, format: .pdf,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        for _ in 0..<200 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await model.performReadingExport(.png, destination: root, dpi: 72))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Example/Example-01.png").path))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Example/Example-02.png").path))
        #expect(!(await model.performReadingExport(.png, destination: source, dpi: 72)))
        #expect(try Data(contentsOf: source) == original)
        #expect(!model.isExporting)
    }

    @Test("PNG出力中の監視は同じ原稿なら続け、原稿が変わったら公開しない", .timeLimit(.minutes(1)), arguments: [false, true])
    func pngWaitsForSourceComparison(changed: Bool) async throws {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let original = TestFixtures.pdf("Example", pages: 1)
        let source = root.appendingPathComponent("Example.pdf")
        try original.write(to: source)
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.reloadsChangedFiles = true
        let model = DocumentViewModel(
            data: original, fileURL: source, format: .pdf, preferences: preferences, library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        for _ in 0..<200 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.canExportReadingPDF)
        let (reads, started) = AsyncStream<Void>.makeStream()
        let (results, release) = AsyncStream<Data>.makeStream()
        defer { release.finish() }
        model.readReloadData = { _, _ in
            started.yield(())
            for await bytes in results { return bytes }
            throw CancellationError()
        }
        let destination = root.appendingPathComponent("Example/Example-01.png")
        let job = Task {
            await model.performReadingExport(.png, destination: root, dpi: 72) { _, _, _ in
                model.handleFileEvent(.check)
                var read = reads.makeAsyncIterator()
                _ = await read.next()
                return TestFixtures.png(red: 0.5)
            }
        }
        for _ in 0..<200 where !model.isCheckingSourceForOutput { try await Task.sleep(for: .milliseconds(10)) }
        try #require(model.isCheckingSourceForOutput)
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        let readback = changed ? TestFixtures.pdf("Other", pages: 1) : original
        release.yield(readback)
        if changed { release.yield(readback) }
        release.finish()
        #expect(await job.value == !changed, "output error: \(model.outputError ?? "none")")
        #expect(FileManager.default.fileExists(atPath: destination.path) == !changed)
        #expect(try Data(contentsOf: source) == original)
    }

    @Test("読み直しで旧PNGの出力枠を直ちに解放し、後から戻っても次のPDFを消さない", .timeLimit(.minutes(1)))
    func reloadReleasesObsoletePNG() async throws {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let original = TestFixtures.pdf("Example", pages: 1)
        let source = root.appendingPathComponent("Example.pdf")
        try original.write(to: source)
        let model = DocumentViewModel(
            data: original, fileURL: source, format: .pdf,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        for _ in 0..<200 where model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        try #require(model.canExportReadingPDF)
        let (starts, signal) = AsyncStream<Void>.makeStream()
        let (responses, release) = AsyncStream<Data>.makeStream()
        defer { release.finish() }
        let old = Task {
            await model.performReadingExport(.png, destination: root, dpi: 72) { _, _, _ in
                signal.yield(())
                for await png in responses { return png }
                throw CancellationError()
            }
        }
        var start = starts.makeAsyncIterator()
        _ = await start.next()
        #expect(model.isExporting)
        model.reload()
        #expect(!model.isExporting && model.canRequestSheetOutput)
        while model.isRendering || model.isCheckingSourceForOutput { await Task.yield() }
        let new = TestFixtures.pdf("Next PDF", pages: 1)
        try #require(await model.beginReadingPDFExport { _, _ in new })
        release.yield(TestFixtures.png(red: 0.5))
        #expect(!(await old.value))
        #expect(model.isExporting)
        let destination = root.appendingPathComponent("Next.pdf")
        model.completePDFExport(to: destination)
        #expect(try Data(contentsOf: destination) == new)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Example").path))
    }

    @Test(
        "PNGの途中で競合したフォルダの中身は、成功・失敗・取消のどれでも残る",
        .timeLimit(.minutes(1)), arguments: PNGExit.allCases)
    func stagedImages(_ outcome: PNGExit) async throws {
        let fm = FileManager.default
        let suite = TestDefaultsSuite()
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer {
            suite.remove()
            try? fm.removeItem(at: root)
        }
        let output = root.appendingPathComponent("Example", isDirectory: true)
        let userFile = output.appendingPathComponent("Notes.txt")
        let notes = Data("Keep these notes".utf8)
        let original = TestFixtures.pdf("Example", pages: 2)
        let source = root.appendingPathComponent("Example.pdf")
        try original.write(to: source)
        let model = DocumentViewModel(
            data: original, fileURL: source, format: .pdf,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        while model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        let png = TestFixtures.png(red: 0.5)
        var visited = [Int]()
        let task = Task {
            await model.performReadingExport(.png, destination: root, dpi: 72) { _, index, _ in
                visited.append(index)
                #expect(!fm.fileExists(atPath: output.path))
                if index == 1 {
                    try fm.createDirectory(at: output, withIntermediateDirectories: false)
                    try notes.write(to: userFile)
                    if outcome == .fail { throw CocoaError(.fileWriteUnknown) }
                    if outcome == .cancel { withUnsafeCurrentTask { $0?.cancel() } }
                }
                return png
            }
        }
        #expect(await task.value == (outcome == .success))
        #expect(visited == [0, 1])
        let remaining = try fm.contentsOfDirectory(atPath: root.path)
        #expect(!remaining.contains { $0.hasPrefix(".surimono-export-") })
        #expect(try Data(contentsOf: userFile) == notes)
        #expect(try Data(contentsOf: source) == original)
        let published = root.appendingPathComponent("Example 2", isDirectory: true)
        if outcome == .success {
            #expect(try Data(contentsOf: published.appendingPathComponent("Example-01.png")) == png)
            #expect(try Data(contentsOf: published.appendingPathComponent("Example-02.png")) == png)
        } else {
            #expect(!fm.fileExists(atPath: published.path))
        }
        #expect(!model.isExporting)
    }

    @Test("PNGの同名競合後に取消したら新しいフォルダは作らない")
    func stagedImagesCancelBetweenNameCandidates() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let existing = root.appendingPathComponent("Example", isDirectory: true)
        try fm.createDirectory(at: existing, withIntermediateDirectories: false)
        let existingPage = existing.appendingPathComponent("Notes.txt")
        let bytes = Data("Keep this file".utf8)
        try bytes.write(to: existingPage)
        var attempts = [String]()
        let task = Task {
            try await ExportFiles.publishPNGFolder(
                in: root, name: "Example", canPublish: { _ in true },
                renameExclusively: { _, destination in
                    attempts.append(destination.lastPathComponent)
                    withUnsafeCurrentTask { $0?.cancel() }
                    return EEXIST
                },
                populate: { write in try write("Example-01.png", TestFixtures.png(red: 0.5)) })
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(attempts == ["Example"])
        #expect(try Data(contentsOf: existingPage) == bytes)
        #expect(try fm.contentsOfDirectory(atPath: root.path) == ["Example"])
    }

    @Test("安全な公開に非対応の保存先では未完の出力を作らず、既存ファイルを残す")
    func stagedImagesWithoutExclusiveRename() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let existing = root.appendingPathComponent("Example", isDirectory: true)
        try fm.createDirectory(at: existing, withIntermediateDirectories: false)
        let userFile = existing.appendingPathComponent("Example-01.png")
        let notes = Data("An existing file".utf8)
        try notes.write(to: userFile)
        let data = TestFixtures.png(red: 0.6)
        await #expect(throws: ExportFiles.PublicationError.self) {
            _ = try await ExportFiles.publishPNGFolder(
                in: root, name: "Example", canPublish: { _ in true },
                renameExclusively: { _, destination in
                    destination.lastPathComponent == "Example" ? EEXIST : ENOTSUP
                },
                populate: { write in
                    try write("Example-01.png", data)
                    try write("Example-02.png", data)
                })
        }
        #expect(try Data(contentsOf: userFile) == notes)
        #expect(try fm.contentsOfDirectory(atPath: root.path) == ["Example"])
    }

    @Test(
        "仮フォルダでページが差し替え・移動されたら公開せず、外から入れたファイルは消さない",
        arguments: [false, true])
    func stagedImagesChangedBeforePublication(replace: Bool) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let data = TestFixtures.png(red: 0.6)
        let external = Data("Do not remove".utf8)
        var stagedPage: URL?
        await #expect(throws: CocoaError.self) {
            _ = try await ExportFiles.publishPNGFolder(
                in: root, name: "Example", canPublish: { _ in true },
                populate: { write in
                    try write("Example-01.png", data)
                    let names = try fm.contentsOfDirectory(atPath: root.path)
                    let stage = try #require(names.first { $0.hasPrefix(".surimono-export-") })
                    let page = root.appendingPathComponent(stage).appendingPathComponent("Example-01.png")
                    stagedPage = page
                    try fm.moveItem(at: page, to: root.appendingPathComponent("Moved.png"))
                    if replace { try external.write(to: page) }
                    try write("Example-02.png", data)
                })
        }
        #expect(!fm.fileExists(atPath: root.appendingPathComponent("Example").path))
        #expect(try Data(contentsOf: root.appendingPathComponent("Moved.png")) == data)
        if replace { #expect(try Data(contentsOf: #require(stagedPage)) == external) }
    }

    @Test("仮ページを同じ場所のまま編集した場合は公開も削除もしない")
    func stagedImageEditedInPlace() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let external = Data("Edited PNG".utf8)
        var stagedPage: URL?
        await #expect(throws: CocoaError.self) {
            _ = try await ExportFiles.publishPNGFolder(
                in: root, name: "Example", canPublish: { _ in true },
                populate: { write in
                    try write("Example-01.png", TestFixtures.png(red: 0.6))
                    let names = try fm.contentsOfDirectory(atPath: root.path)
                    let stage = try #require(names.first { $0.hasPrefix(".surimono-export-") })
                    let page = root.appendingPathComponent(stage).appendingPathComponent("Example-01.png")
                    stagedPage = page
                    let handle = try FileHandle(forWritingTo: page)
                    try handle.truncate(atOffset: 0)
                    try handle.write(contentsOf: external)
                    try handle.close()
                })
        }
        #expect(!fm.fileExists(atPath: root.appendingPathComponent("Example").path))
        #expect(try Data(contentsOf: #require(stagedPage)) == external)
    }

    enum PNGExit: CaseIterable, Sendable { case success, fail, cancel }

    @Test("専用ペーストボードの4形式に表・入れ子リスト・数式・図・ローカル画像をコピーする", .timeLimit(.minutes(1)))
    func copyRichText() async throws {
        let generalCount = NSPasteboard.general.changeCount
        let board = NSPasteboard(name: .init("SurimonoTests.richText.\(UUID())"))
        defer {
            board.releaseGlobally()
            #expect(NSPasteboard.general.changeCount == generalCount)
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let suite = TestDefaultsSuite()
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let source = root.appendingPathComponent("Rich.md")
        let markdown = """
            # Heading

            | First | Second |
            | --- | --- |
            | A | B |
            | C | D |

            - Outer
              - Inner

            Inline $x^2$.

            $$
            y+1
            $$

            ```mermaid
            graph TD
            A --> B
            ```

            ![Sample photo](figure.png)
            """
        let bytes = Data(markdown.utf8)
        try bytes.write(to: source)
        try TestFixtures.png(red: 0.7).write(to: root.appendingPathComponent("figure.png"))
        let model = DocumentViewModel(
            data: bytes, fileURL: source, format: .markdown,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        while model.isRendering { try await Task.sleep(for: .milliseconds(20)) }
        try #require(await model.performReadingExport(.richText, pasteboard: board))
        #expect(Set(board.types ?? []).isSuperset(of: [.rtfd, .rtf, .html, .string]))
        let flat = try #require(board.data(forType: .rtfd))
        let files = try #require(FileWrapper(serializedRepresentation: flat)?.fileWrappers)
        #expect(Set(files.keys) == ["TXT.rtf", "image-001.png", "image-002.png", "image-003.png", "image-004.png"])
        let html = try #require(board.string(forType: .html))
        let dom = try XMLDocument(xmlString: html, options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever])
        let images = try dom.nodes(forXPath: "//img").compactMap { $0 as? XMLElement }
        try #require(images.count == 4)
        let rich = try #require(NSAttributedString(rtfd: flat, documentAttributes: nil))
        var attachments = [NSTextAttachment]()
        var cells = Set<ObjectIdentifier>()
        var depth = 0
        rich.enumerateAttributes(in: NSRange(location: 0, length: rich.length)) { attributes, _, _ in
            if let a = attributes[.attachment] as? NSTextAttachment { attachments.append(a) }
            if let style = attributes[.paragraphStyle] as? NSParagraphStyle {
                depth = max(depth, style.textLists.count)
                for case let cell as NSTextTableBlock in style.textBlocks { cells.insert(ObjectIdentifier(cell)) }
            }
        }
        #expect(cells.count == 6)
        #expect(depth >= 2)
        try #require(attachments.count == 4)
        for (index, pair) in zip(attachments, images).enumerated() {
            let (attachment, element) = pair
            let width = try #require(element.attribute(forName: "width")?.stringValue.flatMap(Double.init))
            let height = try #require(element.attribute(forName: "height")?.stringValue.flatMap(Double.init))
            // Some RTFD readers leave bounds automatic and use the attachment cell's intrinsic size.
            let size = attachment.bounds.isEmpty ? attachment.attachmentCell?.cellSize() : attachment.bounds.size
            let displayed = try #require(size)
            #expect(abs(displayed.width - width) <= 1)
            #expect(abs(displayed.height - height) <= 1)
            if index < 3 {
                let data = try #require(attachment.fileWrapper?.regularFileContents)
                let bitmap = try #require(NSBitmapImageRep(data: data))
                #expect(abs(Double(bitmap.pixelsWide) - width * 2) <= 2)
                let first = bitmap.colorAt(x: 0, y: 0)
                #expect(
                    (0..<bitmap.pixelsHigh).contains { y in
                        (0..<bitmap.pixelsWide).contains { x in bitmap.colorAt(x: x, y: y) != first }
                    })
            }
        }
        let plain = try #require(board.string(forType: .string))
        for alt in ["x^2", "y+1", "Sample photo"] { #expect(plain.contains(alt)) }
        for noise in ["{font-family", "<svg", "\u{fffc}"] { #expect(!plain.contains(noise)) }
    }

    @Test("解像度はアプリ全体で記憶し未知の値は144に戻す")
    func resolution() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let preferences = AppPreferences(defaults: suite.defaults)
        #expect(preferences.exportImageDPI == 144)
        preferences.exportImageDPI = 300
        #expect(AppPreferences(defaults: suite.defaults).exportImageDPI == 300)
        preferences.exportImageDPI = 900
        #expect(preferences.exportImageDPI == 144)
    }

}
