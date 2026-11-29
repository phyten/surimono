import Foundation

/// Pseudocode read from any algorithm package, before it becomes HTML.
///
/// Every dialect (algorithmic, algorithmicx, algorithm2e) is read into these lines, so numbering, indentation,
/// keywords and comments print the same way whichever package the manuscript used.
struct LaTeXPseudocode {
    struct Line {
        enum Part {
            /// Keyword HTML, bold unless the document redefined the keyword with its own font.
            case keyword(String)
            case text(String)
        }

        var depth: Int
        var parts: [Part]
        /// The printed number, if the line has one.
        var number: String?
        var id: String?
        var comment: String?
    }

    enum Rules {
        case none
        /// algorithm2e's vertical line beside each block.
        case vertical
    }

    var lines: [Line] = []
    var numberDelimiter = ":"
    var rules = Rules.none

    /// Deeper blocks print at this depth, so a pathological nesting cannot widen the indentation without bound.
    static let maximumDepth = 32
    /// A listing longer than this is a runaway expansion: the rest prints as its source.
    static let maximumLines = 10_000
    /// Blocks open at once. Unclosed blocks beyond this are a runaway listing, read no further.
    static let maximumOpenBlocks = 256
}

/// What the algorithm packages loaded in the preamble, and the definitions made with their commands.
struct LaTeXPseudocodeSettings {
    enum Dialect: Equatable {
        /// algorithmic.sty: `\STATE`, `\IF{…}` … `\ENDIF`.
        case algorithmic
        /// algorithmicx with algpseudocode: `\State`, `\If{…}` … `\EndIf`.
        case algorithmicx
    }

    enum LineStyle {
        case noLine
        case lined
        case vertical
    }

    /// An algorithm2e command defined with one of its `\SetKw…` commands.
    enum Definition: Equatable {
        case keyword(String)
        case function(String)
        case data(String)
        case input(String)
        case block(opening: String, middle: String, closing: String)
        case program(opening: String, middle: String, closing: String)
        case repeatBlock(opening: String, closing: String)
        case comment(opening: String, closing: String)

        /// The length of the source a use copies into the statement it is in.
        var sourceLength: Int {
            switch self {
            case .keyword(let text), .function(let text), .data(let text), .input(let text): text.utf8.count
            case .block(let opening, let middle, let closing), .program(let opening, let middle, let closing):
                opening.utf8.count + middle.utf8.count + closing.utf8.count
            case .repeatBlock(let opening, let closing), .comment(let opening, let closing):
                opening.utf8.count + closing.utf8.count
            }
        }
    }

    static let packageNames: Set<String> = [
        "algorithm", "algorithmic", "algpseudocode", "algorithmicx", "algcompatible", "algorithm2e",
    ]

    var packages: Set<String> = []
    var algorithm2eOptions: Set<String> = []
    var algpseudocodeNoEnd = false
    var algorithmicNoEnd = false
    /// algorithmicx block ends removed with `\algtext*` or `\algnotext`.
    var hiddenTexts: Set<String> = []
    var floatName: String?
    var algorithm2eName: String?
    var definitions: [String: Definition] = [:]
    var printsSemicolons = true
    var numbersLines = false
    var lineStyle = LineStyle.noLine
    var printsEnds = true
    /// algorithmicx texts replaced with `\algrenewtext`, by block name.
    var renamedTexts: [String: String] = [:]
    /// algorithm2e's built-in words given new source with `\SetKwIF` or `\SetKwRepeat`, by the default word.
    var renamedWords: [String: String] = [:]
    /// The algorithm package's float style: ruled (its default), plain or boxed.
    var floatStyle = "ruled"
    /// What follows the number in the caption label of the algorithm being read, and the macro for its name.
    var captionSuffix = ""
    var captionMacro = "algorithmname"

    var usesAlgorithm2e: Bool { packages.contains("algorithm2e") }

    mutating func load(_ package: String, options: [String]) {
        packages.insert(package)
        switch package {
        case "algorithm2e":
            algorithm2eOptions.formUnion(options)
            if options.contains("linesnumbered") { numbersLines = true }
            if options.contains("vlined") { lineStyle = .vertical }
            if options.contains("lined") { lineStyle = .lined }
            if options.contains("noline") { lineStyle = .noLine }
            if options.contains("noend") { printsEnds = false }
        case "algpseudocode", "algcompatible":
            if options.contains("noend") { algpseudocodeNoEnd = true }
        case "algorithmic":
            if options.contains("noend") { algorithmicNoEnd = true }
        case "algorithm":
            if let style = options.last(where: { ["ruled", "plain", "boxed"].contains($0) }) { floatStyle = style }
        default: break
        }
    }

    /// The dialect of an `algorithmic` environment. The packages decide; a document that loads its algorithm
    /// commands from a local style file is recognised by the commands it uses.
    func dialect(of body: String) -> Dialect {
        let modern = !packages.isDisjoint(with: ["algpseudocode", "algorithmicx", "algcompatible"])
        if packages.contains("algorithmic"), !modern { return .algorithmic }
        if modern, !packages.contains("algorithmic") { return .algorithmicx }
        let uppercase = ["\\STATE", "\\IF", "\\FOR", "\\WHILE", "\\REQUIRE", "\\ENSURE", "\\RETURN", "\\REPEAT"]
        let mixed = ["\\State", "\\If", "\\For", "\\While", "\\Require", "\\Ensure", "\\Repeat", "\\Procedure"]
        let first = uppercase.compactMap { body.range(of: $0)?.lowerBound }.min()
        let second = mixed.compactMap { body.range(of: $0)?.lowerBound }.min()
        if let first, second.map({ first < $0 }) ?? true { return .algorithmic }
        return .algorithmicx
    }

    /// Whether `\begin{algorithm}` is algorithm2e's own environment rather than the algorithm package's float.
    func isAlgorithm2eEnvironment(_ name: String, body: String) -> Bool {
        if name == "algorithm2e" || name == "algorithm2e*" { return true }
        if usesAlgorithm2e { return !algorithm2eOptions.contains("algo2e") }
        if packages.contains("algorithm") { return false }
        // No package was seen: algorithm2e's statements end with \; and do not open an algorithmic environment.
        return !body.contains("\\begin{algorithmic}")
            && ["\\;", "\\KwIn", "\\KwOut", "\\eIf", "\\SetAlgo", "\\KwData", "\\ForEach"].contains {
                body.contains($0)
            }
    }
}
