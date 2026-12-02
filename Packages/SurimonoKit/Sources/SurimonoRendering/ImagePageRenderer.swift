import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import SurimonoCore

@MainActor
public struct ImagePageRenderer {
    public enum RenderingError: Error, Equatable {
        case invalidImage
        case invalidGeometry
        case pdfCreationFailed
    }

    public init() {}

    /// A page fitted to the text area this much narrower than the area, or more, is too small to read on paper; with
    /// `splitsTallImages`, such an image is set to the area's width and runs on over the pages it needs instead.
    nonisolated static let splitWidthRatio: CGFloat = 0.5
    /// More pages than this for one image is a strip no one reads page by page; it is fitted to one page as before.
    nonisolated static let maximumSplitPages = 64
    /// What is left over a whole number of pages and is absorbed by setting the image narrower, as a fraction of a page.
    nonisolated static let splitAbsorbedFraction: CGFloat = 0.02
    /// The most pixels an image is decoded to, 128 MiB in RGBA; a larger print size is decoded at a lower resolution.
    nonisolated static let maximumDecodedPixels: CGFloat = 32_000_000

    public func render(
        _ data: Data, pageSize: CGSize, marginsInMillimeters: Double = 15, autoRotatesPage: Bool = false,
        splitsTallImages: Bool = false
    ) async throws -> PDFDocument {
        try await render(
            data, pageSize: pageSize, margins: .uniform(marginsInMillimeters), autoRotatesPage: autoRotatesPage,
            splitsTallImages: splitsTallImages)
    }

    public func render(
        _ data: Data, pageSize: CGSize, margins pageMargins: PageMargins, autoRotatesPage: Bool = false,
        splitsTallImages: Bool = false
    ) async throws -> PDFDocument {
        try await renderWithRegions(
            data, pageSize: pageSize, margins: pageMargins, autoRotatesPage: autoRotatesPage,
            splitsTallImages: splitsTallImages
        ).document
    }

