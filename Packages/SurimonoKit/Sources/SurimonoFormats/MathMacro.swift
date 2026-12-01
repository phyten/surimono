import SwaTex

/// A document's math definition, read from the selected, size-checked declarations. Unused document definitions
/// never reach this table. The meaning is LaTeX's: a definition replaces SwaTex's own command of that name, since
/// SwaTex never sees the document's definitions, only the expanded formula.
struct MathMacro {
    enum Part {
        case literal(String)
        /// A token SwaTex reads with its own meaning, even when the document defines that name later:
        /// `\let\oldvec\vec` keeps the original `\vec`.
        case native(String)
        case argument(Int)
    }
    let parameters: Int
    let defaultArgument: ArraySlice<String>?
    /// The tokens `\def` requires before its first argument.
    var prefix: [String] = []
    /// The tokens that end each argument; empty for an undelimited one.
    var delimiters: [[String]] = []
    let body: [Part]

    private typealias Refusal = MathExpansion.Refusal

    private static let kinds: Set<String> = [
        "\\def", "\\newcommand", "\\renewcommand", "\\providecommand", "\\DeclareMathOperator", "\\let",
    ]

    /// - Parameter checksRenewal: False to check one declaration on its own, when the one it renews is elsewhere.
    static func read(_ source: String, checksRenewal: Bool = true) throws -> [String: Self] {
        var input = try MathExpansion.tokens(source, limit: source.utf8.count, forPreview: true)[...]
        var macros: [String: Self] = [:]
        while let kind = input.popFirst() {
            if kind == " " { continue }
            guard kinds.contains(kind) else { throw Refusal.unsupported }
            if kind == "\\let" {
                try readLet(&input, into: &macros)
                continue
            }
            let starred = kind != "\\def" && input.take("*")
            input.skipSpaces()
            let name: String
            if kind != "\\def", input.first == "{" {
                let group = try input.group()
                guard group.count == 1, let word = group.first else { throw Refusal.unsupported }
                name = word
            } else {
                guard let word = input.popFirst() else { throw Refusal.unsupported }
                name = word
            }
            guard declarable(name) else { throw Refusal.unsupported }
            var count = 0
            var optional: ArraySlice<String>?
            var prefix: [String] = []
            var delimiters: [[String]] = []
            if kind == "\\def" {
                // Parameter text: tokens before #1 must match at the call; tokens after #n end that argument.
                while let token = input.first, token != "{" {
                    input.removeFirst()
                    if token == "#" {
                        count += 1
                        guard count <= 9, input.take(String(count)) else { throw Refusal.unsupported }
                        delimiters.append([])
                    } else {
                        guard token != "}", MathExpansion.permittedInDefinition(token) else {
                            throw Refusal.unsupported
                        }
                        if count == 0 { prefix.append(token) } else { delimiters[count - 1].append(token) }
                    }
                }
            } else if kind != "\\DeclareMathOperator" {
                input.skipSpaces()
                if input.first == "[" {
                    let digits = try input.group(optional: true)
                    guard digits.count == 1, let digit = digits.first, let number = Int(digit),
                        (0...9).contains(number)
                    else { throw Refusal.unsupported }
                    count = number
                    input.skipSpaces()
                    if count > 0, input.first == "[" {
                        optional = try input.group(optional: true)
                        guard optional?.allSatisfy(MathExpansion.permittedInDefinition) == true else {
                            throw Refusal.unsupported
                        }
                    }
                }
                delimiters = Array(repeating: [], count: count)
            }
            input.skipSpaces()
            var replacement = try input.group()
            // LaTeX keeps a command that exists. SwaTex's own conveniences (\\R, \\Z…) are not LaTeX's, so a
            // document's \\providecommand defines them.
            if kind == "\\providecommand",
                macros[name] != nil || SwaTexCatalog.isLaTeXCommand(name)
                    || LaTeXFixedMathSpacing.registers.contains(name)
            {
                continue
            }
            if checksRenewal, kind == "\\renewcommand", macros[name] == nil, !SwaTexCatalog.knows(name) {
                throw Refusal.unsupported
            }
            var body: [Part] = []
            if kind == "\\DeclareMathOperator" {
                body.append(.native("\\operatorname"))
                if starred { body.append(.literal("*")) }
                body.append(.literal("{"))
            }
            while let token = replacement.popFirst() {
                if token == "#" {
                    guard let digit = replacement.popFirst(), let n = Int(digit), n > 0, n <= count else {
                        throw Refusal.unsupported
                    }
                    body.append(.argument(n - 1))
                } else {
                    guard MathExpansion.permittedInDefinition(token) else { throw Refusal.unsupported }
                    body.append(.literal(token))
                }
            }
            if kind == "\\DeclareMathOperator" { body.append(.literal("}")) }
            macros[name] = Self(
                parameters: count, defaultArgument: optional, prefix: prefix, delimiters: delimiters, body: body)
        }
        return macros
    }

