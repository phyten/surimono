# 実測ではない、小さな固定の点検値。
readings <- data.frame(
  zone = rep(c("紙棚", "布棚", "模型棚"), each = 6),
  value = c(12, 14, 13, 16, 15, 17,
            8, 9, 7, 11, 10, 12,
            4, 6, 5, 8, 7, 9),
  valid = c(rep(TRUE, 17), FALSE)
)

summarize_zone <- function(part) {
  selected <- part$value[part$valid]
  stopifnot(length(selected) > 0L)
  data.frame(
    count = length(selected),
    minimum = min(selected),
    median = median(selected),
    maximum = max(selected),
    spread = IQR(selected)
  )
}

parts <- split(readings, readings$zone)
result <- do.call(rbind, lapply(parts, summarize_zone))
result$zone <- rownames(result)
rownames(result) <- NULL
result <- result[, c("zone", "count", "minimum", "median", "maximum", "spread")]
print(result)
stopifnot(sum(result$count) == 17)

notes <- c(
  "欠測と無効値を区別する。",
  "分位点の方式はRの既定値を用いる。",
  "結果は架空データの確認であって実測の結論ではない。"
)
cat(paste(notes, collapse = "\n"), "\n")

# T27 架空点検値の分位点。この例の値と役割名は全て架空。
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
# 末尾識別子: T27-END
