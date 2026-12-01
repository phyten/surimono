import Observation

/// Owns the reload and watcher reconciliation work for a single document window.
@Observable
final class DocumentReloadTasks {
    private(set) var generation = 0
    var reload: Task<Void, Never>?
    var reconciliation: Task<Void, Never>?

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
