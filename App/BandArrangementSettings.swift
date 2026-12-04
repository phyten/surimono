import SurimonoCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings > Toolbar Arrangement: the active set's two variants drawn on a miniature of the view mode's window, where
/// parts and separators are dragged between the zones and "Parts to Add", or moved with the inspector's buttons.
struct BandArrangementSettings: View {
    @Bindable var session: BandArrangementEditorSession
    let hints: BandHintSession
    @AccessibilityFocusState(for: .voiceOver) private var focusedAccessibleChip: BandEditorSelection?

    var body: some View {
        ScrollViewReader { proxy in
            GeometryReader { pane in
                editorScroll(paneWidth: pane.size.width)
                    .modifier(SettingsSearchReveal(proxy: proxy, isForm: false))
            }
            .task(id: session.accessibilityFocusDestination) {
                guard let destination = session.accessibilityFocusDestination else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                focusedAccessibleChip = destination
                session.accessibilityFocusDestination = nil
            }
            .task(id: session.selectionRevealRevision) {
                guard session.selectionRevealRevision > 0 else { return }
                // Let the destination chip enter the updated layout before resolving its scroll identity.
                await Task.yield()
                guard !Task.isCancelled, let selection = session.selection else { return }
                // Without an anchor SwiftUI moves only as far as needed to reveal the chip.
                proxy.scrollTo(Optional(selection))
            }
        }
        .modifier(
            BandHintHost(session: hints, editor: true, blocked: session.dialog != nil || session.pendingLeave != nil)
        )
    }

    private var partsRow: some View {
        @Bindable var preferences = session.preferences
        return HStack(spacing: 10) {
            Text("Parts").fixedSize()
            Picker("Parts", selection: $preferences.bandNames) {
                Text("Icons and Names").tag(BandLayout.Names.shown)
                Text("Icons Only").tag(BandLayout.Names.hidden)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }

    private func editorScroll(paneWidth: CGFloat) -> some View {
        ScrollView {
            BandEditorPageLayout(paneWidth: paneWidth) {
                VStack(alignment: .leading, spacing: 10) {
                    partsRow.settingSearchRow("Parts")
                    if session.needsRecovery { RecoveryNotice(session: session).settingSearchRow("Start Over") }
                    RepairNotice(notices: session.preferences.bandArrangementNotices)
                    if session.hasConflict { ConflictNotice(session: session).settingSearchRow("Use Saved") }
                    Group {
                        SetBar(session: session).settingSearchRow("Arrangement Set")
                        StatusRow(session: session)
                        ModeRow(session: session).settingSearchRow("Editing")
                    }
                    .disabled(session.needsRecovery)
                }
                ArrangementMiniature(session: session, accessibilityFocus: $focusedAccessibleChip).settingSearchRow(
                    "Toolbar Arrangement"
                )
                .disabled(session.needsRecovery)
                VStack(alignment: .leading, spacing: 8) {
                    BandArrangementPreview(
                        arrangement: session.arrangement, mode: session.mode, names: session.preferences.bandNames)
                    MiniatureNotes(session: session)
                }
                .disabled(session.needsRecovery)
                UnusedPalette(session: session, accessibilityFocus: $focusedAccessibleChip).settingSearchRow(
                    "Parts to Add"
                )
                .disabled(session.needsRecovery)
                Inspector(session: session).settingSearchRow("Move To")
                    .disabled(session.needsRecovery)
            }
            .padding(.vertical, 14)
        }
        .coordinateSpace(name: "band-editor")
        // A change saved elsewhere: followed while nothing is unsaved, told as a conflict otherwise.
        .onChange(of: session.store) { session.refresh() }
        .contentShape(Rectangle())
        .onDrop(of: [.utf8PlainText], delegate: BandEditorDropDelegate(session: session))
        .sheet(item: $session.dialog) { dialog in
            BandArrangementDialog(session: session, dialog: dialog)
        }
        .alert(
            Text("Save changes to the toolbar arrangement?"),
            // The buttons answer the question; dismissing the alert alone decides nothing.
            isPresented: Binding(get: { session.pendingLeave != nil && session.dialog == nil }, set: { _ in })
        ) {
            Button("Save") {
                if session.saveForLeaving() { session.proceed() }
            }
            Button("Discard", role: .destructive) {
                session.discardChanges()
                session.proceed()
            }
            Button("Cancel", role: .cancel) { session.cancelLeave() }
        } message: {
            if session.isStandardActive {
                Text("Standard does not change. Save keeps your changes as a new arrangement.")
            } else if session.hasConflict {
                Text("This arrangement was changed elsewhere. Save keeps your changes as a new arrangement.")
            } else {
                Text("Save replaces “\(session.activeName)” with your changes. Discard keeps it as it was saved.")
            }
        }
    }
}
