import SwaTex

/// Index assignments once, so an unrelated or over-budget declaration cannot spoil the next formula.
struct MathDefinitions {
    var preview: PreviewMathDefinitions?
    var app = PreviewMathDefinitions(app: true)

    init(source: String = "") {
        if PreviewConversion.isActive {
            preview = PreviewMathDefinitions()
            if !source.isEmpty { preview?.append(source[...]) }
        } else if !source.isEmpty {
            app.append(source[...])
        }
    }

    var copiedEntryCount: Int { (preview?.copiedEntryCount ?? 0) + app.copiedEntryCount }

    /// The declarations the formula reaches, in document order; nil when one of them could not be read. Math
    /// expansion applies them before SwaTex reads the formula, so no other definition can affect it.
    func preamble(for formula: String) -> String? {
        if let preview { return preview.preamble(for: formula) }
        return app.preamble(for: formula)
    }

    /// For a conversion report: the first name the formula reaches whose definition could not be read.
    func unreadableDefinition(for formula: String) -> String? {
        (preview ?? app).unreadableDefinition(for: formula)
    }
}

/// A formula carries only the declarations it can reach, in their original order.
/// The reader copies this value at TeX group boundaries, just like its ordinary math preamble.
struct PreviewMathDefinitions {
    private struct Declaration {
        let name: String
        let source: String?
        let previous: Int?
        let dependencies: Set<String>
        /// `\let` copies the meaning its source has at that point, which is this declaration.
        var copies: Int?
    }

    private let app: Bool

    init(app: Bool = false) {
        self.app = app
    }

    private var declarations: [Declaration] = []
    var insideGroup = false
    private var hasDynamicName = false
    private var latest: [String: Int] = [:]
    private var rejections = 0
    var copiedEntryCount: Int { declarations.count + latest.count }

    /// One Org header can declare several commands. Walk slices so a large replacement need not be
    /// copied into a character array just to find the next top-level declaration.
    mutating func appendHeader(_ header: String, unsupported: Bool = false) {
        var cursor = header.startIndex
        var nextCheck = cursor
        var start: String.Index?
        var depth = 0
        var unsupportedPrefix = unsupported
        while cursor < header.endIndex {
            if cursor >= nextCheck {
                guard !PreviewConversion.expired else { return }
                nextCheck = header.utf8.index(cursor, offsetBy: 4096, limitedBy: header.endIndex) ?? header.endIndex
            }
            let token = cursor
            let character = header[cursor]
            header.formIndex(after: &cursor)
            switch character {
            case "%":
                if let start { append(header[start..<token], unsupported: unsupportedPrefix) }
                return
            case "{": depth += 1
            case "}": depth = max(0, depth - 1)
            case "\\" where cursor < header.endIndex:
                if let match = header[token...].prefixMatch(
                    of:
                        /\\(?:def|gdef|edef|xdef|let|futurelet|newcommand|renewcommand|providecommand|DeclareMathOperator)(?![A-Za-z@])/
                ) {
                    if depth == 0 {
                        if let start {
                            append(header[start..<token], unsupported: unsupportedPrefix)
                        } else {
                            unsupportedPrefix = unsupported || header[..<token].contains { !$0.isWhitespace }
                        }
                        start = token
                    } else if start == nil {
                        // A grouped assignment cannot be hoisted to the document preamble.
                        let tail = header[match.range.upperBound...]
                        var lexer = Lexer(
                            String(decoding: tail.utf8.prefix(PreviewConversion.maximumFormulaBytes), as: UTF8.self))
                        var name = lexer.lex().text
                        while [" ", "{", "*"].contains(name) { name = lexer.lex().text }
                        reject(name)
                    }
                }
                // An escaped brace, percent or backslash cannot start another token.
                header.formIndex(after: &cursor)
            default: break
            }
        }
        if let start { append(header[start...], unsupported: unsupportedPrefix) }
    }

    /// Whether some definition could not be read, so a formula may need the reader's own copy of it.
    var hasRejections: Bool { rejections > 0 }

    func isRejected(_ name: String) -> Bool {
        latest[name].map { declarations[$0].source == nil } ?? false
    }

    mutating func replaceWithReaderDefinition(_ name: String) {
        if insideGroup { reject(name) } else { latest.removeValue(forKey: name) }
    }

    mutating func reject(_ name: String) {
        if name == "\\csname" { hasDynamicName = true }
        rejections += 1
        latest[name] = declarations.count
        declarations.append(.init(name: name, source: nil, previous: nil, dependencies: []))
    }

