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
    /// What reading and placing all stand-ins of one document may cost, before base64. Past it the figure is left
    /// out and its note says the stand-in is too large.
    static let maximumStandInBytes = 32_000_000
    /// The largest stand-in read, as for other companion files.
    static let maximumStandInFileBytes = 8_000_004

    /// The first stand-in for a PostScript image that the host's confined read returns within the remaining budget
    /// and whose bytes are the kind its name says, as a data URL. The page shows exactly the bytes checked here and
    /// never opens the file itself, which a link changed in between could redirect. Every read is charged, a
    /// rejected one too, and each file is read once. One older than the image may not show its last version, so
    /// the reader hears of it.
    /// Without a stand-in, `failure` says why: none is there, the first one could not be used, or the document's
    /// budget ran out before it, which is what the reader is told to fix.
    func postScriptAlternative(for url: URL) -> PostScriptStandIn {
        var failure = LaTeXPostScriptNote.Failure.missing
        func note(_ next: LaTeXPostScriptNote.Failure) {
            if failure == .missing { failure = next }
        }
        for alternative in EPSAssetResolver.alternatives(for: url) where imageExists(alternative) {
            let name = alternative.lastPathComponent
            if let known = standIns[alternative] {
                guard let known else {
                    note(.unusable(name))
                    continue
                }
                guard known.size <= standInBudget else {
                    note(.overBudget(name))
                    continue
                }
                standInBudget -= known.size
                return .found(source: known.source, url: alternative)
            }
            guard standInBudget > 0 else {
                note(.overBudget(name))
                return .failed(failure)
            }
            let limit = min(standInBudget, Self.maximumStandInFileBytes)
            guard let data = readFileUpTo(alternative, limit) else {
                // A file larger than the budget's remainder spends it, and the remaining images go without. The read
                // does not say why it failed: a folder or a refused file fails alike, so the note says it could not be
                // read, and only a budget known to be spent before a read says the stand-in is too large.
                if limit < Self.maximumStandInFileBytes { standInBudget = 0 }
                note(.unusable(name))
                standIns[alternative] = .some(nil)
                continue
            }
            standInBudget -= data.count
            guard let type = EPSAssetResolver.mediaType(of: data),
                type == EPSAssetResolver.mediaType(forExtension: alternative.pathExtension)
            else {
                standIns[alternative] = .some(nil)
                note(.unusable(name))
                continue
            }
            let source = "data:\(type);base64,\(data.base64EncodedString())"
            standIns[alternative] = (source, data.count)
            if let original = modificationDate(url), let made = modificationDate(alternative), made < original {
                let name = alternative.lastPathComponent
                _ = reportFileIssue(
                    isJapanese ? "図 \(name) は古い可能性があります" : "Figure \(name) may be out of date")
            }
            return .found(source: source, url: alternative)
        }
        return .failed(failure)
    }
}

enum PostScriptStandIn {
    case found(source: String, url: URL)
    case failed(LaTeXPostScriptNote.Failure)
}

/// The note for a PostScript image that is not drawn. It is written in the document's language on the paper, and
/// read back by the print issue list, which tells it in the app's language.
package struct LaTeXPostScriptNote: Equatable, Sendable {
    package enum Failure: Equatable, Sendable {
        /// No stand-in of its name is next to it.
        case missing
        /// The stand-in named could not be read, or its bytes are not the kind its name says.
        case unusable(String)
        /// The stand-in named is past what the document may still read.
        case overBudget(String)
    }

    package var file: String
    package var kind: String
    package var failure: Failure

    package init(file: String, kind: String, failure: Failure) {
        self.file = file
        self.kind = kind
        self.failure = failure
    }

    package func text(japanese: Bool) -> String {
        switch (failure, japanese) {
        case (.missing, false):
            "Image \(file): \(kind) cannot be shown. Put a PDF with the same name in the same folder to show it"
        case (.unusable(let name), false):
            "Image \(file): \(kind) cannot be shown. Its stand-in \(name) could not be read or is not the kind its name says"
        case (.overBudget(let name), false):
            "Image \(file): \(kind) cannot be shown. Its stand-in \(name) is past the size this document may read; make it smaller"
        case (.missing, true):
            "画像 \(file) は \(kind) のため表示できません。同じ名前の PDF を同じフォルダに置くと、それを表示します"
        case (.unusable(let name), true):
            "画像 \(file) は \(kind) のため表示できません。代わりの \(name) は読み込めないか、中身が拡張子と違います"
        case (.overBudget(let name), true):
            "画像 \(file) は \(kind) のため表示できません。代わりの \(name) は、この文書で読み込める図の大きさを超えます。小さくしてください"
        }
    }

    /// The note that `text(japanese:)` wrote, in either language.
    package static func parse(_ text: String) -> Self? {
        for japanese in [false, true] {
            for template in [Failure.missing, .unusable("\u{0}"), .overBudget("\u{0}")] {
                let sample = Self(file: "\u{1}", kind: "\u{2}", failure: template).text(japanese: japanese)
                var pattern = NSRegularExpression.escapedPattern(for: sample)
                for (mark, group) in [("\u{1}", "(.+?)"), ("\u{2}", "(EPS|PS)"), ("\u{0}", "(.+?)")] {
                    pattern = pattern.replacingOccurrences(of: mark, with: group)
                }
                guard let regex = try? NSRegularExpression(pattern: "^" + pattern + "$"),
                    let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
                else { continue }
                func group(_ index: Int) -> String {
                    Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
                }
                let failure: Failure =
                    switch template {
                    case .missing: .missing
                    case .unusable: .unusable(group(3))
                    case .overBudget: .overBudget(group(3))
                    }
                return Self(file: group(1), kind: group(2), failure: failure)
            }
        }
        return nil
    }
}
