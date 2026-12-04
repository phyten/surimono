import Foundation
import SurimonoCore

/// Defaults for a newly opened format, below the manuscript's instructions and saved document settings.
enum FormatDefaultOption: String, CaseIterable {
    case pageTurn, printLayout, textSize, blockNumbers, keepHeadings, keepTables, repeatTableHeaders, keepCodeBlocks,
        fitTallImage

    var label: LocalizedStringResource {
        switch self {
        case .pageTurn: "Page Turn"
        case .printLayout: "Print Layout"
        case .textSize: "Text Size"
        case .blockNumbers: "Code Block Line Numbers"
        case .keepHeadings: "Keep Headings with Their Text"
        case .keepTables: "Do Not Split Tables"
        case .repeatTableHeaders: "Repeat Column Headers on Following Pages"
        case .keepCodeBlocks: "Do Not Split Code Blocks"
        case .fitTallImage: "Fit Tall Images on One Page"
        }
    }

    var inheritedSource: LocalizedStringResource {
        switch self {
        case .pageTurn: "View and Page Turn"
        case .printLayout, .keepTables, .repeatTableHeaders, .keepCodeBlocks, .fitTallImage: "Printing"
        case .textSize: "Styles"
        case .blockNumbers: "Text and Code"
        case .keepHeadings: "Print Settings"
        }
    }

    func applies(to format: DocumentFormat) -> Bool {
        switch self {
        case .pageTurn, .printLayout: true
        case .textSize: format.usesPrintTheme && format != .graphviz && format != .plantuml
        case .blockNumbers:
            [.markdown, .quarto, .rMarkdown, .rst, .asciidoc, .djot, .textile, .mediawiki, .org, .notebook].contains(
                format)
        case .keepHeadings: format == .latex
        case .keepTables, .repeatTableHeaders, .keepCodeBlocks:
            // The themed paginator handles tables and pre > code. In LaTeX only longtables and listings qualify.
            switch format {
            case .markdown, .org, .quarto, .rMarkdown, .rst, .asciidoc, .djot, .textile, .mediawiki, .notebook,
                .docx, .latex:
                true
            case .csv: self != .keepCodeBlocks
            // A source file starts its sole code block on a fresh page.
            case .plainText, .pdf, .image, .zipArchive, .html, .graphviz, .plantuml: false
            }
        // An image archive always keeps one member on each logical page.
        case .fitTallImage: format == .image
        }
    }

    func accepts(_ value: String) -> Bool {
        switch self {
        case .pageTurn: ViewOptions.Transition(rawValue: value) != nil
        case .printLayout: PrintLayout.presets.contains { $0.id == value }
        case .textSize: Int(value).map { (80...200).contains($0) } == true
        case .blockNumbers: CodeBlockOptions.LineNumbers(rawValue: value) != nil
        case .keepHeadings, .keepTables, .repeatTableHeaders, .keepCodeBlocks, .fitTallImage: Bool(value) != nil
        }
    }
}

struct FormatOpeningDefaults {
    var view: ViewDefaultPreferences
    var layoutID: String
    var textScale: Double
    var lineNumbers: CodeLineNumberDefaults
    var fitsTallImages: Bool
    var keepsHeadings: Bool?
    var keepsTables: Bool?
    var repeatTableHeaders: Bool?
    var keepsCodeBlocks: Bool?

    func applying(to base: PrintFinish) -> PrintFinish {
        var finish = base
        if let keepsHeadings { finish.breaks.keepsHeadingsWithText = keepsHeadings }
        if let keepsTables { finish.breaks.keepsTablesWhole = keepsTables }
        if let repeatTableHeaders { finish.breaks.repeatsTableHeaders = repeatTableHeaders }
        if let keepsCodeBlocks { finish.breaks.keepsCodeBlocksWhole = keepsCodeBlocks }
        return finish
    }
}

extension DocumentFormat {
    var hasOpeningStylePreference: Bool { usesPrintTheme && self != .latex }
}

extension AppPreferences {
    /// Independent of transferable format presets: a custom style can be installed on this Mac only.
    private static let openingStyleKey = "printTheme"

    func openingStyleID(for format: DocumentFormat?) -> String? {
        guard let format, format.hasOpeningStylePreference else { return nil }
        return formatOpeningChoices[format.rawValue]?[Self.openingStyleKey]
    }

    func setOpeningStyleID(_ id: String?, for format: DocumentFormat) {
        guard format.hasOpeningStylePreference else { return }
        var choices = formatOpeningChoices[format.rawValue] ?? [:]
        choices[Self.openingStyleKey] = id
        formatOpeningChoices[format.rawValue] = choices.isEmpty ? nil : choices
    }

    func formatDefault(_ option: FormatDefaultOption, for format: DocumentFormat?) -> String? {
        guard let format, option.applies(to: format),
            let value = formatOpeningChoices[format.rawValue]?[option.rawValue],
            option.accepts(value)
        else { return nil }
        return value
    }

    func setFormatDefault(_ option: FormatDefaultOption, for format: DocumentFormat, to value: String?) {
        guard option.applies(to: format), value.map(option.accepts) != false else { return }
        var choices = formatOpeningChoices[format.rawValue] ?? [:]
        choices[option.rawValue] = value
        formatOpeningChoices[format.rawValue] = choices.isEmpty ? nil : choices
    }

