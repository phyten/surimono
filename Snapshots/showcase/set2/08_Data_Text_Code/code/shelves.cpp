#include <algorithm>
#include <iostream>
#include <numeric>
#include <stdexcept>
#include <string>
#include <vector>

struct Box { std::string code; int weight; };
struct Shelf { int total = 0; std::vector<Box> boxes; };

std::vector<Shelf> distribute(std::vector<Box> boxes, std::size_t count) {
    if (count == 0) throw std::invalid_argument("棚がない");
    std::stable_sort(boxes.begin(), boxes.end(),
                     [](const Box& a, const Box& b) { return a.weight > b.weight; });
    std::vector<Shelf> shelves(count);
    for (const auto& box : boxes) {
        if (box.weight < 0) throw std::invalid_argument("負の重さ");
        auto target = std::min_element(shelves.begin(), shelves.end(),
            [](const Shelf& a, const Shelf& b) { return a.total < b.total; });
        target->boxes.push_back(box);
        target->total += box.weight;
    }
    return shelves;
}

int main() {
    const auto shelves = distribute({{"A", 8}, {"B", 6}, {"C", 5},
                                     {"D", 4}, {"E", 3}, {"F", 2}}, 3);
    int index = 1;
    for (const auto& shelf : shelves) {
        std::cout << "架空棚 " << index++ << ": " << shelf.total << '\n';
        for (const auto& box : shelf.boxes) std::cout << "  " << box.code << '\n';
    }
}

// T21 棚の重さを分ける小さな配置法。この例の値と役割名は全て架空。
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
// 末尾識別子: T21-END
