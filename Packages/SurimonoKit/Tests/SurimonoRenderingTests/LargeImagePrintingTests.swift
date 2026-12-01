import AppKit
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LargeImagePrintingTests {
    private let a4 = CGSize(width: 595.28, height: 841.89)

    init() {
        _ = NSApplication.shared
    }

    private func writePNG(width: Int, height: Int, to url: URL) throws {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    /// The pixel sizes of the images every page of the document draws.
    private func imageSizes(in document: PDFDocument) -> [CGSize] {
        var sizes: [CGSize] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index)?.pageRef, let resources = page.dictionary else { continue }
            var resourceDictionary: CGPDFDictionaryRef?
            guard CGPDFDictionaryGetDictionary(resources, "Resources", &resourceDictionary),
                let resourceDictionary
            else { continue }
            collect(in: resourceDictionary, into: &sizes, depth: 0)
        }
        return sizes
    }

    private func collect(in resources: CGPDFDictionaryRef, into sizes: inout [CGSize], depth: Int) {
        guard depth < 8 else { return }
        var objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return }
        final class Box { var items: [CGPDFStreamRef] = [] }
        let box = Box()
        CGPDFDictionaryApplyBlock(
            objects,
            { _, value, info in
                var stream: CGPDFStreamRef?
                if CGPDFObjectGetValue(value, .stream, &stream), let stream, let info {
                    Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().items.append(stream)
                }
                return true
            }, Unmanaged.passUnretained(box).toOpaque())
        for stream in box.items {
            guard let dictionary = CGPDFStreamGetDictionary(stream) else { continue }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { continue }
            if String(cString: subtype) == "Image" {
                var width: CGPDFInteger = 0
                var height: CGPDFInteger = 0
                CGPDFDictionaryGetInteger(dictionary, "Width", &width)
                CGPDFDictionaryGetInteger(dictionary, "Height", &height)
                sizes.append(CGSize(width: width, height: height))
            } else {
                var inner: CGPDFDictionaryRef?
                if CGPDFDictionaryGetDictionary(dictionary, "Resources", &inner), let inner {
                    collect(in: inner, into: &sizes, depth: depth + 1)
                }
            }
        }
    }

    private func print(image: String, in directory: URL, head: String = "") async throws -> PDFDocument {
        let html = """
            <!doctype html><meta charset="utf-8">\(head)
            <body><p>BEFORE-MARKER</p><img src="\(image)" style="width:400px"><p>AFTER-MARKER</p></body>
            """
        return try await WebPaginator().paginate(
            .html(html, baseURL: directory), pageSize: a4, margins: .uniform(millimeters: 15),
            allowsJavaScript: false)
    }

    @Test("大画像1枚目の縮小後に期限が来たら、次の画像は読まず元画像を残す")
    func stopsAfterDeadline() async throws {
        let start = ContinuousClock.now
        let deadline = start + .seconds(1)
        var now = start
        var read: [String] = []
        let copies = try await LargeImages.collectCopies(
            for: ["first", "second"], until: deadline,
            now: { now },
            copy: { address in
                read.append(address)
                now = deadline
                return (url: "data:image/png;base64,AA==", width: 1000)
            })
        #expect(read == ["first"])
        #expect(copies.isEmpty)
    }

    @Test("期限内は同じ画像を1回だけ縮小し、読めない画像は元のまま残す")
    func copiesDistinctImages() async throws {
        let start = ContinuousClock.now
        var read: [String] = []
        let copies = try await LargeImages.collectCopies(
            for: ["shared", "missing", "shared"], until: start + .seconds(1),
            now: { start },
            copy: { address in
                read.append(address)
                return address == "missing" ? nil : (url: "data:image/png;base64,AA==", width: 1000)
            })
        #expect(read == ["shared", "missing"])
        #expect(copies["shared"]?["width"] as? Int == 1000)
        #expect(copies["missing"] == nil)
    }

    @Test("画素の多すぎる画像は印刷に足りる大きさに縮めて描き、紙面の上の大きさと位置は変えない")
    func printsAVeryLargeImageReducedInPlace() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "surimono-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // 6000 × 3000 is 18 million pixels, past the limit; 600 × 300 has the same shape.
        try writePNG(width: 6000, height: 3000, to: directory.appending(path: "large.png"))
        try writePNG(width: 600, height: 300, to: directory.appending(path: "small.png"))

        let large = try await print(image: "large.png", in: directory)
        let small = try await print(image: "small.png", in: directory)

        let sizes = imageSizes(in: large)
        #expect(sizes.count == 1)
        let drawn = try #require(sizes.first)
        #expect(drawn.width * drawn.height <= 8_000_000)
        #expect(drawn.width * drawn.height > 1_000_000)
        #expect(abs(drawn.width / drawn.height - 2) < 0.01)

        // The image takes the same room on paper as one of its shape at the same width.
        func marker(_ text: String, in document: PDFDocument) throws -> CGRect {
            let page = try #require(document.page(at: 0))
            let selection = try #require(document.findString(text, withOptions: []).first)
            return selection.bounds(for: page)
        }
        #expect(large.pageCount == small.pageCount)
        let after = try marker("AFTER-MARKER", in: large)
        let expected = try marker("AFTER-MARKER", in: small)
        #expect(abs(after.minY - expected.minY) < 0.5)
    }

    @Test("縮めた写しを文書が読めないときは、元の画像のまま刷る")
    func keepsTheOriginalWhenTheCopyCannotLoad() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "surimono-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try writePNG(width: 6000, height: 3000, to: directory.appending(path: "large.png"))

        // The page's policy allows its own files but no data URLs, so the reduced copy can never load.
        let refusesData = #"<meta http-equiv="Content-Security-Policy" content="img-src file:">"#
        let document = try await print(image: "large.png", in: directory, head: refusesData)

        let sizes = imageSizes(in: document)
        #expect(sizes == [CGSize(width: 6000, height: 3000)])
    }
}