    func renderWithRegions(
        _ data: Data, pageSize: CGSize, margins pageMargins: PageMargins, autoRotatesPage: Bool,
        splitsTallImages: Bool = false
    ) async throws -> (document: PDFDocument, diagrams: [RenderedDiagram]) {
        try Task.checkCancellation()
        let margins = WebPaginator.Margins(pageMargins)
        guard PDFDrawing.validGeometry(pageSize: pageSize, margins: margins) else {
            throw RenderingError.invalidGeometry
        }
        // The SVG deadline counts from here, before the bytes are read, copied or handed to WebKit.
        let deadline = ContinuousClock.now + SVGImageDrawing.timeout(forBytes: data.count)
        // Reading the SVG root and decoding pixels both stay off the main actor.
        let decoding = Task.detached(priority: Task.currentPriority) {
            try Self.decode(
                data, pageSize: pageSize, margins: margins, autoRotatesPage: autoRotatesPage,
                splitsTallImages: splitsTallImages, until: deadline)
        }
        let decoded = try await withTaskCancellationHandler {
            do {
                let decoded = try await decoding.value
                try Task.checkCancellation()
                return decoded
            } catch {
                try Task.checkCancellation()
                throw error
            }
        } onCancel: {
            decoding.cancel()
        }
        let size: CGSize
        let shape: CGSize
        switch decoded {
        case .raster(_, let original, let paper):
            // The pages are decided on the image's own size, once: the decoded copy may be smaller, and its rounded
            // size would count the pages again a little differently. The copy only gives each page its rows.
            size = paper
            shape = original
        case .svg(let svgShape, let paper):
            size = paper
            shape = svgShape
        }
        let area = Self.textArea(size, margins: margins)
        let slices = Self.slices(of: shape, in: area, splits: splitsTallImages)
        let rect = slices[0].draw
        let ink: Ink
        switch decoded {
        case .raster(let image, _, _):
            ink = .raster(image)
        case .svg:
            // An extreme shape can still fit to nothing; it is not placed as a sliver or a point.
            guard SVGIntrinsicSize.usable(rect.size), rect.width >= 0.01, rect.height >= 0.01,
                rect.minX.isFinite, rect.minY.isFinite
            else { throw RenderingError.invalidImage }
            ink = .vector(try await SVGImageDrawing.document(data, size: rect.size, until: deadline))
        }
        try Task.checkCancellation()
        do {
            let document = try await PDFDrawing.document(pageSize: size) { context in
                for slice in slices {
                    try Task.checkCancellation()
                    // The art box marks the image and its margins, so the screen can leave out the paper the image's
                    // shape does not fill; printing still places the whole page.
                    var artBox = CGRect(
                        x: slice.visible.minX - margins.left, y: slice.visible.minY - margins.bottom,
                        width: slice.visible.width + margins.left + margins.right,
                        height: slice.visible.height + margins.top + margins.bottom
                    ).intersection(CGRect(origin: .zero, size: size))
                    let pageInfo =
                        [kCGPDFContextArtBox: Data(bytes: &artBox, count: MemoryLayout<CGRect>.size)] as CFDictionary
                    context.beginPDFPage(pageInfo)
                    context.saveGState()
                    // A slice of a split image shows only its part of the image, inside the text area.
                    if slices.count > 1 { context.clip(to: slice.visible) }
                    if slices.count > 1, case .raster(let image) = ink,
                        let part = Self.rows(of: image, shownIn: slice.visible, of: slice.draw)
                    {
                        // Each page holds only the rows it shows, not the whole tall image again.
                        Self.draw(.raster(part.image), in: part.rect, context: context)
                    } else {
                        Self.draw(ink, in: slice.draw, context: context)
                    }
                    context.restoreGState()
                    context.endPDFPage()
                }
            }
            return (
                document,
                slices.enumerated().map {
                    RenderedDiagram(number: 1, pageIndex: $0.offset, rect: $0.element.visible, kind: .image)
                }
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw RenderingError.pdfCreationFailed
        }
    }

    /// Where the image stands on each of its pages, and the part of each page it shows. An image fitted to the page
    /// stands on one; a tall one, with `splits`, at the area's width, its top on the first page and the rest following
    /// down the next pages.
    nonisolated static func slices(of shape: CGSize, in area: CGRect, splits: Bool) -> [(draw: CGRect, visible: CGRect)]
    {
        let fitted = PDFDrawing.fittedRect(size: shape, in: area)
        guard splits, shape.width > 0, shape.height > 0, area.width > 0, area.height > 0,
            fitted.width < area.width * splitWidthRatio
        else { return [(fitted, fitted)] }
        var height = shape.height * area.width / shape.width
        let pages = height / area.height
        // Checked as a fraction first: a page count past what an Int holds would trap before any limit.
        guard pages.isFinite, pages > 1, pages <= CGFloat(maximumSplitPages) else { return [(fitted, fitted)] }
        var count = pages.rounded(.up)
        // A sliver past a whole number of pages (a pixel row or so) would make a page of its own; the image is set a
        // little narrower instead, so that its last row still ends on the last full page.
        if pages - pages.rounded(.down) < splitAbsorbedFraction, pages.rounded(.down) > 1 {
            count = pages.rounded(.down)
            height = count * area.height
        }
        let width = shape.width * height / shape.height
        return (0..<Int(count)).map { page in
            let top = area.maxY + CGFloat(page) * area.height
            let draw = CGRect(x: area.midX - width / 2, y: top - height, width: width, height: height)
            let bottom = max(area.minY, draw.minY)
            return (draw, CGRect(x: draw.minX, y: bottom, width: draw.width, height: area.maxY - bottom))
        }
    }

    /// The rows of `image`, placed at `draw`, that the part `visible` shows, with a row to spare at either end for the
    /// clip to cut, and where they stand.
    private static func rows(of image: CGImage, shownIn visible: CGRect, of draw: CGRect)
        -> (image: CGImage, rect: CGRect)?
    {
        guard draw.height > 0, image.height > 0 else { return nil }
        let scale = CGFloat(image.height) / draw.height
        let first = max(0, Int(((draw.maxY - visible.maxY) * scale).rounded(.down)) - 1)
        let last = min(image.height, Int(((draw.maxY - visible.minY) * scale).rounded(.up)) + 1)
        guard last > first,
            let part = image.cropping(to: CGRect(x: 0, y: first, width: image.width, height: last - first))
        else { return nil }
        let top = draw.maxY - CGFloat(first) / scale
        let height = CGFloat(last - first) / scale
        return (part, CGRect(x: draw.minX, y: top - height, width: draw.width, height: height))
    }

    private static func draw(_ ink: Ink, in rect: CGRect, context: CGContext) {
        switch ink {
        case .raster(let image):
            context.interpolationQuality = .high
            context.draw(image, in: rect)
        case .vector(let document):
            guard let page = document.page(at: 1) else { return }
            let box = page.getBoxRect(.cropBox)
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / box.width, y: rect.height / box.height)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPageKeepingSource(page)
        }
    }

    /// What an image page draws: decoded pixels, or the vector page WebKit drew from an SVG file.
    private enum Ink {
        case raster(CGImage)
        case vector(CGPDFDocument)
    }

    private nonisolated static func textArea(_ size: CGSize, margins: WebPaginator.Margins) -> CGRect {
        CGRect(
            x: margins.left, y: margins.bottom, width: size.width - margins.left - margins.right,
            height: size.height - margins.top - margins.bottom)
    }

