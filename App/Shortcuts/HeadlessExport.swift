import Foundation
import SurimonoCore
import SurimonoRendering

/// Lays a document out on sheets without a window, as the print tray's Export as PDF does, for callers outside the
/// app. It starts from the app's defaults: what a window remembers for a document belongs to that window's reader.
/// Nothing is written beside the document or into the reader's folders: the layout's intermediate files live in the
/// app's temporary directory and are removed, and the PDF is handed back in memory.
struct HeadlessExport {
    struct Failure: Error, Equatable {
        let message: String
    }

    struct Output {
        let data: Data
        let layout: PrintLayout
        /// The name Export as PDF suggests for the same document and layout.
        let fileName: String
    }

    let preferences: AppPreferences
    let library: UserLibrary
    private let renderer: DocumentRenderer

    init(preferences: AppPreferences, library: UserLibrary, renderer: DocumentRenderer = DocumentRenderer()) {
        self.preferences = preferences
        self.library = library
        self.renderer = renderer
    }

    private var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// The names a style answers to: its identifier, its English name, and its name in the app's language.
    func theme(named name: String, format: DocumentFormat? = nil, classStyle: String? = nil) -> PrintTheme? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.themes.first { theme in
            guard theme.isAvailable(for: format, classStyle: classStyle) else { return false }
            // In any language the app speaks, not only the one shown now: a shortcut is written once and may run
            // on a Mac set to another language.
            return ([theme.id, theme.name] + UILanguage.supported.map { theme.displayName(language: $0) }).contains {
                $0.compare(wanted, options: [.caseInsensitive, .widthInsensitive]) == .orderedSame
            }
        }
    }

    func settings(
        format: DocumentFormat, name: String, layoutID: String?, style: String?, source: DocumentSource? = nil
    ) throws
        -> RenderSettings
    {
        let defaults = preferences.openingDefaults(for: format)
        let layoutID = layoutID ?? UserLibrary.classLayout(for: source, renderer: renderer)?.id ?? defaults.layoutID
        let layout = PrintLayout.presets.first { $0.id == layoutID } ?? .a4Single
        let standard = library.themes.first { $0.id == "standard" }
        let classStyle = UserLibrary.classStyle(
            for: source ?? DocumentSource(data: Data(), format: format), renderer: renderer)
        let theme: PrintTheme?
        if let style, format.usesPrintTheme {
            guard let named = self.theme(named: style, format: format, classStyle: classStyle) else {
                throw Failure(
                    message: String(localized: "There is no style named “\(style)”.", table: "Shortcuts"))
            }
            theme = named
        } else {
            let id = library.defaultThemeID(
                preferred: format.usesPrintTheme ? preferences.themeID : "standard", format: format,
                classStyle: classStyle)
            theme = library.themes.first { $0.id == id } ?? standard
        }
        let presetID = format.usesHTMLPreset ? preferences.presetID : "none"
        let preset = library.presets.first { $0.id == presetID } ?? library.presets.first { $0.id == "none" }
        guard let theme, let preset else {
            throw Failure(message: String(localized: "Print styles could not be loaded. Reload them in Settings."))
        }
        var settings = RenderSettings(
            layout: theme.flow == .vertical ? layout.bound(.right) : layout, theme: theme, preset: preset,
            options: preferences.printOptions.defaults(for: format),
            allowsJavaScriptInHTML: preferences.allowsJavaScript,
            textScale: format.usesPrintTheme ? defaults.textScale : 1,
            typeface: format.usesPrintTheme ? preferences.defaultTypeface : .style,
            paperOrientation: preferences.defaultPaperOrientation)
        if format == .org { settings.orgReading.defaults = preferences.orgReadingDefaults ?? .surimono }
        settings.documentName = name
        settings.pageLanguage = language
        settings.splitsTallImages = !defaults.fitsTallImages
        if format.usesPrintTheme {
            settings.finish = defaults.applying(to: preferences.headlessPrintFinish(for: format))
            settings.formatReadingDefaults = preferences.formatReadingDefaults
            let palette = library.codePalette(preferences.defaultCodePaletteID)
            settings.code = CodeStyle(
                palette: palette, lineNumbers: defaults.lineNumbers,
                cutFormat: String(localized: "+%d characters"))
            settings.restrictReadingDefaults(to: [format])
        }
        return settings
    }

    /// `fileURL` only tells the layout where the document's images are; the document is read from `data`.
    func export(
        _ data: Data, fileURL: URL?, format: DocumentFormat, name: String, sourceName: String? = nil,
        layoutID: String? = nil, style: String? = nil
    ) async throws -> Output {
        // An archive is a bundle of images, which only a window puts in order.
        guard format != .zipArchive else {
            throw Failure(
                message: String(localized: "“\(name)” is not a file Surimono can export as a PDF.", table: "Shortcuts"))
        }
        // A file in memory has no URL to tell a source file's language by; its own name does.
        let source = DocumentSource(data: data, fileURL: fileURL, format: format).named(sourceName)
        let settings = try settings(format: format, name: name, layoutID: layoutID, style: style, source: source)
        let result: RenderResult
        do {
            result = try await renderer.render(source, settings: settings)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw Failure(message: DocumentViewModel.message(for: error))
        }
        guard let pdf = result.sheetDocument.dataRepresentation() else {
            throw Failure(message: String(localized: "The PDF could not be exported."))
        }
        return Output(
            data: pdf, layout: result.layout,
            fileName: DocumentViewModel.exportName(
                fileURL: nil, layout: result.layout, language: language, title: name))
    }
}
