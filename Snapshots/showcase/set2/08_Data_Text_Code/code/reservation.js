"use strict";

function normalizeWindow(value) {
  const { id, start, end } = value;
  if (!Number.isInteger(start) || !Number.isInteger(end) || start >= end) {
    throw new RangeError("終了は開始より後に置く");
  }
  return Object.freeze({ id: String(id), start, end });
}

function conflicts(a, b) {
  // 半開区間なので終了と次の開始が一致しても衝突しない。
  return a.start < b.end && b.start < a.end;
}

function reserveAll(windows) {
  const ordered = windows.map(normalizeWindow).sort((a, b) =>
    a.end - b.end || a.start - b.start || a.id.localeCompare(b.id));
  const accepted = [];
  const rejected = [];
  for (const window of ordered) {
    const previous = accepted.at(-1);
    if (!previous || !conflicts(previous, window)) {
      accepted.push(window);
    } else {
      rejected.push(window);
    }
  }
  return { accepted, rejected };
}

const plan = reserveAll([
  { id: "JS-01", start: 9, end: 11 },
  { id: "JS-02", start: 10, end: 12 },
  { id: "JS-03", start: 11, end: 13 },
  { id: "JS-04", start: 13, end: 14 },
]);
console.assert(plan.accepted.length === 3);
console.assert(plan.rejected[0].id === "JS-02");
console.log(plan);

// T14 区間が重ならない閲覧予約。この例の値と役割名は全て架空。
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
// 末尾識別子: T14-END
