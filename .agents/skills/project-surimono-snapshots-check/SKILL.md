---
name: project-surimono-snapshots-check
description: Checks Surimono's rendering and UI against the approved snapshot baseline (or a previous release) and reports the differences with exit codes. Use after changing rendering, themes, LaTeX reading, UI or the capture code, or when asked to compare the current checkout with an earlier version. On demand only, never in CI. Not for approving or publishing a new baseline (use project-surimono-snapshots-update).
---

# Surimono のスナップショット・チェック

任意の検査で、CI では走らせない。実行するのは、メンテナが指定したときか、エージェントの提案をメンテナが承認したときだけ。詳細と置き場所は [開発と検証](../../../docs/agent-guide/development.md#スナップショット見た目の回帰)。

## 手順

1. ログイン中の Mac のリポジトリルートで `make snapshots-check` を実行する。基準の ref `refs/snapshots/baseline` を取得し、Debug アプリを組み立て、全ケースを撮影してレポートを作る。画像の基準がなくても撮影とレポートまで進む。調査中は `ONLY="id id"` や `ONLY="tag:latex"` で絞れる。
2. 出力の見出しで run と基準の macOS・倍率・保管場所を確かめ、`!` で始まる注意を読む。最後に表示される `report.html` と同じフォルダーの `report.json` を読む。
3. 終了コードで判断する（make の表示は `Error N`）。
   - 0: 差なし。1: 差あり。2: ツールの誤り。
   - 3: 基準がないか欠けている（`missingVisual` を含む）。画素の比較が走っていないケースがある。基準を作るときは project-surimono-snapshots-update に移る。
   - 4: 基準の macOS メジャーが run と違う（`osMismatch`）。数値は参考。macOS を上げた後なら全件の撮り直しが必要と報告する。同じメジャーの別ビルドは同じ基準として比べる。
4. 変更のあったケース ID と、`regression.metrics` の `pageDelta`・`maxShiftPt`・`maxBoxDeltaPt`・`changedAreaRatio`（100倍で %）・`textEdits` を報告する。`regression.pages` の画像と `moves`・`edits` で中身を確かめる。LaTeX の `fidelity` は実 TeX との差、`trend` は前回承認からの推移で、終了コードには影響しない。

## 前の版と比べる

- `make snapshots-check REF=v0.69.0` は、その版の参照 run `ref-v0.69.0-<macOS>-<倍率>x` がなければ `make snapshots-ref-run` で作ってから、現在の撮影と比べる。結果は `report-against-<run>.html`。
- 保管場所にある別の run とは `AGAINST=<run>` で比べる。違う macOS メジャー・倍率の run との比較はツールが拒む。旧版にない機能のケースは `unavailable` で失敗に数えず、旧版側の撮影失敗・不安定は `error`・`unstable` になる。`REF` と `ONLY` を併用すると、参照 run は全件で作り、現在版の撮影だけを絞る。
- 参照 run を手でシンボリックリンクしない。

## UI 撮影を変えたとき

- `make snapshots-selfcheck` で独立した2巡と、同じ macOS・倍率の承認画像を比べる。巡間の `within tolerance`（`selfcheck.json` の `pixelStatus: "noise"`）は完全一致と区別し、画素数と外接矩形を報告する。キー状態・アクティブ状態は診断用。
- `unstable` や `readinessIssue` は承認前に調べる。タイムアウトは `run.json` の `timeouts`・`timeoutDetails` とケースフォルダーの `timeout-sample.txt` を読む。

## GUI がないとき

`make lint`、`make test-tools`、`make snapshots-verify` を実行し、実機で撮れていないことを報告する。
