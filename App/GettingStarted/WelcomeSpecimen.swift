import AppKit
import SurimonoCore

/// Each paper opens the source used to render its bundled first page.
enum WelcomeSpecimen: CaseIterable {
    case markdown, org, latex, asciidoc

    var format: DocumentFormat {
        switch self {
        case .markdown: .markdown
        case .org: .org
        case .latex: .latex
        case .asciidoc: .asciidoc
        }
    }

    private func resource(for languages: [String]) -> (name: String, suffix: String) {
        let japanese = GettingStarted.edition(for: languages) == .japanese
        switch self {
        case .markdown: return (japanese ? "Surimono 見本" : "Surimono Sample", "md")
        case .org: return (japanese ? "折り台の作業ノート" : "At the folding table", "org")
        case .latex: return (japanese ? "一枚の紙のかたち" : "The shape of a sheet", "tex")
        case .asciidoc: return (japanese ? "二色刷りの見当合わせ" : "Registering two inks", "adoc")
        }
    }

    func sourceURL(for languages: [String] = Bundle.main.preferredLocalizations, in bundle: Bundle = .main) -> URL? {
        let file = resource(for: languages)
        return bundle.url(forResource: file.name, withExtension: file.suffix)
    }

    @MainActor private static let previews: [String: NSImage] = {
        var images: [String: NSImage] = [:]
        for specimen in allCases {
            for language in ["en", "ja"] {
                let name = specimen.previewName(for: [language])
                if let url = Bundle.main.url(forResource: name, withExtension: "png") {
                    images[name] = NSImage(contentsOf: url)
                }
            }
        }
        return images
    }()

    @MainActor func preview(for languages: [String] = Bundle.main.preferredLocalizations) -> NSImage? {
        Self.previews[previewName(for: languages)]
    }

    func previewName(for languages: [String] = Bundle.main.preferredLocalizations) -> String {
        resource(for: languages).name + "-preview"
    }
}
