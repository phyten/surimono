import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering

/// Owns the source and display PDFs kept alive for PDFKit's delayed tile draws.
@MainActor
struct PaperDocumentRetention {
    /// A displayed copy and its source stay together through PDFKit's document replacement.
    /// Source documents (`PreparedRender.viewDocument`, `ReadingPreview.document`, `ThemeTrial.document`) are
    /// immutable snapshots while cached here and in `ViewPageDocument.contentBottoms`; any document update supplies a
    /// new `PDFDocument` instance.
    /// Published accessibility elements own their text and geometry, so they do not need this pair afterward.
    struct ShownDocument {
        let source: PDFDocument
        let key: ViewPageLayout.DocumentKey?
        let marks: [ChangeMark]
        let furniture: [Int: FurniturePlacement]
        let document: PDFDocument
        // A layout switch leaves the old tiles drawing. Refresh this deadline when either variant leaves the view.
        var keepLayoutTilesUntil: ContinuousClock.Instant?
        #if DEBUG
            var serializedBytes: Int?
        #endif
    }

    // Most recently displayed last, including a copy reused from an earlier layout.
    private(set) var entries: [ShownDocument] = []
    private static let tileDrawingGrace: Duration = .seconds(1)

    func copy(
        for source: PDFDocument, key: ViewPageLayout.DocumentKey, marks: [ChangeMark],
        furniture: [Int: FurniturePlacement]
    ) -> PDFDocument? {
        entries.first {
            $0.source === source && $0.key == key && $0.marks == marks && $0.furniture == furniture
        }?.document
    }

    /// Returns true when a different PDF became current and the window should reschedule retirement.
    mutating func remember(
        _ displayed: PDFDocument, source: PDFDocument, key: ViewPageLayout.DocumentKey?,
        marks: [ChangeMark], furniture: [Int: FurniturePlacement], changesLayout: Bool, now: ContinuousClock.Instant
    ) -> Bool {
        let until = now + Self.tileDrawingGrace
        if let current = entries.indices.last, entries[current].document === displayed {
            if changesLayout { entries[current].keepLayoutTilesUntil = until }
            return false
        }

        // A reload can displace both layouts of the outgoing source before its last spread has finished drawing.
        let outgoingSource = entries.last?.source
        for index in entries.indices.suffix(2) where entries[index].source === outgoingSource {
            if entries[index].keepLayoutTilesUntil != nil
                || (changesLayout && index == entries.count - 1)
            {
                entries[index].keepLayoutTilesUntil = until
            }
        }
        var incoming: ShownDocument
        if let index = entries.firstIndex(where: { $0.document === displayed }) {
            incoming = entries.remove(at: index)
        } else {
            incoming = ShownDocument(
                source: source, key: key, marks: key != nil ? marks : [],
                furniture: key != nil ? furniture : [:], document: displayed)
            #if DEBUG
                if ShownDocumentsProbe.measuresBytes {
                    incoming.serializedBytes = autoreleasepool { displayed.dataRepresentation()?.count }
                }
            #endif
        }
        if changesLayout { incoming.keepLayoutTilesUntil = until }
        entries.append(incoming)
        return true
    }

    func batchesForRetiredTiles(
        now: ContinuousClock.Instant, turning: PDFDocument?
    ) -> [ContinuousClock.Instant: [PDFDocument]] {
        var batches: [ContinuousClock.Instant: [PDFDocument]] = [:]
        for (index, generation) in entries.enumerated() {
            var deadline = generation.keepLayoutTilesUntil ?? now
            if index >= entries.count - 2 || generation.document === turning {
                deadline = max(deadline, now + Self.tileDrawingGrace)
            }
            if deadline > now {
                batches[deadline, default: []].append(contentsOf: [generation.document, generation.source])
            }
        }
        return batches
    }

    mutating func prune(now: ContinuousClock.Instant, turning: PDFDocument?) -> ContinuousClock.Instant? {
        // Keep both sides of the last swap. Alternating single and spread can then reuse both PDFs indefinitely.
        // PDFKit has no public tile-drained callback. A rapid reload after a layout change can evict a third
        // PDF while its pages are still being drawn. Age each such copy independently so a busy window still drains.
        var nextCheck: ContinuousClock.Instant?
        for index in entries.indices.dropLast(2).reversed() {
            var deadline = entries[index].keepLayoutTilesUntil
            if turning === entries[index].document {
                // A slowed or paused page turn can outlive the tile grace period.
                deadline = max(deadline ?? now, now + Self.tileDrawingGrace)
            }
            if let until = deadline, until > now {
                nextCheck = min(nextCheck ?? until, until)
            } else {
                entries.remove(at: index)
            }
        }
        return nextCheck
    }

    mutating func holdDisplayed(_ document: PDFDocument?, now: @autoclosure () -> ContinuousClock.Instant) {
        if let last = entries.indices.last, entries[last].document === document {
            entries[last].keepLayoutTilesUntil = now() + Self.tileDrawingGrace
        }
    }

    mutating func removeAll() {
        entries.removeAll()
    }
}
