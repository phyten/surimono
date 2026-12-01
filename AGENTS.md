# AGENTS.md — Surimono

Codex・Claude Code 共通の作業ルール。Surimono は文書を開き、読み、そのまま刷る macOS ビューア。印刷が主役。人間向けの入口は [CONTRIBUTING.md](CONTRIBUTING.md)。

## 先に守ること

- **開いた原本は変更しない。** 保存・上書き・隣へのファイル生成はしない。明示された書き出しと原本の編集は別。
- **オフラインで完結させる。** ネットワークは、利用者が「URL から開く…」で指定したページの HTTPS 読み込み、文書自身が参照するリソースの読み込み、アップデート確認に限る。テレメトリを入れない。文書のローカル資源へのアクセス制約も弱めない。
- **開く → 印刷の2手を保つ。** 刷り台（UI は「印刷画面」）に着くまでが2手。もう一度 ⌘P で送る。迷ったら操作を減らす。
- **明示の依頼なしに commit / push / merge / リリースしない。** 作業は topic ブランチ。マージに CI の成功は要らない（検証は手元で担保する）。承認と操作の権限はこの文書だけで広げない。
- **ホスト、接続プリンター、インストール済み公開版を無断で変更しない。** 検証 VM 内で完結する通常の操作はメンテナの許可範囲（起動・停止、テスト等）。ホスト側の設定、プリンター、公開版、VM 自体の削除・作り直しには及ばない。実文書、個人情報、VM の接続先や鍵、ローカル専用の `.docs/` の資料はコミット・PR本文・画像に載せない。

## 実装の入口

- `App/` は SwiftUI / AppKit のアプリ。Xcode の同期フォルダなのでファイル追加だけで `pbxproj` を編集しない。ビルド設定は `Configs/*.xcconfig`。Quick Look や配布経路も変更範囲に応じて調べる。
- `Packages/SurimonoKit/` は SwiftPM。**Formats** は形式判定と変換、**Core** は用紙・スタイル・面付け等の純粋ロジック（AppKit / WebKit / PDFKit に依存しない）、**Rendering** は WebKit / PDFKit 等で描画・ページ分割・合成を担当する。
- Swift 6。App の既定分離は MainActor、Kit で AppKit / WebKit の UI を扱う型は明示する。整形は `swift-format`。コード・ドキュメントコメントは英語、テスト名は日本語で振る舞いを書く。UI 文言は英語キーと String Catalog、日本語の用語は [GLOSSARY.md](GLOSSARY.md)。依存追加は最小限、理由とライセンスを PR で示す。
- 読み取りは、壊れた入力でも結果かエラーを返し、落ちない・止まらないようにする。形式や描画の前提を変えるときは該当の参照文書と既存テストを先に読む。
- `.gitignore` のエージェント用ファイルの除外打ち消しを消さない。新しい機能の詳細はルートに積まず、関連するテスト・参照文書・スキルに置く。

## 検証と PR

- コード変更は `make lint` と対象のテスト。Kit は `make test-kit`、App は `make build` と `make test-app` が基本。Swift Testing を使い、変更する振る舞いを先にテストで固定する。実データを fixture に入れない。`TestDefaultsSuite` を使ったら片付け、自分が起動したアプリ・試した文書の設定・履歴・一時ファイルを残さない。公開版と同じバンドル ID の検証では文書を開かない。
- **検証は手元で担保し、GitHub Actions はリリース専用。** PR・push・master へのマージ・定期では何も走らせない。CI（`ci.yml`）やベンチマーク（`bench.yml`）を手で起動するのは、メンテナが頼んだときか、エージェントの提案をメンテナが承認したときだけ。普段の lint・テスト・VM の検証は省略しない。公開するコミットには、手元で全テストを通した OS ごとにコミットステータス `local/macos-<版>` を記録する（`make verify-host`・`make record-verification`。15・26・27 がそろわないとリリースは止まる）。
- **手元のテストは検証 VM で直列に実行。** Kit と App、各 VM、Rendering のテストを重ねない。macOS 15.6 以降が対応範囲。画面・描画・印刷・読み上げを変えたらマージ前に macOS 26 と 15 の関連テスト、公開前に 15・26・27 の App / Rendering 全テスト、公開 ZIP の起動確認を行う。macOS 27 はホスト、macOS 15 は事前ビルド成果物で検証する。未実施のテスト・OS は報告に明記する。
- **スナップショットは任意。** メンテナが指定したときか、エージェントの提案をメンテナが承認したときだけ、[チェック](.agents/skills/project-surimono-snapshots-check/SKILL.md)に従いログイン中の Mac で `make snapshots-check` を実行する。描画・テーマ・LaTeX 読み取り・UI を変えたら実行を提案する。数値・本文・画像を読み、意図した差だけ[更新](.agents/skills/project-surimono-snapshots-update/SKILL.md)の手順で承認する。UI はライト・ダークの両方を目視し、見た目や操作が変わる PR には架空文書で撮った注釈付き画像を添える。
- 形式・描画・ページ分割を変えたときとリリース前は、長い文書の[実地検証](.agents/skills/project-surimono-showcase/SKILL.md)も提案する（実行は承認後）。
- コミットは日本語の Conventional Commits。AI と協業した場合は `Co-Authored-By` を付ける。PR は日本語で[テンプレート](.github/PULL_REQUEST_TEMPLATE.md)を使い、手元で確かめたテストと OS を書く。マージ・公開は別の依頼がある場合だけ。

## 作業に応じて読む

下のリンクは自動読み込み用ではない。関係する節と既存のテストに絞って読む。たとえば文言だけの修正で印刷エンジンの資料は読まない。

| 作業 | 先に読む |
| --- | --- |
| ビルド・テスト・VM・CI / PR | [開発と検証](docs/agent-guide/development.md)、[開発スキル](.agents/skills/project-surimono-dev/SKILL.md) |
| Swift・テスト・Actions の編集 | [Swiftの細則](.claude/rules/swift.md)、[テストの細則](.claude/rules/tests.md)、[Actionsの細則](.claude/rules/github-actions.md)のうち対象だけ |
| ファイルを開く・合本・メニュー・設定・表示 | [ビューア](docs/agent-guide/viewer.md) |
| 印刷画面・仕上げ・用紙・面付け | [印刷画面](docs/agent-guide/printing.md)、[印刷レイアウトスキル](.agents/skills/project-surimono-print-layout/SKILL.md) |
| 変換・ページ分割・縦組み・LaTeX・PDF | [描画パイプライン](docs/agent-guide/rendering.md)。形式追加は[形式追加スキル](.agents/skills/project-surimono-add-format/SKILL.md) |
| TikZ / pgfplots / Graphviz / PlantUML | [図の描画](docs/agent-guide/diagrams.md)。組版とページ割りに触れる場合は描画パイプラインも参照 |
| Sparkle・署名・Mac App Store | [配布](docs/agent-guide/distribution.md)、[リリーススキル](.agents/skills/project-surimono-release/SKILL.md) |
| OS・WebKit・SwiftUI・テスト環境固有の既知の落とし穴 | [ハマりどころ](docs/agent-guide/pitfalls.md) |

ルートに追加するのは「ほぼすべての作業で先に守るルール」か「どこを見るか」のみ。常時読む共通ルールは 12 KiB 以下を目安にする。変更後の確認は[指示の検証手順](docs/agent-guide/development.md#エージェントの指示を変更したとき)を参照。
