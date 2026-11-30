/// A reader-level issue without a page position. Unmigrated diagnostics retain their original wording.
package enum ReadingDiagnostic: Equatable, Sendable {
    case nestingLimit
    case nestingOmission
    case legacy(String)

    /// Accept the two historical spellings at the string API boundary, not in the renderer.
    package init(legacyText: String) {
        switch legacyText {
        case Self.nestingLimit.detail: self = .nestingLimit
        case Self.nestingOmission.detail: self = .nestingOmission
        default: self = .legacy(legacyText)
        }
    }

    package var detail: String {
        switch self {
        case .nestingLimit: "Nesting limit reached"
        case .nestingOmission: "Nesting limit reached; part left out"
        case .legacy(let text): text
        }
    }
}
