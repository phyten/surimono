import Foundation
import SurimonoCore
import WebKit

extension WebPaginator {
    struct DOMPreparation {
        let script: String?
        let readsPageRules: Bool
        let fitsTables: Bool
        let rendersMermaid: Bool
        let rendersDiagrams: Bool
        let collectsDiagrams: Bool
        let splitsDiagrams: Bool
        let keepsHeadingsWithText: Bool
        let defersMarks: Bool
    }

    struct PreparedDOM {
        let pageRules: [PageRule]
        let scriptResult: String?
    }

    /// Settle navigation and the loaded document's resources without preparing or emitting output.
    func waitForCommittedResources(in session: PaginationSession, stoppedResources: Bool, timeout: Duration)
        async throws
    {
        didStartWaitingForResources?()
        // The stopped resources never report back, so the full wait would only be spent a second time.
        if session.requiresStableDestination, !stoppedResources {
            let generation = session.localGeneration
            try await Self.waitForResources(in: session.webView, timeout: timeout)
            try await session.waitForLocalDestination(timeout: timeout)
            if session.localGeneration != generation {
                // A refresh committed while we were waiting on the old document's resources.
                try await Self.waitForResources(in: session.webView, timeout: timeout)
            }
            session.webView.stopLoading()
            try session.checkPrintNavigation()
        } else {
            try await Self.waitForResources(
                in: session.webView, timeout: stoppedResources ? min(timeout, .seconds(1)) : timeout)
        }
    }

    /// Prepare the shared DOM before choosing page or HTML output. The caller owns retry and cancellation policy.
    func prepareDOM(
        in session: PaginationSession, pageSize: CGSize, margins: Margins, timeout: Duration, options: DOMPreparation
    ) async throws -> PreparedDOM {
        if options.collectsDiagrams {
            // Keep the engine-created nodes in the isolated world without marking the printable DOM.
            _ = try await runPreparationScript(
                "globalThis.surimonoRenderedDiagrams = new Set();", in: session.webView, timeout: timeout)
        }
        if options.rendersMermaid,
            let countText = try await runPreparationScript(
                MermaidScript.probe, in: session.webView, timeout: timeout),
            let count = Int(countText), count > 0
        {
            try await prepareMermaid(in: session.webView, count: count, timeout: timeout)
        }
        if options.rendersDiagrams {
            try await DiagramScript.prepare(
                in: session.webView,
                height: (pageSize.height - margins.top - margins.bottom) * Self.printPixelsPerPoint
            ) { script in
                try await self.runPreparationScript(script, in: session.webView, timeout: timeout)
            }
        }
        if options.rendersMermaid || options.rendersDiagrams {
            // Measured as the print lays the page out (see the anchors below). HTML export and rich text copy
            // keep each diagram whole: they are not cut into pages.
            let media = session.webView.mediaType
            session.webView.mediaType = "print"
            defer { session.webView.mediaType = media }
            try await DiagramScript.fitPages(
                height: (pageSize.height - margins.top - margins.bottom) * Self.printPixelsPerPoint,
                width: (pageSize.width - margins.left - margins.right) * Self.printPixelsPerPoint,
                strips: options.splitsDiagrams,
                leads: options.keepsHeadingsWithText && options.splitsDiagrams
            ) { script in
                try await self.runPreparationScript(script, in: session.webView, timeout: timeout)
            }
        }
        if options.fitsTables {
            // Measured as the print lays the page out: print media, and the column the print keeps, cut
            // back to whole points (`Margins.wholeColumn(in:)`). Before the preparation, so that what it
            // measures and places sees the fitted tables.
            let printed = margins.wholeColumn(in: pageSize)
            let column = (pageSize.width - printed.left - printed.right).rounded(.down)
            let media = session.webView.mediaType
            session.webView.mediaType = "print"
            defer { session.webView.mediaType = media }
            try await TableFit.fit(
                in: session.webView, width: column * Self.printPixelsPerPoint, until: .now + timeout)
        }
        // Before the preparation, whose presets may remove the document's style elements.
        let pageRules =
            options.readsPageRules
            ? PageRule.rules(
                fromJSON: try await runPreparationScript(PageRule.javaScript, in: session.webView, timeout: timeout)
                    ?? "")
            : []
        let scriptResult: String?
        if let preparationScript = options.script, !preparationScript.isEmpty {
            if options.defersMarks {
                _ = try await runPreparationScript(
                    "globalThis.surimonoDefersMarks = true", in: session.webView, timeout: timeout)
            }
            scriptResult = try await runPreparationScript(
                preparationScript, in: session.webView, timeout: timeout)
        } else {
            scriptResult = nil
        }
        return PreparedDOM(pageRules: pageRules, scriptResult: scriptResult)
    }
}
