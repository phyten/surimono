import SurimonoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Layout

/// The direct child of the vertical scroll view gets its cross-axis proposal before any controls are measured.
/// A wide header or chip may ask for more room, but cannot change its neighbour's wrapping width.
struct BandEditorPageLayout: Layout {
    let paneWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? paneWidth, paneWidth)
        let frames = arrange(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (child, frame) in zip(subviews, arrange(width: bounds.width, subviews: subviews)) {
            child.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading, proposal: ProposedViewSize(width: frame.width, height: nil))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [CGRect] {
        // Header, miniature, notes, palette, inspector. Only the header has conditional children.
        guard subviews.count == 5 else { return [] }
        let margin: CGFloat = 20
        let rowSpacing: CGFloat = 10
        let columnSpacing: CGFloat = 14
        let pageWidth = max(0, width - 2 * margin)
        let beside = width >= 760
        let paletteWidth = beside ? 230 : pageWidth
        let editorWidth = beside ? pageWidth - paletteWidth - columnSpacing : pageWidth

        func frame(_ child: LayoutSubview, offset: CGFloat = 0, y: CGFloat, width: CGFloat) -> CGRect {
            let size = child.sizeThatFits(ProposedViewSize(width: width, height: nil))
            return CGRect(x: margin + offset, y: y, width: width, height: size.height)
        }
        let header = frame(subviews[0], y: 0, width: pageWidth)
        let miniature = frame(subviews[1], y: header.maxY + rowSpacing, width: editorWidth)
        let notes = frame(subviews[2], y: miniature.maxY + rowSpacing, width: editorWidth)
        let palette = frame(
            subviews[3], offset: beside ? editorWidth + columnSpacing : 0,
            y: beside ? miniature.minY : notes.maxY + rowSpacing, width: paletteWidth)
        let inspector = frame(subviews[4], y: (beside ? notes.maxY : palette.maxY) + rowSpacing, width: editorWidth)
        return [header, miniature, notes, palette, inspector]
    }
}

/// Lines of chips that wrap at the proposed width, each line centered on its tallest chip.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4
    var constrainsChips = false

    // Measurement and placement normally use the same width. Intrinsic sizes also survive width-only changes.
    struct Cache {
        let ideals: [CGSize]
        var width: CGFloat?
        var result: (frames: [CGRect], size: CGSize) = ([], .zero)
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(ideals: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews, cache: &cache).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let result = arrange(width: bounds.width, subviews: subviews, cache: &cache)
        for (subview, frame) in zip(subviews, result.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews, cache: inout Cache) -> (frames: [CGRect], size: CGSize) {
        if cache.width == width { return cache.result }
        let sizes = zip(subviews, cache.ideals).map { subview, ideal in
            return constrainsChips && ideal.width > width
                ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
        }
        var lines: [[Int]] = [[]]
        var x: CGFloat = 0
        for (index, size) in sizes.enumerated() {
            let needed = lines[lines.count - 1].isEmpty ? size.width : x + spacing + size.width
            if !lines[lines.count - 1].isEmpty, needed > width + 0.5 {
                lines.append([index])
                x = size.width
            } else {
                lines[lines.count - 1].append(index)
                x = needed
            }
        }
        var frames = Array(repeating: CGRect.zero, count: sizes.count)
        var y: CGFloat = 0
        var widest: CGFloat = 0
        for line in lines where !line.isEmpty {
            let height = line.map { sizes[$0].height }.max() ?? 0
            var x: CGFloat = 0
            for index in line {
                frames[index] = CGRect(
                    x: x, y: y + (height - sizes[index].height) / 2, width: sizes[index].width,
                    height: sizes[index].height)
                x += sizes[index].width + spacing
            }
            widest = max(widest, x - spacing)
            y += height + lineSpacing
        }
        cache.width = width
        cache.result = (frames, CGSize(width: max(widest, 0), height: max(y - lineSpacing, 0)))
        return cache.result
    }
}
