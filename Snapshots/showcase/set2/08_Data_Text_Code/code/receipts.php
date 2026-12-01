<?php
declare(strict_types=1);

final readonly class Receipt {
    public function __construct(
        public string $code,
        public int $order,
        public string $note,
    ) {}
}

function uniqueReceipts(array $rows): array {
    $byCode = [];
    foreach ($rows as $row) {
        if (!$row instanceof Receipt) {
            throw new InvalidArgumentException('受領札ではありません');
        }
        if (!array_key_exists($row->code, $byCode)) {
            $byCode[$row->code] = $row;
        }
    }
    $result = array_values($byCode);
    usort($result, fn(Receipt $a, Receipt $b) =>
        ($a->order <=> $b->order) ?: strcmp($a->code, $b->code));
    return $result;
}

$rows = [
    new Receipt('PH-03', 3, '保管'),
    new Receipt('PH-01', 1, '受領'),
    new Receipt('PH-02', 2, '照合'),
    new Receipt('PH-01', 1, '同じ札の再読取'),
];
foreach (uniqueReceipts($rows) as $row) {
    echo "{$row->code}\t{$row->note}\n";
}

// T24 重複しない受領札の並べ替え。この例の値と役割名は全て架空。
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
// 末尾識別子: T24-END
