import SwaTex

/// A formula's TeX source spelled as plain text for places that show a heading's words without drawing them: contents
/// entries, bookmarks and the band. A bookmark shows `n≠0`, not `n \ne 0`. This is not a layout: it reads symbols,
/// sub- and superscripts and the arguments of commands, and leaves out what only spaces or styles the formula.
package enum MathPlainText {
    /// Symbols SwaTex builds from other ones, so its symbol table does not name them.
    private static let built: [String: String] = [
        "ne": "≠", "neq": "≠", "notin": "∉", "dots": "…", "ldots": "…", "cdots": "⋯", "dotsb": "⋯", "dotsc": "…",
        "dotsm": "⋯", "dotso": "…", "vdots": "⋮", "ddots": "⋱", "lbrace": "{", "rbrace": "}", "{": "{", "}": "}",
        "%": "%", "$": "$", "#": "#", "&": "&", "_": "_", "|": "‖", "colon": ":",
    ]
    /// Commands that space the formula.
    private static let spaces: Set<String> = [",", ";", ":", "!", " ", "quad", "qquad", "enspace", "thinspace"]
    /// Commands that only style or size what follows; their arguments, if any, are read as they are.
    private static let styles: Set<String> = [
        "left", "right", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr", "biggl", "biggr", "Biggl",
        "Biggr", "middle", "displaystyle", "textstyle", "scriptstyle", "scriptscriptstyle", "limits", "nolimits",
        "mathrm", "mathit", "mathbf", "mathsf", "mathtt", "mathcal", "mathbb", "mathfrak", "mathscr", "boldsymbol",
        "bm", "mathnormal", "rm", "it", "bf", "sf", "tt", "cal", "operatorname", "mathop", "mathrel", "mathbin",
        "mathord", "mathopen", "mathclose", "mathpunct", "mathinner", "underline", "overline", "widehat", "widetilde",
        "hat", "tilde", "bar", "vec", "dot", "ddot", "acute", "grave", "breve", "check", "mathring", "underbrace",
        "overbrace", "pmb", "protect", "nonumber", "notag",
    ]
    /// Commands whose argument is text, read with its spaces.
    private static let texts: Set<String> = [
        "text", "textrm", "textit", "textbf", "textsf", "texttt", "textup", "textnormal", "mbox", "hbox", "emph",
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

    package static func text(ofSource source: String) -> String {
        var reader = Reader(Array(source))
        return reader.read(untilClosing: false, keepsSpaces: false)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private struct Reader {
        let characters: [Character]
        var index = 0
        init(_ characters: [Character]) { self.characters = characters }

        mutating func read(untilClosing: Bool, keepsSpaces: Bool) -> String {
            var output = ""
            while index < characters.count {
                let character = characters[index]
                index += 1
                switch character {
                case "}" where untilClosing: return output
                case "{": output += read(untilClosing: true, keepsSpaces: keepsSpaces)
                case "}": break
                case "\\": output += command(keepsSpaces: keepsSpaces)
                case "_", "^": output += script(superscript: character == "^", keepsSpaces: keepsSpaces)
                case "&", "~": output += " "
                case "'": output += "′"
                default:
                    if character.isWhitespace {
                        if keepsSpaces { output += " " }
                    } else if let symbol = SymbolInfo(name: String(character), mode: .math)?.codepoint,
                        character.unicodeScalars.count == 1, character.unicodeScalars.first?.isASCII == true,
                        !character.isLetter, !character.isNumber
                    {
                        // ASCII punctuation the formula draws as another glyph: `-` is a minus sign, `*` an asterisk.
                        output += String(Character(symbol))
                    } else {
                        output.append(character)
                    }
                }
            }
            return output
        }

        /// One argument: a group, a command, or a single character.
        mutating func argument(keepsSpaces: Bool) -> String {
            while index < characters.count, characters[index].isWhitespace { index += 1 }
            guard index < characters.count else { return "" }
            let character = characters[index]
            index += 1
            switch character {
            case "{": return read(untilClosing: true, keepsSpaces: keepsSpaces)
            case "\\": return command(keepsSpaces: keepsSpaces)
            default: return String(character)
            }
        }

        mutating func skipOptionalArgument() {
            guard index < characters.count, characters[index] == "[" else { return }
            var depth = 0
            while index < characters.count {
                let character = characters[index]
                index += 1
                if character == "[" { depth += 1 }
                if character == "]" {
                    depth -= 1
                    if depth == 0 { return }
                }
            }
        }

        mutating func command(keepsSpaces: Bool) -> String {
            guard index < characters.count else { return "" }
            var name = String(characters[index])
            index += 1
            if name.first?.isLetter == true {
                while index < characters.count, characters[index].isLetter, characters[index].isASCII {
                    name.append(characters[index])
                    index += 1
                }
            }
            if name == "\\" { return " " }
            if let symbol = MathPlainText.built[name] { return symbol }
            if MathPlainText.spaces.contains(name) { return " " }
            if MathPlainText.texts.contains(name) { return argument(keepsSpaces: true) }
            switch name {
            case "frac", "dfrac", "tfrac", "cfrac":
                let numerator = argument(keepsSpaces: keepsSpaces)
                let denominator = argument(keepsSpaces: keepsSpaces)
                return grouped(numerator) + "/" + grouped(denominator)
            case "sqrt":
                skipOptionalArgument()
                return "√" + grouped(argument(keepsSpaces: keepsSpaces))
            case "color", "textcolor":
                _ = argument(keepsSpaces: keepsSpaces)
                return ""
            case "label", "tag", "ref", "eqref":
                _ = argument(keepsSpaces: keepsSpaces)
                return ""
            default: break
            }
            if MathPlainText.styles.contains(name) { return "" }
            if let symbol = SymbolInfo(name: "\\" + name, mode: .math)?.codepoint {
                return String(Character(symbol))
            }
            // An operator such as `\sin` or a command the table does not know keeps its name, apart from a letter
            // after it as TeX sets it apart.
            guard name.first?.isLetter == true else { return "" }
            var next = index
            while next < characters.count, characters[next].isWhitespace { next += 1 }
            let separated = next < characters.count && (characters[next].isLetter || characters[next].isNumber)
            return separated ? name + " " : name
        }

        mutating func script(superscript: Bool, keepsSpaces: Bool) -> String {
            let content = argument(keepsSpaces: keepsSpaces)
            let table = superscript ? MathPlainText.superscripts : MathPlainText.subscripts
            let mapped = content.compactMap { table[$0] }
            if !content.isEmpty, mapped.count == content.count { return String(mapped) }
            return (superscript ? "^" : "_") + grouped(content)
        }

        private func grouped(_ text: String) -> String {
            text.count > 1 && !text.allSatisfy({ $0.isLetter || $0.isNumber }) ? "(" + text + ")" : text
        }
    }
}
