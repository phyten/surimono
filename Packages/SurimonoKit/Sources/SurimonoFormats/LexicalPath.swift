import Foundation

extension URL {
    /// One spelling of the place this file URL names, worked out from its path as text and never from the disk, for
    /// comparing places: the known aliases come first (`/tmp`, `/var` and `/etc` are the `/private` folders, and the
    /// Data volume's `/System/Volumes/Data/Users` is `/Users`), then `.` and `..`, so `/tmp/..` is `/private` as on
    /// disk. Read files through the URL as written, not through this one. `standardizedFileURL` instead drops
    /// `/private` only from a path that exists, and a URL made from a path without saying whether it is a folder
    /// asks the disk.
    public var lexicallyStandardized: URL {
        URL(fileURLWithPath: Self.lexicalPath(path), isDirectory: hasDirectoryPath)
    }

    /// `lexicallyStandardized` for a path as text.
    public static func lexicalPath(_ path: String) -> String {
        var raw = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if raw.count >= 3, raw[0] == "System", raw[1] == "Volumes", raw[2] == "Data" { raw.removeFirst(3) }
        if let first = raw.first, ["tmp", "var", "etc"].contains(first) { raw.insert("private", at: 0) }
        var parts: [String] = []
        for part in raw {
            switch part {
            case ".": continue
            case "..": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }
}
