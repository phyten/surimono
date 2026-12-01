use std::collections::BTreeMap;

#[derive(Debug, PartialEq)]
enum Issue {
    UnknownBox,
    Insufficient { available: u32, requested: u32 },
}

#[derive(Default)]
struct Inventory {
    boxes: BTreeMap<String, u32>,
}

impl Inventory {
    fn add(&mut self, code: &str, count: u32) {
        let entry = self.boxes.entry(code.to_owned()).or_insert(0);
        *entry = entry.checked_add(count).expect("枚数が多すぎる");
    }

    fn take(&mut self, code: &str, count: u32) -> Result<u32, Issue> {
        let value = self.boxes.get_mut(code).ok_or(Issue::UnknownBox)?;
        if *value < count {
            return Err(Issue::Insufficient { available: *value, requested: count });
        }
        *value -= count;
        Ok(*value)
    }
}

fn main() {
    let mut stock = Inventory::default();
    stock.add("RS-01", 12);
    stock.add("RS-02", 8);
    assert_eq!(stock.take("RS-01", 5), Ok(7));
    assert_eq!(stock.take("missing", 1), Err(Issue::UnknownBox));
    assert_eq!(stock.take("RS-02", 9),
               Err(Issue::Insufficient { available: 8, requested: 9 }));
    println!("架空の枚数を確認した");
}

// T17 枚数の不足を型で表す台帳。この例の値と役割名は全て架空。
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
// 末尾識別子: T17-END
