import SurimonoCore
import SurimonoRendering

extension DocumentViewModel {
    struct ReadingFormat: Identifiable {
        let format: DocumentFormat
        var count: Int
        var id: DocumentFormat { format }
    }

    var readingFormats: [ReadingFormat] {
        guard let binder else { return [ReadingFormat(format: format, count: 1)] }
        var result: [ReadingFormat] = []
        for item in binder.items {
            if let index = result.firstIndex(where: { $0.format == item.format }) {
                result[index].count += 1
            } else {
                result.append(ReadingFormat(format: item.format, count: 1))
            }
        }
        return result
    }

    var currentReadingFormat: DocumentFormat? {
        binder == nil ? format : currentReadingItem?.format
    }

    var currentReadingItem: BinderModel.Item? {
        guard let binder else { return nil }
        let url = binder.readingSpot(at: currentPageIndex)?.url ?? binder.selection
        return binder.items.first(where: { $0.url == url }) ?? binder.items.first
    }

    func cjkEmphasis(for format: DocumentFormat) -> Bool? {
        guard format.supportsCJKEmphasis else { return nil }
        if binder != nil { return localOpeningChoices[format.rawValue]?["cjkEmphasis"].flatMap(Bool.init) }
        return self.format == format ? formatReading.cjkEmphasis : nil
    }

    func setCJKEmphasis(_ value: Bool?, for format: DocumentFormat) {
        guard format.supportsCJKEmphasis, readingFormats.contains(where: { $0.format == format }) else { return }
        if binder != nil {
            storeReadingOption("cjkEmphasis", for: format, value: value.map(String.init))
        } else {
            formatReading.cjkEmphasis = value
        }
    }

    func localOpening(_ option: FormatDefaultOption, for format: DocumentFormat) -> String? {
        guard option.applies(to: format), let value = localOpeningChoices[format.rawValue]?[option.rawValue],
            option.accepts(value)
        else { return nil }
        return value
    }

    func setLocalOpening(_ option: FormatDefaultOption, for format: DocumentFormat, to value: String?) {
        guard option != .pageTurn, option != .printLayout, option.applies(to: format),
            readingFormats.contains(where: { $0.format == format }), value.map(option.accepts) != false
        else { return }
        storeReadingOption(option.rawValue, for: format, value: value)
    }

    func storeReadingOption(_ key: String, for format: DocumentFormat, value: String?) {
        var choices = localOpeningChoices[format.rawValue] ?? [:]
        choices[key] = value
        localOpeningChoices[format.rawValue] = choices.isEmpty ? nil : choices
    }

    func inheritsBinderValue(_ option: FormatDefaultOption) -> Bool {
        binder != nil
            && (option == .textSize && hasBinderTextSize || option == .blockNumbers && binderLineNumbers != nil)
    }

    func inheritedMemberTextScale(for format: DocumentFormat) -> Double {
        if inheritsBinderValue(.textSize) { return textScale }
        return preferences.formatDefault(.textSize, for: format).flatMap(Int.init).map(TextScale.scale(percent:))
            ?? textScale
    }

    /// Keep missing fields absent so that the binder's own style and previously saved choices still apply.
    var resolvedMemberOpening: [DocumentFormat: MemberOpening] {
        var result: [DocumentFormat: MemberOpening] = [:]
        for scope in readingFormats {
            let format = scope.format
            func value(_ option: FormatDefaultOption) -> String? {
                guard option.applies(to: format) else { return nil }
                if let local = localOpening(option, for: format) { return local }
                if inheritsBinderValue(option) {
                    return option == .blockNumbers ? binderLineNumbers?.rawValue : nil
                }
                return preferences.formatDefault(option, for: format)
            }
            var opening = MemberOpening()
            opening.cjkEmphasis = cjkEmphasis(for: format)
            opening.textScale = value(.textSize).flatMap(Int.init).map(TextScale.scale(percent:))
            opening.blockNumbers = value(.blockNumbers).flatMap(CodeBlockOptions.LineNumbers.init(rawValue:))
            opening.keepHeadings = value(.keepHeadings).flatMap(Bool.init)
            opening.keepTables = value(.keepTables).flatMap(Bool.init)
            opening.fitTallImage = value(.fitTallImage).flatMap(Bool.init)
            if format == .plainText {
                opening.sourceNumbers =
                    localOpeningChoices[format.rawValue]?["sourceNumbers"].flatMap(
                        CodeBlockOptions.LineNumbers.init(rawValue:)) ?? binderLineNumbers
                    ?? preferences.codeLineNumbers.source
            }
            if format == .html, let id = localOpeningChoices[format.rawValue]?["htmlCleanup"] {
                opening.htmlCleanup = library.presets.first { $0.id == id }
            }
            if opening != MemberOpening() { result[format] = opening }
        }
        return result
    }
}
