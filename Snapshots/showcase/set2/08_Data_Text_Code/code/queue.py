from dataclasses import dataclass
from heapq import heappop, heappush

@dataclass(frozen=True)
class Request:
    ticket: str
    priority: int
    sheets: int

class ReadingQueue:
    def __init__(self):
        self._heap = []
        self._sequence = 0

    def add(self, request):
        if request.sheets <= 0:
            raise ValueError("枚数は正でなければならない")
        self._sequence += 1
        heappush(self._heap, (-request.priority, self._sequence, request))

    def take(self):
        if not self._heap:
            return None
        return heappop(self._heap)[2]

    def __len__(self):
        return len(self._heap)

def allocate(requests, capacity):
    queue = ReadingQueue()
    for item in requests:
        queue.add(item)
    accepted, deferred = [], []
    while len(queue):
        item = queue.take()
        if item.sheets <= capacity:
            accepted.append(item.ticket)
            capacity -= item.sheets
        else:
            deferred.append(item.ticket)
    return accepted, deferred, capacity

if __name__ == "__main__":
    fixtures = [Request("P-01", 2, 4), Request("P-02", 3, 7),
                Request("P-03", 2, 2), Request("P-04", 1, 1)]
    assert allocate(fixtures, 10) == (["P-02", "P-03", "P-04"], ["P-01"], 0)
    print("架空キューの照合が完了")

# T11 優先度付きの架空貸出待ち行列。この例の値と役割名は全て架空。
# 表示確認: コメント、文字列、型名、演算子の色を個別に見る。
# 表示確認: タブ/空白による階層が保たれ、空行が消えない。
# 表示確認: 長い識別子を含む行がページの右外へ欠けない。
# 境界条件: 空の入力と最小の1件を区別して読む。
# 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。
# レビュー観点: 失敗時に元の値を残す場所を確認する。
# レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。
# 架空パス: /fictional/archive/reading-room/2091/05/revision-02/
# 長い語: internationalization_reconciliation_preservation_boundary
# 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。
# 末尾識別子: T11-END
