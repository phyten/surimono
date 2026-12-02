import PDFKit
import SurimonoCore
import WebKit

/// Measure the first available space in a native print. A continuous DOM y-coordinate loses all
/// preceding forced breaks, kept headings and row moves. Only the probe contains these private links.
@MainActor
enum LongBlockPagination {
    private static let script = Bundle.module.url(forResource: "long-blocks", withExtension: "js").flatMap {
        try? String(contentsOf: $0, encoding: .utf8)
    }

    static func prepare(
        in session: PaginationSession, size: CGSize, margins: WebPaginator.Margins, rules: PageBreakRules,
        latexFlow: Bool, deadline: ContinuousClock.Instant, printProbe: (Bool) async throws -> Data
    ) async throws {
        guard let script else { throw WebPaginator.PaginationError.loadFailed("long-blocks") }
        let view = session.webView
        let media = view.mediaType
        view.mediaType = "print"
        defer { if !session.isPrinting { view.mediaType = media } }
        let printed = margins.wholeColumn(in: size)
        let scale = WebPaginator.printPixelsPerPoint
        let width = floor(size.width - printed.left - printed.right) * scale
        let height = (size.height - margins.top - margins.bottom) * scale
        let prefix = "surimono-block-" + UUID().uuidString.lowercased() + ":"
        do {
            let count =
                try await view.evaluateForPrinting(
                    script,
                    arguments: [
                        "width": width, "height": height, "prefix": prefix, "keepTables": rules.keepsTablesWhole,
                        "keepCode": rules.keepsCodeBlocksWhole, "latexFlow": latexFlow,
                    ], until: deadline) as? Int
            guard let count, count > 0 else { return }
            // Each cut can move later blocks. Only start another probe if one like the last still fits.
            var next = 0
            var lastProbe = Duration.zero
            for _ in 0..<12 where next < count {
                let started = ContinuousClock.now
                guard deadline - started > lastProbe * 2 else { break }
                let data = try await printProbe(next == 0)
                guard !session.isPrinting else { break }
                let rooms = try continuationRooms(in: data, prefix: prefix, bottomMargin: margins.bottom)
                guard let index = rooms.keys.filter({ $0 >= next }).min(), let room = rooms[index] else { break }
                _ = try await view.evaluateForPrinting(
                    "globalThis.surimonoFinishBlocks(through, room); return true;",
                    arguments: ["through": index, "room": room], until: deadline)
                next = index + 1
                lastProbe = ContinuousClock.now - started
            }
        } catch WebPaginator.PaginationError.timedOut, WebPaginator.PaginationError.printFailed,
            WebPaginator.PaginationError.emptyDocument
        {
            // Keep the completed fragments. WebKit paginates the remaining rows itself.
        }
        try Task.checkCancellation()
        try await session.waitForPendingPrint()
        // The initial script can have installed its links even if its reply missed the deadline.
        _ = try await view.evaluateForPrinting(
            "globalThis.surimonoFinishBlocks?.(Infinity, null); delete globalThis.surimonoFinishBlocks; return true;",
            until: .now + .seconds(3))
    }

    private static func continuationRooms(in data: Data, prefix: String, bottomMargin: CGFloat) throws -> [Int: Double]
    {
        guard let pdf = PDFDocument(data: data) else { return [:] }
        var starts: [Int: (page: Int, room: Double)] = [:]
        var ends: [Int: Int] = [:]
        for index in 0..<pdf.pageCount {
            try Task.checkCancellation()
            guard let page = pdf.page(at: index) else { continue }
            for annotation in page.annotations {
                let url = annotation.url ?? (annotation.action as? PDFActionURL)?.url
                guard let address = url?.absoluteString, address.hasPrefix(prefix) else { continue }
                let mark = address.dropFirst(prefix.count)
                guard let key = Int(mark.dropFirst()) else { continue }
                if mark.first == "s" {
                    let room = annotation.bounds.maxY - page.bounds(for: .mediaBox).minY - bottomMargin
                    starts[key] = (index, room * WebPaginator.printPixelsPerPoint)
                } else if mark.first == "e" {
                    ends[key] = index
                }
            }
        }
        // A block whose two markers are on one sheet already has its complete frame and header.
        var rooms: [Int: Double] = [:]
        for (key, start) in starts where ends[key].map({ $0 > start.page }) == true {
            rooms[key] = start.room
        }
        return rooms
    }
}
