import Foundation
import SwaTex

/// A narrow parser for fixed spacing declarations at the start of a formula.
/// It does not change document defaults or accept TeX register arithmetic.
struct LaTeXFixedMathSpacing {
    let body: String
    let mediumMu: Double?
    let thickMu: Double?

    /// The assignments at the start of `input`, unless the document defines one of the register names as a command:
    /// TeX would then expand that command, so the formula takes the ordinary path with its definitions.
    static func split(_ input: String, definitions: String) -> Self? {
        if !definitions.isEmpty {
            guard let macros = try? MathMacro.read(definitions),
                macros[#"\medmuskip"#] == nil, macros[#"\thickmuskip"#] == nil
            else { return nil }
        }
        return splitLeadingAssignments(input)
    }

    static func splitLeadingAssignments(_ input: String) -> Self? {
        guard input.hasPrefix(#"\medmuskip"#) || input.hasPrefix(#"\thickmuskip"#) else { return nil }
        let assignment =
            #/^[ \t\r\n]*\\(medmuskip|thickmuskip)[ \t\r\n]*=[ \t\r\n]*([0-9]+(?:\.[0-9]+)?)[ \t\r\n]*mu[ \t\r\n]*/#
        var remaining = input[...]
        var values: [String: Double] = [:]
        for _ in 0..<2 {
            guard let match = remaining.firstMatch(of: assignment) else { break }
            let key = String(match.output.1)
            guard values[key] == nil, let mu = Double(match.output.2), (0...18).contains(mu) else { return nil }
            values[key] = mu
            remaining = remaining[match.range.upperBound...]
            // The real TeX grammar may consume optional following glue components.
            // Leave other forms to the normal unsupported-formula path.
            guard !startsWithGlueComponent(remaining) else { return nil }
        }
        let body = String(remaining)
        guard !values.isEmpty, !body.isEmpty, Self.acceptsBody(body) else { return nil }
        return .init(body: body, mediumMu: values["medmuskip"], thickMu: values["thickmuskip"])
    }

    /// TeX reads `plus` and `minus` after a glue value case-insensitively and after expanding macros, so the
    /// expanded body is checked again: a stretch the reader missed must not be typeset as letters.
    static func acceptsExpandedBody(_ body: String) -> Bool {
        acceptsBody(body) && !startsWithGlueComponent(body[...])
    }

    private static func startsWithGlueComponent(_ text: Substring) -> Bool {
        var rest = text.drop { $0.isWhitespace }
        // Expansion may leave a comment that produces no token at an edge of the formula.
        while rest.hasPrefix("%") {
            rest = rest.drop { $0 != "\n" }.drop { $0.isWhitespace }
        }
        let head = rest.prefix(5).lowercased()
        return head.hasPrefix("plus") || head.hasPrefix("minus")
    }

    /// Explicit skips can refer to the same TeX registers. Don't partly render
    /// a mixed expression, even if a document macro introduced an explicit skip.
    static func acceptsBody(_ body: String) -> Bool {
        ![
            #"\medmuskip"#, #"\thickmuskip"#, #"\thinmuskip"#, #"\mskip"#,
            #"\:"#, #"\;"#, #"\>"#, #"\medspace"#, #"\thickspace"#,
            #"\negmedspace"#, #"\negthickspace"#,
            // SwaTex's built-in macros expand these into explicit skips, so they never show up in the source text.
            #"\iff"#, #"\implies"#, #"\impliedby"#, #"\bmod"#,
        ].contains { body.contains($0) }
    }

    func applying(to options: LayoutOptions) -> LayoutOptions {
        options.withFixedMathSpacing(mediumMu: mediumMu, thickMu: thickMu)
    }
}
