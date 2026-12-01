---
name: project-surimono-snapshots-update
description: Updates Surimono's snapshot baseline after a reviewed, intended visual change or a macOS upgrade - captures the checkout, reports against the current baseline, approves the selected or all cases into the numeric baseline on master and the visual baseline ref, and publishes the ref in a separate explicit step. Use when asked to approve snapshot changes, re-baseline snapshots, or set up the baseline for a new macOS version or display scale. Not for only checking differences (use project-surimono-snapshots-check).
---

# Surimono のスナップショット基準の更新

任意の検査で、CI では走らせない。実行するのは、メンテナが指定したときか、エージェントの提案をメンテナが承認したときだけ。詳細と置き場所は [開発と検証](../../../docs/agent-guide/development.md#スナップショット見た目の回帰)。

## 手順

1. `make snapshots-update` を実行する。基準の ref を取得し、全ケースを撮影し、レポートを作り、承認と公開の手順を表示する。ここでは何も承認しない。
2. `report.html` と `report.json` を読み、変更の意図と合っているかをケースごとに確かめる。`error`・`unstable`・意図しない差があれば承認しない。
3. 承認する。
   - 基準と同じ macOS メジャー（別ビルド・マイナー版を含む）: 意図した差のケースだけ `make snapshots-approve ONLY="id id"`。
   - macOS のメジャー版を上げた後、新しい倍率、画像の基準がないとき、数値と画像の承認 ID が違うとき（終了コード 3・4）: `ONLY` なしで全ケースを撮り、全件を確かめてから `make snapshots-approve REBASELINE=1`。全ケースを一度に置き換える。違うメジャーの部分承認はツールが拒む。
   - 参照 run、撮影後に `cases.json` の定義が変わったケース、レポートの後に基準が変わった場合も承認は拒まれる。撮り直すかレポートを作り直す。
4. 承認は master の `Snapshots/baseline/<倍率>x/`（json・txt・`environment.json`・`meta.json`）と、手元の基準の ref `refs/snapshots/baseline` の `<macOS>/<倍率>x/` を同時に更新し、ref に親のないコミットを1つ作る。master 側の変更は原因の変更と同じコミットに含める（コミットは作業時の権限指示に従う）。
5. `STRICT=1 make snapshots-verify` で数値の基準と ref の meta.json（承認 ID を含む）が一致することを確かめる。
6. 公開は別の明示の手順。`make snapshots-publish` は置き換える ref・コミット・フォルダーごとの macOS と撮影元・容量・push のコマンドを表示するだけ。依頼者の許可を得てから `make snapshots-publish CONFIRM=1` で push する。承認から自動で push しない。
7. 承認の後に別の機械が公開していると、公開は拒まれる。`make snapshots-rebase` で手元で承認したフォルダーだけをリモートの最新に載せ直し、もう一度 `make snapshots-publish` で内容を確かめる。リモートが同じ macOS・倍率のフォルダーを変えていれば載せ直しも拒まれる。表示された `make snapshots-discard APPROVAL=…` で、拒否のときの承認だけを捨てる。`git update-ref -d` で直接消さない。捨てた承認で書き換えた数値も `git restore Snapshots/baseline/<倍率>x/` で戻してから（戻さないと承認 ID の照合で部分承認が拒まれる）、取得してレポートから承認し直す。

## 規則

- 基準の json・txt・`environment.json`・`meta.json` を手で編集しない。
- macOS の同一性はメジャー版で判断する。メジャー版を上げたら全件を一度に撮り直す。部分承認でメジャーを混ぜない。数値の基準は倍率ごとに1つの macOS メジャーしか持てない。
- 参照 run（`make snapshots-ref-run REF=<tag>`）は比較用で、基準にはしない。手でシンボリックリンクしない。
- 基準の ref が GitHub にまだないときは、最初の `REBASELINE=1` の承認で手元に作られる。`refs/snapshots/*` への push を GitHub が受け付けるかは最初の公開で確かめ、結果を報告する。
- 撮影したアプリ・一時ファイル・試した設定を残さない。実プリンターに送らない。
