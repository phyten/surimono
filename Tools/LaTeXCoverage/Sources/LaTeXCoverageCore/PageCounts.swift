import Foundation

/// What the converted page shows instead of content: frames, formulas left as source, images that will not appear.
public struct PageCounts: Codable, Equatable, Sendable {
    public var frames = 0
    public var pictureFrames = 0
    /// The reason each picture fell back to a frame or an external image, as the page carries it.
    public var pictureReasons: [String] = []
    public var picturesDrawn = 0
    public var formulasAsSource = 0
    public var imagesMissing = 0
    public var imagesEPS = 0
    public var citationsMissing = 0
    /// The manuscript writes a title and the page has none. Nil in runs made before it was counted.
    public var titleMissing: Bool?
    /// Tables the main file writes beyond those on the page. Nil in runs made before it was counted.
    public var tablesMissing: Int?
    public var beamerUnreadableFrames = 0
    public var beamerTheme = false

    public init() {}

    /// Counts in the fragment's body. Images are resolved against the main file's folder; one outside the paper's
    /// folder, or not there, is missing.
    public init(html body: String, mainFolder: URL, paperFolder: URL) {
        frames = Self.count(#"class="latex-unsupported""#, in: body)
        pictureFrames = Self.count("data-latex-picture", in: body)
        picturesDrawn = Self.count(#"class="tikz-block""#, in: body)
        formulasAsSource = Self.count(#"class="math-error""#, in: body)
        citationsMissing = Self.count(#"class="latex-missing""#, in: body)
        // A drawn picture keeps its fallback frame inside the block in case the page cannot lay it out. The
        // reader meets that frame only when drawing fails, which a count of the source cannot see; it is not a note.
        var drawn = Self.matches(
            #"class="tikz-block" data-scene="[^"]*"><span class="latex-unsupported" data-latex-picture data-issue="([^"]*)""#,
            in: body
        ).map(Self.unescape)
        pictureReasons = Self.matches(#"data-latex-picture data-issue="([^"]*)""#, in: body).map(Self.unescape)
            .filter { reason in
                guard let index = drawn.firstIndex(of: reason) else { return true }
                drawn.remove(at: index)
                return false
            }
        let root = paperFolder.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        for source in Self.matches(#"<img[^>]*\ssrc="([^"]*)""#, in: body).map(Self.unescape) {
            if source.hasPrefix("data:") { continue }
            if let scheme = URLComponents(string: source)?.scheme, scheme != "file" {
                imagesMissing += 1
                continue
            }
            // `path` is already decoded; decoding again would turn a literal `%20` in a name into a space.
            let path = URLComponents(string: source)?.path ?? source
            let url = (path.hasPrefix("/") ? URL(fileURLWithPath: path) : mainFolder.appending(path: path))
                .standardizedFileURL.resolvingSymlinksInPath()
            var isDirectory: ObjCBool = false
            guard url.path.hasPrefix(root), FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                !isDirectory.boolValue
            else {
                imagesMissing += 1
                continue
            }
            if ["eps", "ps"].contains(url.pathExtension.lowercased()) { imagesEPS += 1 }
        }
    }

    /// Whether a title the main file writes is missing from the page, and how many of its tables are. Only the
    /// main file is searched, without its comments and verbatim environments, so this is a lower bound: a table from an
    /// input file or a macro is on the page but not in the count of the source, and can hide a missing one.
    public static func missingContent(source: String, body: String) -> (title: Bool, tables: Int) {
        let lines = withoutCommentsAndVerbatim(source)
        let writesTitle =
            lines.range(of: #"\\(title|icmltitle)\s*[\[{]"#, options: .regularExpression) != nil
        let titled = body.contains("latex-front-title")
        let written = matches(
            #"\\begin\{(tabular\*?|tabularx|tabulary|longtable|supertabular|xltabular|deluxetable\*?)\}()"#,
            in: lines
        ).count
        let shown = count("<table", in: body)
        return (writesTitle && !titled, max(0, written - shown))
    }

    /// The source with each unescaped `%` to the end of its line removed, and the contents of verbatim
    /// environments, where `\\begin{tabular}` is text.
    static func withoutCommentsAndVerbatim(_ source: String) -> String {
        var text = ""
        var escaped = false
        var inComment = false
        for character in source {
            if inComment {
                if character.isNewline {
                    inComment = false
                    text.append(character)
                }
                continue
            }
            if character == "%" && !escaped {
                inComment = true
                continue
            }
            escaped = character == "\\" && !escaped
            text.append(character)
        }
        return text.replacingOccurrences(
            of: #"(?s)\\begin\{(verbatim\*?|Verbatim|lstlisting|minted|comment|alltt)\}.*?\\end\{\1\}"#, with: "",
            options: [.regularExpression])
    }

    /// A picture's reason without file names and numbers, so that the same cause groups together.
    public static func reasonKey(_ reason: String) -> String {
        let parts = reason.components(separatedBy: " — ")
        let head = parts.count > 1 ? parts[1] : parts[0]
        let generic = head.replacingOccurrences(of: #"\d+(\.\d+)?"#, with: "N", options: .regularExpression)
        return String(generic.prefix(80))
    }

    static func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        let string = text as NSString
        return expression.matches(in: text, range: NSRange(location: 0, length: string.length)).map {
            string.substring(with: $0.range(at: 1))
        }
    }

    static func unescape(_ html: String) -> String {
        html.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
