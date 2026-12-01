---
paths:
  - "Packages/SurimonoKit/Sources/SurimonoCore/Resources/*.css"
  - "Packages/SurimonoKit/Sources/SurimonoFormats/**"
  - "Packages/SurimonoKit/Sources/SurimonoRendering/**"
  - "App/**/*.swift"
---

# 見た目の回帰

スナップショットは任意の検査で、CI では走らせない。実行するのは、メンテナが指定したときか、エージェントの提案をメンテナが承認したときだけ。描画・スタイル・LaTeX の読み取り・UI を変更したら `make snapshots-check` の実行を提案する。report.html の該当ページと report.json を読み、ケース ID と差の大きさ、終了コード（0 差なし、1 差あり、2 ツールの誤り、3 基準の欠け、4 基準の macOS 違い）を報告する。意図した差だけを `make snapshots-update` のあと `make snapshots-approve ONLY="id id"` で承認し、master の数値・本文を原因の変更と同じコミットに含める。確認前に承認しない。手順は [docs/agent-guide/development.md の「スナップショット（見た目の回帰）」](../../docs/agent-guide/development.md#スナップショット見た目の回帰) と、スキル project-surimono-snapshots-check・project-surimono-snapshots-update を参照する。

- macOS の同一性はメジャー版で判断する。メジャー版を上げたら全ケースを一度に撮り直す（`REBASELINE=1`）。違うメジャーの部分承認はしない。承認の直後は `STRICT=1 make snapshots-verify`。
- 基準の json・txt・`environment.json`・`meta.json` を手で編集しない。参照 run を手でシンボリックリンクしない（`make snapshots-ref-run REF=<tag>` と `AGAINST=` を使う）。
- 画像の基準の ref（`refs/snapshots/baseline`）の push は `make snapshots-publish CONFIRM=1` の明示の手順だけ。承認から push しない。リモートが進んで拒まれたら `make snapshots-rebase` で載せ直す。

UI 撮影を変更したら `make snapshots-selfcheck` で独立した2巡と同じ macOS・倍率の承認画像をレポートと同じ許容値で比較する。`within tolerance` も完全一致と区別し、変更画素数と外接矩形を報告する。キー状態・アプリのアクティブ状態は診断用。`unstable` や描画待ちの失敗は承認せず、ケースID・変更画素数・外接矩形または待ちの理由を報告する。タイムアウトは `run.json` の `timeoutDetails` とケースフォルダーの sample を確認する。
