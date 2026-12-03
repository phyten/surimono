import SurimonoCore
import SurimonoRendering
import SwiftUI

/// The fixed-format panels retain their manuscript controls. Their common paper settings start collapsed.
struct DocumentOpeningDisclosure: View {
    let model: DocumentViewModel
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Page Turn and Print Layout", isExpanded: $expanded) {
            DocumentOpeningRows(model: model, format: model.format, includesOuter: true)
                .padding(.top, 8)
            DocumentDefaultsLink(model: model, format: model.format)
        }
    }
}

struct DocumentScopePanel: View {
    let model: DocumentViewModel
    @State private var selection: DocumentFormat?
    @State private var showsOuter = false
    @Environment(\.locale) private var locale

    private var selected: DocumentFormat? {
        if let selection, model.readingFormats.contains(where: { $0.format == selection }) { return selection }
        return model.currentReadingFormat
    }

    var body: some View {
        SidePanel("Reading Settings", width: ReadingPanelMetrics.width) {
            PanelIconButton("xmark", label: "Close") { model.isReadingPanelOpen = false }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.binder != nil {
                        if let format = selected {
                            if model.readingFormats.count > 1 {
                                ScopePicker("Format", selection: Binding(get: { format }, set: { selection = $0 })) {
                                    ForEach(model.readingFormats) { scope in
                                        Text("\(scope.format.displayName) · \(scope.count) documents").tag(scope.format)
                                    }
                                }
                            } else {
                                Text(verbatim: format.displayName).font(.headline)
                            }
                            if let current = model.currentReadingItem, current.format != format {
                                Text("Viewing: \(current.name)").font(.callout).foregroundStyle(PrintPalette.ink2)
                            }
                            if let names = model.binder?.items.filter({ $0.format == format }).map(\.name),
                                !names.isEmpty
                            {
                                let visible =
                                    ListFormatter.localizedString(byJoining: Array(names.prefix(2)))
                                    + (names.count > 2 ? "…" : "")
                                Text("Applies to: \(visible)")
                                    .font(.callout.weight(.medium))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("Applies to this format in this binder. Each manuscript keeps its instructions.")
                                .font(.caption).foregroundStyle(PrintPalette.ink2)
                            DocumentFormatPresetPicker(model: model, format: format)
                            BinderInstructionDetails(model: model, format: format)
                            DocumentOpeningRows(model: model, format: format, includesOuter: false)
                            if format.supportsCJKEmphasis { CJKEmphasisControl(model: model, format: format) }
                            if format == .org {
                                OrgReadingRows(model: model, preferences: model.preferences)
                            } else {
                                ForEach(DocumentsChapter.rows(for: format), id: \.id) { item in
                                    binderReading(item.id, format: format)
                                }
                            }
                            DocumentDefaultsLink(model: model, format: format)
                        }
                        Rectangle().fill(PrintPalette.line2).frame(height: 1).accessibilityHidden(true)
                        DisclosureGroup("Entire Binder", isExpanded: $showsOuter) {
                            DocumentOuterRows(model: model).padding(.top, 6)
                        }
                    } else {
                        Text(verbatim: model.format.displayName).font(.headline)
                        Text("This Document").font(.caption).foregroundStyle(PrintPalette.ink2)
                        DocumentFormatPresetPicker(model: model, format: model.format)
                        DocumentOpeningRows(model: model, format: model.format, includesOuter: true)
                        DocumentDefaultsLink(model: model, format: model.format)
                    }
                }
                .font(.callout)
                .controlSize(.small)
            }
        }
        .tint(PrintPalette.ink)
        .overlay(alignment: .leading) { Rectangle().fill(PrintPalette.line2).frame(width: 1) }
        .onAppear { selection = model.currentReadingFormat }
    }

    @ViewBuilder private func binderReading(_ id: ReadingSettingID, format: DocumentFormat) -> some View {
        let defaults = model.documentReadingDefaults
        if let row = model.formatReading.resolve(id, for: format, defaults: defaults, allowsFileChanges: false) {
            let inherits =
                id == .sectionNumbers && model.formatReading.usesStyleForSectionNumbers(for: format, defaults: defaults)
            let presetChoosesRow =
                model.appliedReadingPreset(for: format)?.values.reading.resolve(id, for: format)?.isChanged == true
            let inheritedSource: LocalizedStringResource = presetChoosesRow ? "Preset" : "Format Default"
            if id == .preserveBreaks, case .toggle(let present) = row {
                ScopePicker(
                    id.label,
                    selection: Binding<Bool?>(
                        get: { present.layer == .document ? present.value : nil },
                        set: { model.formatReading.setPreserveBreaks($0, for: format) })
                ) {
                    Text(
                        verbatim: String(localized: id.toggleTitle(present.inherited)) + " · "
                            + String(localized: inheritedSource)
                    ).tag(nil as Bool?)
                    Text("On").tag(Optional(true))
                    Text("Off").tag(Optional(false))
                }
            } else {
                FormatReadingControl(
                    format: format, id: id, row: row,
                    resetHelp: row.resetHelp(format: format.displayName, id: id, inheritsStyle: inherits),
                    documentName: model.displayName, fileURL: nil, allowsFileChanges: false, inheritsStyle: inherits,
                    set: {
                        model.formatReading.set(
                            $0, for: id, format: format, defaults: defaults, allowsFileChanges: false)
                    },
                    revert: { model.formatReading.revert(id, for: format) })
            }
            let values = model.manuscriptValues(
                for: format, specified: { $0.reading.contains(id) },
                value: { item in
                    let file = id == .tableOfContents ? item.contents : item.numbers
                    let resolved = model.formatReading.resolve(
                        id, for: format, file: file, defaults: defaults, allowsFileChanges: false)
                    let inheritsStyle =
                        id == .sectionNumbers
                        && model.formatReading.usesStyleForSectionNumbers(for: format, file: file, defaults: defaults)
                    if inheritsStyle { return String(localized: LocalizedStringResource("From Style", locale: locale)) }
                    switch resolved {
                    case .toggle(let present): return String(localized: id.toggleTitle(present.value))
                    case .outline(let present, let depth):
                        return String(
                            localized: ReadingOutlinePicker.title(
                                for: present.value ? depth.value : nil, locale: locale))
                    case nil: return ""
                    }
                })
            if id != .preserveBreaks && !inherits && values.isEmpty {
                Text(row.isChanged ? "This Document" : inheritedSource).font(.caption).foregroundStyle(
                    PrintPalette.ink2)
            }
            ManuscriptValuesLabel(values: values)
        }
    }
}

