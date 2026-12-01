import Foundation
import ImageIO
import UniformTypeIdentifiers
import WebKit

/// Puts a smaller copy of each very large local raster image in its place before the page is printed.
///
/// WebKit sometimes leaves such an image out of the PDF it draws (`createPDF` and the print), without an error: the
/// box keeps its room and the paper shows nothing there. A figure of 10655 × 3809 pixels went missing in about one
/// print in three; the same figure at 15 million pixels or fewer printed every time. The copy keeps the image's
/// shape and the room it takes, and holds enough pixels for paper (8 million, about 570 dpi across a 7 inch figure).
@MainActor
enum LargeImages {
    /// Images with more pixels than this (4096 × 4096) are replaced.
    nonisolated static let pixelLimit = 16_777_216
    /// The most pixels the copy has.
    nonisolated static let pixelTarget = 8_000_000
    /// Bytes read from an image at most, as the sandbox scheme serves (`LocalResourceSchemeHandler`).
    nonisolated static let byteLimit = 50 * 1024 * 1024

    /// The addresses of the loaded local images past the limit. An image chosen by `srcset` or `<picture>` is left
    /// alone: setting `src` would not change what it shows.
    static let listScript = """
        return Array.from(document.images).flatMap(image => {
          const url = image.currentSrc || image.src;
          if (!image.complete || !(image.naturalWidth * image.naturalHeight > limit)) return [];
          if (image.hasAttribute('srcset') || image.closest('picture')) return [];
          if (!/^(file|\(LocalResourceSchemeHandler.scheme)):/i.test(url)) return [];
          return [url];
        });
        """

    /// Swaps each image for its copy. The copy comes in `srcset` with a density below 1x, so that its intrinsic size
    /// is still the original's: an image whose size came from its pixels takes the same room, and the style sheet
    /// sizes the rest as before. (Width and height attributes would also set the CSS height.) Returns how many images
    /// were swapped.
    static let replaceScript = """
        const swaps = await Promise.all(Array.from(document.images).map(async image => {
          const copy = copies[image.currentSrc || image.src];
          if (!copy || image.hasAttribute('srcset') || image.closest('picture') || !image.naturalWidth) return 0;
          const density = copy.width / image.naturalWidth;
          if (!(density > 0 && density < 1)) return 0;
          // A page whose policy refuses data URLs never loads the copy; finding that out on the shown image would
          // already have taken its original away.
          const trial = new Image();
          trial.src = copy.url;
          try { await trial.decode(); } catch { return 0; }
          const src = image.getAttribute('src');
          const aspectRatio = image.style.aspectRatio;
          // The copy's whole pixels give a shape a hair off the original's, which would move the lines after it.
          if (getComputedStyle(image).aspectRatio === 'auto')
            image.style.aspectRatio = image.naturalWidth + ' / ' + image.naturalHeight;
          // The src would stay a 1x candidate, which a screen of any density prefers to a smaller one.
          image.srcset = copy.url + ' ' + density + 'x';
          image.removeAttribute('src');
          try {
            await image.decode();
            return 1;
          } catch {
            image.removeAttribute('srcset');
            if (src !== null) image.setAttribute('src', src);
            image.style.aspectRatio = aspectRatio;
            await image.decode().catch(() => {});
            return 0;
          }
        }));
        return swaps.reduce((sum, swap) => sum + swap, 0);
        """

    /// Replaces the page's very large local images and returns how many it replaced. An image that cannot be read,
    /// reduced or swapped stays as it was.
    @discardableResult
    static func reduce(
        in webView: WKWebView, handler: LocalResourceSchemeHandler?, until deadline: ContinuousClock.Instant
    ) async throws -> Int {
        let addresses =
            try await webView.evaluateForPrinting(
                listScript, arguments: ["limit": pixelLimit], world: .defaultClient, until: deadline) as? [String] ?? []
        let copies = try await collectCopies(for: addresses, until: deadline) { address in
            guard let url = URL(string: address) else { return nil }
            let bytes: Data
            if let handler, url.scheme == LocalResourceSchemeHandler.scheme {
                guard let resource = try? handler.resource(at: url) else { return nil }
                bytes = resource.data
            } else if url.isFileURL, handler == nil {
                guard let read = try? readFile(url) else { return nil }
                bytes = read
            } else {
                return nil
            }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { return nil }
            let worker = Task.detached(priority: Task.currentPriority) {
                guard !Task.isCancelled, ContinuousClock.now < deadline else {
                    return nil as (url: String, width: Int)?
                }
                return reducedCopy(of: bytes)
            }
            return await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
        }
        guard !copies.isEmpty, ContinuousClock.now < deadline else { return 0 }
        let swapped = try await webView.evaluateForPrinting(
            replaceScript, arguments: ["copies": copies], world: .defaultClient, until: deadline)
        return (swapped as? NSNumber)?.intValue ?? 0
    }

    /// The time limit bounds starting new work, not the duration of the single ImageIO call currently in progress.
    static func collectCopies(
        for addresses: [String], until deadline: ContinuousClock.Instant,
        now: () -> ContinuousClock.Instant = { .now },
        copy: (String) async throws -> (url: String, width: Int)?
    ) async throws -> [String: [String: Any]] {
        var copies: [String: [String: Any]] = [:]
        var visited: Set<String> = []
        for address in addresses {
            try Task.checkCancellation()
            // Don't pass older copies to WebKit once the replacement deadline has elapsed.
            guard now() < deadline else { return [:] }
            guard visited.insert(address).inserted else { continue }
            let reduced = try await copy(address)
            try Task.checkCancellation()
            guard now() < deadline else { return [:] }
            if let reduced { copies[address] = ["url": reduced.url, "width": reduced.width] }
        }
        return copies
    }

    nonisolated private static func readFile(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= byteLimit else {
            throw CocoaError(.fileReadTooLarge)
        }
        return try Data(contentsOf: url)
    }

    /// A data URL of the image reduced to `pixelTarget` pixels at most, oriented as it is shown, and its width in
    /// pixels: JPEG for a JPEG, PNG otherwise (which keeps transparency).
    nonisolated static func reducedCopy(of bytes: Data) -> (url: String, width: Int)? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double,
            width > 0, height > 0, width * height > Double(pixelLimit)
        else { return nil }
        let scale = (Double(pixelTarget) / (width * height)).squareRoot()
        let longest = Int((max(width, height) * scale).rounded(.down))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longest,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let jpeg = (CGImageSourceGetType(source) as String?) == UTType.jpeg.identifier
        let type = jpeg ? UTType.jpeg : UTType.png
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        let encoding: [CFString: Any] = jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.92] : [:]
        CGImageDestinationAddImage(destination, image, encoding as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        let url = "data:\(jpeg ? "image/jpeg" : "image/png");base64," + (data as Data).base64EncodedString()
        return (url, image.width)
    }
}
