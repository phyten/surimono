import Foundation

/// Commands that manuscripts use for the engine, the fonts or the float machinery. Each one reads its own
/// arguments (an integer after `=`, a glue with `plus` and `minus`, a fixed number of groups) so that nothing
/// of the instruction reaches the page, and only the commands that print something produce text.
enum LaTeXCompatibility {
    /// Integer parameters assigned with an optional `=`, as in `\pdfoutput=1`.
    static let integerParameters: Set<String> = [
        "pdfoutput", "pdfminorversion", "pdfcompresslevel", "pdfobjcompresslevel", "pdfsuppresswarningpagegroup",
        "clubpenalty", "widowpenalty", "displaywidowpenalty", "interlinepenalty", "brokenpenalty",
        "predisplaypenalty", "postdisplaypenalty", "penalty",
    ]

    /// Commands whose arguments only configure fonts, floats or the engine, with the arguments each one takes:
    /// a leading `[...]` only where the command has one, the mandatory groups, and a final `[...]` as `\newfloat`
    /// takes. A bracket after any other of them is text, as TeX reads it.
    struct Setting {
        let groups: Int
        var leadingOption = false
        var trailingOption = false
    }

    static let settings: [String: Setting] = [
        "IEEEoverridecommandlockouts": .init(groups: 0), "overrideIEEEmargins": .init(groups: 0),
        "FloatBarrier": .init(groups: 0), "selectfont": .init(groups: 0), "nolinenumbers": .init(groups: 0),
        "linenumbers": .init(groups: 0), "IEEEpeerreviewmaketitle": .init(groups: 0),
        "IEEEdisplaynontitleabstractindextext": .init(groups: 0), "UseRawInputEncoding": .init(groups: 0),
        "reversemarginpar": .init(groups: 0), "normalmarginpar": .init(groups: 0), "smartqed": .init(groups: 0),
        "aclfinalcopy": .init(groups: 0), "long": .init(groups: 0), "global": .init(groups: 0),
        "protected": .init(groups: 0), "outer": .init(groups: 0), "BibitemOpen": .init(groups: 0),
        "bibitemStop": .init(groups: 0), "bibitemNoStop": .init(groups: 0), "EOS": .init(groups: 0),
        "BIBentrySTDinterwordspacing": .init(groups: 0), "BIBentryALTinterwordspacing": .init(groups: 0),
        "BIBdecl": .init(groups: 0), "BibitemShut": .init(groups: 1),
        "fontsize": .init(groups: 2), "fontfamily": .init(groups: 1), "fontseries": .init(groups: 1),
        "fontshape": .init(groups: 1), "fontencoding": .init(groups: 1), "usefont": .init(groups: 4),
        "newfont": .init(groups: 2), "DeclareMathAlphabet": .init(groups: 5), "SetMathAlphabet": .init(groups: 6),
        "DeclareSymbolFont": .init(groups: 5), "SetSymbolFont": .init(groups: 6),
        "DeclareSymbolFontAlphabet": .init(groups: 2), "DeclareMathSymbol": .init(groups: 4),
        "DeclareFontFamily": .init(groups: 3), "DeclareFontShape": .init(groups: 6),
        "DeclareMathVersion": .init(groups: 1), "DisableLigatures": .init(groups: 1, leadingOption: true),
        "floatname": .init(groups: 2), "floatstyle": .init(groups: 1), "restylefloat": .init(groups: 1),
        "newfloat": .init(groups: 3, trailingOption: true), "floatplacement": .init(groups: 2),
        "bibpunct": .init(groups: 6, leadingOption: true), "AtEndDocument": .init(groups: 1),
        "AtEndPreamble": .init(groups: 1),
        "pubyear": .init(groups: 1), "pagerange": .init(groups: 1), "bsp": .init(groups: 0),
        "onecolumngrid": .init(groups: 0), "twocolumngrid": .init(groups: 0),
        // AASTeX's history and submission lines are editorial data, not printed in the preprint.
        "received": .init(groups: 1, leadingOption: true), "revised": .init(groups: 1), "accepted": .init(groups: 1),
        "published": .init(groups: 1), "submitjournal": .init(groups: 1),
        "NeedsTeXFormat": .init(groups: 1, trailingOption: true), "DeclareGraphicsExtensions": .init(groups: 1),
        "DeclareCaptionStyle": .init(groups: 2), "pdfinfo": .init(groups: 1), "mathtoolsset": .init(groups: 1),
        "useunder": .init(groups: 3), "externaldocument": .init(groups: 1, leadingOption: true),
        "copyrightyear": .init(groups: 1),
        "acmYear": .init(groups: 1), "acmISBN": .init(groups: 1),
        // acmart's rights and venue data, printed only in the ACM reference block Surimono does not set.
        "settopmatter": .init(groups: 1), "setcopyright": .init(groups: 1), "acmDOI": .init(groups: 1),
        "acmBooktitle": .init(groups: 1),
        "acmConference": .init(groups: 3, leadingOption: true), "acmPrice": .init(groups: 1),
        "acmSubmissionID": .init(groups: 1), "acmJournal": .init(groups: 1), "acmVolume": .init(groups: 1),
        "acmNumber": .init(groups: 1), "acmArticle": .init(groups: 1), "acmMonth": .init(groups: 1),
        // Messages to the terminal and the log.
        "typeout": .init(groups: 1), "message": .init(groups: 1),
        "boldmath": .init(groups: 0), "unboldmath": .init(groups: 0), "doublespace": .init(groups: 0),
        "IEEEpubidadjcol": .init(groups: 0), "suppressfloats": .init(groups: 0, leadingOption: true),
    ]

