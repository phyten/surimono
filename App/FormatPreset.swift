import Foundation
import SurimonoCore

/// A copy of one format's opening and reading choices. Document-specific manuscript permissions stay local.
struct FormatPreset: Identifiable, Equatable {
    struct Values: Codable, Equatable {
        var opening: [String: String] = [:]
        var reading = FormatReadingChoices()
        var org: OrgReadingDefaults?
        var sourceNumbers: CodeBlockOptions.LineNumbers?
        var htmlCleanup: String?

        func isValid(for format: DocumentFormat) -> Bool {
            opening.allSatisfy { key, value in
                guard let option = FormatDefaultOption(rawValue: key) else { return false }
                return option.applies(to: format) && option.accepts(value)
            } && reading.cjkEmphasis == nil && reading.restricted(to: [format]) == reading
                && !reading.allowsFileChanges(for: format)
                && (format.usesFormatReadingSettings || reading.isEmpty)
                && (format == .org) == (org != nil) && (format == .plainText) == (sourceNumbers != nil)
                && (format == .html) == (htmlCleanup != nil)
        }
    }

    struct Saved: Codable, Equatable {
        let id: UUID
        let format: DocumentFormat
        var name: String
        var values: Values
    }

    let id: String
    let format: DocumentFormat
    let name: String
    let values: Values
    let isBuiltIn: Bool

    var originLabel: LocalizedStringResource { isBuiltIn ? "Built-in Preset" : "Your Preset" }

    init(_ saved: Saved) {
        id = saved.id.uuidString
        format = saved.format
        name = saved.name
        values = saved.values
        isBuiltIn = false
    }

    private init(builtIn id: String, format: DocumentFormat, name: String, values: Values) {
        self.id = format.rawValue + "." + id
        self.format = format
        self.name = name
        self.values = values
        isBuiltIn = true
    }

    static func standard(for format: DocumentFormat) -> Self {
        var values = Values()
        switch format {
        case .org: values.org = .surimono
        case .plainText: values.sourceNumbers = CodeLineNumberDefaults().source
        case .html: values.htmlCleanup = AppPreferences.shippedHTMLPreset
        default: break
        }
        return Self(builtIn: "standard", format: format, name: String(localized: "Surimono Standard"), values: values)
    }

    static func builtIns(for format: DocumentFormat) -> [Self] {
        let standard = standard(for: format)
        var values = standard.values
        let title: String
        switch format {
        case .org:
            values.org = .emacs
            title = String(localized: "Emacs Standard")
        case .plainText:
            values.sourceNumbers = .everyFive
            title = String(localized: "Every 5 Lines")
        case .csv:
            values.opening[FormatDefaultOption.keepTables.rawValue] = "true"
            title = String(localized: "Do Not Split Tables")
        case .latex, .docx:
            values.opening[FormatDefaultOption.textSize.rawValue] = "125"
            title = String(localized: "Large Print")
        case .pdf, .image, .zipArchive, .html, .graphviz, .plantuml:
            values.opening[FormatDefaultOption.printLayout.rawValue] = PrintLayout.a4TwoUp.id
            title = String(localized: "Two Pages on Small Paper")
        case .markdown, .quarto, .rMarkdown, .rst, .asciidoc, .djot, .textile, .mediawiki, .notebook:
            values.opening[FormatDefaultOption.blockNumbers.rawValue] = CodeBlockOptions.LineNumbers.all.rawValue
            title = String(localized: "Code Block Line Numbers")
        }
        let alternative = Self(builtIn: "alternative", format: format, name: title, values: values)
        guard format == .org else { return [standard, alternative] }
        var taskValues = standard.values
        var tasks = OrgReadingDefaults.surimono
        tasks.planning = true
        tasks.priority = true
        taskValues.org = tasks
        return [
            standard, alternative,
            Self(builtIn: "task-list", format: format, name: String(localized: "Task List"), values: taskValues),
        ]
    }

    private struct Archive: Codable {
        let formatPresetVersion: Int
        let format: DocumentFormat
        let name: String
        let values: Values
    }

    static func archive(_ preset: Self) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(
            Archive(formatPresetVersion: 1, format: preset.format, name: preset.name, values: preset.values))
    }

    struct WrongFormat: Error { let actual: DocumentFormat }

    static func read(_ data: Data, for format: DocumentFormat) throws -> Saved {
        let archive = try JSONDecoder().decode(Archive.self, from: data)
        let name = archive.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard archive.formatPresetVersion == 1, archive.values.isValid(for: archive.format),
            !name.isEmpty
        else { throw CocoaError(.fileReadCorruptFile) }
        guard archive.format == format else { throw WrongFormat(actual: archive.format) }
        return Saved(id: UUID(), format: format, name: name, values: archive.values)
    }
}
