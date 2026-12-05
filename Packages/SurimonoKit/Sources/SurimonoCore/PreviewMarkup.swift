import Foundation

/// Reconstructs inert markup. The Finder HTML renderer is outside the provider's sandbox.
enum PreviewMarkup {
    private static let elements: Set<String> = [
        "a", "abbr", "article", "aside", "b", "blockquote", "br", "caption", "cite", "code", "col", "colgroup",
        "dd", "del", "details", "div", "dl", "dt", "em", "figcaption", "figure", "footer", "h1", "h2", "h3",
        "h4", "h5", "h6", "header", "hr", "i", "img", "kbd", "li", "main", "mark", "nav", "ol", "p", "pre",
        "q", "rp", "rt", "ruby", "s", "samp", "section", "small", "span", "strong", "sub", "summary", "sup",
        "table", "tbody", "td", "tfoot", "th", "thead", "time", "tr", "u", "ul", "var", "wbr",
    ]
    private static let svgElements: Set<String> = [
        "svg", "g", "text", "tspan", "path", "rect", "line", "circle", "ellipse", "polygon", "polyline",
    ]
    /// Static definitions used by ordinary plotting SVGs, admitted only in an isolated SVG image.
    private static let namedSVGElements: [String: String] = [
        "defs": "defs", "use": "use", "clippath": "clipPath", "symbol": "symbol",
        "lineargradient": "linearGradient", "radialgradient": "radialGradient", "stop": "stop",
    ]
    /// Safe inline CSS counterparts of presentation attributes already retained on SVG images.
    private static let svgInlinePresentation: Set<String> = [
        "fill-rule", "stroke-width", "stroke-linecap", "stroke-linejoin",
        "font-family", "font-size", "dominant-baseline", "text-anchor",
    ]
    private static let svgReferences: Set<String> = ["clip-path", "fill", "stroke"]
    private static let svgPaintAttributes: [String: String] = [
        "clippathunits": "clipPathUnits", "gradientunits": "gradientUnits",
        "gradienttransform": "gradientTransform", "spreadmethod": "spreadMethod",
        "preserveaspectratio": "preserveAspectRatio",
        "offset": "offset", "stop-color": "stop-color", "stop-opacity": "stop-opacity",
        "opacity": "opacity", "fill-opacity": "fill-opacity", "stroke-opacity": "stroke-opacity",
        "stroke-dasharray": "stroke-dasharray", "stroke-dashoffset": "stroke-dashoffset",
        "fx": "fx", "fy": "fy", "fr": "fr", "clip-rule": "clip-rule",
    ]
    private static let attributes: Set<String> = [
        "id", "class", "title", "alt", "lang", "dir", "role", "aria-label", "start", "open", "colspan", "rowspan",
        "scope", "align", "data-no", "width", "height", "viewbox", "x", "y", "x1", "y1", "x2", "y2", "rx", "ry", "cx",
        "cy", "r", "points", "d", "transform", "fill-rule", "stroke-width", "stroke-linecap", "stroke-linejoin",
        "font-family", "font-size", "font-style", "font-weight", "dominant-baseline", "text-anchor",
    ]
    private static let styleProperties: Set<String> = [
        "vertical-align", "overflow", "font-weight", "font-style", "text-align", "width", "height", "max-width",
        "max-height", "color", "background-color", "object-fit", "white-space",
    ]

