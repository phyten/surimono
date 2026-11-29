/// Commands from common math packages that SwaTex lacks, written as the SwaTex commands that draw the same thing.
/// A document's own definition of the name comes first. SwaTexCatalogTests checks that SwaTex knows none of these
/// names, so a later SwaTex that adds one is not overridden here.
enum MathCompatibility {
    private struct Rewrite {
        let parameters: Int
        let math: [MathMacro.Part]?
        let text: [MathMacro.Part]?
        /// The first argument is an optional one, in brackets, as in `\makebox[2cm]{…}`.
        var optional = false
    }

    private static func alias(_ target: String) -> Rewrite {
        Rewrite(parameters: 0, math: [.native(target)], text: nil)
    }

    private static func wrap(_ target: String) -> [MathMacro.Part] {
        [.native(target), .literal("{"), .argument(0), .literal("}")]
    }

    private static func wrapArgument(_ target: String, _ index: Int) -> [MathMacro.Part] {
        [.native(target), .literal("{"), .argument(index), .literal("}")]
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
        // TeX's \displaylimits puts limits above and below in display style; \limits does in every style.
        table[#"\displaylimits"#] = alias(#"\limits"#)
        // nicefrac's slanted fraction, drawn as the small fraction it stands for.
        table[#"\nicefrac"#] = Rewrite(
            parameters: 2,
            math: [
                .native(#"\tfrac"#), .literal("{"), .argument(0), .literal("}"), .literal("{"), .argument(1),
                .literal("}"),
            ],
            text: nil)
        // graphicx boxes, drawn at their natural size: the content matters more than the scale.
        table[#"\scalebox"#] = Rewrite(
            parameters: 2, math: [.literal("{"), .argument(1), .literal("}")],
            text: [.literal("{"), .argument(1), .literal("}")])
        table[#"\resizebox"#] = Rewrite(
            parameters: 3, math: [.literal("{"), .argument(2), .literal("}")],
            text: [.literal("{"), .argument(2), .literal("}")])
        // Text font declarations. LaTeX ignores them in math (with a warning), as it does \boldmath, which it
        // refuses there; in text inside a formula the ones SwaTex has a declaration for keep their face.
        for name in ["normalfont", "scshape", "sc", "slshape", "mdseries", "upshape", "boldmath", "unboldmath"] {
            table["\\" + name] = Rewrite(parameters: 0, math: [], text: [])
        }
        for (name, target) in [("bfseries", "bf"), ("itshape", "it"), ("rmfamily", "rm"), ("sffamily", "sf")]
            + [("ttfamily", "tt")]
        {
            table["\\" + name] = Rewrite(parameters: 0, math: [], text: [.native("\\" + target)])
        }
        // Text boxes in math: the text at its natural width. The box's width and position are not modelled.
        table[#"\makebox"#] = Rewrite(
            parameters: 2, math: wrapArgument(#"\hbox"#, 1), text: wrapArgument(#"\hbox"#, 1), optional: true)
        table[#"\parbox"#] = Rewrite(
            parameters: 3, math: wrapArgument(#"\hbox"#, 2), text: wrapArgument(#"\hbox"#, 2), optional: true)
        // euscript's Euler script alphabet, drawn with the calligraphic one it resembles.
        table[#"\EuScript"#] = Rewrite(parameters: 1, math: wrap(#"\mathcal"#), text: nil)
        // mathdots and several classes spell the horizontal ellipsis this way.
        table[#"\hdots"#] = alias(#"\dots"#)
        // amsmath's capital accents exist so accents can be stacked; SwaTex stacks the ordinary ones.
        for accent in ["tilde", "vec", "hat", "bar", "dot", "ddot", "check", "acute", "grave", "breve"] {
            table["\\" + accent.prefix(1).uppercased() + accent.dropFirst()] = alias("\\" + accent)
        }
        return table
    }()

    static var names: Set<String> { Set(rewrites.keys) }

    /// SwaTex's double-struck font has capital letters only; `MathExpansion` rewrites just those, and digits as
    /// Unicode's double-struck digits.
    static func needsCapital(_ name: String) -> Bool { name == #"\mathbbm"# || name == #"\mathds"# }

    /// Unicode's double-struck digit, U+1D7D8 to U+1D7E1. SwaTex sets it as an ordinary character; the bundled
    /// fonts lack it, and `MathRenderer` names a macOS font that has it.
    static func doubleStruck(_ digit: String) -> String? {
        guard digit.utf8.count == 1, let byte = digit.utf8.first, (48...57).contains(byte),
            let scalar = Unicode.Scalar(0x1D7D8 + UInt32(byte - 48))
        else { return nil }
        return String(scalar)
    }

    static let doubleStruckDigits: ClosedRange<Unicode.Scalar> = "\u{1D7D8}"..."\u{1D7E1}"

    static func macro(for name: String, mode: MathArgumentTracker.Mode) -> MathMacro? {
        guard let rewrite = rewrites[name], let body = mode == .math ? rewrite.math : rewrite.text else { return nil }
        return MathMacro(
            parameters: rewrite.parameters, defaultArgument: rewrite.optional ? [] : nil,
            delimiters: Array(repeating: [], count: rewrite.parameters), body: body)
    }

    /// Whether the formula spells one of these commands, or `\mathbb` of a digit, found without lexing it.
    static func mentioned(in source: String) -> Bool {
        let bytes = source.utf8
        var cursor = bytes.startIndex
        while let slash = bytes[cursor...].firstIndex(of: 92) {
            cursor = bytes.index(after: slash)
            while cursor < bytes.endIndex, MathExpansion.wordByte(bytes[cursor]) { bytes.formIndex(after: &cursor) }
            let word = bytes[slash..<cursor]
            if word.count > 3, word.count <= 17 {
                let text = String(decoding: word, as: UTF8.self)
                // `MathExpansion` resolves \xspace and the case changes itself.
                if rewrites[text] != nil || MathExpansion.kernelCommands.contains(text) { return true }
            }
            if bytes[cursor...].first == 123,
                MathExpansion.sizedDelimiters.contains(String(decoding: word, as: UTF8.self))
            {
                return true
            }
            if word.elementsEqual(#"\mathbb"#.utf8) {
                // A digit may follow after spaces and an opening brace.
                let next = bytes[cursor...].drop { $0 == 32 || $0 == 123 }.first
                if let next, (48...57).contains(next) { return true }
            }
        }
        return false
    }
}
