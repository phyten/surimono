import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct PrinterCalibrationSessionTests {
    @Test("試し刷りの回答は実際に送った組へ一度だけ保存し、現在の選択先には書かない")
    func answersOnlyTheDeliveredTest() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let preferences = AppPreferences(defaults: suite.defaults)
        let calibration = PrinterCalibrationSession()
        preferences.printerName = "Selected"
        calibration.refresh { PrinterList(names: ["Selected", "Delivered"], defaultName: "Selected") }
        calibration.result = .init(printerName: "Delivered", duplex: .shortEdge)
        calibration.answer(rotatesBackSides: true, preferences: preferences)
        calibration.answer(rotatesBackSides: false, preferences: preferences)

        #expect(calibration.result == nil)
        #expect(preferences.printerProfile(for: "Delivered").rotation(for: .shortEdge, default: false))
        #expect(!preferences.printerProfile(for: "Delivered").rotation(for: .longEdge, default: false))
        #expect(!preferences.printerProfile(for: "Selected").rotation(for: .shortEdge, default: false))
    }
}
