import Testing

@testable import SurimonoFormats

struct ReadingDiagnosticTests {
    @Test("既存の読み取り診断APIは文言・順序・重複を変えず固定診断だけを型にする")
    func legacyProjection() {
        let original = ["Source file missing", "Nesting limit reached", "Nesting limit reached"]
        var fragment = HTMLFragment(body: "", readingIssues: original)
        #expect(fragment.readingIssues == original)
        #expect(fragment.readingDiagnostics == [.legacy("Source file missing"), .nestingLimit, .nestingLimit])
        fragment.readingIssues.append("Nesting limit reached; part left out")
        #expect(fragment.readingIssues == original + ["Nesting limit reached; part left out"])
        #expect(fragment.readingDiagnostics.last == .nestingOmission)
    }

    @Test("固定診断は既存の診断の後ろに一度だけ付ける")
    func fixedDiagnosticsAppendOnce() {
        let fragment = HTMLFragment(body: "", readingIssues: ["Another issue"])
            .notingLimit(true).notingOmission(true).notingLimit(true).notingOmission(true)
        #expect(fragment.readingDiagnostics == [.legacy("Another issue"), .nestingLimit, .nestingOmission])
        #expect(
            fragment.readingIssues == [
                "Another issue", "Nesting limit reached", "Nesting limit reached; part left out",
            ])
    }
}
