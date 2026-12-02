import AppKit
import Foundation
import ImageIO
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct ImagePageRendererTests {
    @Test("画像の表示用の写しを画像の形に切っても、元の文書を保存した用紙は切らない")
    func viewDocumentLeavesPaperWhole() throws {
        let source = try RenderingFixtures.pdf(count: 2, size: CGSize(width: 595, height: 842))
        let paper = CGRect(x: 0, y: 0, width: 595, height: 842)
        let art = CGRect(x: 42, y: 200, width: 510, height: 300)
        for index in 0..<2 { source.page(at: index)?.setBounds(art, for: .artBox) }
        let view = ImagePageRenderer.viewDocument(of: source)
        #expect(view.page(at: 0)?.bounds(for: .cropBox) == art)
        let saved = try #require(source.dataRepresentation().flatMap(PDFDocument.init(data:)))
        for index in 0..<2 {
            let page = try #require(saved.page(at: index))
            #expect(page.bounds(for: .mediaBox) == paper)
            #expect(page.bounds(for: .cropBox) == paper, "\(page.bounds(for: .cropBox))")
        }
    }

    @Test("画像を開いて表示の形に切ったあとも、論理ページは用紙の大きさで保存する", .timeLimit(.minutes(1)))
    func imageDocumentKeepsPaper() async throws {
        let source = DocumentSource(data: try RenderingFixtures.image(), format: .image)
        let settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "plain", name: "Plain", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        let prepared = try await DocumentRenderer().prepare(source, settings: settings)
        let view = try #require(prepared.viewDocument.page(at: 0))
        let logical = try #require(prepared.logicalDocument.page(at: 0))
        #expect(view.bounds(for: .cropBox) == logical.bounds(for: .artBox))
        let saved = try #require(prepared.logicalDocument.dataRepresentation().flatMap(PDFDocument.init(data:)))
        let page = try #require(saved.page(at: 0))
        #expect(page.bounds(for: .cropBox) == page.bounds(for: .mediaBox))
        #expect(page.bounds(for: .cropBox) != view.bounds(for: .cropBox))
    }

    @Test("画像のPNGには左右の色が入り、紙の余白は含まれない")
    func exportImageRegion() async throws {
        let result = try await ImagePageRenderer().renderWithRegions(
            RenderingFixtures.image(), pageSize: CGSize(width: 180, height: 200), margins: .uniform(0),
            autoRotatesPage: false)
        let area = try #require(result.diagrams.first)
        #expect(area.rect == CGRect(x: 0, y: 55, width: 180, height: 90))
        let data = try await PageImageExporter.graphicPNG(in: result.document, pieces: [area])
        let png = try #require(NSBitmapImageRep(data: data))
        #expect(png.pixelsWide == 540 && png.pixelsHigh == 270)
        let left = try #require(png.colorAt(x: 5, y: 5)?.usingColorSpace(.sRGB))
        let right = try #require(png.colorAt(x: 535, y: 260)?.usingColorSpace(.sRGB))
        #expect(left.redComponent > 0.95 && left.blueComponent < 0.05)
        #expect(right.blueComponent > 0.95 && right.redComponent < 0.05)
    }

    @Test("縦に長い画像は本文の幅で何ページかに分け、分けない設定なら 1 ページに縮める")
    func splitsTallImages() async throws {
        let data = try tallImage(width: 672, height: 3920)
        let split = try await ImagePageRenderer().render(data, pageSize: PaperSize.a4.size, splitsTallImages: true)
        // A4 less 15 mm a side: 510.2 × 756.9 pt; at that width the image is 2976 pt tall.
        #expect(split.pageCount == 4)
        let first = try #require(split.page(at: 0))
        let last = try #require(split.page(at: split.pageCount - 1))
        #expect(abs(first.bounds(for: .artBox).width - PaperSize.a4.size.width) < 1)
        #expect(last.bounds(for: .artBox).height < first.bounds(for: .artBox).height)
        let fitted = try await ImagePageRenderer().render(data, pageSize: PaperSize.a4.size, splitsTallImages: false)
        #expect(fitted.pageCount == 1)
        // An image only a little taller than the page keeps to one page either way.
        let moderate = try await ImagePageRenderer().render(
            try tallImage(width: 600, height: 1000), pageSize: PaperSize.a4.size, splitsTallImages: true)
        #expect(moderate.pageCount == 1)
    }

    @Test("分けた画像は最後の行までどこかのページに載り、ページ数にわずかに足りない端数は少し縮めて収める")
    func splitSlicesCoverTheWholeImage() {
        // A4 less 15 mm a side, as the renderer lays an image out.
        let area = CGRect(x: 42.52, y: 42.52, width: 595.28 - 85.04, height: 841.89 - 85.04)
        for shape in [
            CGSize(width: 1800, height: 10681), CGSize(width: 672, height: 3920), CGSize(width: 500, height: 2600),
        ] {
            let slices = ImagePageRenderer.slices(of: shape, in: area, splits: true)
            #expect(slices.count > 1)
            let draw = slices[0].draw
            let shown = slices.reduce(0) { $0 + $1.visible.height }
            // Every slice shows the next part of the same placement, down to its last row.
            #expect(abs(shown - draw.height) < 0.01, "\(shape): \(shown) of \(draw.height)")
            #expect(slices.allSatisfy { $0.draw.size == draw.size })
            #expect(abs((slices.last?.visible.minY ?? 0) - (slices.last?.draw.minY ?? 1)) < 0.01)
            #expect(abs(draw.width / draw.height - shape.width / shape.height) < 0.0001)
            #expect(draw.width <= area.width + 0.01)
        }
        // 1800 × 10681 needs 4.0004 pages at the full width: four pages, the image a hair narrower.
        #expect(ImagePageRenderer.slices(of: CGSize(width: 1800, height: 10681), in: area, splits: true).count == 4)
    }

    @Test("64 ページにちょうど収まる縦長の画像は、読み込みで縮めても 64 ページに分ける", .timeLimit(.minutes(1)))
    func splitDecidedOnTheOriginalSize() async throws {
        // Letter less 15 mm a side: 63.999 pages at the original 650 × 55,809, past 64 at the decoded size.
        let data = try tallImage(width: 650, height: 55_809)
        let document = try await ImagePageRenderer().render(
            data, pageSize: PaperSize.letter.size, splitsTallImages: true)
        #expect(document.pageCount == 64)
    }

    @Test("ページ数が数えられないほど縦長の画像も止まらず、1 ページに収める")
    func absurdlyTallImageFitsOnePage() {
        let area = CGRect(x: 0, y: 0, width: 500, height: 700)
        for height in [1e30, CGFloat.greatestFiniteMagnitude, 1e6] {
            #expect(ImagePageRenderer.slices(of: CGSize(width: 1, height: height), in: area, splits: true).count == 1)
        }
    }

    @Test("8000×6000画像の埋め込み画素数を配置領域の300dpi以下に抑える")
    func limitsLargeImageResolution() async throws {
        let data = try largeImage()
        let result = try await ImagePageRenderer().render(data, pageSize: PaperSize.a4.size)
        let size = try #require(embeddedImageSizes(in: result).first)
        // A4 minus 15 mm on each edge fits a 4:3 image in 180 × 135 mm.
        #expect(size.width > 2100 && size.width <= 2126)
        #expect(size.height > 1575 && size.height <= 1595)
    }

    @Test("EXIFと用紙の自動回転を考慮した配置領域で解像度を制限する", arguments: [1, 6])
    func limitsOrientedImageResolution(orientation: Int) async throws {
        let data = try largeImage(orientation: orientation)
        let result = try await ImagePageRenderer().render(data, pageSize: PaperSize.a4.size, autoRotatesPage: true)
        let size = try #require(embeddedImageSizes(in: result).first)
        // Both orientations fit in 240 × 180 mm, with axes swapped for EXIF 6.
        let longEdge = max(size.width, size.height)
        let shortEdge = min(size.width, size.height)
        #expect(longEdge > 2800 && longEdge <= 2835)
        #expect(shortEdge > 2100 && shortEdge <= 2126)
        #expect(orientation == 1 ? size.width > size.height : size.width < size.height)
    }

    @Test("小さい画像の埋め込み画素数を拡大しない", arguments: [1, 6])
    func preservesSmallImageResolution(orientation: Int) async throws {
        let result = try await ImagePageRenderer().render(
            RenderingFixtures.image(orientation: orientation), pageSize: PaperSize.a4.size)
        let sizes = try embeddedImageSizes(in: result)
        #expect(sizes == [orientation == 1 ? CGSize(width: 80, height: 40) : CGSize(width: 40, height: 80)])
    }

    @Test("キャンセル済みの画像描画はCancellationErrorを返す")
    func cancellation() async throws {
        let data = try RenderingFixtures.image()
        let task = Task {
            _ = try await ImagePageRenderer().render(data, pageSize: PaperSize.a4.size)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    private func tallImage(width: Int, height: Int) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func largeImage(orientation: Int = 1) throws -> Data {
        try autoreleasepool {
            let context = try #require(
                CGContext(
                    data: nil, width: 8000, height: 6000, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(gray: 0.5, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 8000, height: 6000))
            let image = try #require(context.makeImage())
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
            #expect(CGImageDestinationFinalize(destination))
            return data as Data
        }
    }

    private func embeddedImageSizes(in document: PDFDocument) throws -> [CGSize] {
        let page = try #require(document.page(at: 0)?.pageRef)
        let dictionary = try #require(page.dictionary)
        var resources: CGPDFDictionaryRef?
        #expect(CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources))
        var objects: CGPDFDictionaryRef?
        #expect(CGPDFDictionaryGetDictionary(try #require(resources), "XObject", &objects))
        let imageObjects = try #require(objects)
        var sizes: [CGSize] = []
        withUnsafeMutablePointer(to: &sizes) { pointer in
            CGPDFDictionaryApplyFunction(
                imageObjects,
                { _, object, info in
                    var stream: CGPDFStreamRef?
                    guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                        let dictionary = CGPDFStreamGetDictionary(stream), let info
                    else { return }
                    var width: CGPDFInteger = 0
                    var height: CGPDFInteger = 0
                    if CGPDFDictionaryGetInteger(dictionary, "Width", &width),
                        CGPDFDictionaryGetInteger(dictionary, "Height", &height)
                    {
                        info.assumingMemoryBound(to: [CGSize].self).pointee.append(CGSize(width: width, height: height))
                    }
                }, pointer)
        }
        #expect(sizes.count == 1)
        return sizes
    }

    @Test("画像を余白内で縦横比を保って最大化し中央に置く")
    func fitsImage() async throws {
        let result = try await ImagePageRenderer().render(
            RenderingFixtures.image(), pageSize: CGSize(width: 200, height: 300), marginsInMillimeters: 25.4 / 72 * 20)
        #expect(result.pageCount == 1)
        let page = try #require(result.page(at: 0))
        #expect(page.bounds(for: .mediaBox).size == CGSize(width: 200, height: 300))
        let red = try RenderingFixtures.pixel(page, x: 25, y: 150)
        let blue = try RenderingFixtures.pixel(page, x: 175, y: 150)
        #expect(red[0] > 240 && red[1] < 20 && red[2] < 20, "red: \(red)")
        #expect(blue[0] < 20 && blue[1] < 20 && blue[2] > 240, "blue: \(blue)")
        #expect(try RenderingFixtures.pixel(page, x: 100, y: 100)[0...2] == [255, 255, 255])
        #expect(try RenderingFixtures.pixel(page, x: 10, y: 150)[0...2] == [255, 255, 255])
    }

    @Test("画像と余白の範囲をページの内容の枠にし、縦横比の違いで余る用紙を含めない", arguments: [0, 20])
    func contentBox(marginInPoints: Double) async throws {
        let result = try await ImagePageRenderer().render(
            RenderingFixtures.image(), pageSize: CGSize(width: 200, height: 300),
            marginsInMillimeters: 25.4 / 72 * marginInPoints)
        let page = try #require(result.page(at: 0))
        // The 2:1 image fills the width inside the margins and leaves paper above and below it.
        let imageHeight = (200 - 2 * marginInPoints) / 2
        let expected = CGRect(
            x: 0, y: 150 - imageHeight / 2 - marginInPoints, width: 200, height: imageHeight + 2 * marginInPoints)
        let box = page.bounds(for: .artBox)
        #expect(abs(box.minX - expected.minX) < 0.01 && abs(box.minY - expected.minY) < 0.01)
        #expect(abs(box.width - expected.width) < 0.01 && abs(box.height - expected.height) < 0.01)
        #expect(page.bounds(for: .cropBox).size == CGSize(width: 200, height: 300))
    }

    @Test("EXIF適用後に横長の画像だけページを横置きにする", arguments: [1, 6, 8])
    func orientation(value: Int) async throws {
        let result = try await ImagePageRenderer().render(
            RenderingFixtures.image(orientation: value), pageSize: CGSize(width: 200, height: 300),
            marginsInMillimeters: 0, autoRotatesPage: true)
        let page = try #require(result.page(at: 0))
        #expect(
            page.bounds(for: .mediaBox).size
                == (value == 1 ? CGSize(width: 300, height: 200) : CGSize(width: 200, height: 300)))
        if value != 1 {
            let top = try RenderingFixtures.pixel(page, x: 100, y: 250)
            #expect(value == 6 ? top[0] > 240 : top[2] > 240)
        }
    }

    @Test("複数フレームのTIFFから先頭の1ページだけを作る")
    func firstFrame() async throws {
        let result = try await ImagePageRenderer().render(
            RenderingFixtures.image(frames: 2), pageSize: CGSize(width: 200, height: 300))
        #expect(result.pageCount == 1)
    }

    @Test("EXIFの左右反転を画像に適用する")
    func mirrored() async throws {
        let result = try await ImagePageRenderer().render(
            RenderingFixtures.image(orientation: 2), pageSize: CGSize(width: 200, height: 100), marginsInMillimeters: 0)
        let page = try #require(result.page(at: 0))
        let left = try RenderingFixtures.pixel(page, x: 20, y: 50)
        let right = try RenderingFixtures.pixel(page, x: 180, y: 50)
        #expect(left[2] > 240 && left[0] < 20)
        #expect(right[0] > 240 && right[2] < 20)
    }

    @Test("破損画像と描画領域のない余白を拒否する")
    func invalidInput() async throws {
        await #expect(throws: ImagePageRenderer.RenderingError.invalidImage) {
            _ = try await ImagePageRenderer().render(Data([0, 1]), pageSize: CGSize(width: 200, height: 300))
        }
        let data = try RenderingFixtures.image()
        await #expect(throws: ImagePageRenderer.RenderingError.invalidGeometry) {
            _ = try await ImagePageRenderer().render(
                data, pageSize: CGSize(width: 200, height: 300), marginsInMillimeters: 100)
        }
    }
}
