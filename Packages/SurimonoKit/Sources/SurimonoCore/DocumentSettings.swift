import CoreGraphics
import Foundation

/// Settings remembered for one document, keyed by the hash of its content rather than its name. Every field is
/// optional: an absent field falls back to the current default, and records written by another version still decode.
public struct DocumentSettings: Codable, Equatable, Sendable {
    public struct SmartRemoval: Codable, Equatable, Sendable {
        public var isEnabled: Bool
        /// Detected parts the user chose to keep, by their stable identifiers.
        public var keptIDs: [String]

        public init(isEnabled: Bool, keptIDs: [String] = []) {
            self.isEnabled = isEnabled
            self.keptIDs = keptIDs
        }

        private enum CodingKeys: String, CodingKey { case isEnabled, keptIDs }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            isEnabled = try values.decode(Bool.self, forKey: .isEnabled)
            keptIDs = try values.decodeIfPresent([String].self, forKey: .keptIDs) ?? []
        }
    }

    public struct ContentsPanel: Codable, Equatable, Sendable {
        public enum Tab: String, Codable, Sendable { case contents, pages, prose }
        public var isOpen: Bool?
        public var width: Double?
        public var tab: Tab?

        public init() {}
    }

    public var documentFormatPresets: [String: AppliedFormatPreset] = [:]
    public var binderUsesFormatNumbers: Bool?
    public var localOpening: [String: [String: String]] = [:]
    /// Explicit page-break choices for identified source blocks in this document only.
    public var blockBreakOverrides: [String: BlockBreakChoice] = [:]
    public var tableHeaderOverrides: [String: Bool] = [:]
    public var formatReading: FormatReadingChoices
    public var orgReading: OrgDocumentReadingSettings?
    public var contentsPanel: ContentsPanel?
    public var view: ViewOptions?
    /// The kind of document whose default gave the page turn in `view`, when the reader never chose one. The kind can
    /// be known better later (a deck whose class comes from a file the app may read once the folder is allowed); a
    /// document then of another kind takes that kind's default. Nil, as in every record before the key existed, is a
    /// page turn the reader chose, which always stays.
    public var transitionFollowsKind: ViewDefaultsContext.Kind?
    /// Magnification relative to fitting the current page or spread into the window.
    public var zoom: Double?
    /// The view mode's content size in points.
    public var windowSize: CGSize?
    public var layoutID: String?
    /// Null keeps the reading-direction default; an absent key belongs to a legacy left-bound record.
    public var bookletBinding: BookletBinding?
    public var paperOrientation: PaperOrientation?
    public var latexComposition: LaTeXComposition?
    public var themeID: String?
    /// An axis of its own: it stays when the theme changes. `CodePalette.matchesStyleID` follows the theme.
    public var codePaletteID: String?
    public var codeBlock: CodeBlockOptions?
    /// Older records use the style's own fonts, even if the app default has since changed.
    public var typeface: Typeface?
    /// Explicit inheritance. Older records without either key keep the style font.
    public var followsDefaultTypeface: Bool?
    public var textScale: Double?
    public var presetID: String?
    public var smartRemoval: SmartRemoval?
    public var printOptions: PrintOptions?
    public var printFinish: PrintFinish?
    /// SHA-256 digests (lowercase hex) of the images in their display order.
    public var imageOrder: [String]?
    public var binderOrder: [String]?
    public var binderStartsOnFront: Bool?
    /// Whether an HTML document shows as a live web page or as paper.
    public var htmlPresentation: HTMLPresentation?
    /// The reader said the live page is not a slide deck, although it looks like one.
    public var ignoresSlides: Bool?
    /// Nil follows the app-wide default.
    public var bandVisibility: BandVisibility?
    /// Nil is no note pages, which is what every record before them printed.
    public var notes: NotePages?
    /// Nil is every page, which is what every record before the choice existed printed.
    public var pageRange: PageRange?
    /// The reader's marks, kept with the settings because both follow the content, not the file's name.
    public var bookmarks: Bookmarks?

    public init(
        view: ViewOptions? = nil, zoom: Double? = nil, windowSize: CGSize? = nil, layoutID: String? = nil,
        themeID: String? = nil, textScale: Double? = nil, typeface: Typeface? = nil, presetID: String? = nil,
        smartRemoval: SmartRemoval? = nil,
        printOptions: PrintOptions? = nil, imageOrder: [String]? = nil, paperOrientation: PaperOrientation? = nil,
        htmlPresentation: HTMLPresentation? = nil, ignoresSlides: Bool? = nil,
        binderOrder: [String]? = nil, binderStartsOnFront: Bool? = nil, printFinish: PrintFinish? = nil,
        codePaletteID: String? = nil, codeBlock: CodeBlockOptions? = nil, bandVisibility: BandVisibility? = nil,
        notes: NotePages? = nil, bookletBinding: BookletBinding? = nil,
        pageRange: PageRange? = nil, bookmarks: Bookmarks? = nil, latexComposition: LaTeXComposition? = nil,
        contentsPanel: ContentsPanel? = nil, orgReading: OrgDocumentReadingSettings? = nil,
        formatReading: FormatReadingChoices = .init(), transitionFollowsKind: ViewDefaultsContext.Kind? = nil,
        followsDefaultTypeface: Bool? = nil
    ) {
        self.transitionFollowsKind = transitionFollowsKind
        self.formatReading = formatReading
        self.orgReading = orgReading
        self.contentsPanel = contentsPanel
        self.view = view
        self.zoom = zoom
        self.windowSize = windowSize
        self.layoutID = layoutID
        self.bookletBinding = bookletBinding
        self.paperOrientation = paperOrientation
        self.latexComposition = latexComposition
        self.themeID = themeID
        self.codePaletteID = codePaletteID
        self.codeBlock = codeBlock
        self.typeface = typeface
        self.followsDefaultTypeface = followsDefaultTypeface
        self.textScale = textScale
        self.presetID = presetID
        self.smartRemoval = smartRemoval
        self.printOptions = printOptions.map { StoredPrintOptions($0).options }
        self.printFinish = printFinish
        self.imageOrder = imageOrder
        self.binderOrder = binderOrder
        self.binderStartsOnFront = binderStartsOnFront
        self.htmlPresentation = htmlPresentation
        self.ignoresSlides = ignoresSlides
        self.bandVisibility = bandVisibility
        self.notes = notes
        self.pageRange = pageRange
        self.bookmarks = bookmarks
    }

    private enum CodingKeys: String, CodingKey {
        case contentsPanel, orgReading, formatReading, localOpening, binderUsesFormatNumbers, documentFormatPresets
        case view, transitionFollowsKind, zoom, windowSize, paperOrientation, layoutID, themeID, textScale,
            typeface, followsDefaultTypeface, presetID, smartRemoval,
            printOptions, printFinish, imageOrder
        case htmlPresentation, ignoresSlides, binderOrder, binderStartsOnFront, codePaletteID, codeBlock
        case tableHeaderOverrides
        case blockBreakOverrides, latexComposition, bandVisibility, paperSeries, notes, bookletBinding, pageRange,
            bookmarks
    }

    // Rotation belongs to the printer. Keep the old field readable without carrying it into document records.
    private struct StoredPrintOptions: Codable {
        var options: PrintOptions

        init(_ options: PrintOptions) {
            self.options = options
            self.options.rotatesBackSides = false
        }

        init(from decoder: any Decoder) throws {
            self.init(try PrintOptions(from: decoder))
        }

        func encode(to encoder: any Encoder) throws { try options.encode(to: encoder) }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(binderUsesFormatNumbers, forKey: .binderUsesFormatNumbers)
        if !documentFormatPresets.isEmpty { try values.encode(documentFormatPresets, forKey: .documentFormatPresets) }
        if !localOpening.isEmpty { try values.encode(localOpening, forKey: .localOpening) }
        if !tableHeaderOverrides.isEmpty { try values.encode(tableHeaderOverrides, forKey: .tableHeaderOverrides) }
        if !blockBreakOverrides.isEmpty { try values.encode(blockBreakOverrides, forKey: .blockBreakOverrides) }
        if !formatReading.isEmpty { try values.encode(formatReading, forKey: .formatReading) }
        if let orgReading, orgReading != .init() { try values.encode(orgReading, forKey: .orgReading) }
        try values.encodeIfPresent(contentsPanel, forKey: .contentsPanel)
        try values.encodeIfPresent(view, forKey: .view)
        try values.encodeIfPresent(transitionFollowsKind, forKey: .transitionFollowsKind)
        try values.encodeIfPresent(zoom, forKey: .zoom)
        try values.encodeIfPresent(windowSize, forKey: .windowSize)
        try values.encodeIfPresent(layoutID, forKey: .layoutID)
        try values.encode(bookletBinding, forKey: .bookletBinding)
        try values.encodeIfPresent(paperOrientation, forKey: .paperOrientation)
        try values.encodeIfPresent(latexComposition, forKey: .latexComposition)
        try values.encodeIfPresent(themeID, forKey: .themeID)
        try values.encodeIfPresent(codePaletteID, forKey: .codePaletteID)
        try values.encodeIfPresent(codeBlock, forKey: .codeBlock)
        try values.encodeIfPresent(typeface, forKey: .typeface)
        try values.encodeIfPresent(followsDefaultTypeface, forKey: .followsDefaultTypeface)
        try values.encodeIfPresent(textScale, forKey: .textScale)
        try values.encodeIfPresent(presetID, forKey: .presetID)
        try values.encodeIfPresent(smartRemoval, forKey: .smartRemoval)
        try values.encodeIfPresent(imageOrder, forKey: .imageOrder)
        try values.encodeIfPresent(binderOrder, forKey: .binderOrder)
        try values.encodeIfPresent(binderStartsOnFront, forKey: .binderStartsOnFront)
        try values.encodeIfPresent(htmlPresentation, forKey: .htmlPresentation)
        try values.encodeIfPresent(ignoresSlides, forKey: .ignoresSlides)
        try values.encodeIfPresent(bandVisibility, forKey: .bandVisibility)
        try values.encodeIfPresent(notes, forKey: .notes)
        try values.encodeIfPresent(pageRange, forKey: .pageRange)
        if let bookmarks, !bookmarks.isEmpty { try values.encode(bookmarks, forKey: .bookmarks) }
        try values.encodeIfPresent(printOptions.map(StoredPrintOptions.init), forKey: .printOptions)
        try values.encodeIfPresent(printFinish, forKey: .printFinish)
    }

    /// Decodes each field on its own, so a value this version cannot read (such as a transition added later) falls
    /// back to the default instead of discarding the rest of the record.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func field<Value: Decodable>(_ type: Value.Type, _ key: CodingKeys) -> Value? {
            try? values.decodeIfPresent(type, forKey: key)
        }
        binderUsesFormatNumbers = field(Bool.self, .binderUsesFormatNumbers)
        struct PresetEntry: Decodable {
            var value: AppliedFormatPreset?
            init(from decoder: Decoder) { value = try? AppliedFormatPreset(from: decoder) }
        }
        documentFormatPresets =
            field([String: PresetEntry].self, .documentFormatPresets)?.compactMapValues(\.value) ?? [:]
        localOpening = field([String: [String: String]].self, .localOpening) ?? [:]
        tableHeaderOverrides = field([String: Bool].self, .tableHeaderOverrides) ?? [:]
        blockBreakOverrides = field([String: BlockBreakChoice].self, .blockBreakOverrides) ?? [:]
        formatReading = field(FormatReadingChoices.self, .formatReading) ?? .init()
        orgReading = field(OrgDocumentReadingSettings.self, .orgReading)
        contentsPanel = field(ContentsPanel.self, .contentsPanel)
        view = field(ViewOptions.self, .view)
        transitionFollowsKind = field(ViewDefaultsContext.Kind.self, .transitionFollowsKind)
        zoom = field(Double.self, .zoom)
        windowSize = field(CGSize.self, .windowSize)
        layoutID = field(String.self, .layoutID)
        bookletBinding =
            (try? values.decodeNil(forKey: .bookletBinding)) == true
            ? nil : field(BookletBinding.self, .bookletBinding) ?? .left
        paperOrientation = field(PaperOrientation.self, .paperOrientation)
        latexComposition = field(LaTeXComposition.self, .latexComposition)
        themeID = field(String.self, .themeID)
        codePaletteID = field(String.self, .codePaletteID)
        codeBlock = field(CodeBlockOptions.self, .codeBlock)
        typeface = field(Typeface.self, .typeface)
        followsDefaultTypeface = field(Bool.self, .followsDefaultTypeface)
        textScale = field(Double.self, .textScale)
        presetID = field(String.self, .presetID)
        smartRemoval = field(SmartRemoval.self, .smartRemoval)
        printOptions = field(StoredPrintOptions.self, .printOptions)?.options
        printFinish = field(PrintFinish.self, .printFinish)
        imageOrder = field([String].self, .imageOrder)
        binderOrder = field([String].self, .binderOrder)
        binderStartsOnFront = field(Bool.self, .binderStartsOnFront)
        htmlPresentation = field(HTMLPresentation.self, .htmlPresentation)
        ignoresSlides = field(Bool.self, .ignoresSlides)
        bandVisibility = field(BandVisibility.self, .bandVisibility)
        // The legacy view-only series no longer overrides the document's print layout.
        _ = field(String.self, .paperSeries)
        notes = field(NotePages.self, .notes)
        pageRange = field(PageRange.self, .pageRange)
        bookmarks = field(Bookmarks.self, .bookmarks)
    }
}

public enum ImageOrder {
    /// Restores a saved order by image content, so renamed or moved copies keep their places. Returns nil unless
    /// the saved digests describe exactly the same images, counting duplicates.
    public static func apply<Item>(_ savedOrder: [String], to items: [Item], digest: (Item) -> String) -> [Item]? {
        guard savedOrder.count == items.count else { return nil }
        var waiting: [String: [Item]] = [:]
        for item in items { waiting[digest(item), default: []].append(item) }
        var ordered: [Item] = []
        ordered.reserveCapacity(items.count)
        for key in savedOrder {
            guard var candidates = waiting[key], !candidates.isEmpty else { return nil }
            // Identical images keep their current relative order.
            ordered.append(candidates.removeFirst())
            waiting[key] = candidates
        }
        return ordered
    }
}
