import SurimonoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - The set and its state

struct SetBar: View {
    @Bindable var session: BandArrangementEditorSession

    var body: some View {
        // In longer languages the set's label gives way before any button is cut short.
        ViewThatFits(in: .horizontal) {
            row(showsLabel: true)
            row(showsLabel: false)
        }
    }

    private func row(showsLabel: Bool) -> some View {
        HStack(spacing: 8) {
            if showsLabel { Text("Arrangement Set").fixedSize() }
            Picker(
                "Arrangement Set",
                selection: Binding(
                    get: { session.active },
                    set: { selection in
                        guard selection != session.active else { return }
                        session.request(.selectSet(selection))
                    })
            ) {
                Text("Standard").tag(BandArrangementSelection.standard)
                if !session.store.sets.isEmpty { Divider() }
                ForEach(session.store.sets) { set in
                    Text(verbatim: set.name).tag(BandArrangementSelection.user(set.id))
                }
            }
            .labelsHidden()
            .fixedSize()
            // Saving stays a button: it is what a change on screen needs. Making and managing sets is in the menu.
            Button("Overwrite") { session.overwrite() }
                .disabled(!session.canOverwrite)
                .help(
                    session.isStandardActive
                        ? LocalizedStringKey("Standard cannot be overwritten. Duplicate it to keep your changes.")
                        : LocalizedStringKey("Save the changes into this arrangement")
                )
                .fixedSize()
            Menu {
                Button("Duplicate…") { session.dialog = .duplicate }
                    .help("Save the arrangement on screen under a new name")
                Button("New…") { session.request(.newSet) }
                    .help("Start a new arrangement from Standard")
                Divider()
                // Standard has no name to change and cannot go; its menu still makes copies and new sets.
                Button("Rename…") { session.dialog = .rename }
                    .disabled(session.isStandardActive)
                Button("Delete…") { session.dialog = .delete }
                    .disabled(session.isStandardActive)
            } label: {
                Label("Manage Arrangement", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Manage Arrangement")
            Spacer(minLength: 0)
        }
    }
}

/// Whether the miniature shows unsaved changes.
struct StatusRow: View {
    let session: BandArrangementEditorSession

    var body: some View {
        Group {
            if session.isDirty {
                (Text(Image(systemName: "circle.fill")).font(.system(size: 10)).baselineOffset(1.5)
                    + Text(verbatim: " ") + Text("Unsaved Changes").fontWeight(.semibold)
                    + Text(verbatim: "  ")
                    + Text("Save to apply to all view windows.").foregroundStyle(PrintPalette.ink2))
                    .foregroundStyle(PrintPalette.warn)
            } else {
                Text("All view windows use this arrangement.").foregroundStyle(PrintPalette.ink2)
            }
        }
        .font(.system(size: 11))
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The editor's history and the way back to Standard: they act on the variants being edited, so they sit with the
/// choice of which one is edited rather than with the set.
private struct EditHistoryControls: View {
    let session: BandArrangementEditorSession

    var body: some View {
        HStack(spacing: 8) {
            ControlGroup {
                Button {
                    session.undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(!session.canUndo)
                .help("Undo (⌘Z)")
                Button {
                    session.redo()
                } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .disabled(!session.canRedo)
                .help("Redo (⇧⌘Z)")
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            Button("Back to Standard") { session.backToStandard() }
                .disabled(session.draft == BandArrangementVariants())
                .help("Put both variants back as Standard has them, without saving")
                .fixedSize()
        }
    }
}

/// Which variant is edited, and the editing controls at its trailing end. Each set keeps both variants; which one the
/// windows use is chosen in View and Page Turn.
struct ModeRow: View {
    @Bindable var session: BandArrangementEditorSession

    var body: some View {
        // No popover hangs from these controls, so trading one arrangement for another here closes nothing.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                choice
                inUseNote
                Spacer(minLength: 8)
                EditHistoryControls(session: session)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    choice
                    Spacer(minLength: 8)
                    EditHistoryControls(session: session)
                }
                inUseNote
            }
            VStack(alignment: .leading, spacing: 6) {
                choice
                inUseNote
                HStack {
                    Spacer(minLength: 0)
                    EditHistoryControls(session: session)
                }
            }
        }
    }

    private var choice: some View {
        HStack(spacing: 10) {
            Text("Editing").fixedSize()
            Picker("Editing", selection: $session.mode) {
                Text("Top Only").tag(MenuArrangement.top)
                Text("Split Top and Bottom").tag(MenuArrangement.split)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }

    /// Said only when the layout being edited is not the one the windows use; otherwise the picker already shows it.
    @ViewBuilder private var inUseNote: some View {
        if session.mode != session.preferences.menuArrangement {
            let inUse =
                session.preferences.menuArrangement == .top
                ? String(localized: "Top Only") : String(localized: "Split Top and Bottom")
            Text(verbatim: String(format: String(localized: "In use: %@"), inUse))
                .font(.system(size: 11))
                .foregroundStyle(PrintPalette.ink2)
                .fixedSize()
                .help("Change it under View and Page Turn > Toolbar Layout.")
        }
    }
}

/// What loading repaired or left out of the saved arrangements, until the first save writes the repaired store (and
/// keeps the original aside).
struct RepairNotice: View {
    let notices: [BandRepairNotice]

    var body: some View {
        let lines = notices.filter(\.losesData).compactMap(\.editorText).reduce(into: [String]()) { lines, line in
            if !lines.contains(line) { lines.append(line) }
        }
        if !lines.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "wrench.and.screwdriver").foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Some saved toolbar arrangements were repaired when they were read.").fontWeight(.semibold)
                    ForEach(lines, id: \.self) { line in
                        Text(verbatim: "• " + line)
                    }
                    Text("The data as it was read is kept aside the first time you save.")
                        .foregroundStyle(PrintPalette.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .padding(12)
            .background(
                CornerRole.tile.shape.fill(
                    DisplayAccessibility.shared.options.fill(.accentColor, opacity: 0.1, over: PrintPalette.raised)))
        }
    }
}

/// The saved arrangement changed elsewhere under unsaved changes: Overwrite is off; a copy keeps the changes.
struct ConflictNotice: View {
    let session: BandArrangementEditorSession

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(PrintPalette.warn).accessibilityHidden(
                true)
            Text(
                "This arrangement was changed elsewhere while you edited it. Duplicate keeps your changes as a new arrangement."
            )
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Use Saved") { session.discardChanges() }
                .fixedSize()
                .help("Discard your changes and show the arrangement as it is saved now")
        }
        .font(.system(size: 12))
        .padding(10)
        .background(CornerRole.tile.shape.fill(PrintPalette.warnTint))
    }
}

struct RecoveryNotice: View {
    let session: BandArrangementEditorSession

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(PrintPalette.warn).accessibilityHidden(
                true)
            VStack(alignment: .leading, spacing: 6) {
                Text("The saved toolbar arrangements could not be read.").fontWeight(.semibold)
                Text(
                    "The toolbar uses Standard for now, and nothing is saved. Starting over keeps the unreadable data aside instead of deleting it."
                )
                .foregroundStyle(PrintPalette.ink2)
                .fixedSize(horizontal: false, vertical: true)
                Button("Start Over") { session.startOver() }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .padding(12)
        .background(CornerRole.tile.shape.fill(PrintPalette.warnTint))
    }
}
