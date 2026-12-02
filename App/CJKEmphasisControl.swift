import SurimonoCore
import SwiftUI

/// Unlike a manuscript directive, this choice is shared by Org and all Markdown readers.
struct CJKEmphasisControl: View {
    @Bindable var model: DocumentViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Emphasis Without Spaces in CJK Text").fontWeight(
                model.formatReading.cjkEmphasis == nil ? .regular : .bold)
            picker
        }
    }

    var picker: some View {
        let inherited: LocalizedStringResource =
            model.preferences.formatReadingDefaults.cjkEmphasis == false ? "App Default (Off)" : "App Default (On)"
        return Picker("Emphasis Without Spaces in CJK Text", selection: $model.formatReading.cjkEmphasis) {
            Text(inherited).tag(nil as Bool?)
            Text("On").tag(Optional(true))
            Text("Off").tag(Optional(false))
        }
        .labelsHidden().pickerStyle(.menu)
        // A menu button uses its tint for text and arrows on the panel, including in Dark Mode.
        .tint(PrintPalette.ai)
        .accessibilityIdentifier("reading.cjkEmphasis")
    }
}