    /// The paper, turned to landscape for a wide image when the page follows each image's shape.
    private nonisolated static func paperSize(_ pageSize: CGSize, image: CGSize, autoRotatesPage: Bool) -> CGSize {
        autoRotatesPage && image.width > image.height && pageSize.width < pageSize.height
            ? CGSize(width: pageSize.height, height: pageSize.width) : pageSize
    }

    /// Copies of the pages cropped to their art boxes, for the screen. The pages themselves keep the whole paper,
    /// because the sheets are composed from their crop boxes.
    ///
    /// A page's copy shares its page dictionary with the page, so a crop box set on it would be saved with the logical
    /// document too. The pages are cut in a document of their own, read from the saved bytes; when that cannot be
    /// read, the screen shows the whole paper instead.
    static func viewDocument(of document: PDFDocument) -> PDFDocument {
        guard let data = document.dataRepresentation(), let cropped = PDFDocument(data: data),
            cropped.pageCount == document.pageCount
        else { return document }
        for index in 0..<cropped.pageCount {
            guard let page = cropped.page(at: index), let original = document.page(at: index) else { continue }
            page.setBounds(original.bounds(for: .artBox), for: .cropBox)
        }
        return cropped
    }

    nonisolated static func contentSize(_ data: Data) throws -> CGSize {
        let deadline = ContinuousClock.now + SVGImageDrawing.timeout(forBytes: data.count)
        if let reading = SVGIntrinsicSize.read(data, until: deadline) {
            guard case .size(let shape) = reading else { throw RenderingError.invalidImage }
            return shape
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
            width.doubleValue > 0, height.doubleValue > 0
        else { throw RenderingError.invalidImage }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return (5...8).contains(orientation)
            ? CGSize(width: height.doubleValue, height: width.doubleValue)
            : CGSize(width: width.doubleValue, height: height.doubleValue)
    }

    /// What the bytes decode to off the main actor: pixels, or an SVG's shape for WebKit to draw.
    private enum Decoded: @unchecked Sendable {
        // CGImage is immutable once made, so handing it to the main actor is safe.
        /// The decoded pixels, and the image's own size after its EXIF orientation.
        case raster(CGImage, original: CGSize, paper: CGSize)
        case svg(CGSize, paper: CGSize)
    }

    private nonisolated static func decode(
        _ data: Data, pageSize: CGSize, margins: WebPaginator.Margins, autoRotatesPage: Bool,
        splitsTallImages: Bool = false, until deadline: ContinuousClock.Instant
    ) throws -> Decoded {
        try Task.checkCancellation()
        if let reading = SVGIntrinsicSize.read(data, until: deadline) {
            try Task.checkCancellation()
            guard case .size(let shape) = reading else { throw RenderingError.invalidImage }
            return .svg(shape, paper: paperSize(pageSize, image: shape, autoRotatesPage: autoRotatesPage))
        }
        guard
            let source = CGImageSourceCreateWithData(
                data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
            width.intValue > 0, height.intValue > 0
        else { throw RenderingError.invalidImage }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let swapsAxes = (5...8).contains(orientation)
        let imageWidth = CGFloat(swapsAxes ? height.intValue : width.intValue)
        let imageHeight = CGFloat(swapsAxes ? width.intValue : height.intValue)
        let size = paperSize(
            pageSize, image: CGSize(width: imageWidth, height: imageHeight), autoRotatesPage: autoRotatesPage)
        let areaWidth = size.width - margins.left - margins.right
        let shape = CGSize(width: imageWidth, height: imageHeight)
        let area = CGRect(x: 0, y: 0, width: areaWidth, height: size.height - margins.top - margins.bottom)
        // A split image prints at the area's width, and is decoded for that size, within a budget of pixels: at 300 dpi
        // a strip of many pages would take hundreds of megabytes.
        let placed = slices(of: shape, in: area, splits: splitsTallImages)[0].draw.size
        let target = placed.width * placed.height * (300.0 / 72) * (300.0 / 72)
        let budget = target > maximumDecodedPixels ? (maximumDecodedPixels / target).squareRoot() : 1
        let fitScale = placed.width / imageWidth * budget
        // 300 dpi at the fitted print size preserves print detail without decoding unused native pixels.
        // Capping by the source's long edge also prevents upsampling small images.
        let maximumPixelSize = max(
            1, min(max(imageWidth, imageHeight), floor(max(imageWidth, imageHeight) * fitScale * 300 / 72)))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
            // Decode eagerly on this worker so PDF drawing cannot defer the work back to the main actor.
            kCGImageSourceShouldCacheImmediately: true,
        ]
        try Task.checkCancellation()
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        try Task.checkCancellation()
        guard let image else { throw RenderingError.invalidImage }
        return .raster(image, original: CGSize(width: imageWidth, height: imageHeight), paper: size)
    }
}
