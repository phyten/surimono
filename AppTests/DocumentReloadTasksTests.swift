import Foundation
import Testing

@testable import Surimono

@MainActor
struct DocumentReloadTasksTests {
    @Test("再読込を更新すると以前の処理だけが取り消され、別の窓は変わらない")
    func supersedingReloadStaysInItsWindow() async {
        let first = DocumentReloadTasks()
        let second = DocumentReloadTasks()
        let old = Task {
            try? await Task.sleep(for: .seconds(1))
            return ()
        }
        let other = Task {
            try? await Task.sleep(for: .seconds(1))
            return ()
        }
        first.reload = old
        second.reload = other
        defer {
            first.invalidateReload()
            second.invalidateReload()
        }

        #expect(first.beginReload() == 1)
        #expect(first.reload == old && old.isCancelled)
        #expect(second.generation == 0 && !other.isCancelled)
        first.invalidateReload()
        #expect(first.generation == 2 && first.reload == nil)
        await old.value
    }

    @Test("途中で無効になった読み込みは、後着した成功もエラーも通知しない", arguments: [false, true])
    func discardsSupersededRead(fails: Bool) async {
        let tasks = DocumentReloadTasks()
        let result = HeldRead()
        tasks.readReloadData = { _, _ in try await result.read() }
        let generation = tasks.beginReload()
        tasks.read(url: URL(fileURLWithPath: "/tmp/input.md"), format: .markdown, generation: generation) { _ in
            Issue.record("A stale read reached the view model")
        } onFailure: { _ in
            Issue.record("A stale error reached the view model")
        }
        let pending = tasks.reload
        await result.waitUntilReading()
        tasks.invalidateReload()
        await result.complete(fails: fails)
        await pending?.value
    }

    @Test("取り消しなしで世代だけ進めても古い照合は通知しない")
    func discardsReconciliationFromPreviousGeneration() async {
        let tasks = DocumentReloadTasks()
        let source = HeldRead()
        tasks.readReloadData = { _, _ in try await source.read() }
        tasks.reconcile(
            tasks.reconciliationInput(
                url: URL(fileURLWithPath: "/tmp/input.md"), format: .markdown, archiveSnapshot: nil)
        ) { _ in
            Issue.record("A reconciliation from the previous generation was accepted")
        }
        let pending = tasks.reconciliation
        await source.waitUntilReading()
        _ = tasks.beginReload()
        #expect(pending?.isCancelled == false)
        await source.complete(fails: false)
        await pending?.value
    }

    @Test("最新の読み込みは一度だけ通知し、内容検証のエラーを失敗側に渡す")
    func forwardsReceiverFailureOnce() async {
        let tasks = DocumentReloadTasks()
        let bytes = Data("current".utf8)
        tasks.readReloadData = { _, _ in bytes }
        let generation = tasks.beginReload()
        var events: [String] = []
        tasks.read(url: URL(fileURLWithPath: "/tmp/input.md"), format: .markdown, generation: generation) { data in
            #expect(data == bytes)
            events.append("read")
            throw SourceFileError.notText
        } onFailure: { error in
            #expect(error as? SourceFileError == .notText)
            events.append("failed")
        }
        await tasks.reload?.value
        #expect(events == ["read", "failed"])
    }

    private actor HeldRead {
        private var pending: CheckedContinuation<Data, any Error>?
        private var started: CheckedContinuation<Void, Never>?

        func read() async throws -> Data {
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                started?.resume()
                started = nil
            }
        }

        func waitUntilReading() async {
            if pending != nil { return }
            await withCheckedContinuation { started = $0 }
        }

        func complete(fails: Bool) {
            let completion = pending
            pending = nil
            if fails {
                completion?.resume(throwing: CocoaError(.fileReadUnknown))
            } else {
                completion?.resume(returning: Data("changed".utf8))
            }
        }
    }
}
