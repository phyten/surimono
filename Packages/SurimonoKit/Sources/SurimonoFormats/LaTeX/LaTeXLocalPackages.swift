import Foundation

/// A manuscript's own macro file, `mymacros.sty` next to it and named by `\usepackage{mymacros}`. Its definitions
/// are read; nothing else in it is run. Layout, the title, page styles and fonts stay as the document has them,
/// and a command the reader already knows keeps its meaning.
enum LaTeXLocalPackages {
    /// Packages a TeX distribution has, which arXiv uploads often carry a copy of. Their definitions are low-level
    /// TeX (`\let\alpha\upalpha`) that would change formulas Surimono draws today, so the copy is not read.
    private static let distribution: Set<String> = [
        "algorithm", "algorithmic", "algorithmicx", "algpseudocode", "algcompatible", "algorithm2e", "amsmath",
        "amssymb", "amsfonts", "amsthm", "amscd", "mathtools", "mathrsfs", "bm", "bbm", "dsfont", "physics",
        "braket", "siunitx", "units", "nicefrac", "xfrac", "slashed", "stackrel", "cancel", "newtxtext",
        "newtxmath", "newtx", "txfonts", "pxfonts", "mathptmx", "times", "lmodern", "fontenc", "inputenc",
        "babel", "polyglossia", "fontspec", "microtype", "geometry", "fullpage", "fancyhdr", "titlesec",
        "setspace", "lineno", "graphicx", "graphics", "epsfig", "psfig", "epsf", "xcolor", "color", "hyperref",
        "url", "cleveref", "natbib", "cite", "biblatex", "booktabs", "multirow", "arydshln", "array", "tabularx",
        "longtable", "makecell", "float", "wrapfig", "caption", "subcaption", "subfig", "subfigure", "enumitem",
        "paralist", "xspace", "comment", "verbatim", "listings", "minted", "tikz", "pgfplots", "tikz-cd", "xypic", "xy",
        "tcolorbox", "mdframed", "multicol", "authblk", "orcidlink", "axessibility",
        "etoolbox", "xparse", "ifthen", "calc", "thmtools", "thm-restate", "lipsum", "todonotes", "soul",
        "ulem", "csquotes", "framed", "appendix", "placeins", "afterpage", "pdfpages", "aas_macros",
        // Read by Surimono itself, or journal styles that shape the paper.
        "amsrefs", "jheppub", "jcappub",
    ]

    /// Whether the definitions in a local copy of `name.sty` are read.
    static func reads(_ name: String, options: [String]) -> Bool {
        // `\usepackage{conf/mymacros}` names the file by its path; the package is the last part.
        let lowered = (name as NSString).lastPathComponent.lowercased()
        // A conference or journal style is a vendored copy of a distributed file that shapes the paper; the
        // registered ones have their own definitions inside Surimono.
        guard !name.isEmpty, !distribution.contains(lowered),
            !LaTeXPseudocodeSettings.packageNames.contains(lowered),
            LaTeXStylePackageRegistry.match(name, options: options) == nil,
            !LaTeXStylePackageRegistry.usesLegacyColumns(name),
            lowered.wholeMatch(
                of:
                    /(?:acl|naacl|eacl|emnlp|coling|aistats|aaai|ijcai|icml|iclr|neurips|nips|cvpr|iccv|eccv|wacv|colm|corl|uai|jmlr|kdd|icassp|interspeech|spconf)[a-z0-9_-]*/
            ) == nil
        else { return false }
        return true
    }

    /// Commands a package file may use that the reader acts on: definitions, the conditions it can decide, and
    /// what ends the file. Everything else in the file is skipped with its groups.
    static let commands: Set<String> = [
        "newcommand", "renewcommand", "providecommand", "DeclareRobustCommand", "newenvironment",
        "NewDocumentCommand", "RenewDocumentCommand", "NewDocumentEnvironment", "def", "let", "DeclareMathOperator",
        "DeclarePairedDelimiter", "newtheorem", "theoremstyle", "declaretheorem", "else", "fi", "or", "relax",
    ]

