import AppKit
import Observation
import SurimonoCore
import SurimonoRendering

/// Holds the pending print and confirmation for one window. Document readiness and retry order remain with the caller.
@MainActor @Observable
final class DocumentPrintSubmission {
    struct Pending {
        var request: PrintRequest
        let intent: PrintIntent
    }

    var pending: Pending?
    private(set) var confirmation: PrintConfirmation?

    func confirm(
        route: PrintRoute, intent: PrintIntent, request: PrintRequest, pageOrder: PrintPageOrder,
        result: RenderResult, language: String, presenter: @autoclosure () -> ((PrintConfirmation) -> Void)?,
        window: @autoclosure () -> NSWindow?, answer: @escaping (UUID, Bool, Bool) -> Void
    ) {
        let shown = PrintConfirmation(
            route: route, intent: intent, request: request, pageOrder: pageOrder, result: result, language: language)
        confirmation = shown
        if let presenter = presenter() {
            presenter(shown)
        } else if let window = window() {
            let id = shown.id
            shown.present(in: window, language: language) { print, suppress in answer(id, print, suppress) }
        }
    }

    func cancelConfirmation() {
        let shown = confirmation
        confirmation = nil
        shown?.dismiss()
    }

    /// Dismissing the sheet may call back synchronously, so take it out of the slot first.
    func takeConfirmation(_ id: UUID) -> PrintConfirmation? {
        guard let shown = confirmation, shown.id == id else { return nil }
        cancelConfirmation()
        return shown
    }

    func approvedResult(
        _ shown: PrintConfirmation, canStart: @autoclosure () -> Bool, printer: @autoclosure () -> String?,
        copies: @autoclosure () -> Int, pageOrder: @autoclosure () -> PrintPageOrder,
        result: @autoclosure () -> RenderResult?, route: @autoclosure () -> PrintRoute
    ) -> RenderResult? {
        guard canStart(), printer() == shown.request.printerName, copies() == shown.request.copies,
            pageOrder() == shown.pageOrder, let result = result(),
            result.id == shown.renderID, ObjectIdentifier(result.sheetDocument) == shown.sheetIdentity,
            route() == shown.route
        else { return nil }
        return result
    }

    func submit(
        _ result: RenderResult, request: PrintRequest, in window: NSWindow,
        operation: () -> NSPrintOperation?, begin: (String?) -> (Bool) -> Void
    ) -> Bool {
        let destination = request.printerName.flatMap(NSPrinter.init(name:))
        // Without a printer the system dialog still offers saving a PDF or adding a printer.
        let quick = !request.showsPanel && destination != nil
        guard let operation = operation() else { return false }
        // These sheets already represent the selected range; do not inherit another job's range.
        operation.printInfo.dictionary()[NSPrintInfo.AttributeKey.allPages] = true
        PrintJobSubmission.run(
            operation, document: result.sheetDocument, in: window,
            completion: begin(quick ? operation.printInfo.printer.name : nil))
        return true
    }
}
