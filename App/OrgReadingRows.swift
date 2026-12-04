import SurimonoCore
import SwiftUI

private protocol OrgReadingChoice: Hashable, Sendable {
    var title: String { get }
    var choices: [Self] { get }
    func title(for key: OrgSettingID) -> String
    associatedtype Control: View
    @MainActor func control(_ label: LocalizedStringResource, selection: Binding<Self>, key: OrgSettingID) -> Control
}

extension OrgReadingChoice {
    fileprivate func title(for key: OrgSettingID) -> String { title }

    @MainActor fileprivate func control(_ label: LocalizedStringResource, selection: Binding<Self>, key: OrgSettingID)
        -> some View
    {
        ReadingMenu(label: label, selection: selection, valueLabel: Text(verbatim: title)) {
            ForEach(choices, id: \.self) { Text(verbatim: $0.title).tag($0) }
        }
    }
}

extension Bool: OrgReadingChoice {
    fileprivate var title: String { self ? String(localized: "On") : String(localized: "Off") }
    fileprivate var choices: [Self] { [false, true] }

    fileprivate func title(for key: OrgSettingID) -> String {
        guard OrgReadingGroup.notationStyling.settings.contains(key) else { return title }
        return self ? String(localized: "Page Style") : String(localized: "Unstyled Text")
    }

    @ViewBuilder @MainActor fileprivate func control(
        _ label: LocalizedStringResource, selection: Binding<Self>, key: OrgSettingID
    )
        -> some View
    {
        if OrgReadingGroup.notationStyling.settings.contains(key) {
            OrgNotationMenu(id: key, selection: selection)
        } else {
            Toggle(isOn: selection) { Text(label) }.labelsHidden().toggleStyle(.checkbox)
        }
    }
}

private struct OrgNotationMenu: View {
    let id: OrgSettingID
    @Binding var selection: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if #unavailable(macOS 27), isEnabled {
            // Older SwiftUI menu pickers drop the label and identifier on the accessible pop-up cell.
            NativeNotationMenu(id: id, selection: $selection)
        } else {
            ReadingMenu(label: id.label, selection: $selection, valueLabel: Text(verbatim: selection.title(for: id))) {
                Text("Page Style").tag(true)
                Text("Unstyled Text").tag(false)
            }
        }
    }
}

private struct NativeNotationMenu: NSViewRepresentable {
    let id: OrgSettingID
    @Binding var selection: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        let locale = context.environment.locale
        let titles = [
            String(localized: "Page Style", locale: locale), String(localized: "Unstyled Text", locale: locale),
        ]
        if button.itemTitles != titles {
            button.removeAllItems()
            button.addItems(withTitles: titles)
        }
        button.selectItem(at: selection ? 0 : 1)
        var label = id.label
        label.locale = locale
        // AppKit exposes the cell, rather than its control view, as the AXPopUpButton.
        button.cell?.setAccessibilityLabel(String(localized: label))
        button.cell?.setAccessibilityIdentifier(id.rawValue)
        context.coordinator.selection = $selection
    }

    final class Coordinator: NSObject {
        var selection: Binding<Bool>?
        @objc func choose(_ button: NSPopUpButton) { selection?.wrappedValue = button.indexOfSelectedItem == 0 }
    }
}

extension Int: OrgReadingChoice {
    fileprivate var title: String {
        self == .max
            ? String(localized: "All Levels")
            : (self == 0 ? String(localized: "None") : String(localized: "Up to Level \(self)"))
    }
    fileprivate var choices: [Int] {
        let levels = Array(0...6) + [Int.max]
        return levels.contains(self) ? levels : levels + [self]
    }
}

extension OrgReadingDefaults.Depth: OrgReadingChoice {
    func titleResource(locale: Locale = .current) -> LocalizedStringResource {
        ReadingOutlinePicker.title(for: readingDepth, locale: locale)
    }

    var title: String { String(localized: titleResource()) }

    var choices: [Self] {
        var values: [Self] = [.off, .all] + (1...6).map { .levels($0) }
        // A file may specify a depth outside the menu's usual range.
        if !values.contains(self) { values.append(self) }
        return values
    }
}

