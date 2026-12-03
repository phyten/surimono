import Foundation
import SurimonoCore
import Testing

@testable import Surimono

@MainActor
struct DocumentSettingsSessionTests {
    @Test("同じ窓で後のハッシュを開始すると、遅れて終わる古いハッシュは通知しない")
    func onlyCurrentHashIsDelivered() async {
        let session = DocumentSettingsSession(store: nil, locationURL: nil)
        let started = AsyncStream<Void>.makeStream()
        let finish = AsyncStream<Void>.makeStream()
        let heldHash: @Sendable (Data) async -> ContentHash = { bytes in
            started.continuation.finish()
            for await _ in finish.stream { break }
            return ContentHash.of(bytes)
        }
        let older = session.computeHash(for: Data("old".utf8), using: heldHash) { _ in
            Issue.record("The old file was accepted after a new request")
        }
        for await _ in started.stream {}
        let current = Data("new".utf8)
        var received: [ContentHash] = []
        let newer = session.computeHash(for: current) { received.append($0) }
        finish.continuation.finish()
        await older.value
        await newer.value
        #expect(older.isCancelled)
        #expect(received == [ContentHash.of(current)])
    }
}
