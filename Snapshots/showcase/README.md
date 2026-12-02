# 実地検証の文書セット（showcase）

スナップショットの短いケースとは別に、実際の原稿に近い長い文書をまとめて開き、窓と読書用 PDF を前回と比べるための入力です。どちらのセットも Surimono の検証のために新しく書いた架空の文書で、組織・人物・数値はすべて架空です。

| フォルダー | 主文書 | 内容 | 何が正しいか |
| --- | ---: | --- | --- |
| `set1/` | 199 本 | 2026-11-28 の第1弾。Markdown・Org の長文、LaTeX の学会・会議・和文・縦組み・書籍・スライド、その他のマークアップ、図、ノートブック、Word・PDF、データ・文字コード・ソース、HTML・画像 | `00_CATALOG.md`（各文書の「確認すること」）、`00_COVERAGE.md`、`00_RESULTS.md` |
| `set2/` | 198 本 | 第2弾。ページ境界、子文書と相対参照、意図した欠落参照、文字コード、拡張子なしのファイル、画像の束など境界条件を主に見る | `00_CATALOG.md`（各文書の期待値）、`00_VALIDATION.md`、`assets/validation/expected.json` |

- 主文書の一覧は各セットの `00_manifest.csv`（1列目が ID、2列目がセット内のパス）。それ以外のファイルは本文から参照する画像・文献・子原稿で、相対パスで参照されるのでフォルダーごと保つ。
- 文書は原本として扱い、直さない。改行コードや Shift_JIS・UTF-16 などの文字コードも試験の一部なので、`.gitattributes` で git の変換を止めている。`set2/00_checksums.sha256` は `shasum -a 256 -c` で照合できる。
- 第三者の素材: PDF に埋め込まれた書体 Noto Sans CJK JP（SIL Open Font License 1.1）と、Word ファイルの元になった python-docx（MIT）の既定の雛形。著作権表示と許諾の本文は [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。そのほかの本文・図・画像はこのセットのために作ったもの。
- arXiv の論文は著作権と容量のためリポジトリに入れない。手元のフォルダーを `DIR=` で渡す。

撮影と比較の手順は [開発と検証](../../docs/agent-guide/development.md) と、スキル `project-surimono-showcase` にある。

## PDF の同じ箇所を見比べる

リポジトリのルートで実行すると、左に修正前、右に修正後を並べた注釈付き PNG を作る。

```sh
swift run --package-path Tools/Showcase surimono-showcase crop \
  --before before.pdf --after after.pdf --page 1 --rect 34,34,84,36 \
  --scale 6 --out comparison.png
```

ページは1始まり。`--rect` は回転を反映した表示ページ（CropBox）の左上を原点とする `x,y,幅,高さ`（PDF ポイント）で、両方のページに収まる範囲を指定する。`--scale 6` は `--dpi 432` と同じ。出力先には新しい `.png` パスを指定する。