extension OrgReadingDefaults.Scripts: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .braces: String(localized: "Only in { }")
        case .all: String(localized: "Even without { }")
        case .off: String(localized: "Leave as Written")
        }
    }

    fileprivate var choices: [Self] { [.braces, .all, .off] }
}

extension OrgReadingDefaults.Tags: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .all: String(localized: "On")
        case .off: String(localized: "Off")
        case .notInContents: String(localized: "Except in Contents")
        }
    }
    fileprivate var choices: [Self] { Self.allCases }
}

extension OrgReadingDefaults.Math: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .render: String(localized: "Typeset")
        case .verbatim: String(localized: "Show Source")
        case .off: String(localized: "None")
        }
    }
    fileprivate var choices: [Self] { Self.allCases }
}

extension OrgReadingDefaults.Timestamps: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .all: String(localized: "All")
        case .active: String(localized: "Active Only")
        case .inactive: String(localized: "Inactive Only")
        case .off: String(localized: "None")
        }
    }
    fileprivate var choices: [Self] { Self.allCases }
}

extension OrgReadingDefaults.Archived: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .all: String(localized: "Entire Tree")
        case .headline: String(localized: "Heading Only")
        case .off: String(localized: "None")
        }
    }
    fileprivate var choices: [Self] { Self.allCases }
}

extension OrgReadingDefaults.Tasks: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .all: String(localized: "All")
        case .todo: String(localized: "Unfinished Only")
        case .done: String(localized: "Completed Only")
        case .off: String(localized: "None")
        case .keywords: token
        }
    }
    fileprivate var choices: [Self] {
        let values: [Self] = [.all, .todo, .done, .off]
        return values.contains(self) ? values : values + [self]
    }
}

extension OrgReadingDefaults.Names: OrgReadingChoice {
    fileprivate var title: String {
        switch self {
        case .all: String(localized: "Show All")
        case .off: String(localized: "Don't Show")
        case .excluding(["LOGBOOK"]): String(localized: "Show All Except LOGBOOK")
        case .including, .excluding: token
        }
    }
    fileprivate var choices: [Self] { [.off, .all] }
    @MainActor fileprivate func control(_ label: LocalizedStringResource, selection: Binding<Self>, key: OrgSettingID)
        -> some View
    {
        var values = choices
        if key == .drawers { values.append(.excluding(["LOGBOOK"])) }
        if !values.contains(self) { values.append(self) }
        return ReadingMenu(label: label, selection: selection, valueLabel: Text(verbatim: title)) {
            ForEach(values, id: \.self) { Text(verbatim: $0.title).tag($0) }
        }
    }
}

/// Keep the typed key and its value titles identical in the row and in the confirmation.
private protocol OrgReadingField {
    func row(in rows: OrgReadingRows) -> AnyView
    func difference(from current: OrgReadingDefaults, to target: OrgReadingDefaults) -> ReadingSettingChange?
}

extension OrgSetting: OrgReadingField where Value: OrgReadingChoice {
    fileprivate func row(in rows: OrgReadingRows) -> AnyView { AnyView(rows.setting(self)) }

    fileprivate func difference(from current: OrgReadingDefaults, to target: OrgReadingDefaults)
        -> ReadingSettingChange?
    {
        let old = current[keyPath: fallback]
        let new = target[keyPath: fallback]
        guard old != new else { return nil }
        return (String(localized: id.label), old.title(for: id), new.title(for: id))
    }
}

extension OrgSettingID {
    fileprivate var field: any OrgReadingField {
        switch self {
        case .sectionNumbers: OrgSetting.sectionNumbers
        case .tableOfContents: OrgSetting.tableOfContents
        case .headlineLevels: OrgSetting.headlineLevels
        case .tags: OrgSetting.tags
        case .scripts: OrgSetting.scripts
        case .preserveBreaks: OrgSetting.preserveBreaks
        case .emphasis: OrgSetting.emphasis
        case .math: OrgSetting.math
        case .planning: OrgSetting.planning
        case .clocks: OrgSetting.clocks
        case .priority: OrgSetting.priority
        case .todo: OrgSetting.todo
        case .statistics: OrgSetting.statistics
        case .tasks: OrgSetting.tasks
        case .title: OrgSetting.title
        case .author: OrgSetting.author
        case .date: OrgSetting.date
        case .drawers: OrgSetting.drawers
        case .properties: OrgSetting.properties
        case .timestamps: OrgSetting.timestamps
        case .footnotes: OrgSetting.footnotes
        case .tables: OrgSetting.tables
        case .fixedWidth: OrgSetting.fixedWidth
        case .archived: OrgSetting.archived
        case .styleTodo: OrgSetting.styleTodo
        case .styleTags: OrgSetting.styleTags
        case .styleDates: OrgSetting.styleDates
        case .stylePriority: OrgSetting.stylePriority
        case .styleProgress: OrgSetting.styleProgress
        }
    }
}

