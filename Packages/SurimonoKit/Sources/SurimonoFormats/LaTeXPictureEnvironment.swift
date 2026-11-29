import Foundation

/// LaTeX's `picture` environment, written out as the TikZ subset `TikZParser` reads, so one parser, one set of
/// limits and one painter serve both. Coordinates are multiples of `\unitlength`; each object stands at the point
/// its `\put` names. Anything outside the listed commands refuses the whole picture, as an unknown TikZ key does.
struct LaTeXPictureEnvironment {
    /// Objects one picture may draw, counting every copy a `\multiput` makes. The parser's own shape limit is the
    /// same, so a picture refused here would be refused there.
    static let maximumObjects = 5_000
    /// The TikZ text one picture may become: the parser's own limit, checked before each line is written so a
    /// repeated long label is refused before it is built.
    static let maximumBytes = 2_000_000
    /// The largest coordinate written. TikZ's own numbers stop at 1e9; a scaled value past it refuses the picture.
    static let maximumCoordinate = 1e9

    private let unit: Double
    private let unitName: String
    private var lineWidth = "0.4pt"
    private var objects = 0
    private var bytes = 0
    private var output: [String] = []

    /// `unitLength` is the length `\unitlength` held when the picture began, such as `1pt` or `0.1mm`.
    static func tikz(_ body: String, unitLength: String) throws -> String {
        guard
            let match = unitLength.tikzTrimmed.wholeMatch(
                of: /([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*(pt|bp|mm|cm|in|pc|em|ex)/),
            let magnitude = Double(match.1), magnitude.isFinite, magnitude > 0, magnitude <= 1e4
        else { throw TikZError("unitlength") }
        var picture = LaTeXPictureEnvironment(unit: magnitude, unitName: String(match.2))
        var input = TikZScanner(body)
        let size = try picture.pair(&input)
        input.space()
        let origin = input.tail.first == "(" ? try picture.pair(&input) : (0, 0)
        guard size.0 >= 0, size.1 >= 0 else { throw TikZError("picture size") }
        // An invisible frame keeps the box LaTeX reserves, which may be larger than the ink.
        try picture.emit(
            "\\path \(picture.point(origin.0, origin.1)) rectangle \(picture.point(origin.0 + size.0, origin.1 + size.1));"
        )
        try picture.commands(&input, depth: 0)
        return picture.output.joined(separator: "\n")
    }

    private init(unit: Double, unitName: String) {
        self.unit = unit
        self.unitName = unitName
    }

    private func length(_ value: Double) throws -> String {
        let scaled = (value * unit * 1e6).rounded() / 1e6
        guard scaled.isFinite, abs(scaled) <= Self.maximumCoordinate else { throw TikZError("picture coordinate") }
        return (scaled.rounded() == scaled ? String(Int(scaled)) : String(scaled)) + unitName
    }

    private func point(_ x: Double, _ y: Double) throws -> String { "(\(try length(x)),\(try length(y)))" }

    private mutating func emit(_ line: String) throws {
        bytes += line.utf8.count + 1
        guard bytes <= Self.maximumBytes else { throw TikZError("picture limit") }
        output.append(line)
    }

    private func number(_ raw: String) throws -> Double {
        let text = raw.tikzTrimmed
        guard text.utf8.count <= 32, let value = Double(text), value.isFinite, abs(value) <= 1e6 else {
            throw TikZError("picture coordinate")
        }
        return value
    }

    private func pair(_ input: inout TikZScanner) throws -> (Double, Double) {
        let parts = try TikZScanner.split(input.group("(", ")"), at: ",")
        guard parts.count == 2 else { throw TikZError("picture coordinate") }
        return (try number(parts[0]), try number(parts[1]))
    }

    private mutating func count(_ copies: Int = 1) throws {
        objects += copies
        guard objects <= Self.maximumObjects else { throw TikZError("picture limit") }
    }

    /// Top-level picture commands. A brace group keeps the line thickness it changes, as TeX's grouping does.
    private mutating func commands(_ input: inout TikZScanner, depth: Int) throws {
        guard depth <= 32 else { throw TikZError("picture group") }
        while true {
            input.space()
            guard let first = input.tail.first else { return }
            if first == "{" {
                let saved = lineWidth
                var group = TikZScanner(try input.group("{", "}"))
                try commands(&group, depth: depth + 1)
                lineWidth = saved
                continue
            }
            guard input.take("\\") else { throw TikZError(String(input.tail.prefix(24))) }
            let command = try input.word()
            switch command {
            case "put":
                let at = try pair(&input)
                try object(input.group("{", "}"), at: at)
            case "multiput":
                let at = try pair(&input)
                let step = try pair(&input)
                let copies = try number(input.group("{", "}"))
                guard copies >= 0, copies.rounded() == copies else { throw TikZError("multiput") }
                let body = try input.group("{", "}")
                // Counting first refuses a huge repetition before any copy is written, by number and by the text
                // each copy adds: a node repeats its whole label.
                try count(Int(copies))
                objects -= Int(copies)
                let (each, overflow) = (body.utf8.count + 128).multipliedReportingOverflow(by: Int(copies))
                guard !overflow, bytes + each <= Self.maximumBytes else { throw TikZError("picture limit") }
                for i in 0..<Int(copies) {
                    try object(body, at: (at.0 + Double(i) * step.0, at.1 + Double(i) * step.1))
                }
            case "qbezier": try curve(&input, at: (0, 0))
            case "thinlines": lineWidth = "0.4pt"
            case "thicklines": lineWidth = "0.8pt"
            case "linethickness": lineWidth = try thickness(input.group("{", "}"))
            default: throw TikZError("\\" + command)
            }
        }
    }

    private func thickness(_ raw: String) throws -> String {
        guard let match = raw.tikzTrimmed.wholeMatch(of: /((?:\d+(?:\.\d*)?|\.\d+))\s*(pt|bp|mm|cm|in|pc)/),
            let value = Double(match.1), value.isFinite, value <= 100
        else { throw TikZError("linethickness") }
        return raw.tikzTrimmed.replacingOccurrences(of: " ", with: "")
    }

    private static let pictureCommands = [
        "\\put", "\\multiput", "\\line", "\\vector", "\\circle", "\\oval", "\\qbezier", "\\bezier", "\\makebox",
        "\\framebox", "\\dashbox", "\\frame", "\\includegraphics", "\\begin", "\\thicklines", "\\linethickness",
    ]

    /// One object at a point. A box or plain text becomes a node; text must not hide another picture command.
    private mutating func object(_ source: String, at p: (Double, Double)) throws {
        var input = TikZScanner(source)
        input.space()
        try count()
        let style = "line width=\(lineWidth)"
        if input.tail.hasPrefix("\\") {
            var probe = input
            _ = probe.take("\\")
            let command = (try? probe.word()) ?? ""
            let star = probe.take("*")
            switch command {
            case "line", "vector":
                input = probe
                let direction = try pair(&input)
                let extent = try number(input.group("{", "}"))
                try finish(input)
                let (dx, dy) = try Self.slope(direction, extent)
                let tip = command == "vector" ? ",-Latex" : ""
                try emit(
                    "\\draw[\(style)\(tip)] \(point(p.0, p.1)) -- \(point(p.0 + dx, p.1 + dy));")
                return
            case "circle":
                input = probe
                let diameter = try number(input.group("{", "}"))
                try finish(input)
                guard diameter > 0 else { throw TikZError("circle") }
                try emit(
                    star
                        ? "\\fill \(point(p.0, p.1)) circle (\(length(diameter / 2)));"
                        : "\\draw[\(style)] \(point(p.0, p.1)) circle (\(length(diameter / 2)));")
                return
            case "makebox", "framebox":
                input = probe
                input.space()
                guard input.tail.first == "(" else { throw TikZError("\\" + command) }
                let size = try pair(&input)
                let position = try input.options()
                let text = try input.group("{", "}")
                try finish(input)
                if command == "framebox" {
                    try emit(
                        "\\draw[\(style)] \(point(p.0, p.1)) rectangle \(point(p.0 + size.0, p.1 + size.1));")
                }
                guard !text.tikzTrimmed.isEmpty else { return }
                try node(text, box: size, position: position, at: p)
                return
            case "qbezier":
                input = probe
                try curve(&input, at: p)
                try finish(input)
                return
            default: break
            }
        }
        let text = source.tikzTrimmed
        guard !text.isEmpty else { return }
        for command in Self.pictureCommands where text.contains(command) { throw TikZError(command) }
        // LaTeX puts the left end of the text's baseline at the point.
        try emit("\\node[inner sep=0pt,anchor=base west] at \(point(p.0, p.1)) {\(text)};")
    }

    private func finish(_ input: TikZScanner) throws {
        var rest = input
        rest.space()
        guard rest.tail.isEmpty else { throw TikZError(String(rest.tail.prefix(24))) }
    }

    /// `\makebox(w,h)[pos]{text}`: the letters l, r, t and b push the text to that side of the box; it is
    /// centered otherwise.
    private mutating func node(_ text: String, box: (Double, Double), position: String, at p: (Double, Double))
        throws
    {
        let letters = Set(position.tikzTrimmed)
        guard letters.isSubset(of: ["l", "r", "t", "b", "c", "s"]) else { throw TikZError("makebox position") }
        let x = letters.contains("l") ? p.0 : letters.contains("r") ? p.0 + box.0 : p.0 + box.0 / 2
        let y = letters.contains("b") ? p.1 : letters.contains("t") ? p.1 + box.1 : p.1 + box.1 / 2
        let vertical = letters.contains("t") ? "north" : letters.contains("b") ? "south" : ""
        let horizontal = letters.contains("l") ? "west" : letters.contains("r") ? "east" : ""
        let anchor = [vertical, horizontal].filter { !$0.isEmpty }.joined(separator: " ")
        try emit(
            "\\node[inner sep=0pt,anchor=\(anchor.isEmpty ? "center" : anchor)] at \(point(x, y)) {\(text)};")
    }

    /// `\qbezier[n](p0)(p1)(p2)` is a quadratic curve; TikZ draws its cubic with the controls two thirds of the
    /// way to the middle point.
    private mutating func curve(_ input: inout TikZScanner, at p: (Double, Double)) throws {
        _ = try input.options()
        let a = try pair(&input)
        let b = try pair(&input)
        let c = try pair(&input)
        func at(_ q: (Double, Double)) throws -> String { try point(p.0 + q.0, p.1 + q.1) }
        let c1 = (a.0 + 2 * (b.0 - a.0) / 3, a.1 + 2 * (b.1 - a.1) / 3)
        let c2 = (c.0 + 2 * (b.0 - c.0) / 3, c.1 + 2 * (b.1 - c.1) / 3)
        try emit("\\draw[line width=\(lineWidth)] \(at(a)) .. controls \(at(c1)) and \(at(c2)) .. \(at(c));")
    }

    /// A line's length is its horizontal extent, or its vertical one when it is vertical.
    private static func slope(_ direction: (Double, Double), _ extent: Double) throws -> (Double, Double) {
        guard extent >= 0, direction != (0, 0) else { throw TikZError("line slope") }
        if direction.0 == 0 { return (0, direction.1 > 0 ? extent : -extent) }
        let dx = direction.0 > 0 ? extent : -extent
        return (dx, extent * direction.1 / abs(direction.0))
    }
}
