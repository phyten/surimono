import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Opaque sRGB pixels, top row first, four bytes per pixel.
struct Raster: Equatable {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init(width: Int, height: Int, bytes: [UInt8]) throws {
        guard width > 0, height > 0, width * height <= 40_000_000, bytes.count == width * height * 4 else {
            throw ShowcaseError("Invalid raster \(width) × \(height)")
        }
        self.width = width
        self.height = height
        self.bytes = bytes
    }
}

enum Imaging {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)
    static let info = CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    static func draw(_ width: Int, _ height: Int, paint: (CGContext) -> Void) throws -> Raster {
        guard width > 0, height > 0, width * height <= 40_000_000, let space else {
            throw ShowcaseError("Unsupported image size \(width) × \(height)")
        }
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space, bitmapInfo: info)
            else { throw ShowcaseError("Cannot allocate a bitmap") }
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            paint(ctx)
        }
        return try Raster(width: width, height: height, bytes: bytes)
    }

    /// Loads an image, scaled down to at most `maxWidth` pixels wide.
    static func load(_ url: URL, maxWidth: Int = 100_000) throws -> Raster {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ShowcaseError("Unreadable image \(url.lastPathComponent)") }
        let scale = min(1, Double(maxWidth) / Double(image.width))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        return try draw(width, height) { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    static func save(_ raster: Raster, _ url: URL, options: Data.WritingOptions = .atomic) throws {
        guard let space, let provider = CGDataProvider(data: Data(raster.bytes) as CFData),
            let image = CGImage(
                width: raster.width, height: raster.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: raster.width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ShowcaseError("Cannot encode \(url.lastPathComponent)") }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let png = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)
        else { throw ShowcaseError("Cannot create \(url.lastPathComponent)") }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw ShowcaseError("Cannot write \(url.lastPathComponent)") }
        try (png as Data).write(to: url, options: options)
    }
}

struct ReadingPDF {
    let document: PDFDocument

    init(_ url: URL) throws {
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
            throw ShowcaseError("Unreadable PDF \(url.lastPathComponent)")
        }
        self.document = document
    }

    var pageCount: Int { document.pageCount }

    /// The text of every page, each page normalized line by line.
    func pageTexts() -> [String] {
        (0..<document.pageCount).map { normalizedLines(document.page(at: $0)?.string ?? "").joined(separator: "\n") }
    }

    func facts() throws -> PDFFacts {
        var pages: [PageFacts] = []
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i), let ref = page.pageRef else {
                throw ShowcaseError("Missing PDF page \(i + 1)")
            }
            let box = page.bounds(for: .cropBox)
            let rotated = abs(page.rotation) % 180 == 90
            pages.append(
                PageFacts(
                    width: round1(rotated ? box.height : box.width), height: round1(rotated ? box.width : box.height),
                    images: imageCount(ref), characters: page.numberOfCharacters))
        }
        return PDFFacts(pages: pages, textSHA256: digest(Data(pageTexts().joined(separator: "\u{0C}").utf8)))
    }

    func drawingPage(_ index: Int) throws -> DrawingPage {
        guard index >= 0, index < pageCount, let ref = document.page(at: index)?.pageRef else {
            throw ShowcaseError("Missing PDF page \(index + 1)")
        }
        return try DrawingPage(ref)
    }

    /// The page at `dpi`, white behind.
    func raster(_ index: Int, dpi: Double) throws -> Raster {
        let page = try drawingPage(index)
        let scale = dpi / 72
        let width = max(1, Int(ceil(page.bounds.width * scale)))
        let height = max(1, Int(ceil(page.bounds.height * scale)))
        return try Imaging.draw(width, height) { ctx in
            ctx.scaleBy(x: scale, y: scale)
            page.draw(in: ctx)
        }
    }
}

/// A CropBox in displayed orientation, with its lower-left corner at zero.
struct DrawingPage {
    private let ref: CGPDFPage
    let bounds: CGRect

    init(_ ref: CGPDFPage) throws {
        self.ref = ref
        let crop = ref.getBoxRect(.cropBox)
        let rotated = abs(Int(ref.rotationAngle)) % 180 == 90
        bounds = CGRect(origin: .zero, size: rotated ? CGSize(width: crop.height, height: crop.width) : crop.size)
        guard bounds.width > 0, bounds.height > 0, bounds.width <= 14400, bounds.height <= 14400 else {
            throw ShowcaseError("Unsupported PDF page size")
        }
    }