struct ManuscriptValuesLabel: View {
    let values: [String]

    var body: some View {
        if !values.isEmpty {
            let joined = values.joined(separator: " · ")
            Text(
                values.count == 1
                    ? LocalizedStringResource("Manuscript: \(joined)")
                    : LocalizedStringResource("Varies by manuscript: \(joined)")
            )
            .font(.caption).foregroundStyle(PrintPalette.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DocumentOuterRows: View {
    let model: DocumentViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScopePicker(
                "Page Turn",
                selection: Binding(
                    get: { Optional(model.viewOptions.transition.rawValue) },
                    set: { raw in
                        if let turn = raw.flatMap(ViewOptions.Transition.init(rawValue:)) {
                            model.updateViewOptions { $0.transition = turn }
                        }
                    })
            ) { OpeningOptionValues(option: .pageTurn) }
            ScopePicker(
                "Print Layout",
                selection: Binding(
                    get: { Optional(model.layoutID) },
                    set: { if let id = $0 { model.layoutID = id } })
            ) { OpeningOptionValues(option: .printLayout) }
            if model.binder != nil && model.usesPrintTheme {
                ScopePicker(
                    "Binder Text Size",
                    selection: Binding(
                        get: { model.hasBinderTextSize },
                        set: { explicit in
                            if explicit { model.setTextScale(model.textScale) } else { model.followMemberTextSizes() }
                        })
                ) {
                    Text("Follow Each Format’s Text Size").tag(false)
                    Text("Custom").tag(true)
                }
                if model.hasBinderTextSize {
                    TextSizeField(title: "Text Size", scale: model.textScale, onChange: model.setTextScale)
                }
            }
            if model.binder != nil
                && model.readingFormats.contains(where: { FormatDefaultOption.blockNumbers.applies(to: $0.format) })
            {
                ScopePicker(
                    "Binder Code Line Numbers",
                    selection: Binding(
                        get: { model.binderLineNumbers?.rawValue },
                        set: { raw in
                            if let value = raw.flatMap(CodeBlockOptions.LineNumbers.init(rawValue:)) {
                                model.setCodeLineNumbers(value)
                            } else {
                                model.followMemberCodeNumbers()
                            }
                        })
                ) {
                    Text("Follow Each Format").tag(nil as String?)
                    Divider()
                    OpeningOptionValues(option: .blockNumbers)
                }
            }

        }
    }
}

private struct DocumentOpeningRows: View {
    let model: DocumentViewModel
    let format: DocumentFormat
    let includesOuter: Bool
    @Environment(\.locale) private var locale

    private var options: [FormatDefaultOption] {
        FormatDefaultOption.allCases.filter {
            $0 != .pageTurn && $0 != .printLayout && $0.applies(to: format)
                && ($0 != .fitTallImage || model.imageBundle == nil)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if includesOuter {
                DocumentOuterRows(model: model)
                if model.offersLaTeXComposition { LaTeXCompositionPicker(model: model) }
                if model.usesHTMLPreset {
                    ScopePicker(
                        "HTML Preset", selection: model.controlBinding(get: \.presetID, set: { $0.choosePreset($1) })
                    ) {
                        ForEach(model.library.presets) { preset in
                            Text(verbatim: preset.displayName(language: model.language)).tag(preset.id)
                        }
                    }
                }
            }
            if format == .html && model.binder != nil {
                ScopePicker("HTML Preset", selection: stored("htmlCleanup")) {
                    let preset = model.appliedReadingPreset(for: format)?.values.htmlCleanup
                    let cleanup = model.library.presets.first { $0.id == (preset ?? model.presetID) }
                    let source: LocalizedStringResource = preset == nil ? "Binder" : "Preset"
                    Text(
                        verbatim: [cleanup?.displayName(language: model.language), String(localized: source)].compactMap
                        { $0 }.joined(separator: " · ")
                    ).tag(nil as String?)
                    Divider()
                    ForEach(model.library.presets) { preset in
                        Text(verbatim: preset.displayName(language: model.language)).tag(Optional(preset.id))
                    }
                }
            }
            if format == .plainText {
                if model.binder != nil
                    && model.result?.memberInstructions.values.contains(where: { $0.isSourceCode }) == true
                {
                    ScopePicker("Line Numbers", selection: stored("sourceNumbers")) {
                        let preset = model.appliedReadingPreset(for: format)?.values.sourceNumbers
                        let numbers = preset ?? model.binderLineNumbers ?? model.preferences.codeLineNumbers.source
                        let source: LocalizedStringResource =
                            preset != nil ? "Preset" : model.binderLineNumbers != nil ? "Binder" : "Format Default"
                        Text(verbatim: String(localized: numbers.title) + " · " + String(localized: source)).tag(
                            nil as String?)
                        Divider()
                        OpeningOptionValues(option: .blockNumbers)
                    }
                } else if model.binder == nil && model.sourceLanguage != nil {
                    ScopePicker("Line Numbers", selection: documentValue(.blockNumbers)) {
                        OpeningOptionValues(option: .blockNumbers)
                    }
                }
            }
            ForEach(options, id: \.self) { option in
                if model.binder != nil || option == .fitTallImage || option == .repeatTableHeaders {
                    memberRow(option)
                } else if option == .textSize {
                    ReadingChoiceRow(
                        title: Text("Text Size").font(.callout),
                        picker: TextSizeField(title: "Text Size", scale: model.textScale, onChange: model.setTextScale)
                    ) { EmptyView() }
                } else {
                    ScopePicker(option.label, selection: documentValue(option)) { OpeningOptionValues(option: option) }
                }
            }
        }
        .controlSize(.small)
    }

    private func stored(_ key: String) -> Binding<String?> {
        Binding(
            get: { model.localOpeningChoices[format.rawValue]?[key] },
            set: { model.storeReadingOption(key, for: format, value: $0) })
    }

    @ViewBuilder private func memberRow(_ option: FormatDefaultOption) -> some View {
        let choice = Binding<String?>(
            get: { model.localOpening(option, for: format) },
            set: { model.setLocalOpening(option, for: format, to: $0) })
        if option == .textSize {
            let fallback = model.inheritedMemberTextScale(for: format)
            ScopePicker(
                option.label,
                selection: Binding(
                    get: { choice.wrappedValue != nil },
                    set: { choice.wrappedValue = $0 ? String(TextScale.percent(fallback)) : nil })
            ) {
                Text(verbatim: inheritedLabel(for: option)).tag(false)
                Text("Custom").tag(true)
            }
            let fallbackPercent = choice.wrappedValue.flatMap(Int.init) ?? TextScale.percent(fallback)
            let values = model.manuscriptValues(
                for: format, specified: { $0.hasTextSize },
                value: {
                    $0.textScale.map(TextScale.percent) ?? fallbackPercent
                })
            ManuscriptValuesLabel(
                values: values.map { TextScale.scale(percent: $0).formatted(.percent.locale(locale)) })
            if let raw = choice.wrappedValue, let percent = Int(raw) {
                TextSizeField(title: "Text Size", scale: TextScale.scale(percent: percent)) {
                    choice.wrappedValue = String(TextScale.percent($0))
                }
            }
        } else {
            ScopePicker(
                option.label, selection: choice, reset: choice.wrappedValue == nil ? nil : { choice.wrappedValue = nil }
            ) {
                Text(verbatim: inheritedLabel(for: option)).tag(nil as String?)
                Divider()
                OpeningOptionValues(option: option)
            }
        }
    }

    private func inheritedLabel(for option: FormatDefaultOption) -> String {
        let raw = model.fallbackMemberValue(option, for: format)
        let origin: LocalizedStringResource =
            if model.appliedReadingPreset(for: format)?.values.opening[option.rawValue] != nil {
                "Preset"
            } else if model.inheritsBinderValue(option, for: format) { "Binder" } else { "Format Default" }
        return option.valueTitle(raw, locale: locale) + " · " + String(localized: origin)
    }

    private func documentValue(_ option: FormatDefaultOption) -> Binding<String?> {
        Binding(
            get: {
                switch option {
                case .blockNumbers: model.codeBlock.lineNumbers.rawValue
                case .keepHeadings: String(model.printFinish.breaks.keepsHeadingsWithText)
                case .keepTables: String(model.printFinish.breaks.keepsTablesWhole)
                case .keepCodeBlocks: String(model.printFinish.breaks.keepsCodeBlocksWhole)
                default: nil
                }
            },
            set: { raw in
                guard let raw else { return }
                switch option {
                case .blockNumbers:
                    if let numbers = CodeBlockOptions.LineNumbers(rawValue: raw) {
                        model.setCodeLineNumbers(numbers)
                    }
                case .keepHeadings:
                    if let keep = Bool(raw) { model.printFinish.breaks.keepsHeadingsWithText = keep }
                case .keepTables:
                    if let keep = Bool(raw) { model.printFinish.breaks.keepsTablesWhole = keep }
                case .keepCodeBlocks:
                    if let keep = Bool(raw) { model.printFinish.breaks.keepsCodeBlocksWhole = keep }
                default: break
                }
            })
    }
}

private struct DocumentDefaultsLink: View {
    let model: DocumentViewModel
    let format: DocumentFormat

    var body: some View {
        Button("Edit Format Defaults…") {
            BandArrangementEditorSession.showSection(.documents, preferences: model.preferences)
            model.preferences.settingsDocumentFormat = format
            AppKitShell.current?.showSettings(nil)
        }
        .font(.callout)
        .tint(PrintPalette.ink)
    }
}

private struct BinderInstructionDetails: View {
    let model: DocumentViewModel
    let format: DocumentFormat
    @State private var expanded = false

    var body: some View {
        let rows =
            model.binder?.items.compactMap { item -> (BinderModel.Item, MemberInstructions)? in
                guard item.format == format, let info = model.result?.memberInstructions[item.url], info.count > 0
                else { return nil }
                return (item, info)
            } ?? []
        if !rows.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
                ForEach(rows, id: \.0.id) { item, info in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: item.name).bold()
                        ForEach(ReadingSettingID.allCases.filter(info.reading.contains), id: \.self) { Text($0.label) }
                        if info.hasTextSize { Text("Text Size") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } label: {
                Text("File instructions: \(rows.reduce(0) { $0 + $1.1.count }) in \(rows.count) documents")
            }
            .font(.caption)
        }
    }
}

private struct ScopePicker<Value: Hashable, Options: View>: View {
    let label: LocalizedStringResource
    @Binding var selection: Value
    let reset: (() -> Void)?
    @ViewBuilder let options: Options

    init(
        _ label: LocalizedStringResource, selection: Binding<Value>, reset: (() -> Void)? = nil,
        @ViewBuilder options: () -> Options
    ) {
        self.label = label
        _selection = selection
        self.reset = reset
        self.options = options()
    }

    var body: some View {
        ReadingChoiceRow(
            title: Text(label).font(.callout).fontWeight(reset == nil ? .regular : .semibold),
            picker: Picker(label, selection: $selection) { options }
                .labelsHidden().pickerStyle(.menu)
                .accessibilityIdentifier("document.reading." + label.key)
                .frame(width: 130, alignment: .trailing)
        ) {
            if let reset {
                ReadingResetButton(
                    help: String(localized: "Restore Default"), name: Text("Revert \(String(localized: label))"),
                    action: reset)
            }
        }
        .tint(PrintPalette.ink)
    }
}
