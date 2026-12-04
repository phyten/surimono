import Foundation
import SurimonoCore
import Testing

struct PageTrackTests {
    @Test("線の右方向は左開きで次のページ、右開きで前のページにあたる")
    func arrowStep() {
        #expect(PageTrack(count: 8, rightToLeft: false).stepToRight == 1)
        #expect(PageTrack(count: 8, rightToLeft: true).stepToRight == -1)
    }

    @Test("ホバーの5ptの点は線と同じ中心に重なる")
    func hoverDot() {
        let mark = PageTrack.hoverMark(fraction: 0.3, size: CGSize(width: 200, height: 38))
        #expect(mark == CGRect(x: 57.5, y: 16.5, width: 5, height: 5))
    }

    @Test("二千ページも全幅で等間隔に対応し、両端を越えたら止まる")
    func linear() {
        let track = PageTrack(count: 2000, rightToLeft: false)
        #expect(track.page(at: -1) == 0)
        #expect(track.page(at: 0.5) == 1000)
        #expect(track.page(at: 2) == 1999)
        for page in 0..<track.count { #expect(track.page(at: track.fraction(for: page)) == page) }
        #expect(PageTrack(count: 0, rightToLeft: true).page(at: 0) == nil)
        #expect(PageTrack(count: 1, rightToLeft: false).page(at: 1) == 0)
    }

    @Test("右から読むときは章の目盛りも反転し、8pt未満の隣接する章を省く")
    func ticks() {
        let track = PageTrack(count: 101, rightToLeft: true)
        #expect(track.page(at: 1) == 0)
        #expect(track.page(at: 0) == 100)
        #expect(track.ticks(chapters: [100, 1, 8, 0, 0, -1, 101], width: 100) == [100, 92, 0])
        #expect(track.ticks(chapters: [], width: 100).isEmpty)
    }

    @Test("縮図は番号と章名を中点で区切り、章がないページには番号だけを出す")
    func caption() {
        #expect(PageTrack.previewCaption(page: 23, chapter: "第11章 春の小径") == "24 · 第11章 春の小径")
        #expect(PageTrack.previewCaption(page: 1, chapter: nil) == "2")
        #expect(PageTrack.previewCaption(page: 0, chapter: "") == "1")
    }

    @Test("見本は左右に12ptを残し、横長の紙と低い窓でも縦横比を保つ")
    func preview() {
        #expect(PageTrack.previewCenter(pointer: 15, width: 160, window: 400) == 92)
        #expect(PageTrack.previewCenter(pointer: 395, width: 160, window: 400) == 308)
        #expect(PageTrack.previewCenter(pointer: 214, width: 160, window: 400) == 214)
        #expect(
            PageTrack.previewPaper(aspect: 2, available: CGSize(width: 400, height: 400))
                == CGSize(width: 210, height: 105))
        #expect(
            PageTrack.previewPaper(aspect: 0.5, available: CGSize(width: 400, height: 100))
                == CGSize(width: 50, height: 100))
    }

    @Test("下の帯のスライダーは120ptを使い、ラベルを縮められる場合は先にアイコン化する")
    func fitsBeforeOverflow() throws {
        let layout = BandArrangement.standard(for: .split)
        // The current chapter shares the slider's room by a rule of its own (BandChapterTests).
        let items = Set(BandLayout.Item.allCases).subtracting([.chapter])
        let measurements = BandMeasurementsValue(
            items: Dictionary(uniqueKeysWithValues: items.map { ($0, .init(full: 32, compact: 16)) }), name: 80)
        func plan(_ width: CGFloat, _ scrubber: CGFloat?, canCompact: Bool = true) -> BandResolvedPlan {
            var measured =
                canCompact
                ? measurements
                : BandMeasurementsValue(
                    items: Dictionary(uniqueKeysWithValues: items.map { ($0, .init(full: 32)) }), name: 80)
            measured.scrubber = scrubber
            return BandLayout.resolve(
                arrangement: layout, mode: .split, availableItems: items, measurements: measured,
                metrics: .init(topFixed: 80, bottomFixed: 28, separator: 9), availableWidth: width)
        }
        let full = try #require(plan(2000, nil).bottom)
        let width = full.requiredWidth + 120
        let wide = plan(width, 120)
        #expect(wide.bottom?.showsScrubber == true)
        #expect(wide.top.showsScrubber == false)
        #expect(wide.bottom?.forms == full.forms)
        let justNarrower = plan(width - 1, 120)
        #expect(justNarrower.bottom?.showsScrubber == true)
        #expect(justNarrower.bottom?.forms.values.contains(.compact) == true)
        #expect(justNarrower.top == plan(width - 1, nil).top)
        #expect(justNarrower.overflow == plan(width - 1, nil).overflow)
        #expect(justNarrower.unusedAvailable == plan(width - 1, nil).unusedAvailable)
        #expect(plan(120, 120).bottom?.showsScrubber == false)

        // No shrinkable labels: keep the 120pt boundary and the existing arrangement when the slider can't fit.
        let fixed = try #require(plan(2000, nil, canCompact: false).bottom)
        let fixedBoundary = fixed.requiredWidth + 120
        #expect(plan(fixedBoundary, 120, canCompact: false).bottom?.showsScrubber == true)
        for smaller in [fixedBoundary - 1, fixed.requiredWidth, fixed.requiredWidth - 1, 120] {
            #expect(plan(smaller, 120, canCompact: false) == plan(smaller, nil, canCompact: false))
        }
    }
}
