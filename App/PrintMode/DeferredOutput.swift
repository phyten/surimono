import SurimonoRendering

/// Keeps the queued output and its readiness requirement together, without owning a render or print job.
struct DeferredOutput {
    enum Action: Equatable {
        case print(quick: Bool)
        case manualDuplex
        case exportPDF
        case exportReadingPDF
        case additional(ReadingExportKind)

        var readsPages: Bool {
            switch self {
            case .exportReadingPDF, .additional: true
            default: false
            }
        }
    }

    private var request: (action: Action, requiresUnoutlinedSheets: Bool)?

    var action: Action? { request?.action }

    // Repeated requests for the same action must not lose the pending review requirement.
    mutating func reserve(_ action: Action) {
        if action != request?.action { request = (action, false) }
    }

    mutating func cancel() { request = nil }

    /// Check the reader's current state before consuming a reservation. Evaluate live inputs lazily so a blocked
    /// request can be left queued without reading the later inputs.
    static func canResume(
        _ settings: RenderSettings, isCheckingSource: @autoclosure () -> Bool,
        isCapturingWeb: @autoclosure () -> Bool, isUpToDate: @autoclosure () -> Bool,
        action: @autoclosure () -> Action?, mode: @autoclosure () -> ViewerMode,
        currentSettings: @autoclosure () -> RenderSettings?
    ) -> Bool {
        guard !isCheckingSource(), !isCapturingWeb(), isUpToDate(), let action = action(),
            mode() == .print || action.readsPages
        else { return false }
        return settings == currentSettings()
    }

    /// Consume the request before entering a command that may queue another action.
    mutating func take() -> Action? {
        let action = request?.action
        request = nil
        return action
    }

    /// A review must replace the outlined preview even if the reader stays open.
    var requiresUnoutlinedSheets: Bool { request?.requiresUnoutlinedSheets ?? false }

    mutating func waitForUnoutlinedSheets(_ action: Action) {
        request = (action, true)
    }
}
