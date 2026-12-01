import SurimonoCore
import SwiftUI

struct PrintIssuesPopover: View {
    @Bindable var model: DocumentViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Before Printing").font(.headline)
                Spacer(minLength: 0)
                PopoverCloseButton()
            }
            ScrollView {
                // Content that will not print comes first: an unreadable image is not a table that only runs wide.
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(PrintIssue.grouped(model.printIssues), id: \.group) { section in
                        group(section.group, issues: section.issues)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 360)
        }
        .padding(16)
        .frame(width: 440)
        .foregroundStyle(PrintPalette.ink)
        .tint(PrintPalette.aiControl)
    }

    private func group(_ group: PrintIssue.Group, issues: [PrintIssue]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: PrintIssueText.groupTitle(group, language: model.language))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(group == .content ? PrintPalette.warn : PrintPalette.ink2)
                Text(verbatim: "\(issues.count)").font(.system(size: 11)).foregroundStyle(PrintPalette.ink3)
            }
            VStack(alignment: .leading, spacing: 12) {
                ForEach(issues) { issue in
                    row(issue)
                    if issue.id != issues.last?.id { Divider() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ issue: PrintIssue) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: PrintIssueText.title(issue, language: model.language))
                .font(.system(size: 13, weight: .semibold))
                .textSelection(.enabled)
            if let page = issue.pageNumber {
                Text("Page \(page)").font(.system(size: 11)).foregroundStyle(PrintPalette.ink2)
            }
            let advice = PrintIssueText.advice(issue, language: model.language)
            if !advice.isEmpty {
                Text(verbatim: advice)
                    .font(.system(size: 12)).foregroundStyle(PrintPalette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PrintFlowLayout(spacing: 8, lineSpacing: 6) { actions(issue) }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func actions(_ issue: PrintIssue) -> some View {
        let target = model.folderAccessTarget(for: issue)
        ForEach(
            PrintIssueAction.actions(
                for: issue, choosesFolder: target != nil, showsFile: model.fileURL != nil,
                makesTextSmaller: model.usesPrintTheme), id: \.self
        ) { action in
            switch action {
            case .checkLocation: Button("Check Location") { model.showPrintIssue(issue) }
            case .chooseFolder: Button("Choose Folder…") { model.allowFolderAccess(for: target) }
            case .showInFinder: Button("Show in Finder") { model.revealPrintIssueFolder() }
            case .useLandscape:
                Button("Use Landscape") { model.useLandscapeForPrintIssue() }
                    .disabled(PaperOrientationControl(model: model).isFixed)
                    .help(
                        PaperOrientationControl(model: model).isFixed
                            ? Text("This layout uses a fixed paper orientation.") : Text("Paper Orientation"))
            case .makeTextSmaller:
                Button("Make Text Smaller") { model.decreaseTextSize() }
                    .disabled(TextScale.smaller(than: model.textScale) == model.textScale)
            }
        }
    }
}

/// What a row of the list offers. One rule decides each button, so that a row asks for a folder once at most.
enum PrintIssueAction: Hashable {
    case checkLocation, chooseFolder, showInFinder, useLandscape, makeTextSmaller

    static func actions(
        for issue: PrintIssue, choosesFolder: Bool, showsFile: Bool, makesTextSmaller: Bool
    ) -> [Self] {
        var actions: [Self] = issue.pageNumber != nil ? [.checkLocation] : []
        if choosesFolder {
            actions.append(.chooseFolder)
        } else if showsFile, issue.outsideFile == nil,
            issue.kind == .image
                ? issue.imageFailure == .missing
                : [.bibliography, .unreadReference].contains(issue.kind) && issue.referenceFailure == .missing
        {
            actions.append(.showInFinder)
        }
        // A tall diagram gets smaller still on landscape paper, and smaller text leaves it as it is.
        if issue.kind == .overflow {
            actions.append(.useLandscape)
            if makesTextSmaller { actions.append(.makeTextSmaller) }
        }
        return actions
    }
}

enum PrintIssueText {
    /// The two groups of the list: what will not come out on paper, and what is worth a look before it does.
    static func groupTitle(_ group: PrintIssue.Group, language: String) -> String {
        PrintModeText.string(
            group == .content ? "Content That Will Not Print" : "Placement to Check", language: language)
    }

    static func title(_ issue: PrintIssue, language: String) -> String {
        if let file = issue.outsideFile {
            let bibliography = (file as NSString).pathExtension.lowercased() == "bib"
            return PrintModeText.format(
                bibliography
                    ? "Bibliography file %@ is outside the document’s folder."
                    : "File %@ is outside the document’s folder.", language: language, file)
        }
        let key: String
        switch issue.kind {
        case .verticalWriting:
            return PrintModeText.string(
                "Vertical writing is not supported yet. Showing it horizontally.", language: language)
        case .nestingLimit:
            return PrintModeText.string(
                "Part of the document is nested too deeply. The original text of that part will be printed.",
                language: language)
        case .contentsLimit:
            return PrintModeText.string(
                "The table of contents is too large, so part or all of it will be left out when printing.",
                language: language)
        case .nestingOmission:
            return PrintModeText.string(
                "Part of the document is nested too deeply and will not be printed.", language: language)
        case .image: key = "Could Not Load Image: %@"
        case .math: key = "Could Not Render Formula: %@"
        case .shrunkDiagram:
            return PrintModeText.format(
                "Diagram Reduced to %lld%% to Fit the Page", language: language, Int64(issue.detail) ?? 0)
        case .mermaidTimeout:
            return PrintModeText.format(
                "%lld diagrams were not drawn in time.", language: language, Int64(issue.detail) ?? 0)
        case .mermaid: key = "Could Not Render Diagram: %@"
        case .rst:
            if issue.detail.hasPrefix(RSTConverter.unreadableFileIssuePrefix) {
                let file = String(issue.detail.dropFirst(RSTConverter.unreadableFileIssuePrefix.count))
                return PrintModeText.format("Could not read file: %@", language: language, file)
            }
            return PrintModeText.format("Unrecognized RST constructs: %@", language: language, issue.detail)
        case .reference:
            return PrintModeText.format("Cross-references not found: %@", language: language, issue.detail)
        case .unreadReference:
            return PrintModeText.format(
                issue.referenceFailure == .outsideFolder
                    ? "File %@ is outside the document’s folder." : "Could not read file: %@",
                language: language, issue.detail)
        case .bibliography:
            if issue.detail.hasSuffix(" could not be read") {
                let file = String(issue.detail.dropLast(" could not be read".count))
                return PrintModeText.format("Could not read bibliography file: %@", language: language, file)
            }
            if issue.detail == "LaTeX expansion limit reached" {
                return PrintModeText.string("The bibliography is too large to read in full.", language: language)
            }
            return PrintModeText.string("Citations use the numeric style.", language: language)
        case .latex:
            if issue.detail == PrintIssue.unresolvedLaTeXPages.detail {
                return PrintModeText.string(issue.detail, language: language)
            }
            if let names = issue.unreadLaTeXCommands {
                return PrintModeText.format("Unread LaTeX commands: %@", language: language, names)
            }
            if let image = issue.unsupportedPostScript {
                return PrintModeText.format(
                    "%1$@ image cannot be shown: %2$@", language: language, image.kind, image.file)
            }
            key = "Unsupported LaTeX: %@"
        case .overflow:
            switch issue.element {
            case .table: key = "Table Exceeds the Text Width"
            case .image: key = "Image Exceeds the Text Width"
            case .code: key = "Code Exceeds the Text Width"
            case .math: key = "Formula Exceeds the Text Width"
            case .figure, nil: key = "Figure Exceeds the Text Width"
            }
            return PrintModeText.string(key, language: language)
        }
        return PrintModeText.format(key, language: language, issue.detail)
    }

    static func advice(_ issue: PrintIssue, language: String) -> String {
        if issue.outsideFile != nil {
            return PrintModeText.string(
                "To read it, choose a folder that contains both the document and the file, and allow access.",
                language: language)
        }
        let key: String
        switch issue.kind {
        case .unreadReference, .bibliography:
            switch issue.referenceFailure {
            case .missing: key = "File not found: check its name and location in the source document."
            case .outsideFolder: key = "Surimono does not read files outside the document’s folder."
            case .folderAccess:
                // The bibliography's detail is its note, which ends in the words that say it was not read.
                let file =
                    issue.kind == .bibliography && issue.detail.hasSuffix(" could not be read")
                    ? String(issue.detail.dropLast(" could not be read".count)) : issue.detail
                return PrintModeText.format(
                    "Loading “%@” needs permission to read its folder", language: language, file)
            case .unsupported: key = "Surimono does not read files named by #+INCLUDE or #+SETUPFILE."
            case nil: return ""
            }
        case .image:
            switch issue.imageFailure {
            case .missing: key = "Image file not found: check its name and location in the source document."
            case .folderAccess:
                key = "Showing images needs permission to read the folder"
            case .other, nil: key = "Check that the image is readable and in a supported format."
            }
        case .rst, .verticalWriting, .mermaidTimeout, .nestingLimit, .nestingOmission, .contentsLimit,
            .reference:
            return ""
        case .overflow: key = "Try landscape paper or smaller text, or adjust this element in the source document."
        case .shrunkDiagram: key = "Split the diagram into smaller ones in the source document, or choose larger paper."
        case .math: key = "Check the formula's syntax and use supported commands in the source document."
        case .mermaid:
            // A figure is a diagram that was read but needs HTML or images to draw: its syntax is not the problem.
            key =
                issue.element == .figure
                ? "Surimono cannot display this diagram. Replace it with an image in the source document."
                : "Check the Mermaid syntax and simplify the diagram in the source document."
        case .latex:
            if let image = issue.unsupportedPostScript {
                switch image.failure {
                case .missing: key = "Put a PDF with the same name in the same folder to show it instead."
                case .unusable(let name):
                    return PrintModeText.format(
                        "The stand-in %@ could not be read, or its contents are not the kind its name says.",
                        language: language, name)
                case .overBudget(let name):
                    return PrintModeText.format(
                        "The stand-in %@ is larger than this document can read. Make it smaller.",
                        language: language, name)
                }
            } else if issue.unreadLaTeXCommands != nil {
                key = "Check the command spelling and its definition in the source document."
            } else if issue.element == .figure {
                key = "Replace this part with an image or supported LaTeX in the source document."
            } else {
                return ""
            }
        }
        return PrintModeText.string(key, language: language)
    }
}
