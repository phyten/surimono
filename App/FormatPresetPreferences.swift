import Foundation
import SurimonoCore

extension AppPreferences {
    func presets(for format: DocumentFormat) -> [FormatPreset] {
        FormatPreset.builtIns(for: format) + savedFormatPresets.filter { $0.format == format }.map(FormatPreset.init)
    }

    func formatPresetValues(for format: DocumentFormat) -> FormatPreset.Values {
        var values = FormatPreset.Values()
        for option in FormatDefaultOption.allCases where option.applies(to: format) {
            values.opening[option.rawValue] = formatDefault(option, for: format)
        }
        if format.usesFormatReadingSettings {
            values.reading.replaceDefaults(for: format, with: formatReadingDefaults)
        }
        if format == .org { values.org = orgReadingDefaults ?? .surimono }
        if format == .plainText { values.sourceNumbers = codeLineNumbers.source }
        if format == .html { values.htmlCleanup = presetID }
        return values
    }

    func selectedFormatPreset(for format: DocumentFormat) -> FormatPreset {
        let list = presets(for: format)
        if let id = formatPresetSelection[format.rawValue], let selected = list.first(where: { $0.id == id }) {
            return selected
        }
        // An installation already using Emacs defaults keeps that name on its first visit.
        let current = formatPresetValues(for: format)
        return list.first { $0.values == current } ?? FormatPreset.standard(for: format)
    }

    func applyFormatPreset(_ preset: FormatPreset) {
        let format = preset.format
        guard let current = presets(for: format).first(where: { $0.id == preset.id }) else { return }
        let values = current.values
        for option in FormatDefaultOption.allCases where option.applies(to: format) {
            setFormatDefault(option, for: format, to: values.opening[option.rawValue])
        }
        if format.usesFormatReadingSettings { formatReadingDefaults.replaceDefaults(for: format, with: values.reading) }
        if format == .org { orgReadingDefaults = values.org == .surimono ? nil : values.org }
        if format == .plainText, let numbers = values.sourceNumbers { codeLineNumbers.source = numbers }
        if format == .html, let cleanup = values.htmlCleanup { presetID = cleanup }
        formatPresetSelection[format.rawValue] = current.id
    }

    func canNameFormatPreset(_ name: String, for format: DocumentFormat, except id: String? = nil) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !presets(for: format).contains { $0.id != id && $0.name == trimmed }
    }

    @discardableResult
    func saveFormatPreset(named name: String, for format: DocumentFormat, values: FormatPreset.Values? = nil)
        -> FormatPreset?
    {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = formatPresetValues(for: format)
        let choices = values ?? current
        guard canNameFormatPreset(trimmed, for: format), choices.isValid(for: format) else { return nil }
        let stored = FormatPreset.Saved(id: UUID(), format: format, name: trimmed, values: choices)
        savedFormatPresets.append(stored)
        let preset = FormatPreset(stored)
        if choices == current { formatPresetSelection[format.rawValue] = preset.id }
        return preset
    }

    @discardableResult
    func overwriteFormatPreset(_ id: String, for format: DocumentFormat) -> Bool {
        guard let index = savedPresetIndex(id, for: format) else { return false }
        savedFormatPresets[index].values = formatPresetValues(for: format)
        return true
    }

    @discardableResult
    func renameFormatPreset(_ id: String, for format: DocumentFormat, to name: String) -> Bool {
        guard let index = savedPresetIndex(id, for: format), canNameFormatPreset(name, for: format, except: id)
        else { return false }
        savedFormatPresets[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return true
    }

    @discardableResult
    func removeFormatPreset(_ id: String, for format: DocumentFormat) -> Bool {
        guard let index = savedPresetIndex(id, for: format) else { return false }
        savedFormatPresets.remove(at: index)
        if formatPresetSelection[format.rawValue] == id { formatPresetSelection[format.rawValue] = nil }
        return true
    }

    /// Importing or replacing a library entry leaves the current opening choices untouched.
    func importFormatPreset(_ incoming: FormatPreset.Saved, named name: String, replacing id: String? = nil) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard incoming.values.isValid(for: incoming.format),
            canNameFormatPreset(trimmed, for: incoming.format, except: id)
        else { return false }
        if let id {
            guard let index = savedPresetIndex(id, for: incoming.format) else { return false }
            savedFormatPresets[index].values = incoming.values
        } else {
            savedFormatPresets.append(
                .init(id: UUID(), format: incoming.format, name: trimmed, values: incoming.values))
        }
        return true
    }

    private func savedPresetIndex(_ id: String, for format: DocumentFormat) -> Int? {
        savedFormatPresets.firstIndex { $0.id.uuidString == id && $0.format == format }
    }
}
