import Foundation

/// A reader-level issue without a page position. Unmigrated diagnostics retain their original wording.
package enum ReadingDiagnostic: Equatable, Sendable {
    case nestingLimit
    case nestingOmission
    case orgContentsLimit
    case orgUnreadDirective(String)
    case unresolvedReferences(String)
    case quartoFigureOmitted(String, denied: URL?)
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
        case .orgContentsLimit: OrgConverter.contentsLimitIssue
        case .orgUnreadDirective(let name): OrgConverter.unreadDirectiveIssuePrefix + name
        case .unresolvedReferences(let labels): ComputationalMarkdown.unresolvedReferencePrefix + labels
        case .quartoFigureOmitted(let name, _): name
        case .legacy(let text): text
        }
    }

    package var isOrgContentsLimit: Bool {
        switch self {
        case .orgContentsLimit: true
        case .legacy(let text): text == OrgConverter.contentsLimitIssue
        default: false
        }
    }

    package var unreadOrgDirective: String? {
        switch self {
        case .orgUnreadDirective(let name): name
        case .legacy(let text): Self.payload(in: text, after: OrgConverter.unreadDirectiveIssuePrefix)
        default: nil
        }
    }

    package var unresolvedReferenceLabels: String? {
        switch self {
        case .unresolvedReferences(let labels): labels
        case .legacy(let text): Self.payload(in: text, after: ComputationalMarkdown.unresolvedReferencePrefix)
        default: nil
        }
    }

    private static func payload(in text: String, after prefix: String) -> String? {
        text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : nil
    }

}
