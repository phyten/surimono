import Testing

@testable import Surimono

@MainActor
struct DocumentReloadTasksTests {
    @Test("再読込を更新すると以前の処理だけが取り消され、別の窓は変わらない")
    func supersedingReloadStaysInItsWindow() async {
        let first = DocumentReloadTasks()
        let second = DocumentReloadTasks()
        let old = Task {
            try? await Task.sleep(for: .seconds(1))
            return ()
        }
        let other = Task {
            try? await Task.sleep(for: .seconds(1))
            return ()
        }
        first.reload = old
        second.reload = other
        defer {
            first.invalidateReload()
            second.invalidateReload()
        }

        #expect(first.beginReload() == 1)
        #expect(first.reload == old && old.isCancelled)
        #expect(second.generation == 0 && !other.isCancelled)
        first.invalidateReload()
        #expect(first.generation == 2 && first.reload == nil)
        await old.value
    }
}
