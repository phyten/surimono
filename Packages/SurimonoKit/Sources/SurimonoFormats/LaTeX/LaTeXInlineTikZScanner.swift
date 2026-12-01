/// Detects the short-form TikZ input boundary. The surrounding reader’s cursor stays unchanged.
struct LaTeXInlineTikZScanner {
    private let characterAt: (Int) -> Character?
    // Remaining UTF-8 bytes for this short form; a rejected next character can make it negative.
    private(set) var budget: Int
    private(set) var index = 0
    // True when only whitespace has been read on the current source line.
    private var lineIsBlank = false

    init(budget: Int, characterAt: @escaping (Int) -> Character?) {
        self.budget = budget
        self.characterAt = characterAt
    }

    private func peek(_ offset: Int = 0) -> Character? { characterAt(index + offset) }

    mutating func commands() -> String? {
        guard budget > 0, let options = inlineTikZOptions(), inlineTikZSpace() else { return nil }
        if peek() == "{" {
            index += 1
            return inlineTikZGroup().map { options + Self.closingFinalPath($0) }
        }
        return inlineTikZCommand().map { options + $0 }
    }

    /// Takes the next character into the scan, or nil when the budget is spent.
    private mutating func inlineTikZTake() -> Character? {
        guard let character = peek() else { return nil }
        budget -= character.utf8.count
        guard budget >= 0 else { return nil }
        index += 1
        return character
    }

    /// A comment from its percent sign through the endline it consumes, as TeX drops it.
    private mutating func inlineTikZComment() -> String? {
        var text = ""
        while let character = inlineTikZTake() {
            text.append(character)
            if character == "\n" {
                // The next source line starts afresh; the comment line itself never counts as blank.
                lineIsBlank = true
                return text
            }
        }
        return peek() == nil && budget >= 0 ? text : nil
    }

    /// A backslash and the character after it. TikZ source is not scanned for opaque arguments: `\path` is a
    /// TikZ command here, not hyperref's, and looking ahead for a closing brace would escape the budget.
    private mutating func inlineTikZEscape() -> String? {
        guard let backslash = inlineTikZTake() else { return nil }
        guard peek() != nil else { return String(backslash) }
        guard let next = inlineTikZTake() else { return nil }
        return String([backslash, next])
    }

    /// Records an endline; false at a blank line, which TeX turns into a paragraph break.
    private mutating func inlineTikZEndline() -> Bool {
        if lineIsBlank { return false }
        lineIsBlank = true
        return true
    }

    /// Spaces and comments between the parts; false at a blank line or the end of the budget.
    private mutating func inlineTikZSpace() -> Bool {
        while let character = peek() {
            switch character {
            case " ", "\t":
                guard inlineTikZTake() != nil else { return false }
            case "\n":
                guard inlineTikZTake() != nil, inlineTikZEndline() else { return false }
            case "%":
                guard inlineTikZComment() != nil else { return false }
            default:
                return true
            }
        }
        return true
    }

    /// The bracketed options with their brackets, an empty string without them, or nil when they do not close.
    private mutating func inlineTikZOptions() -> String? {
        guard inlineTikZSpace() else { return nil }
        guard peek() == "[" else { return "" }
        _ = inlineTikZTake()
        var text = "["
        var depth = 0
        while let character = peek() {
            if character == "%" {
                // A bracket inside the comment does not close the options. The comment stays in the text: the
                // picture reader drops it together with the next line's indentation, as TeX does.
                guard let comment = inlineTikZComment() else { return nil }
                text += comment
                continue
            }
            if character != " " && character != "\t" && character != "\n" { lineIsBlank = false }
            if character == "\\" {
                guard let escape = inlineTikZEscape() else { return nil }
                text += escape
                continue
            }
            guard inlineTikZTake() != nil else { return nil }
            switch character {
            case "\n":
                guard inlineTikZEndline() else { return nil }
            case "{": depth += 1
            case "}":
                guard depth > 0 else { return nil }
                depth -= 1
            case "]" where depth == 0:
                return text + "]"
            default: break
            }
            text.append(character)
        }
        return nil
    }

