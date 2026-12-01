import Foundation

struct TikZScope {
    var values: [String: Any] = [:]
    var definitions: [String: String] = [:]
    /// `level distance` and `sibling distance` only steer the child layout of a tree, so they stay
    /// out of the node and path styles that reach the painter.
    var tree = ["level distance": "15mm", "sibling distance": "15mm"]
    /// Built-in keys that a `/.append style` extended rather than replaced: PGF still runs the key's own code
    /// and then the appended style.
    var appendedBuiltIns: Set<String> = []
}

extension TikZParser {
    /// Keys this reader implements itself whose PGF code a picture may extend with `/.append style`.
    static let builtInStyleKeys: Set<String> = ["label", "label distance"]
    static let directions = [
        "above", "below", "left", "right", "above right", "above left", "below right", "below left",
    ]
    static let anchors = [
        "center", "base", "east", "west", "south", "north", "north east", "north west", "south east", "south west",
        "base west", "base east",
    ]
    static let widths = [
        "ultra thin": "0.1pt", "very thin": "0.2pt", "thin": "0.4pt", "semithick": "0.6pt",
        "thick": "0.8pt", "very thick": "1.2pt", "ultra thick": "1.6pt",
    ]
    static let fonts: Set<String> = [
        "tiny", "scriptsize", "footnotesize", "small", "normalsize", "large", "Large", "LARGE", "huge", "Huge",
        "bfseries", "mdseries", "itshape", "slshape", "upshape", "sffamily", "rmfamily", "ttfamily",
    ]

    func length(_ source: String, variable: Double? = nil) throws -> String {
        let raw = source.tikzUnbraced
        let unit = ["cm", "mm", "pt", "bp", "em", "ex", "in", "pc"].first { raw.hasSuffix($0) } ?? ""
        let number = String(raw.dropLast(unit.count)).tikzTrimmed
        let value = try scalar(number, variable: variable)
        return tikzNumber(value) + unit
    }

    func scalar(_ raw: String, variable: Double? = nil) throws -> Double {
        guard raw.utf8.count <= 512 else { throw TikZError("expression") }
        if let value = Double(raw), value.isFinite, abs(value) <= 1e9 { return value }
        guard let value = try? PGFMath.evaluate(raw.tikzUnbraced, x: variable), value.isFinite, abs(value) <= 1e9
        else { throw TikZError(raw) }
        return value
    }

    func plotTension(_ value: String) throws -> Double {
        let tension = try scalar(value)
        guard abs(tension) <= 10 else { throw TikZError("plot tension") }
        return tension
    }

    func normalizedAnchor(_ anchor: String) throws -> String {
        if Self.anchors.contains(anchor) { return anchor }
        return tikzNumber(try scalar(anchor))
    }

    func tikzNumber(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(value)
    }

    func style(_ options: String, scope: TikZScope, kind: String) throws -> [String: Any] {
        var state = scope
        if ["path", "draw", "fill", "filldraw", "clip", "node", "coordinate"].contains(kind),
            let every = scope.definitions["every path"]
        {
            try apply(every, to: &state, kind: kind)
        }
        if kind == "node", let every = scope.definitions["every node"] {
            try apply(every, to: &state, kind: kind)
        }
        if ["draw", "filldraw"].contains(kind), state.values["draw"] == nil || state.values["draw"] as? String == "none"
        {
            state.values["draw"] = "currentColor"
        }
        if ["fill", "filldraw"].contains(kind), state.values["fill"] == nil || state.values["fill"] as? String == "none"
        {
            state.values["fill"] = "currentColor"
        }
        try apply(options, to: &state, kind: kind)
        for key in ["draw", "fill"] {
            if state.values[key] as? String == "currentColor" {
                state.values[key] = state.values["color"] ?? "#000000"
            } else if state.values[key] == nil {
                state.values[key] = "none"
            }
        }
        if !["path", "draw", "fill", "filldraw", "clip"].contains(kind) {
            state.values.removeValue(forKey: Self.toOptionsKey)
        }
        if state.values["decorates brace"] != nil, state.values["brace"] == nil {
            throw TikZError("decorate without brace")
        }
        if kind == "to" {
            // A bend sets both angles relative to the line; mixing it with absolute angles, or a looseness with
            // neither, needs PGF's own bookkeeping, so the picture is refused instead of drawn differently.
            let bends = state.values["bend left"] != nil || state.values["bend right"] != nil
            let angles = state.values["in"] != nil || state.values["out"] != nil
            if bends && angles { throw TikZError("bend with in/out") }
            if state.values["looseness"] != nil && !bends && !angles { throw TikZError("looseness") }
        }
        return state.values
    }

