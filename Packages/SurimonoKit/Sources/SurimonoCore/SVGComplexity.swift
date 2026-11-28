import Foundation

/// How many elements an SVG asks WebKit to draw once every reference is followed, counted from the markup alone.
///
/// A `<use>` draws a copy of what it points at, and a pattern, filter, mask, clip path, marker or gradient is drawn
/// again for each element that refers to it with `url(#…)` (in an attribute, a `style` attribute or a `<style>`
/// sheet) or inherits from it with `href="#…"`. Ten references to a group that holds ten references to the next group,
/// eleven levels down, is a short file that draws 10^11 rectangles: WebKit then works past any deadline (the seconds an
/// image may take, and the few seconds the robustness tests allow). Such files are refused before WebKit draws them.
enum SVGComplexity {
    enum Verdict: Equatable {
        case withinLimit
        /// Draws too much, refers to itself, or the count ran out of time.
        case tooComplex
        /// The markup could not be read to its end, so the count is incomplete.
        case unreadable
    }

    /// Elements drawn after following references. An ordinary drawing, even a detailed map, draws tens of thousands;
    /// a quarter of a million leaves room for those while keeping WebKit's work to a few seconds at worst.
    static let maximumDrawnElements = 250_000
    /// References recorded while counting, and stylesheet matches tried. Each costs the counter memory and time even
    /// when it points nowhere, so a file cannot make the count itself the slow part.
    static let maximumReferences = 1_000_000

    /// Elements whose `href` draws, or inherits from, what it points at. A link (`<a href="#…">`) only jumps.
    static let expandingElements: Set<String> = [
        "use", "pattern", "linearGradient", "radialGradient", "filter", "feImage",
    ]

    /// Counts the whole document, checking `deadline` and task cancellation as it goes.
    static func verdict(_ data: Data, until deadline: ContinuousClock.Instant?) -> Verdict {
        let counter = Counter(deadline: deadline)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = counter
        let finished = parser.parse()
        if counter.exceeded { return .tooComplex }
        // A count of part of the file says nothing about the rest; WebKit would not draw a malformed file either.
        guard finished else { return .unreadable }
        guard counter.applyStyleSheets() else { return .tooComplex }
        return counter.drawnElements().map { $0 <= maximumDrawnElements ? .withinLimit : .tooComplex } ?? .tooComplex
    }

    /// The markup as a tree of the elements that carry an `id`, each holding what it draws directly.
    private final class Counter: NSObject, XMLParserDelegate {
        struct Node {
            var elements = 0
            var references: [String] = []
            var children: [Int] = []
        }
        /// What a stylesheet rule can select an element by.
        struct Element {
            let owner: Int
            let name: String
            let classes: [String]
            let id: String?
        }
        let deadline: ContinuousClock.Instant?
        // Node 0 holds everything outside an element with an id.
        var nodes = [Node()]
        var identifiers: [String: Int] = [:]
        /// For each open element, the node it adds to.
        var open: [Int] = []
        var elements: [Element] = []
        var references = 0
        var styleDepth = 0
        var styleSheet = ""
        var exceeded = false

        init(deadline: ContinuousClock.Instant?) { self.deadline = deadline }

        /// Out of time or cancelled; checked every so often rather than on every element.
        private func expired(_ step: Int) -> Bool {
            guard step % 1_024 == 0 else { return false }
            return Task.isCancelled || deadline.map { ContinuousClock.now >= $0 } == true
        }

        private func add(_ targets: [String], to node: Int) -> Bool {
            references += targets.count
            guard references <= SVGComplexity.maximumReferences else { return false }
            nodes[node].references += targets
            return true
        }

