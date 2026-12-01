import SwaTex

/// Expands a document's math definitions before SwaTex reads the formula, in the app and in Finder alike. SwaTex
/// receives the finished expression, never a preamble, so a definition only matters to the formulas that use it,
/// and a document may give a name SwaTex already has (`\Z`, `\bm`, `\phi`) its own meaning.
///
/// The token stack holds only bounded replacements: every write is charged before it is made. Where SwaTex reads
/// an argument without expanding it, `MathArgumentTracker` says how to keep that meaning.
struct MathExpansion {
    enum Refusal: Error { case unsupported, recursion, depth, steps, size }
    static let maximumSteps = 1_024
    static let maximumDepth = 32
    static let maximumBytes = 8_192
    static let maximumWork = 65_536

    private(set) var steps = 0
    private(set) var scheduledBytes = 0
    private(set) var outputBytes = 0
    private(set) var peakPendingBytes = 0
    /// For a conversion report: the document macro being expanded when expansion gave up.
    private(set) var failedMacro: String?

    /// A replacement's own tokens inherit the call chain; a body that reaches its own name again is recursive.
    /// Arguments keep the chain of what produced them, so nesting in an argument is not, and the step, size and
    /// depth limits bound it.
    private final class Call {
        let name: String
        let parent: Call?
        let sourceIndex: Int?
        let depth: Int

        init(_ name: String, sourceIndex: Int?, parent: Call?) throws {
            self.sourceIndex = sourceIndex
            self.name = name
            self.parent = parent
            depth = (parent?.depth ?? 0) + 1
            guard depth <= maximumDepth else { throw Refusal.depth }
            var ancestor = parent
            while let call = ancestor {
                if call.name == name, sourceIndex == nil || call.sourceIndex == sourceIndex { throw Refusal.recursion }
                ancestor = call.parent
            }
        }
    }

    private struct Item {
        let text: String
        let call: Call?
        var sourceIndex: Int?
        /// SwaTex's own meaning, not a document macro of the same name.
        var native = false
    }

    private enum Argument {
        case supplied([Item])
        case preset(ArraySlice<String>)
    }

    private var stack: [Item] = []
    private var pendingBytes = 0
    private var emitted: [String] = []
    private var specialUses = 0
    private var hasChemistry = false
    private var hasBraket = false
    private var bars = 0
    private var tracker = MathArgumentTracker()

