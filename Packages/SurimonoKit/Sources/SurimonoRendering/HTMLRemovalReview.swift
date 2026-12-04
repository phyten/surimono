import Foundation
import SurimonoCore
import WebKit

/// Removal facts from the same preparation used by the paper, with IDs understood only by the live-page snapshot.
public struct HTMLRemovalReview: Decodable, Sendable {
    public let removedSlots: [Int]
    public let candidates: [SmartRemovalCandidate]
}

extension DocumentRenderer {
    /// Run the paper preparation on an isolated, offline copy. Never change the reader's render cache or live DOM.
    public func reviewHTMLRemoval(
        _ source: DocumentSource, settings: RenderSettings, marker: UUID
    ) async throws -> HTMLRemovalReview {
        let html = String(decoding: source.data, as: UTF8.self)
        let input: WebPaginator.Source =
            source.fileURL.map { .snapshot(html, directory: $0.deletingLastPathComponent()) }
            ?? .html(html, baseURL: nil)
        let margins = WebPaginator.Margins(settings.layout.logicalMargins(options: settings.options))
        let script = HTMLRemovalReviewScript.trace(Self.htmlPaperPreparation(settings), marker: marker)
        let result = try await WebPaginator().prepareOfflineHTML(
            exportSource(input, for: source), size: settings.logicalPageSize, margins: margins, script: script)
        guard let result else { throw WebPaginator.PaginationError.printFailed }
        return try JSONDecoder().decode(HTMLRemovalReview.self, from: Data(result.utf8))
    }
}

extension WebPaginator {
    func prepareOfflineHTML(_ source: Source, size: CGSize, margins: Margins, script: String) async throws -> String? {
        let timeout: Duration = .seconds(15)
        let session = PaginationSession(
            source: source, pageSize: size, margins: margins, allowsJavaScript: false,
            printsBackgrounds: true, drawsBackground: true, printTimeout: timeout,
            onPrintStart: { _ in }, onPrintFinish: {}, onClose: {})
        defer { session.requestClose() }
        let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "SurimonoOfflineRemovalReview",
            encodedContentRuleList: #"""
                [
                  {"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},
                  {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
                  {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}
                ]
                """#)
        guard let rules else { throw PaginationError.loadFailed("Offline review is unavailable.") }
        session.webView.configuration.userContentController.add(rules)
        try Task.checkCancellation()
        let stoppedResources = try await session.loadForPrinting(source, timeout: timeout, expireAfterCommit: nil)
        try await waitForCommittedResources(in: session, stoppedResources: stoppedResources, timeout: timeout)
        let prepared = try await prepareDOM(
            in: session, pageSize: size, margins: margins, timeout: timeout,
            options: .init(
                script: script, readsPageRules: true, fitsTables: false, rendersMermaid: false,
                rendersDiagrams: false, collectsDiagrams: false, splitsDiagrams: false,
                keepsHeadingsWithText: false, defersMarks: false))
        try Task.checkCancellation()
        return prepared.scriptResult
    }
}
