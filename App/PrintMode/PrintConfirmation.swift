import AppKit
import SurimonoCore
import SurimonoRendering

/// The destination and composed sheets shown to the reader. Only this particular prompt may authorize them.
final class PrintConfirmation {
    let id = UUID()
    let route: PrintRoute
    let intent: PrintIntent
    let request: PrintRequest
    let pageOrder: PrintPageOrder
    let pages: String
    let renderID: Int
    let sheetIdentity: ObjectIdentifier
    private(set) var alert: NSAlert?
    private var escapeMonitor: Any?

    var isManualDuplex: Bool {
        if case .manualDuplex = route { return true }
        return false
    }

    init(
        route: PrintRoute, intent: PrintIntent, request: PrintRequest, pageOrder: PrintPageOrder,
        result: RenderResult, language: String
    ) {
        self.route = route
        self.intent = intent
        self.request = request
        self.pageOrder = pageOrder
        renderID = result.id
        sheetIdentity = ObjectIdentifier(result.sheetDocument)
        if let indices = result.pageSelection.pages {
            pages = PageRange(indices.map { ($0 + 1)...($0 + 1) }).text
        } else {
            pages = PrintModeText.string("All", language: language)
        }
    }

    func present(in window: NSWindow, language: String, answer: @escaping (Bool, Bool) -> Void) {
        let alert = NSAlert()
        self.alert = alert
        alert.messageText = PrintModeText.string(
            isManualDuplex ? "Print the front sides?" : "Print this document?", language: language)
        alert.informativeText = PrintModeText.format(
            "Printer: %1$@\nPages: %2$@\nCopies: %3$lld", language: language,
            request.printerName ?? "", pages, request.copies)
        // Keep the native Escape behavior of Cancel and give it the default Return action as well.
        let cancel = alert.addButton(withTitle: PrintModeText.string("Cancel", language: language))
        alert.addButton(withTitle: PrintModeText.string("Print", language: language)).keyEquivalent = ""
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = PrintModeText.string("Don't ask again", language: language)
        alert.beginSheetModal(for: window) { [weak self, weak alert] response in
            let suppressed = alert?.suppressionButton?.state == .on
            self?.stopMonitoringEscape()
            self?.alert = nil
            answer(response == .alertSecondButtonReturn, suppressed)
        }
        alert.window.defaultButtonCell = cancel.cell as? NSButtonCell
        // One NSButton can have only one key equivalent. Return is now Cancel's equivalent;
        // handle Escape on this sheet only, even if focus is inside the suppression checkbox.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak alert] event in
            guard event.keyCode == 53, let sheet = alert?.window, event.window === sheet,
                let parent = sheet.sheetParent
            else { return event }
            parent.endSheet(sheet, returnCode: .cancel)
            return nil
        }
    }

    private func stopMonitoringEscape() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    func dismiss() {
        stopMonitoringEscape()
        guard let sheet = alert?.window, let parent = sheet.sheetParent else { return }
        parent.endSheet(sheet, returnCode: .cancel)
    }
}