    func apply(_ options: String, to state: inout TikZScope, kind: String, depth: Int = 0) throws {
        guard depth < 24, options.utf8.count <= work else { throw TikZError("style limit") }
        work -= options.utf8.count
        var unsupported: [String] = []
        for item in try TikZScanner.split(options, at: ",") where !item.isEmpty {
            // '=' in an arrow-tip argument belongs to the tip. Only a top-level '=' starts a key value.
            let parts = try TikZScanner.split(item, at: "=")
            let key = parts[0]
            let assigned = parts.count > 1
            let value = parts.dropFirst().joined(separator: "=").tikzUnbraced
            func bare() throws {
                guard !assigned else { throw TikZError(key) }
            }
            func oneOf(_ choices: [String]) throws -> String {
                guard choices.contains(value) else { throw TikZError(item) }
                return value
            }
            // Path geometry, node placement and the to-path handler each consume different keys.
            // A known key in the wrong handler is as unsafe as an unknown one.
            let nodeOnly = [
                "shape", "rectangle", "circle", "ellipse", "diamond", "align", "anchor",
                "minimum width", "minimum height", "minimum size", "inner sep", "outer sep",
                "text width", "midway", "near start", "near end", "pos", "sloped",
            ]
            if nodeOnly.contains(key), kind != "node", kind != "scope" { throw TikZError(key) }
            if kind == "to", !Self.toKeys.contains(key) { throw TikZError(key) }
            if kind == "coordinate", key != "x", key != "y",
                !["xshift", "yshift", "shift", "rotate", "scale", "xscale", "yscale"].contains(key)
            {
                throw TikZError(key)
            }
            if kind == "node", ["scale", "xscale", "yscale", "shift", "xshift", "yshift"].contains(key) {
                throw TikZError(key)
            }
            if let suffix = Self.codeHandlers.first(where: { key.hasSuffix($0) }) {
                // A code key runs arbitrary TeX. Defining one draws nothing, so a picture may carry the
                // definition; using it refuses the whole picture.
                guard kind == "scope", assigned else { throw TikZError(key) }
                let name = String(key.dropLast(suffix.count)).tikzTrimmed
                guard !name.isEmpty, !name.contains("/") else { throw TikZError(key) }
                state.definitions[name] = Self.codeDefinition
                state.appendedBuiltIns.remove(name)
            } else if let suffix = ["/.append style", "/.style"].first(where: { key.hasSuffix($0) }) {
                guard kind == "scope", assigned else { throw TikZError(key) }
                let name = String(key.dropLast(suffix.count)).tikzTrimmed
                guard !name.isEmpty, !name.contains("/") else { throw TikZError(key) }
                if suffix == "/.append style", let previous = state.definitions[name] {
                    guard previous.utf8.count + value.utf8.count < 100_000 else { throw TikZError(key) }
                    state.definitions[name] = previous + "," + value
                } else {
                    state.definitions[name] = value
                    if suffix == "/.append style", Self.builtInStyleKeys.contains(name) {
                        state.appendedBuiltIns.insert(name)
                    } else {
                        state.appendedBuiltIns.remove(name)
                    }
                }
            } else if let definition = state.definitions[key] {
                // The built-in part of an extended key is drawn only by a standalone node, which expands the
                // appended style itself; anywhere else the key would lose that part.
                guard !state.appendedBuiltIns.contains(key) else { throw TikZError(key) }
                guard definition != Self.codeDefinition, assigned == definition.contains("#1") else {
                    throw TikZError(key)
                }
                let occurrences = definition.components(separatedBy: "#1").count - 1
                guard occurrences == 0 || value.utf8.count <= work / occurrences else { throw TikZError("style limit") }
                try apply(
                    definition.replacingOccurrences(of: "#1", with: value), to: &state, kind: kind, depth: depth + 1)
            } else if let width = Self.widths[key] {
                try bare()
                state.values["line width"] = width
            } else if Self.directions.contains(key) {
                guard kind == "node" else { throw TikZError(key) }
                guard state.values["anchor"] == nil else { throw TikZError("anchor with " + key) }
                var tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                if let of = tokens.firstIndex(of: "of") {
                    guard of + 2 == tokens.count, let reference = tokens.last else { throw TikZError(item) }
                    _ = try named(reference)
                    tokens = Array(tokens.prefix(of))
                }
                if !tokens.isEmpty { try distances(tokens.joined(separator: " ")) }
                for direction in Self.directions { state.values.removeValue(forKey: direction) }
                state.values[key] = value
            } else if let angle = Self.legacyPlacements[key] {
                guard kind == "node", assigned, state.values["anchor"] == nil,
                    !Self.directions.contains(where: { state.values[$0] != nil })
                else { throw TikZError(key) }
                _ = try named(value)
                state.values[Self.legacyPlacementKey] = [value, angle] as [Any]
            } else if kind != "to", kind != "node", Self.toKeys.contains(key) {
                // On a path these keys configure each `to` operation of that path, as in TikZ.
                var options = state.values[Self.toOptionsKey] as? [String: Any] ?? [:]
                if key.hasPrefix("bend ") {
                    options["bend left"] = nil
                    options["bend right"] = nil
                }
                options[key] = try toValue(key, value, assigned: assigned)
                state.values[Self.toOptionsKey] = options
            } else if !assigned, let color = LaTeXSymbols.cssColor(key, defined: colors) {
                setColor(color, in: &state)
            } else if ["->", "<-", "<->", "|-|", "-"].contains(key) || key.hasPrefix("-{") || key == "-Latex"
                || key == "-Stealth" || key == "-To"
            {
                try bare()
                state.values["arrows"] = key.hasPrefix("-") && key.count > 2 ? "->" : key
                if key.hasPrefix("-"), key.count > 2 { try tip(String(key.dropFirst()), to: &state) }
            } else {
                switch key {
                case "use as bounding box":
                    guard kind == "path" else { throw TikZError(key) }
                    try bare()
                    state.values[key] = true
                case "decorate":
                    guard ["draw", "path"].contains(kind) else { throw TikZError(key) }
                    try bare()
                    state.values["decorates brace"] = true
                case "decoration":
                    guard ["draw", "path"].contains(kind), assigned else { throw TikZError(key) }
                    // PGF keeps decoration keys set earlier (a style, a previous `decoration`) and
                    // only overrides the ones given here.
                    var style = state.values["brace"] as? [String: Any] ?? [:]
                    var brace = state.values["brace"] != nil
                    for option in try TikZScanner.split(value, at: ",") {
                        let pair = try TikZScanner.split(option, at: "=")
                        switch pair.first {
                        case "brace" where pair.count == 1: brace = true
                        case "name" where pair == ["name", "brace"]: brace = true
                        case "amplitude" where pair.count == 2: style["amplitude"] = try length(pair[1])
                        case "aspect" where pair.count == 2:
                            let v = try scalar(pair[1])
                            guard v > 0, v < 1 else { throw TikZError("brace aspect") }
                            style["aspect"] = v
                        case "mirror" where pair.count == 1 || pair == ["mirror", "true"]: style["mirror"] = true
                        case "mirror" where pair == ["mirror", "false"]: style["mirror"] = false
                        default: throw TikZError("brace decoration")
                        }
                    }
                    guard brace else { throw TikZError("decoration") }
                    state.values["brace"] = style
                case ">": try tip(value, to: &state)
                case "even odd rule", "nonzero rule":
                    guard ["path", "draw", "fill", "filldraw", "clip", "scope"].contains(kind)
                    else { throw TikZError(key) }
                    try bare()
                    state.values["fill rule"] = key == "even odd rule" ? "evenodd" : "nonzero"
                case "draw", "fill", "text", "color":
                    if !assigned, key == "draw" || key == "fill" {
                        state.values[key] = "currentColor"
                    } else if value == "none", key == "draw" || key == "fill" {
                        state.values[key] = value
                    } else if let color = LaTeXSymbols.cssColor(value, defined: colors) {
                        if key == "color" { setColor(color, in: &state) } else { state.values[key] = color }
                    } else {
                        throw TikZError(item)
                    }
                case "solid", "dashed", "dotted", "densely dashed", "loosely dashed":
                    try bare()
                    let dashes = [
                        "solid": "", "dashed": "on 3pt off 3pt", "dotted": "on 0.4pt off 2pt",
                        "densely dashed": "on 3pt off 2pt", "loosely dashed": "on 3pt off 6pt",
                    ]
                    state.values["dash pattern"] = dashes[key]
                case "dash pattern":
                    let parts = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                    guard parts.count >= 4, parts.count.isMultiple(of: 4) else { throw TikZError(item) }
                    for i in stride(from: 0, to: parts.count, by: 2) {
                        guard parts[i] == (i.isMultiple(of: 4) ? "on" : "off") else { throw TikZError(item) }
                        _ = try length(parts[i + 1])
                    }
                    state.values[key] = value
                case "rounded corners": state.values[key] = assigned ? try length(value) : "4pt"
                case "pattern": state.values[key] = try oneOf(["north east lines"])
                case "line cap": state.values[key] = try oneOf(["butt", "round", "rect"])
                case "line join": state.values[key] = try oneOf(["miter", "round", "bevel"])
                case "line width", "minimum width", "minimum height", "minimum size", "inner sep", "outer sep",
                    "text width", "x", "y", "step":
                    state.values[key] = try length(value)
                case "font":
                    let declarations = value.replacingOccurrences(of: " ", with: "")
                    let tokens = declarations.split(separator: "\\").map(String.init)
                    guard !tokens.isEmpty, tokens.allSatisfy(Self.fonts.contains),
                        declarations == tokens.map({ "\\" + $0 }).joined()
                    else { throw TikZError(item) }
                    state.values[key] = declarations
                case "node distance":
                    try distances(value)
                    state.values[key] = value
                case "opacity", "fill opacity":
                    let opacity = try scalar(value)
                    guard (0...1).contains(opacity) else { throw TikZError(item) }
                    state.values[key] = opacity
                case "smooth", "sharp plot":
                    guard ["path", "draw", "fill", "filldraw", "clip", "scope"].contains(kind)
                    else { throw TikZError(key) }
                    try bare()
                    state.values["smooth"] = key == "smooth"
                case "tension":
                    guard ["path", "draw", "fill", "filldraw", "clip", "scope"].contains(kind), assigned
                    else { throw TikZError(key) }
                    state.values[key] = try plotTension(value)
                case "rotate" where kind == "node": state.values[key] = try scalar(value)
                case "scale", "xscale", "yscale", "rotate", "shift", "xshift", "yshift":
                    var transforms = state.values["transforms"] as? [[Any]] ?? []
                    guard transforms.count < 64 else { throw TikZError("transform limit") }
                    let operand: Any
                    switch key {
                    case "shift": operand = try coordinate(value)
                    case "xshift", "yshift": operand = try length(value)
                    default: operand = try scalar(value)
                    }
                    transforms.append([key, operand])
                    state.values["transforms"] = transforms
                case "rectangle", "circle", "ellipse", "diamond":
                    try bare()
                    state.values["shape"] = key
                case "shape": state.values[key] = try oneOf(["rectangle", "circle", "ellipse", "diamond"])
                case "anchor":
                    guard !Self.directions.contains(where: { state.values[$0] != nil }) else {
                        throw TikZError("direction with anchor")
                    }
                    state.values[key] = try normalizedAnchor(value)
                case "align": state.values[key] = try oneOf(["left", "center", "right"])
                case "midway", "near start", "near end":
                    try bare()
                    state.values["pos"] = key == "midway" ? 0.5 : (key == "near start" ? 0.25 : 0.75)
                case "pos": state.values[key] = try scalar(value)
                case "sloped":
                    try bare()
                    state.values[key] = true
                case "level distance", "sibling distance":
                    guard kind == "scope", assigned else { throw TikZError(key) }
                    state.tree[key] = try length(value)
                case "in", "out", "bend left", "bend right", "looseness":
                    guard kind == "to" else { throw TikZError(key) }
                    // The later bend wins, as in TikZ.
                    if key.hasPrefix("bend ") {
                        state.values.removeValue(forKey: "bend left")
                        state.values.removeValue(forKey: "bend right")
                    }
                    state.values[key] = try toValue(key, value, assigned: assigned)
                default:
                    // No unknown cosmetic key is ignored. Only keys handled above can change a picture.
                    if unsupported.count < 12 { unsupported.append(key) }
                }
            }
        }
        if !unsupported.isEmpty { throw TikZError(unsupported.joined(separator: ", ")) }
    }

