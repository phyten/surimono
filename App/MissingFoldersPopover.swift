import SurimonoCore
import SwiftUI

/// The folders the band's folder notice offers, one row each: allowing one lets the document read the files it
/// covers, and the row goes once they are read.
struct MissingFoldersPopover: View {
    @Bindable var model: DocumentViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Files Not Loaded").font(.headline)
                Spacer(minLength: 0)
                PopoverCloseButton()
            }
            let rows = model.missingFolders
            // A fixed height only for a long list: a scroll view sized to its content can keep the popover resizing.
            if rows.count > 5 {
                ScrollView { list(rows) }.frame(height: 300)
            } else {
                list(rows)
            }
        }
        .padding(12)
        .frame(width: 380)
        .foregroundStyle(PrintPalette.ink)
        .tint(PrintPalette.aiControl)
        .paperOverlayBackground(nil, tintOpacity: 0.985)
    }

    private func list(_ rows: [MissingResourceFolder]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows) { row in
                MissingFolderRow(row: row, unfoundIn: model.unfoundFolder(for: row)) { model.allowFolder(for: row) }
                if row.id != rows.last?.id { Divider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MissingFolderRow: View {
    let row: MissingResourceFolder
    let unfoundIn: String?
    let allow: () -> Void

    /// Where the folder is, home shortened to ~.
    private var place: String {
        (row.folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    private var count: String { String(localized: "\(row.count) files") }

    /// The files' names, each once, in the order the document names them.
    private var names: String {
        var seen = Set<String>()
        return row.sources.map(\.lastPathComponent).filter { seen.insert($0).inserted }.joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "folder").foregroundStyle(PrintPalette.ink2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.folder.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Text(verbatim: place + "  ·  " + count)
                    .font(.system(size: 11)).foregroundStyle(PrintPalette.ink2)
                    .lineLimit(1).truncationMode(.middle)
                if let unfoundIn {
                    Text("Not found in “\(unfoundIn)”")
                        .font(.system(size: 11)).foregroundStyle(PrintPalette.warn)
                }
            }
            .help(Text(verbatim: names))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: row.folder.lastPathComponent))
            .accessibilityValue(
                Text(verbatim: [count, place, names].joined(separator: ", ")))
            Spacer(minLength: 0)
            Button("Choose Folder…", action: allow)
                .controlSize(.small)
                .accessibilityHint(Text(verbatim: row.folder.lastPathComponent))
        }
    }
}
