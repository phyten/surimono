import SurimonoCore
import SwiftUI

extension FormatDefaultOption {
    func valueTitle(_ value: String, locale: Locale) -> String {
        var title: LocalizedStringResource
        switch self {
        case .pageTurn:
            guard let turn = ViewOptions.Transition(rawValue: value) else { return value }
            title = turn.titleResource
        case .printLayout:
            let layout = PrintLayout.presets.first { $0.id == value }
            return layout?.displayName(language: locale.language.maximalIdentifier) ?? value
        case .textSize:
            guard let percent = Int(value) else { return value }
            return TextScale.scale(percent: percent).formatted(.percent.locale(locale))
        case .blockNumbers:
            guard let numbers = CodeBlockOptions.LineNumbers(rawValue: value) else { return value }
            title = numbers.title
        case .keepHeadings, .keepTables, .repeatTableHeaders, .keepCodeBlocks, .fitTallImage:
            title = value == "true" ? "On" : "Off"
        }
        title.locale = locale
        return String(localized: title)
    }

    func inheritedTitle(for format: DocumentFormat, preferences: AppPreferences, locale: Locale)
        -> LocalizedStringResource
    {
        let raw = preferences.inheritedValue(self, for: format)
        var source = inheritedSource
        source.locale = locale
        var value = valueTitle(raw, locale: locale)
        if self == .pageTurn, preferences.pageTurnFollowsDocument(for: format) {
            // The manuscript or PDF viewer hints can select another transition.
            value = String(localized: LocalizedStringResource("Automatic (Match Document)", locale: locale))
        }
        return LocalizedStringResource("From \(source) (\(value))", locale: locale)
    }
}

struct FormatOpeningControls: View {
    let format: DocumentFormat
    let preferences: AppPreferences
    var changedOnly = false
    @Environment(\.locale) private var locale

    var body: some View {
        ForEach(FormatDefaultOption.allCases.filter { $0.applies(to: format) }, id: \.self) { option in
            let explicit = preferences.formatDefault(option, for: format)
            let changed = preferences.differsFromInherited(option, for: format)
            if !changedOnly || explicit != nil {
                let inherited = option.inheritedTitle(for: format, preferences: preferences, locale: locale)
                ReadingChoiceRow(
                    title: FormatOptionLabel(title: option.label, modified: changed),
                    picker: HStack {
                        if option == .textSize {
                            Picker(
                                option.label,
                                selection: Binding(
                                    get: { explicit != nil },
                                    set: {
                                        preferences.setFormatDefault(
                                            option, for: format,
                                            to: $0 ? preferences.inheritedValue(option, for: format) : nil)
                                    })
                            ) {
                                Text(inherited).tag(false)
                                Text("Custom").tag(true)
                            }.labelsHidden()
                            if let explicit, let percent = Int(explicit) {
                                TextSizeField(title: "Text Size", scale: TextScale.scale(percent: percent)) { scale in
                                    preferences.setFormatDefault(
                                        option, for: format, to: String(TextScale.percent(scale)))
                                }
                            }
                        } else {
                            Picker(
                                option.label,
                                selection: Binding(
                                    get: { explicit },
                                    set: { preferences.setFormatDefault(option, for: format, to: $0) })
                            ) {
                                Text(inherited).tag(nil as String?)
                                Divider()
                                ForEach(choices(for: option), id: \.self) { value in
                                    Text(verbatim: option.valueTitle(value, locale: locale)).tag(Optional(value))
                                }
                            }.labelsHidden()
                        }
                    }
                ) { EmptyView() }
                .settingSearchRow(option.label.key)
            }
        }
    }

    private func choices(for option: FormatDefaultOption) -> [String] {
        switch option {
        case .pageTurn: ViewOptions.Transition.allCases.map(\.rawValue)
        case .printLayout: PrintLayout.presets.map(\.id)
        case .blockNumbers: CodeBlockOptions.LineNumbers.allCases.map(\.rawValue)
        case .keepHeadings, .keepTables, .repeatTableHeaders, .keepCodeBlocks, .fitTallImage: ["true", "false"]
        case .textSize: []
        }
    }
}

struct FormatOpeningStyleControl: View {
    let format: DocumentFormat
    let preferences: AppPreferences
    let library: UserLibrary
    @Environment(\.locale) private var locale

    static let label: LocalizedStringResource = "Default Style"
    private var styles: [PrintTheme] { library.themes.filter { $0.isAvailable(for: format, classStyle: nil) } }
    private var stored: String? { preferences.openingStyleID(for: format) }

    var body: some View {
        Picker(
            selection: Binding(
                get: { stored },
                set: { preferences.setOpeningStyleID($0, for: format) })
        ) {
            Text(Self.sharedTitle(format: format, preferences: preferences, library: library, locale: locale))
                .tag(nil as String?)
            Divider()
            if let stored, !styles.contains(where: { $0.id == stored }) {
                Text("Selected Style Unavailable").tag(Optional(stored))
            }
            ForEach(styles) { style in
                Text(verbatim: style.displayName(language: locale.identifier)).tag(Optional(style.id))
            }
        } label: {
            FormatOptionLabel(title: Self.label, modified: stored != nil)
        }
        .settingSearchRow(Self.label.key)
        SettingsFootnote("Applies when opening a document without a saved style. Not part of the format preset.")
    }

    static func sharedTitle(
        format: DocumentFormat, preferences: AppPreferences, library: UserLibrary, locale: Locale
    ) -> LocalizedStringResource {
        let id = library.defaultThemeID(preferred: preferences.themeID, format: format, classStyle: nil)
        let title = library.theme(id, for: format)?.displayName(language: locale.identifier) ?? id
        return LocalizedStringResource("Shared Default (\(title))", locale: locale)
    }
}

struct FormatOptionLabel: View {
    let title: LocalizedStringResource
    let modified: Bool

    var body: some View {
        Text(title)
            .fontWeight(modified ? .semibold : .regular)
            .padding(.trailing, modified ? 10 : 0)
            .overlay(alignment: .trailing) {
                if modified { Circle().frame(width: 5, height: 5).accessibilityHidden(true) }
            }
            .accessibilityValue(modified ? Text("Modified") : Text(verbatim: ""))
    }
}

struct OpeningOptionValues: View {
    let option: FormatDefaultOption
    @Environment(\.locale) private var locale

    var body: some View {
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
        case .keepHeadings, .keepTables, .repeatTableHeaders, .keepCodeBlocks, .fitTallImage:
            Text("On").tag(Optional("true"))
            Text("Off").tag(Optional("false"))
        }
    }
}

struct HTMLFormatReset: View {
    let preferences: AppPreferences
    @State private var confirming = false

    var body: some View {
        Button {
            confirming = true
        } label: {
            Text(DocumentsChapter.resetLabel(for: .html))
        }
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
