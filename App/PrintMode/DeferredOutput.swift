/// Keeps the queued output and its readiness requirement together, without owning a render or print job.
struct DeferredOutput {
    private var request: (action: DocumentViewModel.Output, requiresUnoutlinedSheets: Bool)?

    var action: DocumentViewModel.Output? {
        get { request?.action }
        set {
            if newValue != request?.action {
                request = newValue.map { ($0, false) }
            }
        }
    }

    /// A review must replace the outlined preview even if the reader stays open.
    var requiresUnoutlinedSheets: Bool { request?.requiresUnoutlinedSheets ?? false }

    mutating func waitForUnoutlinedSheets(_ action: DocumentViewModel.Output) {
        request = (action, true)
    }
}
