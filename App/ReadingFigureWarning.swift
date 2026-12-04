import SurimonoCore
import SwiftUI

/// A local warning beside the reading toolbar. Opening its details leaves the reader on the same paper.
struct ReadingFigureWarning: View {
    static let width: CGFloat = 22
    @Bindable var model: DocumentViewModel

    var body: some View {
        Button {
            model.isReadingFigureWarningPresented.toggle()
        } label: {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PrintPalette.warn)
                .frame(width: Self.width)
        }
        .buttonStyle(.plain)
        .help(Text("Saved Figures Unavailable"))
        .accessibilityLabel(Text("Saved Figures Unavailable"))
        .accessibilityIdentifier("reading.savedFiguresWarning")
        .popover(isPresented: model.controlBinding(\.isReadingFigureWarningPresented), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Saved Figures Unavailable").font(.headline)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(model.readingFigureWarnings) { issue in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: issue.detail).textSelection(.enabled)
                                if issue.imageFailure == .folderAccess,
                                    let target = model.folderAccessTarget(for: issue)
                                {
                                    Button("Allow Folder Access…") {
                                        model.isReadingFigureWarningPresented = false
                                        model.allowFolderAccess(for: target)
                                    }
                                } else {
                                    Text("Check the file, its format, and its size.")
                                        .font(.caption)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 240)
                .defaultScrollAnchor(.top)
            }
            .padding(16)
            .frame(width: 320)
            .presentationBackground(PrintPalette.raised)
        }
    }
}
