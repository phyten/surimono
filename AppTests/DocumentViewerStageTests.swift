import AppKit
import Testing

@testable import Surimono

@MainActor
struct DocumentViewerStageTests {
    @Test("比較から刷り台へはWebの写しを求めず、既に刷り台なら何もしない")
    func checksWebOnlyWhenLeavingReading() {
        let stage = DocumentViewerStage()
        func unexpectedCopy() -> Bool {
            Issue.record("Web snapshot readiness is only needed from the reader")
            return true
        }
        let fromTray = stage.printRoute(mode: .print, needsWebCopy: unexpectedCopy())
        let fromComparison = stage.printRoute(mode: .compare, needsWebCopy: unexpectedCopy())
        let fromWeb = stage.printRoute(mode: .view, needsWebCopy: true)
        let fromPaper = stage.printRoute(mode: .view, needsWebCopy: false)
        #expect(fromTray == .unchanged && fromComparison == .showTray)
        #expect(fromWeb == .copyWeb && fromPaper == .showTray)
    }

    @Test("組版中の開く予約は残し、完了後に一度だけ取り出す")
    func consumesPrintRequestOnlyWhenReady() {
        let stage = DocumentViewerStage()
        stage.isPrintRequested = true
        let tooEarly = stage.takePrintRequest(whileRendering: true)
        #expect(!tooEarly && stage.isPrintRequested)
        let ready = stage.takePrintRequest(whileRendering: false)
        #expect(ready && !stage.isPrintRequested)
        func unexpectedRead() -> Bool {
            Issue.record("A consumed request must not read render readiness again")
            return false
        }
        let repeatRequest = stage.takePrintRequest(whileRendering: unexpectedRead())
        #expect(!repeatRequest)
    }

    @Test("窓がないときは刷り台に必要な大きさを求めない")
    func headlessTransitionSkipsWindowSize() {
        func unexpectedSize() -> NSSize {
            Issue.record("A missing window requires no AppKit computation")
            return .zero
        }
        DocumentViewerStage().enter(nil, size: unexpectedSize())
    }
}
