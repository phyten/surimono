import Foundation

extension URL {
    /// One spelling of the place this file URL names, worked out from its path as text and never from the disk, for
    /// comparing places: the known aliases come first (`/tmp`, `/var` and `/etc` are the `/private` folders, and a
    /// firmlinked folder on the Data volume, `/System/Volumes/Data/Users`, is `/Users`; see `FirmlinkedPaths`), then
    /// `.` and `..`, so `/tmp/..` is `/private` as on disk. Read files through the URL as written, not through this
    /// one. `standardizedFileURL` instead drops `/private` only from a path that exists, and a URL made from a path
    /// without saying whether it is a folder asks the disk.
    public var lexicallyStandardized: URL {
        URL(fileURLWithPath: Self.lexicalPath(path), isDirectory: hasDirectoryPath)
    }

    /// `lexicallyStandardized` for a path as text.
    public static func lexicalPath(_ path: String) -> String {
        var raw = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        raw = FirmlinkedPaths.systemParts(raw)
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

/// The folders the system volume shows from the Data volume (firmlinks): `/Users` is
/// `/System/Volumes/Data/Users`. Only these are one place under two names; `/System/Volumes/Data/usr` is not `/usr`.
public enum FirmlinkedPaths {
    /// The firmlinked folders, each as path components: from `/usr/share/firmlinks` when it can be read, else the ones
    /// macOS has had since 10.15.
    static let folders: [[String]] = {
        let fallback = [
            "/Applications", "/Library", "/Users", "/Volumes", "/cores", "/opt", "/private", "/usr/local", "/pkg",
            "/AppleInternal",
        ]
        let listed = (try? String(contentsOfFile: "/usr/share/firmlinks", encoding: .utf8))?
            .split(whereSeparator: \.isNewline)
            .compactMap { $0.split(separator: "\t").first.map(String.init) }
            .filter { $0.hasPrefix("/") }
        return ((listed?.isEmpty == false ? listed : nil) ?? fallback).map {
            $0.split(separator: "/").map(String.init)
        }
    }()

    /// The parts of a path with the Data volume's spelling of a firmlinked folder replaced by the folder's own:
    /// `System/Volumes/Data/Users/x` becomes `Users/x`. Any other path stays as it is.
    static func systemParts(_ parts: [String]) -> [String] {
        guard parts.count > 3, parts[0] == "System", parts[1] == "Volumes", parts[2] == "Data" else { return parts }
        let rest = Array(parts.dropFirst(3))
        guard folders.contains(where: { rest.count >= $0.count && Array(rest.prefix($0.count)) == $0 }) else {
            return parts
        }
        return rest
    }

    /// A path in the one spelling the system's aliases share, for comparing a folder with what was opened inside it:
    /// a firmlinked folder as the system volume spells it, and `/tmp`, `/var` and `/etc` as the `/private` folders
    /// their links lead to. `realpath`, `F_GETPATH` and a path as written can each give another of these spellings.
    public static func comparable(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var mapped = systemParts(parts)
        if let first = mapped.first, ["tmp", "var", "etc"].contains(first) { mapped.insert("private", at: 0) }
        return mapped == parts ? path : "/" + mapped.joined(separator: "/")
    }

    /// Whether the real path `path` lies inside the real path `root`, both compared in one spelling.
    public static func path(_ path: String, isInside root: String) -> Bool {
        let path = comparable(path)
        let root = comparable(root)
        return path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }
}