    /// Commands that print their last argument and drop the ones before it: the markup that BibTeX styles
    /// (natbib's `plainnat`, REVTeX's `apsrev`, IEEEtran) write into generated bibliographies.
    static let keptLastArgument: [String: Int] = [
        "natexlab": 1, "bibinfo": 2, "bibfield": 2, "bibnamefont": 1, "bibfnamefont": 1, "citenamefont": 1,
        "BIBforeignlanguage": 2, "Eprint": 2,
        // Springer Nature's name and address fields print their text where they stand.
        "fnm": 1, "sur": 1, "pfx": 1, "sfx": 1, "dgr": 1, "spfx": 1, "orgdiv": 1, "orgname": 1, "orgaddress": 1,
        "street": 1, "city": 1, "postcode": 1, "state": 1, "country": 1, "facility": 1,
        "IEEEmembership": 1, "IEEEtitleabstractindextext": 1, "eprint": 1, "firstname": 1, "lastname": 1,
    ]

    /// Definitions that a package or class makes, written as the document would write them, so they take the
    /// ordinary path for text and math and a document's own definition still comes first.
    static let physicsDefinitions = #"""
        \providecommand{\abs}[1]{\left\lvert #1\right\rvert}\providecommand{\norm}[1]{\left\lVert #1\right\rVert}
        \providecommand{\ev}[1]{\left\langle #1\right\rangle}\providecommand{\expval}[1]{\left\langle #1\right\rangle}
        \providecommand{\tr}{\operatorname{tr}}\providecommand{\Tr}{\operatorname{Tr}}\providecommand{\dd}{\mathrm{d}}
        \providecommand{\grad}{\nabla}
        """#
    /// bbding's ticks and crosses, common in comparison tables, as the characters of the same weight. Defined only
    /// where the document loads bbding, and only where it has no meaning yet: a paper's own \Checkmark stays its own.
    static let bbdingDefinitions = #"""
        \providecommand{\Checkmark}{✓}\providecommand{\CheckmarkBold}{✔}\providecommand{\XSolid}{✕}
        \providecommand{\XSolidBold}{✖}\providecommand{\XSolidBrush}{✘}
        """#
    static let astronomyDefinitions = #"""
        \providecommand{\degr}{\ensuremath{^\circ}}\providecommand{\arcmin}{\ensuremath{^\prime}}
        \providecommand{\arcsec}{\ensuremath{^{\prime\prime}}}\providecommand{\sun}{\ensuremath{\odot}}
        \providecommand{\tablenotemark}[1]{\ensuremath{^{\mathit{#1}}}}\providecommand{\colhead}[1]{#1}
        \providecommand{\nodata}{\ldots}
        """#

    /// The journal abbreviations that AASTeX, MNRAS and A&A define for their bibliographies (`aas_macros`).
    static let journalAbbreviations: [String: String] = [
        "aj": "AJ", "actaa": "Acta Astron.", "araa": "ARA&A", "apj": "ApJ", "apjl": "ApJL", "apjs": "ApJS",
        "ao": "Appl. Opt.", "apss": "Ap&SS", "aap": "A&A", "aapr": "A&A Rv", "aaps": "A&AS", "azh": "AZh",
        "baas": "BAAS", "caa": "Chinese Astron. Astrophys.", "cjaa": "Chinese J. Astron. Astrophys.",
        "icarus": "Icarus", "jcap": "J. Cosmology Astropart. Phys.", "jrasc": "JRASC", "mnras": "MNRAS",
        "memras": "MmRAS", "na": "New A", "nar": "New A Rev.", "pasa": "PASA", "pra": "Phys. Rev. A",
        "prb": "Phys. Rev. B", "prc": "Phys. Rev. C", "prd": "Phys. Rev. D", "pre": "Phys. Rev. E",
        "prl": "Phys. Rev. Lett.", "pasp": "PASP", "pasj": "PASJ", "qjras": "QJRAS",
        "rmxaa": "Rev. Mexicana Astron. Astrofis.", "skytel": "S&T", "solphys": "Sol. Phys.",
        "sovast": "Soviet Ast.", "ssr": "Space Sci. Rev.", "zap": "ZAp", "nat": "Nature", "iaucirc": "IAU Circ.",
        "aplett": "Astrophys. Lett.", "apspr": "Astrophys. Space Phys. Res.", "bain": "Bull. Astron. Inst. Netherlands",
        "fcp": "Fund. Cosmic Phys.", "gca": "Geochim. Cosmochim. Acta", "grl": "Geophys. Res. Lett.",
        "jcp": "J. Chem. Phys.", "jgr": "J. Geophys. Res.", "jqsrt": "J. Quant. Spec. Radiat. Transf.",
        "memsai": "Mem. Soc. Astron. Italiana", "nphysa": "Nucl. Phys. A", "physrep": "Phys. Rep.",
        "physscr": "Phys. Scr", "planss": "Planet. Space Sci.", "procspie": "Proc. SPIE",
    ]

    /// Text that the macros print, as the classes and BibTeX styles that define them do.
    static let texts: [String: String] = [
        "urlprefix": "URL ", "doibase": "https://doi.org/", "lq": "‘", "rq": "’", "etal": "et al.",
        // The 3 em rule that amsplain.bst and harvard-style lists print for a repeated author list.
        "bysame": "\u{2014}\u{2014}\u{2014}",
    ]

    /// pifont's `\ding` codes whose Zapf Dingbats glyph has a checked Unicode counterpart.
    static let dingbats: [Int: String] = [
        51: "✓", 52: "✔", 55: "✗", 56: "✘", 72: "★", 108: "●", 110: "■",
        172: "①", 173: "②", 174: "③", 175: "④", 176: "⑤", 177: "⑥", 178: "⑦", 179: "⑧", 180: "⑨", 181: "⑩",
    ]

    /// xspace adds no space before these, nor at the end of a group or before another command's control word.
    static let xspaceExceptions: Set<Character> = [
        ",", ".", "'", "/", "?", ";", ":", "!", "~", "-", ")", "}", "]", "\\", "\"", "\n", "\u{2019}", "\u{201D}",
    ]
}

extension LaTeXReader {
    /// Reached only after the document's macros, the class and the built-in readers declined the name.
    func handleCompatibility(_ name: String) -> Bool {
        if LaTeXCompatibility.integerParameters.contains(name) {
            let start = index
            skipSpaces()
            if peek() == "=" { index += 1 }
            skipSpaces()
            // Only a written number is read; anything else stays in the input, so a missing value cannot take
            // the next command with it.
            guard let next = peek(), next.isASCII, next.isNumber || next == "-" || next == "+" else {
                index = start
                document.recordUnknown("\\" + name)
                return true
            }
            _ = integerOperand()
            return true
        }
        if let setting = LaTeXCompatibility.settings[name] {
            if setting.leadingOption { _ = optional() }
            for _ in 0..<setting.groups {
                guard nextIsArgument else {
                    document.recordUnknown("\\" + name)
                    return true
                }
                _ = argument()
            }
            if setting.trailingOption { _ = optional() }
            return true
        }
        if let count = LaTeXCompatibility.keptLastArgument[name] {
            if name == "Eprint" { _ = optional() }
            for _ in 1..<count { _ = argument() }
            let text = argument() ?? ""
            if !inPreamble { appendHTML(inline(text)) }
            return true
        }
        if let text = LaTeXCompatibility.texts[name] {
            if !inPreamble { appendText(text) }
            return true
        }
        if document.classInfo.profile.body.providesJournalAbbreviations || document.usesJournalMacros,
            let text = LaTeXCompatibility.journalAbbreviations[name]
        {
            if !inPreamble { appendText(text) }
            return true
        }
        switch name {
        case "@": readInternalCommand()
        case "newblock": if !inPreamble { appendText(" ") }
        case "DeclarePairedDelimiter":
            // mathtools' unstarred form sets the delimiters at their natural size around one argument. The
            // starred and sized forms are not modelled; a star is read as the argument.
            let command = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let left = argument() ?? ""
            let right = argument() ?? ""
            guard command.hasPrefix("\\"), command.count > 1 else { return true }
            insertExpansion("\\newcommand{" + command + "}[1]{" + left + " #1 " + right + "}")
        case "bmhead":
            insertExpansion("\\section*{" + (argument() ?? "") + "}")
        case "acknowledgments", "acknowledgements", "acknowledgment", "acknowledgement":
            // AASTeX's declaration opens an unnumbered section; a group after it is the text itself.
            let text = nextGroup() ?? ""
            insertExpansion("\\section*{" + Self.acknowledgementsTitle(name) + "}" + text)
        case "software", "facilities":
            let text = argument() ?? ""
            let label = name == "software" ? "Software:" : "Facilities:"
            if !inPreamble { appendBlock("<p class=\"latex-\(name)\"><em>\(label)</em> \(inline(text))</p>\n") }
        case "doi", "dodoi":
            let value = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !inPreamble { appendHTML("doi:" + inline("\\href{https://doi.org/\(value)}{\(value)}")) }
        case "doarXiv":
            let value = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !inPreamble { appendHTML(inline("\\href{https://arxiv.org/abs/\(value)}{arXiv:\(value)}")) }
        case "mn": readMNRASBibliographyCommand()
        case "IEEEPARstart":
            let first = argument() ?? ""
            let rest = argument() ?? ""
            if !inPreamble { appendHTML(inline(first + rest)) }
        case "ul", "uline":
            let text = argument() ?? ""
            if !inPreamble { appendHTML("<u>" + inline(text) + "</u>") }
        case "ion" where document.classInfo.profile.body.providesJournalAbbreviations:
            // AASTeX prints the element, a thin space and the ionisation stage in capitals.
            let element = argument() ?? ""
            let stage = argument() ?? ""
            if !inPreamble { appendHTML(inline(element) + "\u{2009}" + inline(stage.uppercased())) }
        case "tikzstyle":
            // \tikzstyle{name}=[keys] is the old form of \tikzset{name/.style={keys}}.
            let name = argument() ?? ""
            skipSpaces()
            if peek() == "=" { index += 1 }
            if let keys = optional() { insertExpansion("\\tikzset{" + name + "/.style={" + keys + "}}") }
        case "tnote":
            let mark = argument() ?? ""
            if !inPreamble { appendHTML("<sup>" + inline(mark) + "</sup>") }
        case "xspace":
            if !inPreamble, let next = peek(), !LaTeXCompatibility.xspaceExceptions.contains(next) {
                appendText(" ")
            }
        case "enquote":
            let text = argument() ?? ""
            if !inPreamble { appendHTML("“" + inline(text) + "”") }
        case "orcidlink":
            let id = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Only a well-formed identifier becomes a link; the logo image is never fetched.
            if !inPreamble, id.wholeMatch(of: /[0-9]{4}-[0-9]{4}-[0-9]{4}-[0-9]{3}[0-9X]/) != nil {
                appendHTML("<sup class=\"latex-orcid\"><a href=\"https://orcid.org/\(id)\">iD</a></sup>")
            }
        case "ding":
            let code = Int((argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            if let code, let glyph = LaTeXCompatibility.dingbats[code] {
                if !inPreamble { appendText(glyph) }
            } else {
                document.recordUnknown("\\ding")
            }
        // \bgroup and \egroup are \let to the braces; both pairs scope like a brace group here.
        case "begingroup", "bgroup": openSemisimpleGroup()
        case "endgroup", "egroup": closeSemisimpleGroup()
        case "vskip":
            // The page keeps the natural size; only infinite stretch, which verticalSpace models, survives.
            if let glue = glueText() {
                verticalSpace(glue.contains("fil") ? glue : String(glue.prefix { $0 != " " }))
            }
        case "hskip":
            if glueText() != nil, !inPreamble { appendText(" ") }
        case "AtBeginDocument":
            let code = argument() ?? ""
            if document.startedDocument {
                insertExpansion(code)
            } else if document.reserveExpansion(characters: code.utf8.count) {
                // Stored code is charged when it is read, so many hooks cannot grow without limit.
                document.deferredBeginDocument.append(code)
            }
        case "romannumeral":
            if let value = integerOperand(), value > 0, !inPreamble {
                appendText(LaTeXSymbols.format(value, as: "roman"))
            }
        case "centerline", "leftline", "rightline":
            let environment = name == "centerline" ? "center" : name == "leftline" ? "flushleft" : "flushright"
            let text = argument() ?? ""
            insertExpansion("\\begin{\(environment)}" + text + "\\end{\(environment)}")
        case "IfFileExists":
            let file = argument() ?? ""
            let yes = argument() ?? ""
            let no = argument() ?? ""
            let exists = readLocalText(file.trimmingCharacters(in: .whitespacesAndNewlines), kind: .listing) != nil
            insertExpansion(exists ? yes : no)
        default: return false
        }
        return true
    }

    /// The preamble reads `\@ifundefined` after `\makeatletter` as `\@` and a word. Only the definition test has a
    /// meaning the reader can follow; the kernel's other internals configure the engine, and their groups are
    /// skipped with the rest of the preamble.
    func readInternalCommand() {
        var word = ""
        while let character = peek(), character.isASCII, character.isLetter || character == "@" {
            word.append(character)
            index += 1
        }
        guard word == "ifundefined" else { return }
        let tested = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let yes = argument() ?? ""
        let no = argument() ?? ""
        insertExpansion(isDefinedCommand(tested) || document.macros[tested] != nil ? no : yes)
    }

    /// \AtBeginDocument code runs where the body starts, after the whole preamble, also when the main file
    /// inputs the body.
    func runBeginDocumentHooks() {
        let deferred = document.deferredBeginDocument.joined(separator: "\n")
        document.deferredBeginDocument = []
        if !deferred.isEmpty { insertExpansion(deferred) }
    }

    /// A group or a control sequence: the forms a declaration's argument takes in manuscripts.
    private var nextIsArgument: Bool {
        let start = index
        defer { index = start }
        skipSpaces()
        return peek() == "{" || peek() == "\\"
    }

    static func acknowledgementsTitle(_ name: String) -> String {
        name.hasPrefix("acknowledge") ? "Acknowledgements" : "Acknowledgments"
    }

    private func nextGroup() -> String? {
        let start = index
        skipSpaces()
        guard peek() == "{" else {
            index = start
            return nil
        }
        return argument()
    }

    /// mnras.bst writes `\mn@doi{…}` and `\mn@eprint{…}{…}` after `\makeatletter`, which the reader sees as `\mn`
    /// followed by `@` and a word.
    private func readMNRASBibliographyCommand() {
        guard peek() == "@" else {
            document.recordUnknown("\\mn")
            return
        }
        var word = ""
        index += 1
        while let character = peek(), character.isASCII, character.isLetter {
            word.append(character)
            index += 1
        }
        switch word {
        case "doi":
            _ = optional()
            let value = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !inPreamble { appendHTML("doi:" + inline("\\href{https://doi.org/\(value)}{\(value)}")) }
        case "eprint":
            let archive = argument() ?? ""
            let value = argument() ?? ""
            if !inPreamble { appendHTML(inline(archive) + ":" + inline(value)) }
        default: break
        }
    }

    /// `\vskip 6pt plus 2pt minus 1pt` and `\hskip .11em plus .33em`. TeX reads the glue to its last keyword;
    /// a glue that does not start with a dimension leaves the input where it was.
    private func glueText() -> String? {
        let start = index
        guard let natural = dimensionText() else {
            index = start
            return nil
        }
        var glue = natural
        for keyword in ["plus", "minus"] {
            let before = index
            skipSpaces()
            guard matchesKeyword(keyword), let part = dimensionText() else {
                index = before
                continue
            }
            glue += " \(keyword) " + part
        }
        return glue
    }

    private func matchesKeyword(_ keyword: String) -> Bool {
        let letters = Array(keyword)
        for (offset, letter) in letters.enumerated() where peek(offset)?.lowercased() != String(letter) {
            return false
        }
        index += letters.count
        return true
    }

    /// A signed number with its unit, or a length register such as `\baselineskip`.
    private func dimensionText() -> String? {
        skipSpaces()
        if peek() == "=" {
            index += 1
            skipSpaces()
        }
        var text = ""
        while let sign = peek(), sign == "-" || sign == "+" {
            text.append(sign)
            index += 1
            skipSpaces()
        }
        if peek() == "\\" {
            let token = controlToken()
            guard token.count > 1 else { return nil }
            skipSpacesAfterControlWord()
            return text + token
        }
        var digits = ""
        while let character = peek(), character.isASCII, character.isNumber || character == "." || character == "," {
            digits.append(character == "," ? "." : character)
            index += 1
        }
        guard !digits.isEmpty else { return nil }
        skipSpaces()
        if peek() == "\\" {
            let token = controlToken()
            guard token.count > 1 else { return nil }
            skipSpacesAfterControlWord()
            return text + digits + token
        }
        if matchesKeyword("true") { skipSpaces() }
        for unit in ["filll", "fill", "fil", "pt", "em", "ex", "in", "cm", "mm", "bp", "pc", "dd", "cc", "sp", "mu"]
        where matchesKeyword(unit) {
            return text + digits + unit
        }
        return nil
    }
}
