import SurimonoCore
import SwiftUI

/// Places its views in rows, starting a new row where the next view no longer fits.
struct PrintFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width, subviews: subviews)
        return CGSize(
            width: proposal.width.map { min($0, rows.map(\.width).max() ?? 0) } ?? rows.map(\.width).max() ?? 0,
            height: rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = alignment == .center ? bounds.midX - row.width / 2 : bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat?, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let next = row.width + (row.indices.isEmpty ? 0 : spacing) + size.width
            if let width, !row.indices.isEmpty, next > width {
                rows.append(row)
                row = Row(indices: [index], width: size.width, height: size.height)
            } else {
                row.indices.append(index)
                row.width = next
                row.height = max(row.height, size.height)
            }
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

struct PrintChoice<Value: Hashable> {
    let value: Value
    let title: LocalizedStringKey

    init(_ value: Value, _ title: LocalizedStringKey) {
        self.value = value
        self.title = title
    }
}

/// A group of choices in the tray's own colors; the chosen one is drawn in ai.
struct PrintSegments<Value: Hashable>: View {
    let label: LocalizedStringKey
    let options: [PrintChoice<Value>]
    let selection: Value
    let choose: (Value) -> Void
    @Environment(\.printAccent) private var accent
    @Environment(\.printAccentInk) private var accentInk

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row.fixedSize()
                #if DEBUG
                    .reportPrintFinishFrame(.row(label), selected: selectedTitle)
                #endif
            Picker(label, selection: Binding(get: { selection }, set: { choose($0) })) {
                ForEach(options, id: \.value) { option in
                    Text(option.title).tag(option.value)
                }
            }
            .pickerStyle(.menu)
            .tint(accent)
            .labelsHidden()
            #if DEBUG
                .reportPrintFinishFrame(.menu(label), selected: selectedTitle)
            #endif
        }
        // Keep the group's spoken name and value when its children change from buttons to a picker.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(label))
        .accessibilityValue(selectedTitle.map { Text($0) } ?? Text(verbatim: ""))
        .help(Text(label))
    }

    private var selectedTitle: LocalizedStringKey? {
        options.first { $0.value == selection }?.title
    }

    private var row: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button {
                    choose(option.value)
                } label: {
                    // Fit the row at a constant weight. Its side padding leaves room for the selected title.
                    Text(option.title)
                        .fontWeight(.regular)
                        .hidden()
                        .padding(.horizontal, 9)
                        .overlay {
                            Text(option.title)
                                .fontWeight(isOn ? .semibold : .regular)
                                .foregroundStyle(isOn ? accentInk : PrintPalette.ink2)
                        }
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .frame(height: 24)
                        .background(CornerRole.smallControl.shape.fill(isOn ? accent : .clear))
                        .contentShape(CornerRole.smallControl.shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                #if DEBUG
                    .reportPrintFinishFrame(.segment(option.title))
                #endif
            }
        }
        .padding(2)
        .background(CornerRole.largeControl.shape.fill(PrintPalette.hover))
    }
}

/// The quick choices of the print settings, between the sheets and the press bar. Everything else is in the sheet.
/// A menu is its name alone while its setting is the default and its name and value once the reader has set it, at any
/// width. The row never wraps and never holds the window wider than the rest of the print screen: where it runs out of
/// room, "All Print Settings…" keeps its icon alone, and then the menus become one (`PrintStripFold`).
struct PrintFinishStrip: View {
    @Bindable var model: DocumentViewModel
    /// What each menu takes in its current form, measured from a copy drawn out of sight: a folded menu has no view.
    @State private var widths: [Item: CGFloat] = [:]
    @State private var detailsWidth: CGFloat = 0
    @State private var detailsIconWidth: CGFloat = 0
    @State private var rowWidth: CGFloat = 0

    enum Item: Hashable {
        case furniture, breaks, contents, notes

