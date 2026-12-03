import Observation
import SurimonoCore
import SurimonoFormats

/// Window-local reading choices, independent of the detected manuscript facts.
@MainActor
@Observable
final class DocumentReadingPreferences {
    var presets: [String: AppliedFormatPreset] = [:]
    var localOpening: [String: [String: String]] = [:]
    var org = OrgDocumentReadingSettings()
    var formats = FormatReadingChoices()
    // Disclosure choices survive closing and reopening the panel in this window.
    var orgGroupExpansion: [OrgReadingGroup: Bool] = [:]

    func selectPreset(_ preset: AppliedFormatPreset?, for format: DocumentFormat) {
        presets[format.rawValue] = preset
        // CJK emphasis is a document choice independent of format presets.
        let emphasis = localOpening[format.rawValue]?["cjkEmphasis"]
        localOpening[format.rawValue] = emphasis.map { ["cjkEmphasis": $0] }
        formats.replaceDefaults(for: format, with: .init())
        if format == .org { org.resetValues() }
    }
}
