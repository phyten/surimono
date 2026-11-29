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

    static func mediaType(forExtension suffix: String) -> String? {
        switch suffix.lowercased() {
        case "pdf": "application/pdf"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        default: nil
        }
    }

    /// The kind the bytes are, from their signature. A stand-in whose bytes and name disagree is not used.
    static func mediaType(of data: Data) -> String? {
        if data.starts(with: Array("%PDF-".utf8)) { return "application/pdf" }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "image/png" }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        return nil
    }
}

extension LaTeXDocument {
    /// What reading and placing all stand-ins of one document may cost, before base64. Past it the EPS names stay.
    static let maximumStandInBytes = 32_000_000
    /// The largest stand-in read, as for other companion files.
    static let maximumStandInFileBytes = 8_000_004

    /// The first stand-in for a PostScript image that the host's confined read returns within the remaining budget
    /// and whose bytes are the kind its name says, as a data URL. The page shows exactly the bytes checked here and
    /// never opens the file itself, which a link changed in between could redirect. Every read is charged, a
    /// rejected one too, and each file is read once. One older than the image may not show its last version, so
    /// the reader hears of it.
    func postScriptAlternative(for url: URL) -> (source: String, url: URL)? {
        for alternative in EPSAssetResolver.alternatives(for: url) where imageExists(alternative) {
            if let known = standIns[alternative] {
                guard let known, known.size <= standInBudget else { continue }
                standInBudget -= known.size
                return (known.source, alternative)
            }
            guard standInBudget > 0 else { return nil }
            let limit = min(standInBudget, Self.maximumStandInFileBytes)
            guard let data = readFileUpTo(alternative, limit) else {
                // A file larger than the budget's remainder spends it; the remaining images keep their EPS names.
                if limit < Self.maximumStandInFileBytes { standInBudget = 0 }
                standIns[alternative] = .some(nil)
                continue
            }
            standInBudget -= data.count
            guard let type = EPSAssetResolver.mediaType(of: data),
                type == EPSAssetResolver.mediaType(forExtension: alternative.pathExtension)
            else {
                standIns[alternative] = .some(nil)
                continue
            }
            let source = "data:\(type);base64,\(data.base64EncodedString())"
            standIns[alternative] = (source, data.count)
            if let original = modificationDate(url), let made = modificationDate(alternative), made < original {
                let name = alternative.lastPathComponent
                _ = reportFileIssue(
                    isJapanese ? "図 \(name) は古い可能性があります" : "Figure \(name) may be out of date")
            }
            return (source, alternative)
        }
        return nil
    }
}
