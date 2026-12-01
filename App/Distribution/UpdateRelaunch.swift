import Foundation

/// Keeps relaunch decisions testable without launching an application or starting Sparkle.
@MainActor
final class UpdateRelaunch {
    enum Notice: Equatable {
        case offerRelaunch
        case nextLaunch

        var message: String {
            switch self {
            case .offerRelaunch: String(localized: "Relaunch to Change Language?")
            case .nextLaunch: String(localized: "The language changes the next time you open Surimono.")
            }
        }
    }

    /// Once Sparkle has an update waiting to install on quit, it stays waiting for the rest of this process: the
    /// update driver finishes its cycle while the installer keeps the update, so no later callback means it is gone.
    private(set) var hasPendingInstallation = false
    var notice: Notice { hasPendingInstallation ? .nextLaunch : .offerRelaunch }

    func updateWillInstallOnQuit() -> Bool {
        hasPendingInstallation = true
        return false
    }

    func perform(normalRelaunch: () async throws -> Void) async rethrows -> Bool {
        guard !hasPendingInstallation else { return false }
        try await normalRelaunch()
        return true
    }
}
