import Foundation

/// Lets the Japanese runs of a Korean LaTeX document break between characters, as Japanese does.
enum LaTeXJapaneseRuns {
    /// The characters at the end of a run that stay on one line. Breaking anywhere could leave 「る。」 alone on
    /// a note's last line; the Korean words around a run never break that short.
    static let tailLength = 4
    private static let protectsText: Set<String> = ["svg", "math", "code", "pre", "template", "ruby"]

    static func allowBreaks(in html: String) -> String {
        guard html.unicodeScalars.contains(where: kana) else { return html }
        var result = ""
        result.reserveCapacity(html.utf8.count)
        var protected: (name: String, depth: Int)?
        HTMLScanner.forEachToken(html) { token in
            switch token {
            case .tag(let tag):
                result += tag.source
                if let current = protected, tag.name == current.name, !tag.isSelfClosing {
                    let depth = current.depth + (tag.isClosing ? -1 : 1)
                    protected = depth == 0 ? nil : (current.name, depth)
                } else if protected == nil, !tag.isClosing, !tag.isSelfClosing,
                    protectsText.contains(tag.name) || tag.attribute("lang") != nil
                {
                    protected = (tag.name, 1)
                }
            case .opaque(let source): result += source
            case .text(let text):
                result += protected == nil ? wrapped(text) : text
            }
        }
        return PreviewConversion.expired ? html : result
    }

    private static func wrapped(_ text: String) -> String {
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index].unicodeScalars.first.map(candidate) == true else {
                result.append(text[index])
                index = text.index(after: index)
                continue
            }
            let start = index
            var hasKana = false
            while index < text.endIndex, let scalar = text[index].unicodeScalars.first, candidate(scalar) {
                hasKana = hasKana || kana(scalar)
                index = text.index(after: index)
            }
            guard hasKana else {
                result += text[start..<index]
                continue
            }
            result += #"<span class="latex-japanese-run" lang="ja">"#
            let run = text[start..<index]
            if run.count > 2 * tailLength {
                let tail = run.index(run.endIndex, offsetBy: -tailLength)
                result += run[..<tail] + #"<span class="latex-japanese-tail">"# + run[tail...] + "</span>"
            } else {
                result += run
            }
            result += "</span>"
        }
        return result
    }

    private static func kana(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3041...0x3096, 0x30A1...0x30FA, 0xFF66...0xFF9D: true
        default: false
        }
    }

    private static func candidate(_ scalar: Unicode.Scalar) -> Bool {
        if kana(scalar) { return true }
        switch scalar.value {
        case 0x3001, 0x3002, 0x3005, 0x3006, 0x30FB, 0x30FC,
            0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF:
            return true
        default: return false
        }
    }
}
