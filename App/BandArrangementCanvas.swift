import SurimonoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - The miniature window

enum MiniatureMetrics {
    static let chipHeight: CGFloat = 26
    static let chipSpacing: CGFloat = 3
    static let bandHeight: CGFloat = 38
}

struct ArrangementMiniature: View {
    let session: BandArrangementEditorSession
    let accessibilityFocus: AccessibilityFocusState<BandEditorSelection?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            MiniatureBandLayout(fixedPrefix: 2) {
                TrafficLightDots()
                Text("File Name")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PrintPalette.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .help("The file name always follows the traffic lights.")
                    .accessibilityLabel(Text("File Name"))
                    .accessibilityValue(Text("Fixed"))
                ZoneEditor(session: session, accessibilityFocus: accessibilityFocus, zone: .topLeft)
                ZoneEditor(session: session, accessibilityFocus: accessibilityFocus, zone: .topRight)
                if !docksMore { MoreLock() }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: MiniatureMetrics.bandHeight)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named("band-editor"))
            } action: {
                session.layoutFrames["topBand"] = $0
            }
            .background(PrintPalette.raised)
            .overlay(alignment: .bottom) { Divider() }
            Paper(spread: true)
                .frame(height: session.mode == .split ? 46 : 72)
            if session.mode == .split {
                MiniatureBandLayout(fixedPrefix: 0) {
                    ZoneEditor(session: session, accessibilityFocus: accessibilityFocus, zone: .bottomLeft)
                    ZoneEditor(session: session, accessibilityFocus: accessibilityFocus, zone: .bottomRight)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(minHeight: MiniatureMetrics.bandHeight)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .named("band-editor"))
                } action: {
                    session.layoutFrames["bottomBand"] = $0
                }
                .background(PrintPalette.raised)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .clipShape(CornerRole.toast.shape)
        .overlay(CornerRole.toast.shape.strokeBorder(PrintPalette.line2))
        .shadow(color: PrintPalette.popShadow, radius: 6, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Toolbar Arrangement"))
    }

    /// As in the window: Print last on the top right stays after "…".
    private var docksMore: Bool { session.arrangement.topRight.last { $0.item != nil } == .part(.print) }
}

private struct TrafficLightDots: View {
    var body: some View {
        HStack(spacing: 6) {
            ForEach([0xED6A5E, 0xF4BF4F, 0x61C554], id: \.self) { hex in
                Circle()
                    .fill(
                        Color(
                            .sRGB, red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                            blue: Double(hex & 0xFF) / 255)
                    )
                    .overlay(Circle().strokeBorder(PrintPalette.line2, lineWidth: DisplayAccessibility.hairline))
                    .frame(width: 10, height: 10)
            }
        }
        .accessibilityHidden(true)
    }
}

/// "…" stays where it is: every operation is also available there.
private struct MoreLock: View {
    var body: some View {
        Image(systemName: "ellipsis.circle")
            .font(.system(size: 13))
            .foregroundStyle(PrintPalette.ink2)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "lock.fill").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(PrintPalette.ink3)
                    .padding(1)
                    .background(Circle().fill(PrintPalette.raised))
                    .offset(x: 3, y: 3)
            }
            .frame(width: 24, height: MiniatureMetrics.chipHeight)
            .help("“…” is fixed. All operations are also available here.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("More")
            .accessibilityValue(Text("Fixed"))
    }
}

private struct Paper: View {
    let spread: Bool

    var body: some View {
        ZStack {
            PrintPalette.stage
            HStack(spacing: 2) {
                ForEach(0..<(spread ? 2 : 1), id: \.self) { _ in
                    Rectangle().fill(PrintPalette.pictogramPaper)
                        .aspectRatio(0.72, contentMode: .fit)
                        .shadow(color: PrintPalette.paperShadow, radius: 2, y: 1)
                }
            }
            .padding(.vertical, 10)
        }
        .accessibilityHidden(true)
    }
}

/// One zone of the miniature: its entries in order, wrapping when the zone is crowded, the insertion marker while a
/// drag hovers, and "…" before Print when Print is last on the top right.
private struct ZoneEditor: View {
    let session: BandArrangementEditorSession
    let accessibilityFocus: AccessibilityFocusState<BandEditorSelection?>.Binding
    let zone: BandZoneID
    @FocusState private var focusedChip: BandEditorSelection?

