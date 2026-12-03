import Foundation
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct ReadingExportRevisionTests {
    private let first = URL(fileURLWithPath: "/test/first.md")
    private let second = URL(fileURLWithPath: "/test/second.md")

    @Test("出力要求の原稿は、窓の寿命・原稿の版・内容・合本の順番がすべて一致するときだけ同じ")
    func requiresOriginalSourceAndOrder() {
        let body = Data("original".utf8)
        let revision = ReadingExportRevision(
            lifetime: 2, sourceOutputVersion: 3, data: body, sources: [first, second], settings: nil, resultID: 5)

        #expect(revision.matchesSource(lifetime: 2, version: 3, data: body, sources: [first, second]))
        func unexpectedDataRead() -> Data {
            Issue.record("The source bytes must not be read after the request's lifetime has ended")
            return body
        }
        let acceptedAfterClose = revision.matchesSource(
            lifetime: 4, version: 3, data: unexpectedDataRead(), sources: [first, second])
        #expect(!acceptedAfterClose)
        #expect(!revision.matchesSource(lifetime: 2, version: 4, data: body, sources: [first, second]))
        #expect(
            !revision.matchesSource(
                lifetime: 2, version: 3, data: Data("updated".utf8), sources: [first, second]))
        #expect(!revision.matchesSource(lifetime: 2, version: 3, data: body, sources: [second, first]))
    }

    @Test("監視の読込中は組版結果を調べず、読込完了後は同じ組版結果だけを出力に使う")
    func onlyUsesSettledLayoutForOutput() {
        let revision = ReadingExportRevision(
            lifetime: 2, sourceOutputVersion: 3, data: Data(), sources: [first], settings: nil, resultID: 5)
        func unexpectedLayoutRead() -> Bool {
            Issue.record("The render state must not be read before source verification finishes")
            return true
        }

        // Evaluate outside #expect; the macro captures individual call arguments eagerly.
        let acceptedDuringCheck = revision.matchesPreparedOutput(
            isCheckingSource: true, isUpToDate: unexpectedLayoutRead(), settings: nil, resultID: 5)
        #expect(!acceptedDuringCheck)
        #expect(!revision.matchesPreparedOutput(isCheckingSource: false, isUpToDate: false, settings: nil, resultID: 5))
        #expect(!revision.matchesPreparedOutput(isCheckingSource: false, isUpToDate: true, settings: nil, resultID: 7))
        let differentSettings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "other", name: "Other", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        #expect(
            !revision.matchesPreparedOutput(
                isCheckingSource: false, isUpToDate: true, settings: differentSettings, resultID: 5))
        #expect(revision.matchesPreparedOutput(isCheckingSource: false, isUpToDate: true, settings: nil, resultID: 5))
    }
}
