import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering

/// Builds and submits AppKit operations without owning the document window's print state.
enum PrintJobSubmission {
    static func makeOperation(
        for document: PDFDocument, layout: PrintLayout, request: PrintRequest,
        pageOrder: PrintPageOrder, copies: Int, jobTitle: @autoclosure () -> String
    ) -> NSPrintOperation? {
        let destination = request.printerName.flatMap(NSPrinter.init(name:))
        return PrintJobFactory().printOperation(
            for: document, layout: layout, showsPrintPanel: request.showsPanel || destination == nil,
            printer: destination, pageOrder: pageOrder, copies: copies, jobTitle: jobTitle())
    }

    static func run(
        _ operation: NSPrintOperation, document: PDFDocument, in window: NSWindow, completion: @escaping (Bool) -> Void
    ) {
        PrintCompletion.run(operation, document: document, in: window, completion: completion)
    }
}

private final class PrintCompletion: NSObject {
    // Closing or re-rendering the window can drop its render result while the print panel is open.
    private let document: PDFDocument
    private let operation: NSPrintOperation
    private let completion: (Bool) -> Void
    private var lifetime: PrintCompletion?

    private init(_ operation: NSPrintOperation, document: PDFDocument, completion: @escaping (Bool) -> Void) {
        self.document = document
        self.operation = operation
        self.completion = completion
    }

    static func run(
        _ operation: NSPrintOperation, document: PDFDocument, in window: NSWindow, completion: @escaping (Bool) -> Void
    ) {
        // The window and its model can disappear while the print system still needs the job and delegate.
        let delegate = PrintCompletion(operation, document: document, completion: completion)
        delegate.lifetime = delegate
        operation.runModal(
            for: window, delegate: delegate, didRun: #selector(didRun(_:success:context:)), contextInfo: nil)
    }

    @objc func didRun(_ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?) {
        defer { lifetime = nil }
        completion(success)
    }
}
