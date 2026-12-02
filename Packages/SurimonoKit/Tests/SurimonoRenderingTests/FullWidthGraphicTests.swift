import AppKit
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct FullWidthGraphicTests {
    @Test("余白ゼロの紙面で全幅のPNG画像とSVG図を別々に書き出し、それぞれの右上まで残す", .timeLimit(.minutes(1)))
    func exportsBothRightEdges() async throws {
        let image = try #require(try NSBitmapImageRep(data: RenderingFixtures.image()))
        let png = try #require(image.representation(using: .png, properties: [:]))
        let html = """
            <style>html,body { margin:0; padding:0 } img,svg { display:block; width:100%; height:auto }</style>
            <img src="data:image/png;base64,\(png.base64EncodedString())">
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 80 40">
              <rect width="80" height="40" fill="blue"/><rect x="76" width="4" height="4" fill="red"/>
            </svg>
            """
        var settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        settings.options.margins = .uniform(0)
        let paper = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(html.utf8), format: .html), settings: settings)
        try #require(paper.diagrams.map(\.kind) == [.image, .illustration])
        let page = try #require(paper.viewDocument.page(at: 0))
        let pageWidth = page.bounds(for: .mediaBox).width
        for graphic in paper.diagrams {
            #expect(graphic.pageIndex == 0)
            #expect(abs(graphic.rect.minX) <= 1)
            #expect(abs(graphic.rect.maxX - pageWidth) <= 1)
            let data = try await PageImageExporter.graphicPNG(in: paper.viewDocument, pieces: [graphic])
            let bitmap = try #require(NSBitmapImageRep(data: data))
            #expect(abs(CGFloat(bitmap.pixelsWide) - 3 * pageWidth) <= 3)
            let upperRight = try #require(bitmap.colorAt(x: bitmap.pixelsWide - 4, y: 3)?.usingColorSpace(.sRGB))
            if graphic.kind == .image {
                #expect(upperRight.blueComponent > 0.9 && upperRight.redComponent < 0.1)
            } else {
                #expect(upperRight.redComponent > 0.9 && upperRight.blueComponent < 0.1)
            }
        }
    }
}
