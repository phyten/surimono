/// Keeps the decisions for prepared output separate from requests that may still need to wait.
extension DocumentViewModel {
    // Keep these reads lazy at the call sites: SwiftUI observes only the state reached by the checks.
    private var preparedOutputIsIdle: Bool {
        printConfirmation == nil && !isCheckingSourceForOutput && !isPrinting && !isExporting && !isCapturingWeb
            && !webCaptureFailed
            && !isBecomingBinder
    }

    /// The review's outlined pages are for the screen only and never reach the printer or a PDF.
    var canOutput: Bool {
        isUpToDate && hasCurrentPrintPreview && preparedOutputIsIdle && !isPageRangeUnreadable
    }

    var canExportReadingPDF: Bool {
        isUpToDate && preparedOutputIsIdle && !isReviewingSmartRemoval
            && renderedSettings?.smartRemoval?.highlightsCandidates != true
    }

    // A command from the reading window may enter the tray or request a fresh capture before output is ready.
    var canRequestSheetOutput: Bool {
        printConfirmation == nil && readingPreview == nil && !isPrinting && !isExporting
            && (mode != .print || isCheckingSourceForOutput || canOutput || showsWeb || isCapturingWeb
                || webCaptureFailed || isReviewingSmartRemoval || showsStaleDate)
    }

    var canRequestReadingOutput: Bool {
        printConfirmation == nil && readingPreview == nil && !isExporting && !isPrinting
            && (error == nil || showsWeb || isCapturingWeb || webCaptureFailed || isReviewingSmartRemoval)
    }
}
