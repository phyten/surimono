import CryptoKit
import Foundation
import SwaTex
import Testing

@testable import SurimonoFormats

/// The catalog is generated from the pinned SwaTex's sources. These tests keep it honest against the SwaTex the
/// package actually links, and fail when a raised SwaTex needs the catalog regenerated or a behaviour audited.
struct SwaTexCatalogTests {
    @Test("カタログは同梱するSwaTexのソースから作られている")
    func pinnedVersion() throws {
        let vendor = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Vendor/SwaTex")
        let metadata = vendor.appendingPathComponent("UPSTREAM.json")
        let upstream = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: metadata)) as? [String: String])
        #expect(upstream["revision"] == SwaTexCatalog.revision)
        #expect(upstream["version"] == SwaTexCatalog.version)

        let sources = vendor.appendingPathComponent("Sources/SwaTex")
        let manager = FileManager.default
        let paths = try #require(manager.subpaths(atPath: sources.path)).filter { $0.hasSuffix(".swift") }.sorted()
        #expect(!paths.isEmpty)
        var digest = SHA256()
        for path in paths {
            digest.update(data: Data(path.utf8))
            digest.update(data: try Data(contentsOf: sources.appendingPathComponent(path)))
        }
        #expect(digest.finalize().map { String(format: "%02x", $0) }.joined() == SwaTexCatalog.sourceHash)
    }

    @Test("コードで書かれた組み込みマクロは、どれも読み方を確かめた表にあり、コードも変わっていない")
    func functionMacrosAreAudited() {
        #expect(Set(SwaTexCatalog.functionMacros.keys) == Set(SwaTexCatalog.functionMacroBehaviour.keys))
        for (name, fingerprint) in SwaTexCatalog.functionMacros {
            #expect(SwaTexCatalog.functionMacroBehaviour[name]?.fingerprint == fingerprint, "\(name)")
        }
    }

    @Test("引数の読み方を決める SwaTex のコードは、引数の位置の追跡を確かめた時と変わっていない")
    func argumentReadingIsAudited() {
        #expect(SwaTexCatalog.argumentReading == SwaTexCatalog.auditedArgumentReading)
    }

    @Test("SwaTex だけの便宜の名前は、どれも SwaTex の組み込みの本文")
    func conveniencesAreTemplates() {
        for name in SwaTexCatalog.conveniences { #expect(SwaTexCatalog.templates[name] != nil, "\(name)") }
    }

    @Test("カタログの名前は、固定した SwaTex がどれも知っている")
    func namesAreKnown() {
        var names = Set(SwaTexCatalog.functions.keys).union(SwaTexCatalog.templates.keys)
        names.formUnion(SwaTexCatalog.functionMacros.keys)
        names.formUnion(SwaTexCatalog.mathSymbols)
        // An unknown command fails with the parser's own message for undefined names; a known one never does.
        func undefined(_ name: String) -> Bool {
            do {
                _ = try parseLaTeX(name + "{x}{x}{x}")
                return false
            } catch {
                return String(describing: error).contains("Undefined control sequence")
            }
        }
        #expect(undefined(#"\surimonoNoSuchCommand"#))
        for name in names.sorted() where MathExpansion.controlWord(name) {
            #expect(!undefined(name), "\(name)")
        }
        #expect(!SwaTexCatalog.knows(#"\surimonoNoSuchCommand"#))
    }

    @Test("書き換える命令は SwaTex が知らない名前だけ")
    func rewritesDoNotShadowSwaTex() {
        for name in MathCompatibility.names {
            #expect(!SwaTexCatalog.knows(name), "\(name)")
            #expect((try? parseLaTeX(name + "{x}")) == nil, "\(name)")
        }
    }

    /// A short use of a catalogued command, with arguments of the kind the parser reads.
    private static func use(_ name: String, _ function: SwaTexCatalog.Function) -> String {
        if function.infix { return "a" + name + " b" }
        let arguments = (0..<function.arguments).map { index -> String in
            switch function.kinds.flatMap({
                $0.indices.contains(index + function.optional) ? $0[index + function.optional] : nil
            }) {
            case .size?: "{1em}"
            case .color?: "{red}"
            case .raw?: "{x}"
            case .url?: "{x}"
            default: "{x}"
            }
        }
        return name + arguments.joined()
    }

    /// SwaTex's SVG of the input, with one fixed accessible label so two inputs can be compared.
    private static func svg(_ input: String) -> String? {
        guard let parsed = try? parseLaTeX(input) else { return nil }
        return MathRenderer.renderParsed(parsed, source: "f", original: "f", display: true)
    }

    @Test("カタログの命令は、文書のマクロと同じ式にあっても、マクロのない式と同じ画像で描く")
    func everyCommandBesideADocumentMacro() throws {
        var checked = 0
        var uses: [String] = []
        for (name, function) in SwaTexCatalog.functions.sorted(by: { $0.key < $1.key }) where function.math {
            // Internal helpers never reach SwaTex from a document: the input check refuses them.
            if !name.contains("@"), MathExpansion.permitted(name) { uses.append(Self.use(name, function)) }
        }
        for (name, template) in SwaTexCatalog.templates.sorted(by: { $0.key < $1.key }) where !name.contains("@") {
            uses.append(name + String(repeating: "{x}", count: SwaTexCatalog.parameterCount(template)))
        }
        uses += SwaTexCatalog.mathSymbols.sorted().filter { !$0.contains("@") }.map { "a" + $0 + " b" }
        for (name, environment) in SwaTexCatalog.environments.sorted(by: { $0.key < $1.key }) {
            uses.append(
                #"\begin{"# + name + "}" + String(repeating: "{c}", count: environment.arguments) + "x"
                    + #"\end{"# + name + "}")
        }
        let definitions = #"\def\docmacro{y}\def\docarg#1{[#1]}"#
        for use in uses {
            // A command SwaTex draws on its own must draw the same with a document macro before and after it.
            guard let expected = Self.svg("y+" + use + "+[z]") else { continue }
            let formula = #"\docmacro+"# + use + #"+\docarg{z}"#
            let input = try #require(AppMathInput.prepare(formula, definitions: definitions)?.input, "\(use)")
            #expect(Self.svg(input) == expected, "\(use)")
            checked += 1
        }
        #expect(checked > 1_000, "\(checked) of \(uses.count)")
    }
}
