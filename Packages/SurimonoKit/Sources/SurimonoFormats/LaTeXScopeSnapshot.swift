/// The document state already local to a TeX group. Counters used to number the
/// document, label targets, and expansion budgets deliberately stay outside this snapshot.
struct LaTeXScopeSnapshot {
    private let macros: [String: LaTeXDocument.Macro]
    private let environments: [String: (begin: LaTeXDocument.Macro, end: String)]
    private let mathDefinitions: MathDefinitions
    private let highlightColor: String?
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
        macros = document.macros
        environments = document.environments
        mathDefinitions = document.mathDefinitions
        highlightColor = document.highlightColor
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
        document.macros = macros
        document.environments = environments
        document.mathDefinitions = mathDefinitions
        document.highlightColor = highlightColor
        document.referenceNames = referenceNames
    }

    func restoreAppearance(in document: LaTeXDocument) {
        document.pageSettings.extraRowHeight = extraRowHeight
        document.pageSettings.tableSpacing = tableSpacing
        document.pageSettings.boxDefaults = boxDefaults
        document.hyperref = hyperref
    }

    /// Restored after the reader returns to the surrounding text and language scope.
    func restoreRemainingSettings(in document: LaTeXDocument) {
        document.pictureStyles = pictureStyles
        document.plotDefaults = plotDefaults
        document.colors = colors
        document.unitLength = unitLength
        document.countRegisters = countRegisters
        document.language = language
        document.localizedCaptions = localizedCaptions
        document.numberedBeamerCaptions = numberedBeamerCaptions
    }
}
