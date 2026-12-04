import AppKit
import Foundation
import Network
import SurimonoCore
import Synchronization
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HTMLRemovalReviewTests {
    init() { _ = NSApplication.shared }

    @Test(
        "ライブの印と紙面で消える箇所が一致し、生き残った本文の親を覆わない",
        arguments: [false, true])
    func matchesPrintableRemoval(keepArticleOnly: Bool) async throws {
        let marker = UUID()
        let attribute = HTMLRemovalReviewScript.attribute(marker)
        let html = """
            <!doctype html><meta charset="utf-8"><body>
            <div \(attribute)="1"><aside \(attribute)="2">OUTER HELPER</aside>
            <article \(attribute)="3"><h1 \(attribute)="4">MAIN TEXT</h1>
            <div \(attribute)="5" aria-label="Advertisement">AD MATERIAL</div>
            <p class="banner" \(attribute)="6">BANNER TEXT</p>
            <p \(attribute)="7" style="display:none">ALREADY HIDDEN</p></article></div>
            """
        let preset = HTMLCleanupPreset(
            id: "review", name: "Review", removeSelectors: ["aside"],
            keepSelectors: keepArticleOnly ? ["article"] : [], extraCSS: ".banner { display: none; }")
        let theme = try #require(try PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: preset, smartRemoval: .init())
        let renderer = DocumentRenderer()
        let source = DocumentSource.liveSnapshot(html, of: nil)
        let report = try await renderer.reviewHTMLRemoval(source, settings: settings, marker: marker)
        #expect(Set(report.removedSlots) == [2, 5, 6])
        #expect(report.candidates.count == 1)
        let plain = html.replacingOccurrences(of: " " + attribute + #"="\d+""#, with: "", options: .regularExpression)
        let paper = try await renderer.prepare(.liveSnapshot(plain, of: nil), settings: settings)
        #expect(paper.smartRemovalCandidates == report.candidates)
        let text = try #require(paper.viewDocument.string)
        #expect(text.contains("MAIN TEXT"))
        #expect(!text.contains("OUTER HELPER"))
        #expect(!text.contains("AD MATERIAL"))
        #expect(!text.contains("BANNER TEXT"))
        #expect(!text.contains("ALREADY HIDDEN"))
        var keep = settings
        keep.smartRemoval = .init(keptIDs: report.candidates.map(\.id))
        let keptReport = try await renderer.reviewHTMLRemoval(source, settings: keep, marker: marker)
        #expect(Set(keptReport.removedSlots) == [2, 6])
        #expect(keptReport.candidates == report.candidates)
        let keptPaper = try await renderer.prepare(.liveSnapshot(plain, of: nil), settings: keep)
        #expect(keptPaper.viewDocument.string?.contains("AD MATERIAL") == true)
    }

    @Test("確認用のコピーが外部URLを要求しないことをローカル受信側で確かめる")
    func offlineDoesNotLoadHTTPResources() async throws {
        let hits = Mutex(0)
        let queue = DispatchQueue(label: "SurimonoTests.OfflineReview")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        defer { listener.cancel() }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { bytes, _, _, _ in
                if bytes?.isEmpty == false { hits.withLock { $0 += 1 } }
                let response = Data("HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n".utf8)
                connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let ready = Mutex(false)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.withLock { $0 = true } }
        }
        listener.start(queue: queue)
        let deadline = ContinuousClock.now + .seconds(2)
        while !ready.withLock({ $0 }), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(ready.withLock { $0 })
        let port = try #require(listener.port?.rawValue)
        try #require(port > 0)
        let pageSize = CGSize(width: 595, height: 842)
        let margins = WebPaginator.Margins.uniform(millimeters: 15)
        func page(_ route: String) -> WebPaginator.Source {
            .html("<p>Hello</p><img src='/\(route).png'>", baseURL: URL(string: "http://127.0.0.1:\(port)/"))
        }
        _ = try await WebPaginator().prepareOfflineHTML(
            page("review"), size: pageSize, margins: margins, script: "return 'done';")
        #expect(hits.withLock { $0 } == 0)
        // Check the listener independently; this is not a claim that normal print uses the network.
        let control = try #require(URL(string: "http://127.0.0.1:\(port)/control"))
        var request = URLRequest(url: control)
        request.timeoutInterval = 4
        let (_, response) = try await URLSession.shared.data(for: request)
        #expect((response as? HTTPURLResponse)?.statusCode == 204)
        #expect(hits.withLock { $0 } == 1)
    }

}
