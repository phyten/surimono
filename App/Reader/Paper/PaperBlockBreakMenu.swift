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

enum PaperTableHeaderMenu: Hashable, CaseIterable {
    case automatic, repeatHeaders, omitHeaders

    init(when value: Bool?) {
        switch value {
        case nil: self = .automatic
        case true?: self = .repeatHeaders
        case false?: self = .omitHeaders
        }
    }

    var value: Bool? {
        switch self {
        case .automatic: nil
        case .repeatHeaders: true
        case .omitHeaders: false
        }
    }

    func title(inheriting repeats: Bool) -> String {
        switch self {
        case .automatic:
            repeats
                ? String(localized: "Use Document Setting (Repeat)")
                : String(localized: "Use Document Setting (Do Not Repeat)")
        case .repeatHeaders: String(localized: "Repeat")
        case .omitHeaders: String(localized: "Do Not Repeat")
        }
    }
}
