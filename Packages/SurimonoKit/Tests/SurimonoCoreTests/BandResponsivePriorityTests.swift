import CoreGraphics
import SurimonoCore
import Testing

struct BandResponsivePriorityTests {
    @Test("和英とも、入る限りファイル名を縮めて表示オプションのラベルを残す", arguments: [false, true])
    func documentNameYieldsBeforeControls(english: Bool) {
        let widths: [BandLayout.Item: BandLayout.Widths] = [
            .viewOptions: .init(full: english ? 120 : 100, compact: 24),
            .pageIndicator: .init(full: 48),
            .print: .init(full: 72, compact: 34),
        ]
        func plan(_ width: CGFloat) -> BandResolvedPlan {
            BandLayout.resolve(
                arrangement: BandArrangement(topLeft: [.pageIndicator], topRight: [.viewOptions, .print]),
                mode: .top, availableItems: Set(widths.keys),
                measurements: .init(items: widths, name: 300),
                metrics: .init(topFixed: 80, bottomFixed: 0, separator: 0, titleGap: 0, toolGap: 0, outerGap: 0),
                availableWidth: width)
        }

        let wide = plan(680)
        #expect(wide.top.nameWidth == 300)
        #expect(wide.top.forms[.viewOptions] == .full)
        #expect(wide.overflow.isEmpty)

        let medium = plan(440)
        #expect(medium.top.nameWidth == (english ? 120 : 140))
        #expect(medium.top.forms[.viewOptions] == .full)
        #expect(medium.overflow.isEmpty)

        // 80 fixed + 48 page number + 72 Print + 100 or 120 options + 80 minimum name.
        let boundary: CGFloat = english ? 400 : 380
        let exact = plan(boundary)
        #expect(exact.top.nameWidth == 80)
        #expect(exact.top.forms[.viewOptions] == .full)
        let narrow = plan(boundary - 1)
        #expect(narrow.top.forms[.viewOptions] == .compact)
        #expect(narrow.top.forms[.print] == .full)
        #expect(narrow.top.forms[.pageIndicator] == .full)
        #expect(narrow.overflow.isEmpty)
        #expect(narrow.top.requiredWidth <= boundary - 1)
    }
    @Test("下の帯は幅が狭くなるとラベルをアイコンにしてページスライダーを残す")
    func retainsSliderAfterCompactingLabels() throws {
        let widths: [BandLayout.Item: BandLayout.Widths] = [
            .chapter: .init(full: 100),
            .readingSettings: .init(full: 110, compact: 25),
            .pageIndicator: .init(full: 48),
            .print: .init(full: 72, compact: 34),
        ]
        let layout = BandArrangement(
            topRight: [.print], bottomLeft: [.readingSettings], bottomRight: [.chapter, .pageIndicator])
        func plan(_ width: CGFloat) -> BandResolvedPlan {
            BandLayout.resolve(
                arrangement: layout, mode: .split, availableItems: Set(widths.keys),
                measurements: .init(items: widths, name: 0, scrubber: 120, chapterTitle: 100),
                metrics: .init(topFixed: 80, bottomFixed: 0, separator: 0, titleGap: 0, toolGap: 0, outerGap: 0),
                availableWidth: width)
        }
        let wide = try #require(plan(390).bottom)
        #expect(wide.forms[.readingSettings] == .full)
        #expect(wide.forms[.chapter] == .full)
        #expect(wide.showsScrubber)

        let exact = try #require(plan(278).bottom)
        #expect(exact.forms[.readingSettings] == .full)
        #expect(exact.showsScrubber)
        let narrower = plan(277)
        let row = try #require(narrower.bottom)
        #expect(row.forms[.readingSettings] == .compact)
        #expect(row.forms[.pageIndicator] == .full)
        #expect(narrower.top.forms[.print] == .full)
        #expect(row.forms[.chapter] == nil)
        #expect(row.showsScrubber)
        #expect(row.requiredWidth <= 277)

        let tooNarrow = try #require(plan(192).bottom)
        #expect(!tooNarrow.showsScrubber)
        #expect(tooNarrow.forms[.readingSettings] == .compact)
        #expect(tooNarrow.forms[.pageIndicator] == .full)
    }

    @Test("スライダーのために下段の印刷ラベルを畳まない")
    func keepsPrintLabelInBottomBand() throws {
        let result = BandLayout.resolve(
            arrangement: .init(bottomLeft: [.readingSettings], bottomRight: [.pageIndicator, .print]),
            mode: .split, availableItems: [.readingSettings, .pageIndicator, .print],
            measurements: .init(
                items: [
                    .readingSettings: .init(full: 110, compact: 25),
                    .pageIndicator: .init(full: 48),
                    .print: .init(full: 72, compact: 34),
                ], name: 0, scrubber: 120),
            metrics: .init(topFixed: 0, bottomFixed: 0, separator: 0, titleGap: 0, toolGap: 0, outerGap: 0),
            availableWidth: 264)
        let row = try #require(result.bottom)
        #expect(row.forms[.readingSettings] == .compact)
        #expect(row.forms[.pageIndicator] == .full)
        #expect(row.forms[.print] == .full)
        #expect(!row.showsScrubber)
        #expect(result.overflow.isEmpty)
    }

    @Test("最長の章名が短ければスライダーと一緒に全文が入る幅から表示する", arguments: [40.0, 62.0])
    func shortChapterFitsBelowTruncationMinimum(measured: Double) {
        let title = CGFloat(measured)
        let exact = 142 + 16 + 10 + title
        let fit = BandLayout.shareChapterRoom(room: exact, scrubber: 142, title: title, chrome: 16, gap: 10)
        #expect(fit.titleWidth == title)
        #expect(fit.scrubberWidth == 142)
        let under = BandLayout.shareChapterRoom(room: exact - 1, scrubber: 142, title: title, chrome: 16, gap: 10)
        #expect(under.titleWidth == nil)
        #expect(under.showsScrubber)
    }
}
