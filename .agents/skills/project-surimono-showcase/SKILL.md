---
name: project-surimono-showcase
description: Captures Surimono's long real-world-style showcase documents (Snapshots/showcase set 1 and 2, or arXiv sources passed by folder) with a Debug build and compares the window images and reading PDFs with a previous run or release, surfacing crashes, timeouts, page, text and image changes. Use before a release or after changing formats, rendering, LaTeX reading or pagination, when the maintainer asks for it or approves the proposal. On demand only, never in CI. Not for the short snapshot cases (use project-surimono-snapshots-check).
---

# Surimono の実地検証（showcase）

スナップショットの短いケースでは拾えない、長く雑多な文書での崩れ・欠落・クラッシュ・停止を見る。任意の検査で CI では走らせない。前のリリースとの比較やフォーマット・描画・LaTeX の読み取り・ページ分割を変えたあとに実行を**提案**し、走らせるのはメンテナが指定したときか承認したときだけ。文書と正解の置き場所は [Snapshots/showcase/README.md](../../../Snapshots/showcase/README.md)、詳細は [開発と検証](../../../docs/agent-guide/development.md#実地検証showcase)。

## 撮る

- ログイン中の Mac のリポジトリルートで `make showcase-run SET=1`（199 本）、`SET=2`（198 本）。1 本あたり窓とPDFで数秒、全件で 30 分前後。調査中は `ONLY="SM-001 03_LaTeX/Japanese"` のように ID・パス・フォルダーで絞る。
- arXiv は `make showcase-run SET=arxiv DIR=<論文ごとのフォルダーを並べたフォルダー>`。`DIR/manifest.json` があればその `main`、なければ `\documentclass` と `\begin{document}` のあるファイルを選ぶ。原稿はリポジトリに入れず、開発版で開くだけで、中のものを実行しない。
- 前の版は `REF=v0.70.0` を足す。build/ の一時 worktree でその版の Debug アプリを組み、同じ文書を参照 run `ref-<tag>-macos<版>` に撮る（`ONLY` で絞れば、その分を足していく）。
- 開発版は一度に1つ。同じビルドが起動していれば止まる。印刷はしない（`-SurimonoHidePrinters`）。各起動は使い捨ての HOME で行い、終わったら消す。
- 撮影中は Mac に別の重い作業をさせない。負荷がコア数を超えている間は最長 10 分待つ。

## 比べる

1. `make showcase-compare SET=1` は最新の run とその前の run を比べる。`AGAINST=<run>`、`REF=<tag>`（参照 run）、`RUN=<run>` で相手と対象を選ぶ。`make showcase-import SET=1 FROM=<2026-11 の撮影フォルダー> NAME=<名前>` で古い撮影も相手にできる。`ONLY=` で一部だけ撮ったあとは、自動の相手に含まれない文書が「相手なし」になるので、同じ文書を撮った run を `AGAINST=` で選ぶ。
2. 終了コード: 0 すべて比べて差なし、1 差・今回の失敗（前回と同じでも、相手のない文書でも）・相手のない文書がある、2 ツールの誤り（記録と合わない出力を含む）、3 何も比べられない。make の表示は `Error N`。上部の「条件の違い」（macOS・倍率・外観・原稿）があれば、差がアプリの変化とは限らないと報告に書く。
3. `report.html`（run フォルダーの `compare-<相手>/`）を開く。上部の赤枠がクラッシュとタイムアウト。続いて 悪化 → 失敗が続く → 再試行で成功（不安定）→ 直った → 変化あり → 相手なし の順に、文書ごとの前・後・差の頁画像（40 dpi、先頭 8 頁）、窓の画像、本文の増減行、画像の数、時間が並ぶ。
4. 変化のあった文書は、その文書のカタログの「確認すること」・期待値と照らし、意図した変化か崩れかを決める。頁画像だけで判断できなければ、run の `docs/<ID>/reading.pdf` と `window.png` を全頁見る。改行位置だけの本文差（`layoutOnly`）は組版の変化で、本文の欠落ではない。
5. クラッシュは `docs/<ID>/*-crash-*.ips`、タイムアウトは `*-timeout-sample-*.txt` と `run.json` の `detail`（最後の待ち状態）を読み、原因の当たりを付ける。

## 報告

- 比べた2つの run（commit・版・macOS）、件数の内訳、終了コード。
- クラッシュ・タイムアウト・不安定の文書 ID と、例外の種類・待ち状態。
- 変化した文書ごとに、ID・パス・頁数の前後・変わった頁・本文の増減と、カタログに照らした判断（意図どおり／崩れ／要確認）。
- 撮っていない文書（`ONLY`）と、見ていない頁があれば明記する。run のファイル（文書の PDF・画像）は公開の場に貼らない。arXiv の原稿と出力は特に貼らない。
