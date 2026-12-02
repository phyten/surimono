import PDFKit
import SurimonoCore
import WebKit

public struct BlockPaginationPlan: Sendable {
    let rules: PageBreakRules
    let scope: String?
    let overrides: [String: BlockBreakChoice]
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

    static func prepare(
        in session: PaginationSession, size: CGSize, margins: WebPaginator.Margins, plan: BlockPaginationPlan,
        latexFlow: Bool, deadline: ContinuousClock.Instant, printProbe: (Bool) async throws -> Data
    ) async throws -> BlockBreakMatches {
        guard let script else { throw WebPaginator.PaginationError.loadFailed("long-blocks") }
        let view = session.webView
        let media = view.mediaType
        view.mediaType = "print"
        defer { view.mediaType = media }
        let printed = margins.wholeColumn(in: size)
        let scale = WebPaginator.printPixelsPerPoint
        let width = floor(size.width - printed.left - printed.right) * scale
        let height = (size.height - margins.top - margins.bottom) * scale
        let prefix = "surimono-block-" + UUID().uuidString.lowercased() + ":"
        var keys: [String] = []
        var matches = BlockBreakMatches()
        if let scope = plan.scope, let identityScript,
            let fingerprints = try await view.evaluateForPrinting(identityScript, until: deadline) as? [String]
        {
            let digests = fingerprints.map { scope + ContentHash.of(Data($0.utf8)).hex }
            let counts = Dictionary(grouping: digests, by: { $0 }).mapValues(\.count)
            keys = digests.map { counts[$0] == 1 ? $0 : "" }
            for key in plan.overrides.keys {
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
                    "overrides": plan.overrides.mapValues(\.rawValue),
                ], until: deadline) as? Int
        guard let count, count > 0 else { return matches }
        // Earlier fragments can move every following block. Re-probe from the same DOM after each actual split.
        // Beyond this bounded number of native prints the remaining rows keep WebKit's own page boundaries.
        var next = 0
        for _ in 0..<12 where next < count {
            let rooms: [Int: Double]
            do {
                let data = try await printProbe(next == 0)
                rooms = try continuationRooms(in: data, prefix: prefix, bottomMargin: margins.bottom)
            } catch WebPaginator.PaginationError.printFailed, WebPaginator.PaginationError.emptyDocument {
                break
            }
            guard let index = rooms.keys.filter({ $0 >= next }).min(), let room = rooms[index] else { break }
            _ = try await view.evaluateForPrinting(
                "globalThis.surimonoFinishBlocks(through, room); return true;",
                arguments: ["through": index, "room": room], until: deadline)
            next = index + 1
        }
        _ = try await view.evaluateForPrinting(
            "globalThis.surimonoFinishBlocks(count, null); delete globalThis.surimonoFinishBlocks; return true;",
            arguments: ["count": count], until: deadline)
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
