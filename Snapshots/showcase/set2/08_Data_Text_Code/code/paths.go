package main

import "fmt"

type Graph map[string][]string

func ShortestPath(g Graph, start, goal string) ([]string, bool) {
    queue := []string{start}
    parent := map[string]string{}
    visited := map[string]bool{start: true}
    for head := 0; head < len(queue); head++ {
        current := queue[head]
        if current == goal {
            path := []string{goal}
            for current != start {
                current = parent[current]
                path = append(path, current)
            }
            for i, j := 0, len(path)-1; i < j; i, j = i+1, j-1 {
                path[i], path[j] = path[j], path[i]
            }
            return path, true
        }
        for _, next := range g[current] {
            if visited[next] { continue }
            visited[next] = true
            parent[next] = current
            queue = append(queue, next)
        }
    }
    return nil, false
}

func main() {
    graph := Graph{
        "入口": {"受付", "返却口"},
        "受付": {"閲覧室"},
        "返却口": {"仮棚"},
        "閲覧室": {"仮棚", "保管室"},
        "仮棚": {"保管室"},
    }
    route, found := ShortestPath(graph, "入口", "保管室")
    fmt.Println(route, found)
}

// T16 架空書庫の最短経路。この例の値と役割名は全て架空。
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
// 末尾識別子: T16-END
