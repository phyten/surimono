import AppKit
import ApplicationServices
import Observation
import PDFKit
import SurimonoCore
import SurimonoRendering

/// Owns this window's printer selection data and the test sheet's preparation and destination.
@MainActor @Observable
final class PrinterCalibrationSession {
    struct Result: Identifiable {
        let id = UUID()
        let printerName: String
        let duplex: DuplexMode
    }

    typealias Submitter = (PDFDocument, PrintLayout, PrintRequest, @escaping (Result?) -> Void) -> Void

    private(set) var printers = PrinterList.empty
    var result: Result?
    @ObservationIgnored private var preparation: Task<Void, Never>?

    func selectedPrinter(_ preference: @autoclosure () -> String?) -> String? {
        printers.resolve(preference())
    }

    func refresh(from source: () -> PrinterList) {
        let current = source()
        if current != printers { printers = current }
    }

    func rotation(for printer: String?, duplex: DuplexMode, preferences: AppPreferences) -> Bool {
        preferences.printerProfile(for: printer).rotation(for: duplex, default: preferences.rotateBack)
    }

    func pageOrder(for printer: String?, preferences: AppPreferences) -> PrintPageOrder {
        preferences.printerProfile(for: printer).resolvedPageOrder(default: preferences.printPageOrder)
    }

    func answer(rotatesBackSides: Bool?, preferences: AppPreferences) {
        guard let result else { return }
        if let rotatesBackSides {
            preferences.setPrinterRotation(rotatesBackSides, for: result.printerName, duplex: result.duplex)
        }
        self.result = nil
    }

    func cancelPreparation() {
        preparation?.cancel()
        preparation = nil
    }

    func prepare<Owner: AnyObject>(
        owner resolveOwner: @escaping @MainActor () -> Owner?,
        layout: PrintLayout, request: PrintRequest, language: String,
        submit: @escaping @MainActor (Owner, PDFDocument, PrintLayout, PrintRequest) -> Void,
        fail: @escaping @MainActor (Owner, Error) -> Void
    ) {
        preparation = Task {
            // An already-retired owner never starts the work. As before, an admitted owner lives until this step ends.
            guard let owner = resolveOwner() else { return }
            do {
                let renderer = DuplexTestRenderer()
                let testLayout = try renderer.layout(for: layout)
                let labels = DuplexTestRenderer.Labels(
                    front: PrintModeText.string("Front", language: language),
                    back: PrintModeText.string("Back Side", language: language),
                    top: PrintModeText.string("Top", language: language),
                    binding: PrintModeText.string(
                        layout.sentDuplex == .longEdge ? "Long-edge binding" : "Short-edge binding", language: language),
                    printer: request.printerName ?? PrintModeText.string("No Printers", language: language),
                    instruction: PrintModeText.string(
                        layout.sentDuplex == .longEdge
                            ? "Turn the sheet along its long edge. The back arrow should point up."
                            : "Turn the sheet along its short edge. The back arrow should point up.", language: language
                    ))
                let document = try await renderer.document(sheet: layout.sheet, labels: labels)
                try Task.checkCancellation()
                submit(owner, document, testLayout, request)
            } catch {
                fail(owner, error)
            }
        }
    }

    static func jobTitle(language: String) -> String {
        PrintModeText.string("Duplex Test Print", language: language)
    }

    func makeOperation(for document: PDFDocument, layout: PrintLayout, request: PrintRequest, language: String)
        -> NSPrintOperation?
    {
        PrintJobSubmission.makeOperation(
            for: document, layout: layout, request: request, pageOrder: .firstSheetFirst,
            copies: 1, jobTitle: Self.jobTitle(language: language))
    }

    func submit(
        _ document: PDFDocument, layout: PrintLayout, request: PrintRequest,
        language: String, window: NSWindow?, isClosed: @escaping () -> Bool,
        showError: @escaping (String) -> Void, complete: @escaping (Result?) -> Void
    ) {
        guard let window,
            let operation = makeOperation(for: document, layout: layout, request: request, language: language)
        else {
            showError(String(localized: "The print job could not be created."))
            complete(nil)
            return
        }
        // A single test sheet must not inherit a previous job's copies or page range.
        let info = operation.printInfo
        info.dictionary()[NSPrintInfo.AttributeKey.copies] = 1
        info.dictionary()[NSPrintInfo.AttributeKey.allPages] = true
        PrintJobSubmission.run(operation, document: document, in: window) { success in
            guard !isClosed(), success, info.jobDisposition == .spool else {
                complete(nil)
                return
            }
            var duplex = PMDuplexMode(kPMDuplexNone)
            let expected = PrintJobFactory.duplexMode(for: layout)
            guard PMGetDuplex(OpaquePointer(info.pmPrintSettings()), &duplex) == noErr,
                duplex == expected
            else {
                showError(
                    String(
                        localized:
                            "The binding changed in the print dialog. Run the duplex test again without changing the binding."
                    ))
                complete(nil)
                return
            }
            // The system dialog can select another printer. Save only the printer that actually received the job.
            complete(Result(printerName: info.printer.name, duplex: layout.sentDuplex))
        }
    }

}
