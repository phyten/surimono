import Foundation
import SurimonoRendering

/// Runs one render at a time. Live window decisions are supplied at the point each result can affect the reader.
struct DocumentRenderPipeline {
    typealias Identity = RenderTaskSlot.Identity

    struct Request {
        let source: RenderRequestSource
        let settings: RenderSettings
        let currentPages: PreparedRender?
        let binder: BinderModel?
        let imageBundle: ImageBundleModel?
        let showsLeadingPages: Bool
    }

    enum Update {
        case leading(DocumentRenderer.ReadingPreview)
        case logical(PreparedRender, source: DocumentSource, input: RenderRequestSource, settings: RenderSettings)
        case sheets(RenderResult, urls: [URL], settings: RenderSettings)
        case finished(PreparedRender, reusingPages: Bool, settings: RenderSettings)
        case failed(any Error, binder: BinderModel?)
    }

    struct Window {
        let renderer: @MainActor () -> DocumentRenderer?
        let beforePrepare: @MainActor () -> (() async -> Void)?
        let scopeSource: @MainActor (DocumentSource) -> DocumentSource?
        let acceptBinder: @MainActor (BinderModel) -> Bool
        let acceptImages: @MainActor (ImageBundleModel) -> Bool
        let acceptLeading: @MainActor (DocumentRenderer.ReadingPreview, RenderSettings) -> Void
        let finishLayout: @MainActor (PreparedRender, DocumentSource, DocumentRenderer, inout RenderSettings) -> Bool
        let beginSheets: @MainActor () -> DocumentRenderer?
        let retryImages: @MainActor (ImageBundleModel) -> Bool
        let deliver: @MainActor (Update) -> Bool
    }

    private var slot = RenderTaskSlot()
    var task: Task<Void, Never>? { slot.task }

    func accepts(_ identity: Identity) -> Bool { slot.accepts(identity) }
    func cancel() { slot.cancel() }
    mutating func forget() { slot.forget() }

    @MainActor
    mutating func start(_ request: Request, identity: Identity, window: Window) {
        let task = Task { await Self.run(request, in: window) }
        slot.install(task, as: identity)
    }

    @MainActor
    private static func run(_ request: Request, in window: Window) async {
        guard !Task.isCancelled else { return }
        let input = request.source
        var settings = request.settings
        do {
            let prepared: PreparedRender
            if let currentPages = request.currentPages {
                prepared = currentPages
            } else {
                let source: DocumentSource
                if let binder = request.binder {
                    source = try await binder.source()
                    guard window.acceptBinder(binder) else { return }
                } else if let imageBundle = request.imageBundle {
                    source = try await imageBundle.source()
                    guard window.acceptImages(imageBundle) else { return }
                } else {
                    guard let scoped = window.scopeSource(input.document) else { return }
                    source = scoped
                }
                guard let renderer = window.renderer() else { return }
                if let beforePrepare = window.beforePrepare() {
                    await beforePrepare()
                    try Task.checkCancellation()
                }
                if request.showsLeadingPages {
                    prepared = try await renderer.prepare(source, settings: settings) { preview in
                        window.acceptLeading(preview, settings)
                    }
                } else {
                    prepared = try await renderer.prepare(source, settings: settings)
                }
                guard window.finishLayout(prepared, source, renderer, &settings) else { return }
            }
            if let renderer = window.beginSheets() {
                let output = try await renderer.composeSheet(
                    for: prepared, rotatesBackSides: settings.options.rotatesBackSides)
                guard window.deliver(.sheets(output, urls: input.urls, settings: settings)) else { return }
            }
            _ = window.deliver(.finished(prepared, reusingPages: request.currentPages != nil, settings: settings))
        } catch is CancellationError {
            // A superseding request owns the progress indicator.
        } catch {
            if case DocumentRenderer.RenderingError.imageChanged = error,
                let imageBundle = request.imageBundle, window.retryImages(imageBundle)
            {
                return
            }
            _ = window.deliver(.failed(error, binder: request.binder))
        }
    }
}
