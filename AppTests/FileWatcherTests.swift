import Foundation
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct FileWatcherTests {
    @Test("上書き保存とアトミック置換を通知し削除後の再作成も検出する", .timeLimit(.minutes(1)))
    func changes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sample.txt")
        try Data("first".utf8).write(to: url)
        var events: [FileWatcher.Event] = []
        let watcher = FileWatcher(url: url) { events.append($0) }
        defer { watcher.stop() }
        try await wait { watcher.isReady }
        #expect(events == [.check])
        events.removeAll()
        try Data("overwritten".utf8).write(to: url)
        try await wait { events.count == 1 }
        #expect(events.last == .changed)
        try Data("replacement".utf8).write(to: url, options: .atomic)
        try await wait { events.count == 2 }
        #expect(events.last == .changed)
        try FileManager.default.removeItem(at: url)
        try await wait { events.count == 3 }
        #expect(events.last == .removed)
        try Data("restored".utf8).write(to: url)
        try await wait { events.count == 4 }
        #expect(events.last == .changed)
    }

    @Test("短い間隔の連続書き込みは静まってから一度だけ通知する", .timeLimit(.minutes(1)))
    func coalescesWrites() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("initial".utf8).write(to: url)
        var events: [FileWatcher.Event] = []
        let watcher = FileWatcher(url: url) { events.append($0) }
        defer { watcher.stop() }
        try await wait { watcher.isReady }
        #expect(events == [.check])
        events.removeAll()
        for value in ["a", "ab", "abc"] {
            try Data(value.utf8).write(to: url)
            try await Task.sleep(for: .milliseconds(60))
        }
        #expect(events.isEmpty)
        try await wait { events.count == 1 }
        try await Task.sleep(for: .milliseconds(400))
        #expect(events == [.changed])
    }

    @Test("内容が同じtouchでは再組版せず内容変更では読んでいたページを保つ", .timeLimit(.minutes(1)))
    func unchangedContentDoesNotReload() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("document.md")
        let data = Data("original".utf8)
        try data.write(to: url)
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        var paginations = 0
        let renderer = DocumentRenderer(paginate: { _ in
            paginations += 1
            return PDFDocument(data: TestFixtures.pdf("Preview", pages: 4))!
        })
        let model = DocumentViewModel(
            data: data, fileURL: url, format: .markdown, preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: directory.appendingPathComponent("Library")), renderer: renderer,
            settingsStore: DocumentSettingsStore(directory: directory.appendingPathComponent("Settings")))
        model.start()
        defer { model.stop() }
        try await wait { model.result != nil && !model.isRendering }
        let original = try #require(model.result?.logicalDocument)
        let count = paginations
        model.currentPageIndex = 2
        // Observe the same metadata change independently, so the no-reload assertion is not a missed-event pass.
        var observed = false
        let observer = FileWatcher(url: url) { _ in observed = true }
        defer { observer.stop() }
        try await wait { observer.isReady }
        observed = false
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(2)], ofItemAtPath: url.path)
        try await wait { observed }
        try await Task.sleep(for: .milliseconds(500))
        #expect(paginations == count)
        #expect(model.result?.logicalDocument === original)
        try Data("changed".utf8).write(to: url, options: .atomic)
        try await wait { paginations > count && !model.isRendering }
        #expect(model.currentPageIndex == 2)
    }

    @Test(
        "初回と変更確認の途中で停止または解放すると遅れた通知を届けない", .timeLimit(.minutes(1)),
        arguments: [1, 3], [false, true])
    func cancelsDelivery(heldCheck: Int, releasesWatcher: Bool) async throws {
        let release = DispatchSemaphore(value: 0)
        let lock = NSLock()
        // Every access is protected by lock, including the detached polling task.
        nonisolated(unsafe) var checks = 0
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("initial".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var events: [FileWatcher.Event] = []
        var watcher: FileWatcher? = FileWatcher(
            url: url,
            beforeCheck: {
                #expect(!Thread.isMainThread)
                let count = lock.withLock {
                    checks += 1
                    return checks
                }
                if count == heldCheck { release.wait() }
            },
            onChange: { events.append($0) })
        defer {
            watcher?.stop()
            release.signal()
        }
        if heldCheck > 1 {
            try await wait { watcher?.isReady == true }
            #expect(events == [.check])
            events.removeAll()
        }
        try Data("changed".utf8).write(to: url, options: .atomic)
        try await wait { lock.withLock { checks == heldCheck } }
        weak var released = watcher
        if releasesWatcher {
            watcher = nil
            #expect(released == nil)
        } else {
            watcher?.stop()
        }
        release.signal()
        try await Task.sleep(for: .milliseconds(600))
        #expect(events.isEmpty)
        #expect(lock.withLock { checks } == heldCheck)
    }

    @Test("初回の監視確認を待つ間の保存と削除を追加の保存なしで照合する", .timeLimit(.minutes(1)), arguments: [false, true])
    func reconcilesDelayedStart(deletes: Bool) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("loaded".utf8).write(to: url)
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        var events: [FileWatcher.Event] = []
        let watcher = FileWatcher(
            url: url,
            beforeCheck: {
                entered.signal()
                release.wait()
            },
            onChange: { events.append($0) })
        defer {
            watcher.stop()
            release.signal()
        }
        // Wait off-main; the UI remains available while the first filesystem check is held.
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                entered.wait()
                continuation.resume()
            }
        }
        if deletes {
            try FileManager.default.removeItem(at: url)
        } else {
            try Data("saved".utf8).write(to: url, options: .atomic)
        }
        release.signal()
        try await wait { watcher.isReady }
        #expect(events == [deletes ? .removed : .check])
    }

    @Test(
        "監視通知は本文の比較まで出力を保留し、同じ内容のときだけ一度再開する",
        .timeLimit(.minutes(1)), arguments: [0, 1, 2, 3, 4, 5, 6])
    func watcherKeepsPendingOutputUntilRead(scenario: Int) async throws {
        let initialCheck = scenario >= 2
        let changed = [1, 3, 4, 5].contains(scenario)
        let readFails = scenario == 6
        let disablesWatching = scenario == 5
        let revertedBeforeSecondRead = scenario == 4
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("document.md")
        let original = Data("Original".utf8)
        try original.write(to: url)
        let suite = TestDefaultsSuite()
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.reloadsChangedFiles = true
        defer { suite.remove() }
        let model = DocumentViewModel(
            data: original, fileURL: url, format: .markdown, preferences: preferences,
            library: UserLibrary(root: root),
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: TestFixtures.pdf("Preview"))! }))
        defer { model.stop() }
        model.enterPrintMode()
        model.render()
        try await wait { model.canOutput }
        let (results, release) = AsyncStream<Data>.makeStream()
        let (reads, didStart) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        model.readReloadData = { _, _ in
            didStart.yield(())
            for await bytes in results { return bytes }
            throw CancellationError()
        }
        var outputs: [DocumentViewModel.Output] = []
        model.outputOverride = { output, _ in outputs.append(output) }
        model.handleFileEvent(initialCheck ? .check : .changed)
        var notifications = reads.makeAsyncIterator()
        _ = await notifications.next()
        model.render()
        try await wait { model.isUpToDate }
        #expect(!model.canOutput)
        model.exportPDF()
        #expect(model.outputAfterReview == .exportPDF)
        #expect(outputs.isEmpty)

        let readback = changed ? Data("Changed".utf8) : original
        if disablesWatching { preferences.reloadsChangedFiles = false }
        if !readFails { release.yield(readback) }
        if initialCheck && changed && !disablesWatching {
            release.yield(revertedBeforeSecondRead ? original : readback)
        }
        release.finish()
        try await wait { !model.isCheckingSourceForOutput && model.outputAfterReview == nil && !model.isRendering }
        #expect(outputs == (changed || readFails ? [] : [.exportPDF]))
        if disablesWatching || readFails {
            #expect(model.toast?.systemImage == "doc.badge.exclamationmark")
        }
        model.render()
        try await wait { model.canOutput }
        #expect(outputs == (changed || readFails ? [] : [.exportPDF]))
    }

    @Test("手動再読み込みが先行しても初回確認は続き、後から保存した本文を読み直す", .timeLimit(.minutes(1)))
    func firstWatcherReadFollowsManualReload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("document.md")
        let original = Data("Original".utf8)
        try original.write(to: url)
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.reloadsChangedFiles = true
        let model = DocumentViewModel(
            data: original, fileURL: url, format: .markdown, preferences: preferences,
            library: UserLibrary(root: root),
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: TestFixtures.pdf("Preview"))! }))
        defer { model.stop() }
        model.render()
        try await wait { model.isUpToDate }

        let (replies, release) = AsyncStream<Data>.makeStream()
        let (reads, started) = AsyncStream<Void>.makeStream()
        defer {
            release.finish()
            started.finish()
        }
        model.readReloadData = { _, _ in
            started.yield(())
            for await bytes in replies { return bytes }
            throw CancellationError()
        }
        var observation = reads.makeAsyncIterator()
        model.reload()
        _ = await observation.next()
        model.handleFileEvent(.check)
        #expect(model.isCheckingSourceForOutput)
        release.yield(original)
        _ = await observation.next()
        release.yield(Data("Latest saved text".utf8))
        _ = await observation.next()
        release.yield(Data("Latest saved text".utf8))
        release.finish()
        try await wait { !model.isCheckingSourceForOutput && model.isUpToDate }
        #expect(model.data == Data("Latest saved text".utf8))
    }

    @Test("読むPDFの準備中に届いた初回比較を待ってから出力可否を決める", .timeLimit(.minutes(1)), arguments: [false, true])
    func readingPDFWaitsForFirstRead(changed: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("document.pdf")
        let original = TestFixtures.pdf("Original")
        try original.write(to: url)
        let suite = TestDefaultsSuite()
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.reloadsChangedFiles = true
        defer { suite.remove() }
        let model = DocumentViewModel(
            data: original, fileURL: url, format: .pdf, preferences: preferences, library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        try await wait { model.canExportReadingPDF }

        let (reads, startedRead) = AsyncStream<Void>.makeStream()
        let (readResults, releaseRead) = AsyncStream<Data>.makeStream()
        let (preparations, startedPreparation) = AsyncStream<Void>.makeStream()
        let (prepared, releasePreparation) = AsyncStream<Data>.makeStream()
        defer {
            releaseRead.finish()
            releasePreparation.finish()
        }
        model.readReloadData = { _, _ in
            startedRead.yield(())
            for await bytes in readResults { return bytes }
            throw CancellationError()
        }
        var accepted: Bool?
        let pending = Task {
            accepted = await model.beginReadingPDFExport { _, _ in
                startedPreparation.yield(())
                for await bytes in prepared { return bytes }
                throw CancellationError()
            }
        }
        defer { pending.cancel() }
        var preparation = preparations.makeAsyncIterator()
        _ = await preparation.next()
        model.handleFileEvent(.check)
        var read = reads.makeAsyncIterator()
        _ = await read.next()
        releasePreparation.yield(original)
        releasePreparation.finish()
        try await Task.sleep(for: .milliseconds(20))
        #expect(accepted == nil)
        #expect(model.pendingPDF == nil)

        let readback = changed ? TestFixtures.pdf("Changed") : original
        releaseRead.yield(readback)
        if changed { releaseRead.yield(readback) }
        releaseRead.finish()
        await pending.value
        #expect(accepted == !changed)
        #expect((model.pendingPDF != nil) == !changed)
    }

    @Test("再読み込みが監視比較を置き換えると読むPDFは古いI/Oを待たずに取り消される", .timeLimit(.minutes(1)))
    func readingPDFDoesNotWaitOnSupersededRead() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("document.pdf")
        let original = TestFixtures.pdf("Original")
        try original.write(to: url)
        let suite = TestDefaultsSuite()
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.reloadsChangedFiles = true
        defer { suite.remove() }
        let model = DocumentViewModel(
            data: original, fileURL: url, format: .pdf, preferences: preferences, library: UserLibrary(root: root))
        defer { model.stop() }
        model.render()
        try await wait { model.canExportReadingPDF }

        actor PausedFileRead {
            var old: CheckedContinuation<Data, Never>?
            var calls = 0
            func read(_ data: Data) async -> Data {
                calls += 1
                if calls != 1 { return data }
                return await withCheckedContinuation { old = $0 }
            }
            func release(_ data: Data) {
                old?.resume(returning: data)
                old = nil
            }
        }
        let paused = PausedFileRead()
        let (reads, entered) = AsyncStream<Void>.makeStream()
        model.readReloadData = { _, _ in
            entered.yield(())
            return await paused.read(original)
        }
        var accepted: Bool?
        let job = Task {
            accepted = await model.beginReadingPDFExport { _, _ in
                model.handleFileEvent(.check)
                var read = reads.makeAsyncIterator()
                _ = await read.next()
                return original
            }
        }
        try await wait { model.isExporting && model.isCheckingSourceForOutput }
        try await Task.sleep(for: .milliseconds(30))
        #expect(accepted == nil)
        model.reload()
        try await wait { !model.isCheckingSourceForOutput && !model.isRendering }
        for _ in 0..<100 where accepted == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(accepted == false)
        #expect(!model.isExporting && model.pendingPDF == nil)
        await paused.release(original)
        await job.value
    }

    @Test("監視の初回確認前に保存した内容を表示し削除なら最後の表示と通知を残す", .timeLimit(.minutes(1)), arguments: [false, true])
    func modelReconcilesDelayedStart(deletes: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("document.md")
        let loaded = Data("Original".utf8)
        try loaded.write(to: url)
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        var displayedHTML = ""
        let model = DocumentViewModel(
            data: loaded, fileURL: url, format: .markdown,
            preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: directory.appendingPathComponent("Library")),
            renderer: DocumentRenderer(paginate: { request in
                if case .html(let html, _) = request.source { displayedHTML = html }
                return PDFDocument(data: TestFixtures.pdf("Preview"))!
            }), settingsStore: DocumentSettingsStore(directory: directory.appendingPathComponent("Settings")))
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        model.enterPrintMode()
        model.beforeWatcherCheck = {
            entered.signal()
            release.wait()
        }
        model.start()
        defer {
            model.stop()
            release.signal()
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                entered.wait()
                continuation.resume()
            }
        }
        try await wait { model.result != nil && !model.isRendering }
        if deletes {
            try FileManager.default.removeItem(at: url)
        } else {
            try Data("Saved before first poll".utf8).write(to: url, options: .atomic)
        }
        release.signal()
        if deletes {
            try await wait {
                model.toast?.title == String(localized: "The file is missing. The last preview is still available.")
            }
            #expect(displayedHTML.contains("Original"))
            #expect(model.canOutput)
        } else {
            try await wait { displayedHTML.contains("Saved before first poll") && !model.isRendering }
            #expect(model.canOutput)
        }
    }

    private func wait(until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(condition(), "5秒以内に変更が通知される")
    }
}
