import SurimonoCore
import SwiftUI

typealias ReadingSettingChange = (name: String, current: String, new: String)

struct ReadingDefaults<Value: Equatable> {
    struct Alternative {
        let values: Value
        let status: LocalizedStringResource
        let action: LocalizedStringResource
        let confirmation: LocalizedStringResource
        let question: LocalizedStringResource
    }

    let builtIn: Value
    let alternatives: [Alternative]
    let current: Value

    func canApply(_ values: Value) -> Bool { current != values }

    func reset(for format: DocumentFormat) -> Alternative {
        .init(
            values: builtIn, status: "Surimono defaults", action: DocumentsChapter.resetLabel(for: format),
            confirmation: "Reset",
            question: DocumentsChapter.resetQuestion(for: format))
    }

    var fixedSearchAnchors: Set<String> {
        var anchors = Set(alternatives.map(\.action.key))
        if alternatives.count > 1 { anchors.insert("Other Defaults") }
        anchors.insert("Reset to Defaults…")
        return anchors
    }

    var status: LocalizedStringResource {
        if current == builtIn { return "Surimono defaults" }
        return alternatives.first { $0.values == current }?.status ?? "Modified"
    }
}

enum ReadingDefaultsConfirmation {
    static func message(
        resetting: Bool, changes: [ReadingSettingChange],
        language: String = Bundle.main.preferredLocalizations.first ?? "en"
    ) -> String {
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        let locale = Locale(identifier: language)
        let heading =
            resetting
            ? String(
                localized: "The following \(changes.count) settings will reset to Surimono defaults:", bundle: bundle,
                locale: locale)
            : String(localized: "The following \(changes.count) settings will change:", bundle: bundle, locale: locale)
        let limit = changes.count > 8 ? 6 : changes.count
        var entries = changes.prefix(limit).map { change in
            String(localized: "• \(change.name)\n\(change.current) → \(change.new)", bundle: bundle, locale: locale)
        }
        if limit < changes.count {
            entries.append(String(localized: "• and \(changes.count - limit) more", bundle: bundle, locale: locale))
        }
        return ([heading] + entries).joined(separator: "\n\n")
    }
}

/// The grouped form scrolls independently of the actions that replace its values.
struct ReadingDefaultsControls<Value: Equatable, Rows: View>: View {
    let defaults: ReadingDefaults<Value>
    let format: DocumentFormat
    let preferences: AppPreferences
    var changedOnly = false
    var library: UserLibrary?
    let differences: (Value, Value) -> [ReadingSettingChange]
    let apply: (Value) -> Void
    @ViewBuilder let rows: Rows
    @Environment(\.locale) private var locale
    @State private var pending: ReadingDefaults<Value>.Alternative?
    #if DEBUG
        var snapshotTarget: Value?
    #endif

    private func styleResetChanges() -> [ReadingSettingChange] {
        guard let library, let id = preferences.openingStyleID(for: format) else { return [] }
        let old =
            library.theme(id, for: format)?.displayName(language: locale.identifier)
            ?? String(localized: "Selected Style Unavailable", locale: locale)
        let new = FormatOpeningStyleControl.sharedTitle(
            format: format, preferences: preferences, library: library, locale: locale)
        return [(String(localized: FormatOpeningStyleControl.label), old, String(localized: new))]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        FormatPresetControls(format: format, preferences: preferences)
                        FormatOpeningControls(format: format, preferences: preferences, changedOnly: changedOnly)
                        if let library, format.hasOpeningStylePreference,
                            !changedOnly || preferences.openingStyleID(for: format) != nil
                        {
                            FormatOpeningStyleControl(format: format, preferences: preferences, library: library)
                        }
                    } header: {
                        DocumentDefaultsHeader(
                            format: format, status: preferences.selectedFormatPreset(for: format).originLabel)
                    } footer: {
                        if !changedOnly {
                            SettingsFootnote(
                                "Defaults for new documents of this format. Manuscript instructions and saved document choices take precedence."
                            )
                        }
                    }
                    Section {
                        rows
                    }
                }
                .formStyle(.grouped)
                .modifier(SettingsSearchReveal(proxy: proxy, fixedAnchors: defaults.fixedSearchAnchors))
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { actions }.fixedSize()
                VStack(alignment: .trailing) { actions }
            }
            .environment(\.settingsRowVerticalInset, 0)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
        .alert(
            Text(pending?.question ?? reset.question),
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { target in
            if target.values == defaults.builtIn {
                Button(role: .destructive) {
                    preferences.clearOpeningOptions(for: format)
                    apply(target.values)
                    preferences.formatPresetSelection[format.rawValue] = nil
                } label: {
                    Text(target.confirmation)
                }
                Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
            } else {
                Button {
                    apply(target.values)
                    preferences.formatPresetSelection[format.rawValue] = nil
                } label: {
                    Text(target.confirmation)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                Button("Cancel", role: .cancel) {}
            }
        } message: { target in
            let changes =
                differences(defaults.current, target.values)
                + (target.values == defaults.builtIn
                    ? preferences.changedOpeningOptions(for: format).compactMap { option -> ReadingSettingChange? in
                        guard let value = preferences.formatDefault(option, for: format) else { return nil }
                        return (
                            String(localized: option.label), option.valueTitle(value, locale: locale),
                            String(
                                localized: option.inheritedTitle(for: format, preferences: preferences, locale: locale))
                        )
                    } : [])
            let allChanges = changes + (target.values == defaults.builtIn ? styleResetChanges() : [])
            if !allChanges.isEmpty {
                Text(
                    verbatim: ReadingDefaultsConfirmation.message(
                        resetting: target.values == defaults.builtIn, changes: allChanges))
            }
        }
        #if DEBUG
            .onAppear {
                if let snapshotTarget, defaults.canApply(snapshotTarget) {
                    pending =
                        snapshotTarget == defaults.builtIn
                        ? reset : defaults.alternatives.first { $0.values == snapshotTarget }
                }
            }
        #endif
    }

    private var reset: ReadingDefaults<Value>.Alternative {
        defaults.reset(for: format)
    }

    @ViewBuilder private var actions: some View {
        if defaults.alternatives.count > 1 {
            Menu("Other Defaults") {
                ForEach(defaults.alternatives, id: \.action.key) { button($0) }
            }
            .settingSearchRow(
                "Other Defaults", fillsRow: false, additionalHighlights: defaults.alternatives.map(\.action.key))
        } else if let alternative = defaults.alternatives.first {
            button(alternative).settingSearchRow(alternative.action.key, fillsRow: false)
        }
        button(reset).settingSearchRow("Reset to Defaults…", fillsRow: false)
    }

    private func button(_ target: ReadingDefaults<Value>.Alternative) -> some View {
        Button {
            pending = target
        } label: {
            Text(target.action)
        }
        .disabled(
            !defaults.canApply(target.values)
                && !(target.values == defaults.builtIn && preferences.canResetOpeningOptions(for: format)))
    }
}
