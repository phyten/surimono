import AppKit
import SurimonoCore

/// The settings a reset replaced. A class, so that the toast and the window's history share whether it was used.
final class ResetOrigin {
    let settings: DocumentSettings
    let chosenReadingOrder: (direction: ViewOptions.Direction?, axis: ViewOptions.ScrollAxis?)
    let wasSaved: Bool
    let selectedSettingSetID: UUID?
    /// The paper's size in the view mode, as a record would take it in, whichever mode the reset was done in.
    let paperSize: CGSize?
    let defaultTypeface: Typeface
    let openingSettings: DocumentOpeningSettings
    let defaultTextScale: Double
    let defaultPaperOrientation: PaperOrientation
    let defaultBandVisibility: BandVisibility
    let openingViewDefaults: ViewDefaultPreferences
    let defaultViewOptions: ViewOptions?
    let openingFormatStyleID: String?
    fileprivate var isRestored = false

    init(
        settings: DocumentSettings, chosenReadingOrder: (ViewOptions.Direction?, ViewOptions.ScrollAxis?),
        wasSaved: Bool, selectedSettingSetID: UUID?, paperSize: CGSize?,
        openingSettings: DocumentOpeningSettings, defaultTextScale: Double, defaultTypeface: Typeface,
        defaultPaperOrientation: PaperOrientation,
        defaultBandVisibility: BandVisibility, openingViewDefaults: ViewDefaultPreferences,
        defaultViewOptions: ViewOptions?, openingFormatStyleID: String?
    ) {
        self.settings = settings
        self.chosenReadingOrder = chosenReadingOrder
        self.wasSaved = wasSaved
        self.selectedSettingSetID = selectedSettingSetID
        self.paperSize = paperSize
        self.defaultTypeface = defaultTypeface
        self.openingSettings = openingSettings
        self.defaultTextScale = defaultTextScale
        self.defaultPaperOrientation = defaultPaperOrientation
        self.defaultBandVisibility = defaultBandVisibility
        self.openingViewDefaults = openingViewDefaults
        self.defaultViewOptions = defaultViewOptions
        self.openingFormatStyleID = openingFormatStyleID
    }
}

/// The toast and native Undo share a one-use reset ticket. The actual settings still belong to the document.
@MainActor
final class DocumentSettingsUndo {
    private var pendingReset: ResetOrigin?
    private var pendingPaperEdit: (() -> Void)?

    func rememberReset(_ origin: ResetOrigin) { pendingReset = origin }

    func undoReset(
        history: @autoclosure () -> UndoManager?, actionName: @autoclosure () -> String,
        restore: (ResetOrigin) -> Void
    ) {
        guard let origin = pendingReset, !origin.isRestored else { return }
        if let manager = history(), manager.canUndo, manager.undoActionName == actionName() {
            manager.undo()
        } else {
            restore(origin)
        }
    }

    func consumeReset(_ origin: ResetOrigin) -> Bool {
        guard !origin.isRestored else { return false }
        origin.isRestored = true
        pendingReset = nil
        return true
    }

    func rememberPaperEdit(_ undo: @escaping () -> Void) { pendingPaperEdit = undo }

    func undoPaperEdit() {
        let undo = pendingPaperEdit
        pendingPaperEdit = nil
        undo?()
    }
}
