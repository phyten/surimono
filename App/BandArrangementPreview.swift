import AppKit
import SurimonoCore
import SwiftUI

/// Fixed document facts for the editor's sample, not the currently open document's state.
enum BandArrangementPreviewPlan {
    private static let unavailable: Set<BandLayout.Item> = [
        .zoom, .presentation, .ignoreSlides, .beforePrinting, .thumbnails,
    ]
    static let title = String(localized: "Sample Document")
    static let chapter = String(localized: "Chapter")
    static let metrics = BandMetrics(
        topFixed: 106, bottomFixed: 16, separator: 9, titleGap: 6, toolGap: 8, outerGap: 10)

    static func name(for item: BandLayout.Item) -> String? {
        switch item {
        case .style: String(localized: "Standard")
        case .outline: String(localized: "Contents")
        case .print, .formatBadge, .chapter, .pageIndicator, .pageTurn, .layout, .zoom, .thumbnails,
            .showOnAllSpaces, .floatOnTop:
            nil
        default: item.editorName
        }
    }

    static let available = Set(BandLayout.Item.allCases).subtracting(unavailable)

    private static let nameWidth = ceil(
        (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold)]).width)
    private static let chapterWidth = ceil(
        (chapter as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width)

    // Measure the same inert SwiftUI cells this sample draws. The sample stays fixed as its width changes.
    static let sizes = Dictionary(
        uniqueKeysWithValues: available.map { item -> (BandLayout.Item, BandLayout.Widths) in
            let full = measured(item, form: .full)
            let compact = item.hasCompactForm ? measured(item, form: .compact) : nil
            return (item, .init(full: full, compact: compact))
        })

    private static func measured(_ item: BandLayout.Item, form: BandLayout.Form) -> CGFloat {
        if item == .chapter { return chapterWidth + 8 }
        return ceil(NSHostingView(rootView: BandArrangementPreviewPart(item: item, form: form)).fittingSize.width)
    }

    static func resolve(
        arrangement: BandArrangement, mode: MenuArrangement, names: BandLayout.Names, width: CGFloat
    ) -> BandResolvedPlan {
        BandLayout.resolve(
            arrangement: arrangement, mode: mode, availableItems: available,
            measurements: .init(
                items: sizes, name: nameWidth, scrubber: BandLayout.scrubberMinimum,
                chapterTitle: chapterWidth, chapterChrome: 8),
            metrics: metrics, availableWidth: width, names: names)
    }
}

