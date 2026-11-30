import SurimonoCore

/// Derives the printed navigation and insertions from the already paginated body.
@MainActor
struct FinishedPagePlanning {
    let rows: [(entry: PaperContents.Entry, id: String?)]
    private let pageCount: Int
    private let starts: Set<Int>
    private let insertion: FinishedPagePlan.Notes?

    init(
        pageTexts: [String], facts: DocumentFacts,
        fragmentAnchors: [String: PrintedFragmentLinks.Region],
        bodyHTML: String, settings: RenderSettings, notes: NotePages?, usesRightPages: Bool,
        frontDepth: ReadingDepth?, usesLegacyFront: Bool
    ) {
        pageCount = pageTexts.count
        var headingPages = DocumentOutline.pages(
            of: facts.headings, inPageTexts: pageTexts,
            contentsEntries: facts.visibleContentsEntries
        )
        if frontDepth != nil {
            let listed = Set((facts.leadEntries ?? []).compactMap(\.id))
            for (index, heading) in facts.headings.enumerated() {
                if let id = heading.id, usesLegacyFront || listed.contains(id),
                    let target = fragmentAnchors[id]
                {
                    headingPages[index] = target.page
                }
            }
        }
        let insertion = notes.map {
            FinishedPagePlan.Notes(
                placement: $0.placement, layoutKind: settings.layout.kind,
                bookletBinding: settings.layout.bookletBinding,
                chapterEnds: $0.placement == .chapterEnd
                    ? DocumentOutline.chapterEnds(
                        of: facts.headings, pages: headingPages, inPageTexts: pageTexts)
                    : [])
        }
        let starts =
            usesRightPages
            ? FinishedPagePlan.rightPageStarts(
                headings: facts.headings, pages: headingPages,
                followsHeading: DocumentOutline.headingsUnderHeadings(inHTML: bodyHTML),
                rules: settings.finish.breaks)
            : []
        let rows: [(entry: PaperContents.Entry, id: String?)]
        if let frontDepth {
            if usesLegacyFront {
                rows = PaperContents.legacyRows(
                    headings: facts.headings, pageNumbers: headingPages, depth: frontDepth)
            } else {
                let entries = PaperContents.readerEntries(facts: facts, pageNumbers: headingPages)
                rows = zip(entries, facts.leadEntries ?? []).map { ($0, $1.id) }
            }
        } else {
            rows = []
        }
        self.rows = rows
        self.starts = starts
        self.insertion = insertion
    }

    func plan(contentsPageCount: Int) -> FinishedPagePlan {
        FinishedPagePlan(
            bodyPageCount: pageCount, contentsPageCount: contentsPageCount, rightPageStarts: starts,
            notes: insertion)
    }
}
