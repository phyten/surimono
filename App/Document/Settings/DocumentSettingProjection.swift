import Foundation
import SurimonoCore
import SurimonoFormats
import SurimonoRendering

/// The settings that apply to this document, without mutating the reader or persisting a record.
enum DocumentSettingProjection {
    static func applicable(
        _ set: PrintSettingSet, formats: Set<DocumentFormat>, themeIDs: Set<String>, presetIDs: Set<String>,
        themeFormat: @autoclosure () -> DocumentFormat?, offersNotes: @autoclosure () -> Bool,
        finishAppliesToText: @autoclosure () -> Bool, printFinish: @autoclosure () -> PrintFinish,
        format: @autoclosure () -> DocumentFormat
    ) -> PrintSettingSet {
        var set = set.applicable(
            to: formats, themeIDs: themeIDs, presetIDs: presetIDs)
        if themeFormat() != .latex {
            set.latexMargins = nil
            set.latexFurniture = nil
        }
        if !offersNotes() { set.notes = nil }
        // A binder can hold texts and still have no page breaks or contents of its own to compare.
        if !finishAppliesToText() { set.finish = nil }
        set.finish = set.finish?.preservingMigratedContents(from: printFinish())
        if set.finish == nil || format() == .latex { set.leadContents = nil }
        return set
    }

    static func matches(
        _ set: PrintSettingSet, snapshot: @autoclosure () -> DocumentSettings,
        contentsFacts: @autoclosure () -> DocumentFacts?, format: @autoclosure () -> DocumentFormat,
        formatReading: @autoclosure () -> FormatReadingChoices,
        readingDefaults: @autoclosure () -> FormatReadingChoices,
        orgDefaults: @autoclosure () -> OrgReadingDefaults, matchesLeadContents: (OrgReadingDefaults.Depth) -> Bool
    ) -> Bool {
        var applicable = set
        if let legacyFinish = applicable.finish, legacyFinish.legacyTOC != nil, let contentsFacts = contentsFacts() {
            var document = snapshot()
            document.printFinish = legacyFinish
            if document.migrateContents(
                format: format(), facts: contentsFacts, defaults: readingDefaults(),
                orgDefaults: orgDefaults())
            {
                applicable.finish = document.printFinish
                if document.orgReading != snapshot().orgReading || document.formatReading != formatReading() {
                    return false
                }
            }
        }
        if let choice = applicable.leadContents, !matchesLeadContents(choice) { return false }
        return applicable.matches(snapshot())
    }

    static func directiveDefaults(
        _ defaults: DocumentSettings, directives: DocumentDirectives, applicableSet: (String) -> PrintSettingSet?,
        availableThemes: @autoclosure () -> [PrintTheme],
        finishLead: (OrgReadingDefaults.Depth, inout DocumentSettings) -> Void, view: (String?) -> ViewOptions
    ) -> DocumentSettings {
        var resolved = defaults
        if let name = directives.setName,
            let set = applicableSet(name)
        {
            if let id = set.layoutID { resolved.layoutID = id }
            if let orientation = set.paperOrientation { resolved.paperOrientation = orientation }
            var options = resolved.printOptions ?? PrintOptions()
            if let margins = set.margins { options.margins = margins }
            if let links = set.linksMargins {
                options.linksMargins = links
            } else if set.margins != nil {
                options.linksMargins = options.margins.uniformValue != nil
            }
            if let mirrors = set.mirrorsMargins { options.mirrorsMargins = mirrors }
            if let furniture = set.furniture { options.furniture = furniture }
            resolved.printOptions = options
            if let finish = set.finish {
                resolved.printFinish = finish
                if let value = set.leadContents {
                    finishLead(value, &resolved)
                }
            }
            if let notes = set.notes { resolved.notes = notes == NotePages() ? nil : notes }
            if let id = set.themeID { resolved.themeID = id }
            if let face = set.typeface { resolved.typeface = face == .style ? nil : face }
            if let scale = set.textScale { resolved.textScale = scale }
        }
        if let id = directives.layoutID,
            let layout = PrintLayout.presets.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame })
        {
            resolved.layoutID = layout.id
        }
        if let orientation = directives.orientation { resolved.paperOrientation = orientation }
        if let margin = directives.marginMillimeters {
            resolved.printOptions?.margins = PageMargins.uniform(margin)
            resolved.printOptions?.linksMargins = true
        }
        if let style = directives.style,
            let theme = availableThemes().first(where: {
                [$0.id, $0.name, $0.localizedNames["ja"] ?? ""].contains {
                    $0.caseInsensitiveCompare(style) == .orderedSame
                }
            })
        {
            resolved.themeID = theme.id
        }
        resolved.view = view(resolved.themeID)
        if let scale = directives.textScale { resolved.textScale = scale }
        return resolved
    }

}