    /// Assignments and settings: a body with one of these, or with an internal `@` name, changes state when it is
    /// used in text, as `\keywords{…}` storing its argument for a title the reader never runs. Such a definition
    /// is read for formulas only.
    private static let statefulWords = [
        "@", "\\def", "\\gdef", "\\edef", "\\xdef", "\\let", "\\global", "\\newcommand", "\\renewcommand",
        "\\providecommand", "\\setlength", "\\addtolength", "\\setcounter", "\\addtocounter", "\\stepcounter",
        "\\newenvironment", "\\renewenvironment", "\\geometry", "\\pagestyle", "\\thispagestyle", "\\AtBeginDocument",
        "\\maketitle", "\\section", "\\chapter",
    ]

    static func isStateless(_ body: String) -> Bool {
        !statefulWords.contains { body.contains($0) }
    }

    static let maximumDepth = 8
}

extension LaTeXReader {
    /// The defaults of a definition's optional arguments, which are read where the command is used.
    static func defaults(_ parameters: [LaTeXDocument.Macro.Parameter]) -> String {
        parameters.compactMap {
            if case .optional(let value) = $0 { return value }
            return nil
        }.joined()
    }
}

extension LaTeXReader {
    /// `\usepackage` of a name with a local `.sty`: its definitions, read where the document loads it.
    func readLocalPackage(_ name: String, options: [String]) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LaTeXLocalPackages.reads(name, options: options), !document.localPackages.contains(name),
            document.localPackageDepth < LaTeXLocalPackages.maximumDepth,
            let names = LaTeXFileLookup.names(name + ".sty", kind: .input)
        else { return }
        // A lookup is charged before any file is touched. A name not found here may still be found from another
        // package's folder; each place that failed is remembered, not the name.
        guard document.reserveExpansion() else { return }
        // Most packages are the distribution's and are not next to the document. Looking for one must not ask for a
        // folder or leave a note that a file could not be read.
        for url in document.lookupCandidates(names)
        where document.canProbePictureFallback(url) && !document.unreadLocalPackageFiles.contains(url) {
            // Four bytes per scalar covers UTF-8; the host stops at what the remaining allowance could decode.
            let limit = 4 * max(0, 2_000_000 - document.budget.expandedCharacters) + 4
            guard let data = document.readFileUpTo(url, limit) else {
                document.unreadLocalPackageFiles.insert(url)
                continue
            }
            // Recorded when reading starts, so packages that load each other stop.
            guard document.chargeStyledDefinitionCopy() else { return }
            document.localPackages.insert(name)
            let text = TextDecoding.decode(data).text
            guard document.reserveExpansion(characters: text.unicodeScalars.count) else { return }
            guard StackSpace.hasRoom else {
                document.stopExpanding(.depth)
                return
            }
            let reader = LaTeXReader(text, document: document, isBlock: false)
            reader.localPackage = true
            let chain = document.inputChain.count
            document.inputChain.append(url)
            document.localPackageDepth += 1
            defer {
                document.localPackageDepth -= 1
                document.inputChain.removeLast(document.inputChain.count - chain)
            }
            reader.readPreamble()
            return
        }
    }

    /// The symbols a loaded package names (bbding's ticks and crosses), whether the document or one of its own
    /// package files loads it.
    func definePackageSymbols(_ packages: [String]) {
        if packages.contains("bbding") { insertExpansion(LaTeXCompatibility.bbdingDefinitions) }
    }

    /// In a package file, true when the command was taken care of here, including by skipping it.
    func handleLocalPackageCommand(_ name: String) -> Bool {
        switch name {
        case "usepackage", "RequirePackage":
            // Only another of the manuscript's own files; a distribution package's settings are not applied.
            let options = Self.packageOptions(optional() ?? "")
            let packages = (argument() ?? "").split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            for package in packages {
                readLocalPackage(package, options: options)
            }
            _ = optional()
            definePackageSymbols(packages)
            return true
        case "endinput":
            index = characters.count
            return true
        case "gdef", "edef", "xdef":
            // Read as \def: an expanding definition's body is expanded where it is used.
            return handleMacro("def")
        case "@ifundefined":
            let tested = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let yes = argument() ?? ""
            let no = argument() ?? ""
            insertExpansion(isDefinedCommand(tested) ? no : yes)
            return true
        default:
            if LaTeXLocalPackages.commands.contains(name) { return false }
            return localPackageControl(name) ?? true
        }
    }

    /// `isStateless`, and none of the names the package made aliases of an assignment with `\let`.
    func isLocalStateless(_ text: String) -> Bool {
        guard LaTeXLocalPackages.isStateless(text) else { return false }
        return !document.localStatefulAliases.contains { alias in
            var rest = text[...]
            while let range = rest.range(of: "\\" + alias) {
                rest = rest[range.upperBound...]
                if rest.first.map({ !($0.isASCII && $0.isLetter) }) ?? true { return true }
            }
            return false
        }
    }

    /// Whether a package's text definition is still free of assignments, with the meanings its names have now.
    func isStatelessNow(_ macro: LaTeXDocument.Macro) -> Bool {
        let text = macro.prefix + macro.body + Self.defaults(macro.specification)
        guard isLocalStateless(text) else { return false }
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            guard characters[index] == "\\" else {
                index += 1
                continue
            }
            index += 1
            var word = ""
            while index < characters.count, characters[index].isASCII, characters[index].isLetter {
                word.append(characters[index])
                index += 1
            }
            if let primitive = document.macros[word]?.primitive, !LaTeXLocalPackages.isStateless("\\" + primitive + " ")
            {
                return false
            }
        }
        return true
    }

    /// A package file declares a theorem only under a name no environment or theorem has yet.
    func admitsLocalTheorem(_ name: String) -> Bool {
        !localPackage
            || (document.theorems[name] == nil && document.environments[name] == nil
                && document.localEnvironments[name] == nil && document.localTheorems[name] == nil)
    }

    /// A package file may define a name the reader does not know, or one it defined itself. A math command
    /// SwaTex draws (`\right`, `\ket`) keeps SwaTex's meaning: a package's version is often built on a package
    /// Surimono lacks (`\leftidx`, `\aftergroup`), and every formula using the name would stop drawing.
    /// - Parameter optional: Whether the definition takes an optional first argument. SwaTex's command of the name
    ///   reads no optional argument, so the paper's calls (`\ket[k]{m}`) would draw the bracket and its contents as
    ///   the argument; the package's own version is used then, and a formula it cannot draw keeps its source.
    ///   A `\providecommand` passes false: it defines only a name that has no meaning yet, SwaTex's included.
    func admitsLocalDefinition(_ name: String, optional: Bool = false) -> Bool {
        // Reference and caption words (\figureautorefname, \figurename) are how the paper reads, not definitions a
        // formula needs.
        if name.hasSuffix("autorefname") || LaTeXLanguage.captions["en"]?[name] != nil || name == "today" {
            return false
        }
        if document.localPackageNames.contains(name) { return true }
        return !isDefinedCommand(name)
            && ((optional && !Self.readsOptionalArgument(name)) || !SwaTexCatalog.isLaTeXCommand("\\" + name))
    }

    /// SwaTex's commands that read an optional argument themselves (`\sqrt[3]{x}`, `\smash[b]{y}`), as its catalog
    /// lists them: their calls already mean what the package's version does.
    private static func readsOptionalArgument(_ name: String) -> Bool {
        (SwaTexCatalog.functions["\\" + name]?.optional ?? 0) > 0
    }
}
