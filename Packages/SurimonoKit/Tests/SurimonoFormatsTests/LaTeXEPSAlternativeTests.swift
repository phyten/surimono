import Foundation
import Testing

@testable import SurimonoFormats

/// EPS is PostScript, which Surimono does not run. A manuscript compiled with pdfLaTeX usually ships the PDF or
/// image that `epstopdf` or the author made from it, under the same name. The stand-in is read through the host's
/// confined `readFile` and put on the page as those bytes, so the page never opens the file again.
struct LaTeXEPSAlternativeTests {
    private static let pdf = Data("%PDF-1.4\n%fixture\n".utf8)
    private static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])

    private func body(
        _ source: String, files: [String: Data], unreadable: Set<String> = [], dates: [String: Date] = [:]
    ) -> (body: String, issues: [String]) {
        let fragment = LaTeXConverter.convert(
            source, directory: URL(fileURLWithPath: "/fixture"),
            imageExists: { files[$0.standardizedFileURL.path] != nil },
            readFile: { url in
                let path = url.standardizedFileURL.path
                return unreadable.contains(path) ? nil : files[path]
            },
            modificationDate: { dates[$0.standardizedFileURL.path] })
        return (fragment.body, fragment.readingIssues)
    }

    private func dataURL(_ type: String, _ data: Data) -> String {
        "src=\"data:\(type);base64,\(data.base64EncodedString())\""
    }

    @Test("EPS の隣に epstopdf が作った PDF があれば、その PDF の中身を使う")
    func convertedPDF() {
        let result = body(
            #"\includegraphics[width=3cm]{figs/plot.eps}"#,
            files: [
                "/fixture/figs/plot.eps": Data(), "/fixture/figs/plot-eps-converted-to.pdf": Self.pdf,
                "/fixture/figs/plot.png": Self.png,
            ])
        #expect(result.body.contains(dataURL("application/pdf", Self.pdf)))
        #expect(!result.body.contains("plot.eps"))
        #expect(result.issues.isEmpty)
    }

    @Test("同じ名前の PDF、なければ PNG を代わりに使う")
    func sameNameImages() {
        #expect(
            body(#"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Self.pdf])
                .body.contains(dataURL("application/pdf", Self.pdf)))
        #expect(
            body(#"\includegraphics{plot.ps}"#, files: ["/fixture/plot.ps": Data(), "/fixture/plot.png": Self.png])
                .body.contains(dataURL("image/png", Self.png)))
    }

    @Test("代わりがなければ EPS のまま、名前の違う画像は使わない")
    func noAlternative() {
        let result = body(
            #"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps": Data(), "/fixture/plot2.pdf": Self.pdf])
        #expect(result.body.contains(#"src="plot.eps""#))
        #expect(!result.body.contains("data:"))
    }

    @Test("許可の外にある、または中身が拡張子と違う代わりは使わず、次の候補か EPS にする")
    func confinedAlternative() {
        let refused = body(
            #"\includegraphics{plot.eps}"#,
            files: ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Self.pdf, "/fixture/plot.png": Self.png],
            unreadable: ["/fixture/plot.pdf"])
        #expect(refused.body.contains(dataURL("image/png", Self.png)))
        let mislabelled = body(
            #"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Self.png])
        #expect(mislabelled.body.contains(#"src="plot.eps""#))
        let outside = body(
            #"\includegraphics{plot}"#,
            files: ["/fixture/plot.eps": Data(), "/fixture/plot-eps-converted-to.pdf": Self.pdf],
            unreadable: ["/fixture/plot-eps-converted-to.pdf"])
        #expect(!outside.body.contains("data:"))
    }

    @Test("拡張子のない名前でも epstopdf が作った PDF を見つける")
    func unextendedName() {
        let result = body(
            #"\includegraphics{plot}"#,
            files: ["/fixture/plot.eps": Data(), "/fixture/plot-eps-converted-to.pdf": Self.pdf])
        #expect(result.body.contains(dataURL("application/pdf", Self.pdf)))
        #expect(result.issues.isEmpty)
    }

    @Test("代わりの画像が EPS より古ければ、使ったうえで古い可能性を知らせる")
    func staleAlternative() {
        let eps = Date(timeIntervalSince1970: 2_000_000)
        let result = body(
            #"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Self.pdf],
            dates: ["/fixture/plot.eps": eps, "/fixture/plot.pdf": eps.addingTimeInterval(-3600)])
        #expect(result.body.contains(dataURL("application/pdf", Self.pdf)))
        #expect(result.issues.contains { $0.contains("plot.pdf") && $0.contains("out of date") })
    }
}
