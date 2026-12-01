import SurimonoCore
import SwiftUI

/// The notice the top band shows before "…" while choosing a folder could let the window read what it could not.
/// It is not a part the reader places: it comes and goes with the need, and its width is planned beside "…"
/// (`BandMeasurementsValue.status`).
struct FolderAccessBandButton: View {
    @Bindable var model: DocumentViewModel
    let compact: Bool

    static var name: String { String(localized: "Allow Access") }

    /// What the notice says on pointing and to VoiceOver: the one file it is for when that is certain.
    static func hint(for model: DocumentViewModel) -> BandHintContent {
        if !model.missingFolders.isEmpty {
            // The notice opens the list of folders (`MissingFoldersPopover`) then, not the panel.
            let message = String(localized: "Files Not Loaded")
            return BandHintContent(
                name: name, detail: message + "\n" + actionHint(for: model), accessibilityDetail: message)
        }
        let message =
            model.refusedFileName.map { Toast.outsideFolderAccessTitle(naming: $0) }
            ?? Toast.outsideFolderAccessTitle(naming: nil)
        return BandHintContent(
            name: name, detail: message + "\n" + actionHint(for: model), accessibilityDetail: message)
    }

    /// What pressing the notice does: open the list of folders, or the folder panel.
    static func actionHint(for model: DocumentViewModel) -> String {
        model.missingFolders.isEmpty
            ? String(localized: "Click to choose the folder") : String(localized: "Click to see the folders")
    }

    var body: some View {
        Button {
            model.allowFolderAccessFromBand()
        } label: {
            HStack(spacing: 4) {
                // The icon alone carries the warning; the name stays in the band's ordinary ink.
                Image(systemName: "folder.badge.questionmark").foregroundStyle(PrintPalette.warn)
                if !compact { Text(verbatim: Self.name).lineLimit(1).foregroundStyle(PrintPalette.ink) }
            }
            .fixedSize()
        }
        .fixedSize()
        .accessibilityIdentifier("band.folderAccess")
        .accessibilityLabel(Text(verbatim: Self.name))
    }
}
