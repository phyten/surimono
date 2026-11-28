import SwaTex

/// What SwaTex is asked to parse in the app. A formula that uses a document definition, or a command SwaTex lacks
/// but `MathCompatibility` spells differently, is expanded first, as Finder's preview does; SwaTex never receives
/// a definition. Either way the input passes the same check a formula in a document without definitions passes.
enum AppMathInput {
    enum Route {
        case original, expanded
    }

    private static let assignments: Set<String> = [
        #"\def"#, #"\let"#, #"\newcommand"#, #"\renewcommand"#, #"\providecommand"#, #"\DeclareMathOperator"#,
    ]

    /// Split leading assignments using the same token boundaries as the parser. Check the source size before lexing.
    /// Anything after a preamble must be the formula itself; it cannot be silently discarded during validation.
    static func afterLeadingDeclarations(_ source: String) -> String? {
        guard source.utf8.count <= MathExpansion.maximumBytes else { return nil }
        var lexer = Lexer(source)
        var token = lexer.lex()
        while token.isSpace { token = lexer.lex() }
        while assignments.contains(token.text) {
            let kind = token.text
            token = lexer.lex()
            if kind != #"\def"# && token.text == "*" { token = lexer.lex() }
            if token.text == "{" && kind != #"\def"# && kind != #"\let"# {
                token = lexer.lex()
                guard token.isCommand, MathExpansion.permitted(token.text), lexer.lex().text == "}" else {
                    return nil
                }
            } else if !token.isCommand || !MathExpansion.permitted(token.text) {
                return nil
            }
            if kind == #"\let"# {
                token = lexer.lex()
                if token.text == "=" { token = lexer.lex() }
                while token.isSpace { token = lexer.lex() }
                guard token.isCommand else { return nil }
            } else {
                token = lexer.lex()
                var parameter = 0
                while token.text != "{" {
                    guard !token.isEOF else { return nil }
                    if kind == #"\def"# && token.text == "#" {
                        parameter += 1
                        guard parameter <= 9, lexer.lex().text == String(parameter) else { return nil }
                    }
                    token = lexer.lex()
                }
                var depth = 1
                while depth > 0 {
                    token = lexer.lex()
                    guard !token.isEOF else { return nil }
                    if token.text == "{" { depth += 1 }
                    if token.text == "}" { depth -= 1 }
                }
            }
            token = lexer.lex()
            while token.isSpace { token = lexer.lex() }
        }
        let first = source.utf8.index(source.utf8.startIndex, offsetBy: token.loc.start)
        return String(source[first...])
    }

    /// Why `prepare` refused a formula, for a conversion report.
    enum Refusal: Error, Equatable {
        /// Expanding the document's definitions stopped, in the named macro when there is one.
        case expansion(String?)
        /// The expanded or original formula has a command or helper the definition-free check refuses.
        case standalone(String?)
    }

    static func prepare(_ source: String, definitions: String) -> (input: String, route: Route)? {
        try? prepared(source, definitions: definitions).get()
    }

    static func refusal(_ source: String, definitions: String) -> Refusal? {
        guard case .failure(let refusal) = prepared(source, definitions: definitions) else { return nil }
        return refusal
    }

    private static func prepared(_ source: String, definitions: String) -> Result<
        (input: String, route: Route), Refusal
    > {
        // Preserve long native expressions, verbatim spelling and whitespace in text nodes. Check raw
        // source so a change in comment handling inside a native argument cannot hide an assignment.
        let rewrites = MathCompatibility.mentioned(in: source)
        if definitions.isEmpty && !rewrites && inspectedWord(source, allowFixedHelpers: false) == nil {
            return .success((source, .original))
        }
        var formula = source
        var preamble = definitions
        if assignments.contains(where: { source.hasPrefix($0) }) {
            // Markdown has no separate preamble. Only its leading top-level declarations precede
            // the expression; an assignment anywhere in the expression itself fails the check.
            guard source.utf8.count <= MathExpansion.maximumWork - definitions.utf8.count,
                let tail = afterLeadingDeclarations(source)
            else { return .failure(.expansion(nil)) }
            formula = tail
            preamble += String(decoding: source.utf8.dropLast(tail.utf8.count), as: UTF8.self)
        }
        if preamble.isEmpty && !rewrites {
            if let refused = standaloneRefusal(formula, limit: MathExpansion.maximumBytes) {
                return .failure(.standalone(refused))
            }
            return .success((source, .original))
        }
        var expansion = MathExpansion()
        let expanded: String
        do {
            expanded = try expansion.expand(formula, definitions: preamble, preview: false)
        } catch {
            return .failure(.expansion(expansion.failedMacro))
        }
        // Expansion may frame its output in two comments, which add three bytes.
        if let refused = standaloneRefusal(expanded, limit: MathExpansion.maximumBytes + 3) {
            return .failure(.standalone(refused))
        }
        return .success((expanded, .expanded))
    }

    /// The check for a definition-free formula: the few native helpers with non-linear or re-lexed input keep
    /// their existing limits. Nil when the formula passes, otherwise the first command that failed (or "").
    private static func standaloneRefusal(_ formula: String, limit: Int) -> String? {
        if let word = inspectedWord(formula, allowFixedHelpers: true) { return word }
        guard let tokens = try? MathExpansion.tokens(formula, limit: limit) else { return "" }
        if let token = tokens.first(where: { !MathExpansion.permitted($0) || conditional($0) }) { return token }
        let special = tokens.filter(MathExpansion.specialBuiltins.contains)
        guard special.count <= 4, !special.contains(#"\Braket"#) || tokens.filter({ $0 == "|" }).count <= 64 else {
            return special.first ?? ""
        }
        if special.contains(where: { $0 == #"\ce"# || $0 == #"\pu"# }),
            (try? MathExpansion.checkChemistry(formula)) == nil
        {
            return #"\ce"#
        }
        return nil
    }

    static func conditional(_ word: String) -> Bool {
        ((word.hasPrefix(#"\if"#) || word.hasPrefix(#"\If"#)) && word != #"\iff"#)
            || [#"\else"#, #"\fi"#, #"\or"#, #"\unless"#].contains(word)
    }

    /// The first control word that needs a closer look, found without lexing.
    private static func inspectedWord(_ source: String, allowFixedHelpers: Bool) -> String? {
        // SwaTex lexes ASCII control words in UTF-8. A Swift Character (or a regex matching
        // graphemes) can span both the final ASCII letter and a following combining mark.
        let bytes = source.utf8
        var cursor = bytes.startIndex
        while let slash = bytes[cursor...].firstIndex(of: 92) {
            cursor = bytes.index(after: slash)
            var hasAt = false
            while cursor < bytes.endIndex, MathExpansion.wordByte(bytes[cursor]) {
                if bytes[cursor] == 64 { hasAt = true }
                bytes.formIndex(after: &cursor)
            }
            let word = bytes[slash..<cursor]
            if hasAt { return String(decoding: word, as: UTF8.self) }
            if word.starts(with: [92, 105, 102]) || word.starts(with: [92, 73, 102]) {
                if !word.elementsEqual(#"\iff"#.utf8) { return String(decoding: word, as: UTF8.self) }
            }
            if word.count > 1, word.count <= MathExpansion.longestInspectedWord {
                let text = String(decoding: word, as: UTF8.self)
                if MathExpansion.inspectedWords.contains(text),
                    !allowFixedHelpers || !MathExpansion.specialBuiltins.contains(text)
                {
                    return text
                }
            }
        }
        return nil
    }
}