    func openingDefaults(for format: DocumentFormat?, preset: FormatPresetValues? = nil) -> FormatOpeningDefaults {
        func value(_ option: FormatDefaultOption) -> String? {
            guard let preset else { return formatDefault(option, for: format) }
            guard let format, option.applies(to: format), let value = preset.opening[option.rawValue],
                option.accepts(value)
            else { return nil }
            return value
        }
        var view = viewDefaults
        if let turn = value(.pageTurn).flatMap(ViewOptions.Transition.init(rawValue:)) { view.formatTransition = turn }
        var numbers = codeLineNumbers
        if format == .plainText, let source = preset?.sourceNumbers { numbers.source = source }
        if let choice = value(.blockNumbers).flatMap(CodeBlockOptions.LineNumbers.init(rawValue:)) {
            numbers.blocks = choice
        }
        let chosenLayout = value(.printLayout) ?? layoutID
        return FormatOpeningDefaults(
            view: view,
            layoutID: PrintLayout.presets.contains { $0.id == chosenLayout } ? chosenLayout : PrintLayout.a4Single.id,
            textScale: value(.textSize).flatMap(Int.init).map(TextScale.scale(percent:)) ?? defaultTextScale,
            lineNumbers: numbers, fitsTallImages: value(.fitTallImage).flatMap(Bool.init) ?? fitsTallImagesOnOnePage,
            keepsHeadings: value(.keepHeadings).flatMap(Bool.init), keepsTables: value(.keepTables).flatMap(Bool.init),
            repeatTableHeaders: value(.repeatTableHeaders).flatMap(Bool.init),
            keepsCodeBlocks: value(.keepCodeBlocks).flatMap(Bool.init))
    }
}

extension AppPreferences {
    func changedOpeningOptions(for format: DocumentFormat) -> [FormatDefaultOption] {
        FormatDefaultOption.allCases.filter { formatDefault($0, for: format) != nil }
    }

    /// The value used before a format makes its own choice, without document-specific instructions.
    func inheritedValue(_ option: FormatDefaultOption, for format: DocumentFormat) -> String {
        switch option {
        case .pageTurn:
            let context = ViewDefaultsContext(
                kind: DocumentViewModel.viewKind(format: format, isBundle: false),
                pageCount: 3, firstPageSize: PaperSize.a4.size)
            return ViewOptions.resolved(for: context, preferences: viewDefaults).transition.rawValue
        case .printLayout: return openingDefaults(for: nil).layoutID
        case .textSize: return String(TextScale.percent(defaultTextScale))
        case .blockNumbers: return codeLineNumbers.blocks.rawValue
        case .keepHeadings: return String(printFinish.breaks.keepsHeadingsWithText)
        case .keepTables: return String(keepsTablesWhole)
        case .repeatTableHeaders: return String(repeatsTableHeaders)
        case .keepCodeBlocks: return String(keepsCodeBlocksWhole)
        case .fitTallImage: return String(fitsTallImagesOnOnePage)
        }
    }

    func pageTurnFollowsDocument(for format: DocumentFormat) -> Bool {
        defaultPageTurn == nil && (format == .pdf || format == .latex)
    }

    func differsFromInherited(_ option: FormatDefaultOption, for format: DocumentFormat) -> Bool {
        guard let explicit = formatDefault(option, for: format) else { return false }
        if option == .pageTurn && pageTurnFollowsDocument(for: format) { return true }
        let inherited = inheritedValue(option, for: format)
        return option == .textSize ? Int(explicit) != Int(inherited) : explicit != inherited
    }

    func hasModifiedOpeningOptions(for format: DocumentFormat) -> Bool {
        FormatDefaultOption.allCases.contains { differsFromInherited($0, for: format) }
    }

    func isFormatModified(_ format: DocumentFormat) -> Bool {
        if openingStyleID(for: format) != nil || hasModifiedOpeningOptions(for: format) { return true }
        switch format {
        case .org: return (orgReadingDefaults ?? .surimono) != .surimono
        case .html: return htmlPresetIsModified || htmlJavaScriptIsModified
        case .plainText: return codeLineNumbers != CodeLineNumberDefaults()
        default:
            return DocumentsChapter.rows(for: format).contains {
                formatReadingDefaults.resolve($0.id, for: format)?.isChanged == true
            }
        }
    }

    /// A reset also clears recognized keys with obsolete values; future keys stay intact.
    func canResetOpeningOptions(for format: DocumentFormat) -> Bool {
        guard let choices = formatOpeningChoices[format.rawValue] else { return false }
        return openingStyleID(for: format) != nil
            || FormatDefaultOption.allCases.contains {
                choices[$0.rawValue] != nil
            }
    }

    func clearOpeningOptions(for format: DocumentFormat) {
        guard var choices = formatOpeningChoices[format.rawValue] else { return }
        for option in FormatDefaultOption.allCases { choices.removeValue(forKey: option.rawValue) }
        if format.hasOpeningStylePreference { choices.removeValue(forKey: Self.openingStyleKey) }
        formatOpeningChoices[format.rawValue] = choices.isEmpty ? nil : choices
    }
}
