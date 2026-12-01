import Foundation

/// One main document of a set: a stable ID and its path relative to the set's source folder.
struct ShowcaseDocument: Codable, Equatable, Sendable {
    var id: String
    var path: String
    /// The folder name of this document inside a run.
    var key: String { safeName(id) }
}

enum SetName: String, Codable, CaseIterable, Sendable {
    case set1, set2, arxiv

    /// Accepts `1`, `2`, `set1`, `set2` and `arxiv`.
    static func parse(_ value: String) throws -> SetName {
        switch value.lowercased() {
        case "1", "set1": return .set1
        case "2", "set2": return .set2
        case "arxiv": return .arxiv
        default: throw ShowcaseError("Unknown set \"\(value)\": use SET=1, SET=2 or SET=arxiv")
        }
    }
}

struct Corpus {
    let set: SetName
    /// The folder the document paths are relative to.
    let source: URL
    let documents: [ShowcaseDocument]

    /// Set 1 and 2 come from `Snapshots/showcase/<set>/00_manifest.csv`; arXiv from `directory`.
    static func load(_ set: SetName, root: URL, directory: URL?) throws -> Corpus {
        switch set {
        case .set1, .set2:
            let source = root.appendingPathComponent("Snapshots/showcase/" + set.rawValue, isDirectory: true)
            let manifest = source.appendingPathComponent("00_manifest.csv")
            let text = try String(contentsOf: manifest, encoding: .utf8)
            return Corpus(set: set, source: source, documents: try manifestDocuments(csv: text))
        case .arxiv:
            guard let directory else { throw ShowcaseError("SET=arxiv needs DIR=<folder with one folder per paper>") }
            return Corpus(set: set, source: directory, documents: try arxivDocuments(directory))
        }
    }
}

/// Parses RFC 4180 CSV (quoted fields, doubled quotes, CRLF or LF, an optional BOM).
func parseCSV(_ text: String) -> [[String]] {
    var rows: [[String]] = []
    var row: [String] = []
    var field = ""
    var quoted = false
    var chars = Array(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
    chars.append("\n")
    var i = 0
    while i < chars.count {
        let c = chars[i]
        if quoted {
            if c == "\"" {
                if i + 1 < chars.count && chars[i + 1] == "\"" {
                    field.append("\"")
                    i += 1
                } else {
                    quoted = false
                }
            } else {
                field.append(c)
            }
        } else if c == "\"" {
            quoted = true
        } else if c == "," {
            row.append(field)
            field = ""
        } else if c == "\n" || c == "\r\n" || c == "\r" {
            row.append(field)
            field = ""
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
            row = []
        } else {
            field.append(c)
        }
        i += 1
    }
    return rows
}

/// The first column is the ID and the second the path; the first row is the header.
func manifestDocuments(csv: String) throws -> [ShowcaseDocument] {
    let rows = parseCSV(csv).dropFirst()
    var seen = Set<String>()
    var documents: [ShowcaseDocument] = []
    for row in rows {
        guard row.count >= 2, !row[0].isEmpty, !row[1].isEmpty else { throw ShowcaseError("Bad manifest row: \(row)") }
        let doc = ShowcaseDocument(id: row[0], path: row[1])
        guard relativePathIsSafe(doc.path), seen.insert(doc.key).inserted else {
            throw ShowcaseError("Bad or duplicate manifest entry: \(doc.id) \(doc.path)")
        }
        documents.append(doc)
    }
    guard !documents.isEmpty else { throw ShowcaseError("The manifest lists no documents") }
    return documents
}

func relativePathIsSafe(_ path: String) -> Bool {
    !path.isEmpty && !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
}

/// The extensions a LaTeX main file may have.
let latexExtensions: Set<String> = ["tex", "ltx", "latex"]

/// True when `relative` names a regular LaTeX source file whose real location, after following every link, is
/// inside the real `folder`. The sources are untrusted: anything else is never handed to the app.
func isLaTeXSource(_ relative: String, in folder: URL) -> Bool {
    guard relativePathIsSafe(relative), latexExtensions.contains((relative as NSString).pathExtension.lowercased())
    else { return false }
    let base = folder.resolvingSymlinksInPath().standardizedFileURL.path + "/"
    let real = folder.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
    guard real.path.hasPrefix(base), latexExtensions.contains(real.pathExtension.lowercased()),
        let values = try? real.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    else { return false }
    return values.isRegularFile == true && values.isSymbolicLink != true
}

/// arXiv: one folder per paper. `manifest.json` in the folder (`{"<id>": {"status": "tex", "main": "<file>"}}`)
/// decides the main file when present; otherwise each folder is searched with `arxivMainFile`. Either way the main
/// file must be a LaTeX source inside its paper folder, and every paper folder must be inside `directory`.
func arxivDocuments(_ directory: URL) throws -> [ShowcaseDocument] {
    var isDirectory: ObjCBool = false
    guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
        throw ShowcaseError("DIR is not a folder: \(directory.path)")
    }
    let root = directory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
    func paperFolder(_ name: String) throws -> URL {
        let folder = directory.appendingPathComponent(name, isDirectory: true)
        guard !name.isEmpty, !name.contains("/"), name != ".", name != "..",
            folder.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root)
        else { throw ShowcaseError("Paper folder outside DIR: \(name)") }
        return folder
    }
    var documents: [ShowcaseDocument] = []
    let manifest = directory.appendingPathComponent("manifest.json")
    if fm.fileExists(atPath: manifest.path) {
        struct Entry: Decodable {
            let status: String?
            let main: String?
        }
        let entries = try JSONDecoder().decode([String: Entry].self, from: Data(contentsOf: manifest))
        for id in entries.keys.sorted() {
            guard let entry = entries[id], entry.status == nil || entry.status == "tex", let main = entry.main else {
                continue
            }
            let name = safeName(id)
            guard isLaTeXSource(main, in: try paperFolder(name)) else {
                throw ShowcaseError("Main file of \(id) is not a LaTeX source inside its folder: \(main)")
            }
            documents.append(ShowcaseDocument(id: id, path: name + "/" + main))
        }
    } else {
        let folders = try fm.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let name = folder.lastPathComponent
            if let main = try arxivMainFile(try paperFolder(name)) {
                documents.append(ShowcaseDocument(id: name, path: name + "/" + main))
            }
        }
    }
    // Run folders are named by safeName(id), so two IDs must not map to the same name.
    var keys = Set<String>()
    for doc in documents where !keys.insert(doc.key).inserted {
        throw ShowcaseError("Two papers share the folder name \(doc.key) in a run")
    }
    return documents
}

