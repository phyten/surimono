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
        let message =
            model.refusedFileName.map { Toast.outsideFolderAccessTitle(naming: $0) }
            ?? Toast.outsideFolderAccessTitle(naming: nil)
        return BandHintContent(
            name: name, detail: message + "\n" + String(localized: "Click to choose the folder"),
            accessibilityDetail: message)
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
