/// The document state already local to a TeX group. Counters used to number the
/// document, label targets, and expansion budgets deliberately stay outside this snapshot.
struct LaTeXScopeSnapshot {
    private struct LocalPackages {
        let loaded: Set<String>
        let names: Set<String>
        let textMacros: Set<String>
        let environments: [String: (begin: LaTeXDocument.Macro, end: String)]
        let theorems: [String: LaTeXDocument.Theorem]
        let statefulAliases: Set<String>
    }

    private let packages: LocalPackages?
    private let outerCounterFormatRemovals: Set<String>?
    private let outerCounterFormats: LaTeXDocument.ScopedCounterFormats?
    private let macros: [String: LaTeXDocument.Macro]
    private let environments: [String: (begin: LaTeXDocument.Macro, end: String)]
    private let mathDefinitions: MathDefinitions
    private let highlightColor: String?
    private let referenceStorage: LaTeXDocument.ReferenceNameStorage.Lease
    private let needsStyledDefinitionCopyCharge: Bool
    private let referenceNames: [String: LaTeXDocument.ReferenceNames]
    private let extraRowHeight: String?
    private let tableSpacing: [String: String]
    private let boxDefaults: LaTeXBoxOptions
    private let hyperref: LaTeXHyperref
    private let language: String
    private let pictureStyles: String
    private let plotDefaults: String?
    private let colors: [String: (Double, Double, Double)]
    private let unitLength: String
    private let countRegisters: [String: Int]
    private let localizedCaptions: [String: [String: String]]
    private let numberedBeamerCaptions: Bool

    init(_ document: LaTeXDocument) {
        packages =
            document.styledArgumentDepth == 0
            ? nil
            : .init(
                loaded: document.localPackages, names: document.localPackageNames, textMacros: document.localTextMacros,
                environments: document.localEnvironments, theorems: document.localTheorems,
                statefulAliases: document.localStatefulAliases)
        outerCounterFormatRemovals = document.styledCounterFormatRemovals
        outerCounterFormats = document.styledCounterFormats
        macros = document.macros
        environments = document.environments
        mathDefinitions = document.mathDefinitions
        highlightColor = document.highlightColor
        referenceStorage = .init(document.referenceNameStorage)
        needsStyledDefinitionCopyCharge = document.needsStyledDefinitionCopyCharge
        referenceNames = document.referenceNames
        extraRowHeight = document.pageSettings.extraRowHeight
        tableSpacing = document.pageSettings.tableSpacing
        boxDefaults = document.pageSettings.boxDefaults
        hyperref = document.hyperref
        language = document.language
        pictureStyles = document.pictureStyles
        plotDefaults = document.plotDefaults
        colors = document.colors
        unitLength = document.unitLength
        countRegisters = document.countRegisters
        localizedCaptions = document.localizedCaptions
        numberedBeamerCaptions = document.numberedBeamerCaptions
    }

    /// Restored before the reader closes the group's inline declarations.
    func restoreDefinitions(in document: LaTeXDocument) {
        if let packages {
            document.localPackages = packages.loaded
            document.localPackageNames = packages.names
            document.localTextMacros = packages.textMacros
            document.localEnvironments = packages.environments
            document.localTheorems = packages.theorems
            document.localStatefulAliases = packages.statefulAliases
        }
        let removedFormats = packages == nil ? nil : document.styledCounterFormatRemovals
        document.macros = macros
        if let removedFormats, !removedFormats.isEmpty {
            // Counter relationships are document-wide. Do not resurrect a display macro they replaced.
            for name in removedFormats where document.macros[name] != nil {
                document.macros.removeValue(forKey: name)
            }
        }
        document.styledCounterFormats = outerCounterFormats
        document.styledCounterFormatRemovals = outerCounterFormatRemovals
        if let removedFormats { document.styledCounterFormatRemovals?.formUnion(removedFormats) }
        document.environments = environments
        document.mathDefinitions = mathDefinitions
        document.highlightColor = highlightColor
        document.referenceNames = referenceNames
        document.referenceNameStorage = referenceStorage.storage
        document.needsStyledDefinitionCopyCharge = needsStyledDefinitionCopyCharge
    }

    func restoreAppearance(in document: LaTeXDocument) {
        document.pageSettings.extraRowHeight = extraRowHeight
        document.pageSettings.tableSpacing = tableSpacing
        document.pageSettings.boxDefaults = boxDefaults
        document.hyperref = hyperref
    }

    /// Restored after the reader returns to the surrounding text and language scope.
    func restoreRemainingSettings(in document: LaTeXDocument, restoresCountRegisters: Bool = true) {
        document.pictureStyles = pictureStyles
        document.plotDefaults = plotDefaults
        document.colors = colors
        document.unitLength = unitLength
        if restoresCountRegisters { document.countRegisters = countRegisters }
        document.language = language
        document.localizedCaptions = localizedCaptions
        document.numberedBeamerCaptions = numberedBeamerCaptions
    }
}
