import Foundation
import SurimonoCore
import SurimonoFormats

struct LogicalRenderCacheKey: Equatable {
    let source: DocumentSource
    let pageSize: CGSize
    let verticalBooklet: Bool
    let mixesImagePages: Bool
    let theme: PrintTheme?
    let typeface: Typeface?
    let textScale: Double?
    let code: CodeStyle?
    let preset: HTMLCleanupPreset?
    let margins: PageMargins
    let memberReading: FormatReadingChoices
    let memberOpening: [DocumentFormat: MemberOpening]
    let formatReading: FormatReadingChoices
    let formatReadingDefaults: FormatReadingChoices
    let orgReading: OrgReadingSettings?
    let latexComposition: LaTeXComposition
    let usesDocumentWidth: Bool
    let allowsJavaScript: Bool
    let smartRemoval: SmartRemovalRequest?
    let opensDetails: Bool
    let slides: SlidePrintRequest?
    let binderStartsOnFront: Bool
    let splitsTallImages: Bool
    let binderOrientation: PaperOrientation?
    let binderLayout: PrintLayout?
    let tableHeaderOverrides: [String: Bool]
    let binderRepeatsTableHeaders: Bool?
    let blockBreakOverrides: [String: BlockBreakChoice]
    let blockScope: String?
    let finish: PrintFinish?
    let usesRightPages: Bool
    let mirrorsMargins: Bool
    let rightBound: Bool
    let contentsLanguage: String?
    let hasNotes: Bool
    /// A text numbers its contents and places its blanks knowing where the notes go.
    let textNotes: FinishedPagePlan.Notes?

    /// Build a key from the already resolved settings. Sheet imposition and its cache stay with the renderer.
    @MainActor
    static func resolved(
        for source: DocumentSource, settings: RenderSettings, pageSize: CGSize, margins: PageMargins,
        imagePageSizes: [CGSize]?, documentFormats: @autoclosure () -> Set<DocumentFormat>
    ) -> Self {
        let isThemed = source.children == nil && source.format.usesPrintTheme
        let isPlainPDF = source.format == .pdf && source.children == nil
        return Self(
            source: source, pageSize: isPlainPDF ? .zero : pageSize,
            verticalBooklet: settings.theme.flow == .vertical && settings.theme.supports(source.format)
                && settings.layout.kind == .booklet,
            mixesImagePages: source.format == .image && settings.usesPerPageOrientation
                && Set(imagePageSizes?.map { $0.width > $0.height } ?? []).count > 1,
            theme: source.children != nil || source.format.usesPrintTheme ? settings.theme : nil,
            typeface: source.children != nil || isThemed ? settings.typeface : nil,
            textScale: source.children != nil || source.format.usesPrintTheme ? settings.textScale : nil,
            code: source.children != nil || source.format.usesPrintTheme ? settings.code : nil,
            preset: source.children != nil || source.format.usesHTMLPreset ? settings.preset : nil,
            margins: isPlainPDF ? .zero : margins,
            memberReading: settings.memberReading, memberOpening: settings.memberOpening,
            formatReading: settings.formatReading, formatReadingDefaults: settings.formatReadingDefaults,
            orgReading: source.format == .org || source.children != nil ? settings.orgReading : nil,
            latexComposition: settings.latexComposition,
            usesDocumentWidth: source.format == .latex
                && (settings.theme.formats == [.latex]
                    || settings.options.latexMargins?.applies(to: settings.theme) == true),
            allowsJavaScript: source.children != nil
                ? settings.allowsJavaScriptInHTML : source.allowsJavaScript(settings),
            smartRemoval: source.format == .html ? settings.smartRemoval : nil,
            opensDetails: source.format == .html && settings.opensDetails,
            slides: source.format == .html ? settings.slides : nil,
            binderStartsOnFront: source.children != nil && settings.binderStartsOnFront,
            // A binder hands the choice to its image children, so its own pages depend on it too.
            splitsTallImages: settings.splitsTallImages && documentFormats().contains(.image),
            binderOrientation: source.children == nil ? nil : settings.paperOrientation,
            binderLayout: source.children == nil ? nil : settings.layout,
            tableHeaderOverrides: isThemed || source.children != nil ? settings.tableHeaderOverrides : [:],
            binderRepeatsTableHeaders: source.children != nil ? settings.finish.breaks.repeatsTableHeaders : nil,
            blockBreakOverrides: isThemed || source.children != nil ? settings.blockBreakOverrides : [:],
            blockScope: isThemed ? settings.blockScope : nil,
            finish: isThemed ? settings.finish : nil,
            usesRightPages: isThemed && settings.layout.hasFacingPages && settings.finish.breaks.usesRightPages,
            mirrorsMargins: !isPlainPDF && source.children == nil
                && settings.layout.mirrorsMargins(options: settings.options),
            rightBound: !isPlainPDF && settings.layout.mirrorsMargins(options: settings.options)
                && settings.layout.isRightBound,
            contentsLanguage: isThemed
                && (settings.finish.contents.placement == .page || settings.finish.links == .endnotes)
                ? settings.pageLanguage : nil,
            hasNotes: settings.activeNotes != nil,
            textNotes: isThemed
                ? settings.activeNotes.map {
                    FinishedPagePlan.Notes(
                        placement: $0.placement, layoutKind: settings.layout.kind,
                        bookletBinding: settings.layout.bookletBinding)
                } : nil)
    }
}
