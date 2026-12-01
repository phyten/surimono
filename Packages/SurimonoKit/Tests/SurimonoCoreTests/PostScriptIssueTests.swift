import Testing

@testable import SurimonoCore
@testable import SurimonoFormats

struct PostScriptIssueTests {
    @Test(
        "EPS・PS の読み取りメモは、文書の言語によらずファイル名・種類・理由として読み戻せる",
        arguments: [true, false])
    func notesReadBack(japanese: Bool) {
        let notes: [LaTeXPostScriptNote] = [
            .init(file: "figs/plot one.eps", kind: "EPS", failure: .missing),
            .init(file: "chart", kind: "PS", failure: .unusable("chart.pdf")),
            .init(file: "fig5.eps", kind: "EPS", failure: .overBudget("fig5.pdf")),
        ]
        let expected: [PrintIssue.PostScriptImage] = [
            .init(file: "figs/plot one.eps", kind: "EPS", failure: .missing),
            .init(file: "chart", kind: "PS", failure: .unusable("chart.pdf")),
            .init(file: "fig5.eps", kind: "EPS", failure: .overBudget("fig5.pdf")),
        ]
        for (note, image) in zip(notes, expected) {
            let issue = PrintIssue(id: "0", kind: .latex, detail: note.text(japanese: japanese))
            #expect(issue.unsupportedPostScript == image)
        }
    }

    @Test("ほかの LaTeX の問題は EPS・PS の案内として読まない")
    func otherIssues() {
        #expect(
            PrintIssue(id: "0", kind: .latex, detail: "Image plot.eps could not be read").unsupportedPostScript == nil)
        let note = LaTeXPostScriptNote(file: "a.eps", kind: "EPS", failure: .missing).text(japanese: false)
        #expect(PrintIssue(id: "0", kind: .image, detail: note).unsupportedPostScript == nil)
    }
}
