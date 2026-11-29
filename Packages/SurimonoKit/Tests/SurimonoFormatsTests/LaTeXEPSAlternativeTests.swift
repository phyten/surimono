import Foundation
import Testing

@testable import SurimonoFormats

/// EPS is PostScript, which Surimono does not run. A manuscript compiled with pdfLaTeX usually ships the PDF or
/// image that `epstopdf` or the author made from it, under the same name.
struct LaTeXEPSAlternativeTests {
    private func body(
        _ source: String, files: Set<String>, dates: [String: Date] = [:]
    ) -> (body: String, issues: [String]) {
        let fragment = LaTeXConverter.convert(
            source, directory: URL(fileURLWithPath: "/fixture"),
            imageExists: { files.contains($0.standardizedFileURL.path) },
            modificationDate: { dates[$0.standardizedFileURL.path] })
        return (fragment.body, fragment.readingIssues)
    }

    @Test("EPS の隣に epstopdf が作った PDF があれば、その PDF を使う")
    func convertedPDF() {
        let result = body(
            #"\includegraphics[width=3cm]{figs/plot.eps}"#,
            files: ["/fixture/figs/plot.eps", "/fixture/figs/plot-eps-converted-to.pdf", "/fixture/figs/plot.png"])
        #expect(result.body.contains(#"src="figs/plot-eps-converted-to.pdf""#))
        #expect(!result.body.contains("plot.eps"))
        #expect(result.issues.isEmpty)
    }

    @Test("同じ名前の PDF、なければ PNG を代わりに使う")
    func sameNameImages() {
        #expect(
            body(#"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps", "/fixture/plot.pdf"]).body
                .contains(#"src="plot.pdf""#))
        #expect(
            body(#"\includegraphics{plot.ps}"#, files: ["/fixture/plot.ps", "/fixture/plot.png"]).body
                .contains(#"src="plot.png""#))
    }

    @Test("代わりがなければ EPS のまま、名前の違う画像は使わない")
    func noAlternative() {
        let result = body(#"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps", "/fixture/plot2.pdf"])
        #expect(result.body.contains(#"src="plot.eps""#))
        #expect(!result.body.contains("plot2"))
    }

    @Test("拡張子のない名前でも epstopdf が作った PDF を見つける")
    func unextendedName() {
        let result = body(
            #"\includegraphics{plot}"#, files: ["/fixture/plot.eps", "/fixture/plot-eps-converted-to.pdf"])
        #expect(result.body.contains(#"src="plot-eps-converted-to.pdf""#))
        #expect(result.issues.isEmpty)
    }

    @Test("代わりの画像が EPS より古ければ、使ったうえで古い可能性を知らせる")
    func staleAlternative() {
        let eps = Date(timeIntervalSince1970: 2_000_000)
        let result = body(
            #"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps", "/fixture/plot.pdf"],
            dates: ["/fixture/plot.eps": eps, "/fixture/plot.pdf": eps.addingTimeInterval(-3600)])
        #expect(result.body.contains(#"src="plot.pdf""#))
        #expect(result.issues.contains { $0.contains("plot.pdf") && $0.contains("out of date") })
    }
}
