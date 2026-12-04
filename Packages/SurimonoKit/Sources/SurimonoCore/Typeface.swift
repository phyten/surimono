import CoreText
import Foundation

public enum Typeface: RawRepresentable, Codable, Hashable, Sendable {
    case style, latex
    case installed(String)

    public init?(rawValue: String) {
        switch rawValue {
        case "style": self = .style
        case "latex": self = .latex
        default:
            guard rawValue.hasPrefix("system:") else { return nil }
            let family = String(rawValue.dropFirst("system:".count))
            guard !family.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, family.utf8.count <= 256,
                family.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
            else { return nil }
            self = .installed(family)
        }
    }

    public var rawValue: String {
        switch self {
        case .style: "style"
        case .latex: "latex"
        case .installed(let family): "system:" + family
        }
    }

    public var installedFamily: String? {
        if case .installed(let family) = self { return family }
        return nil
    }

    public static func availableFamilies() -> [String] {
        (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? [])
            .filter { !$0.hasPrefix(".") && Self(rawValue: "system:" + $0) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public static func isFamilyInstalled(_ family: String) -> Bool {
        (CTFontManagerCopyAvailableFontFamilyNames() as? [String])?.contains(family) == true
    }

    /// Mark an authored inline family so protected content inherits it rather than the theme's ordinary face.
    static func markingInlineFamilies(in html: String) -> String {
        guard html.range(of: "style", options: .caseInsensitive) != nil else { return html }
        var marked = ""
        marked.reserveCapacity(html.utf8.count)
        HTMLScanner.forEachToken(html) { token in
            switch token {
            case .text(let source), .opaque(let source): marked += source
            case .tag(let tag):
                guard !tag.isClosing, let style = tag.attribute("style"), LanguageFonts.inlineDeclaresTypeface(style),
                    let offset = tag.source.dropFirst().firstIndex(where: { $0.isWhitespace || $0 == ">" || $0 == "/" })
                else {
                    marked += tag.source
                    return
                }
                marked += tag.source[..<offset] + " data-surimono-inline-typeface" + tag.source[offset...]
            }
        }
        return marked
    }

    static func bodyOverlay(for family: String) -> String {
        // Escape CSS quotes, escaping backslashes first, and never allow a raw HTML style closing tag.
        let escaped = family.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "<", with: "\\3C ")
        return """
            @layer surimono-body-typeface {
              :where(h1,h2,h3,h4,h5,h6,figcaption,header,nav,svg,math) {
                font-family: var(--surimono-style-family, serif);
              }
              :where([data-surimono-inline-typeface]) :where(h1,h2,h3,h4,h5,h6,figcaption,header,nav,svg,math) {
                font-family: inherit;
              }
              :where(pre.surimono-plain) { font-family: inherit; }
            }
            body:not([style*="font-family" i]):not([style*="font:" i]):not([style*="font " i]) {
              font-family: "\(escaped)", var(--surimono-style-family, serif);
            }
            """
    }

    /// Installed body faces do not affect LaTeX; preserve the legacy LaTeX typeface option.
    public func compatible(with format: DocumentFormat?) -> Self {
        guard format?.usesPrintTheme != false, format != .latex || installedFamily == nil else { return .style }
        return self
    }

    public static func isAvailable(themeID: String, usesPrintTheme: Bool) -> Bool {
        usesPrintTheme
            && ![
                "latex", PrintThemeLibrary.slideStyleID, "latex-article", "latex-report", "latex-plain-ja",
                "latex-plain-zh", "latex-plain-ko",
                "tategaki",
            ].contains(themeID)
    }

    // Zero specificity supplies the browser defaults only where the style has no family of its own.
    // The prefix is inherited separately so a rule shared by headings and code keeps the right face for each.
    // A replacement face supplies its own cap height for papers that calibrate their default face.
    static let overlay = """

        :root { --surimono-western: "Surimono Computer Modern",; --surimono-typeface-cap: 1cap; }
        :where(svg, math) { --surimono-western: ; }
        :where(html) { font-family: var(--surimono-western) var(--surimono-style-family, serif); }
        :where(code, pre:not(.surimono-plain), kbd, samp) {
            --surimono-western: "Surimono Computer Modern Typewriter",;
            font-family: var(--surimono-western) var(--surimono-style-family, monospace);
        }
        """
}
