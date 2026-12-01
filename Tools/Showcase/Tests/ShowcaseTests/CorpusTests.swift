import Foundation
import Testing

@testable import Showcase

let repositoryRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

func scratchFolder() throws -> URL {
    let url = fm.temporaryDirectory.appendingPathComponent("showcase-tests-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test("CSV の引用符・二重引用符・CRLF・BOM を読む")
func csv() {
    let rows = parseCSV("\u{FEFF}id,path,title\r\nA1,\"a/b.md\",\"x, \"\"y\"\"\nz\"\r\n\r\nB2,c.tex,t\n")
    #expect(rows == [["id", "path", "title"], ["A1", "a/b.md", "x, \"y\"\nz"], ["B2", "c.tex", "t"]])
}

@Test("マニフェストの1列目を ID、2列目をパスとして読み、親へ出るパスと重複を拒む")
func manifest() throws {
    let docs = try manifestDocuments(csv: "ID,パス\nSM-001,01/a.md\nSM-002,02/b.org\n")
    #expect(
        docs == [ShowcaseDocument(id: "SM-001", path: "01/a.md"), ShowcaseDocument(id: "SM-002", path: "02/b.org")])
    #expect(throws: ShowcaseError.self) { try manifestDocuments(csv: "id,path\nX,../secret.md\n") }
    #expect(throws: ShowcaseError.self) { try manifestDocuments(csv: "id,path\nX,a.md\nX,b.md\n") }
}

@Test("リポジトリの2組はマニフェストどおり 199 本と 198 本で、どの主文書も存在する")
func repositorySets() throws {
    for (set, count) in [(SetName.set1, 199), (.set2, 198)] {
        let corpus = try Corpus.load(set, root: repositoryRoot, directory: nil)
        #expect(corpus.documents.count == count)
        let missing = corpus.documents.filter {
            !fm.fileExists(atPath: corpus.source.appendingPathComponent($0.path).path)
        }
        #expect(missing.isEmpty)
    }
}

@Test("arXiv の主ファイルは begin document のあるもの、次に大きいもの、次にパス順で選び、注釈の documentclass は数えない")
func arxivMain() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    func put(_ path: String, _ text: String) throws {
        try write(Data(text.utf8), folder.appendingPathComponent(path))
    }
    try put("commented.tex", "% \\documentclass{article}\n\\begin{document}\n" + String(repeating: "x", count: 500))
    try put("preamble.tex", "\\documentclass{article}\n" + String(repeating: "y", count: 900))
    try put("sub/paper.tex", "\\documentclass{revtex4}\n\\begin {document}\nshort\n")
    try put("b.ltx", "\\documentclass{article}\n\\begin{document}\na longer body\n")
    #expect(try arxivMainFile(folder) == "b.ltx")
    try put("sub/paper.tex", "\\documentclass{revtex4}\n\\begin {document}\n" + String(repeating: "z", count: 100))
    #expect(try arxivMainFile(folder) == "sub/paper.tex")
    try fm.removeItem(at: folder.appendingPathComponent("sub"))
    try fm.removeItem(at: folder.appendingPathComponent("b.ltx"))
    #expect(try arxivMainFile(folder) == "preamble.tex")
    try fm.removeItem(at: folder.appendingPathComponent("preamble.tex"))
    try put("old.tex", "\\documentstyle{amsppt}\n")
    #expect(try arxivMainFile(folder) == "old.tex")
}

@Test("arXiv のフォルダーに manifest.json があれば、status が tex の項目の main を使う")
func arxivManifest() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    try write(Data("\\documentclass{article}".utf8), folder.appendingPathComponent("2103.00783/PEDC.tex"))
    try write(
        Data(#"{"2103.00783":{"status":"tex","main":"PEDC.tex"},"2401.1":{"status":"pdf","main":"x.pdf"}}"#.utf8),
        folder.appendingPathComponent("manifest.json"))
    #expect(try arxivDocuments(folder) == [ShowcaseDocument(id: "2103.00783", path: "2103.00783/PEDC.tex")])
}

@Test("manifest.json がなければ論文ごとのフォルダーから主ファイルを探す")
func arxivScan() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    try write(
        Data("\\documentclass{article}\n\\begin{document}\n".utf8), folder.appendingPathComponent("2401.00001/main.tex")
    )
    try write(Data("no latex here".utf8), folder.appendingPathComponent("2401.00002/readme.txt"))
    #expect(try arxivDocuments(folder) == [ShowcaseDocument(id: "2401.00001", path: "2401.00001/main.tex")])
}