/// A read-only sample placed alongside the editable chip canvas; hidden chips remain accessible in the editor.
struct BandArrangementPreview: View {
    let arrangement: BandArrangement
    let mode: MenuArrangement
    let names: BandLayout.Names

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Sample Document").font(.system(size: 11, weight: .semibold)).foregroundStyle(PrintPalette.ink2)
                .accessibilityHidden(true)
            GeometryReader { proxy in
                let plan = BandArrangementPreviewPlan.resolve(
                    arrangement: arrangement, mode: mode, names: names, width: proxy.size.width)
                VStack(spacing: 0) {
                    row(plan.top, top: true)
                    if let bottom = plan.bottom {
                        Divider()
                        row(bottom, top: false)
                    }
                }
                .background(PrintPalette.raised)
                .clipShape(CornerRole.control.shape)
                .overlay(CornerRole.control.shape.strokeBorder(PrintPalette.line3))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Sample Document"))
                .accessibilityIdentifier("bandArrangement.sample")
                .accessibilityValue(Text(verbatim: Self.accessibilitySummary(plan)))
                .allowsHitTesting(false)
            }
            .frame(height: mode == .split ? 61 : 30)
        }
    }

    static func accessibilitySummary(_ plan: BandResolvedPlan) -> String {
        var left = plan.top.leading.map { $0.editorName }
        if plan.top.showsName { left.insert(BandArrangementPreviewPlan.title, at: 0) }

        var right = plan.top.trailing.map { $0.editorName }
        if plan.top.geometry.moreDock != .absent {
            let label = String(localized: "More")
            let hidden = plan.overflow.map { $0.editorName }.joined(separator: ", ")
            let moreLabel = hidden.isEmpty ? label : label + " (" + hidden + ")"
            if plan.top.geometry.moreDock == .beforePrint, let index = plan.top.trailing.firstIndex(of: .print) {
                right.insert(moreLabel, at: index)
            } else {
                right.append(moreLabel)
            }
        }

        let zones: [(BandZoneID, [String])] = [
            (.topLeft, left), (.topRight, right),
            (.bottomLeft, plan.bottom?.leading.map { $0.editorName } ?? []),
            (.bottomRight, plan.bottom?.trailing.map { $0.editorName } ?? []),
        ]
        var summary: [String] = []
        for (zone, items) in zones {
            if zone == .bottomRight, plan.bottom?.showsScrubber == true {
                // Match the accessible label of the real slider, between the two lower groups.
                summary.append(String(localized: "Page"))
            }
            if !items.isEmpty { summary.append(zone.editorName + ": " + items.joined(separator: ", ")) }
        }
        return summary.joined(separator: ". ")
    }

    private func row(_ plan: BandRowPlan, top: Bool) -> some View {
        HStack(spacing: 0) {
            if top {
                HStack(spacing: 3) {
                    Circle().fill(Color.red)
                    Circle().fill(Color.yellow)
                    Circle().fill(Color.green)
                }
                .frame(width: 22, height: 6)
                .padding(.trailing, 5)
                if plan.showsName {
                    Text(verbatim: BandArrangementPreviewPlan.title)
                        .font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        .frame(width: plan.nameWidth, alignment: .leading)
                }
            }
            parts(plan.leading, plan: plan, dockMore: false)
            if plan.showsScrubber {
                Capsule().fill(PrintPalette.line3).frame(height: 2)
                    .overlay(alignment: .leading) {
                        Circle().fill(PrintPalette.ink3).frame(width: 6, height: 6)
                    }
                    .frame(minWidth: BandLayout.scrubberMinimum - 12)
                    .padding(.horizontal, 6)
            } else {
                Spacer(minLength: 4)
            }
            parts(plan.trailing, plan: plan, dockMore: top && plan.geometry.moreDock == .beforePrint)
            if top && plan.geometry.moreDock == .trailing { more }
        }
        .frame(height: 30)
        .padding(.horizontal, 8)
    }

    private var more: some View {
        Image(systemName: "ellipsis.circle").font(.system(size: 12))
            .foregroundStyle(PrintPalette.ink2).frame(width: 24)
    }

    private func parts(_ items: [BandLayout.Item], plan: BandRowPlan, dockMore: Bool) -> some View {
        ForEach(items, id: \.self) { item in
            let form = plan.forms[item]
            Color.clear.frame(width: plan.geometry.gapsBefore[item] ?? 0, height: 1)
            if plan.geometry.separatorsBefore.contains(item) { Divider().frame(height: 13).padding(.trailing, 2) }
            if dockMore && item == .print { more }
            if let form, let sizes = BandArrangementPreviewPlan.sizes[item] {
                let width =
                    item == .chapter
                    ? (plan.chapterTitleWidth.map { $0 + 8 } ?? sizes.full)
                    : (form == .compact ? sizes.compact ?? sizes.full : sizes.full)
                BandArrangementPreviewPart(item: item, form: form)
                    .frame(width: width)
            }
        }
    }
}

private struct BandArrangementPreviewPart: View {
    let item: BandLayout.Item
    let form: BandLayout.Form

    var body: some View {
        HStack(spacing: 3) {
            if item == .chapter {
                Text(verbatim: BandArrangementPreviewPlan.chapter)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            } else {
                BandPartGlyph(item: item, besideName: true, iconOnly: form == .compact)
                if form == .full, let label = BandArrangementPreviewPlan.name(for: item) {
                    Text(verbatim: label)
                }
            }
        }
        .font(.system(size: 11)).lineLimit(1).foregroundStyle(PrintPalette.ink)
    }
}
