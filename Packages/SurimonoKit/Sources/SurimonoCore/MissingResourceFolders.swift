import Foundation
import SurimonoFormats

/// A folder the reader could allow so that files the document could not read may be read: one row of the list.
public struct MissingResourceFolder: Equatable, Sendable, Identifiable {
    /// The folder to allow, with its subfolders.
    public let folder: URL
    /// The files it would cover, where they are expected.
    public let files: [URL]

    public var id: String { folder.path }

    public init(folder: URL, files: [URL]) {
        self.folder = folder
        self.files = files
    }
}

/// The folders to offer for what the last layout could not read. Each file is placed where it is expected, from the
/// document's own words only: nothing outside the folders the document may read is looked at. Files whose folders
/// share an ancestor are offered as that ancestor, the deepest one, unless it would be the home folder, a volume or
/// broader, or a folder the document may already read.
public enum MissingResourceFolders {
    /// - Parameters:
    ///   - permitted: the folders the reader allowed for this document, beside the document's own folder.
    ///   - searchesUpward: whether the reader also looks for a missing image in the folders above the document's
    ///     that the reader allowed (LaTeX, `LaTeXFileLookup.upwardCandidates`). Only then can a folder help an image
    ///     that is not where the document names it.
    ///   - home: the reader's home folder, never offered.
    public static func rows(
        in issues: [PrintIssue], documentURL: URL, permitted: [URL], searchesUpward: Bool,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [MissingResourceFolder] {
        let documentFolder = documentURL.deletingLastPathComponent().lexicallyStandardized
        let roots = ([documentFolder] + permitted).map(\.lexicallyStandardized)
        let home = home.lexicallyStandardized
        // The broadest folder the document may read that holds it: a missing image is looked for above that next.
        let readable =
            roots.filter { contains(documentFolder, in: $0) }
            .min { $0.pathComponents.count < $1.pathComponents.count } ?? documentFolder
        var places: [URL] = []
        for issue in issues {
            let place: URL?
            if let outside = issue.outsideURL {
                place = outside.lexicallyStandardized
            } else if let file = issue.resourceURL?.lexicallyStandardized {
                switch issue.kind == .image ? issue.imageFailure : imageFailure(issue.referenceFailure) {
                case .folderAccess?: place = file
                case .missing? where searchesUpward:
                    place = relative(file, to: documentFolder).map {
                        readable.deletingLastPathComponent().appending(path: $0).lexicallyStandardized
                    }
                default: place = nil
                }
            } else {
                place = nil
            }
            guard let place, !places.contains(place), !roots.contains(where: { contains(place, in: $0) }),
                !isTooBroad(place.deletingLastPathComponent(), home: home)
            else { continue }
            places.append(place)
        }
        var groups: [(folder: URL, files: [URL])] = []
        for place in places {
            let folder = place.deletingLastPathComponent()
            if let index = groups.firstIndex(where: { $0.folder == folder }) {
                groups[index].files.append(place)
            } else {
                groups.append((folder, [place]))
            }
        }
        // Join the two groups with the deepest shared folder, again and again, while one may be offered.
        while groups.count > 1 {
            var best: (left: Int, right: Int, folder: URL)?
            for left in groups.indices {
                for right in groups.indices where right > left {
                    let shared = commonAncestor(groups[left].folder, groups[right].folder)
                    guard !isTooBroad(shared, home: home), !roots.contains(where: { contains(shared, in: $0) })
                    else { continue }
                    if best.map({ shared.pathComponents.count > $0.folder.pathComponents.count }) ?? true {
                        best = (left, right, shared)
                    }
                }
            }
            guard let best else { break }
            groups[best.left] = (best.folder, groups[best.left].files + groups[best.right].files)
            groups.remove(at: best.right)
        }
        return groups.map { MissingResourceFolder(folder: $0.folder, files: $0.files) }
    }

    /// Whether `url` is `folder` or inside it, by path alone.
    static func contains(_ url: URL, in folder: URL) -> Bool {
        let parts = url.lexicallyStandardized.pathComponents
        let root = folder.lexicallyStandardized.pathComponents
        return parts.count >= root.count && Array(parts.prefix(root.count)) == root
    }

    static func commonAncestor(_ left: URL, _ right: URL) -> URL {
        let shared = zip(left.pathComponents, right.pathComponents).prefix { $0 == $1 }.map(\.0)
        return URL(fileURLWithPath: NSString.path(withComponents: shared.isEmpty ? ["/"] : shared), isDirectory: true)
    }

    /// The root and the folders right under it, a volume, the home folder and every folder that holds it, which no
    /// list offers.
    static func isTooBroad(_ folder: URL, home: URL) -> Bool {
        let parts = folder.lexicallyStandardized.pathComponents
        if parts.count <= 2 { return true }
        if parts.count == 3, parts[1] == "Volumes" { return true }
        return contains(home, in: folder)
    }

    /// A reader's note about an image it could not read says why as a reference does.
    private static func imageFailure(_ failure: PrintIssue.ReferenceFailure?) -> PrintIssue.ImageFailure? {
        switch failure {
        case .folderAccess?: .folderAccess
        case .missing?: .missing
        default: nil
        }
    }

    private static func relative(_ url: URL, to folder: URL) -> String? {
        guard contains(url, in: folder) else { return nil }
        let parts = url.pathComponents.dropFirst(folder.pathComponents.count)
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }
}
