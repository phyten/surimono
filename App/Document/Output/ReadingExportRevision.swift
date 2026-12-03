import Foundation
import SurimonoRendering

/// The requesting window's document and layout, not the set of originals protected from overwrite.
struct ReadingExportRevision {
    let lifetime: Int
    let sourceOutputVersion: Int
    let data: Data
    let sources: [URL]
    let settings: RenderSettings?
    let resultID: Int?

    /// A watcher may still be reading the file even when the request refers to the same source.
    func matchesSource(
        lifetime currentLifetime: @autoclosure () -> Int,
        version currentVersion: @autoclosure () -> Int,
        data currentData: @autoclosure () -> Data,
        sources currentSources: @autoclosure () -> [URL]
    ) -> Bool {
        currentLifetime() == lifetime && currentVersion() == sourceOutputVersion
            && currentData() == data && currentSources() == sources
    }

    /// After the source matches, only the same settled layout can produce output.
    /// Read the predicates lazily to keep the caller's ordering and observation scope.
    func matchesPreparedOutput(
        isCheckingSource: @autoclosure () -> Bool, isUpToDate: @autoclosure () -> Bool,
        settings currentSettings: @autoclosure () -> RenderSettings?, resultID currentResultID: @autoclosure () -> Int?
    ) -> Bool {
        !isCheckingSource() && isUpToDate() && currentSettings() == settings && currentResultID() == resultID
    }
}
