/// Commands from common math packages that SwaTex lacks, written as the SwaTex commands that draw the same thing.
/// A document's own definition of the name comes first. SwaTexCatalogTests checks that SwaTex knows none of these
/// names, so a later SwaTex that adds one is not overridden here.
enum MathCompatibility {
    private struct Rewrite {
        let parameters: Int
        let math: [MathMacro.Part]?
        let text: [MathMacro.Part]?
    }

    private static func alias(_ target: String) -> Rewrite {
        Rewrite(parameters: 0, math: [.native(target)], text: nil)
    }

    private static func wrap(_ target: String) -> [MathMacro.Part] {
        [.native(target), .literal("{"), .argument(0), .literal("}")]
    }

    private static let rewrites: [String: Rewrite] = {
        var table: [String: Rewrite] = [
            // LaTeX's \mbox is \hbox: text at the size of the surrounding text, even in a subscript.
            #"\mbox"#: Rewrite(parameters: 1, math: wrap(#"\hbox"#), text: wrap(#"\hbox"#)),
            // bbm and dsfont draw double-struck letters, as amssymb's \mathbb does.
            #"\mathbbm"#: Rewrite(parameters: 1, math: wrap(#"\mathbb"#), text: nil),
            #"\mathds"#: Rewrite(parameters: 1, math: wrap(#"\mathbb"#), text: nil),
            // In math, a raised or lowered text box after the previous atom.
            #"\textsuperscript"#: Rewrite(
                parameters: 1,
                math: [.literal("{"), .literal("}"), .literal("^"), .literal("{"), .native(#"\text"#)]
                    + [.literal("{"), .argument(0), .literal("}"), .literal("}")],
                text: nil),
            #"\textsubscript"#: Rewrite(
                parameters: 1,
                math: [.literal("{"), .literal("}"), .literal("_"), .literal("{"), .native(#"\text"#)]
                    + [.literal("{"), .argument(0), .literal("}"), .literal("}")],
                text: nil),
        ]
        // amsmath's capital accents exist so accents can be stacked; SwaTex stacks the ordinary ones.
        for accent in ["tilde", "vec", "hat", "bar", "dot", "ddot", "check", "acute", "grave", "breve"] {
            table["\\" + accent.prefix(1).uppercased() + accent.dropFirst()] = alias("\\" + accent)
        }
        return table
    }()

    static var names: Set<String> { Set(rewrites.keys) }

    /// SwaTex's double-struck font has capital letters only; `MathExpansion` rewrites just those.
    static func needsCapital(_ name: String) -> Bool { name == #"\mathbbm"# || name == #"\mathds"# }

    static func macro(for name: String, mode: MathArgumentTracker.Mode) -> MathMacro? {
        guard let rewrite = rewrites[name], let body = mode == .math ? rewrite.math : rewrite.text else { return nil }
        return MathMacro(
            parameters: rewrite.parameters, defaultArgument: nil,
            delimiters: Array(repeating: [], count: rewrite.parameters), body: body)
    }

    /// Whether the formula spells one of these commands, found without lexing it.
    static func mentioned(in source: String) -> Bool {
        let bytes = source.utf8
        var cursor = bytes.startIndex
        while let slash = bytes[cursor...].firstIndex(of: 92) {
            cursor = bytes.index(after: slash)
            while cursor < bytes.endIndex, MathExpansion.wordByte(bytes[cursor]) { bytes.formIndex(after: &cursor) }
            let word = bytes[slash..<cursor]
            if word.count > 3, word.count <= 17, rewrites[String(decoding: word, as: UTF8.self)] != nil {
                return true
            }
        }
        return false
    }
}
