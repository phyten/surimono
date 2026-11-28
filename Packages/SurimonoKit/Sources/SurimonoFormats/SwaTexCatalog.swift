import SwaTex
import Synchronization

/// What the pinned SwaTex knows, read from its sources by Tools/MathCatalog/generate.py (see
/// SwaTexCatalog.generated.swift). Math expansion uses it to tell where the parser reads an argument without
/// expanding it, so a document macro there is expanded as the parser would have; nothing here admits a formula
/// by itself. The layout and display limits stay the guard on what SwaTex is then asked to draw.
enum SwaTexCatalog {
    /// How the parser reads one argument of a registered function.
    enum ArgumentKind: Sendable {
        case color, size, url, math, text, hbox, raw, primitive, original
    }

    struct Function: Sendable {
        let node: String
        let arguments: Int
        let optional: Int
        let kinds: [ArgumentKind]?
        let math: Bool
        let text: Bool
        let infix: Bool
        let primitive: Bool

        /// Mirrors `Parser.parseArguments`: an untyped argument of a primitive is read by `parseGroup`, as is the
        /// mandatory argument of `\sqrt` when its optional one is absent.
        func kind(at index: Int, optionalAbsent: Bool) -> ArgumentKind? {
            let declared = kinds.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            if (primitive && declared == nil) || (node == "sqrt" && index == 1 && optionalAbsent) { return .primitive }
            return declared
        }
    }

    /// The audited reading of each builtin macro that SwaTex implements as code rather than as a template.
    /// SwaTexCatalogTests fails when the pinned SwaTex has a function macro missing here or its code changed.
    enum MacroBehaviour: Equatable, Sendable {
        /// Takes this many undelimited arguments without expanding them, then returns the one at `returns`, or
        /// text the parser does not read for arguments.
        case arguments(Int, returns: Int?)
        /// `\@ifstar{A}{B}`: A if the next token is a star (which it removes), otherwise B.
        case ifStar
        /// `\@ifnextchar{C}{T}{F}`: T if the next token, unexpanded, is C.
        case ifNextChar
        /// `\TextOrMath{T}{M}`.
        case textOrMath
        /// `\dotsc` looks at the next token, unexpanded, to decide on a thin space.
        case dotsc
        /// Reads following tokens without expansion in a way expansion cannot reproduce.
        case readsRaw
        /// Assigns or changes expansion itself. Expansion refuses these before SwaTex sees them.
        case forbidden
    }

    static let functionMacroBehaviour: [String: (MacroBehaviour, fingerprint: String)] = [
        #"\@firstoftwo"#: (.arguments(2, returns: 0), "6ece0988d18b3c96"),
        #"\@secondoftwo"#: (.arguments(2, returns: 1), "85ef60fbcc0234a2"),
        #"\@ifnextchar"#: (.ifNextChar, "3dc728fa6529e08c"),
        #"\@ifstar"#: (.ifStar, "5b8b968b59e4ec14"),
        #"\TextOrMath"#: (.textOrMath, "1d45a8919a73c391"),
        #"\bra@ket"#: (.arguments(5, returns: nil), "84dd3b1422d83aa6"),
        #"\bra@set"#: (.arguments(5, returns: nil), "3a906f5e4597ea57"),
        // mhchem lexes the TeX it generates again; MathExpansion keeps its existing literal check.
        #"\ce"#: (.arguments(1, returns: nil), "98ddf54115082b6e"),
        #"\pu"#: (.arguments(1, returns: nil), "f5b666d43de76db2"),
        #"\char"#: (.readsRaw, "26341070b2af5b57"),
        #"\dotsc"#: (.dotsc, "f83413f19f5dbea0"),
        #"\message"#: (.arguments(1, returns: nil), "9993ef96467d341b"),
        #"\errmessage"#: (.arguments(1, returns: nil), "9993ef96467d341b"),
        #"\htmlClass"#: (.arguments(2, returns: 1), "5d70b83d3e73885b"),
        #"\htmlData"#: (.arguments(2, returns: 1), "5d70b83d3e73885b"),
        #"\htmlId"#: (.arguments(2, returns: 1), "5d70b83d3e73885b"),
        #"\expandafter"#: (.forbidden, "4e485e9a22bd7e83"),
        #"\noexpand"#: (.forbidden, "686bbfc9f10e5f7b"),
        #"\newcommand"#: (.forbidden, "a9acf640e51c3a57"),
        #"\renewcommand"#: (.forbidden, "73dcd13138f6fd5c"),
        #"\providecommand"#: (.forbidden, "5c0d31ffc8c8f26d"),
        #"\DeclareMathOperator"#: (.forbidden, "ba9f4332579fe94b"),
    ]

