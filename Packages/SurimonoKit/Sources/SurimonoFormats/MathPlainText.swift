import SwaTex

/// A formula's TeX source spelled as plain text for places that show a heading's words without drawing them: contents
/// entries, bookmarks and the band. A bookmark shows `n≠0`, not `n \ne 0`. This is not a layout: it reads symbols,
/// sub- and superscripts and the arguments of commands, and leaves out what only spaces or sizes the formula.
///
/// It reads only what it can spell without changing what the formula says. A formula it cannot (an index on a root,
/// an accent, a letter in another alphabet, a command it does not know, braces that do not close) or one longer or
/// deeper than its limits gives nil, and the title keeps the formula's source.
package enum MathPlainText {
    /// The longest source read, in UTF-8 bytes, checked before the source is split into characters: a character may
    /// hold any number of combining marks.
    static let longestSource = 4_000
    /// The deepest nesting of groups and arguments read; the reader recurses once a level.
    static let deepestNesting = 32
    /// The longest text written, in UTF-8 bytes.
    static let longestText = 4_000

    /// Symbols SwaTex builds from other ones, so its symbol table does not name them.
    private static let built: [String: String] = [
        "ne": "≠", "neq": "≠", "notin": "∉", "dots": "…", "ldots": "…", "cdots": "⋯", "dotsb": "⋯", "dotsc": "…",
        "dotsm": "⋯", "dotso": "…", "vdots": "⋮", "ddots": "⋱", "lbrace": "{", "rbrace": "}", "{": "{", "}": "}",
        "%": "%", "$": "$", "#": "#", "&": "&", "_": "_", "|": "‖", "colon": ":",
    ]
    /// Commands that space the formula.
    private static let spaces: Set<String> = [",", ";", ":", "!", " ", "quad", "qquad", "enspace", "thinspace"]
    /// Commands that only size or group what follows, or set it upright or bold in the same alphabet; their
    /// arguments, if any, are read as they are.
    private static let styles: Set<String> = [
        "left", "right", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr", "biggl", "biggr", "Biggl",
        "Biggr", "middle", "displaystyle", "textstyle", "scriptstyle", "scriptscriptstyle", "limits", "nolimits",
        "mathrm", "mathit", "mathbf", "mathsf", "mathtt", "boldsymbol", "bm", "mathnormal", "rm", "it", "bf", "sf",
        "tt", "operatorname", "mathop", "mathrel", "mathbin", "mathord", "mathopen", "mathclose", "mathpunct",
        "mathinner", "pmb", "protect", "nonumber", "notag",
    ]
    /// Commands whose argument is text, read with its spaces.
    private static let texts: Set<String> = [
        "text", "textrm", "textit", "textbf", "textsf", "texttt", "textup", "textnormal", "mbox", "hbox", "emph",
    ]
    /// Operators set as their names.
    private static let operators: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "coth", "log",
        "ln", "lg", "exp", "lim", "liminf", "limsup", "max", "min", "sup", "inf", "det", "dim", "gcd", "deg", "arg",
        "ker", "hom", "Pr", "mod", "bmod",
    ]
    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉", "+": "₊",
        "-": "₋", "=": "₌", "(": "₍", ")": "₎", "a": "ₐ", "e": "ₑ", "h": "ₕ", "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "l": "ₗ",
        "m": "ₘ", "n": "ₙ", "o": "ₒ", "p": "ₚ", "r": "ᵣ", "s": "ₛ", "t": "ₜ", "u": "ᵤ", "v": "ᵥ", "x": "ₓ",
    ]
    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺",
        "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ", "′": "′",
    ]

    package static func text(ofSource source: String) -> String? {
        guard source.utf8.count <= longestSource else { return nil }
        var reader = Reader(Array(source))
        let text = reader.read(untilClosing: false, keepsSpaces: false, depth: 0)
        guard !reader.failed, reader.index == reader.characters.count else { return nil }
        let joined = text.split(whereSeparator: { $0.isASCII && $0.isWhitespace }).joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }

    private struct Reader {
        let characters: [Character]
        var index = 0
        var failed = false
        private var written = 0
        init(_ characters: [Character]) { self.characters = characters }

        private mutating func fail() -> String {
            failed = true
            index = characters.count
            return ""
        }

        private mutating func counted(_ text: String) -> String {
            written += text.utf8.count
            return written > MathPlainText.longestText ? fail() : text
        }

        mutating func read(untilClosing: Bool, keepsSpaces: Bool, depth: Int) -> String {
            guard depth <= MathPlainText.deepestNesting else { return fail() }
            var output = ""
            while index < characters.count, !failed {
                let character = characters[index]
                index += 1
                switch character {
                case "}" where untilClosing: return output
                case "}": return fail()
                case "{": output += read(untilClosing: true, keepsSpaces: keepsSpaces, depth: depth + 1)
                case "\\": output += command(keepsSpaces: keepsSpaces, depth: depth)
                case "_", "^": output += script(superscript: character == "^", keepsSpaces: keepsSpaces, depth: depth)
                case "&", "~": output += counted(" ")
                case "'": output += counted("′")
                default:
                    if character.isWhitespace {
                        if keepsSpaces { output += counted(" ") }
                    } else if let symbol = SymbolInfo(name: String(character), mode: .math)?.codepoint,
                        character.unicodeScalars.count == 1, character.unicodeScalars.first?.isASCII == true,
                        !character.isLetter, !character.isNumber
                    {
                        // ASCII punctuation the formula draws as another glyph: `-` is a minus sign, `*` an asterisk.
                        output += counted(String(Character(symbol)))
                    } else {
                        output += counted(String(character))
                    }
                }
            }
            // A group still open at the end of the source.
            return untilClosing ? fail() : output
        }

        /// One argument: a group, a command, or a single character.
        mutating func argument(keepsSpaces: Bool, depth: Int) -> String {
            guard depth < MathPlainText.deepestNesting else { return fail() }
            while index < characters.count, characters[index].isWhitespace { index += 1 }
            guard index < characters.count else { return fail() }
            let character = characters[index]
            index += 1
            switch character {
            case "{": return read(untilClosing: true, keepsSpaces: keepsSpaces, depth: depth + 1)
            case "\\": return command(keepsSpaces: keepsSpaces, depth: depth + 1)
            case "}": return fail()
            default: return counted(String(character))
            }
        }

        mutating func command(keepsSpaces: Bool, depth: Int) -> String {
            guard index < characters.count else { return fail() }
            var name = String(characters[index])
            index += 1
            if name.first?.isLetter == true {
                while index < characters.count, characters[index].isLetter, characters[index].isASCII {
                    name.append(characters[index])
                    index += 1
                }
            }
            if name == "\\" { return counted(" ") }
            if let symbol = MathPlainText.built[name] { return counted(symbol) }
            if MathPlainText.spaces.contains(name) { return counted(" ") }
            if MathPlainText.texts.contains(name) { return argument(keepsSpaces: true, depth: depth) }
            switch name {
            case "frac", "dfrac", "tfrac", "cfrac":
                let numerator = argument(keepsSpaces: keepsSpaces, depth: depth)
                let denominator = argument(keepsSpaces: keepsSpaces, depth: depth)
                return grouped(numerator) + "/" + grouped(denominator)
            case "sqrt":
                // An index (`\sqrt[3]{x}`) has no plain spelling that keeps it.
                var next = index
                while next < characters.count, characters[next].isWhitespace { next += 1 }
                if next < characters.count, characters[next] == "[" { return fail() }
                return counted("√") + grouped(argument(keepsSpaces: keepsSpaces, depth: depth))
            case "label", "tag", "ref", "eqref", "color":
                _ = argument(keepsSpaces: keepsSpaces, depth: depth)
                return ""
            case "textcolor":
                _ = argument(keepsSpaces: keepsSpaces, depth: depth)
                return argument(keepsSpaces: keepsSpaces, depth: depth)
            default: break
            }
            if MathPlainText.styles.contains(name) { return "" }
            if MathPlainText.operators.contains(name) {
                // TeX sets a letter after an operator apart from it.
                var next = index
                while next < characters.count, characters[next].isWhitespace { next += 1 }
                let separated = next < characters.count && (characters[next].isLetter || characters[next].isNumber)
                return counted(separated ? name + " " : name)
            }
            if let info = SymbolInfo(name: "\\" + name, mode: .math), info.group != .accentToken,
                let symbol = info.codepoint
            {
                return counted(String(Character(symbol)))
            }
            // An accent, another alphabet or a command not known here: its plain spelling could say something else.
            return fail()
        }

        mutating func script(superscript: Bool, keepsSpaces: Bool, depth: Int) -> String {
            let content = argument(keepsSpaces: keepsSpaces, depth: depth)
            let table = superscript ? MathPlainText.superscripts : MathPlainText.subscripts
            let mapped = content.compactMap { table[$0] }
            if !content.isEmpty, mapped.count == content.count { return String(mapped) }
            return (superscript ? "^" : "_") + grouped(content)
        }

        /// An argument of more than one character in parentheses, so that `√(2x)` and `1/(2x)` keep the `x` under
        /// the root and in the denominator.
        private func grouped(_ text: String) -> String {
            text.count > 1 ? "(" + text + ")" : text
        }
    }
}
