import Foundation

/// UTF-16 ranges, as used by the PDF reader. A digit or combining mark adjacent to a name is not a token boundary.
public enum CodeIdentifierMatches {
    private static let token = try! NSRegularExpression(
        pattern: #"(?<!\p{XID_Continue})[\p{XID_Start}_]\p{XID_Continue}*(?!\p{XID_Continue})"#)
    private static let maximumTokenLength = 512

    public static func selectedToken(in source: String, range: NSRange) -> String? {
        let length = source.utf16.count
        guard (1...maximumTokenLength).contains(range.length),
            range.location >= 0, range.location <= length - range.length,
            let span = Range(range, in: source),
            token.firstMatch(in: source, options: [.withTransparentBounds], range: range)?.range == range
        else { return nil }
        return String(source[span])
    }

    public static func ranges(of word: String, in source: String, limit: Int = 256) -> [NSRange] {
        guard limit > 0,
            selectedToken(in: word, range: NSRange(location: 0, length: word.utf16.count)) != nil
        else { return [] }
        let all = NSRange(location: 0, length: source.utf16.count)
        var result: [NSRange] = []
        token.enumerateMatches(in: source, range: all) { match, _, stop in
            guard let match, match.range.length == word.utf16.count, let range = Range(match.range, in: source),
                source[range].utf8.elementsEqual(word.utf8)
            else { return }
            result.append(match.range)
            if result.count >= limit { stop.pointee = true }
        }
        return result
    }
}
