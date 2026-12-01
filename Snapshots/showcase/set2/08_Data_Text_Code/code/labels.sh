#!/usr/bin/env bash
set -euo pipefail

# ファイルへの書込みやネットワーク接続はしない。
format_label() {
  local label_code="$1"
  local label_count="$2"
  if [[ ! "$label_count" =~ ^[0-9]+$ ]]; then
    printf '枚数が数ではありません: %s\n' "$label_count" >&2
    return 1
  fi
  printf '%-8s | %3d | 架空の箱\n' "$label_code" "$label_count"
}

label_codes=(SH-01 SH-02 SH-03 SH-04 SH-05 SH-06)
label_counts=(12 8 4 16 6 10)
label_total=0
printf '番号     | 枚数 | 説明\n'
for label_index in "${!label_codes[@]}"; do
  format_label "${label_codes[$label_index]}" "${label_counts[$label_index]}"
  label_total=$((label_total + label_counts[label_index]))
done
printf '合計     | %3d | 6箱\n' "$label_total"
[[ "$label_total" -eq 56 ]]

read -r -d '' explanation <<'NOTE' || true
この原稿は表示を確認するための架空のコードです。
引用された $label_code と $(date) は、ここでは文字です。
長い行やインデント、引用符を紙面に残します。
NOTE
printf '%s\n' "$explanation"

# T25 架空の札を標準出力に並べる。この例の値と役割名は全て架空。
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
# 末尾識別子: T25-END
