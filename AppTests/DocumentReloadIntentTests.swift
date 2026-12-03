import Testing

@testable import Surimono

@MainActor
struct DocumentReloadIntentTests {
    @Test("監視の読込は同じ本文か監視が無効なら、現在の紙面を維持する")
    func watcherOnlyAdoptsChangesWhileEnabled() {
        let intent = DocumentReloadTasks()

        #expect(intent.keepsCurrentPages(watching: true, sameSource: true))
        #expect(intent.keepsCurrentPages(watching: false, sameSource: true))
        #expect(intent.keepsCurrentPages(watching: false, sameSource: false))
        #expect(!intent.keepsCurrentPages(watching: true, sameSource: false))
    }

    @Test(
        "後続の監視通知は明示更新の意図を保ち、同じ本文を取得しただけではブラウザーを更新しない",
        arguments: [false, true])
    func preservesManualRefreshWhenWatcherWins(manualWebRefresh: Bool) {
        let intent = DocumentReloadTasks()
        intent.recordRefresh(onlyIfChanged: false, reloadsWeb: manualWebRefresh)
        intent.recordRefresh(onlyIfChanged: true, reloadsWeb: true)

        #expect(!intent.keepsCurrentPages(watching: true, sameSource: true))
        #expect(!intent.keepsCurrentPages(watching: false, sameSource: false))
        #expect(
            intent.refreshesWeb(sameSource: true, onlyIfChanged: true, reloadsWeb: true, watching: true)
                == manualWebRefresh)
        #expect(intent.refreshesWeb(sameSource: false, onlyIfChanged: true, reloadsWeb: true, watching: true))
        #expect(
            intent.refreshesWeb(sameSource: false, onlyIfChanged: true, reloadsWeb: true, watching: false)
                == manualWebRefresh)
    }

    @Test("明示更新では監視状態と本文を読み足さず、監視が無効なら本文を比較しない")
    func skipsIrrelevantReads() {
        let intent = DocumentReloadTasks()
        func unexpectedRead() -> Bool {
            Issue.record("An irrelevant predicate was evaluated")
            return true
        }

        let disabled = intent.keepsCurrentPages(watching: false, sameSource: unexpectedRead())
        #expect(disabled)

        intent.recordRefresh(onlyIfChanged: false, reloadsWeb: true)
        let explicit = intent.keepsCurrentPages(watching: unexpectedRead(), sameSource: unexpectedRead())
        let web = intent.refreshesWeb(
            sameSource: false, onlyIfChanged: true, reloadsWeb: true, watching: unexpectedRead())
        #expect(!explicit)
        #expect(web)

        intent.clearWebRefresh()
        #expect(intent.requiresRefresh)
        let library = intent.refreshesWeb(
            sameSource: false, onlyIfChanged: false, reloadsWeb: false, watching: unexpectedRead())
        #expect(!library)

        intent.clearRefresh()
        #expect(!intent.requiresRefresh)
        #expect(intent.keepsCurrentPages(watching: true, sameSource: true))
    }
}
