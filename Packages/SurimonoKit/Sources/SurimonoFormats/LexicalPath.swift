import Foundation

extension URL {
    /// The file URL with `.` and `..` worked out from the path alone. `standardizedFileURL` also drops `/private`
    /// from a path that exists, so an existing folder and a missing file inside it would not compare.
    public var lexicallyStandardized: URL {
        var parts: [String] = []
        for part in pathComponents {
            switch part {
            case ".": continue
            case "..": if parts.count > 1 { parts.removeLast() }
            default: parts.append(part)
            }
        }
        return URL(fileURLWithPath: NSString.path(withComponents: parts.isEmpty ? ["/"] : parts))
    }
}
