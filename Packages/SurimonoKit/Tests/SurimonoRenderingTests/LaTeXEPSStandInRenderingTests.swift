import AppKit
import Foundation
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

/// An EPS figure is printed from the PDF epstopdf made beside it, but only from a file inside the folders the
/// document may read.
@MainActor
struct LaTeXEPSStandInRenderingTests {
    private static let source = #"""
        \documentclass{article}
        \usepackage{graphicx}
        \begin{document}
        \includegraphics[width=5cm]{plot.eps}
        \end{document}
        """#

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "surimono-eps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func redPDF(at url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 200, height: 100)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.setFillColor(red: 0.9, green: 0, blue: 0, alpha: 1)
        context.fill(box)
        context.endPDFPage()
        context.closePDF()
    }

    private func render(in folder: URL) async throws -> PDFDocument {
        _ = NSApplication.shared
        let file = folder.appending(path: "main.tex")
        try Data(Self.source.utf8).write(to: file)
        try Data("%!PS-Adobe-3.0 EPSF-3.0\n".utf8).write(to: folder.appending(path: "plot.eps"))
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        return try await DocumentRenderer().prepare(
            DocumentSource(data: Data(Self.source.utf8), fileURL: file, format: .latex),
            settings: RenderSettings(
                layout: .a4Single, theme: theme, preset: HTMLCleanupPreset(id: "none", name: "None"))
        ).viewDocument
    }

    private func hasRed(_ document: PDFDocument) throws -> Bool {
        let page = try #require(document.page(at: 0))
        let tiff = try #require(page.thumbnail(of: CGSize(width: 298, height: 421), for: .mediaBox).tiffRepresentation)
        let image = try #require(NSBitmapImageRep(data: tiff))
        for x in 0..<image.pixelsWide {
            for y in 0..<image.pixelsHigh {
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.8 && color.greenComponent < 0.3 && color.blueComponent < 0.3 { return true }
            }
        }
        return false
    }

    @Test("EPS の隣の変換済みの PDF を紙に刷る", .timeLimit(.minutes(1)))
    func printsConvertedPDF() async throws {
        let folder = try folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try redPDF(at: folder.appending(path: "plot-eps-converted-to.pdf"))
        #expect(try hasRed(await render(in: folder)))
    }

    @Test("文書のフォルダーの外を指すリンクの変換済みの PDF は使わない", .timeLimit(.minutes(1)))
    func ignoresLinkOutside() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let inside = root.appending(path: "paper")
        let outside = root.appending(path: "elsewhere")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try redPDF(at: outside.appending(path: "secret.pdf"))
        try FileManager.default.createSymbolicLink(
            at: inside.appending(path: "plot-eps-converted-to.pdf"),
            withDestinationURL: outside.appending(path: "secret.pdf"))
        #expect(try !hasRed(await render(in: inside)))
    }
}
