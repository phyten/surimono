data class Window(val from: Int, val until: Int) {
    init { require(from < until) { "空の区間は受け付けない" } }
}

fun mergeWindows(input: List<Window>): List<Window> {
    if (input.isEmpty()) return emptyList()
    val sorted = input.sortedWith(compareBy<Window> { it.from }.thenBy { it.until })
    val result = mutableListOf<Window>()
    var current = sorted.first()
    for (next in sorted.drop(1)) {
        current = if (next.from <= current.until) {
            Window(current.from, maxOf(current.until, next.until))
        } else {
            result += current
            next
        }
    }
    result += current
    return result.toList()
}

fun availableMinutes(windows: List<Window>): Int =
    mergeWindows(windows).sumOf { it.until - it.from }

fun main() {
    val fictional = listOf(
        Window(540, 600),
        Window(590, 630),
        Window(630, 660),
        Window(720, 750),
        Window(740, 780),
    )
    val merged = mergeWindows(fictional)
    check(merged == listOf(Window(540, 660), Window(720, 780)))
    check(availableMinutes(fictional) == 180)
    merged.forEach { println("架空の受入 ${it.from} から ${it.until}") }
}

// T19 連続する受入時刻のまとめ。この例の値と役割名は全て架空。
// 表示確認: コメント、文字列、型名、演算子の色を個別に見る。
// 表示確認: タブ/空白による階層が保たれ、空行が消えない。
// 表示確認: 長い識別子を含む行がページの右外へ欠けない。
// 境界条件: 空の入力と最小の1件を区別して読む。
// 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。
// レビュー観点: 失敗時に元の値を残す場所を確認する。
// レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。
// 架空パス: /fictional/archive/reading-room/2091/05/revision-02/
// 長い語: internationalization_reconciliation_preservation_boundary
// 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。
// 末尾識別子: T19-END