    static func clean(
        _ body: String, svgOnly: Bool = false, preservesPageBreakSyntax: Bool = false,
        preservesLocalSVGReferences: Bool = false, imageSource: (String) -> String?
    ) throws -> String {
        var output = ""
        var tagCount = 0
        var excluded: (name: String, depth: Int)?
        try HTMLScanner.forEachToken(body) { token in
            try PreviewConversion.check()
            if case .tag = token {
                tagCount += 1
                guard tagCount <= 250_000 else { throw FinderPreview.Failure.complexity }
            }
            if var element = excluded {
                if case .tag(let tag) = token, tag.name == element.name {
                    if tag.isClosing { element.depth -= 1 } else if !tag.isSelfClosing { element.depth += 1 }
                    excluded = element.depth == 0 ? nil : element
                }
                return
            }
            switch token {
            case .opaque: break
            case .text(let text):
                // Unrecognized '<' must stay text when surrounding markup is removed.
                output += text.replacingOccurrences(of: "<", with: "&lt;")
            case .tag(let tag):
                if ["foreignobject", "object", "iframe", "form"].contains(tag.name), !tag.isClosing, !tag.isSelfClosing
                {
                    excluded = (tag.name, 1)
                    return
                }
                if !svgOnly, tag.name == "input", !tag.isClosing, tag.attribute("type") == "checkbox" {
                    output +=
                        tag.attribute("checked") == nil
                        ? "<input type=\"checkbox\" disabled>" : "<input type=\"checkbox\" checked disabled>"
                    return
                }
                let vector = svgOnly && preservesLocalSVGReferences
                let svgName = vector ? namedSVGElements[tag.name] : nil
                guard svgName != nil || svgElements.contains(tag.name) || (!svgOnly && elements.contains(tag.name))
                else { return }
                let elementName = svgName ?? tag.name
                if tag.isClosing {
                    output += "</\(elementName)>"
                    return
                }
                var image: String?
                if tag.name == "img" {
                    image = tag.attribute("src").flatMap(imageSource)
                    guard image != nil else {
                        let alt = tag.attribute("alt") ?? ""
                        output +=
                            alt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "<span class=\"preview-missing-image\" aria-hidden=\"true\"></span>" : HTML.escape(alt)
                        return
                    }
                }
                output += "<\(elementName)"
                if tag.name == "svg" { output += " xmlns=\"http://www.w3.org/2000/svg\"" }
                if let image { output += " src=\"\(HTML.escape(image))\"" }
                if vector, ["use", "lineargradient", "radialgradient"].contains(tag.name),
                    let id = (tag.attribute("href") ?? tag.attribute("xlink:href")).flatMap(localID)
                {
                    output += " href=\"#\(HTML.escape(id))\""
                }
                HTMLScanner.visitAttributes(in: tag.source) { key, raw in
                    let value: String
                    var name = key == "viewbox" ? "viewBox" : key
                    switch key {
                    case "overflow" where vector:
                        guard ["visible", "hidden", "auto", "scroll"].contains(raw) else { return true }
                        value = raw
                    case "clip-path" where vector:
                        guard let local = localPaint(HTMLScanner.decodingEntities(raw)) else { return true }
                        value = local
                    case "href" where tag.name == "a" && raw.hasPrefix("#"):
                        value = HTMLScanner.decodingEntities(raw)
                    case "data-syntax" where preservesPageBreakSyntax && tag.name == "div":
                        guard let syntax = PageBreakSyntax(rawValue: HTMLScanner.decodingEntities(raw)),
                            tag.attribute("class")?.split(whereSeparator: \.isWhitespace).contains("page-break") == true
                        else { return true }
                        value = syntax.rawValue
                    case _
                    where ["data-org-cjk", "data-org-cjk-title"].contains(key) && !svgOnly && tag.name == "span"
                        && tag.attribute("class")?.split(whereSeparator: \.isWhitespace).contains("org-todo") == true:
                        // Presence marks that size an Org state badge for East Asian letters.
                        value = ""
                    case "style":
                        value = safeStyle(raw, vector: vector)
                        guard !value.isEmpty else { return true }
                    case "fill", "stroke":
                        if vector, let local = localPaint(HTMLScanner.decodingEntities(raw)) {
                            value = local
                        } else {
                            guard raw.utf8.count <= 64,
                                raw.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "#" })
                            else { return true }
                            value = raw
                        }
                    default:
                        if vector, let svgName = svgPaintAttributes[key] {
                            name = svgName
                        } else if !attributes.contains(key) {
                            return true
                        }
                        value = HTMLScanner.decodingEntities(raw)
                    }
                    output += " \(name)=\"\(HTML.escape(value))\""
                    return true
                }
                output += tag.isSelfClosing ? "/>" : ">"
            }
            guard output.utf8.count <= FinderPreview.maximumHTMLBytes else {
                throw FinderPreview.Failure.oversizedReply
            }
        }
        try PreviewConversion.check()
        guard output.utf8.count <= FinderPreview.maximumHTMLBytes else { throw FinderPreview.Failure.oversizedReply }
        return output
    }

    private static func localID(_ input: String) -> String? {
        guard input.utf8.count <= 128, let match = input.wholeMatch(of: #/^#([A-Za-z_][A-Za-z0-9_.:+/=-]*)$/#)
        else { return nil }
        return String(match.1)
    }

    private static func localPaint(_ input: String) -> String? {
        guard input.utf8.count <= 144, let match = input.wholeMatch(of: /^url\(([^()]*)\)$/)
        else { return nil }
        var reference = match.1.trimmingCharacters(in: .whitespaces)
        if let quote = reference.first, quote == "\"" || quote == "'" {
            guard reference.count >= 2, reference.last == quote else { return nil }
            reference = String(reference.dropFirst().dropLast())
        }
        return localID(reference).map { "url(#" + $0 + ")" }
    }

    private static func safeStyle(_ raw: String, vector: Bool) -> String {
        guard raw.utf8.count <= 2048 else { return "" }
        let source = vector ? HTMLScanner.decodingEntities(raw) : raw
        return source.split(separator: ";").compactMap { declaration -> String? in
            let pair = declaration.split(separator: ":", maxSplits: 1)
            guard pair.count == 2 else { return nil }
            let name = pair[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if vector, svgReferences.contains(name), let reference = localPaint(value) {
                return "\(name):\(reference)"
            }
            guard
                styleProperties.contains(name)
                    || (vector
                        && (svgReferences.contains(name) || svgPaintAttributes[name] != nil
                            || svgInlinePresentation.contains(name))),
                value.allSatisfy({
                    $0.isASCII
                        && ($0.isLetter || $0.isNumber || " #.%+-".contains($0) || (vector && $0 == ",")
                            || (vector && name == "font-family" && ($0 == "'" || $0 == "\"")))
                })
            else { return nil }
            return "\(name):\(value)"
        }.joined(separator: ";")
    }
}
