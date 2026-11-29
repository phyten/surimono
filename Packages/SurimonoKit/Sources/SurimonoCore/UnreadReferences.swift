import Foundation
import SurimonoFormats

/// The files a document names to be read with it that were not read, for the issues listed before printing. The page
/// itself keeps such a line as the author wrote it; only the list says which file it was and why.
public enum UnreadReferences {
    /// - Parameters:
    ///   - document: Where the document is; a document without a place names nothing that could be looked for.
    ///   - exists: Whether a file is there.
    ///   - permits: Whether the file may be read now; false for a folder that has not been allowed yet.
    public static func issues(
        format: DocumentFormat, text: String, document: URL?, exists: (URL) -> Bool, permits: (URL) -> Bool
    ) -> [PrintIssue] {
        guard let document else { return [] }
        let found: [(String, PrintIssue.ReferenceFailure)]
        switch format {
        case .markdown: found = markdown(text, document: document, exists: exists, permits: permits)
        case .org: found = orgDirectives(in: text).map { ($0, .unsupported) }
        default: return []
        }
        return found.enumerated().map { index, item in
            var issue = PrintIssue(id: "reference-\(index)", kind: .unreadReference, detail: item.0)
            issue.referenceFailure = item.1
            return issue
        }
    }

    private static func markdown(
        _ text: String, document: URL, exists: (URL) -> Bool, permits: (URL) -> Bool
    ) -> [(String, PrintIssue.ReferenceFailure)] {
        // A table of contents names its documents by links, which are read as links, not as files that went unread.
        guard let includes = MarkdownIncludes(markdown: text), includes.preface != nil else { return [] }
        let folder = document.standardizedFileURL.deletingLastPathComponent()
        var found: [(String, PrintIssue.ReferenceFailure)] = []
        for path in includes.paths {
            let url = folder.appending(path: path).standardizedFileURL
            if url == document.standardizedFileURL { continue }
            if !permits(url) {
                found.append((path, .folderAccess))
            } else if !exists(url) {
                found.append((path, .missing))
            }
        }
        return found + includes.refused.map { ($0, .outsideFolder) }
    }

    /// The files named by `#+SETUPFILE` and `#+INCLUDE`, outside blocks, in the order written and without repeats.
    static func orgDirectives(in text: String) -> [String] {
        var names: [String] = []
        var inBlock = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let body = line.drop { $0 == " " || $0 == "\t" }
            let lower = body.lowercased()
            if inBlock {
                if lower.hasPrefix("#+end_") { inBlock = false }
                continue
            }
            if lower.hasPrefix("#+begin_") {
                inBlock = true
                continue
            }
            guard let keyword = ["#+setupfile:", "#+include:"].first(where: lower.hasPrefix) else { continue }
            let value = body.dropFirst(keyword.count).trimmingCharacters(in: .whitespaces)
            let name: String
            if value.hasPrefix("\""), let close = value.dropFirst().firstIndex(of: "\"") {
                name = String(value[value.index(after: value.startIndex)..<close])
            } else {
                name = String(value.prefix { !$0.isWhitespace })
            }
            if !name.isEmpty, !names.contains(name) { names.append(name) }
        }
        return names
    }
}