extension AppPreferences {
    func setOrgDefaults(_ defaults: OrgReadingDefaults) {
        orgReadingDefaults = defaults == .surimono ? nil : defaults
    }
}

/// Both surfaces share the same rows; only the document can inherit a file instruction.
struct OrgReadingRows: View {
    var model: DocumentViewModel?
    let preferences: AppPreferences
    var changedOnly = false
    @Environment(\.settingsSearchHits) private var search
    @State private var defaultsNotationExpanded = false
    private var file: OrgFileInstructions { model?.orgFileInstructions ?? .init() }

    var body: some View {
        if let model {
            ReadingPanelGroups(groups: OrgReadingGroup.allCases, isFoldable: \.isFoldable) { group in
                if group == .notationStyling {
                    notationSection(
                        ids: group.settings, changedCount: model.orgGroupCounts(group).changed,
                        expanded: Binding(
                            get: { model.orgGroupExpanded(group) }, set: { model.setOrgGroupExpanded($0, for: group) }))
                } else {
                    ReadingPanelSection(
                        title: group.title,
                        expanded: group.isFoldable
                            ? Binding(
                                get: { model.orgGroupExpanded(group) },
                                set: { model.setOrgGroupExpanded($0, for: group) }) : nil,
                        counts: model.orgGroupCounts(group), ids: group.settings
                    ) { $0.field.row(in: self) }
                }
            }
            if !file.externalSettingsSources.isEmpty {
                ReadingSourceButton(
                    documentName: model.displayName, fileURL: model.fileURL,
                    sources: .externalSettings(
                        file.externalSettingsSources, additionalCount: file.additionalExternalSettingsCount)
                ) {
                    Text("Settings in another file are not read").underline()
                }
            }
        } else {
            let changed = preferences.orgReadingDefaults?.changedIDs(from: .surimono) ?? []
            VStack(alignment: .leading, spacing: 16) {
                ForEach(OrgReadingGroup.allCases, id: \.self) { group in
                    let ids = group.settings.filter { !changedOnly || changed.contains($0) }
                    if group == .notationStyling, !ids.isEmpty {
                        notationSection(
                            ids: ids, changedCount: group.settings.count { changed.contains($0) },
                            expanded: $defaultsNotationExpanded)
                    } else if !ids.isEmpty {
                        ReadingGroupHeader(title: group.title)
                        ForEach(ids, id: \.self) { $0.field.row(in: self) }
                    }
                }
            }
            .onChange(of: search, initial: true) {
                if search.canReveal, let target = search.anchors.first,
                    OrgReadingGroup.notationStyling.settings.contains(where: { $0.label.key == target })
                {
                    defaultsNotationExpanded = true
                }
            }
            .onChange(of: changedOnly, initial: true) {
                if changedOnly, !changed.isDisjoint(with: OrgReadingGroup.notationStyling.settings) {
                    defaultsNotationExpanded = true
                }
            }
        }
    }

