import Foundation
import SurimonoFormats

/// The Markdown includes that were not read, for the issues listed before printing. The page keeps such a line as the
/// author wrote it; only the list says which file it was and why. Org's `#+SETUPFILE` and `#+INCLUDE` come from the
/// Org reader itself (`OrgConverter.unreadDirectiveIssuePrefix`), which knows which lines it read as directives.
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
        var found: [(String, PrintIssue.ReferenceFailure)] = []
        // Judged as the binder judges it: what is really outside the folder is never read, allowed or not.
        for (path, url, place) in includes.places(parent: document, exists: exists) {
            switch place {
            case .parent: continue
            case .outside: found.append((path, .outsideFolder))
            case .missing: found.append((path, permits(url) ? .missing : .folderAccess))
            case .inside: if !permits(url) { found.append((path, .folderAccess)) }
            }
        }
        return found + includes.refused.map { ($0, .outsideFolder) }
    }
}