    var body: some View {
        let entries = session.arrangement[zone]
        let space = "zone-\(zone.rawValue)"
        let targeted = session.dropTarget.map { if case .zone(zone, _) = $0 { true } else { false } } ?? false
        FlowLayout(spacing: MiniatureMetrics.chipSpacing) {
            ForEach(Self.identified(entries), id: \.id) { index, entry, _ in
                if zone == .topRight, entry == .part(.print), entries[(index + 1)...].allSatisfy({ $0 == .separator }) {
                    MoreLock()
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: DockedMoreFrame.self, value: geometry.frame(in: .named(space)))
                            }
                        }
                }
                EntryChip(
                    session: session, accessibilityFocus: accessibilityFocus,
                    location: BandEntryLocation(destination: .zone(zone), index: index), entry: entry,
                    didMoveWithKeys: { focusedChip = session.selection }
                )
                .focused($focusedChip, equals: entry.item.map(BandEditorSelection.part) ?? .separator(zone, index))
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: BandChipFrames.self, value: [index: geometry.frame(in: .named(space))])
                    }
                }
            }
        }
        .padding(3)
        .frame(minWidth: entries.isEmpty ? 74 : 0, minHeight: MiniatureMetrics.chipHeight + 6, alignment: .leading)
        .overlay {
            if entries.isEmpty {
                Text(verbatim: zone.editorName).font(.system(size: 10)).foregroundStyle(PrintPalette.ink3)
                    .lineLimit(1).fixedSize().allowsHitTesting(false)
            }
        }
        .background {
            CornerRole.largeControl.shape
                .fill(
                    targeted
                        ? DisplayAccessibility.shared.options.fill(
                            .accentColor, opacity: 0.12, over: PrintPalette.raised) : .clear)
            CornerRole.largeControl.shape
                .strokeBorder(
                    targeted
                        ? (DisplayAccessibility.shared.options.increasedContrast
                            ? PrintPalette.ink2 : Color.accentColor) : PrintPalette.line3,
                    style: StrokeStyle(lineWidth: targeted ? 1.5 : 1, dash: targeted ? [] : [3, 3])
                )
                .opacity(entries.isEmpty || session.dropTarget != nil ? 1 : 0)
        }
        .overlay(alignment: .topLeading) {
            if case .zone(zone, let index) = session.dropTarget,
                let marker = session.dropMarker
                    ?? BandEditorDrop.Slots(zone: zone, session: session).marker(at: index)
            {
                AppCornerShape.capsule.fill(Color.accentColor)
                    .frame(width: 2.5, height: marker.height)
                    .offset(x: marker.minX, y: marker.minY)
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named("band-editor"))
        } action: {
            session.layoutFrames[zone.rawValue] = $0
        }
        .coordinateSpace(.named(space))
        .onPreferenceChange(DockedMoreFrame.self) { frame in
            if zone == .topRight { session.dockedMoreFrame = frame }
        }
        .onPreferenceChange(BandChipFrames.self) { frames in
            // Publish one complete layout. An unmeasured zone accepts drops at its end.
            let ordered = (0..<entries.count).compactMap { frames[$0] }
            session.chipFrames[zone] = ordered.count == entries.count ? ordered : []
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: zone.editorName))
        .accessibilityAction(named: Text("Add Separator")) {
            session.insertSeparator(in: zone, at: entries.count)
        }
    }

    /// Separators look alike; numbering them within the zone keeps each chip's identity while the parts move.
    static func identified(_ entries: [BandEntry]) -> [(index: Int, entry: BandEntry, id: String)] {
        var separators = 0
        return entries.enumerated().map { index, entry in
            switch entry {
            case .part(let item): return (index, entry, item.rawValue)
            case .separator:
                separators += 1
                return (index, entry, "\(BandEntry.separatorToken)-\(separators)")
            }
        }
    }
}

/// Under the miniature: whether it shows unsaved changes, what the last step did, and why some separators look faint.
struct MiniatureNotes: View {
    let session: BandArrangementEditorSession

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            // How to edit, which the miniature itself does not show: the inspector below explains a selected part.
            Text("Drag parts to arrange them. Select one to see what it does.")
                .foregroundStyle(PrintPalette.ink2)
            if session.message == nil, !session.hasIdleSeparators {
                Text("Narrow windows hide parts of the toolbar.")
                    .foregroundStyle(PrintPalette.ink2)
            }
            if let message = session.message {
                Label {
                    Text(verbatim: message.text)
                } icon: {
                    Image(systemName: message.isWarning ? "exclamationmark.circle" : "checkmark.circle")
                }
                .foregroundStyle(
                    message.isWarning ? AnyShapeStyle(PrintPalette.warn) : AnyShapeStyle(PrintPalette.ink2))
            }
            if session.hasIdleSeparators {
                Label {
                    Text("A faint separator appears on the toolbar only between two parts.")
                } icon: {
                    Image(systemName: "info.circle")
                }
                .foregroundStyle(PrintPalette.ink2)
            }
        }
        .font(.system(size: 11))
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Chips

