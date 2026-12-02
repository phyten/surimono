import Foundation
import SurimonoCore

enum PaperBlockBreakMenu: Hashable, CaseIterable {
    case automatic, split, keep

    init(when value: BlockBreakChoice?) {
        switch value {
        case nil: self = .automatic
        case .split: self = .split
        case .keep: self = .keep
        }
    }

    var value: BlockBreakChoice? {
        switch self {
        case .automatic: nil
        case .split: .split
        case .keep: .keep
        }
    }

    var title: String {
        switch self {
        case .automatic: String(localized: "Use Document Setting")
        case .split: String(localized: "Split Across Pages")
        case .keep: String(localized: "Keep on One Page if Possible")
        }
    }

    static func title(for value: BlockBreakChoice?) -> String { Self(when: value).title }
}
