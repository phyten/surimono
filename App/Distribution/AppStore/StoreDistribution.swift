import SwiftUI

/// The App Store updates the app itself, so the App Store build carries no updater and never goes online for one.
@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater()

    @ObservationIgnored private let relaunch = UpdateRelaunch()
    let checksAutomatically = false
    let installsAutomatically = false
    var isAvailable: Bool { false }

    func setChecksAutomatically(_ value: Bool) {}
    func setInstallsAutomatically(_ value: Bool) {}
    func checkForUpdates() {}

    var languageChangeNotice: UpdateRelaunch.Notice { relaunch.notice }

    func relaunchForLanguageChange(normalRelaunch: () async throws -> Void) async rethrows -> Bool {
        try await relaunch.perform(normalRelaunch: normalRelaunch)
    }
}

@MainActor
enum DistributionStartup {
    static func configureRendering() {}
}
