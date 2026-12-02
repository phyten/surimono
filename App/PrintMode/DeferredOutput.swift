/// Keeps the queued output and its readiness requirement together, without owning a render or print job.
struct DeferredOutput {
    private var request: (action: DocumentViewModel.Output, requiresUnoutlinedSheets: Bool)?

    var action: DocumentViewModel.Output? { request?.action }

    // Repeated requests for the same action must not lose the pending review requirement.
    mutating func reserve(_ action: DocumentViewModel.Output) {
        if action != request?.action { request = (action, false) }
    }

    mutating func cancel() { request = nil }

    /// Consume the request before entering a command that may queue another action.
    mutating func take() -> DocumentViewModel.Output? {
        let action = request?.action
        request = nil
        return action
    }

    /// A review must replace the outlined preview even if the reader stays open.
    var requiresUnoutlinedSheets: Bool { request?.requiresUnoutlinedSheets ?? false }

    mutating func waitForUnoutlinedSheets(_ action: DocumentViewModel.Output) {
        request = (action, true)
    }
}
