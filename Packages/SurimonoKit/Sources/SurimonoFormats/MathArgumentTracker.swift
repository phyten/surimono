/// Follows how the pinned SwaTex parser reads the arguments of the tokens a document's math expands to, so a
/// document macro is expanded where SwaTex would have expanded it.
///
/// SwaTex, like TeX, takes an undelimited argument as one token or one group *without* expanding it, and expands
/// it only when it parses that argument: `\frac\half b` divides `\half` by b even when `\half` is `{1}{2}`.
/// Expanding the document's macros before SwaTex reads the formula keeps that meaning by bracing a macro that
/// stands alone as such an argument. A primitive argument (`^`, `\left`, `\big`) is read with expansion, so a macro
/// there is expanded in place. Where SwaTex looks at an unexpanded token in a way bracing cannot reproduce, the
/// tracker refuses, and the formula keeps its source.
///
/// The frames describe only argument reading. Everything else about the formula is SwaTex's to judge.
struct MathArgumentTracker {
    enum Mode { case math, text }

    /// What to do with a document macro that is the next token.
    enum Placement: Equatable {
        /// Expand it where it is.
        case inPlace
        /// It is a whole undelimited argument read without expansion: expand it inside a group.
        case braced
        /// The parser would read it in a way expansion cannot reproduce.
        case refused
    }

    private enum Slot {
        case argument(SwaTexCatalog.ArgumentKind?)
        case optional
    }

    private enum Continuation {
        case none
        case template([String])
        case macro(SwaTexCatalog.MacroBehaviour)
        case begin
    }

    private struct Command {
        var slots: [Slot]
        var filled = 0
        var recorded: [[String]?] = []
        var continuation: Continuation
        var inspects = false
        var optionalAbsent = false
        var function: SwaTexCatalog.Function?

        /// How SwaTex reads the current slot; nil for an untyped (raw) argument.
        var kind: SwaTexCatalog.ArgumentKind? {
            guard filled < slots.count, case .argument(let declared) = slots[filled] else { return nil }
            return function?.kind(at: filled, optionalAbsent: optionalAbsent) ?? declared
        }

        var awaitsOptional: Bool {
            guard filled < slots.count, case .optional = slots[filled] else { return false }
            return true
        }
    }

    private enum CharState { case start, digits, one }

    private enum Frame {
        /// A sequence of atoms that ends at `closer` (nil at the top). A braced or bracketed argument records the
        /// tokens of its own level, the unexpanded text SwaTex hands to a template.
        case expression(Mode, closer: String?, level: Int?, tokens: [String]?)
        case command(Command)
        /// An unbraced size: SwaTex reads tokens while they still begin a size.
        case size(String)
        /// `\char` takes its operand tokens unexpanded.
        case charCode(CharState)
    }

    private enum Peek {
        case star([String], [String])
        case nextChar([String], [String], [String])
        case dotsc
    }

    private struct Item {
        let text: String
        let level: Int
    }

    private var frames: [Frame]
    private var peek: (Peek, level: Int)?
    private var inspecting = 0
    private var uncertain = false
    private var work = 0
    private static let maximumWork = 65_536
    private static let maximumRecorded = 512
    private static let maximumLevel = 64

    init(mode: Mode = .math) {
        frames = [.expression(mode, closer: nil, level: nil, tokens: nil)]
    }

    /// The mode the next token is read in.
    var mode: Mode {
        for frame in frames.reversed() {
            if case .expression(let mode, _, _, _) = frame { return mode }
        }
        return .math
    }

    /// Whether the innermost open group is a bracketed optional argument, whose end SwaTex finds before expanding.
    var readsOptionalArgument: Bool {
        for frame in frames.reversed() {
            if case .expression(_, let closer, let level, _) = frame { return closer == "]" && level != nil }
        }
        return false
    }