    /// The argument-reading code (`consumeArg`, `scanArgument`, `parseArguments`…) `MathArgumentTracker` was
    /// checked against. A SwaTex whose code differs fails SwaTexCatalogTests until the tracker is checked again.
    static let auditedArgumentReading = "f8358159596e5d0b"

    /// The tokens after which `\dotsc` adds a thin space, copied from the pinned `dotscSpaceAfter`.
    static let dotscSpaceBefore: Set<String> = [
        ")", "]", #"\rbrack"#, #"\}"#, #"\rbrace"#, #"\rangle"#, #"\rceil"#, #"\rfloor"#, #"\rgroup"#,
        #"\rmoustache"#, #"\right"#, #"\bigr"#, #"\biggr"#, #"\Bigr"#, #"\Biggr"#, "$", ";", ".",
    ]

    /// SwaTex templates that are KaTeX's conveniences (HTML entity names and colour shortcuts), not LaTeX
    /// commands. LaTeX's `\providecommand` defines these; it keeps the others.
    static let conveniences: Set<String> = [
        #"\N"#, #"\R"#, #"\Z"#, #"\alef"#, #"\alefsym"#, #"\Alpha"#, #"\Beta"#, #"\bull"#, #"\Chi"#, #"\clubs"#,
        #"\cnums"#, #"\Complex"#, #"\Dagger"#, #"\diamonds"#, #"\empty"#, #"\Epsilon"#, #"\Eta"#, #"\exist"#,
        #"\harr"#, #"\hArr"#, #"\Harr"#, #"\hearts"#, #"\image"#, #"\infin"#, #"\Iota"#, #"\isin"#, #"\Kappa"#,
        #"\larr"#, #"\lArr"#, #"\Larr"#, #"\lrarr"#, #"\lrArr"#, #"\Lrarr"#, #"\Mu"#, #"\natnums"#, #"\Nu"#,
        #"\Omicron"#, #"\plusmn"#, #"\rarr"#, #"\rArr"#, #"\Rarr"#, #"\real"#, #"\reals"#, #"\Reals"#, #"\Rho"#,
        #"\sdot"#, #"\sect"#, #"\spades"#, #"\sub"#, #"\sube"#, #"\supe"#, #"\Tau"#, #"\thetasym"#, #"\weierp"#,
        #"\Zeta"#, #"\blue"#, #"\orange"#, #"\pink"#, #"\red"#, #"\green"#, #"\gray"#, #"\purple"#,
    ]

    /// A name LaTeX or its usual math packages already define, as far as SwaTex has it.
    static func isLaTeXCommand(_ name: String) -> Bool { knows(name) && !conveniences.contains(name) }

    /// Whether SwaTex gives the name any meaning in math or text.
    static func knows(_ name: String) -> Bool {
        functions[name] != nil || templates[name] != nil || functionMacros[name] != nil || mathSymbols.contains(name)
            || textSymbols.contains(name) || implicitCommands.contains(name)
    }

    /// A template macro's parameter count, counted as the pinned `textMacroArgCount` does.
    static func parameterCount(_ template: String) -> Int {
        let stripped = template.replacingOccurrences(of: "##", with: "")
        var count = 0
        while stripped.contains("#\(count + 1)") { count += 1 }
        return count
    }

    private static let lexedTemplates = Mutex<[String: [String]]>([:])

    /// A template's tokens, lexed by the pinned lexer once per process.
    static func templateTokens(_ name: String) -> [String]? {
        guard let template = templates[name] else { return nil }
        if let known = lexedTemplates.withLock({ $0[name] }) { return known }
        var lexer = Lexer(template)
        var tokens: [String] = []
        while true {
            let token = lexer.lex()
            if token.isEOF { break }
            tokens.append(token.text)
        }
        lexedTemplates.withLock { $0[name] = tokens }
        return tokens
    }

    private static let references = Mutex<[String: Set<String>]>([:])

    /// Every control sequence a template reaches through other templates. A document that redefines one of
    /// them changes what the template means in LaTeX, so expansion then expands the template itself.
    static func reachedNames(_ name: String) -> Set<String> {
        if let known = references.withLock({ $0[name] }) { return known }
        var seen: Set<String> = []
        var pending = [name]
        while let next = pending.popLast(), seen.count < 512 {
            for token in templateTokens(next) ?? [] where token.hasPrefix("\\") && seen.insert(token).inserted {
                if templates[token] != nil { pending.append(token) }
            }
        }
        references.withLock { $0[name] = seen }
        return seen
    }
}
