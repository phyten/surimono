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

    @Test(
        "ファイルから開いた静的HTMLは図の四隅を読書・印刷・PNG保存に残す", .timeLimit(.minutes(1)),
        arguments: ["clean", "none"])
    func embeddedCorners(presetID: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let png = try cornerPNG()
        let html = """
            <!doctype html><meta charset="utf-8">
            <style>body{margin:0} img,svg{display:block;width:100%;height:auto}</style>
            <div style="height:280px"></div><img alt="Plate" src="data:image/png;base64,\(png.base64EncodedString())">
            <div style="height:26px"></div>
            \(Self.cornerSVG)
            """
        let file = directory.appendingPathComponent("plate.html")
        try Data(html.utf8).write(to: file)
        let preset = try #require(try HTMLCleanupPresetLibrary.load().presets.first { $0.id == presetID })
        var settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""), preset: preset,
            allowsJavaScriptInHTML: presetID == "clean")
        settings.options.margins = .zero
        let renderer = DocumentRenderer()
        let paper = try await renderer.prepare(
            DocumentSource(data: Data(html.utf8), fileURL: file, format: .html),
            settings: settings)
        try #require(paper.diagrams.map(\.kind) == [.image, .illustration])
        let sheet = try await renderer.composeSheet(for: paper)
        let reading = try #require(paper.viewDocument.page(at: 0))
        let printed = try #require(sheet.sheetDocument.page(at: 0))
        for page in [reading, printed] {
            let bitmap = NSBitmapImageRep(cgImage: try PageImageExporter.image(page, dpi: 72))
            for graphic in paper.diagrams {
                // A4 single-sided, no margins: the same rectangles appear on the imposed sheet.
                let box = CGRect(
                    x: graphic.rect.minX, y: reading.bounds(for: .cropBox).maxY - graphic.rect.maxY,
                    width: graphic.rect.width, height: graphic.rect.height)
                try checkCorners(of: bitmap, box: box, image: graphic.kind == .image)
            }
        }
        for graphic in paper.diagrams {
            let bytes = try await PageImageExporter.graphicPNG(in: paper.viewDocument, pieces: [graphic])
            let bitmap = try #require(NSBitmapImageRep(data: bytes))
            try checkCorners(
                of: bitmap, box: CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh),
                image: graphic.kind == .image)
        }
    }

    private static let cornerSVG = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 270">
          <rect width="1200" height="270" fill="blue"/>
          <rect width="25" height="25" fill="yellow"/><rect x="1175" width="25" height="25" fill="lime"/>
          <rect y="245" width="25" height="25" fill="red"/>
        </svg>
        """

    @Test("単独で開いたPNGとSVGも同じ四隅を保つ", .timeLimit(.minutes(1)))
    func standaloneCorners() async throws {
        for (data, isPNG) in [(try cornerPNG(), true), (Data(Self.cornerSVG.utf8), false)] {
            let output = try await ImagePageRenderer().renderWithRegions(
                data, pageSize: PaperSize.a4.size, margins: .zero, autoRotatesPage: true)
            let graphic = try #require(output.diagrams.first)
            let bytes = try await PageImageExporter.graphicPNG(in: output.document, pieces: [graphic])
            let bitmap = try #require(NSBitmapImageRep(data: bytes))
            try checkCorners(
                of: bitmap, box: CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh),
                image: isPNG)
        }
    }

    private func cornerPNG() throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: 1200, height: 270, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 1200, height: 270))
        for (x, y, color): (Int, Int, CGColor) in [
            (0, 245, NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).cgColor),
            (1175, 245, NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1).cgColor),
            (0, 0, NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).cgColor),
        ] {
            context.setFillColor(color)
            context.fill(CGRect(x: x, y: y, width: 25, height: 25))
        }
        let bitmap = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        return try #require(bitmap.representation(using: .png, properties: [:]))
    }

    private func checkCorners(of bitmap: NSBitmapImageRep, box: CGRect, image: Bool) throws {
        // Both bitmaps are rendered in sRGB. Read their samples directly, without an AppKit display-profile conversion.
        try #require(bitmap.bitsPerSample == 8 && bitmap.samplesPerPixel >= 3)
        let red = [255, 0, 0]
        let green = [0, 255, 0]
        let blue = [0, 0, 255]
        let yellow = [255, 255, 0]
        let expected = image ? [red, green, blue, yellow] : [yellow, green, red, blue]
        let points = [
            (box.minX + 4, box.minY + 4), (box.maxX - 4, box.minY + 4),
            (box.minX + 4, box.maxY - 4), (box.maxX - 4, box.maxY - 4),
        ]
        for ((x, y), value) in zip(points, expected) {
            var pixel = [Int](repeating: 0, count: bitmap.samplesPerPixel)
            bitmap.getPixel(&pixel, atX: Int(x), y: Int(y))
            #expect(zip(pixel, value).allSatisfy { abs($0 - $1) <= 3 }, "pixel (\(x), \(y)): \(pixel)")
        }
    }
}