    /// `\let\a=\b` copies the meaning `\b` has now: a document macro's definition, or SwaTex's own command.
    private static func readLet(_ input: inout ArraySlice<String>, into macros: inout [String: Self]) throws {
        input.skipSpaces()
        guard let name = input.popFirst(), declarable(name) else { throw Refusal.unsupported }
        input.skipSpaces()
        if input.first == "=" {
            input.removeFirst()
            // TeX skips at most one space after the equals sign.
            _ = input.take(" ")
        }
        guard let source = input.popFirst(), source != "{", source != "}", source != "#", source != " ",
            MathExpansion.permittedInDefinition(source)
        else { throw Refusal.unsupported }
        // A SwaTex template is copied as its body, whose names are then read with the document's meanings.
        macros[name] =
            macros[source] ?? SwaTexCatalog.templates[source].flatMap(template)
            ?? Self(parameters: 0, defaultArgument: nil, body: [.native(source)])
    }

    /// A SwaTex template as a macro, for a template that must read a document's meaning of a name it uses.
    static func template(_ template: String) -> Self? {
        guard let tokens = try? MathExpansion.tokens(template, limit: MathExpansion.maximumBytes) else { return nil }
        let count = SwaTexCatalog.parameterCount(template)
        var body: [Part] = []
        var index = 0
        while index < tokens.count {
            if tokens[index] == "#", index + 1 < tokens.count {
                if tokens[index + 1] == "#" {
                    body.append(.literal("#"))
                } else if let n = Int(tokens[index + 1]), (1...max(1, count)).contains(n), n <= count {
                    body.append(.argument(n - 1))
                } else {
                    return nil
                }
                index += 2
                continue
            }
            body.append(.literal(tokens[index]))
            index += 1
        }
        return Self(parameters: count, defaultArgument: nil, delimiters: Array(repeating: [], count: count), body: body)
    }

    /// A name a document may give a math meaning to. SwaTex's own names are allowed: the document's meaning
    /// is expanded before SwaTex reads the formula.
    static func declarable(_ name: String) -> Bool {
        (MathExpansion.controlWord(name) || (name.utf8.count == 2 && name.hasPrefix("\\")))
            && MathExpansion.permittedInDefinition(name)
    }
}

extension ArraySlice where Element == String {
    fileprivate mutating func take(_ token: String) -> Bool {
        guard first == token else { return false }
        removeFirst()
        return true
    }

    fileprivate mutating func skipSpaces() {
        while take(" ") {}
    }

    fileprivate mutating func group(optional: Bool = false) throws -> Self {
        guard take(optional ? "[" : "{") else { throw MathExpansion.Refusal.unsupported }
        let source = self
        var depth = 0
        while let token = popFirst() {
            if depth == 0 && token == (optional ? "]" : "}") { return source[..<(startIndex - 1)] }
            if token == "{" { depth += 1 }
            if token == "}" { depth -= 1 }
            guard (0...MathExpansion.maximumDepth).contains(depth) else {
                throw MathExpansion.Refusal.depth
            }
        }
        throw MathExpansion.Refusal.unsupported
    }
}
