import SurimonoCore
import SwiftUI

enum PageOverviewNavigation {
    struct UnitID: Hashable { let index: Int }

    static func units(count: Int, options: ViewOptions) -> [DisplayUnit] {
        SpreadLayout.units(
            pageCount: count, layout: options.layout, showsCoverAlone: options.showsCoverAlone,
            direction: options.direction)
    }

    static func slots(_ unit: DisplayUnit) -> [Int?] {
        switch unit {
        case .single(let page): [page - 1]
        case .spread(let left, let right): [left.map { $0 - 1 }, right.map { $0 - 1 }]
        }
    }

    static func selectedPage(_ selection: Int?, readingPage: Int, pageCount: Int) -> Int {
        if let selection, (0..<pageCount).contains(selection) { return selection }
        return min(max(0, readingPage), max(0, pageCount - 1))
    }

    static func step(
        from page: Int, horizontal: Int, vertical: Int, columns: Int, units: [DisplayUnit], rightToLeft: Bool = false
    ) -> Int {
        guard columns > 0, let index = SpreadLayout.unitIndex(containing: page + 1, in: units) else { return page }
        if vertical != 0 {
            let next = index + vertical * columns
            guard units.indices.contains(next) else { return page }
            let slot = slots(units[index]).firstIndex(of: page) ?? 0
            let row = slots(units[next])
            return row.indices.contains(slot) ? (row[slot] ?? row.compactMap { $0 }.first ?? page) : page
        }
        let start = index / columns * columns
        let end = min(start + columns, units.count)
        let row = Array(units[start..<end])
        let physicalRow = rightToLeft ? Array(row.reversed()) : row
        let ordered = physicalRow.flatMap { slots($0).compactMap { $0 } }
        guard let position = ordered.firstIndex(of: page) else { return page }
        if ordered.indices.contains(position + horizontal) { return ordered[position + horizontal] }
        // At a row's outer edge, keep the focus there instead of jumping to the opposite side.
        return page
    }

}

/// A window-local chooser over the paper, not a new render or a different reading position.
struct PageOverview: View {
    let model: DocumentViewModel
    @FocusState private var focused: Bool
    @State private var selection: Int?
    @Environment(\.displayScale) private var scale

    var body: some View {
        let units = model.displayUnits
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Page Overview").font(.headline)
                Spacer()
                Text(
                    verbatim: PageIndicator.text(
                        pages: model.visibleReadingPages.map { $0 + 1 }, pageCount: model.pageCount)
                )
                .monospacedDigit().foregroundStyle(PrintPalette.ink2)
                Button {
                    model.closePageOverview()
                } label: {
                    Label("Close Page Overview", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("page-overview.close")
            }
            .padding(.leading, 82).padding(.trailing, 18).padding(.vertical, 12)
            Divider()
            GeometryReader { geometry in
                let spread = model.viewOptions.layout == .spread
                let minimum: CGFloat = spread ? 210 : 120
                let columns = min(8, max(1, Int(max(0, geometry.size.width - 28) / minimum)))
                let groupWidth = min(
                    spread ? 290 : 170,
                    (max(70, geometry.size.width - 28) - CGFloat(columns - 1) * 12) / CGFloat(columns))
                grid(units: units, columns: columns, groupWidth: groupWidth)
            }
        }
        .background(PrintPalette.raised)
        .foregroundStyle(PrintPalette.ink)
        .accessibilityIdentifier("page-overview")
    }

    private func grid(units: [DisplayUnit], columns: Int, groupWidth: CGFloat) -> some View {
        let generation = model.thumbnailGeneration
        let marks = Set(model.bookmarkPages)
        let current = Set(model.visibleReadingPages)
        let rightToLeft = model.viewOptions.direction == .rightToLeft
        let selected = PageOverviewNavigation.selectedPage(
            selection, readingPage: model.logicalReadingPage, pageCount: model.pageCount)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(groupWidth), spacing: 12), count: columns), spacing: 14
                ) {
                    ForEach(units.indices, id: \.self) { index in
                        let slots = PageOverviewNavigation.slots(units[index])
                        let pages = slots.compactMap { $0 }
                        let width = max(32, (groupWidth - CGFloat(slots.count - 1) * 4 - 8) / CGFloat(slots.count))
                        HStack(alignment: .top, spacing: 4) {
                            ForEach(slots.indices, id: \.self) { index in
                                if let page = slots[index] {
                                    PageTile(
                                        model: model, page: page, generation: generation, width: width, scale: scale,
                                        pageTitle: nil, marked: marks.contains(page), current: current.contains(page),
                                        selected: focused && selected == page,
                                        rowMate: pages.first { $0 != page }, prefetchesNext: false
                                    ) { model.choosePageFromOverview(page) }
                                } else {
                                    Color.clear.frame(width: width, height: 1).accessibilityHidden(true)
                                }
                            }
                        }
                        // DisplayUnit already stores physical left/right placement independently of the UI language.
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(4)
                        .frame(width: groupWidth)
                        .background(PrintPalette.line.opacity(0.18), in: RoundedRectangle(cornerRadius: 7))
                        .id(PageOverviewNavigation.UnitID(index: index))
                    }
                }
                .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(14)
            }
            .focusable(interactions: .edit)
            .focused($focused)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Page Overview")
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return, .space]) { press in
                guard press.modifiers.isDisjoint(with: [.shift, .control, .option, .command]) else { return .ignored }
                switch press.key {
                case .return, .space: model.choosePageFromOverview(selected)
                default:
                    let horizontal = press.key == .leftArrow ? -1 : (press.key == .rightArrow ? 1 : 0)
                    let vertical = press.key == .upArrow ? -1 : (press.key == .downArrow ? 1 : 0)
                    let next = PageOverviewNavigation.step(
                        from: selected, horizontal: horizontal, vertical: vertical, columns: columns, units: units,
                        rightToLeft: rightToLeft)
                    selection = next
                    if let offset = SpreadLayout.unitIndex(containing: next + 1, in: units) {
                        proxy.scrollTo(PageOverviewNavigation.UnitID(index: offset))
                    }
                }
                return .handled
            }
            .onChange(of: model.pageCount) {
                if let selection, !(0..<model.pageCount).contains(selection) { self.selection = nil }
            }
            .onAppear {
                // After the lazy grid and window focus have been installed, not at the previous page view's event.
                Task { @MainActor in
                    if let offset = SpreadLayout.unitIndex(containing: selected + 1, in: units) {
                        proxy.scrollTo(PageOverviewNavigation.UnitID(index: offset), anchor: .top)
                    }
                    focused = true
                }
            }
        }
    }
}
