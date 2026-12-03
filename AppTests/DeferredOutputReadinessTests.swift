import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct DeferredOutputReadinessTests {
    private func settings(scale: Double = 1) -> RenderSettings {
        var settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "plain", name: "Plain", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        settings.textScale = scale
        return settings
    }

    @Test("原稿確認、Web取得、再組版の待ち中には出力や設定の状態を読まない")
    func blockedOutputDoesNotReadLaterInputs() {
        func unread<Value>(_ fallback: Value) -> Value {
            Issue.record("A blocked output must not read later readiness inputs")
            return fallback
        }
        let sourceChecking = DeferredOutput.canResume(
            settings(), isCheckingSource: true, isCapturingWeb: unread(false), isUpToDate: unread(true),
            action: unread(.exportPDF), mode: unread(.print), currentSettings: unread(settings()))
        #expect(!sourceChecking)
        let webCapturing = DeferredOutput.canResume(
            settings(), isCheckingSource: false, isCapturingWeb: true, isUpToDate: unread(true),
            action: unread(.exportPDF), mode: unread(.print), currentSettings: unread(settings()))
        #expect(!webCapturing)
        let stale = DeferredOutput.canResume(
            settings(), isCheckingSource: false, isCapturingWeb: false, isUpToDate: false,
            action: unread(.exportPDF), mode: unread(.print), currentSettings: unread(settings()))
        #expect(!stale)
        let unreserved = DeferredOutput.canResume(
            settings(), isCheckingSource: false, isCapturingWeb: false, isUpToDate: true,
            action: nil, mode: unread(.print), currentSettings: unread(settings()))
        #expect(!unreserved)
    }

    @Test("読むPDFは閲覧中にも再開でき、印刷用PDFは印刷画面の現行設定と一致したときだけ再開できる")
    func separatesReadingFromPrintReadiness() {
        let current = settings()
        func matches(_ action: DocumentViewModel.Output, at mode: ViewerMode, currentSettings: RenderSettings?) -> Bool
        {
            DeferredOutput.canResume(
                current, isCheckingSource: false, isCapturingWeb: false, isUpToDate: true,
                action: action, mode: mode, currentSettings: currentSettings)
        }
        #expect(matches(.exportReadingPDF, at: .view, currentSettings: current))
        #expect(!matches(.exportReadingPDF, at: .view, currentSettings: settings(scale: 1.25)))
        #expect(!matches(.exportReadingPDF, at: .view, currentSettings: nil))
        #expect(!matches(.print(quick: true), at: .view, currentSettings: current))
        #expect(!matches(.manualDuplex, at: .view, currentSettings: current))
        #expect(!matches(.exportPDF, at: .view, currentSettings: current))
        #expect(matches(.exportPDF, at: .print, currentSettings: current))
        #expect(!matches(.exportPDF, at: .print, currentSettings: settings(scale: 1.25)))
    }
}
