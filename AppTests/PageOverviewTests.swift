import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct PageOverviewTests {
    @Test("300ページの一覧は表紙と見開きを紙面と同じ左右に並べる")
    func spreadLayout() throws {
        let options = ViewOptions(
            layout: .spread, direction: .rightToLeft, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: true)
        let units = PageOverviewNavigation.units(count: 300, options: options)
        #expect(units.count == 151)
        #expect(units.first == .spread(left: 1, right: nil))
        #expect(units[1] == .spread(left: 3, right: 2))
        #expect(units.last == .spread(left: nil, right: 300))
        #expect(Set(units.flatMap(\.pages)) == Set(1...300))
    }

    @Test("単ページの一覧で矢印は同じ列や隣のタイルへ動く")
    func keyboardMovesSelection() {
        let units = PageOverviewNavigation.units(
            count: 9, options: .init(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: true)
        )
        #expect(PageOverviewNavigation.step(from: 0, horizontal: 1, vertical: 0, columns: 3, units: units) == 1)
        #expect(PageOverviewNavigation.step(from: 2, horizontal: 0, vertical: 1, columns: 3, units: units) == 5)
        #expect(PageOverviewNavigation.step(from: 2, horizontal: 0, vertical: -1, columns: 3, units: units) == 2)
    }

    @Test("見開きの矢印は空いた表紙側を飛ばし、物理的な左右の順番で移動する")
    func keyboardFollowsPhysicalSpread() {
        let options = ViewOptions(
            layout: .spread, direction: .rightToLeft, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: true)
        let units = PageOverviewNavigation.units(count: 7, options: options)
        #expect(PageOverviewNavigation.step(from: 2, horizontal: 1, vertical: 0, columns: 3, units: units) == 1)
        #expect(
            PageOverviewNavigation.step(
                from: 0, horizontal: -1, vertical: 0, columns: 3, units: units, rightToLeft: true) == 1)
        #expect(
            PageOverviewNavigation.step(
                from: 3, horizontal: 1, vertical: 0, columns: 3, units: units, rightToLeft: true) == 2)
        #expect(PageOverviewNavigation.step(from: 1, horizontal: 0, vertical: 1, columns: 2, units: units) == 5)
    }
    @Test("ページ数が減っても一覧の選択は現存する紙面へ戻る")
    func selectionAfterPageCountShrinks() {
        #expect(PageOverviewNavigation.selectedPage(146, readingPage: 17, pageCount: 20) == 17)
        #expect(PageOverviewNavigation.selectedPage(146, readingPage: 146, pageCount: 20) == 19)
        #expect(PageOverviewNavigation.selectedPage(12, readingPage: 17, pageCount: 20) == 12)
    }

}
