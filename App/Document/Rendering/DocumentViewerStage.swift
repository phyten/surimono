import AppKit

/// Coordinates the stage request and AppKit chrome without owning paper geometry or deciding what to print.
@MainActor
final class DocumentViewerStage {
    enum PrintRoute { case unchanged, showTray, copyWeb }

    var isPrintRequested = false

    func printRoute(mode: ViewerMode, needsWebCopy: @autoclosure () -> Bool) -> PrintRoute {
        if mode == .print { return .unchanged }
        return mode == .view && needsWebCopy() ? .copyWeb : .showTray
    }

    func takePrintRequest(whileRendering: @autoclosure () -> Bool) -> Bool {
        guard isPrintRequested, !whileRendering() else { return false }
        isPrintRequested = false
        return true
    }

    func enter(_ window: NSWindow?, size: @autoclosure () -> NSSize) {
        guard let window else { return }
        // Stage controls need free resizing and visible traffic lights.
        ViewerWindow.setTrafficLightsVisible(true, in: window)
        PrintModeWindow.enter(window, size: size())
    }

    func exit(_ window: NSWindow, restored: @escaping () -> Void) {
        PrintModeWindow.exit(window, completion: restored)
    }
}