        var title: LocalizedStringKey {
            switch self {
            case .furniture: "Header & Footer"
            case .breaks: "Page Breaks"
            case .contents: "Contents"
            case .notes: "Notes"
            }
        }

        var defaultValue: LocalizedStringKey {
            switch self {
            case .furniture, .notes: "None"
            case .breaks: "Do Not Break at Headings"
            case .contents: "Same Page as Text"
            }
        }

        var section: PrintFinishSection {
            switch self {
            case .furniture: .furniture
            case .breaks: .breaks
            case .contents: .contents
            case .notes: .notes
            }
        }
    }

    private static let spacing: CGFloat = 8

    var body: some View {
        let items = applicableItems
        let fold = PrintStripFold(
            available: rowWidth, itemWidths: items.map { widths[$0] ?? 0 }, detailsWidth: detailsWidth,
            detailsIconWidth: detailsIconWidth, spacing: Self.spacing)
        HStack(spacing: Self.spacing) {
            if fold.form == .combined {
                combinedMenu(items)
            } else {
                ForEach(items, id: \.self) { menu($0) }
            }
            Spacer(minLength: 0)
            detailsButton(iconOnly: fold.form != .full)
        }
        // Until everything is measured the row would show all the menus and then fold them.
        .opacity(rowWidth > 0 && detailsWidth > 0 && items.allSatisfy({ widths[$0] != nil }) ? 1 : 0)
        // The row takes the width it is given, so that it never holds the window wider than the rest of the screen;
        // the fold keeps what it shows inside.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: { width in
            if rowWidth != width { rowWidth = width }
        }
        .clipped()
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PrintPalette.chrome)
        .background(alignment: .topLeading) { measurements(items) }
        .overlay(alignment: .top) { Rectangle().fill(PrintPalette.line).frame(height: 1) }
    }

    var applicableItems: [Item] {
        var items: [Item] = [.furniture]
        if model.finishAppliesToText { items.append(.breaks) }
        if model.offersContentsFinish { items.append(.contents) }
        if model.offersNotes && model.notes.applies(to: model.layout) { items.append(.notes) }
        return items
    }

    /// The value a menu shows beside its name; nil while the setting is the default.
    private func value(of item: Item) -> LocalizedStringKey? {
        switch item {
        case .furniture:
            model.usesDocumentFurniture ? "As the Document" : PrintFurnitureChoice.stripTitle(model.furnitureChoice)
        case .breaks: PrintChapterBreakChoice.stripTitle(model.printFinish.breaks.h1)
        case .contents:
            model.contentsFinishRows.contains(.layout)
                ? PrintContentsChoice.stripTitle(model.printFinish.contents.placement) : nil
        case .notes: PrintNoteChoice.stripTitle(model.notes.isEnabled)
        }
    }

    private func measurements(_ items: [Item]) -> some View {
        ZStack(alignment: .leading) {
            ForEach(items, id: \.self) { item in
                menu(item)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.width
                    } action: { width in
                        if widths[item] != width { widths[item] = width }
                    }
            }
            detailsButton(iconOnly: false)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: { width in
                    if detailsWidth != width { detailsWidth = width }
                }
            detailsButton(iconOnly: true)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: { width in
                    if detailsIconWidth != width { detailsIconWidth = width }
                }
        }
        .hidden()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func detailsButton(iconOnly: Bool) -> some View {
        Button {
            model.isPrintFinishPresented.toggle()
        } label: {
            Group {
                if iconOnly {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 13))
                } else {
                    Text("All Print Settings…")
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(PrintPalette.ai)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                CornerRole.control.shape
                    .fill(model.isPrintFinishPresented ? PrintPalette.aiTint2 : .clear)
            )
            .contentShape(CornerRole.control.shape)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(
            iconOnly
                ? Text("All Print Settings…") + Text(verbatim: "\n")
                    + Text("Paper, margins, header and footer, page breaks, contents and note pages")
                : Text("Paper, margins, header and footer, page breaks, contents and note pages")
        )
        .accessibilityLabel(Text("All Print Settings…"))
    }

    /// The menus in one, where the row has no room for them side by side: each is a submenu under its own name.
    private func combinedMenu(_ items: [Item]) -> some View {
        Menu {
            ForEach(items, id: \.self) { item in
                if opensSectionDirectly(item) {
                    Button(item.title) { model.presentFinish(item.section) }
                } else {
                    Menu(item.title) { menuItems(item) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text("Print Settings").foregroundStyle(PrintPalette.ink)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(PrintPalette.ink2)
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(CornerRole.control.shape.fill(PrintPalette.hover))
            .contentShape(CornerRole.control.shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Print Settings")
        .help(Text("Header & Footer, Page Breaks, Contents Page and Notes"))
    }

    @ViewBuilder private func menuItems(_ item: Item) -> some View {
        switch item {
        case .furniture: PrintFurnitureChoice(model: model).menuItems
        case .breaks: PrintChapterBreakChoice(model: model).menuItems
        case .contents:
            if model.format == .latex {
                if model.contentsFinishRows.contains(.contents) {
                    Toggle("Print Contents", isOn: model.latexContentsBinding)
                }
                if model.contentsFinishRows.contains(.figures) {
                    Toggle("Print List of Figures", isOn: model.contentsBinding(\.showsFigures))
                }
                if model.contentsFinishRows.contains(.tables) {
                    Toggle("Print List of Tables", isOn: model.contentsBinding(\.showsTables))
                }
            } else if model.contentsFinishRows.contains(.layout) {
                PrintContentsChoice(model: model).menuItems.disabled(
                    model.printFinish.legacyTOC != nil && model.contentsFacts == nil)
            }
        case .notes: PrintNoteChoice(model: model).menuItems
        }
        Divider()
        Button("Open in All Settings") { model.presentFinish(item.section) }
    }

    private func opensSectionDirectly(_ item: Item) -> Bool {
        item == .contents && model.format != .latex && !model.contentsFinishRows.contains(.layout)
    }

    @ViewBuilder private func menu(_ item: Item) -> some View {
        if opensSectionDirectly(item) {
            Button {
                model.presentFinish(item.section)
            } label: {
                Text(item.title)
                    .font(.system(size: 12)).foregroundStyle(PrintPalette.ink)
                    .padding(.horizontal, 8).frame(height: 28)
                    .background(CornerRole.control.shape.fill(PrintPalette.hover))
                    .contentShape(CornerRole.control.shape)
            }
            .buttonStyle(.plain).fixedSize()
        } else {
            choiceMenu(item)
        }
    }

    private func choiceMenu(_ item: Item) -> some View {
        Menu {
            menuItems(item)
        } label: {
            let value = value(of: item)
            HStack(spacing: 5) {
                Text(item.title).foregroundStyle(value == nil ? PrintPalette.ink : PrintPalette.ink2)
                if let value { Text(value).fontWeight(.semibold).foregroundStyle(PrintPalette.ink) }
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(PrintPalette.ink2)
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(CornerRole.control.shape.fill(PrintPalette.hover))
            .contentShape(CornerRole.control.shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(
            Text(value(of: item) ?? (item == .contents && model.format == .latex ? "As Written" : item.defaultValue))
        )
        .help(Text(item.title))
    }
}

struct PrintFurnitureChoice: View {
    @Bindable var model: DocumentViewModel

    static let choices: [PrintChoice<PageFurniture.Preset>] = [
        .init(.none, "None"), .init(.number, "Page Number"), .init(.name, "File Name + Number"),
        .init(.nameAndDate, "File Name, Date + Number"), .init(.custom, "Specify Contents…"),
    ]

    var body: some View {
        // The names are long for one row of the sheet, and a gray box of five reads as a menu left open.
        if model.themeFormat == .latex {
            PrintRadioRow(title: "As the Document", isOn: model.usesDocumentFurniture) {
                model.chooseDocumentFurniture()
            }
        }
        PrintRadioList(
            label: "Header & Footer", options: Self.choices,
            selection: model.usesDocumentFurniture ? nil : model.furnitureChoice,
            choose: { model.chooseFurniture($0) })
    }

    @ViewBuilder var menuItems: some View {
        if model.themeFormat == .latex {
            Button("As the Document") { model.chooseDocumentFurniture() }
                .accessibilityAddTraits(model.usesDocumentFurniture ? .isSelected : [])
        }
        ForEach(Self.choices, id: \.value) { choice in
            Button(choice.title) { model.chooseFurniture(choice.value) }
                .accessibilityAddTraits(
                    !model.usesDocumentFurniture && model.furnitureChoice == choice.value ? .isSelected : [])
        }
    }

    /// What the strip shows beside the name; nothing while there is no header or footer.
    static func stripTitle(_ value: PageFurniture.Preset) -> LocalizedStringKey? {
        value == .none ? nil : choices.first { $0.value == value }?.title
    }
}

struct PrintChapterBreakChoice: View {
    @Bindable var model: DocumentViewModel

    static let choices: [PrintChoice<HeadingBreak>] = [
        .init(.none, "Do Not Break at Headings"), .init(.page, "New Page for Each Chapter"),
        .init(.rightPage, "Chapters from Right Page"),
    ]

    var body: some View {
        PrintSegments(label: "Page Breaks", options: Self.choices, selection: model.printFinish.breaks.h1) {
            model.printFinish.breaks.h1 = $0
        }
    }

    @ViewBuilder var menuItems: some View {
        ForEach(Self.choices, id: \.value) { choice in
            Button(choice.title) { model.printFinish.breaks.h1 = choice.value }
                .accessibilityAddTraits(model.printFinish.breaks.h1 == choice.value ? .isSelected : [])
        }
    }

    /// What the strip shows beside the name; nothing while headings do not break the page.
    static func stripTitle(_ value: HeadingBreak) -> LocalizedStringKey? {
        value == .none ? nil : choices.first { $0.value == value }?.title
    }
}

struct PrintNoteChoice: View {
    @Bindable var model: DocumentViewModel

    static let choices: [PrintChoice<Bool>] = [.init(false, "None"), .init(true, "Notes On")]

    var body: some View {
        PrintSegments(label: "Notes", options: Self.choices, selection: model.notes.isEnabled) {
            model.notes.isEnabled = $0
        }
    }

    @ViewBuilder var menuItems: some View {
        ForEach(Self.choices, id: \.value) { choice in
            Button(choice.title) { model.notes.isEnabled = choice.value }
                .accessibilityAddTraits(model.notes.isEnabled == choice.value ? .isSelected : [])
        }
    }

    /// What the strip shows beside the name; nothing while there are no notes.
    static func stripTitle(_ isEnabled: Bool) -> LocalizedStringKey? {
        isEnabled ? "Notes On" : nil
    }
}

struct PrintContentsChoice: View {
    @Bindable var model: DocumentViewModel

    static let choices: [PrintChoice<ContentsFinish.Placement>] = [
        .init(.inline, "Same Page as Text"), .init(.page, "Separate Page"),
    ]

    var body: some View {
        PrintSegments(label: "Placement", options: Self.choices, selection: model.printFinish.contents.placement) {
            model.editContents(\.placement, $0)
        }
    }

    @ViewBuilder var menuItems: some View {
        ForEach(Self.choices, id: \.value) { choice in
            Button(choice.title) { model.editContents(\.placement, choice.value) }
                .accessibilityAddTraits(model.printFinish.contents.placement == choice.value ? .isSelected : [])
        }
    }

    static func stripTitle(_ value: ContentsFinish.Placement) -> LocalizedStringKey? {
        value == .page ? "Separate Page" : nil
    }
}