        func parser(
            _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
            qualifiedName: String?, attributes: [String: String]
        ) {
            let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
            var owner = open.last ?? 0
            let id = attributes["id"].flatMap { $0.isEmpty ? nil : $0 }
            if let id, identifiers[id] == nil {
                let node = nodes.count
                nodes.append(Node())
                nodes[owner].children.append(node)
                identifiers[id] = node
                owner = node
            }
            nodes[owner].elements += 1
            var targets: [String] = []
            for (attribute, value) in attributes {
                if attribute == "href" || attribute.hasSuffix(":href") {
                    if SVGComplexity.expandingElements.contains(name), value.hasPrefix("#") {
                        targets.append(String(value.dropFirst()))
                    }
                } else {
                    targets += SVGComplexity.urlTargets(value)
                }
            }
            let classes = (attributes["class"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
            elements.append(Element(owner: owner, name: name, classes: classes, id: id))
            open.append(owner)
            if name == "style" { styleDepth += 1 }
            // Even without references the file draws too much; the count need not go on.
            if !add(targets, to: owner) || elements.count > SVGComplexity.maximumDrawnElements
                || expired(elements.count)
            {
                exceeded = true
                parser.abortParsing()
            }
        }

        func parser(
            _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?
        ) {
            _ = open.popLast()
            if elementName.split(separator: ":").last == "style" { styleDepth = max(0, styleDepth - 1) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if styleDepth > 0 { styleSheet += string }
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            if styleDepth > 0 { styleSheet += String(decoding: block, as: UTF8.self) }
        }

        /// Adds each `url(#…)` in a `<style>` sheet to every element its rule could select. Only the last compound
        /// of each selector is matched (its type, classes and id), so a rule may count for more elements than it
        /// applies to; that errs towards refusing, never towards drawing too much.
        func applyStyleSheets() -> Bool {
            guard !styleSheet.isEmpty else { return true }
            var byClass: [String: [Int]] = [:]
            var byID: [String: [Int]] = [:]
            var byName: [String: [Int]] = [:]
            for (index, element) in elements.enumerated() {
                for name in Set(element.classes) { byClass[name, default: []].append(index) }
                if let id = element.id { byID[id, default: []].append(index) }
                byName[element.name, default: []].append(index)
            }
            var step = 0
            for rule in SVGComplexity.rules(styleSheet) {
                for selector in rule.selectors {
                    let compound = SVGComplexity.compound(selector)
                    let candidates: [Int]
                    if let id = compound.id {
                        candidates = byID[id] ?? []
                    } else if let first = compound.classes.first {
                        candidates = byClass[first] ?? []
                    } else if let name = compound.name {
                        candidates = byName[name] ?? []
                    } else {
                        candidates = Array(elements.indices)
                    }
                    for index in candidates {
                        step += 1
                        if step > SVGComplexity.maximumReferences || expired(step) { return false }
                        let element = elements[index]
                        guard compound.name.map({ $0 == element.name }) ?? true,
                            compound.classes.allSatisfy(element.classes.contains)
                        else { continue }
                        guard add(rule.targets, to: element.owner) else { return false }
                    }
                }
            }
            return true
        }

        /// The elements drawn from node 0, each reference counting what it points at; nil for a reference cycle.
        /// Worked without recursion, since the nesting comes from the file.
        func drawnElements() -> Int? {
            let limit = SVGComplexity.maximumDrawnElements + 1
            var cost = [Int?](repeating: nil, count: nodes.count)
            var visiting = [Bool](repeating: false, count: nodes.count)
            func dependencies(_ node: Int) -> [Int] {
                nodes[node].children + nodes[node].references.compactMap { identifiers[$0] }
            }
            var stack: [(node: Int, expanded: Bool)] = [(0, false)]
            while let (node, expanded) = stack.popLast() {
                if cost[node] != nil { continue }
                if expanded {
                    visiting[node] = false
                    // References beyond the limit saturate there; the answer is already "too many".
                    var total = nodes[node].elements
                    for child in nodes[node].children { total = min(limit, total + (cost[child] ?? 0)) }
                    for reference in nodes[node].references {
                        if let target = identifiers[reference] { total = min(limit, total + (cost[target] ?? 0)) }
                    }
                    cost[node] = total
                    continue
                }
                if visiting[node] { return nil }
                visiting[node] = true
                stack.append((node, true))
                for next in dependencies(node) where cost[next] == nil {
                    if visiting[next] { return nil }
                    stack.append((next, false))
                }
            }
            return cost[0]
        }
    }

    /// The ids in `url(#id)` (any case of `url`), in one pass over the value.
    static func urlTargets(_ value: String) -> [String] {
        let bytes = Array(value.utf8)
        var targets: [String] = []
        var index = 0
        func lower(_ byte: UInt8) -> UInt8 { byte | 0x20 }
        while index + 4 <= bytes.count {
            guard lower(bytes[index]) == UInt8(ascii: "u"), lower(bytes[index + 1]) == UInt8(ascii: "r"),
                lower(bytes[index + 2]) == UInt8(ascii: "l"), bytes[index + 3] == UInt8(ascii: "(")
            else {
                index += 1
                continue
            }
            index += 4
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D, 0x22, 0x27].contains(bytes[index]) { index += 1 }
            guard index < bytes.count, bytes[index] == UInt8(ascii: "#") else { continue }
            index += 1
            let start = index
            while index < bytes.count, ![0x29, 0x22, 0x27, 0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) {
                index += 1
            }
            if index > start { targets.append(String(decoding: bytes[start..<index], as: UTF8.self)) }
        }
        return targets
    }

    struct Rule {
        let selectors: [String]
        let targets: [String]
    }

    /// The rules of a stylesheet that refer to something with `url(#…)`, with their selectors. Nested blocks
    /// (`@media`) are entered; only innermost blocks hold declarations.
    static func rules(_ sheet: String) -> [Rule] {
        var text = sheet
        while let start = text.range(of: "/*") {
            let end = text.range(of: "*/", range: start.upperBound..<text.endIndex)?.upperBound ?? text.endIndex
            text.replaceSubrange(start.lowerBound..<end, with: " ")
        }
        var rules: [Rule] = []
        var blocks: [(selector: Substring, body: String.Index, nested: Bool)] = []
        var segment = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "{" {
                if !blocks.isEmpty { blocks[blocks.count - 1].nested = true }
                var selector = text[segment..<index]
                if let semicolon = selector.lastIndex(of: ";") {
                    selector = selector[selector.index(after: semicolon)...]
                }
                blocks.append((selector, text.index(after: index), false))
                segment = text.index(after: index)
            } else if character == "}" {
                if let block = blocks.popLast(), !block.nested {
                    let targets = urlTargets(String(text[block.body..<index]))
                    if !targets.isEmpty {
                        let selectors = block.selector.split(separator: ",").map {
                            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        rules.append(Rule(selectors: selectors, targets: targets))
                    }
                }
                segment = text.index(after: index)
            }
            index = text.index(after: index)
        }
        return rules
    }

    /// The type, classes and id of a selector's last compound. Pseudo-classes and attribute tests only narrow what
    /// it selects, so leaving them out can only count more elements.
    static func compound(_ selector: String) -> (name: String?, classes: [String], id: String?) {
        let last = selector.split(whereSeparator: { $0.isWhitespace || ">+~".contains($0) }).last ?? ""
        let simple = last.prefix(while: { $0 != ":" && $0 != "[" })
        var name = ""
        var classes: [String] = []
        var id: String?
        var current: Character = " "
        var token = ""
        func finish() {
            switch current {
            case ".": if !token.isEmpty { classes.append(token) }
            case "#": if !token.isEmpty { id = token }
            default: name = token
            }
            token = ""
        }
        for character in simple {
            if character == "." || character == "#" {
                finish()
                current = character
            } else {
                token.append(character)
            }
        }
        finish()
        return (name.isEmpty || name == "*" ? nil : name, classes, id)
    }
}