    /// The braced commands without the outer braces, or nil when the group does not close. Blank lines are
    /// allowed here: the braced form is not a macro argument.
    private mutating func inlineTikZGroup() -> String? {
        var depth = 1
        var text = ""
        while let character = peek() {
            if character == "%" || character == "\\" {
                let taken = character == "%" ? inlineTikZComment() : inlineTikZEscape()
                guard let taken else { return nil }
                text += taken
                continue
            }
            guard inlineTikZTake() != nil else { return nil }
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 { return text }
            }
            text.append(character)
        }
        return nil
    }

    /// Commands TikZ reads with its path parser, which ends at the path's own semicolon.
    private static let tikzPathCommands: Set<String> = [
        "draw", "pattern", "fill", "filldraw", "shade", "shadedraw", "clip", "graph", "useasboundingbox", "node",
        "coordinate", "matrix", "datavisualization", "path", "pic",
    ]

    /// The unbraced command through its semicolon, or nil when a blank line, a stray closing brace or the budget
    /// comes first.
    private mutating func inlineTikZCommand() -> String? {
        var name = ""
        if peek() == "\\" {
            // The longest path command has 17 letters; a longer name is no path command, so stop there.
            var offset = 1
            while offset <= 18, let letter = peek(offset), letter.isLetter {
                name.append(letter)
                offset += 1
            }
        }
        // A path's coordinates, node names and options may hold a semicolon; a plain macro argument may not.
        let isPath = Self.tikzPathCommands.contains(name)
        var braces = 0
        // Open parentheses and brackets of the path. TikZ reads a name or coordinate to its `)` and options to
        // their `]`, so inside one the other kind does not count; parentheses nest for calc coordinates.
        var open: [Character] = []
        var text = ""
        while let character = peek() {
            if character == "%" {
                guard let comment = inlineTikZComment() else { return nil }
                text += comment
                continue
            }
            if character != " " && character != "\t" && character != "\n" { lineIsBlank = false }
            if character == "\\" {
                guard let escape = inlineTikZEscape() else { return nil }
                text += escape
                continue
            }
            guard inlineTikZTake() != nil else { return nil }
            let outside = isPath && braces == 0
            switch character {
            case "\n":
                guard inlineTikZEndline() else { return nil }
            case "{": braces += 1
            case "}":
                guard braces > 0 else { return nil }
                braces -= 1
            case "(" where outside && open.last != "[": open.append("(")
            case ")" where outside && open.last == "(": open.removeLast()
            case "[" where outside && open.isEmpty: open.append("[")
            case "]" where outside && open.last == "[": open.removeLast()
            default: break
            }
            text.append(character)
            if character == ";", braces == 0, open.isEmpty { return text }
        }
        return nil
    }

    /// In the braced form the closing brace also ends the last path, so a final path without its semicolon gets
    /// one. Anything else after the last top-level semicolon is left for the picture parser to judge.
    private static func closingFinalPath(_ commands: String) -> String {
        var braces = 0
        var open: [Character] = []
        var tail = commands.startIndex
        var position = commands.startIndex
        while position < commands.endIndex {
            let character = commands[position]
            var next = commands.index(after: position)
            switch character {
            case "\\" where next < commands.endIndex: next = commands.index(after: next)
            case "%": next = commands[position...].firstIndex(of: "\n").map(commands.index(after:)) ?? commands.endIndex
            case "{": braces += 1
            case "}": braces -= 1
            case "(" where braces == 0 && open.last != "[": open.append("(")
            case ")" where braces == 0 && open.last == "(": open.removeLast()
            case "[" where braces == 0 && open.isEmpty: open.append("[")
            case "]" where braces == 0 && open.last == "[": open.removeLast()
            case ";" where braces == 0 && open.isEmpty: tail = next
            default: break
            }
            position = next
        }
        let rest = commands[tail...]
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in line.firstIndex(of: "%").map { line[..<$0] } ?? line[...] }
            .joined(separator: " ").tikzTrimmed
        // Settings such as `\tikzset{…}` may come before the final path, so look at every top-level command.
        var depth = 0
        var cursor = rest.startIndex
        while cursor < rest.endIndex {
            let character = rest[cursor]
            if character == "{" { depth += 1 }
            if character == "}" { depth -= 1 }
            cursor = rest.index(after: cursor)
            guard character == "\\", depth == 0 else { continue }
            let name = String(rest[cursor...].prefix(while: \.isLetter))
            if tikzPathCommands.contains(name) { return commands + "\n;" }
            if cursor < rest.endIndex, name.isEmpty { cursor = rest.index(after: cursor) }
        }
        return commands
    }
}
