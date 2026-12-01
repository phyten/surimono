import Foundation
import Testing

@testable import Surimono

@MainActor
struct FolderAccessTests {
    @Test("フォルダ許可を保存し祖先のブックマークを解決して閉じると解放する")
    func ancestorAndLifetime() throws {
        let suite = "FolderAccessTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var starts = 0
        var stops = 0
        let backend = FolderAccess.Backend(
            create: { Data($0.path.utf8) },
            resolve: { (URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)), false) },
            start: { _ in
                starts += 1
                return true
            }, stop: { _ in stops += 1 })
        let folder = URL(fileURLWithPath: "/documents", isDirectory: true)
        try FolderAccess(defaults: defaults, backend: backend).remember(folder)
        let store = FolderAccess(defaults: defaults, backend: backend)
        let lease = try #require(store.acquire(for: folder.appending(path: "sub/report.md")))
        #expect(lease.url.path == folder.path)
        #expect(store.acquire(for: URL(fileURLWithPath: "/documents-other/report.md")) == nil)
        lease.close()
        lease.close()
        #expect(starts == stops)
    }

    @Test("古いブックマークは許可中に更新し解決できないものを捨てる")
    func staleBookmarks() throws {
        let suite = "FolderAccessTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = URL(fileURLWithPath: "/documents", isDirectory: true)
        var creations = 0
        var fail = false
        let backend = FolderAccess.Backend(
            create: { _ in
                creations += 1
                return Data([UInt8(creations)])
            },
            resolve: { _ in
                if fail { throw CocoaError(.fileReadCorruptFile) }
                return (folder, true)
            }, start: { _ in true }, stop: { _ in })
        let store = FolderAccess(defaults: defaults, backend: backend)
        try store.remember(folder)
        let lease = try #require(store.acquire(for: folder.appending(path: "report.md")))
        #expect(creations == 2)
        lease.close()
        fail = true
        #expect(store.acquire(for: folder.appending(path: "report.md")) == nil)
        fail = false
        #expect(store.acquire(for: folder.appending(path: "report.md")) == nil)
    }
    @Test("古いブックマークの更新失敗は許可を解放して記録を捨てる")
    func failedRenewalReleasesAccess() throws {
        let suite = "FolderAccessTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = URL(fileURLWithPath: "/documents", isDirectory: true)
        var fail = false
        var active = 0
        let backend = FolderAccess.Backend(
            create: { _ in
                if fail { throw CocoaError(.fileWriteNoPermission) }
                return Data([1])
            }, resolve: { _ in (folder, true) },
            start: { _ in
                active += 1
                return true
            }, stop: { _ in active -= 1 })
        let store = FolderAccess(defaults: defaults, backend: backend)
        try store.remember(folder)
        fail = true
        #expect(store.acquire(for: folder.appending(path: "report.md")) == nil)
        #expect(active == 0)
        fail = false
        #expect(store.acquire(for: folder.appending(path: "report.md")) == nil)
    }

    @Test("子のあと親を許可すると取り直しと新しいインスタンスの両方で親を選ぶ")
    func broaderGrantSurvivesReopening() throws {
        let suite = "FolderAccessTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var active = 0
        let backend = FolderAccess.Backend(
            create: { Data($0.path.utf8) },
            resolve: { (URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)), false) },
            start: { _ in
                active += 1
                return true
            }, stop: { _ in active -= 1 })
        let parent = URL(fileURLWithPath: "/documents", isDirectory: true)
        let child = parent.appending(path: "sub", directoryHint: .isDirectory)
        let document = child.appending(path: "report.md")
        let store = FolderAccess(defaults: defaults, backend: backend)
        try store.remember(child)
        let initial = try #require(store.acquire(for: document))
        #expect(initial.url.path == child.path)
        initial.close()
        try store.remember(parent)
        for instance in [store, FolderAccess(defaults: defaults, backend: backend)] {
            let lease = try #require(instance.acquire(for: document))
            #expect(lease.url.path == parent.path)
            lease.close()
        }
        #expect(active == 0)
    }

    private static let pathBackend = FolderAccess.Backend(
        create: { Data($0.path.utf8) },
        resolve: { (URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)), false) },
        start: { _ in true }, stop: { _ in })

    @Test("文書を含まないフォルダの許可は、その文書のフォルダの文書だけが使う")
    func farGrantIsForItsDocumentsOnly() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let far = URL(fileURLWithPath: "/elsewhere/figures", isDirectory: true)
        let document = URL(fileURLWithPath: "/work/paper/latex/main.tex")
        try FolderAccess(defaults: suite.defaults, backend: Self.pathBackend).remember(far, for: document)
        let store = FolderAccess(defaults: suite.defaults, backend: Self.pathBackend)
        #expect(store.acquireOthers(for: document).map(\.url.path) == [far.path])
        #expect(store.acquireOthers(for: URL(fileURLWithPath: "/work/other/notes.tex")).isEmpty)
        #expect(store.acquire(for: document) == nil)
        // A document inside the far folder does not get it either: it was allowed for the paper only.
        #expect(store.acquire(for: far.appending(path: "inner/notes.md")) == nil)
        #expect(store.acquireOthers(for: far.appending(path: "inner/notes.md")).isEmpty)
    }

    @Test("文書のフォルダを Data ボリューム経由で開き直しても、別のフォルダの許可を使う")
    func otherFolderFollowsDataVolumeSpelling() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let far = URL(fileURLWithPath: "/elsewhere/figures", isDirectory: true)
        let store = FolderAccess(defaults: suite.defaults, backend: Self.pathBackend)
        try store.remember(far, for: URL(fileURLWithPath: "/Users/someone/paper/latex/main.tex"))
        let reopened = URL(fileURLWithPath: "/System/Volumes/Data/Users/someone/paper/latex/main.tex")
        #expect(store.acquireOthers(for: reopened).map(\.url.path) == [far.path])
    }

    @Test("ファームリンクでない /System/Volumes/Data/usr の文書は、/usr の文書の許可を使わない")
    func otherFolderKeepsDistinctVolumes() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let store = FolderAccess(defaults: suite.defaults, backend: Self.pathBackend)
        try store.remember(
            URL(fileURLWithPath: "/elsewhere/figures", isDirectory: true),
            for: URL(fileURLWithPath: "/usr/paper/main.tex"))
        #expect(store.acquireOthers(for: URL(fileURLWithPath: "/System/Volumes/Data/usr/paper/main.tex")).isEmpty)
    }

    @Test("別のフォルダの許可の古いブックマークは、使うときに作り直す")
    func staleOtherFolderIsRenewed() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        var creations = 0
        let far = URL(fileURLWithPath: "/elsewhere/figures", isDirectory: true)
        let backend = FolderAccess.Backend(
            create: { _ in
                creations += 1
                return Data([UInt8(creations)])
            }, resolve: { _ in (far, true) }, start: { _ in true }, stop: { _ in })
        let document = URL(fileURLWithPath: "/work/paper/latex/main.tex")
        let store = FolderAccess(defaults: suite.defaults, backend: backend)
        try store.remember(far, for: document)
        #expect(store.acquireOthers(for: document).map(\.url.path) == [far.path])
        #expect(creations == 2)
    }

    @Test("文書を含むフォルダの許可は、これまでどおりそのフォルダの中の文書が使う")
    func containingGrantIsNotAnOtherFolder() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let paper = URL(fileURLWithPath: "/work/paper", isDirectory: true)
        let document = paper.appending(path: "latex/main.tex")
        let store = FolderAccess(defaults: suite.defaults, backend: Self.pathBackend)
        try store.remember(paper, for: document)
        #expect(store.acquireOthers(for: document).isEmpty)
        #expect(store.acquire(for: document)?.url.path == paper.path)
    }

    @Test("解決できなくなった別のフォルダの許可は、文書の記録から外す")
    func unresolvableOtherFolderIsForgotten() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        var fails = false
        let backend = FolderAccess.Backend(
            create: { Data($0.path.utf8) },
            resolve: {
                if fails { throw CocoaError(.fileReadCorruptFile) }
                return (URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)), false)
            }, start: { _ in true }, stop: { _ in })
        let document = URL(fileURLWithPath: "/work/paper/latex/main.tex")
        let store = FolderAccess(defaults: suite.defaults, backend: backend)
        try store.remember(URL(fileURLWithPath: "/elsewhere/figures", isDirectory: true), for: document)
        fails = true
        #expect(store.acquireOthers(for: document).isEmpty)
        fails = false
        #expect(store.acquireOthers(for: document).isEmpty)
    }
}
