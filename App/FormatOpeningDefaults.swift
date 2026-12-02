import Foundation
import SurimonoCore

/// Defaults for a newly opened format, below the manuscript's instructions and saved document settings.
enum FormatDefaultOption: String, CaseIterable {
    case pageTurn, printLayout, textSize, blockNumbers, keepHeadings, keepTables, fitTallImage

    var label: LocalizedStringResource {
        switch self {
        case .pageTurn: "Page Turn"
        case .printLayout: "Print Layout"
        case .textSize: "Text Size"
        case .blockNumbers: "Code Block Line Numbers"
        case .keepHeadings: "Keep Headings with Their Text"
        case .keepTables: "Do Not Split Tables"
        case .fitTallImage: "Fit Tall Images on One Page"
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
        case .keepTables: format == .csv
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
        case .keepHeadings, .keepTables, .fitTallImage: Bool(value) != nil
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

    func applying(to base: PrintFinish) -> PrintFinish {
        var finish = base
        if let keepsHeadings { finish.breaks.keepsHeadingsWithText = keepsHeadings }
        if let keepsTables { finish.breaks.keepsTablesWhole = keepsTables }
        return finish
    }
}

extension AppPreferences {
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

    func openingDefaults(for format: DocumentFormat?) -> FormatOpeningDefaults {
        func value(_ option: FormatDefaultOption) -> String? { formatDefault(option, for: format) }
        var view = viewDefaults
        if let turn = value(.pageTurn).flatMap(ViewOptions.Transition.init(rawValue:)) { view.formatTransition = turn }
        var numbers = codeLineNumbers
        if let choice = value(.blockNumbers).flatMap(CodeBlockOptions.LineNumbers.init(rawValue:)) {
            numbers.blocks = choice
        }
        let chosenLayout = value(.printLayout) ?? layoutID
        return FormatOpeningDefaults(
            view: view,
            layoutID: PrintLayout.presets.contains { $0.id == chosenLayout } ? chosenLayout : PrintLayout.a4Single.id,
            textScale: value(.textSize).flatMap(Int.init).map(TextScale.scale(percent:)) ?? defaultTextScale,
            lineNumbers: numbers, fitsTallImages: value(.fitTallImage).flatMap(Bool.init) ?? fitsTallImagesOnOnePage,
            keepsHeadings: value(.keepHeadings).flatMap(Bool.init), keepsTables: value(.keepTables).flatMap(Bool.init))
    }
}

extension AppPreferences {
    func changedOpeningOptions(for format: DocumentFormat) -> [FormatDefaultOption] {
        FormatDefaultOption.allCases.filter { formatDefault($0, for: format) != nil }
    }

    func clearOpeningOptions(for format: DocumentFormat) {
        for option in changedOpeningOptions(for: format) { setFormatDefault(option, for: format, to: nil) }
    }
}
