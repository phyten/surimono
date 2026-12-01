import SurimonoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Inspector

struct Inspector: View {
    let session: BandArrangementEditorSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let location = session.selectedLocation, let entry = session.selectedEntry {
                details(location, entry)
            } else {
                Text("Select a part to see what it does and where it can go.")
                    .font(.system(size: 12))
                    .foregroundStyle(PrintPalette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CornerRole.tile.shape.fill(PrintPalette.hover))
    }

    @ViewBuilder
    private func details(_ location: BandEntryLocation, _ entry: BandEntry) -> some View {
        let count = session.arrangement[location.destination].count
        HStack(alignment: .center, spacing: 10) {
            Group {
                if let item = entry.item { BandPartGlyph(item: item) } else { SeparatorMark(isIdle: false) }
            }
            .frame(minWidth: 30, minHeight: MiniatureMetrics.chipHeight)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.item?.editorName ?? String(localized: "Separator"))
                    .font(.system(size: 13, weight: .semibold))
                Text(
                    verbatim: String(
                        format: String(localized: "%1$@, position %2$lld of %3$lld"),
                        location.destination.editorName, location.index + 1, count)
                )
                .font(.system(size: 11)).foregroundStyle(PrintPalette.ink2)
            }
            Spacer(minLength: 0)
        }
        Group {
            if let item = entry.item {
                Text(verbatim: item.editorDescription)
                if let availability = item.editorAvailability {
                    Text(verbatim: availability).foregroundStyle(PrintPalette.ink2)
                }
            } else {
                Text("Draws a thin line between the parts on either side.")
                if case .zone(let zone) = location.destination, session.separatorIsIdle(at: location.index, in: zone) {
                    Text("Not shown in this position.")
                        .foregroundStyle(PrintPalette.ink2)
                }
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
        let destination = Binding(get: { location.destination }, set: { session.moveSelection(to: $0) })
        HStack(spacing: 8) {
            Text("Move To").font(.system(size: 12)).foregroundStyle(PrintPalette.ink2).fixedSize()
            // Segments show every place at once; a pop-up menu takes their place when they do not fit.
            ViewThatFits(in: .horizontal) {
                destinationPicker(destination, entry).pickerStyle(.segmented).controlSize(.small).fixedSize()
                destinationPicker(destination, entry).pickerStyle(.menu).controlSize(.small).fixedSize()
            }
            Spacer(minLength: 0)
        }
        if case .zone = location.destination {
            HStack(spacing: 8) {
                Button {
                    session.moveSelection(by: -1)
                } label: {
                    Label("Move Earlier", systemImage: "chevron.left")
                }
                .disabled(!session.canMove(location, by: -1))
                .help("Move Earlier (⌥←)")
                Button {
                    session.moveSelection(by: 1)
                } label: {
                    Label("Move Later", systemImage: "chevron.right")
                }
                .disabled(!session.canMove(location, by: 1))
                .help("Move Later (⌥→)")
                Button("Add Separator After") { session.insertSeparatorAfterSelection() }
                Spacer(minLength: 0)
                if entry == .separator {
                    Button("Delete", role: .destructive) { session.removeSelection() }
                }
            }
            .controlSize(.small)
        }
    }

    private func destinationPicker(_ selection: Binding<BandDestination>, _ entry: BandEntry) -> some View {
        Picker("Move To", selection: selection) {
            ForEach(destinations(for: entry), id: \.self) { destination in
                Text(verbatim: destination.editorName).tag(destination)
            }
        }
        .labelsHidden()
    }

    /// A separator has no place in "Parts to Add": it is deleted instead. Print may not go there at all.
    private func destinations(for entry: BandEntry) -> [BandDestination] {
        session.destinations.filter { $0 != .unused || entry.item.map { $0 != .print } == true }
    }
}

// MARK: - Dialogs

/// Naming a set (Duplicate, New, Rename, and the copy a changed Standard is saved as) and deleting the set in use.
struct BandArrangementDialog: View {
    let session: BandArrangementEditorSession
    let dialog: BandArrangementEditorSession.Dialog
    @State private var name = ""
    @State private var problem: String?
    @State private var replacement: BandArrangementSelection = .standard
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title).font(.headline)
            if dialog == .delete {
                deleteContent
            } else {
                nameContent
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    // Naming the copy was part of saving before leaving or quitting: neither happens now.
                    if dialog == .saveCopy { session.cancelLeave() }
                    session.dialog = nil
                }
                .keyboardShortcut(.cancelAction)
                if dialog == .delete {
                    // Return does not delete: the destructive button is never the default.
                    Button("Delete", role: .destructive) { confirm() }
                } else {
                    Button("Save") { confirm() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            switch dialog {
            case .duplicate, .saveCopy: name = session.proposedCopyName()
            case .new: name = session.proposedNewName()
            case .rename: name = session.activeName
            case .delete: replacement = .standard
            }
        }
    }

    private var title: String {
        switch dialog {
        case .duplicate: String(localized: "Duplicate Arrangement")
        case .saveCopy: String(localized: "Save as a New Arrangement")
        case .new: String(localized: "New Arrangement")
        case .rename: String(localized: "Rename Arrangement")
        case .delete: String(format: String(localized: "Delete “%@”?"), session.activeName)
        }
    }

    @ViewBuilder private var nameContent: some View {
        switch dialog {
        case .duplicate, .saveCopy:
            Text(
                "The arrangement on screen, unsaved changes included, is saved under this name and used in all view windows."
            )
            .font(.system(size: 12)).foregroundStyle(PrintPalette.ink2).fixedSize(horizontal: false, vertical: true)
        case .new:
            Text("A new arrangement starts as Standard and is used in all view windows.")
                .font(.system(size: 12)).foregroundStyle(PrintPalette.ink2).fixedSize(horizontal: false, vertical: true)
        default:
            EmptyView()
        }
        TextField("Arrangement Name", text: $name)
            .textFieldStyle(.roundedBorder)
            .onChange(of: name) { problem = nil }
            .onSubmit { confirm() }
        if let problem {
            Text(verbatim: problem).font(.system(size: 11)).foregroundStyle(PrintPalette.warn)
        }
    }

    @ViewBuilder private var deleteContent: some View {
        Text("This arrangement is in use. Choose the one all view windows use instead.")
            .font(.system(size: 12)).foregroundStyle(PrintPalette.ink2).fixedSize(horizontal: false, vertical: true)
        Picker("Use Instead", selection: $replacement) {
            ForEach(session.replacements, id: \.self) { selection in
                Text(verbatim: session.name(of: selection)).tag(selection)
            }
        }
        if session.isDirty {
            Text("The unsaved changes are discarded with it.").font(.system(size: 11)).foregroundStyle(
                PrintPalette.ink2)
        }
        Text("You can undo this.").font(.system(size: 11)).foregroundStyle(PrintPalette.ink2)
    }

    private func confirm() {
        let result: String?
        switch dialog {
        case .duplicate, .saveCopy: result = session.duplicate(named: name)
        case .new: result = session.createSet(named: name)
        case .rename:
            result = session.nameProblem(name, excluding: session.active) ?? session.rename(to: name)
        case .delete: result = session.deleteActive(replacement: replacement)
        }
        if let result {
            problem = result
            return
        }
        session.dialog = nil
        if dialog == .saveCopy { session.proceed() }
    }
}
