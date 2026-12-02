import AppKit
import SwiftUI

enum SidePanelMetrics {
    static let width: CGFloat = 260
}

struct SidePanel<Actions: View, Content: View>: View {
    let title: LocalizedStringKey
    let width: CGFloat
    let showsTitle: Bool
    let subtitle: String
    let actions: Actions
    let content: Content

    init(
        _ title: LocalizedStringKey, subtitle: String = "", width: CGFloat = SidePanelMetrics.width,
        showsTitle: Bool = true,
        @ViewBuilder actions: () -> Actions, @ViewBuilder content: () -> Content
    ) {
        self.width = width
        self.showsTitle = showsTitle
        self.title = title
        self.subtitle = subtitle
        self.actions = actions()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if showsTitle {
                    Text(title).font(.system(size: 13, weight: .bold)).fixedSize()
                    Text(verbatim: subtitle).font(.system(size: 11)).foregroundStyle(PrintPalette.ink2).lineLimit(1)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 2) { actions }
            }
            content
        }
        .padding(12)
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(PrintPalette.ink)
        .background(PrintPalette.raised)
        .overlay(alignment: .trailing) { Rectangle().fill(PrintPalette.line).frame(width: 1) }
    }
}

/// Reports a click on the row that is selected already, which the list keeps to itself. A tap gesture on the rows
/// would hear it too, but it stops the list's drag to reorder, and the list lets no mouse-up out of its tracking, so
/// the press is seen on its way in and then watched until it ends or turns into a drag.
struct SelectedRowClicks: NSViewRepresentable {
    /// The row under the pointer, away from the row's buttons.
    let pointedRow: URL?
    let selection: URL?
    let onClick: (URL) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.pointedRow = pointedRow
        view.selection = selection
        view.onClick = onClick
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) {
        view.dismantle()
    }

    final class Watcher: NSView {
        var pointedRow: URL?
        var selection: URL?
        var onClick: ((URL) -> Void)?
        private var monitor: Any?
        private var pressTask: Task<Void, Never>?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        // A view leaves its window before it goes away, so this is also where the monitor ends.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated { self?.watchPress(of: event) }
                return event
            }
        }

        func dismantle() {
            stop()
            onClick = nil
        }

        private func stop() {
            pressTask?.cancel()
            pressTask = nil
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func watchPress(of event: NSEvent) {
            pressTask?.cancel()
            guard event.window === window, let row = pointedRow, row == selection else { return }
            let start = NSEvent.mouseLocation
            pressTask = Task { [weak self] in
                while !Task.isCancelled {
                    let now = NSEvent.mouseLocation
                    guard hypot(now.x - start.x, now.y - start.y) < 4 else { return }
                    if NSEvent.pressedMouseButtons & 1 == 0 {
                        self?.onClick?(row)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
        }
    }
}

struct PanelIconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    /// The tooltip, when it says more than the label.
    let help: LocalizedStringKey?
    let action: () -> Void
    @State private var isHovered = false

    init(
        _ symbol: String, label: LocalizedStringKey, help: LocalizedStringKey? = nil, action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.label = label
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(
                .system(
                    size: 10,
                    weight: isHovered && DisplayAccessibility.shared.options.increasedContrast ? .black : .semibold)
            )
            .frame(width: 22, height: 22)
            .background(CornerRole.control.shape.fill(isHovered ? PrintPalette.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
        .help(help ?? label)
    }
}

/// Keep problem names readable without letting a long excluded list crowd out the documents.
struct PanelFileIssues: View {
    let names: [String]
    let summary: String
    var status: LocalizedStringKey? = nil

    var body: some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                if !summary.isEmpty { Text(verbatim: summary) }
                ForEach(Array(names.prefix(5).enumerated()), id: \.offset) { _, name in
                    HStack(spacing: 8) {
                        Text(verbatim: name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if let status { Text(status) }
                    }
                    .help(name)
                }
                if names.count > 5 {
                    Text(String(format: String(localized: "%lld more"), names.count - 5))
                }
            }
            .font(.system(size: 11)).foregroundStyle(PrintPalette.ink3)
        }
    }
}

/// Says that files can be dropped on the list, while something is dragged over the window: the whole window takes
/// them, and dropping is the standard way to add, so the frame is not there the rest of the time.
struct PanelDropHint: View {
    var body: some View {
        Text("Drop here to add")
            .font(.system(size: 12))
            .foregroundStyle(PrintPalette.ink2)
            .padding(8)
            .frame(maxWidth: .infinity)
            .overlay {
                CornerRole.control.shape
                    .strokeBorder(PrintPalette.line3, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            }
    }
}

struct PanelSortButton: View {
    let action: () -> Void

    var body: some View {
        Button("Sort by Name", action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(PrintPalette.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PanelDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.forward")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PrintPalette.ink2)
                        .frame(width: 10)
                    configuration.label
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                DisclosureGroup(isExpanded: configuration.$isExpanded) {
                    EmptyView()
                } label: {
                    configuration.label
                }
                .disclosureGroupStyle(.automatic)
            }
            if configuration.isExpanded { configuration.content }
        }
    }
}
