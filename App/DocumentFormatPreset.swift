import SurimonoCore
import SwiftUI

extension DocumentViewModel {
    func appliedReadingPreset(for format: DocumentFormat) -> AppliedFormatPreset? {
        documentFormatPresets[format.rawValue]
    }

    /// Reuse the normal file/document resolution. A preset supplies the defaults beneath manuscript instructions.
    var documentReadingDefaults: FormatReadingChoices {
        var defaults = preferences.formatReadingDefaults
        for (key, preset) in documentFormatPresets {
            if let format = DocumentFormat(rawValue: key), format.usesFormatReadingSettings {
                defaults.replaceDefaults(for: format, with: preset.values.reading)
            }
        }
        return defaults
    }

    var documentOrgDefaults: OrgReadingDefaults {
        appliedReadingPreset(for: .org)?.values.org ?? preferences.orgReadingDefaults ?? .surimono
    }

    func availableReadingPresets(for format: DocumentFormat) -> [FormatPreset] {
        let presets = preferences.presets(for: format)
        guard binder != nil else { return format == openingFormat ? presets : [] }
        guard
            FormatDefaultOption.allCases.contains(where: {
                $0 != .pageTurn && $0 != .printLayout && $0.applies(to: format)
            })
                || format.usesFormatReadingSettings || [.org, .plainText, .html].contains(format)
        else { return [] }
        func memberValues(_ preset: FormatPreset) -> FormatPreset.Values {
            var values = preset.values
            values.opening[FormatDefaultOption.pageTurn.rawValue] = nil
            values.opening[FormatDefaultOption.printLayout.rawValue] = nil
            return values
        }
        guard let standard = presets.first else { return [] }
        return presets.filter {
            $0.id == standard.id || memberValues($0) != memberValues(standard)
                || $0.values == memberValues($0)
        }
    }

    func applyReadingPreset(_ preset: FormatPreset) {
        let format = preset.format
        guard readingFormats.contains(where: { $0.format == format }),
            let current = availableReadingPresets(for: format).first(where: { $0.id == preset.id })
        else { return }
        setReadingPreset(.init(id: current.id, name: current.name, values: current.values), for: format)
    }

    func setReadingPreset(_ preset: AppliedFormatPreset?, for format: DocumentFormat) {
        guard binder != nil || openingFormat == format, readingFormats.contains(where: { $0.format == format }) else {
            return
        }
        documentFormatPresets[format.rawValue] = preset
        localOpeningChoices[format.rawValue] = nil
        formatReading.replaceDefaults(for: format, with: .init())
        if format == .org { orgDocumentReading.resetValues() }
        if binder == nil { applySingleReadingPreset(for: format) }
    }
}

struct DocumentFormatPresetPicker: View {
    let model: DocumentViewModel
    let format: DocumentFormat

    var body: some View {
        let applied = model.appliedReadingPreset(for: format)
        let available = model.availableReadingPresets(for: format)
        if !available.isEmpty || applied != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text("Preset").font(.callout.weight(.semibold))
                Picker(
                    "Preset",
                    selection: Binding(
                        get: { applied?.id },
                        set: { id in
                            if let id, let preset = available.first(where: { $0.id == id }) {
                                model.applyReadingPreset(preset)
                            } else if id == nil {
                                model.setReadingPreset(nil, for: format)
                            }
                        })
                ) {
                    Text("Use Format Default").tag(nil as String?)
                    ForEach(available) { preset in
                        Text(verbatim: applied.flatMap { $0.id == preset.id ? $0.name : nil } ?? preset.name).tag(
                            Optional(preset.id))
                    }
                    if let applied, !available.contains(where: { $0.id == applied.id }) {
                        Text(verbatim: applied.name).tag(Optional(applied.id))
                    }
                }
                .labelsHidden().pickerStyle(.radioGroup)
                .accessibilityIdentifier("document.formatPreset")
                .tint(PrintPalette.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
