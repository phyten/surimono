/// Registration metadata only. Content checks and type-conformance precedence stay in DocumentFormat.
struct FormatDescriptor {
    let displayName: String
    let usesPrintTheme: Bool
    let extensions: [String]
    let typeIdentifiers: [String]
    var allowsQuickLook = false

    static let catalog = Dictionary(
        uniqueKeysWithValues: DocumentFormat.allCases.map { ($0, definition(for: $0)) })
    static let byExtension = index(\.extensions)
    static let byTypeIdentifier = index(\.typeIdentifiers)

    private static func index(_ key: KeyPath<Self, [String]>) -> [String: DocumentFormat] {
        Dictionary(
            uniqueKeysWithValues: catalog.flatMap { format, descriptor in
                descriptor[keyPath: key].map { ($0, format) }
            })
    }

    static func definition(for format: DocumentFormat) -> Self {
        switch format {
        case .markdown:
            .init(
                displayName: "Markdown", usesPrintTheme: true,
                extensions: ["md", "markdown", "mdown", "mkd", "mkdn"],
                typeIdentifiers: ["net.daringfireball.markdown"], allowsQuickLook: true)
        case .org:
            .init(
                displayName: "Org", usesPrintTheme: true,
                extensions: ["org"],
                typeIdentifiers: ["org.orgmode.org"], allowsQuickLook: true)
        case .plainText:
            .init(
                displayName: "Plain Text", usesPrintTheme: true,
                extensions: ["txt", "text", "json", "jsonl", "ndjson", "log", "yaml", "yml", "toml", "xml"],
                typeIdentifiers: [
                    "public.plain-text", "public.text", "public.utf8-plain-text", "public.json", "public.yaml",
                    "public.xml", "public.ndjson", "com.apple.log", "org.toml-lang.toml", "app.surimono.jsonl",
                    "app.surimono.source-code", "com.apple.property-list",
                ])
        case .html:
            .init(
                displayName: "HTML", usesPrintTheme: false,
                extensions: ["html", "htm"],
                typeIdentifiers: ["public.xhtml", "public.html"])
        case .pdf:
            .init(
                displayName: "PDF", usesPrintTheme: false,
                extensions: ["pdf"],
                typeIdentifiers: ["com.adobe.pdf"])
        case .image:
            .init(
                displayName: "Image", usesPrintTheme: false,
                extensions: [
                    "png", "jpg", "jpeg", "gif", "tif", "tiff", "heic", "heif", "webp", "bmp", "svg", "ico", "icns",
                ],
                typeIdentifiers: ["public.image", "public.png", "public.jpeg"])
        case .csv:
            .init(
                displayName: "CSV", usesPrintTheme: true,
                extensions: ["csv", "tsv"],
                typeIdentifiers: ["public.comma-separated-values-text", "public.tab-separated-values-text"])
        case .zipArchive:
            .init(
                displayName: "ZIP", usesPrintTheme: false,
                extensions: ["zip"],
                typeIdentifiers: ["public.zip-archive"])
        case .latex:
            .init(
                displayName: "LaTeX", usesPrintTheme: true,
                extensions: ["tex", "latex", "ltx"],
                typeIdentifiers: ["org.tug.tex"], allowsQuickLook: true)
        case .asciidoc:
            .init(
                displayName: "AsciiDoc", usesPrintTheme: true,
                extensions: ["adoc", "asciidoc"],
                typeIdentifiers: ["org.asciidoc.asciidoc"])
        case .quarto:
            .init(
                displayName: "Quarto", usesPrintTheme: true,
                extensions: ["qmd"],
                typeIdentifiers: ["org.quarto.qmarkdown"], allowsQuickLook: true)
        case .rMarkdown:
            .init(
                displayName: "R Markdown", usesPrintTheme: true,
                extensions: ["rmd", "rmarkdown"],
                typeIdentifiers: ["org.rstudio.rmarkdown"], allowsQuickLook: true)
        case .djot:
            .init(
                displayName: "Djot", usesPrintTheme: true,
                extensions: ["dj", "djot"],
                typeIdentifiers: ["net.djot.djot"])
        case .textile:
            .init(
                displayName: "Textile", usesPrintTheme: true,
                extensions: ["textile"],
                typeIdentifiers: ["org.textile-lang.textile"])
        case .mediawiki:
            .init(
                displayName: "MediaWiki", usesPrintTheme: true,
                extensions: ["mediawiki", "wiki", "wikitext"],
                typeIdentifiers: ["org.mediawiki.wikitext"], allowsQuickLook: true)
        case .rst:
            .init(
                displayName: "reStructuredText", usesPrintTheme: true,
                extensions: ["rst", "rest"],
                typeIdentifiers: ["app.surimono.restructuredtext"], allowsQuickLook: true)
        case .docx:
            .init(
                displayName: "Word", usesPrintTheme: true,
                extensions: ["docx"],
                typeIdentifiers: ["org.openxmlformats.wordprocessingml.document"])
        case .notebook:
            .init(
                displayName: "Jupyter Notebook", usesPrintTheme: true,
                extensions: ["ipynb"],
                typeIdentifiers: ["org.jupyter.ipynb"], allowsQuickLook: true)
        case .graphviz:
            .init(
                displayName: "Graphviz", usesPrintTheme: true,
                extensions: ["dot", "gv"],
                typeIdentifiers: ["org.graphviz.dot"])
        case .plantuml:
            .init(
                displayName: "PlantUML", usesPrintTheme: true,
                extensions: ["puml", "plantuml", "pu", "iuml", "wsd"],
                typeIdentifiers: ["net.sourceforge.plantuml"])
        }
    }
}
