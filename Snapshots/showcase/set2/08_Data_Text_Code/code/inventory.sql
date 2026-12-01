-- 架空の値だけを使う読取り専用の問い合わせ。
WITH boxes(code, zone, sheets, checked) AS (
    VALUES
        ('SQ-01', '紙棚', 12, 1),
        ('SQ-02', '紙棚', 8, 1),
        ('SQ-03', '布棚', 6, 0),
        ('SQ-04', '布棚', 10, 1),
        ('SQ-05', '模型棚', 4, 1),
        ('SQ-06', '模型棚', 2, 0),
        ('SQ-07', '紙棚', 16, 1),
        ('SQ-08', '布棚', 5, 1)
),
ranked AS (
    SELECT
        code,
        zone,
        sheets,
        checked,
        ROW_NUMBER() OVER (
            PARTITION BY zone ORDER BY sheets DESC, code
        ) AS position,
        SUM(sheets) OVER (
            PARTITION BY zone ORDER BY code
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS running_sheets
    FROM boxes
)
SELECT
    zone,
    COUNT(*) AS box_count,
    SUM(sheets) AS all_sheets,
    SUM(CASE WHEN checked = 1 THEN sheets ELSE 0 END) AS checked_sheets,
    MAX(CASE WHEN position = 1 THEN code END) AS largest_box
FROM ranked
GROUP BY zone
ORDER BY zone;

-- T30 保管室ごとの集計問い合わせ。この例の値と役割名は全て架空。
-- 表示確認: コメント、文字列、型名、演算子の色を個別に見る。
-- 表示確認: タブ/空白による階層が保たれ、空行が消えない。
-- 表示確認: 長い識別子を含む行がページの右外へ欠けない。
-- 境界条件: 空の入力と最小の1件を区別して読む。
-- 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。
-- レビュー観点: 失敗時に元の値を残す場所を確認する。
-- レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。
-- 架空パス: /fictional/archive/reading-room/2091/05/revision-02/
-- 長い語: internationalization_reconciliation_preservation_boundary
-- 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。
-- 末尾識別子: T30-END
