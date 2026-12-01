import Foundation

// 読んでいた場所と「戻る・進む」を扱う、値型の教材。
//
// PDFKit、AppKit、ネットワーク、ファイルシステムには依存しない。
// ページ番号は画面に表示する 1 始まりの番号として扱う。
// 実際の PDF のページラベルとは別の概念なので混同しない。
//
// 保存するのは文書 ID、ページ、位置、説明だけである。
// PDFDocument や表示中のウインドウは履歴に保持しない。

enum HistoryError: Error, Equatable {
    case emptyDocumentID
    case invalidPage
    case invalidOffset
    case invalidCapacity
}

struct ReadingPlace: Equatable, Codable, Sendable {
    let documentID: String
    let page: Int
    let verticalFraction: Double
    let heading: String

    init(
        documentID: String,
        page: Int,
        verticalFraction: Double = 0,
        heading: String = ""
    ) throws {
        guard !documentID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HistoryError.emptyDocumentID
        }
        guard page >= 1 else { throw HistoryError.invalidPage }
        guard verticalFraction.isFinite,
              verticalFraction >= 0,
              verticalFraction <= 1
        else {
            throw HistoryError.invalidOffset
        }

        self.documentID = documentID
        self.page = page
        self.verticalFraction = verticalFraction
        self.heading = heading
    }

    // 自動生成の Decodable では通常の init を通らないため、
    // 復号の入口でも同じ検証を行う。
    private enum CodingKeys: String, CodingKey {
        case documentID, page, verticalFraction, heading
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            documentID: values.decode(String.self, forKey: .documentID),
            page: values.decode(Int.self, forKey: .page),
            verticalFraction: values.decode(Double.self, forKey: .verticalFraction),
            heading: values.decode(String.self, forKey: .heading)
        )
    }

    var summary: String {
        let detail = heading.isEmpty ? "見出しなし" : heading
        return "\(documentID) / \(page) ページ / \(detail)"
    }

    // 見出しの表記だけが変わっても、同じ位置として扱う。
    func hasSameLocation(as other: ReadingPlace) -> Bool {
        documentID == other.documentID
            && page == other.page
            && verticalFraction == other.verticalFraction
    }
}

struct HistorySnapshot: Codable, Sendable {
    let version: Int
    let current: ReadingPlace?
    let backward: [ReadingPlace]
    let forward: [ReadingPlace]
}

struct ReadingHistory: Sendable {
    private(set) var current: ReadingPlace?
    private(set) var backward: [ReadingPlace]
    private(set) var forward: [ReadingPlace]
    let capacity: Int

    init(capacity: Int = 100) throws {
        guard capacity >= 1 else { throw HistoryError.invalidCapacity }
        self.capacity = capacity
        current = nil
        backward = []
        forward = []
    }

    var canGoBack: Bool { !backward.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    // 新しい場所への明示的な移動。
    // 現在位置と同じなら履歴を増やさず、見出し情報だけを更新する。
    mutating func visit(_ place: ReadingPlace) {
        if let current, current.hasSameLocation(as: place) {
            self.current = place
            return
        }
        if let current {
            backward.append(current)
            let limit = capacity
            Self.trim(&backward, to: limit)
        }
        current = place
        forward.removeAll(keepingCapacity: true)
    }

    // スクロールで位置が変わった場合は現在位置だけを更新する。
    // 「戻る」を一回のスクロールごとに増やさないための入口。
    mutating func updateCurrent(_ place: ReadingPlace) {
        guard let current else {
            self.current = place
            return
        }
        guard current.documentID == place.documentID else {
            visit(place)
            return
        }
        self.current = place
    }

    @discardableResult
    mutating func goBack() -> ReadingPlace? {
        guard let destination = backward.popLast() else { return nil }
        if let current {
            forward.append(current)
            let limit = capacity
            Self.trim(&forward, to: limit)
        }
        current = destination
        return destination
    }

    @discardableResult
    mutating func goForward() -> ReadingPlace? {
        guard let destination = forward.popLast() else { return nil }
        if let current {
            backward.append(current)
            let limit = capacity
            Self.trim(&backward, to: limit)
        }
        current = destination
        return destination
    }

    // 文書を対象から外す操作。元ファイルを削除する処理ではない。
    // 現在位置が対象文書なら、履歴の末尾から別の文書へ移る。
    mutating func forget(documentID: String) {
        backward.removeAll { $0.documentID == documentID }
        forward.removeAll { $0.documentID == documentID }
        if current?.documentID == documentID {
            current = backward.popLast() ?? forward.popLast()
        }
    }

    func snapshot() -> HistorySnapshot {
        HistorySnapshot(
            version: 1,
            current: current,
            backward: backward,
            forward: forward
        )
    }

    // 将来の形式を勝手に読み替えず、未対応なら false を返す。
    // 復元先の容量が小さい場合は古い項目から落とす。
    @discardableResult
    mutating func restore(_ snapshot: HistorySnapshot) -> Bool {
        guard snapshot.version == 1 else { return false }
        current = snapshot.current
        backward = Array(snapshot.backward.suffix(capacity))
        forward = Array(snapshot.forward.suffix(capacity))
        return true
    }

    private static func trim(_ places: inout [ReadingPlace], to limit: Int) {
        let extra = places.count - limit
        if extra > 0 { places.removeFirst(extra) }
    }
}

// 教材データはすべて架空である。文書 ID はパスではない。
func samplePlaces() throws -> [ReadingPlace] {
    [
        try ReadingPlace(documentID: "archive-plan", page: 1, heading: "資料室の計画"),
        try ReadingPlace(documentID: "archive-plan", page: 7, heading: "公開の範囲"),
        try ReadingPlace(documentID: "booklet-guide", page: 3, heading: "図とキャプション"),
        try ReadingPlace(documentID: "booklet-guide", page: 11, heading: "中綴じの読み順"),
        try ReadingPlace(documentID: "review-handbook", page: 5, heading: "状態と権限")
    ]
}

// 明示的に呼び出した場合だけ実行される。標準出力にも書き込まない。
func demonstration() throws -> [String] {
    let places = try samplePlaces()
    var history = try ReadingHistory(capacity: 4)
    var results: [String] = []

    for place in places {
        history.visit(place)
        results.append("移動: " + place.summary)
    }
    if let previous = history.goBack() {
        results.append("戻る: " + previous.summary)
    }
    if let next = history.goForward() {
        results.append("進む: " + next.summary)
    }

    let stored = history.snapshot()
    var restored = try ReadingHistory(capacity: 2)
    if restored.restore(stored), let place = restored.current {
        results.append("復元: " + place.summary)
    }
    return results
}
