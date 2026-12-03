import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct DocumentSettingProjectionTests {
    @Test("原稿指定が設定セットに優先し、最終テーマを閲覧既定値に反映する")
    func appliesInlineSettingsAfterNamedSet() {
        var directives = DocumentDirectives()
        directives.setName = "Draft"
        directives.style = "Printed"
        directives.textScale = 1.25
        directives.marginMillimeters = 12
        let set = PrintSettingSet(
            name: "Draft",
            settings: DocumentSettings(
                layoutID: "kept-layout", themeID: "draft", textScale: 0.90, printOptions: .init()))
        let options = ViewOptions(
            layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        let projected = DocumentSettingProjection.directiveDefaults(
            DocumentSettings(), directives: directives,
            applicableSet: { name in
                #expect(name == set.name)
                return set
            },
            availableThemes: [PrintTheme(id: "print", name: "Printed", css: "")],
            finishLead: { _, _ in Issue.record("The set does not provide lead contents") },
            view: { id in
                #expect(id == "print")
                return options
            })
        #expect(projected.themeID == "print" && projected.view == options)
        #expect(projected.textScale == 1.25 && projected.layoutID == "kept-layout")
        #expect(
            projected.printOptions?.margins == PageMargins.uniform(12) && projected.printOptions?.linksMargins == true)
    }

    @Test("見出し指定が適用先に合わない場合、設定セットを一致とみなさない")
    func rejectedLeadDoesNotReadSnapshot() {
        var set = PrintSettingSet(name: "List", settings: DocumentSettings())
        set.leadContents = .levels(2)
        func unexpectedSnapshot() -> DocumentSettings {
            Issue.record("The unmatched lead choice should end the comparison")
            return .init()
        }
        var compared: [OrgReadingDefaults.Depth] = []
        let matches = DocumentSettingProjection.matches(
            set, snapshot: unexpectedSnapshot(), contentsFacts: nil, format: .markdown, formatReading: .init(),
            readingDefaults: .init(), orgDefaults: .surimono,
            matchesLeadContents: { choice in
                compared.append(choice)
                return false
            })
        #expect(!matches)
        #expect(compared == [.levels(2)])
    }
}
