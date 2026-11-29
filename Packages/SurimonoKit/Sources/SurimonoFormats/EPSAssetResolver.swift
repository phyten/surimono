import Foundation

/// EPS and PS are PostScript programs, and Surimono runs none. A manuscript compiled with pdfLaTeX ships what
/// `epstopdf` or the author made from them, next to the original and under its name; that file is what TeX put on
/// the page. Only those names are taken, so a different figure in the same folder is never used.
enum EPSAssetResolver {
    static let suffixes: Set<String> = ["eps", "ps"]

    /// The drawable files that may stand for a PostScript image, most faithful first: `epstopdf` writes
    /// `<name>-<ext>-converted-to.pdf`, older versions and authors `<name>.pdf`, and a raster copy comes last.
    static func alternatives(for url: URL) -> [URL] {
        let suffix = url.pathExtension
        guard suffixes.contains(suffix.lowercased()) else { return [] }
        let base = url.deletingPathExtension()
        let name = base.lastPathComponent
        let folder = base.deletingLastPathComponent()
        return ["\(name)-\(suffix)-converted-to.pdf", "\(name).pdf", "\(name).png", "\(name).jpg", "\(name).jpeg"]
            .map { folder.appending(path: $0) }
    }
}

extension LaTeXDocument {
    /// The first existing stand-in for a PostScript image. One older than the image may not show its last
    /// version, so the reader hears of it.
    func postScriptAlternative(for url: URL) -> URL? {
        guard let alternative = EPSAssetResolver.alternatives(for: url).first(where: imageExists) else { return nil }
        if let original = modificationDate(url), let made = modificationDate(alternative), made < original {
            let name = alternative.lastPathComponent
            _ = reportFileIssue(
                isJapanese ? "図 \(name) は古い可能性があります" : "Figure \(name) may be out of date")
        }
        return alternative
    }
}
