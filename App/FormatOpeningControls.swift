import SurimonoCore
import SwiftUI

struct FormatOpeningControls: View {
    let format: DocumentFormat
    let preferences: AppPreferences
    var changedOnly = false
    @Environment(\.locale) private var locale

    private var options: [FormatDefaultOption] {
        if changedOnly { return preferences.changedOpeningOptions(for: format) }
        return FormatDefaultOption.allCases.filter { $0.applies(to: format) }
    }

    var body: some View {
        ForEach(options, id: \.self) { option in
            if option == .textSize {
                LabeledContent {
                    HStack {
                        Picker(
                            option.label,
                            selection: Binding(
                                get: { preferences.formatDefault(.textSize, for: format) != nil },
                                set: { explicit in
                                    preferences.setFormatDefault(
                                        .textSize, for: format,
                                        to: explicit ? String(TextScale.percent(preferences.defaultTextScale)) : nil)
                                })
                        ) {
                            Text("Use App Default").tag(false)
                            Text("Custom").tag(true)
                        }.labelsHidden().fixedSize()
                        if let value = preferences.formatDefault(.textSize, for: format), let percent = Int(value) {
                            TextSizeField(title: "Text Size", scale: TextScale.scale(percent: percent)) { scale in
                                preferences.setFormatDefault(
                                    .textSize, for: format, to: String(TextScale.percent(scale)))
                            }
                        }
                    }
                } label: {
                    Text(option.label)
                }
                .settingSearchRow(option.label.key)
            } else {
                Picker(
                    option.label,
                    selection: Binding(
                        get: { preferences.formatDefault(option, for: format) },
                        set: { preferences.setFormatDefault(option, for: format, to: $0) })
                ) {
                    Text("Use App Default").tag(nil as String?)
                    Divider()
                    switch option {
                    case .pageTurn:
                        ForEach(ViewOptions.Transition.allCases, id: \.self) {
                            Text($0.title).tag(Optional($0.rawValue))
                        }
                    case .printLayout:
                        ForEach(PrintLayout.presets) {
                            Text(verbatim: $0.displayName(language: locale.language.languageCode?.identifier ?? "en"))
                                .tag(Optional($0.id))
                        }
                    case .textSize: EmptyView()
                    case .blockNumbers:
                        ForEach(CodeBlockOptions.LineNumbers.allCases, id: \.self) {
                            Text($0.title).tag(Optional($0.rawValue))
                        }
                    case .keepHeadings, .keepTables, .fitTallImage:
                        Text("On").tag(Optional("true"))
                        Text("Off").tag(Optional("false"))
                    }
                }
                .settingSearchRow(option.label.key)
            }
        }
    }
}

struct HTMLFormatReset: View {
    let preferences: AppPreferences
    @State private var confirming = false

    var body: some View {
        Button("Reset to Defaults…") { confirming = true }
            .disabled(preferences.usesDefaultHTMLSettings)
            .settingSearchRow("Reset to Defaults…")
            .alert(Text(DocumentsChapter.resetQuestion(for: .html)), isPresented: $confirming) {
                Button("Reset", role: .destructive) { preferences.resetHTMLDefaults() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Restore the HTML preset and JavaScript setting to their defaults, and use app defaults for opening and printing HTML."
                )
            }
    }
}
