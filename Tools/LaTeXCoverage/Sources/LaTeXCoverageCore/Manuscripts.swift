import Foundation
import SurimonoFormats

/// One paper of a corpus: the folder it was unpacked into and the file TeX compiles.
public struct Manuscript: Codable, Equatable, Sendable {
    public var id: String
    /// Relative to the corpus folder, and inside it.
    public var folder: String
    /// Relative to `folder`.
    public var main: String
    public var group: String?
    public var year: Int?
    /// Why the main file could not be found. The paper stays in the run, counted as not read.
    public var problem: String?

    public init(
        id: String, folder: String, main: String, group: String? = nil, year: Int? = nil, problem: String? = nil
    ) {
        self.id = id
        self.folder = folder
        self.main = main
        self.group = group
        self.year = year
        self.problem = problem
    }
}

public enum ManuscriptError: Error, Equatable {
    /// The paper's folder is not inside the corpus, so the reader would be allowed to read outside it.
    case outsideCorpus(String)
    /// A manifest named on the command line is not there.
    case missingManifest(String)
    case duplicateID(String)
}

/// The outcome of looking for a paper's main file.
public enum MainFileSearch: Equatable, Sendable {
    case found(String)
    case none
    /// The folder could not be searched within the limits; the reason names the file or the count.
    case failed(String)
}

public enum Manuscripts {
    /// The largest candidate read while looking for a main file, as the app reads companion files.
    public static let maximumBytes = 8_000_004
    public static let maximumManifest = 16_000_000
    /// Files looked at in one paper's folder.
    public static let maximumEntries = 20_000

    /// The papers of a corpus. A manifest fixes them: the one named, which must exist, or `<corpus>/manifest.json`:
    /// either the coverage tool's own (an array of `Manuscript`) or one keyed by paper id with `main`, `group`,
    /// `year` and `status` (papers whose status is not `tex` are left out), each in `<corpus>/src/<id>` or
    /// `<corpus>/<id>`. Without one, a corpus folder with a main file of its own is one paper; otherwise each
    /// subfolder holding a main file is a paper. Every paper's folder must be inside the corpus.
    public static func list(corpus: URL, manifest: URL?, maximumBytes: Int = maximumBytes) throws -> [Manuscript] {
        if let manifest, !FileManager.default.fileExists(atPath: manifest.path) {
            throw ManuscriptError.missingManifest(manifest.path)
        }
        let papers: [Manuscript]
        let found = corpus.appending(path: "manifest.json")
        if let manifest {
            // Named by the developer, so it may live anywhere; it must still be a regular file of a sane size.
            papers = try read(
                manifest: try ConfinedFile.read(manifest, within: "/", maximumSize: maximumManifest), corpus: corpus)
        } else if FileManager.default.fileExists(atPath: found.path) {
            // Found in the corpus: read only if what opens lies inside it.
            let root = try ConfinedFile.canonicalPath(corpus)
            papers = try read(
                manifest: try ConfinedFile.read(found, within: root, maximumSize: maximumManifest), corpus: corpus)
        } else {
            papers = discover(corpus: corpus, maximumBytes: maximumBytes)
        }
        var ids = Set<String>()
        for paper in papers {
            guard ids.insert(paper.id).inserted else { throw ManuscriptError.duplicateID(paper.id) }
            _ = try root(of: paper, corpus: corpus)
        }
        return papers
    }

    /// The real path of the paper's folder, which the reader may read under. It must be the corpus itself or a
    /// folder inside it, after following links: a manifest cannot move the allowed place elsewhere.
    public static func root(of paper: Manuscript, corpus: URL) throws -> String {
        guard let base = try? ConfinedFile.canonicalPath(corpus),
            let folder = try? ConfinedFile.canonicalPath(corpus.appending(path: paper.folder)),
            folder == base || folder.hasPrefix(base.hasSuffix("/") ? base : base + "/")
        else { throw ManuscriptError.outsideCorpus(paper.id) }
        return folder
    }

    static func read(manifest data: Data, corpus: URL) throws -> [Manuscript] {
        if let list = try? JSONDecoder().decode([Manuscript].self, from: data) { return list }
        struct Entry: Decodable {
            var main: String?
            var group: String?
            var year: Int?
            var status: String?
        }
        let entries = try JSONDecoder().decode([String: Entry].self, from: data)
        let source = corpus.appending(path: "src")
        let nested = FileManager.default.fileExists(atPath: source.path)
        return entries.compactMap { id, entry in
            guard entry.status == nil || entry.status == "tex", let main = entry.main else { return nil }
            let folder = id.replacingOccurrences(of: "/", with: "_")
            return Manuscript(
                id: id, folder: nested ? "src/" + folder : folder, main: main, group: entry.group, year: entry.year)
        }.sorted { ($0.group ?? "", $0.year ?? 0, $0.id) < ($1.group ?? "", $1.year ?? 0, $1.id) }
    }

