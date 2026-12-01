import Foundation

struct Size: Equatable {
    let width: Double
    let height: Double

    var rotated: Size { Size(width: height, height: width) }
}

struct Insets {
    let top: Double
    let right: Double
    let bottom: Double
    let left: Double
}

enum PackingError: Error {
    case invalidSize
    case noPrintableArea
}

func fittedScale(content: Size, paper: Size, insets: Insets) throws -> Double {
    guard content.width > 0, content.height > 0 else {
        throw PackingError.invalidSize
    }
    let usable = Size(width: paper.width - insets.left - insets.right,
                      height: paper.height - insets.top - insets.bottom)
    guard usable.width > 0, usable.height > 0 else {
        throw PackingError.noPrintableArea
    }
    return min(1, usable.width / content.width, usable.height / content.height)
}

let sheet = Size(width: 210, height: 297)
let drawing = Size(width: 300, height: 100)
let margins = Insets(top: 15, right: 15, bottom: 15, left: 15)
let portrait = try fittedScale(content: drawing, paper: sheet, insets: margins)
let landscape = try fittedScale(content: drawing, paper: sheet.rotated, insets: margins)
assert(portrait == 0.6)
assert(landscape == 0.89)
print("架空の図の倍率", portrait, landscape)

// T13 用紙の向きと余白の計算。この例の値と役割名は全て架空。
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
// 末尾識別子: T13-END