    /// Where a document macro taking `parameters` arguments would land as the next token. `dotsc` is set when the
    /// previous token was `\dotsc`, which decides on its thin space from this macro's unexpanded name: the caller
    /// writes what SwaTex would have chosen in its place.
    mutating func placement(ofMacro name: String, parameters: Int) -> (Placement, dotsc: Bool?) {
        var dotsc: Bool?
        if let (pending, level) = peek {
            peek = nil
            switch pending {
            case .star(_, let without): process([], produced: without, level: level + 1)
            case .nextChar(let character, let yes, let no):
                process([], produced: character == [name] ? yes : no, level: level + 1)
            case .dotsc: dotsc = SwaTexCatalog.dotscSpaceBefore.contains(name)
            }
        }
        // An optional argument is looked for with an unexpanded peek, so a macro there means it is absent.
        while !uncertain, case .command(var command) = frames.last, command.awaitsOptional {
            command.recorded.append([])
            command.filled += 1
            command.optionalAbsent = true
            frames[frames.count - 1] = .command(command)
            if command.filled == command.slots.count { process([], produced: complete(), level: 1) }
        }
        guard !uncertain, inspecting == 0 else { return (.refused, dotsc) }
        switch frames.last {
        case .command(let command)?:
            switch command.kind {
            case .primitive?: return (.inPlace, dotsc)
            case .size?: return (.refused, dotsc)
            default: return (parameters == 0 ? .braced : .refused, dotsc)
            }
        case .size?: return (.refused, dotsc)
        // While \\char reads digits, SwaTex sees the macro's name and stops; its expansion could add digits.
        case .charCode?: return (.refused, dotsc)
        default: return (.inPlace, dotsc)
        }
    }

    /// Record a token of the expanded formula, in the order SwaTex reads it.
    mutating func observe(_ token: String) {
        process([token], produced: [], level: 0)
    }

    /// `produced` comes before `input`: the body SwaTex reads in place of what was just completed.
    private mutating func process(_ input: [String], produced: [String], level: Int) {
        var queue = input.reversed().map { Item(text: $0, level: 0) }
        queue += produced.reversed().map { Item(text: $0, level: level) }
        while let item = queue.popLast() {
            work += 1
            guard !uncertain, work <= Self.maximumWork, item.level <= Self.maximumLevel else {
                uncertain = true
                return
            }
            if let (pending, peekLevel) = peek {
                if item.text == " ", case .nextChar = pending { continue }
                peek = nil
                let next = peekLevel + 1
                switch pending {
                case .star(let with, let without):
                    if item.text == "*" {
                        queue += with.reversed().map { Item(text: $0, level: next) }
                        continue
                    }
                    queue.append(item)
                    queue += without.reversed().map { Item(text: $0, level: next) }
                    continue
                case .nextChar(let character, let yes, let no):
                    queue.append(item)
                    queue += (character == [item.text] ? yes : no).reversed().map { Item(text: $0, level: next) }
                    continue
                case .dotsc: break
                }
            }
            record(item)
            let body = step(item)
            queue += body.reversed().map { Item(text: $0, level: item.level + 1) }
        }
    }

    /// Every open recording at this token's level keeps its spelling.
    private mutating func record(_ item: Item) {
        for index in frames.indices {
            guard case .expression(let mode, let closer, let level?, var tokens?) = frames[index], level == item.level
            else { continue }
            tokens.append(item.text)
            frames[index] = .expression(
                mode, closer: closer, level: level, tokens: tokens.count <= Self.maximumRecorded ? tokens : nil)
        }
    }

