import SurimonoCore

/// Opening choices retain their provenance even when an older record explicitly stores today's default.
struct DocumentOpeningSettings {
    struct Field<Value> {
        var inherited: Value
        var choice: Value?
        var value: Value { choice ?? inherited }
    }

    var hasStoredView = false
    var layout: Field<String>
    var scale: Field<Double>
    var finish: Field<PrintFinish>

    init(layout: String, scale: Double, finish: PrintFinish) {
        self.layout = Field(inherited: layout)
        self.scale = Field(inherited: scale)
        self.finish = Field(inherited: finish)
    }

    func record(from settings: DocumentSettings) -> DocumentSettings {
        var record = settings
        record.layoutID = layout.choice
        if record.textScale != nil { record.textScale = scale.choice }
        if record.printFinish != nil { record.printFinish = finish.choice }
        return record
    }

    mutating func inherit(_ defaults: DocumentSettings, followingUnchangedBreaks: Bool = false) {
        if let id = defaults.layoutID { layout.inherited = id }
        if let size = defaults.textScale { scale.inherited = TextScale.clamped(size) }
        guard let settings = defaults.printFinish else { return }
        if followingUnchangedBreaks, var edited = finish.choice {
            // An edit to another part of the finish does not choose the old format's break rules.
            if edited.breaks.keepsTablesWhole == finish.inherited.breaks.keepsTablesWhole {
                edited.breaks.keepsTablesWhole = settings.breaks.keepsTablesWhole
            }
            if edited.breaks.keepsCodeBlocksWhole == finish.inherited.breaks.keepsCodeBlocksWhole {
                edited.breaks.keepsCodeBlocksWhole = settings.breaks.keepsCodeBlocksWhole
            }
            if edited.breaks.keepsHeadingsWithText == finish.inherited.breaks.keepsHeadingsWithText {
                edited.breaks.keepsHeadingsWithText = settings.breaks.keepsHeadingsWithText
            }
            finish.choice = edited
        }
        finish.inherited = settings
    }
}

/// Projects the live choices to the document record, without owning storage, window size, or restore behavior.
enum RememberedDocumentSettings {
    struct Context {
        let format: DocumentFormat
        let hasBinder: Bool
        let usesPrintTheme: Bool
        let usesHTMLPreset: Bool
        let usesHTMLPresentation: Bool
        let finishAppliesToText: Bool
        let offersNotes: Bool
        let defaultBandVisibility: BandVisibility
    }

    static func project(_ values: DocumentSettings, context: Context) -> DocumentSettings {
        var record = values
        record.zoom = values.zoom.map { ($0 * 100).rounded() / 100 }
        if !context.usesPrintTheme {
            record.themeID = nil
            record.textScale = nil
            record.typeface = nil
            record.codePaletteID = nil
            record.codeBlock = nil
        } else if values.typeface == .style {
            record.typeface = nil
        }
        if !context.usesHTMLPreset { record.presetID = nil }
        if context.format != .html
            || (values.smartRemoval?.isEnabled == false && values.smartRemoval?.keptIDs.isEmpty == true)
        {
            record.smartRemoval = nil
        }
        if !context.usesHTMLPresentation { record.htmlPresentation = nil }
        if !context.usesHTMLPresentation || values.ignoresSlides != true { record.ignoresSlides = nil }
        if !context.hasBinder { record.binderStartsOnFront = nil }
        if !context.finishAppliesToText { record.printFinish = nil }
        if values.bandVisibility == context.defaultBandVisibility { record.bandVisibility = nil }
        if !context.offersNotes || values.notes == NotePages() { record.notes = nil }
        if values.pageRange?.isAll == true { record.pageRange = nil }
        if values.bookmarks?.isEmpty == true { record.bookmarks = nil }
        if context.format != .latex || values.latexComposition == .document { record.latexComposition = nil }
        if values.contentsPanel == DocumentSettings.ContentsPanel() { record.contentsPanel = nil }
        if (context.format != .org && !context.hasBinder) || values.orgReading == OrgDocumentReadingSettings() {
            record.orgReading = nil
        }
        return record
    }
}
