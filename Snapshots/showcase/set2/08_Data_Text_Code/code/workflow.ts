type Draft = { kind: "draft"; code: string; note: string };
type Checked = { kind: "checked"; code: string; count: number };
type Stored = { kind: "stored"; code: string; shelf: string };
type State = Draft | Checked | Stored;
type Event =
  | { type: "check"; count: number }
  | { type: "store"; shelf: string }
  | { type: "reset" };

function transition(state: State, event: Event): State {
  if (event.type === "reset") {
    return { kind: "draft", code: state.code, note: "再照合" };
  }
  switch (state.kind) {
    case "draft":
      if (event.type !== "check" || event.count < 0) return state;
      return { kind: "checked", code: state.code, count: event.count };
    case "checked":
      if (event.type !== "store" || event.shelf.trim() === "") return state;
      return { kind: "stored", code: state.code, shelf: event.shelf };
    case "stored":
      return state;
  }
}

function describe(state: State): string {
  switch (state.kind) {
    case "draft": return `下書き ${state.code}: ${state.note}`;
    case "checked": return `照合済 ${state.code}: ${state.count}点`;
    case "stored": return `保管済 ${state.code}: ${state.shelf}`;
  }
}

let current: State = { kind: "draft", code: "TS-01", note: "架空札" };
current = transition(current, { type: "check", count: 12 });
current = transition(current, { type: "store", shelf: "薄明棚" });
console.log(describe(current));
export { transition, describe };

// T15 判別可能な状態で読む引継ぎ。この例の値と役割名は全て架空。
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
// 末尾識別子: T15-END