    /// One token in the position the frames describe. Returns what SwaTex reads next instead, such as a
    /// template's body.
    private mutating func step(_ item: Item) -> [String] {
        let token = item.text
        if token == "}", !frames.isEmpty, !Self.isExpression(frames[frames.count - 1]) {
            // A group ends before what is open inside it has its arguments: SwaTex reads that content only
            // when it parses the argument, bounded by the group, and a macro's argument is read again
            // after substitution.
            guard
                let group = frames.lastIndex(where: {
                    if case .expression(_, "}", _, _) = $0 { return true }
                    return false
                })
            else { return [] }
            for frame in frames[(group + 1)...] {
                if case .command(let command) = frame, command.inspects { inspecting -= 1 }
            }
            frames.removeSubrange((group + 1)...)
        }
        switch frames.last {
        case .size(let text)?:
            let candidate = text + token
            if Self.beginsSize(candidate) {
                frames[frames.count - 1] = .size(candidate)
                return []
            }
            frames.removeLast()
            return finishArgument(nil) + [token]
        case .charCode(let state)?:
            switch state {
            case .start:
                if token == "'" || token == "\"" {
                    frames[frames.count - 1] = .charCode(.digits)
                } else if token == "`" {
                    frames[frames.count - 1] = .charCode(.one)
                } else {
                    frames[frames.count - 1] = .charCode(.digits)
                    return step(item)
                }
            case .one:
                frames.removeLast()
            case .digits:
                if token.isEmpty || !token.utf8.allSatisfy(Self.hexDigit) {
                    frames.removeLast()
                    return step(item)
                }
            }
            return []
        case .command(var command)?:
            if command.awaitsOptional {
                if token == " " { return [] }
                if token == "[" {
                    frames.append(.expression(mode, closer: "]", level: item.level, tokens: []))
                    return []
                }
                command.recorded.append([])
                command.filled += 1
                command.optionalAbsent = true
                frames[frames.count - 1] = .command(command)
                if command.filled == command.slots.count { return complete() + [token] }
                return step(item)
            }
            if token == " " { return [] }
            let kind = command.kind
            if token == "{" {
                let mode: Mode =
                    switch kind {
                    case .text?, .hbox?: .text
                    case .math?: .math
                    default: self.mode
                    }
                frames.append(.expression(mode, closer: "}", level: item.level, tokens: []))
                return []
            }
            switch kind {
            case .size?:
                guard Self.beginsSize(token) else {
                    uncertain = true
                    return []
                }
                frames.append(.size(token))
                return []
            case .primitive?:
                // parseGroup reads one atom, which may itself take arguments or be a template.
                let depth = frames.count
                let body = atom(token)
                if frames.count > depth || SwaTexCatalog.templates[token] != nil { return body }
                return body + finishArgument([token])
            default:
                return finishArgument([token])
            }
        case .expression(let mode, let closer, _, _)?:
            if token == closer { return closeExpression() }
            if mode == .text, token == "$" {
                frames.append(.expression(.math, closer: "$", level: nil, tokens: nil))
                return []
            }
            if token == #"\("# {
                frames.append(.expression(.math, closer: #"\)"#, level: nil, tokens: nil))
                return []
            }
            if token == "{" {
                frames.append(.expression(mode, closer: "}", level: nil, tokens: nil))
                return []
            }
            return atom(token)
        case nil:
            uncertain = true
            return []
        }
    }

    private static func isExpression(_ frame: Frame) -> Bool {
        if case .expression = frame { return true }
        return false
    }

    /// A token where an atom may start: a command opens its argument slots, a template becomes its body.
    private mutating func atom(_ token: String) -> [String] {
        if token == "^" || token == "_" {
            push(Command(slots: [.argument(.primitive)], continuation: .none))
            return []
        }
        if token == #"\begin"# {
            push(Command(slots: [.argument(nil)], continuation: .begin))
            return []
        }
        if let function = SwaTexCatalog.functions[token] {
            let total = function.arguments + function.optional
            guard total > 0, !function.infix else { return [] }
            let slots = (0..<total).map { $0 < function.optional ? Slot.optional : .argument(nil) }
            push(Command(slots: slots, continuation: .none, function: function))
            return []
        }
        if let (behaviour, _) = SwaTexCatalog.functionMacroBehaviour[token] {
            let count: Int
            switch behaviour {
            case .arguments(let n, _): count = n
            case .ifStar, .textOrMath: count = 2
            case .ifNextChar: count = 3
            case .dotsc:
                peek = (.dotsc, 0)
                return []
            case .readsRaw:
                frames.append(.charCode(.start))
                return []
            case .forbidden:
                uncertain = true
                return []
            }
            // These read their argument's text, so a document macro inside would be seen unexpanded.
            let inspects = [#"\bra@ket"#, #"\bra@set"#, #"\ce"#, #"\pu"#].contains(token)
            push(
                Command(
                    slots: Array(repeating: .argument(nil), count: count), continuation: .macro(behaviour),
                    inspects: inspects))
            return []
        }
        if let body = SwaTexCatalog.templateTokens(token) {
            let count = SwaTexCatalog.templates[token].map(SwaTexCatalog.parameterCount) ?? 0
            if count == 0 { return Self.substitute(body, []) ?? [] }
            push(Command(slots: Array(repeating: .argument(nil), count: count), continuation: .template(body)))
            return []
        }
        return []
    }

    private mutating func push(_ command: Command) {
        if command.inspects { inspecting += 1 }
        frames.append(.command(command))
    }

    /// The current slot of the innermost command received its argument: its unexpanded tokens, or nil when they
    /// were not kept.
    private mutating func finishArgument(_ tokens: [String]?) -> [String] {
        guard case .command(var command)? = frames.last else { return [] }
        command.recorded.append(tokens)
        command.filled += 1
        frames[frames.count - 1] = .command(command)
        return command.filled == command.slots.count ? complete() : []
    }

    private mutating func closeExpression() -> [String] {
        guard case .expression(_, _, let level, let tokens)? = frames.popLast() else { return [] }
        guard level != nil else { return [] }
        // The closing token was recorded with the content; consumeArg strips the delimiters.
        return finishArgument(tokens.map { Array($0.dropLast()) })
    }

    /// All arguments of the innermost command are in. What SwaTex reads next.
    private mutating func complete() -> [String] {
        guard case .command(let command)? = frames.popLast() else { return [] }
        if command.inspects { inspecting -= 1 }
        let arguments = command.recorded
        func argument(_ index: Int) -> [String]? {
            guard arguments.indices.contains(index), let tokens = arguments[index] else {
                uncertain = true
                return nil
            }
            return tokens
        }
        var body: [String] = []
        var fillsParent = false
        switch command.continuation {
        case .none:
            fillsParent = true
        case .begin:
            fillsParent = true
            guard let name = argument(0), let environment = SwaTexCatalog.environments[name.joined()] else { break }
            let slots =
                Array(repeating: Slot.optional, count: environment.optional)
                + Array(repeating: Slot.argument(nil), count: environment.arguments)
            if !slots.isEmpty {
                push(Command(slots: slots, continuation: .none))
                fillsParent = false
            }
        case .template(let template):
            if !arguments.allSatisfy({ $0 != nil }) {
                uncertain = true
                return []
            }
            body = Self.substitute(template, arguments.compactMap { $0 }) ?? []
        case .macro(let behaviour):
            switch behaviour {
            case .arguments(_, let returns):
                body = returns.flatMap { argument($0) } ?? []
                fillsParent = body.isEmpty
            case .ifStar:
                if let with = argument(0), let without = argument(1) { peek = (.star(with, without), 1) }
            case .ifNextChar:
                if let character = argument(0), let yes = argument(1), let no = argument(2) {
                    peek = (.nextChar(character, yes, no), 1)
                }
            case .textOrMath:
                body = (mode == .text ? argument(0) : argument(1)) ?? []
            case .dotsc, .readsRaw, .forbidden: break
            }
        }
        // A command that filled a primitive argument completes that argument too. A body fills it as SwaTex
        // reads that body.
        if fillsParent, case .command(let parent)? = frames.last, parent.kind == .primitive {
            return body + finishArgument([])
        }
        return body
    }

    /// A template's body with its parameters replaced, as `MacroExpander.getExpansion` does.
    private static func substitute(_ body: [String], _ arguments: [[String]]) -> [String]? {
        var result: [String] = []
        var index = 0
        while index < body.count {
            let token = body[index]
            if token == "#", index + 1 < body.count {
                let next = body[index + 1]
                if next == "#" {
                    result.append("#")
                } else if let number = Int(next), arguments.indices.contains(number - 1) {
                    result.append(contentsOf: arguments[number - 1])
                } else {
                    return nil
                }
                index += 2
                continue
            }
            result.append(token)
            index += 1
        }
        return result
    }

    private static func hexDigit(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte)
    }

    /// The pinned size prefix: an optional sign, digits with an optional fraction, spaces and up to two letters.
    private static func beginsSize(_ text: String) -> Bool {
        var bytes = Array(text.utf8)[...]
        if bytes.first == 0x2B || bytes.first == 0x2D { bytes = bytes.dropFirst() }
        while bytes.first == 0x20 { bytes = bytes.dropFirst() }
        while let byte = bytes.first, (0x30...0x39).contains(byte) || byte == 0x2E { bytes = bytes.dropFirst() }
        while bytes.first == 0x20 { bytes = bytes.dropFirst() }
        var letters = 0
        while let byte = bytes.first, (0x61...0x7A).contains(byte), letters < 2 {
            bytes = bytes.dropFirst()
            letters += 1
        }
        while bytes.first == 0x20 { bytes = bytes.dropFirst() }
        return bytes.isEmpty
    }
}
