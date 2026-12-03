import CoreGraphics
import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct BandArrangementPreviewTests {
    @Test("通常の用紙書類の縮図では等倍の拡大率を出さず、下段のスライダーを描く")
    func showsOnlyAvailableSampleControls() throws {
        let arrangement = BandArrangement.standard(for: .split)
        let plan = BandArrangementPreviewPlan.resolve(
            arrangement: arrangement, mode: .split, names: .shown, width: 850)
        let bottom = try #require(plan.bottom)
        #expect(plan.top.forms[.zoom] == nil)
        #expect(bottom.forms[.pageIndicator] != nil)
        #expect(bottom.showsScrubber)
        #expect(plan.top.forms[.print] == .full)
    }

    @Test("縮図でも読み方の項目を移した順が保たれ、使えない項目は帯に出ない")
    func followsDraftBeforeApplyingFolding() throws {
        var arrangement = BandArrangement.standard(for: .split)
        arrangement = try arrangement.moving(.readingSettings, to: .zone(.topRight), before: .print, for: .split)
        arrangement = try arrangement.moving(.zoom, to: .zone(.bottomLeft), before: .style, for: .split)
        let plan = BandArrangementPreviewPlan.resolve(
            arrangement: arrangement, mode: .split, names: .shown, width: 850)
        #expect(plan.top.trailing.suffix(2) == [.readingSettings, .print])
        #expect(plan.bottom?.forms[.readingSettings] == nil)
        #expect(plan.bottom?.forms[.zoom] == nil)
        #expect(!plan.overflow.contains(.zoom))
    }

    @Test("狭い窓とアイコン表示では、縮図も同じ帯の折り畳みを使う")
    func resolvesNarrowAndIconsOnly() {
        let arrangement = BandArrangement.standard(for: .split)
        let narrow = BandArrangementPreviewPlan.resolve(
            arrangement: arrangement, mode: .split, names: .shown, width: 360)
        let icons = BandArrangementPreviewPlan.resolve(
            arrangement: arrangement, mode: .split, names: .hidden, width: 850)
        #expect(narrow.top.requiredWidth <= 360)
        #expect(narrow.top.forms[.print] != nil)
        #expect(icons.bottom?.forms[.readingSettings] == .compact)
        #expect(icons.bottom?.showsScrubber == true)
    }

    @Test("縮図の読み上げではスライダーが下の左右の項目の間に入る")
    func includesSliderInVisualOrder() {
        let plan = BandArrangementPreviewPlan.resolve(
            arrangement: .standard(for: .split), mode: .split, names: .shown, width: 850)
        let summary = BandArrangementPreview.accessibilitySummary(plan).components(separatedBy: ". ")
        let left = summary.firstIndex { $0.hasPrefix(BandZoneID.bottomLeft.editorName + ": ") }
        let page = summary.firstIndex(of: String(localized: "Page"))
        let right = summary.firstIndex { $0.hasPrefix(BandZoneID.bottomRight.editorName + ": ") }
        #expect(left != nil && page != nil && right != nil)
        if let left, let page, let right { #expect(left < page && page < right) }
    }
}