    static let toKeys: Set<String> = ["in", "out", "bend left", "bend right", "looseness"]
    static let toOptionsKey = "to options"
    static let legacyPlacementKey = "legacy placement"
    /// TikZ's old `<direction> of=<node>` keys put the node's center at this polar angle from the other's center.
    static let legacyPlacements: [String: Double] = [
        "above of": 90, "below of": -90, "left of": 180, "right of": 0,
        "above left of": 135, "above right of": 45, "below left of": -135, "below right of": -45,
    ]
    static let codeHandlers = ["/.code args", "/.code 2 args", "/.code", "/.ecode"]
    static let codeDefinition = "\u{0}code"

    private func toValue(_ key: String, _ value: String, assigned: Bool) throws -> Double {
        if key == "looseness" {
            guard assigned else { throw TikZError(key) }
            let factor = try scalar(value)
            guard factor > 0, factor <= 100 else { throw TikZError(key) }
            return factor
        }
        guard assigned || key.hasPrefix("bend ") else { throw TikZError(key) }
        return assigned ? try scalar(value) : 30
    }

    /// A later color replaces active ink, including explicit draw/fill colors. It never enables a
    /// disabled paint operation on its own.
    private func setColor(_ color: String, in state: inout TikZScope) {
        state.values["color"] = color
        state.values.removeValue(forKey: "text")
        for channel in ["draw", "fill"] {
            if let current = state.values[channel] as? String, current != "none" {
                state.values[channel] = "currentColor"
            }
        }
    }

