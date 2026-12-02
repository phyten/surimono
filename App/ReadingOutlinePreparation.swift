import PDFKit
import SurimonoCore
import SurimonoRendering

/// Reads the structure of the laid-out reading pages. Keeps its cache and task tied to the same PDF.
@MainActor
final class ReadingOutlinePreparation {
    private typealias Cache = (
        source: DocumentSource, proof: ProofMarks, orgReading: OrgReadingSettings, reading: FormatReadingSettings,
        headings: [DocumentHeading],
        statistics: DocumentStatistics, contents: [String], title: String?
    )

    private var cache: Cache?
    private(set) var task: Task<Void, Never>?
    private(set) var document: PDFDocument?
    /// The blocks of the pages the LaTeX compositor laid out in columns, from the same render as `document`.
    private(set) var regions: [Int: [ReadingRegion]] = [:]

    var headings: [DocumentHeading]? { cache?.headings }
    var title: String? { cache?.title }

    func cancel() { task?.cancel() }
    func clearDocument() {
        document = nil
        regions = [:]
    }

    func invalidateCompanions() {
        cancel()
        cache = nil
    }

    func refresh(
        of source: DocumentSource, in prepared: PreparedRender, forReading: Bool, settings: RenderSettings,
        hasCompositeSource: @autoclosure () -> Bool, includesSourceContents: @autoclosure () -> Bool,
        publishStatistics: @escaping (DocumentStatistics) -> Void, publishOutline: @escaping ([OutlineEntry]) -> Void
    ) {
        guard forReading, document !== prepared.logicalDocument else { return }
        document = prepared.logicalDocument
        regions = prepared.facts?.pageRegions ?? [:]
        task?.cancel()
        let document = prepared.logicalDocument
        guard !hasCompositeSource(), source.images == nil, source.children == nil else { return }
        if source.format == .pdf {
            publishOutline(PDFOutlineReader.entries(of: document))
            return
        }
        if let facts = prepared.facts, let entries = facts.beamerOutline {
            publishOutline(entries)
            publishStatistics(facts.statistics)
            return
        }
        guard source.format.isWebRendered else { return }
        let proof = settings.finish.proof
        let org = settings.orgReading
        let reading = settings.readingSettings
        let known =
            cache?.source == source && cache?.proof == proof && cache?.orgReading == org && cache?.reading == reading
            ? cache : nil
        let includesSourceContents = includesSourceContents()
        task = Task { [weak self] in
            let read:
                (
                    headings: [DocumentHeading], statistics: DocumentStatistics,
                    contents: [String], title: String?
                )?
            if let facts = prepared.facts {
                read = (facts.headings, facts.statistics, facts.visibleContentsEntries, facts.title)
            } else if let known {
                read = (known.headings, known.statistics, known.contents, known.title)
            } else {
                read = await Task.detached(priority: .utility) {
                    DocumentRenderer.structureHTML(of: source, proof: proof, orgReading: org, reading: reading).map {
                        (
                            DocumentOutline.headings(inHTML: $0), DocumentStatistics(html: $0),
                            DocumentOutline.sourceContentsEntries(inHTML: $0), DocumentOutline.title(ofHTML: $0)
                        )
                    }
                }.value
            }
            guard !Task.isCancelled, let read else { return }
            self?.cache = (source, proof, org, reading, read.headings, read.statistics, read.contents, read.title)
            publishStatistics(read.statistics)
            // Vertical pages carry their headings' measured pages; their text does not read in order. Columns carry
            // them too, but a heading without an id (a title) is still found in the text.
            let measured = prepared.facts.flatMap { $0.headingPages.isEmpty ? nil : $0 }
            let readsText = measured.map(\.searchesUnmeasuredHeadings) ?? true
            var texts: [String] = []
            for index in 0..<(read.headings.isEmpty || !readsText ? 0 : document.pageCount) {
                texts.append(document.page(at: index)?.string ?? "")
                await Task.yield()
                guard !Task.isCancelled else { return }
            }
            let headings = read.headings
            let pages = texts
            // A table the finish hides is not on the pages, and its lines would be taken from the real headings.
            let contents = includesSourceContents ? read.contents : []
            let entries = await Task.detached(priority: .utility) {
                measured?.outlineEntries(inPageTexts: pages, contentsEntries: contents)
                    ?? DocumentOutline.entries(of: headings, inPageTexts: pages, contentsEntries: contents)
            }.value
            guard !Task.isCancelled else { return }
            publishOutline(entries)
        }
    }
}
