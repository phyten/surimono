import Foundation
import SurimonoRendering

/// The input a render started with. File order and content can become stale independently.
struct RenderRequestSource {
    let document: DocumentSource
    let urls: [URL]
    let generation: Int
    let isLiveSnapshot: Bool

    func matchesFiles(_ current: [URL]) -> Bool { urls == current }
    func matchesContent(_ current: Int) -> Bool { generation == current }
}