    static func discover(corpus: URL, maximumBytes: Int) -> [Manuscript] {
        func paper(_ folder: String, id: String, at url: URL) -> Manuscript? {
            switch mainFile(in: url, maximumBytes: maximumBytes) {
            case .found(let main): Manuscript(id: id, folder: folder, main: main)
            case .none: nil
            case .failed(let reason): Manuscript(id: id, folder: folder, main: "", problem: reason)
            }
        }
        // A folder that has a main file of its own is a paper whose subfolders hold its figures and chapters. One
        // whose own candidate cannot be read within the limits is still that paper, not a corpus of its figures.
        switch mainFile(in: corpus, maximumBytes: maximumBytes, topLevelOnly: true) {
        case .found, .failed: return [paper(".", id: corpus.lastPathComponent, at: corpus)].compactMap { $0 }
        case .none: break
        }
        let folders =
            ((try? FileManager.default.contentsOfDirectory(
                at: corpus, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return folders.compactMap { paper($0.lastPathComponent, id: $0.lastPathComponent, at: $0) }
    }

    private static func isSource(_ name: String) -> Bool {
        ["tex", "ltx", "latex"].contains((name as NSString).pathExtension.lowercased())
    }

    /// A companion file the reader asks for, as the app reads it: confined to the paper's folder and refused, before
    /// it is read, past the smaller of the reader's own limit and the host's.
    public static func companion(_ url: URL, root: String, limit: Int = maximumBytes) -> Data? {
        try? ConfinedFile.read(url, within: root, maximumSize: max(0, min(limit, maximumBytes)))
    }

    /// A regular file under the root, read through the descriptor that was checked; nil past `maximumBytes`.
    private static func text(_ url: URL, _ root: String, _ maximumBytes: Int) -> String? {
        (try? ConfinedFile.read(url, within: root, maximumSize: maximumBytes)).map {
            // As the worker decodes the main file, so that CRLF lines and other encodings split the same way.
            TextDecoding.decode($0).text
        }
    }

    /// The file TeX would be run on: one with `\documentclass` on an uncommented line. A full document is preferred
    /// to a standalone figure, one that begins the document to one that does not, a shallower one to a deeper one,
    /// then the larger, then the first path. A file that only inputs another (an arXiv entry point) has no class,
    /// so the file it inputs is chosen, as the reader opens it. Every candidate is read under the folder's real path
    /// and up to `maximumBytes`; a larger candidate, or a folder with more than `maximumEntries` entries, fails the
    /// search rather than being passed over.
    public static func mainFile(in folder: URL, maximumBytes: Int = maximumBytes, topLevelOnly: Bool = false)
        -> MainFileSearch
    {
        guard let root = try? ConfinedFile.canonicalPath(folder),
            let walker = FileManager.default.enumerator(
                at: URL(fileURLWithPath: root, isDirectory: true),
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: topLevelOnly ? [.skipsHiddenFiles, .skipsSubdirectoryDescendants] : [.skipsHiddenFiles])
        else { return .none }
        typealias Rank = (full: Bool, begins: Bool, depth: Int, size: Int, path: String)
        var best: Rank?
        var entries = 0
        for case let url as URL in walker {
            entries += 1
            guard entries <= maximumEntries else { return .failed("more than \(maximumEntries) files") }
            guard isSource(url.lastPathComponent),
                (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            else { continue }
            // Not standardized: that would spell /private/var as /var, outside the real root.
            let path = url.path
            guard path.hasPrefix(root + "/") else { continue }
            let relative = String(path.dropFirst(root.count + 1))
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumBytes {
                return .failed("\(relative) is larger than \(maximumBytes) bytes")
            }
            guard let text = text(url, root, maximumBytes) else {
                return .failed("\(relative) could not be read within \(maximumBytes) bytes")
            }
            guard hasUncommented(#"\documentclass"#, in: text) else { continue }
            let candidate: Rank = (
                text.range(of: #"\\documentclass\s*(\[[^\]]*\])?\s*\{standalone\}"#, options: .regularExpression)
                    == nil,
                hasUncommented(#"\begin{document}"#, in: text),
                relative.split(separator: "/").count, text.utf8.count, relative
            )
            if let current = best {
                let better =
                    candidate.full != current.full
                    ? candidate.full
                    : candidate.begins != current.begins
                        ? candidate.begins
                        : candidate.depth != current.depth
                            ? candidate.depth < current.depth
                            : candidate.size != current.size
                                ? candidate.size > current.size : candidate.path < current.path
                if !better { continue }
            }
            best = candidate
        }
        return best.map { .found($0.path) } ?? .none
    }

    static func hasUncommented(_ command: String, in text: String) -> Bool {
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let range = line.range(of: command) else { continue }
            var escaped = false
            var commented = false
            for character in line[..<range.lowerBound] {
                if character == "%" && !escaped { commented = true }
                escaped = character == "\\" && !escaped
            }
            if !commented { return true }
        }
        return false
    }
}