    /// - Parameter preview: Finder's tighter input limit.
    mutating func expand(_ formula: String, definitions: String, preview: Bool = true) throws -> String {
        self = Self()
        let formulaLimit = preview ? PreviewConversion.maximumFormulaBytes : Self.maximumBytes
        let totalLimit = preview ? PreviewConversion.maximumFormulaBytes : Self.maximumWork
        guard formula.utf8.count <= formulaLimit, definitions.utf8.count <= totalLimit - formula.utf8.count else {
            throw Refusal.size
        }
        let macros = try MathMacro.read(definitions)
        // In the app the selected declarations share the formula's whole work allowance with the copies.
        if !preview { scheduledBytes = definitions.utf8.count }
        let tokens = try Self.tokens(formula, limit: formulaLimit, forPreview: true)
        for (index, token) in tokens.enumerated().reversed() {
            guard Self.permitted(token) else { throw Refusal.unsupported }
            try push(Item(text: token, call: nil, sourceIndex: index))
        }
        let affected = Self.affectedTemplates(macros)
        while let item = pop() {
            guard !item.native, let macro = macro(for: item.text, in: macros, affected: affected) else {
                if !item.native, macros[item.text] == nil, try expandKernelCommand(item, macros: macros) { continue }
                if Self.sizedDelimiters.contains(item.text) { unbraceDelimiter() }
                if item.text == #"\mathbb"#, tracker.mode == .math, let digit = takeDigitArgument() {
                    // SwaTex's double-struck font has no digits; it would draw a plain one.
                    try emit(digit, generated: true)
                    continue
                }
                try emit(item.text, generated: item.call != nil)
                continue
            }
            let parameters = macro.parameters
            let (placement, dotsc) = tracker.placement(ofMacro: item.text, parameters: parameters)
            if let dotsc, emitted.last == "\\dotsc" {
                // \dotsc decided on its space from this macro's name, before the macro was expanded.
                emitted.removeLast()
                outputBytes = Self.spelling(emitted).utf8.count
                try emit("\\ldots")
                if dotsc { try emit("\\,") }
            }
            guard placement != .refused else {
                failedMacro = item.text
                throw Refusal.unsupported
            }
            guard !PreviewConversion.expired else { throw CancellationError() }
            do {
                guard steps < Self.maximumSteps else { throw Refusal.steps }
                steps += 1
                let call = try Call(item.text, sourceIndex: item.sourceIndex, parent: item.call)
                try matchPrefix(macro.prefix)
                var arguments: [Argument] = []
                for index in 0..<parameters {
                    if index == 0, let fallback = macro.defaultArgument {
                        skipSpaces()
                        if stack.last?.text == "[" {
                            arguments.append(.supplied(try argument(optional: true)))
                        } else {
                            // The default is part of the definition and inherits its recursion chain.
                            arguments.append(.preset(fallback))
                        }
                    } else if index < macro.delimiters.count, !macro.delimiters[index].isEmpty {
                        arguments.append(.supplied(try delimitedArgument(macro.delimiters[index])))
                    } else {
                        arguments.append(.supplied(try argument(optional: false)))
                    }
                }
                if macros[item.text] == nil, MathCompatibility.needsCapital(item.text),
                    case .supplied(let letter) = arguments.first
                {
                    let single = letter.filter { $0.text != " " }
                    if single.count == 1, let digit = MathCompatibility.doubleStruck(single[0].text) {
                        try emit(digit, generated: true)
                        continue
                    }
                    // SwaTex's double-struck font has capitals only; any other argument would be drawn plain.
                    guard single.count == 1, single[0].text.utf8.count == 1,
                        (65...90).contains(single[0].text.utf8.first ?? 0)
                    else { throw Refusal.unsupported }
                }
                if placement == .braced { try push(Item(text: "}", call: call)) }
                for part in macro.body.reversed() {
                    switch part {
                    case .literal(let text): try push(Item(text: text, call: call))
                    case .native(let text): try push(Item(text: text, call: call, native: true))
                    case .argument(let index):
                        switch arguments[index] {
                        case .supplied(let items):
                            for token in items.reversed() {
                                // An argument's tokens were produced by whatever produced them, not by this
                                // call: a macro may take itself in an argument, as \ensuremath often does.
                                try push(
                                    Item(
                                        text: token.text, call: token.call, sourceIndex: token.sourceIndex,
                                        native: token.native))
                            }
                        case .preset(let tokens):
                            for token in tokens.reversed() { try push(Item(text: token, call: call)) }
                        }
                    }
                }
                if placement == .braced { try push(Item(text: "{", call: call)) }
            } catch {
                failedMacro = failedMacro ?? item.text
                throw error
            }
        }
        var output = Self.spelling(emitted)
        // parseLaTeX trims its input and strips outer dollar delimiters before lexing. Keep
        // newly exposed edge tokens (including a trailing control space) inside two comments
        // that contribute no tokens. The same re-lex below checks these sentinels as well.
        if output.first?.isWhitespace == true || output.last?.isWhitespace == true
            || (output.hasPrefix("$") && output.hasSuffix("$"))
        {
            if !definitions.isEmpty || !output.utf8.elementsEqual(formula.utf8) {
                guard 3 <= Self.maximumBytes - outputBytes else { throw Refusal.size }
                output = "%\n" + output + "%"
                outputBytes += 3
            }
        }
        // SwaTex will lex this string again. Compare spellings byte-for-byte: Swift String
        // equality also accepts canonically equivalent Unicode. Separators are not tokens.
        var lexer = Lexer(output)
        for text in emitted {
            let token = lexer.lex()
            guard !token.isEOF, token.text.utf8.elementsEqual(text.utf8) else { throw Refusal.unsupported }
        }
        guard lexer.lex().isEOF else { throw Refusal.unsupported }
        if hasChemistry { try Self.checkChemistry(output) }
        return output
    }

    /// LaTeX's own helpers that choose or drop their arguments, and commands that only change the text around a
    /// formula, resolved here so SwaTex never reads them: package files and `\makeatletter` definitions use the
    /// helpers, and SwaTex's versions are internal commands the final check refuses.
    private mutating func expandKernelCommand(_ item: Item, macros: [String: MathMacro]) throws -> Bool {
        let name = item.text
        guard Self.kernelCommands.contains(name) else { return false }
        guard steps < Self.maximumSteps else { throw Refusal.steps }
        steps += 1
        var chosen: [Item] = []
        switch name {
        case #"\@ifstar"#:
            let yes = try argument(optional: false)
            let no = try argument(optional: false)
            skipSpaces()
            if stack.last?.text == "*" {
                _ = pop()
                chosen = yes
            } else {
                chosen = no
            }
        case #"\@ifnextchar"#:
            let expected = try argument(optional: false)
            guard expected.count == 1, let character = expected.first?.text else { throw Refusal.unsupported }
            let yes = try argument(optional: false)
            let no = try argument(optional: false)
            // TeX's \@ifnextchar skips spaces before it looks; it does not remove the token it compares.
            skipSpaces()
            let next = stack.last?.text
            let matches =
                next == character || (character == #"\bgroup"# && next == "{")
                || (character == #"\egroup"# && next == "}")
            chosen = matches ? yes : no
        case #"\@firstoftwo"#, #"\@secondoftwo"#:
            let first = try argument(optional: false)
            let second = try argument(optional: false)
            chosen = name == #"\@firstoftwo"# ? first : second
        case #"\@firstofone"#: chosen = try argument(optional: false)
        case #"\@gobble"#: _ = try argument(optional: false)
        case #"\@gobbletwo"#:
            _ = try argument(optional: false)
            _ = try argument(optional: false)
        case #"\makebox"#, #"\parbox"#, #"\scalebox"#, #"\resizebox"#:
            chosen = try boxContent(name, call: item.call)
        case #"\displaylines"#:
            guard macros[#"\cr"#] == nil else { throw Refusal.unsupported }
            chosen = try displayLines(call: item.call)
        case #"\ifmmode"#:
            chosen = try modeBranch()
        case #"\MakeLowercase"#, #"\MakeUppercase"#:
            // Like LaTeX, change the letters and leave control sequences as they are.
            let lower = name == #"\MakeLowercase"#
            chosen = [Item(text: "{", call: item.call)]
            for token in try argument(optional: false) {
                var changed = token
                if token.text.utf8.count == 1, let byte = token.text.utf8.first,
                    (65...90).contains(byte) || (97...122).contains(byte)
                {
                    changed = Item(
                        text: lower ? token.text.lowercased() : token.text.uppercased(), call: token.call,
                        sourceIndex: token.sourceIndex, native: token.native)
                }
                chosen.append(changed)
            }
            chosen.append(Item(text: "}", call: item.call))
        // xspace decides on a space in text; math ignores spaces.
        default: break
        }
        for token in chosen.reversed() { try push(token) }
        return true
    }

    /// Plain TeX's centered, unnumbered rows. Only row breaks belonging to this alignment are rewritten.
    /// Nested environments and grouped arguments keep their tokens; a final \cr is not an additional row.
    private mutating func displayLines(call: Call?) throws -> [Item] {
        skipSpaces()
        guard tracker.mode == .math, stack.last?.text == "{" else { throw Refusal.unsupported }
        var body = try argument(optional: false)
        var groups = 0
        var environments = 0
        var lastContent: Int?
        var lastBreak: Int?
        for index in body.indices {
            let token = body[index].text
            if groups == 0 {
                if token == #"\begin"# { environments += 1 }
                if token == #"\end"# {
                    guard environments > 0 else { throw Refusal.unsupported }
                    environments -= 1
                }
                if environments == 0, token == #"\cr"# {
                    body[index] = Item(text: #"\\"#, call: call, native: true)
                    lastBreak = index
                }
            }
            if token == "{" { groups += 1 }
            if token == "}" { groups -= 1 }
            if token != " " { lastContent = index }
        }
        guard environments == 0 else { throw Refusal.unsupported }
        if let lastBreak, lastBreak == lastContent { body.removeSubrange(lastBreak...) }
        // `\cr [` is a row that starts with a bracket, but `\\[` reads the bracket as the row's extra space.
        // An empty group after the break keeps the bracket in the row, as an empty atom that adds no space.
        for index in body.indices.reversed() where body[index].native && body[index].text == #"\\"# {
            guard body[(index + 1)...].first(where: { $0.text != " " })?.text == "[" else { continue }
            body.insert(contentsOf: ["{", "}"].map { Item(text: $0, call: call, native: true) }, at: index + 1)
        }
        let head = [#"\begin"#, "{", "g", "a", "t", "h", "e", "r", "e", "d", "}"]
        let tail = [#"\end"#] + head.dropFirst()
        return head.map { Item(text: $0, call: call, native: true) } + body
            + tail.map { Item(text: $0, call: call, native: true) }
    }

    /// A text box or a graphicx scaling in math: its content at its natural size, after each of the command's own
    /// arguments in order (`\makebox[w][pos]{x}`, `\parbox[pos][h][inner]{w}{x}`, `\scalebox{h}[v]{x}`,
    /// `\resizebox*{w}{h}{x}`). The size and position are not modelled; another form, such as the picture form
    /// `\makebox(w,h)`, is refused so the formula is shown as written.
    private mutating func boxContent(_ name: String, call: Call?) throws -> [Item] {
        func optionals(_ most: Int) throws {
            for _ in 0..<most {
                skipSpaces()
                guard stack.last?.text == "[" else { return }
                _ = try argument(optional: true)
            }
            skipSpaces()
            guard stack.last?.text != "[" else { throw Refusal.unsupported }
        }
        func mandatory() throws -> [Item] {
            skipSpaces()
            guard let next = stack.last?.text, next != "(", next != "[" else { throw Refusal.unsupported }
            return try argument(optional: false)
        }
        let content: [Item]
        switch name {
        case #"\makebox"#:
            try optionals(2)
            content = try mandatory()
        case #"\parbox"#:
            try optionals(3)
            _ = try mandatory()
            content = try mandatory()
        case #"\scalebox"#:
            _ = try mandatory()
            try optionals(1)
            content = try mandatory()
        default:
            skipSpaces()
            if stack.last?.text == "*" { _ = pop() }
            _ = try mandatory()
            _ = try mandatory()
            content = try mandatory()
        }
        let open = name == #"\makebox"# || name == #"\parbox"# ? [Item(text: #"\hbox"#, call: call, native: true)] : []
        return open + [Item(text: "{", call: call)] + content + [Item(text: "}", call: call)]
    }

    /// `\ifmmode A\else B\fi`, as definitions written for both text and math do: A in math, B in text. A
    /// conditional nested in either branch is not followed; the formula is refused.
    private mutating func modeBranch() throws -> [Item] {
        var yes: [Item] = []
        var no: [Item] = []
        var inElse = false
        while let item = pop() {
            if item.text == #"\fi"# {
                return tracker.mode == .math ? yes : no
            }
            if item.text == #"\else"#, !inElse {
                inElse = true
                continue
            }
            guard !AppMathInput.conditional(item.text) else { throw Refusal.unsupported }
            if inElse { no.append(item) } else { yes.append(item) }
        }
        throw Refusal.unsupported
    }

    /// `\bigg{|}`: amsmath reads the delimiter as an argument, so braces around it are allowed; SwaTex wants the
    /// delimiter itself.
    static let sizedDelimiters: Set<String> = {
        var names: Set<String> = []
        for size in ["big", "Big", "bigg", "Bigg"] {
            for side in ["", "l", "r", "m"] { names.insert("\\" + size + side) }
        }
        return names
    }()

    private mutating func unbraceDelimiter() {
        let count = stack.count
        guard count >= 3, stack[count - 1].text == "{", stack[count - 3].text == "}", stack[count - 2].text != "}"
        else { return }
        _ = pop()
        guard let delimiter = pop() else { return }
        _ = pop()
        stack.append(delimiter)
        pendingBytes += delimiter.text.utf8.count
    }

    static let kernelCommands: Set<String> = [
        #"\@ifstar"#, #"\@ifnextchar"#, #"\@firstoftwo"#, #"\@secondoftwo"#, #"\@firstofone"#, #"\@gobble"#,
        #"\@gobbletwo"#, #"\MakeLowercase"#, #"\MakeUppercase"#, #"\xspace"#, #"\ifmmode"#, #"\makebox"#,
        #"\parbox"#, #"\scalebox"#, #"\resizebox"#, #"\displaylines"#,
    ]

    /// A document macro first; then a SwaTex template that reaches a name the document redefined, which LaTeX
    /// would read with the document's meaning; then Surimono's spelling of a command SwaTex lacks.
    private func macro(for name: String, in macros: [String: MathMacro], affected: Set<String>) -> MathMacro? {
        if let macro = macros[name] { return macro }
        guard name.hasPrefix("\\") else { return nil }
        if affected.contains(name), let template = SwaTexCatalog.templates[name] {
            return MathMacro.template(template)
        }
        return MathCompatibility.macro(for: name, mode: tracker.mode)
    }

    private static func affectedTemplates(_ macros: [String: MathMacro]) -> Set<String> {
        guard !macros.isEmpty else { return [] }
        var result: Set<String> = []
        for name in SwaTexCatalog.templates.keys where macros[name] == nil {
            if !SwaTexCatalog.reachedNames(name).isDisjoint(with: macros.keys) { result.insert(name) }
        }
        return result
    }

    /// Charge each individual stack write, including every copy of every substituted argument, before appending it.
    private mutating func push(_ item: Item) throws {
        let bytes = item.text.utf8.count
        guard bytes <= Self.maximumBytes - pendingBytes, bytes <= Self.maximumWork - scheduledBytes else {
            throw Refusal.size
        }
        pendingBytes += bytes
        scheduledBytes += bytes
        peakPendingBytes = max(peakPendingBytes, pendingBytes)
        stack.append(item)
    }

    private mutating func pop() -> Item? {
        guard let item = stack.popLast() else { return nil }
        pendingBytes -= item.text.utf8.count
        return item
    }

    private mutating func skipSpaces() {
        while stack.last?.text == " " { _ = pop() }
    }

    /// A single digit as the next argument, `1` or `{1}`, taken from the stack; nil leaves the stack as it was.
    private mutating func takeDigitArgument() -> String? {
        var index = stack.count - 1
        while index >= 0, stack[index].text == " " { index -= 1 }
        guard index >= 0 else { return nil }
        if let digit = MathCompatibility.doubleStruck(stack[index].text) {
            while stack.count > index { _ = pop() }
            return digit
        }
        guard stack[index].text == "{" else { return nil }
        var inner = index - 1
        while inner >= 0, stack[inner].text == " " { inner -= 1 }
        guard inner >= 0, let digit = MathCompatibility.doubleStruck(stack[inner].text) else { return nil }
        var close = inner - 1
        while close >= 0, stack[close].text == " " { close -= 1 }
        guard close >= 0, stack[close].text == "}" else { return nil }
        while stack.count > close { _ = pop() }
        return digit
    }

    /// The tokens a `\def` requires before its first argument.
    private mutating func matchPrefix(_ prefix: [String]) throws {
        for expected in prefix {
            guard let item = pop(), item.text == expected else { throw Refusal.unsupported }
        }
    }

    /// All argument storage is transferred from the already charged stack. At most nine arguments are live.
    private mutating func argument(optional: Bool) throws -> [Item] {
        skipSpaces()
        guard let first = pop(), first.text != "}" else { throw Refusal.unsupported }
        if !optional && first.text != "{" { return [first] }
        var argument: [Item] = []
        var depth = 0
        while let item = pop() {
            if depth == 0 && item.text == (optional ? "]" : "}") { return argument }
            if item.text == "{" { depth += 1 }
            if item.text == "}" { depth -= 1 }
            guard (0...Self.maximumDepth).contains(depth) else { throw Refusal.depth }
            argument.append(item)
        }
        throw Refusal.unsupported
    }

    /// TeX's delimited argument: the tokens up to the delimiter outside braces, without a pair of braces
    /// around all of them.
    private mutating func delimitedArgument(_ delimiter: [String]) throws -> [Item] {
        var argument: [Item] = []
        var depth = 0
        while true {
            // Each position compares up to the whole delimiter; charge it to the same work allowance.
            guard delimiter.count <= Self.maximumWork - scheduledBytes else { throw Refusal.size }
            scheduledBytes += delimiter.count
            if argument.count % 4_096 == 4_095, PreviewConversion.expired { throw CancellationError() }
            if depth == 0, stack.count >= delimiter.count,
                zip(stack.suffix(delimiter.count).reversed(), delimiter).allSatisfy({ $0.text == $1 })
            {
                for _ in delimiter { _ = pop() }
                if argument.count >= 2, argument.first?.text == "{", argument.last?.text == "}",
                    Self.balanced(argument.dropFirst().dropLast())
                {
                    return Array(argument.dropFirst().dropLast())
                }
                return argument
            }
            guard let item = pop() else { throw Refusal.unsupported }
            if item.text == "{" { depth += 1 }
            if item.text == "}" { depth -= 1 }
            guard (0...Self.maximumDepth).contains(depth) else { throw Refusal.depth }
            argument.append(item)
        }
    }

    private static func balanced(_ items: ArraySlice<Item>) -> Bool {
        var depth = 0
        for item in items {
            if item.text == "{" { depth += 1 }
            if item.text == "}" { depth -= 1 }
            if depth < 0 { return false }
        }
        return depth == 0
    }

    /// - Parameter generated: The token came from a document macro, not from the formula as written.
    private mutating func emit(_ text: String, generated: Bool = false) throws {
        // SwaTex finds the end of an optional argument in the unexpanded tokens. A bracket a macro produces would
        // end it somewhere else, which expansion cannot write back.
        if generated, text == "]", tracker.readsOptionalArgument { throw Refusal.unsupported }
        // A definition's `@` helper that nothing expanded would reach SwaTex's internal commands.
        guard Self.permitted(text) else { throw Refusal.unsupported }
        // Math ignores spaces. A space the formula has before a macro whose body starts with one would otherwise be
        // lexed again as one token and fail the spelling check. In text two space tokens are two spaces, as in TeX.
        if text == " ", emitted.last == " ", tracker.mode == .math { return }
        if text == " ", let last = emitted.last, Self.controlWord(last) {
            // The lexer would drop a space written after a control word, but a macro's body can put one there.
            // Math ignores it; in text an empty group keeps it, as the parser reads that group as nothing.
            if tracker.mode == .math { return }
            try emit("{")
            try emit("}")
        }
        // These public braket/set commands use fixed delimiters. tmspace copies its sign into both mode branches.
        if text == "\\ce" || text == "\\pu" { hasChemistry = true }
        if text == "\\Braket" { hasBraket = true }
        if text == "|" { bars += 1 }
        if hasBraket && bars > 64 { throw Refusal.size }
        if Self.specialBuiltins.contains(text) {
            specialUses += 1
            guard specialUses <= 4 else { throw Refusal.size }
        }
        let separates = emitted.last.map(Self.controlWord) == true && text.utf8.first.map(Self.wordByte) == true
        let bytes = text.utf8.count + (separates ? 1 : 0)
        guard bytes <= Self.maximumBytes - outputBytes else { throw Refusal.size }
        outputBytes += bytes
        emitted.append(text)
        tracker.observe(text)
    }

    /// The tokens as one string, with a space where a letter would otherwise join the control word before it.
    private static func spelling(_ tokens: [String]) -> String {
        var output = ""
        var afterControlWord = false
        for text in tokens {
            if afterControlWord && text.utf8.first.map(wordByte) == true { output += " " }
            output += text
            afterControlWord = controlWord(text)
        }
        return output
    }

    /// mhchem re-lexes generated TeX. Accept short literal chemical notation, with no TeX or nested input.
    static func checkChemistry(_ source: String) throws {
        var lexer = Lexer(source)
        while true {
            let token = lexer.lex()
            if token.isEOF { return }
            guard token.text == "\\ce" || token.text == "\\pu" else { continue }
            guard lexer.lex().text == "{" else { throw Refusal.unsupported }
            var bytes = 0
            while true {
                let next = lexer.lex()
                if next.text == "}" { break }
                guard !next.isEOF, next.text.utf8.count == 1, let c = next.text.first, c.isASCII,
                    c.isLetter || c.isNumber || " .,+-/=()<>".contains(c)
                else { throw Refusal.unsupported }
                bytes += 1
                guard bytes <= 128 else { throw Refusal.size }
            }
        }
    }

    static func wordByte(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte) || byte == 64
    }

    static func controlWord(_ text: String) -> Bool {
        text.utf8.first == 92 && text.utf8.count > 1 && text.utf8.dropFirst().allSatisfy(wordByte)
    }

    static func tokens(_ source: String, limit: Int = PreviewConversion.maximumFormulaBytes, forPreview: Bool = false)
        throws -> [String]
    {
        // Every lexer token consumes at least one byte of this already bounded source.
        guard source.utf8.count <= limit else { throw Refusal.size }
        var lexer = Lexer(source)
        var result: [String] = []
        while true {
            let token = lexer.lex()
            if token.isEOF { return result }
            // parseURLGroup changes the lexer's catcodes before scanning its argument. Stop
            // at the command, including in a selected definition, before lexing the URL as math.
            if forPreview, token.text == #"\url"# || token.text == #"\href"# || token.text.hasPrefix(#"\verb"#) {
                throw Refusal.unsupported
            }
            result.append(token.text)
        }
    }

    static func permitted(_ token: String) -> Bool {
        guard token.hasPrefix("\\") else { return true }
        // Internal braket helpers accept arbitrary replacement delimiters.
        return !token.contains("@") && !token.hasPrefix("\\verb") && !forbidden.contains(token)
    }

    /// A definition may name and use `@` helpers, as a package file or a document after `\makeatletter` does.
    /// Every such token must be gone after expansion: the formula itself, and what reaches SwaTex, keep the
    /// stricter check, so SwaTex's own internal helpers are never reached this way.
    static func permittedInDefinition(_ token: String) -> Bool {
        guard token.hasPrefix("\\") else { return true }
        return !token.hasPrefix("\\verb") && !forbidden.contains(token)
    }

    static let specialBuiltins: Set<String> = [#"\tmspace"#, #"\Braket"#, #"\Set"#, #"\set"#, #"\ce"#, #"\pu"#]
    static let inspectedWords = forbidden.union(specialBuiltins).union([#"\else"#, #"\fi"#, #"\or"#, #"\unless"#])
    static let longestInspectedWord = inspectedWords.map { $0.utf8.count }.max() ?? 0

    private static let forbidden: Set<String> = [
        "\\", "\\def", "\\gdef", "\\edef", "\\xdef", "\\let", "\\futurelet", "\\global", "\\long",
        "\\newcommand", "\\renewcommand", "\\providecommand", "\\DeclareMathOperator", "\\expandafter",
        "\\noexpand", "\\csname", "\\endcsname", "\\catcode", "\\makeatletter", "\\makeatother",
    ]
}