/// One entry of the draft: a part drawn as on the band, or a separator. Click or Space selects it, and it drags.
private struct EntryChip: View {
    @Environment(\.bandHints) private var hints
    let session: BandArrangementEditorSession
    let accessibilityFocus: AccessibilityFocusState<BandEditorSelection?>.Binding
    let location: BandEntryLocation
    let entry: BandEntry
    var showsName = false
    var didMoveWithKeys: () -> Void = {}

    private var selection: BandEditorSelection? {
        switch entry {
        case .part(let item): .part(item)
        case .separator:
            if case .zone(let zone) = location.destination { .separator(zone, location.index) } else { nil }
        }
    }

    private var isSelected: Bool { selection != nil && session.selection == selection }
    private var isIdle: Bool {
        guard case .zone(let zone) = location.destination else { return false }
        return session.separatorIsIdle(at: location.index, in: zone)
    }

    var body: some View {
        let name = entry.item?.editorName ?? String(localized: "Separator")
        let hint =
            entry.item.map(BandHintContent.editor)
            ?? .init(name: name, detail: String(localized: "Separator: appears on the toolbar only between two parts."))
        content(name: name)
            .frame(minHeight: MiniatureMetrics.chipHeight)
            .padding(.horizontal, entry == .separator ? 1 : (entry == .part(.print) && !showsName ? 1 : 4))
            .background {
                CornerRole.control.shape
                    .fill(
                        isSelected
                            ? DisplayAccessibility.shared.options.fill(
                                .accentColor, opacity: 0.18, over: PrintPalette.raised)
                            : (plain ? .clear : PrintPalette.raised))
                CornerRole.control.shape
                    .strokeBorder(
                        isSelected
                            ? (DisplayAccessibility.shared.options.increasedContrast
                                ? PrintPalette.ink2 : Color.accentColor) : (plain ? .clear : PrintPalette.line2),
                        lineWidth: isSelected ? 1.5 : 1)
            }
            .settingSearchRow(
                entry.item?.rawValue ?? "separator-\(location.destination)-\(location.index)", fillsRow: false
            )
            .id(selection)
            .contentShape(Rectangle())
            .onTapGesture { session.select(selection) }
            // Like a button: in the key view loop only with keyboard navigation, so a click never leaves a focus ring.
            .focusable(interactions: .activate)
            .onKeyPress(keys: [.space, .return]) { _ in
                session.select(selection)
                return .handled
            }
            .onKeyPress(keys: [.delete, .deleteForward]) { _ in
                session.select(selection)
                session.removeSelection()
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: .down) { press in
                guard press.modifiers.contains(.option) else { return .ignored }
                session.select(selection)
                session.moveSelection(by: press.key == .leftArrow ? -1 : 1)
                didMoveWithKeys()
                return .handled
            }
            .onDrag {
                hints?.beginDrag()
                return BandEditorDrop.provider(session.beginDrag(.entry(location, entry)))
            }
            .bandHint(
                entry.item?.rawValue ?? "separator-\(location.destination)-\(location.index)",
                hint
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityValue(Text(verbatim: positionText))
            .accessibilityHint(Text(verbatim: hint.accessibilityHint))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { session.select(selection) }
            .accessibilityActions { BandEntryActions(session: session, selection: selection) }
            .accessibilityFocused(accessibilityFocus, equals: selection)
    }

    /// The miniature's parts on the band need no chip of their own around a separator or the vermilion Print.
    private var plain: Bool { !showsName && (entry == .separator || entry == .part(.print)) }

    @ViewBuilder private func content(name: String) -> some View {
        switch entry {
        case .separator:
            SeparatorMark(isIdle: isIdle)
        case .part(let item):
            HStack(spacing: 6) {
                BandPartGlyph(
                    item: item, besideName: showsName,
                    iconOnly: !showsName && session.preferences.bandNames == .hidden)
                if showsName {
                    Text(verbatim: name).font(.system(size: 12)).foregroundStyle(PrintPalette.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var positionText: String {
        let count = session.arrangement[location.destination].count
        return String(
            format: String(localized: "%1$@, position %2$lld of %3$lld"), location.destination.editorName,
            location.index + 1, count)
            + (entry.item?.editorAvailability.map { ". " + $0 } ?? "")
    }
}

/// The accessibility actions of a chip, the same moves as the inspector's buttons.
private struct BandEntryActions: View {
    let session: BandArrangementEditorSession
    let selection: BandEditorSelection?

    var body: some View {
        Button("Move Earlier") { act { session.moveSelection(by: -1) } }
        Button("Move Later") { act { session.moveSelection(by: 1) } }
        ForEach(session.zones, id: \.self) { zone in
            Button(String(format: String(localized: "Move to %@"), zone.editorName)) {
                act { session.moveSelection(to: .zone(zone)) }
            }
        }
        if case .separator = selection {
            Button("Delete") { act { session.removeSelection() } }
        } else if selection != .part(.print) {
            Button("Remove from Toolbar") { act { session.removeSelection() } }
        }
    }

    private func act(_ action: () -> Void) {
        session.performAccessibilityAction(on: selection, action)
    }
}

struct SeparatorMark: View {
    let isIdle: Bool

    var body: some View {
        Rectangle()
            .fill(isIdle ? PrintPalette.line3 : PrintPalette.ink3)
            .frame(width: 1.5, height: 16)
            .frame(width: 7)
    }
}

// MARK: - Parts to Add

struct UnusedPalette: View {
    let session: BandArrangementEditorSession
    let accessibilityFocus: AccessibilityFocusState<BandEditorSelection?>.Binding

    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Parts to Add").font(.headline)
            Text("All operations are also available in “…”.")
                .font(.caption)
                .foregroundStyle(PrintPalette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        let unused = session.arrangement.unused
        let targeted = session.dropTarget == .unused
        VStack(alignment: .leading, spacing: 8) {
            // Beside the miniature the palette is narrow: the separator then goes under the explanation.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    heading
                    Spacer(minLength: 0)
                    SeparatorSource(session: session)
                }
                VStack(alignment: .leading, spacing: 8) {
                    heading
                    SeparatorSource(session: session)
                }
            }
            if unused.isEmpty {
                Text("Every part is on the toolbar.").font(.caption).foregroundStyle(PrintPalette.ink2)
            } else {
                ForEach(BandPaletteGroup.project(unused)) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(verbatim: group.id.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(PrintPalette.ink2)
                            .accessibilityAddTraits(.isHeader)
                        FlowLayout(spacing: 6, constrainsChips: true) {
                            ForEach(group.parts) { part in
                                EntryChip(
                                    session: session, accessibilityFocus: accessibilityFocus, location: part.location,
                                    entry: .part(part.id), showsName: true
                                )
                                .onGeometryChange(for: CGRect.self) {
                                    $0.frame(in: .named("band-editor"))
                                } action: {
                                    session.layoutFrames["unused-" + part.id.rawValue] = $0
                                }
                            }
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named("band-editor"))
        } action: {
            session.layoutFrames["palette"] = $0
        }
        .background {
            // The grouped forms' box, so the editor sits on the same ground as the other sections.
            CornerRole.tile.shape.fill(
                targeted
                    ? AnyShapeStyle(
                        DisplayAccessibility.shared.options.fill(.accentColor, opacity: 0.12, over: PrintPalette.raised)
                    ) : AnyShapeStyle(PrintPalette.hover))
            if targeted {
                CornerRole.tile.shape.strokeBorder(
                    DisplayAccessibility.shared.options.increasedContrast ? PrintPalette.ink2 : Color.accentColor,
                    lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Parts to Add"))
    }
}

/// The palette's separator, which can be dragged into the zones any number of times. Pressed, it adds one after the
/// selected entry.
private struct SeparatorSource: View {
    @Environment(\.bandHints) private var hints
    let session: BandArrangementEditorSession

    var body: some View {
        let detail = String(localized: "Drag into a zone, or select a part and press to add a separator after it.")
        let insertion =
            hasZoneSelection
            ? String(localized: "Adds a separator after the selected part.")
            : choice(String(localized: "Add Separator"), BandZoneID.topLeft.editorName)
        Button {
            session.insertSeparatorAfterSelection()
        } label: {
            HStack(spacing: 6) {
                SeparatorMark(isIdle: false)
                Text("Separator").font(.system(size: 12))
                Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundStyle(PrintPalette.ink2)
            }
            .padding(.horizontal, 7)
            .frame(height: MiniatureMetrics.chipHeight)
            .background {
                CornerRole.control.shape.fill(PrintPalette.raised)
                CornerRole.control.shape
                    .strokeBorder(PrintPalette.line3, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(PrintPalette.ink)
        .onDrag {
            hints?.beginDrag()
            return BandEditorDrop.provider(session.beginDrag(.newSeparator))
        }
        .bandHint(
            "separator",
            .init(name: String(localized: "Separator"), detail: detail)
        )
        .accessibilityHint(Text(verbatim: detail + " " + insertion))
    }

    private var hasZoneSelection: Bool {
        if case .zone = session.selectedLocation?.destination { return true }
        return false
    }
}
