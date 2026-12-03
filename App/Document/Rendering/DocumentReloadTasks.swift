import Foundation
import Observation

/// Owns the reload and watcher reconciliation work for a single document window.
@Observable
final class DocumentReloadTasks {
    private(set) var requiresRefresh = false
    private var requiresWebRefresh = false
    var ownsProgress = false

    /// A competing watcher read inherits an outstanding manual refresh, but does not turn a library refresh
    /// into a WebKit reload of the same bytes.
    func recordRefresh(onlyIfChanged: Bool, reloadsWeb: Bool) {
        requiresRefresh = requiresRefresh || !onlyIfChanged
        requiresWebRefresh = requiresWebRefresh || (reloadsWeb && !onlyIfChanged)
    }

    func clearRefresh() {
        requiresRefresh = false
        clearWebRefresh()
    }

    func clearWebRefresh() {
        requiresWebRefresh = false
    }

    /// Keep the current paper when a watcher saw the same source, or stopped being relevant during the read.
    func keepsCurrentPages(
        watching: @autoclosure () -> Bool, sameSource: @autoclosure () -> Bool
    ) -> Bool {
        !requiresRefresh && (!watching() || sameSource())
    }

    func refreshesWeb(
        sameSource: Bool, onlyIfChanged: Bool, reloadsWeb: Bool, watching: @autoclosure () -> Bool
    ) -> Bool {
        requiresWebRefresh || (onlyIfChanged && reloadsWeb && watching() && !sameSource)
    }

    private(set) var generation = 0
    var reload: Task<Void, Never>? {
        didSet { releaseSourceCheckWaiters() }
    }
    var reconciliation: Task<Void, Never>? {
        didSet { releaseSourceCheckWaiters() }
    }
    @ObservationIgnored private var sourceCheckWaiters: [UUID: AsyncStream<Void>.Continuation] = [:]

    isolated deinit { releaseSourceCheckWaiters() }

    /// Wait for the current slot to change, not for cancelled file I/O to return.
    func sourceCheckChange() -> AsyncStream<Void>? {
        guard reload != nil || reconciliation != nil else { return nil }
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.sourceCheckWaiters[id] = nil }
        }
        sourceCheckWaiters[id] = continuation
        return stream
    }

    private func releaseSourceCheckWaiters() {
        let waiters = sourceCheckWaiters
        sourceCheckWaiters.removeAll()
        for waiter in waiters.values { waiter.finish() }
    }

    /// The next read supersedes the previous one even if no new file task is needed.
    func beginReload() -> Int {
        generation += 1
        reload?.cancel()
        return generation
    }

    func invalidateReload() {
        _ = beginReload()
        clearReload()
    }

    func clearReload() {
        reload = nil
    }

    func cancelReconciliation() {
        reconciliation?.cancel()
    }

    func clearReconciliation() {
        cancelReconciliation()
        reconciliation = nil
    }
}
