import Observation
import PDFKit
import SurimonoCore
import SurimonoRendering

/// Trying a theme on the paper while the pointer rests on it in the style palette.
///
/// It lays the whole document out with the theme on its own renderer, so the document's own logical pages and their
/// cache stay as they are, and the paper goes back to them at once. A request waits a moment first, so that sweeping
/// across the palette does not lay out every theme on the way, and a newer request cancels an older one.
@Observable
final class ThemeTrial {
    struct ChosenPreview {
        let themeID: String
        let codePaletteID: String
        let settings: RenderSettings?
        let document: PDFDocument
        let changeMarks: [ChangeMark]
        let furniture: [Int: FurniturePlacement]
        let diagrams: [RenderedDiagram]
        let formulaIndex: PaperFormulaIndex?
    }

    /// Paper and overlays remain together until an accepted document render replaces them.
    private(set) var chosen: ChosenPreview?

    func keepPreview(matching trialID: String, themeID: String, codePaletteID: String) {
        guard self.themeID == trialID, let document else { return }
        chosen = ChosenPreview(
            themeID: themeID, codePaletteID: codePaletteID, settings: requestedSettings, document: document,
            changeMarks: changeMarks, furniture: furniture, diagrams: diagrams, formulaIndex: formulaIndex)
    }

    // Do not subscribe the paper to the look IDs before it has a chosen preview to check.
    func chosenPreview(themeID: @autoclosure () -> String, codePaletteID: @autoclosure () -> String) -> ChosenPreview? {
        guard let chosen, chosen.themeID == themeID(), chosen.codePaletteID == codePaletteID() else { return nil }
        return chosen
    }

    func discardChosenPreview() {
        chosen = nil
    }

    /// What is being tried, from the moment the pointer rests on it: a theme's id, or a code palette's
    /// (`DocumentViewModel.codeTrialID(_:)`).
    private(set) var themeID: String?
    /// Its logical pages, once laid out.
    private(set) var requestedSettings: RenderSettings?
    private(set) var document: PDFDocument?
    private(set) var formulaIndex: PaperFormulaIndex?
    private(set) var diagrams: [RenderedDiagram] = []
    private(set) var changeMarks: [ChangeMark] = []
    /// The header and footer of its pages, as the sheets would draw them.
    private(set) var furniture: [Int: FurniturePlacement] = [:]
    @ObservationIgnored let renderer: DocumentRenderer
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Recent trials, so going back to a theme just tried shows it at once.
    @ObservationIgnored private var recent:
        [(
            source: DocumentSource, settings: RenderSettings, document: PDFDocument, marks: [ChangeMark],
            furniture: [Int: FurniturePlacement], diagrams: [RenderedDiagram], formulaIndex: PaperFormulaIndex?
        )] = []
    static let cacheLimit = 6
    static let delay: Duration = .milliseconds(200)

    init(renderer: DocumentRenderer = DocumentRenderer()) {
        self.renderer = renderer
    }

    /// Tries `settings`, which hold the theme or the code palette to try.
    /// - Parameters:
    ///   - id: What is being tried; the theme of `settings` unless given.
    ///   - isBusy: Whether the document is being laid out for real; a trial waits for that to finish rather than run
    ///     two layouts at once.
    func begin(id: String? = nil, source: DocumentSource, settings: RenderSettings, isBusy: @escaping () -> Bool) {
        let id = id ?? settings.theme.id
        // The same theme again, loaded or still on its way, needs nothing more.
        guard themeID != id else { return }
        task?.cancel()
        requestedSettings = settings
        themeID = id
        if let hit = recent.first(where: { $0.source == source && $0.settings == settings }) {
            document = hit.document
            formulaIndex = hit.formulaIndex
            diagrams = hit.diagrams
            changeMarks = hit.marks
            furniture = hit.furniture
            return
        }
        document = nil
        formulaIndex = nil
        diagrams = []
        changeMarks = []
        furniture = [:]
        task = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.delay)
                while isBusy() { try await Task.sleep(for: .milliseconds(50)) }
                guard let self else { return }
                let prepared = try await renderer.prepare(source, settings: settings)
                try Task.checkCancellation()
                guard themeID == id else { return }
                document = prepared.logicalDocument
                formulaIndex = prepared.formulaIndex
                diagrams = prepared.diagrams
                changeMarks = prepared.changeMarks
                furniture = prepared.viewFurniture
                recent.removeAll { $0.source == source && $0.settings == settings }
                recent.insert(
                    (
                        source, settings, prepared.logicalDocument, prepared.changeMarks, prepared.viewFurniture,
                        prepared.diagrams, prepared.formulaIndex
                    ), at: 0)
                if recent.count > Self.cacheLimit { recent.removeLast(recent.count - Self.cacheLimit) }
            } catch {
                // A cancelled or failed trial leaves the paper on the document's own pages.
            }
        }
    }

    /// Stops trying; the paper shows the document's own pages again.
    func end() {
        task?.cancel()
        task = nil
        requestedSettings = nil
        themeID = nil
        document = nil
        formulaIndex = nil
        diagrams = []
        changeMarks = []
        furniture = [:]
    }

    /// Forgets the recent trials' pages without their layout, whose header and footer may show a day gone by.
    func forgetRecent() {
        recent = []
    }

    /// Forgets the recent trials, for example after the file changed outside the app.
    func clear() {
        end()
        recent = []
        renderer.clearCache()
    }
}
