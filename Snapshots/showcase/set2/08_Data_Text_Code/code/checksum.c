#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* 作例専用の検査値。セキュリティ目的には使わない。 */
static uint32_t label_checksum(const unsigned char *bytes, size_t count) {
    uint32_t sum = 0;
    for (size_t i = 0; i < count; ++i) {
        sum = (sum * 31u + bytes[i]) % 65521u;
    }
    return sum;
}

struct label {
    const char *code;
    size_t sheets;
};

static void print_label(const struct label *value) {
    uint32_t checksum = label_checksum(
        (const unsigned char *)value->code, strlen(value->code));
    printf("%s sheets=%zu check=%u\n", value->code, value->sheets, checksum);
}

int main(void) {
    const struct label values[] = {
        {"C-001", 12}, {"C-002", 8}, {"C-003", 4},
        {"C-004", 16}, {"C-005", 6}, {"C-006", 10}
    };
    const size_t length = sizeof values / sizeof values[0];
    for (size_t i = 0; i < length; ++i) print_label(&values[i]);
    if (label_checksum((const unsigned char *)"", 0) != 0) return 1;
    return 0;
}

/* T20 札番号の小さな検査値。この例の値と役割名は全て架空。 */
/* 表示確認: コメント、文字列、型名、演算子の色を個別に見る。 */
/* 表示確認: タブ/空白による階層が保たれ、空行が消えない。 */
/* 表示確認: 長い識別子を含む行がページの右外へ欠けない。 */
/* 境界条件: 空の入力と最小の1件を区別して読む。 */
/* 境界条件: 同じ識別子、同じ優先度、同じ時刻の扱いを見る。 */
/* レビュー観点: 失敗時に元の値を残す場所を確認する。 */
/* レビュー観点: 並べ替えの前後で同じ件数が残るかを考える。 */
/* 架空パス: /fictional/archive/reading-room/2091/05/revision-02/ */
/* 長い語: internationalization_reconciliation_preservation_boundary */
/* 文字: 全角ＡＢＣ１２３ と 半角ABC123、日本語の括弧（試作）。 */
/* 末尾識別子: T20-END */
