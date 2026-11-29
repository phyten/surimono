import Foundation

/// The files a layout could not read for want of a folder the reader can allow, as the notice about them names them.
public enum FolderAccessFiles {
    /// The name of the one file the issues refused, when they certainly refused one file only: the same file named
    /// twice in one document is one file, but in a binder two children may name the same file each, so a binder's
    /// issues name a file only when there is one of them. An image refused inside the sandbox names no file, so any
    /// such issue leaves the count unknown.
    public static func single(in issues: [PrintIssue], isBinder: Bool) -> String? {
        if issues.contains(where: { $0.imageFailure == .folderAccess && $0.outsideURL == nil }) { return nil }
        let refused = issues.filter { $0.outsideURL != nil || $0.outsideFile != nil }
        guard let first = refused.first else { return nil }
        if isBinder {
            guard refused.count == 1 else { return nil }
        } else {
            let files = Set(refused.map { $0.outsideURL?.standardizedFileURL.path ?? $0.outsideFile ?? "" })
            guard files.count == 1 else { return nil }
        }
        let name = first.outsideURL?.lastPathComponent ?? first.outsideFile.map { ($0 as NSString).lastPathComponent }
        guard let name, !name.isEmpty else { return nil }
        return shortened(name)
    }

    /// The most characters of a name the notice shows; a longer one loses its middle, so that its start and its
    /// extension stay.
    static let longestName = 40

    static func shortened(_ name: String) -> String {
        guard name.count > longestName else { return name }
        let kept = longestName - 1
        let tail = kept / 2
        return String(name.prefix(kept - tail)) + "…" + String(name.suffix(tail))
    }
}
