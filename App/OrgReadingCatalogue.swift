import Foundation
import SurimonoCore

extension OrgReadingGroup {
    var title: LocalizedStringResource {
        switch self {
        case .structure: "Structure"
        case .textAndMarkup: "Text and Markup"
        case .tasksAndDates: "Tasks and Dates"
        case .information: "Document Information"
        case .notationStyling: "Notation Styling"
        case .printedContent: "What Is Printed"
        }
    }
}

extension ReadingSettingID {
    var label: LocalizedStringResource {
        switch self {
        case .sectionNumbers: "Heading Numbers"
        case .tableOfContents: "Table of Contents at the Top"
        case .headlineLevels: "Levels Shown as Headings"
        case .tags: "Heading Tags"
        case .scripts: "Subscripts and Superscripts"
        case .preserveBreaks: "Preserve Line Breaks"
        case .emphasis: "Bold, Italic, and Other Emphasis"
        case .math: "LaTeX Formulas"
        case .planning: "Planning Lines"
        case .clocks: "Clock Lines"
        case .priority: "Priorities"
        case .todo: "TODO Keywords"
        case .statistics: "Completion Percentages and Counts"
        case .tasks: "Tasks to Show"
        case .title: "Org Title"
        case .author: "Author"
        case .date: "Date"
        case .drawers: "Drawers"
        case .properties: "Property Drawers"
        case .timestamps: "Timestamps"
        case .footnotes: "Footnotes"
        case .tables: "Tables"
        case .fixedWidth: "Fixed-Width Sections"
        case .styleTodo: "Task Keywords"
        case .styleTags: "Tags on Headings"
        case .styleDates: "Scheduled, Due, and Closed Dates"
        case .stylePriority: "Priority Marks"
        case .styleProgress: "Progress and Checkboxes"
        case .archived: "Archived Trees"
        }
    }
}