    mutating func append(_ source: Substring, expectedName: String? = nil, unsupported: Bool = false) {
        let limit = app ? MathExpansion.maximumBytes : PreviewConversion.maximumFormulaBytes
        let fits = source.utf8.count <= limit
        let text = fits ? String(source) : String(decoding: source.utf8.prefix(limit), as: UTF8.self)
        var lexer = Lexer(text)
        let command = lexer.lex().text
        var target = lexer.lex()
        while ["{", "*", " "].contains(target.text) { target = lexer.lex() }
        let name = target.text
        if let expectedName, expectedName != name {
            // The prose reader may have resolved a dynamically constructed definition name.
            reject(expectedName)
            return
        }
        guard MathMacro.declarable(name), name != "\\csname" else {
            reject(name)
            return
        }
        // A later \providecommand, or in the app a later \newcommand, keeps the meaning a name already has.
        if command == "\\providecommand" || (app && command == "\\newcommand"), latest[name] != nil { return }
        guard fits, !insideGroup, !unsupported,
            ["\\def", "\\newcommand", "\\renewcommand", "\\providecommand", "\\DeclareMathOperator", "\\let"]
                .contains(command),
            command != "\\newcommand" || latest[name] == nil,
            (try? MathMacro.read(text, checksRenewal: false)) != nil
        else {
            reject(name)
            return
        }
        var dependencies: Set<String> = []
        var copies: Int?
        if command == "\\let" {
            // Only the source's meaning at this point matters, not a later definition of it.
            var token = lexer.lex()
            while [" ", "="].contains(token.text) { token = lexer.lex() }
            copies = latest[token.text]
            // A copied SwaTex template reads the names in its body when it is used.
            if copies == nil, SwaTexCatalog.templates[token.text] != nil {
                dependencies = SwaTexCatalog.reachedNames(token.text)
            }
        } else {
            while true {
                let token = lexer.lex()
                if token.isEOF { break }
                if token.text.hasPrefix("\\") { dependencies.insert(token.text) }
            }
        }
        let previous = command == "\\renewcommand" ? latest[name] : nil
        latest[name] = declarations.count
        declarations.append(
            Declaration(name: name, source: text, previous: previous, dependencies: dependencies, copies: copies))
    }

    private enum Selection {
        case selected(String)
        case unreadable(String?)
    }

    func preamble(for formula: String) -> String? {
        guard case .selected(let preamble) = select(formula) else { return nil }
        return preamble
    }

    func unreadableDefinition(for formula: String) -> String? {
        guard case .unreadable(let name) = select(formula) else { return nil }
        return name
    }

    private func select(_ formula: String) -> Selection {
        if app && (latest.isEmpty || !formula.contains("\\")) { return .selected("") }
        // The app expands up to its whole work allowance; Finder keeps one formula's input limit.
        var remaining = (app ? MathExpansion.maximumWork : PreviewConversion.maximumFormulaBytes) - formula.utf8.count
        guard remaining >= 0, !PreviewConversion.expired else { return .unreadable(nil) }
        if hasDynamicName, formula.contains("\\") { return .unreadable("\\csname") }
        guard !latest.isEmpty else { return .selected("") }
        var lexer = Lexer(formula)
        var pending: [Int] = []
        func enqueue(_ name: String) {
            if let id = latest[name] {
                pending.append(id)
            } else if SwaTexCatalog.templates[name] != nil {
                // A SwaTex template means what LaTeX would make of it with the document's definitions.
                for reached in SwaTexCatalog.reachedNames(name) {
                    if let id = latest[reached] { pending.append(id) }
                }
            }
        }
        while true {
            let token = lexer.lex()
            if token.isEOF { break }
            if token.text.hasPrefix("\\") { enqueue(token.text) }
        }
        var selected: Set<Int> = []
        while let id = pending.popLast() {
            guard selected.insert(id).inserted else { continue }
            let declaration = declarations[id]
            guard let bytes = declaration.source?.utf8.count else { return .unreadable(declaration.name) }
            guard bytes <= remaining else { return .unreadable(nil) }
            remaining -= bytes
            if let previous = declaration.previous { pending.append(previous) }
            if let copies = declaration.copies { pending.append(copies) }
            for name in declaration.dependencies { enqueue(name) }
        }
        return .selected(selected.sorted().compactMap { declarations[$0].source }.joined())
    }
}
