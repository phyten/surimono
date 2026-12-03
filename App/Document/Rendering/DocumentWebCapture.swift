import Observation
import SurimonoCore
import SurimonoRendering

/// One window's pending requests for a live page. Taking the page and drawing paper from it are separate operations.
@MainActor @Observable
final class DocumentWebCapture {
    enum Outcome: Equatable {
        case ready
        case rendering
        case failed
    }

    typealias Completion = (Outcome) -> Void
    private struct Request {
        let forOutput: Bool
        let complete: Completion
    }

    var snapshot: HTMLSnapshot?
    private(set) var isCapturing = false
    private(set) var failed = false
    @ObservationIgnored var opensTray = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var requests: [Request] = []

    var hasWaitingOutput: Bool { requests.contains { $0.forOutput } }

    func request(forOutput: Bool, _ complete: @escaping Completion) {
        requests.append(Request(forOutput: forOutput, complete: complete))
        isCapturing = true
    }

    @discardableResult
    func start(
        sourceIsBeingChecked checking: @autoclosure () -> Bool,
        take: @escaping @MainActor () async -> WebPageController.Snapshot?,
        accept: @escaping @MainActor (WebPageController.Snapshot, [Completion]) -> Void
    ) -> Task<Void, Never>? {
        guard task == nil, !requests.isEmpty, !checking() else { return nil }
        let work = Task { [weak self] in
            guard let snapshot = await take(), !Task.isCancelled, let self else { return }
            task = nil
            isCapturing = false
            let completions = requests.map(\.complete)
            requests = []
            accept(snapshot, completions)
        }
        task = work
        return work
    }

    /// A replacement capture may start while the old producer is still returning. Its task remains cancelled.
    func pause() {
        task?.cancel()
        task = nil
    }

    func discardOutputRequests() {
        requests.removeAll { $0.forOutput }
        opensTray = false
        isCapturing = !requests.isEmpty
        if requests.isEmpty { pause() }
    }

    func discardRequests() { requests = [] }

    func recordOutcome(_ snapshot: WebPageController.Snapshot) { failed = snapshot == .failed }

    /// Called after the document clears its pending output, so it cannot observe an idle capture first.
    func finishCancellation(preservingFailure: Bool) {
        isCapturing = false
        opensTray = false
        if !preservingFailure { failed = false }
    }
}
