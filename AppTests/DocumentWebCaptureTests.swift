import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct DocumentWebCaptureTests {
    @Test("新しい写しが完了したあとに以前の写しが届いても、紙面と出力の依頼は各一度だけ完了する", .timeLimit(.minutes(1)))
    func lateCaptureCannotConsumeRequestsForItsReplacement() async throws {
        let capture = DocumentWebCapture()
        let (oldStarted, started) = AsyncStream<Void>.makeStream()
        var waiting: CheckedContinuation<WebPageController.Snapshot, Never>?
        var paper: [DocumentWebCapture.Outcome] = []
        var output: [DocumentWebCapture.Outcome] = []
        var acceptedHTML: [String] = []
        capture.request(forOutput: false) { paper.append($0) }
        capture.request(forOutput: true) { output.append($0) }
        let stale = WebPageController.Snapshot.captured(HTMLSnapshot(html: "<p>Old</p>"))
        defer {
            started.finish()
            waiting?.resume(returning: stale)
        }

        let oldWork = capture.start(
            sourceIsBeingChecked: false,
            take: {
                await withCheckedContinuation {
                    waiting = $0
                    started.yield(())
                }
            },
            accept: { _, _ in Issue.record("A superseded capture reached the window") })
        let old = try #require(oldWork)
        var events = oldStarted.makeAsyncIterator()
        _ = await events.next()
        capture.pause()
        let replacement = capture.start(
            sourceIsBeingChecked: false,
            take: { .captured(HTMLSnapshot(html: "<p>New</p>")) },
            accept: { snapshot, completions in
                if case .captured(let copy) = snapshot { acceptedHTML.append(copy.html) }
                for complete in completions { complete(.ready) }
            })
        let active = try #require(replacement)
        await active.value

        // This producer ignores cancellation and returns only after the replacement has consumed the queue.
        let pending = try #require(waiting)
        waiting = nil
        pending.resume(returning: stale)
        await old.value

        #expect(acceptedHTML == ["<p>New</p>"])
        #expect(paper == [.ready])
        #expect(output == [.ready])
        #expect(!capture.isCapturing)
        #expect(!capture.hasWaitingOutput)
    }
}