    private func notationSection(ids: [OrgSettingID], changedCount: Int, expanded: Binding<Bool>) -> some View {
        var counts = ReadingGroupCounts()
        counts.changed = changedCount
        return DisclosureGroup(isExpanded: expanded) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Unstyled text keeps the original words and symbols. Hidden items stay hidden.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(ids, id: \.self) { $0.field.row(in: self) }
                if changedCount > 0 {
                    let label: LocalizedStringResource =
                        model == nil ? "Restore Shipping Styles" : "Use Inherited Styles"
                    Button(label) { resetNotation() }
                        .controlSize(.small)
                        .accessibilityIdentifier("org.notation.reset")
                }
            }
            .padding(.top, 8)
        } label: {
            ReadingGroupHeader(
                title: OrgReadingGroup.notationStyling.title, counts: expanded.wrappedValue ? .init() : counts
            )
            .accessibilityElement(children: .combine)
            .accessibilityRemoveTraits(.isHeader)
            .accessibilityAction { expanded.wrappedValue.toggle() }
            .accessibilityIdentifier("org.notation.disclosure")
        }
        .disclosureGroupStyle(PanelDisclosureStyle())
    }

    private func resetNotation() {
        let keys: [OrgSetting<Bool>] = [.styleTodo, .styleTags, .styleDates, .stylePriority, .styleProgress]
        if let model {
            model.resetOrgNotation(keys, file: file)
        } else {
            var defaults = preferences.orgReadingDefaults ?? .surimono
            for key in keys { defaults[keyPath: key.fallback] = OrgReadingDefaults.surimono[keyPath: key.fallback] }
            preferences.setOrgDefaults(defaults)
        }
    }

    private func notationIsHidden(_ id: OrgSettingID) -> Bool {
        // A binder can contain manuscripts with different visibility instructions.
        guard model?.binder == nil else { return false }
        let reading = model?.orgReading ?? OrgReadingSettings(defaults: preferences.orgReadingDefaults ?? .surimono)
        switch id {
        case .styleTodo: return !reading.resolve(.todo, file: file).value
        case .styleTags: return reading.resolve(.tags, file: file).value == .off
        case .stylePriority: return !reading.resolve(.priority, file: file).value
        case .styleDates:
            return !reading.resolve(.planning, file: file).value
                && reading.resolve(.timestamps, file: file).value == .off
        default: return false
        }
    }

    @ViewBuilder fileprivate func setting<Value: OrgReadingChoice>(_ key: OrgSetting<Value>) -> some View {
        let label = key.id.label
        let token = key.id.token
        let path = key.fallback
        let defaults = preferences.orgReadingDefaults ?? .surimono
        let resolved = model?.orgReading.resolve(key, file: file)
        let current = resolved?.value ?? defaults[keyPath: path]
        let inherited = resolved?.inherited ?? OrgReadingDefaults.surimono[keyPath: path]
        let changed = resolved.map { $0.layer == .document } ?? (current != inherited)
        let locked = resolved?.isLocked == true
        let editsDefaults = model == nil
        let set: @MainActor @Sendable (Value) -> Void = { [weak model, preferences] value in
            if let model {
                if !model.isWindowClosed { model.setOrgValue(value, for: key) }
            } else if editsDefaults {
                var updated = preferences.orgReadingDefaults ?? .surimono
                updated[keyPath: path] = value
                preferences.setOrgDefaults(updated)
            }
        }
        if !changedOnly || changed {
            let inheritedTitle = inherited.title(for: key.id)
            let help: String =
                if resolved?.source != nil {
                    ReadingResetHelp.file(value: inheritedTitle)
                } else if editsDefaults {
                    String(localized: "Restore shipping value: \(inheritedTitle)")
                } else if model?.appliedReadingPreset(for: .org) != nil {
                    String(localized: "Restore preset value: \(inheritedTitle)")
                } else {
                    ReadingResetHelp.app(format: "Org", value: inheritedTitle)
                }
            let row = VStack(alignment: .leading, spacing: 4) {
                ReadingSettingControl(
                    id: key.id, token: editsDefaults ? token : nil, changed: changed, locked: locked,
                    resetHelp: help, reset: { set(inherited) }
                ) {
                    current.control(label, selection: Binding(get: { current }, set: set), key: key.id)
                }
                if let model, model.binder != nil {
                    let values = model.manuscriptValues(
                        for: .org, specified: { $0.reading.contains(key.id) },
                        value: {
                            model.orgReading.resolve(key, file: $0.org ?? .init()).value.title(for: key.id)
                        })
                    if values.isEmpty {
                        let source: LocalizedStringResource =
                            changed
                            ? "This Document"
                            : model.appliedReadingPreset(for: .org) == nil ? "Format Default" : "Preset"
                        Text(source).font(.caption).foregroundStyle(PrintPalette.ink2)
                    }
                    ManuscriptValuesLabel(values: values)
                }
                if OrgReadingGroup.notationStyling.settings.contains(key.id), notationIsHidden(key.id) {
                    Text("Hidden by reading settings").font(.caption).foregroundStyle(.secondary)
                }
                if key.id == .headlineLevels {
                    Text("Deeper headings become list items.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let model, let source = resolved?.source {
                    ReadingFileReason(
                        documentName: model.displayName, fileURL: model.fileURL,
                        allowsFileChanges: model.orgDocumentReading.allowsFileChanges, source: source, changed: changed)
                }
                if let notes = resolved?.notes, !notes.isEmpty {
                    let marked = notes.count { $0.kind == .unnumberedHeading }
                    VStack(alignment: .leading, spacing: 4) {
                        if marked > 0 { Text("Headings marked :UNNUMBERED: \(marked)") }
                        if notes.contains(where: { $0.kind == .bodyContents }) {
                            Text("A table of contents appears at #+TOC: in the body.")
                        }
                        if notes.contains(where: { $0.kind == .excludedFromContents }) {
                            Text("Headings excluded from the table of contents: \(file.excludedHeadingCount)")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            if model == nil { row.settingSearchRow(label.key) } else { row }
        }
    }
}

struct OrgChangedSettingsFilter {
    var isOn = false

    func showsEmpty(_ current: OrgReadingDefaults) -> Bool { isOn && current == .surimono }

    mutating func didApply(_ values: OrgReadingDefaults) {
        if values == .surimono { isOn = false }
    }
}

struct OrgReadingDefaultsPane: View {
    @Environment(\.settingsSearchHits) private var search
    let preferences: AppPreferences
    var library: UserLibrary?
    #if DEBUG
        @State var filter = OrgChangedSettingsFilter(
            isOn: DebugSnapshot.orgDefaultsFixture?.changedOnly == true)
    #else
        @State var filter = OrgChangedSettingsFilter()
    #endif

    static func defaults(_ current: OrgReadingDefaults) -> ReadingDefaults<OrgReadingDefaults> {
        ReadingDefaults(
            builtIn: .surimono,
            alternatives: [
                .init(
                    values: .emacs, status: "Emacs defaults", action: "Use Emacs Defaults…",
                    confirmation: "Use Emacs Defaults", question: "Use Emacs defaults?")
            ],
            current: current)
    }

    static func differences(from current: OrgReadingDefaults, to target: OrgReadingDefaults) -> [ReadingSettingChange] {
        OrgReadingGroup.allCases.flatMap(\.settings).compactMap { $0.field.difference(from: current, to: target) }
    }

    var body: some View {
        let current = preferences.orgReadingDefaults ?? .surimono
        var controls = ReadingDefaultsControls(
            defaults: Self.defaults(current), format: .org, preferences: preferences, changedOnly: filter.isOn,
            library: library,
            differences: Self.differences,
            apply: { values in
                preferences.setOrgDefaults(values)
                filter.didApply(values)
            },
            rows: {
                Toggle("Show Only Changed Settings", isOn: $filter.isOn)
                    .toggleStyle(.checkbox)
                    .settingSearchRow("Show Only Changed Settings")
                if filter.showsEmpty(current), preferences.changedOpeningOptions(for: .org).isEmpty,
                    preferences.openingStyleID(for: .org) == nil
                {
                    Text("No settings differ from Surimono defaults").foregroundStyle(.secondary)
                } else {
                    OrgReadingRows(preferences: preferences, changedOnly: filter.isOn)
                }
            })
        #if DEBUG
            controls.snapshotTarget = DebugSnapshot.orgDefaultsFixture?.target
        #endif
        return controls.onChange(of: search, initial: true) {
            guard filter.isOn, search.canReveal, let target = search.anchors.first else { return }
            if target == FormatOpeningStyleControl.label.key, preferences.openingStyleID(for: .org) == nil {
                filter.isOn = false
                return
            }
            if let option = FormatDefaultOption.allCases.first(where: { $0.applies(to: .org) && $0.label.key == target }
            ),
                preferences.formatDefault(option, for: .org) == nil
            {
                filter.isOn = false
                return
            }
            guard let id = ReadingSettingID.allCases.first(where: { $0.label.key == target }),
                !current.changedIDs(from: .surimono).contains(id)
            else { return }
            filter.isOn = false
        }
    }
}