@Test("ONLY は ID・パス・フォルダーで絞り、どれにも当たらない語は誤りにする")
func only() throws {
    let docs = [
        ShowcaseDocument(id: "SM-001", path: "01_Markdown/a.md"), ShowcaseDocument(id: "SM-020", path: "02_Org/b.org"),
        ShowcaseDocument(id: "SM-030", path: "03_LaTeX/Japanese/c.tex"),
    ]
    #expect(try select(docs, only: "").count == 3)
    #expect(try select(docs, only: "SM-001 02_Org/b.org").map(\.id) == ["SM-001", "SM-020"])
    #expect(try select(docs, only: "03_LaTeX").map(\.id) == ["SM-030"])
    #expect(try select(docs, only: "03_LaTeX/Japanese/").map(\.id) == ["SM-030"])
    #expect(throws: ShowcaseError.self) { try select(docs, only: "SM-001 SM-999") }
    #expect(throws: ShowcaseError.self) { try select(docs, only: "03_La") }
}

@Test("SET は 1・2・arxiv と set1・set2 を受け付ける")
func setNames() throws {
    #expect(try SetName.parse("1") == .set1)
    #expect(try SetName.parse("set2") == .set2)
    #expect(try SetName.parse("arXiv") == .arxiv)
    #expect(throws: ShowcaseError.self) { try SetName.parse("3") }
}

@Test("arXiv のマニフェストの main は、論文フォルダーの中にある LaTeX の通常ファイルに限る")
func arxivManifestRejects() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let outside = try scratchFolder()
    defer { try? fm.removeItem(at: outside) }
    try write(Data("<script></script>".utf8), folder.appendingPathComponent("p1/page.html"))
    try write(Data("\\documentclass{article}".utf8), outside.appendingPathComponent("secret.tex"))
    try fm.createDirectory(at: folder.appendingPathComponent("p2"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(
        at: folder.appendingPathComponent("p2/main.tex"),
        withDestinationURL: outside.appendingPathComponent("secret.tex"))
    try write(Data("\\documentclass{article}".utf8), folder.appendingPathComponent("p3/main.tex"))
    for (id, main) in [("p1", "page.html"), ("p2", "main.tex"), ("p3", "missing.tex"), ("p3", "../p3/main.tex")] {
        try write(
            Data(#"{"\#(id)":{"status":"tex","main":"\#(main)"}}"#.utf8), folder.appendingPathComponent("manifest.json")
        )
        #expect(throws: ShowcaseError.self) { try arxivDocuments(folder) }
    }
    try write(Data(#"{"p3":{"status":"tex","main":"main.tex"}}"#.utf8), folder.appendingPathComponent("manifest.json"))
    #expect(try arxivDocuments(folder) == [ShowcaseDocument(id: "p3", path: "p3/main.tex")])
}

@Test("自動で探すときも、論文フォルダーの外を指すリンクの原稿は選ばない")
func arxivScanSkipsLinks() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let outside = try scratchFolder()
    defer { try? fm.removeItem(at: outside) }
    try write(
        Data(("\\documentclass{article}\n\\begin{document}\n" + String(repeating: "x", count: 900)).utf8),
        outside.appendingPathComponent("big.tex"))
    try write(Data("\\documentclass{article}\n\\begin{document}\n".utf8), folder.appendingPathComponent("p/small.tex"))
    try fm.createSymbolicLink(
        at: folder.appendingPathComponent("p/big.tex"), withDestinationURL: outside.appendingPathComponent("big.tex"))
    try fm.createSymbolicLink(at: folder.appendingPathComponent("q"), withDestinationURL: outside)
    // The linked paper folder q is not followed either.
    #expect(try arxivDocuments(folder) == [ShowcaseDocument(id: "p", path: "p/small.tex")])
}

@Test("safeName で同じフォルダー名になる論文 ID は誤りにする")
func arxivCollisions() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    try write(Data("\\documentclass{article}".utf8), folder.appendingPathComponent("math_0101001/main.tex"))
    try write(
        Data(
            #"{"math/0101001":{"status":"tex","main":"main.tex"},"math_0101001":{"status":"tex","main":"main.tex"}}"#
                .utf8),
        folder.appendingPathComponent("manifest.json"))
    #expect(throws: ShowcaseError.self) { try arxivDocuments(folder) }
}
