import PDFKit
import SurimonoCore
import WebKit

struct BlockPaginationPlan: Sendable {
    let rules: PageBreakRules
    let scope: String?
    let overrides: [String: BlockBreakChoice]
    var headerOverrides: [String: Bool] = [:]
}

/// Only duplicates prove an identity is ambiguous. Absence in a layout can also be a presentation choice.
public struct BlockBreakMatches: Sendable {
    public internal(set) var ambiguous: Set<String> = []
    public internal(set) var missing: Set<String> = []

    mutating func formUnion(_ other: Self) {
        ambiguous.formUnion(other.ambiguous)
        missing.formUnion(other.missing)
    }
}

/// Measure the first available space in a native print. A continuous DOM y-coordinate loses all
/// preceding forced breaks, kept headings and row moves. Only the probe contains these private links.
@MainActor
enum LongBlockPagination {
    private static let identityScript = Bundle.module.url(forResource: "block-identities", withExtension: "js").flatMap
    {
        try? String(contentsOf: $0, encoding: .utf8)
    }
    private static let script = Bundle.module.url(forResource: "long-blocks", withExtension: "js").flatMap {
        try? String(contentsOf: $0, encoding: .utf8)
    }

    static func prepareVertical(in view: WKWebView, plan: BlockPaginationPlan, deadline: ContinuousClock.Instant)
        async throws -> BlockBreakMatches
    {
        try await configure(
            in: view, plan: plan, width: 0, height: 0, prefix: UUID().uuidString, latexFlow: false,
            vertical: true, deadline: deadline
        ).1
    }

    private static func configure(
        in view: WKWebView, plan: BlockPaginationPlan, width: CGFloat, height: CGFloat, prefix: String,
        latexFlow: Bool, vertical: Bool, deadline: ContinuousClock.Instant
    ) async throws -> (Int, BlockBreakMatches) {
        guard let script else { throw WebPaginator.PaginationError.loadFailed("long-blocks") }
        var matches = BlockBreakMatches()
        var keys: [String] = []
        if let scope = plan.scope, let identityScript,
            let fingerprints = try await view.evaluateForPrinting(identityScript, until: deadline) as? [String]
        {
            let digests = fingerprints.map { scope + ContentHash.of(Data($0.utf8)).hex }
            let counts = Dictionary(grouping: digests, by: { $0 }).mapValues(\.count)
            keys = digests.map { counts[$0] == 1 ? $0 : "" }
            for key in Set(plan.overrides.keys).union(plan.headerOverrides.keys) {
                if let count = counts[key] {
                    if count > 1 { matches.ambiguous.insert(key) }
                } else {
                    matches.missing.insert(key)
                }
            }
        }
        let count =
            try await view.evaluateForPrinting(
                script,
                arguments: [
                    "width": width, "height": height, "prefix": prefix, "keepTables": plan.rules.keepsTablesWhole,
                    "keepCode": plan.rules.keepsCodeBlocksWhole, "latexFlow": latexFlow, "keys": keys,
                    "overrides": plan.overrides.mapValues(\.rawValue), "headerOverrides": plan.headerOverrides,
                    "repeatHeaders": plan.rules.repeatsTableHeaders, "vertical": vertical,
                ], until: deadline) as? Int
        return (count ?? 0, matches)
    }

    static func prepare(
        in session: PaginationSession, size: CGSize, margins: WebPaginator.Margins, plan: BlockPaginationPlan,
        latexFlow: Bool, deadline: ContinuousClock.Instant, printProbe: (Bool) async throws -> Data
    ) async throws -> BlockBreakMatches {
        let view = session.webView
        let media = view.mediaType
        view.mediaType = "print"
        defer { if !session.isPrinting { view.mediaType = media } }
        let printed = margins.wholeColumn(in: size)
        let scale = WebPaginator.printPixelsPerPoint
        let width = floor(size.width - printed.left - printed.right) * scale
        let height = (size.height - margins.top - margins.bottom) * scale
        let prefix = "surimono-block-" + UUID().uuidString.lowercased() + ":"
        var matches = BlockBreakMatches()
        do {
            let count: Int
            (count, matches) = try await configure(
                in: view, plan: plan, width: width, height: height, prefix: prefix, latexFlow: latexFlow,
                vertical: false, deadline: deadline)
            guard count > 0 else { return matches }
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
        return matches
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
