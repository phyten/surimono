import SurimonoCore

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