    func draw(in ctx: CGContext) {
        ctx.clip(to: bounds)
        ctx.concatenate(ref.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(ref)
    }
}

/// Trims each line, collapses runs of white space and drops empty lines.
func normalizedLines(_ text: String) -> [String] {
    text.precomposedStringWithCanonicalMapping.components(separatedBy: .newlines)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        .filter { !$0.isEmpty }
}

/// Distinct image XObjects a page draws, including those inside form XObjects (to a depth of 8).
func imageCount(_ page: CGPDFPage) -> Int {
    guard let dictionary = page.dictionary else { return 0 }
    var resources: CGPDFDictionaryRef?
    guard CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources else { return 0 }
    var images = Set<UInt>()
    var forms = Set<UInt>()
    collectImages(resources, depth: 0, images: &images, forms: &forms)
    return images.count
}

private final class XObjectWalk {
    var images: Set<UInt>
    var forms: Set<UInt>
    let depth: Int
    init(images: Set<UInt>, forms: Set<UInt>, depth: Int) {
        self.images = images
        self.forms = forms
        self.depth = depth
    }
}

private func collectImages(
    _ resources: CGPDFDictionaryRef, depth: Int, images: inout Set<UInt>,
    forms: inout Set<UInt>
) {
    var xobjects: CGPDFDictionaryRef?
    guard depth < 8, CGPDFDictionaryGetDictionary(resources, "XObject", &xobjects), let xobjects else { return }
    let walk = XObjectWalk(images: images, forms: forms, depth: depth)
    CGPDFDictionaryApplyBlock(
        xobjects,
        { _, object, info in
            guard let info else { return true }
            let walk = Unmanaged<XObjectWalk>.fromOpaque(info).takeUnretainedValue()
            var stream: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                let dict = CGPDFStreamGetDictionary(stream)
            else { return true }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dict, "Subtype", &subtype), let subtype else { return true }
            let identity = unsafeBitCast(stream, to: UInt.self)
            switch String(cString: subtype) {
            case "Image": walk.images.insert(identity)
            case "Form":
                var inner: CGPDFDictionaryRef?
                if walk.forms.insert(identity).inserted, CGPDFDictionaryGetDictionary(dict, "Resources", &inner),
                    let inner
                {
                    collectImages(inner, depth: walk.depth + 1, images: &walk.images, forms: &walk.forms)
                }
            default: break
            }
            return true
        }, Unmanaged.passUnretained(walk).toOpaque())
    images = walk.images
    forms = walk.forms
}

/// Pixel difference of two rasters drawn at the same resolution.
struct PixelDiff: Codable, Equatable {
    /// Pixels whose largest channel difference exceeds the tolerance.
    var different: Int
    /// `different` over the larger canvas.
    var ratio: Double
    var sizeChanged: Bool
}

/// Compares `a` and `b` on a canvas of the larger size (missing pixels count as white) and returns an overlay of `b`
/// with the differing pixels in red.
func diffPixels(_ a: Raster, _ b: Raster, channel: Int = 24) throws -> (PixelDiff, Raster) {
    let width = max(a.width, b.width)
    let height = max(a.height, b.height)
    func value(_ r: Raster, _ x: Int, _ y: Int, _ c: Int) -> Int {
        x < r.width && y < r.height ? Int(r.bytes[4 * (y * r.width + x) + c]) : 255
    }
    var overlay = [UInt8](repeating: 255, count: width * height * 4)
    var different = 0
    for y in 0..<height {
        for x in 0..<width {
            let i = 4 * (y * width + x)
            var delta = 0
            for c in 0..<3 { delta = max(delta, abs(value(a, x, y, c) - value(b, x, y, c))) }
            if delta > channel {
                different += 1
                overlay[i] = 230
                overlay[i + 1] = 30
                overlay[i + 2] = 40
            } else {
                // Faded so the changes stand out.
                for c in 0..<3 { overlay[i + c] = UInt8(255 - (255 - value(b, x, y, c)) / 3) }
            }
        }
    }
    let diff = PixelDiff(
        different: different, ratio: Double(different) / Double(width * height),
        sizeChanged: a.width != b.width || a.height != b.height)
    return (diff, try Raster(width: width, height: height, bytes: overlay))
}