    private func distances(_ value: String) throws {
        let parts = value.components(separatedBy: " and ")
        guard parts.count <= 2 else { throw TikZError(value) }
        for part in parts { _ = try length(part) }
    }

    private func tip(_ value: String, to state: inout TikZScope) throws {
        var scanner = TikZScanner(value.tikzUnbraced)
        let name = try scanner.word()
        guard ["Latex", "Stealth", "To", "latex", "stealth", "to"].contains(name) else { throw TikZError(value) }
        state.values[">"] = name
        state.values.removeValue(forKey: "tip length")
        state.values.removeValue(forKey: "tip width")
        state.values.removeValue(forKey: "tip scale")
        let options = try scanner.options()
        for option in try TikZScanner.split(options, at: ",") where !option.isEmpty {
            guard ["Latex", "Stealth", "To"].contains(name) else { throw TikZError(value) }
            let values = try TikZScanner.split(option, at: "=")
            guard values.count == 2 else { throw TikZError(value) }
            switch values[0] {
            case "length": state.values["tip length"] = try length(values[1])
            // The To tip has a fixed shape; only the two filled tips take a width of their own.
            case "width" where name != "To": state.values["tip width"] = try length(values[1])
            case "scale":
                let factor = try scalar(values[1])
                guard factor > 0, factor <= 10 else { throw TikZError("arrow scale") }
                state.values["tip scale"] = factor
            default: throw TikZError(value)
            }
        }
        scanner.space()
        guard scanner.tail.isEmpty else { throw TikZError(value) }
    }
}
