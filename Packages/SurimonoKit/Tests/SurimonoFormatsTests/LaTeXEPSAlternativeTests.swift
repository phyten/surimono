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

    @Test("EPS がなくても、同じ名前の PDF があればそれを使う")
    func standInWithoutTheEPS() {
        let result = body(
            #"\graphicspath{{figs/}}\includegraphics{network.eps}"#, files: ["/fixture/figs/network.pdf": Self.pdf])
        #expect(result.body.contains(dataURL("application/pdf", Self.pdf)))
        #expect(!result.body.contains("could not be read"))
        #expect(result.issues.isEmpty)
    }

    @Test("EPSの代替がなければ案内を出し、名前の違う画像は使わない")
    func noAlternative() {
        let result = body(
            #"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps": Data(), "/fixture/plot2.pdf": Self.pdf])
        #expect(result.body.contains("plot.eps: EPS cannot be shown"))
        #expect(result.body.contains("Put a PDF with the same name"))
        #expect(result.issues.count == 1)
        #expect(!result.body.contains("<img") && !result.body.contains("data:"))
    }

    @Test("許可の外にある、または中身が拡張子と違う代わりは使わず、次の候補かEPSの未対応案内にする")
    func confinedAlternative() {
        let refused = body(
            #"\includegraphics{plot.eps}"#,
            files: ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Self.pdf, "/fixture/plot.png": Self.png],
            unreadable: ["/fixture/plot.pdf"])
        #expect(refused.body.contains(dataURL("image/png", Self.png)))
        let mislabelled = body(
            #"\includegraphics{plot.eps}"#, files: ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Self.png])
        #expect(mislabelled.body.contains("EPS cannot be shown"))
        #expect(mislabelled.body.contains("Its stand-in plot.pdf could not be read"))
        #expect(!mislabelled.body.contains("Put a PDF"))
        #expect(!mislabelled.body.contains("<img"))
        let outside = body(
            #"\includegraphics{plot}"#,
            files: ["/fixture/plot.eps": Data(), "/fixture/plot-eps-converted-to.pdf": Self.pdf],
            unreadable: ["/fixture/plot-eps-converted-to.pdf"])
        #expect(!outside.body.contains("data:"))
        #expect(outside.body.contains("plot: EPS cannot be shown"))
        #expect(outside.body.contains("Its stand-in plot-eps-converted-to.pdf could not be read"))
    }

    @Test("代わりのない PS も空の画像にせず、PS として案内する")
    func postScriptWithoutAlternative() {
        let result = body(#"\includegraphics{chart.ps}"#, files: ["/fixture/chart.ps": Data()])
        #expect(result.body.contains("chart.ps: PS cannot be shown"))
        #expect(result.issues.count == 1)
        #expect(!result.body.contains("<img"))
    }

    @Test("拡張子のない名前で PS だけが見つかったときも、PS として案内する")
    func postScriptFoundWithoutSuffix() {
        let result = body(#"\includegraphics{chart}"#, files: ["/fixture/chart.ps": Data()])
        #expect(result.body.contains("chart: PS cannot be shown"))
        #expect(result.body.contains("Put a PDF with the same name"))
    }

    @Test("EPSの存在を確認していなければ通常の画像欠落として扱う")
    func missing() {
        let result = body(#"\includegraphics{missing}"#, files: [:])
        #expect(result.body.contains("Image missing could not be read"))
        #expect(!result.body.contains("EPS cannot be shown"))
    }

    @Test("実ファイルがEPSのみなら日本語でもPDF版を案内する")
    func japanese() {
        let result = body(
            #"\documentclass{jlreq}\begin{document}\includegraphics{plot}\end{document}"#,
            files: ["/fixture/plot.eps": Data()])
        #expect(result.body.contains("plot は EPS のため表示できません"))
        #expect(result.body.contains("同じ名前の PDF を同じフォルダに置くと"))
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

    @Test("採らなかった代わりも読み取りの予算に入れて読み直さず、予算を使い切ったらEPS未対応を案内する")
    func rejectedReadsAreCharged() {
        let reads = SharedCounter()
        // Seven megabytes that are not a PDF: read, rejected, and never read again.
        let wrong = Data(repeating: 0x20, count: 7_000_000)
        let figures = (0..<12).map { "\\includegraphics{fig\($0).eps}" }.joined()
        let repeated = String(repeating: #"\includegraphics{same.eps}"#, count: 10)
        var files: [String: Data] = ["/fixture/same.eps": Data(), "/fixture/same.pdf": wrong]
        for i in 0..<12 {
            files["/fixture/fig\(i).eps"] = Data()
            files["/fixture/fig\(i).pdf"] = wrong
        }
        let fixture = files
        _ = LaTeXConverter.convert(
            repeated + figures, directory: URL(fileURLWithPath: "/fixture"),
            imageExists: { fixture[$0.standardizedFileURL.path] != nil },
            readFile: { url in
                reads.increment()
                return fixture[url.standardizedFileURL.path]
            })
        // The repeated stand-in is read once; the others stop when 32 MB of reads are spent.
        #expect(reads.value <= 6)
    }

    @Test("代わりの読み取りには残りの予算を上限として渡し、それより大きいファイルは読まない")
    func readLimitIsPassed() {
        let limits = SharedList()
        let pdf = Data("%PDF-1.4\n".utf8) + Data(repeating: 0x20, count: 7_000_000)
        let figures = (0..<6).map { "\\includegraphics{fig\($0).eps}" }.joined()
        var files: [String: Data] = [:]
        for i in 0..<6 {
            files["/fixture/fig\(i).eps"] = Data()
            files["/fixture/fig\(i).pdf"] = pdf
        }
        let fixture = files
        let body = LaTeXConverter.convert(
            figures, directory: URL(fileURLWithPath: "/fixture"),
            imageExists: { fixture[$0.standardizedFileURL.path] != nil },
            readFileUpTo: { url, limit in
                limits.append(limit)
                guard let data = fixture[url.standardizedFileURL.path], data.count <= limit else { return nil }
                return data
            }
        ).body
        #expect(limits.values.allSatisfy { $0 <= 8_000_004 })
        #expect(limits.values.last.map { $0 < 7_000_000 } == true)
        #expect(body.components(separatedBy: "data:application/pdf").count - 1 == 4)
        #expect(body.contains("fig5.eps: EPS cannot be shown"))
        // fig5.pdf is there; it is the budget, not a missing file, that keeps it off the page.
        #expect(body.contains("Its stand-in fig5.pdf is past the size this document may read"))
        #expect(!body.contains("fig5.eps: EPS cannot be shown. Put a PDF"))
        #expect(!body.contains(#"src="fig5.eps""#))
    }

    @Test("残りの予算が少なくても、開けなかった代わりは大きさではなく読めないと案内する")
    func unreadableStandInIsNotTooLarge() {
        let pdf = Data("%PDF-1.4\n".utf8) + Data(repeating: 0x20, count: 7_000_000)
        let figures = (0..<4).map { "\\includegraphics{fig\($0).eps}" }.joined() + #"\includegraphics{plot.eps}"#
        var files: [String: Data] = ["/fixture/plot.eps": Data(), "/fixture/plot.pdf": Data()]
        for i in 0..<4 {
            files["/fixture/fig\(i).eps"] = Data()
            files["/fixture/fig\(i).pdf"] = pdf
        }
        let fixture = files
        let body = LaTeXConverter.convert(
            figures, directory: URL(fileURLWithPath: "/fixture"),
            imageExists: { fixture[$0.standardizedFileURL.path] != nil },
            readFileUpTo: { url, limit in
                // plot.pdf stands for a folder of that name: it is there, and it never opens as a file.
                let path = url.standardizedFileURL.path
                guard path != "/fixture/plot.pdf", let data = fixture[path], data.count <= limit else { return nil }
                return data
            }
        ).body
        #expect(body.components(separatedBy: "data:application/pdf").count - 1 == 4)
        #expect(body.contains("Its stand-in plot.pdf could not be read"))
        #expect(!body.contains("make it smaller"))
    }
}

/// Counts reads made on the converter's own thread.
private final class SharedCounter: @unchecked Sendable {
    // Every access goes through `lock`.
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

private final class SharedList: @unchecked Sendable {
    // Every access goes through `lock`.
    private let lock = NSLock()
    private var items: [Int] = []
    var values: [Int] { lock.withLock { items } }
    func append(_ value: Int) { lock.withLock { items.append(value) } }
}
