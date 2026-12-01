import Foundation

extension URL {
    /// The file URL worked out from its path as text, never from the disk: `.` and `..` are resolved, the Data
    /// volume's firmlinked spelling (`/System/Volumes/Data/Users`) is spelled as the folder it stands for (`/Users`),
    /// and `/tmp`, `/var` and `/etc` as the `/private` folders they are. Two spellings of one place then compare
    /// equal. `standardizedFileURL` instead drops `/private` only from a path that exists, and a URL made from a path
    /// without saying whether it is a folder asks the disk.
    public var lexicallyStandardized: URL {
        URL(fileURLWithPath: Self.lexicalPath(path), isDirectory: hasDirectoryPath)
    }

    /// `lexicallyStandardized` for a path as text.
    public static func lexicalPath(_ path: String) -> String {
        var parts: [String] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true).map(String.init) {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        if parts.count >= 3, parts[0] == "System", parts[1] == "Volumes", parts[2] == "Data" {
            parts.removeFirst(3)
        }
        if let first = parts.first, ["tmp", "var", "etc"].contains(first) { parts.insert("private", at: 0) }
        return "/" + parts.joined(separator: "/")
    }
}
