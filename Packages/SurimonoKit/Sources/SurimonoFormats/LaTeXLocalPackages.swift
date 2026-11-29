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
    /// `\usepackage` of a name with a local `.sty`: its definitions, read where the document loads it.
    func readLocalPackage(_ name: String, options: [String]) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LaTeXLocalPackages.reads(name, options: options), !document.localPackages.contains(name),
            document.localPackageDepth < LaTeXLocalPackages.maximumDepth,
            let names = LaTeXFileLookup.names(name + ".sty", kind: .input)
        else { return }
        // Most packages are the distribution's and are not next to the document. Looking for one must not ask for a
        // folder or leave a note that a file could not be read.
        for url in document.lookupCandidates(names) where document.canProbePictureFallback(url) {
            guard let data = document.readFile(url) else { continue }
            document.localPackages.insert(name)
            guard data.count <= 4 * (2_000_000 - document.expandedCharacters) + 4 else {
                document.stopExpanding(.characters)
                return
            }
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

    /// In a package file, true when the command was taken care of here, including by skipping it.
    func handleLocalPackageCommand(_ name: String) -> Bool {
        switch name {
        case "usepackage", "RequirePackage":
            // Only another of the manuscript's own files; a distribution package's settings are not applied.
            let options = Self.packageOptions(optional() ?? "")
            for package in (argument() ?? "").split(separator: ",") {
                readLocalPackage(String(package), options: options)
            }
            _ = optional()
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
            return !(LaTeXLocalPackages.commands.contains(name) || isControlCommand(name))
        }
    }

    /// A package file may define a name the reader does not know, or one it defined itself. A math command
    /// SwaTex draws (`\right`, `\ket`) keeps SwaTex's meaning: a package's version is often built on a package
    /// Surimono lacks (`\leftidx`, `\aftergroup`), and every formula using the name would stop drawing.
    func admitsLocalDefinition(_ name: String) -> Bool {
        if document.localPackageNames.contains(name) { return true }
        return !isDefinedCommand(name) && !SwaTexCatalog.isLaTeXCommand("\\" + name)
    }
}
