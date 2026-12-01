import Foundation

package struct LaTeXClassRequest: Equatable, Sendable {
    let name: String
    let options: [String]

    init(name: String, options: [String]) {
        self.name = name
        self.options = options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}

// Body commands can change the working column count, language and furniture independently of the class line.
package struct LaTeXClassProfile: Equatable, Sendable {
    enum TitlePage: Equatable, Sendable {
        case inline, separate, unmodelled

        var isSeparate: Bool? {
            switch self {
            case .inline: false
            case .separate: true
            case .unmodelled: nil
            }
        }
    }

    enum OpeningSide: String, Equatable, Sendable {
        case any = "page"
        case right, left
    }

    struct BookMatter: Equatable, Sendable {
        /// Where \backmatter starts: \cleardoublepage under openright in two-sided print, \clearpage otherwise.
        var backOpening: OpeningSide
        /// Whether \frontmatter and \backmatter stop numbering chapters (book.cls's \@mainmatterfalse). amsbook's
        /// matter commands leave its chapter counter alone.
        var unnumbersChapters: Bool
    }

    struct ContentsMeasure: Equatable, Sendable {
        var dotSeparationMu: Double? = 4.5
        var pageNumberWidth = "1.55em"
        var rightMargin = "2.55em"
        /// ltjsarticle sets a section's page number at the start of its box; jsarticle and bxjsarticle end it.
        var startsSectionPageNumber = false

        var attributes: String {
            let start = startsSectionPageNumber ? " data-latex-section-page-start" : ""
            var measure = self
            measure.startsSectionPageNumber = false
            guard measure != Self() else { return start }
            var values = ["--latex-toc-page-width: " + pageNumberWidth, "--latex-toc-right-margin: " + rightMargin]
            if let dotSeparationMu { values.append("--latex-toc-dotsep: " + LaTeXPageSettings.number(dotSeparationMu)) }
            let undotted = dotSeparationMu == nil ? " data-latex-undotted" : ""
            return start + undotted + " style=\"" + values.joined(separator: "; ") + "\""
        }
    }

    struct Structure: Equatable, Sendable {
        var isVertical = false
        // A chapterless class can declare an opening side without introducing book matter or chapter breaks.
        var declaredOpening: OpeningSide?
        var offersCompositionChoice = false
        var hasChapters = false
        var bookOpening: OpeningSide?
        // \frontmatter, \mainmatter and \backmatter of a book class: these clear to a new page and can
        // change numbering even when the class does not use the book chapter layout.
        var bookMatter: BookMatter?
        var backMatterOpensRight = false
        var readsMatterOptions = false
        var contentsMeasure = ContentsMeasure()
        var contentsDepth: Int?
        var formatsContentsChapterNames = false
        var titlePage = TitlePage.unmodelled
        // Differs from journalStyle today; kept apart until each consumer is checked against real LaTeX.
        var columns = 1
        // Differs from typography.usesJapaneseStyle today; kept apart until each consumer is checked against real LaTeX.
        var contents = ContentsStyle.plain
        var usesJSArticleHeadings: Bool { contents == .sectionTitle }
        var usesJSChapterSpacing: Bool { contents == .chapterMarks }
        var usesNativeCJKHeadings = false
        var usesTraditionalJapaneseNames = false
    }

    enum ChapterLabel: Equatable, Sendable {
        case localized, bareNumber, spacedJapaneseNumber, traditionalJapaneseNumber
    }

    enum BibliographyHeading: Equatable, Sendable {
        case inherited, section, chapter, rule, none
    }

    enum ContentsStyle: Equatable, Sendable {
        case plain, sectionTitle, chapterMarks
    }

    enum EndDots: Equatable, Sendable { case never, automatic, always }

    enum HeadingCounterForm: Equatable, Sendable { case decimal, spacedHierarchy, parenthesizedParagraph }

    struct Headings: Equatable, Sendable {
        var numberingDepth: Int?
        var groupsParagraphsAtThirdLevel = false
        var displayParagraphs = false
        var sectionDot = false
        var counterForm = HeadingCounterForm.decimal
        var endDots = EndDots.never
        var chapterLabel = ChapterLabel.localized
        var runningNumberSeparator = " "
        var readsParagraphMark = false
        // Chapter classes read the mark but supply no default glyph; kept apart until each consumer is checked against real LaTeX.
        var defaultParagraphMark: String?
        var labelsAppendixSection = false
        var wrapsChapterTitle = false
        // Chapter labels also apply to chapterless jlreq; kept apart until each consumer is checked against real LaTeX.
        var emptyPartPage = false
        // AMS and jlreq mark headings without enabling grid flow; kept apart until each consumer is checked against real LaTeX.
        var marksHeadingLevel = false
        var distributesShortTitles = false
        var smallCapsSections = false
        var navigationOnlySections = false
        var readsElementFonts = false
        var readsChapterStyle = false
        var unprefixedChapterCounters = false
        var bibliography = BibliographyHeading.inherited
    }

    enum SocietyTitle: String, Equatable, Sendable {
        case bilingualJournal, insetBilingual, framedPaper
    }

    struct TitleBlock: Equatable, Sendable {
        var societyLayout: SocietyTitle?
        var englishInTitle = false
        var datesAtEnd = false
        var inColumn = false
        var yearOffset = 1959
        var paperTypeLabel = ""
        var journalName = ""
        var omitsEnglishSupplement = false
        var keywordSeparator = ", "
        // IEEE options may disable the journal style alone; kept apart until each consumer is checked against real LaTeX.
        var defaultKeywordLabel = "Keywords:"
        var usesAffiliationLabels = false
        /// AASTeX sets the title, authors and affiliations when the abstract begins, without `\maketitle`.
        var printsAtAbstract = false
        /// LIPIcs takes each author as five groups: name, affiliation, email, ORCID and funding.
        var fiveFieldAuthors = false
        var readsShortInstitute = false
        // REVTeX accepts supplied dates in journal front matter; kept apart until each consumer is checked against real LaTeX.
        var includesDate = true
        var notesOnVerso = false
        var uprightClassificationYear = false
        var noteDateLabel = "Received by the editors"
        var writesAuthorMarks = false
        var writesRunningMarks = false
        // The title block also requests empty for amsbook; kept apart until each consumer is checked against real LaTeX.
        var pageStyle: String?
    }

    enum Correspondence: Equatable, Sendable {
        case none, letter, curriculumVitae
    }

    enum CaptionSkip: Equatable, Sendable {
        case inherited, fiveScaledPoints, halfBaseline
    }

    enum StandardMeasure: Equatable, Sendable {
        case inherited, doubleColumn, bookOffsets, letterOffsets, traditionalArticle, traditionalBook
    }

    enum LayoutRule: Equatable, Sendable {
        case typeArea, ruledBook
        case ams(footSkip: Double)
        case exam, characterGrid
        case scaledGrid(scale: Double, bookMeasure: Bool, centersFurniture: Bool)
        case standard(StandardMeasure)
    }

    enum BaselineTable: Equatable, Sendable {
        case standard
        case scaled(magnification: Double, smallBelow: Double)
        case characterGrid, ams, traditional
    }

    enum FootnoteForm: Equatable, Sendable { case number, japaneseNote, repeatedStar }
    enum EnumerationLabels: Equatable, Sendable { case standard, parentheses, wideParentheses, periods }

    struct Body: Equatable, Sendable {
        var footnoteForm = FootnoteForm.number
        var enumLabels = EnumerationLabels.standard
        var usesLatinModernBullet = false
        var referenceName: String?
        var figName: String?
        var citationListSeparator: String?
        var citationRangeSeparator: String?
        var correspondence = Correspondence.none
        var readsQuestions = false
        var readsFrames = false
        var numbersCaptions = true
        var equationNumberOnLeft = false
        // Both APS modes use a bibliography rule, only preprint sizes figure rules naturally; kept apart until each consumer is checked against real LaTeX.
        var naturalRuleHeight = false
        var composesLatinParagraphs = false
        var usesSloppyLineBreaking = false
        var lineContexts: LaTeXLineContexts?
        var startsBibliographyBlocksAsParagraphs = false
        var usesSizeFileGlue = false
        var usesListingDesignSize = false
        // Unstyled captions consult the body language; kept apart until each consumer is checked against real LaTeX.
        var styledCaptionSeparator: String?
        var captionSeparator: String?
        var untranslatedProofName: String?
        var usesJapanesePunctuationMetrics = false
        var asteriskFootnotes = false
        var proceedingsTheoremStyle = false
        var spacesLinkedCounters = false
        var captionSkip = CaptionSkip.inherited
        var naturalTableCaptionHeight = false
        var usesScaledTableMetrics = false
        var alignsDisplayRows = false
        var hangsPlainCaptions = false
        var alignsHangingCaptions = false
        /// Astronomy classes define `\apj`, `\mnras` and the other journal abbreviations that bibliographies use.
        var providesJournalAbbreviations = false
        /// The class loads natbib itself, so its author-year citations work without `\usepackage{natbib}`.
        var loadsNatbib = false
    }

    enum Paper: String, Equatable, Sendable {
        case a4 = "a4paper"
        case letter = "letterpaper"
        case jisB5, journalTrim

        var millimetres: (Double, Double) {
            switch self {
            case .a4: (210, 297)
            case .letter: (215.9, 279.4)
            case .jisB5: (182, 257)
            case .journalTrim: (210, 280)
            }
        }
    }

    enum PaperOptions: Equatable, Sendable {
        case standard, keyed, japanese
    }

    struct Page: Equatable, Sendable {
        var slideSize: CGSize?
        var slideFontSize = 10.95
        var handout = false
        var slideAlignment = "c"
        var fixedGrid: PublicationGrid?
        var layoutRule = LayoutRule.standard(.inherited)
        var paperOptions = PaperOptions.standard
        var defaultPaper = Paper.letter
        // A publication format can prescribe a trim even without a paper option in the manuscript.
        var setsOutputPaper = false
        var forcedPaper: Paper?
        // Differs from pageStyle.twoSidedFields today; kept apart until each consumer is checked against real LaTeX.
        var twoSidedBox = false
        var usesFixedClassOrigin = false
        var usesTypeArea: Bool { layoutRule == .typeArea }
        // Differs from forcedPaper today; kept apart until each consumer is checked against real LaTeX.
        var usesAMSA4Layout = false
        var publication: LaTeXPublicationLayout?
    }

    struct Typography: Equatable, Sendable {
        var defaultMainFont: String?
        /// The class loads a Times text package itself, as the `times` package would (elsarticle's `times`).
        var loadsTimes = false
        var usesJapaneseStyle = false
        var mainLanguage = "en"
        var pointSize = 10
        var baselineTable = BaselineTable.standard
        var selectsParagraphPitch = false
        // Heading glue, list skips and contents entries follow the horizontal jclasses size files.
        var followsJClassesSizeFiles = false
        // Heading faces extend to prefix-only classes, unlike the scaled body face; kept apart until each consumer is checked against real LaTeX.
        var selectsGothicHeadings = false
        var prefersHiraginoSansW4 = false
        var usesScaledBodyFont = false
        var spacingDesignSize: Int?
        var jsMagnification: Double?
    }

    enum RunningStyle: Equatable, Sendable {
        case plain
        case ams(fontSize: Double)
        case markedBook(numberInHead: Bool, ruled: Bool)
        /// Vertical classes set their yoko furniture above the text. The number goes in the
        /// middle, or on the outer side of a page, which is the left of a recto in a right-bound book.
        case verticalHead(outer: Bool, marks: Bool)
        case exam, empty, runningHeads
        case journalIssueLine, ruledArticleType, outerHeadNumber, technicalReportNotice
        case journalReportTitle(bilingual: Bool)
    }

    struct PageStyle: Equatable, Sendable {
        var running = RunningStyle.plain
        var journalDOIPrefix: String?
        var runningArticleType: String?
        var japanesePlain = false
        // Differs from page.twoSidedBox today; kept apart until each consumer is checked against real LaTeX.
        var twoSidedFields = false
        // Differs from twoSidedFields today; kept apart until each consumer is checked against real LaTeX.
        var twoSidedNumbers = false
        var hidesTitlePageNumber = false
        /// A page inserted to open on a recto keeps the current page style, as LaTeX's own \cleardoublepage
        /// leaves it (book.cls, report.cls and the CTeX classes that load them). Other book classes clear to an
        /// empty page. The page after a part is empty in every class.
        var blankPagesKeepStyle = false
    }

    enum FrontMatter: Equatable, Sendable {
        case standard, journal
    }

    package enum Style: Equatable, Sendable {
        case japanese, chaptered, sectioned
    }

    package var bookOpeningSide: String? { structure.bookOpening?.rawValue }

    package var defaultStyle: Style {
        if typography.usesJapaneseStyle { return .japanese }
        return structure.hasChapters ? .chaptered : .sectioned
    }

    let name: String
    let displayName: LaTeXRecognition.Name?
    let id: LaTeXClassID
    let headings: Headings
    let titleBlock: TitleBlock
    let body: Body
    // Prefix matches select Japanese typography without the grid flow; kept apart until each consumer is checked against real LaTeX.
    package let usesGridFlow: Bool
    let structure: Structure
    let page: Page
    let typography: Typography
    let pageStyle: PageStyle
    // Differs from frontMatter and page.publication today; kept apart until each consumer is checked against real LaTeX.
    let journalStyle: LaTeXJournalStyle?
    let frontMatter: FrontMatter
    let classCommands: Set<String>
    let initialBookStyle: LaTeXBookStyle
    /// Read for its meaning in the generic layout; see `LaTeXRecognition.interpreted`.
    var readsMeaningOnly = false
}
