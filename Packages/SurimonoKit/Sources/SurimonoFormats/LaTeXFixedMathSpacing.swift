import Foundation
import SwaTex

/// A narrow parser for fixed spacing declarations at the start of one inline formula.
/// It does not change document defaults or accept TeX register arithmetic.
struct LaTeXFixedMathSpacing {
    let body: String
    let mediumMu: Double?
    let thickMu: Double?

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
            guard !remaining.hasPrefix("plus"), !remaining.hasPrefix("minus") else { return nil }
        }
        let body = String(remaining)
        guard !values.isEmpty, !body.isEmpty, Self.acceptsBody(body) else { return nil }
        return .init(body: body, mediumMu: values["medmuskip"], thickMu: values["thickmuskip"])
    }

    /// Explicit skips can refer to the same TeX registers. Don't partly render
    /// a mixed expression, even if a document macro introduced an explicit skip.
    static func acceptsBody(_ body: String) -> Bool {
        ![
            #"\medmuskip"#, #"\thickmuskip"#, #"\thinmuskip"#, #"\mskip"#,
            #"\:"#, #"\;"#, #"\>"#, #"\medspace"#, #"\thickspace"#,
            #"\negmedspace"#, #"\negthickspace"#,
        ].contains { body.contains($0) }
    }

    func applying(to options: LayoutOptions) -> LayoutOptions {
        options.withFixedMathSpacing(mediumMu: mediumMu, thickMu: thickMu)
    }
}