/// The main file of a LaTeX source folder: among `.tex`, `.ltx` and `.latex` files inside the folder with an
/// uncommented `\documentclass` (or the LaTeX 2.09 `\documentstyle`), prefer one with `\begin{document}`, then the
/// largest, then the first path. Links are not followed. The files are only read as bytes; nothing is run.
func arxivMainFile(_ folder: URL) throws -> String? {
    guard let walker = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    else { return nil }
    var best: (begin: Bool, size: Int, path: String)?
    let prefix = folder.standardizedFileURL.path + "/"
    for case let url as URL in walker {
        let full = url.standardizedFileURL.path
        guard full.hasPrefix(prefix) else { continue }
        let path = String(full.dropFirst(prefix.count))
        guard isLaTeXSource(path, in: folder) else { continue }
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        guard hasUncommented(text, #"\\document(class|style)"#) else { continue }
        let candidate = (begin: hasUncommented(text, #"\\begin\s*\{document\}"#), size: data.count, path: path)
        if let current = best {
            let better =
                candidate.begin != current.begin
                ? candidate.begin
                : candidate.size != current.size ? candidate.size > current.size : candidate.path < current.path
            if better { best = candidate }
        } else {
            best = candidate
        }
    }
    return best?.path
}

/// True when `pattern` occurs on a line before any `%`.
private func hasUncommented(_ text: String, _ pattern: String) -> Bool {
    guard let regex = try? NSRegularExpression(pattern: "^[^%\\n]*" + pattern, options: [.anchorsMatchLines]) else {
        return false
    }
    return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
}

/// Narrows the documents to the whitespace-separated tokens of `only`: an ID, a path, or a folder prefix of the
/// paths. A token that matches nothing is an error, so a typo does not silently capture nothing.
func select(_ documents: [ShowcaseDocument], only: String) throws -> [ShowcaseDocument] {
    let tokens = only.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !tokens.isEmpty else { return documents }
    func matches(_ doc: ShowcaseDocument, _ token: String) -> Bool {
        let folder = token.hasSuffix("/") ? token : token + "/"
        return doc.id == token || doc.path == token || doc.path.hasPrefix(folder)
    }
    let unknown = tokens.filter { token in !documents.contains { matches($0, token) } }
    guard unknown.isEmpty else { throw ShowcaseError("ONLY matches no document: \(unknown.joined(separator: " "))") }
    return documents.filter { doc in tokens.contains { matches(doc, $0) } }
}
