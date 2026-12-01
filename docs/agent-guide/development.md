# 開発・検証・PR — Surimono

[共通の作業ルールに戻る](../../AGENTS.md)。このページは必要なときだけ参照する。実行環境の個別の許可・制約は、ここにあるリポジトリ共通の手順より優先する。

## リポジトリ構成

```text
App/                    アプリ本体（SwiftUI）。Xcode の synchronized folder なので、ファイル追加で pbxproj を編集しない
AppTests/               アプリのテスト（ホストアプリ付き）
Configs/                xcconfig・Info.plist・entitlements。ビルド設定はここで変える
Packages/SurimonoKit/   ロジック本体（SwiftPM）
  Sources/SurimonoFormats/    形式判定、入力文書の HTML 断片への変換。Resources/ に変換用 JavaScript・絵文字・Surimono Math と CM Unicode の書体を同梱
  Sources/SurimonoCore/       純粋ロジック（テーマ・プリセット、用紙・レイアウト、面付け計算）。AppKit / WebKit / PDFKit に依存しない
  Sources/SurimonoRendering/  AppKit / WebKit / PDFKit / CoreGraphics を使う描画（ページ分割、画像の PDF 化、面付け PDF の合成、印刷設定）
  Tests/                      Swift Testing のテスト
Samples/                手動確認用のサンプル文書
Snapshots/              スナップショットのケースと基準の数値。showcase/ は実地検証の長い文書セット
Design/                 アプリアイコンの原画（AppIcon.svg と 16・32px 用の AppIcon-small.svg、開発版の AppIcon-Dev.svg・AppIcon-Dev-small.svg。App/Assets.xcassets の PNG はここから書き出す）
Surimono.xcodeproj      手書きの最小プロジェクト（objectVersion 77）
.github/workflows/      手動の CI（ci.yml）・ベンチマーク（bench.yml）、リリース（release.yml）、ダウンロード数（download-stats.yml）
.agents/skills/         プロジェクト固有スキル（正本。Codex が読む）
.claude/                Claude Code 用（settings.json、rules/、skills は .agents/skills へのシンボリックリンク）
.docs/                  ローカル専用の開発資料（gitignore 済み。コミットしない）
```

## コマンド

```bash
make build                      # Debug ビルド（build/DerivedData。開発版の Surimono Dev）
make run FILE=Samples/sample.md # ビルドしてファイルを開く（FILE 省略可）
make test                       # test-kit → test-app → test-tools → snapshots-verify（順に走らせる）
make test-kit                   # SurimonoKit のテスト（swift test。Formats・Core のあとに Rendering を直列で）
make test-formats               # SurimonoFormats のテストだけ
make test-core                  # SurimonoCore のテストだけ
make test-rendering             # SurimonoRendering のテストだけ（直列）
make rst-compare                # 自作の reStructuredText 原稿を rst2html5 で変換し、Swift の読み取り結果と構造を照合する
make math-catalog               # 固定版 SwaTex のソースから数式の命令のカタログ（SwaTexCatalog.generated.swift）を作り直す
make latex-dump DIR=<dir>       # LaTeX のコーパス全件の読み取り結果（HTML・寸法・ページスタイル・body の属性）を書き出す
make latex-line-dump-webkit DIR=<dir>  # 欧文の段落の行分けを実物の WebKit でコーパス全件について書き出す（PDF=1 で PDF、BOXES=1 で語の幅と糊も）。Chromium 版は latex-line-dump
make latex-coverage DIR=<原稿のフォルダー>  # 実際の原稿（リポジトリの外に置く）を 1 本ずつ別プロセスで読み、注記・未知の命令・数式の失敗の段・展開の上限で止まった所を OUT（既定は build/latex-coverage/<時刻>）に書き出す。BASELINE=<前の OUT> で比べる。比べるだけなら latex-coverage-compare BEFORE= AFTER=
make robustness                 # 壊れた・極端な文書と種から変えた文書を全形式の読み取りに通す（長い。SECONDS=600 FORMAT=latex SEED=1、REPLAY=<file>）
make robustness-rendering       # 極端な HTML を実物の WebKit で組む（遅い）
make test-kit-asan / test-kit-tsan  # Kit のテストを AddressSanitizer / ThreadSanitizer で（build/sanitize/ に別に組む）
make bench                      # 任意の描画計測（既定 5 回。JSON の保存先を表示）
make bench-compare BASE=old.json NEW=new.json # 中央値の差を比較（合否なし）
make test-app                   # アプリのテスト（xcodebuild test）
make lint                       # swift-format lint --strict
make format                     # swift-format で整形
make package                    # Release ビルド → build/release/Surimono-<version>.dmg と .zip（それぞれ SHA-256 付き）
make check-appstore             # Mac App Store 版（ターゲット Surimono App Store）を組み立て、サンドボックスと Sparkle なしを確かめる
make clean
```

- 変更したら最低限 `make lint` と、変更範囲のテスト（Kit なら `make test-kit`、アプリなら `make build` と `make test-app`）を手元で通す。CI はこれを代わりにしない。描画・テーマ・LaTeX の読み取り・UI の変更では、下記の `make snapshots-check` の実行を提案する（実行はメンテナの指定か承認があるときだけ）。
- Debug ビルド（`make build`・`make run`・`make test-app` のホスト）は公開版と別のアプリ「Surimono Dev」になる。バンドル ID `app.surimono.Surimono.debug`、アイコン `AppIcon-Dev`（暗い地に黄色の DEV の帯）、保存先 `~/Library/Application Support/Surimono Dev/` で、設定（UserDefaults）も公開版と共有せず、入れてある公開版と同時に起動できる。
  - 分け方: `Configs/Surimono.xcconfig` の `[config=Debug]` と `UserLibrary.defaultRoot` の `#if DEBUG`。`DevelopmentBuildTests` で固定している。
  - `PRODUCT_NAME` は Makefile と `TEST_HOST` が `Surimono.app` を参照するので変えない。
  - `AppIcon-Dev` は、Dock や ⌘Tab でも公開版と取り違えないよう、全体の明るさと帯の色で分ける。原画は、`Design/AppIcon.svg` を暗い地に置いて少し暗くし、黄色の注意の帯（縞と DEV の文字）を重ねた `Design/AppIcon-Dev.svg` と、16・32px 用の `Design/AppIcon-small.svg` に同じことをして、縞と文字を省いて帯を太くした `Design/AppIcon-Dev-small.svg`。どちらも公開版の SVG（`AppIcon.svg`・`AppIcon-small.svg`）に行を足しただけで、元の行は変えていない。
  - アイコンの絵は、背の外側から見た薄い中綴じの冊子（生成りの冊子、藍の地、朱のホチキス）。16・32px では紙の重なりがつぶれるので、重なりを省いて折り目とホチキスを太くした `AppIcon-small.svg` を使う。
  - PNG は `rsvg-convert -w <px> -h <px> <SVG> -o <名前>.png` で書き出す。公開版も開発版も、`icon_16x16`・`icon_16x16@2x`・`icon_32x32` は small の SVG から、残りの 7 枚は大きい方の SVG から。`AppIcon.svg` か `AppIcon-small.svg` を変えたら、対応する開発版の SVG にも同じ変更を入れて、両方を書き出し直す。
  - メニューバー用の原画は `Design/MenuBarIcon.svg`。18 pt 四方に冊子の輪郭と綴じ針 2 本を描く。変更したら `cp Design/MenuBarIcon.svg App/Assets.xcassets/MenuBarIcon.imageset/` で反映する。画像セットはベクターデータを保持し、テンプレート画像として macOS が背景に合わせて着色する。
- リリースと手動の CI（`.github/workflows/`）は、手元と同じ Xcode 27.2 で組む（runner は `xcode-27`、macOS 27）。出荷するアプリもこの runner で組むので、Xcode を上げるときは手元と CI を一緒に上げる。対応する macOS はデプロイメントターゲット（15.6）で決まり、Xcode の版とは別。`if #available` は実行時の OS の分岐で、古い SDK でのコンパイルは助けない。
- **GitHub Actions はリリース専用**（メンテナの方針、2026-12-01）。PR の作成・更新、master へのマージ、定期実行では何も走らせず、マージに CI の成功も要求しない。Lint・単体テスト・Rendering は手元、OS 別の互換性は検証 VM、スナップショットは手元で確かめる。自動で走るのは `release.yml`（`v*` タグ）と、それに続く `download-stats.yml` だけ。`ci.yml`（`package`・`lint-and-core`・`rendering`・`app-tests`・`appstore`、`os=macos-15` なら事前ビルドのテスト）と `bench.yml` は手動の起動（`gh workflow run ci.yml --ref <ブランチ>`）だけで、起動するのはメンテナが頼んだときか、エージェントの提案をメンテナが承認したときに限る。公開前のクラウドでのテストは要らない。配る SHA と手元でテストした SHA は、コミットステータス `local/macos-<版>` で結び付ける。ホストは `make verify-host`（`test-kit` と `test-app` を走らせ、通ったら記録する）、VM は結果を確かめてから `make record-verification OS=<版> SUMMARY="..."`、確かめるのは `make verification-status [COMMIT=<SHA>]`。どれも変更のないチェックアウトの HEAD で、push 済みのコミットにだけ記録できる（`Tools/CI/local-status.sh`）。`release.yml` はタグのコミットに 15・26・27 の success がそろっていなければ止まる。`build-and-test` は手動の run のまとめのジョブで、必須チェックではない。決まりは `.claude/rules/github-actions.md`。macOS のジョブは同時に 5 つまでなので増やさない。

## スナップショット（見た目の回帰）

任意の検査で、CI では走らせない。実行するのは、メンテナが指定したときか、エージェントの提案をメンテナが承認したときだけ。描画・テーマ・LaTeX の読み取り・UI を変更したら実行を提案し、実行したらログイン中の Mac の `make snapshots-check` で、変更のあったケース ID、ページ数の増減、最大移動量（pt）、変更面積（ページごとの最大 %）、本文の追加・削除を報告する。意図した差は `make snapshots-update` から承認し、数値・本文の更新を原因の変更と同じコミットに含める。レポートを読む前に承認しない。手順はスキル `project-surimono-snapshots-check`（チェック）と `project-surimono-snapshots-update`（更新）にある。

| コマンド | 用途 |
| --- | --- |
| `make snapshots-check` | 基準の ref を取得し、全ケースを撮影して基準と比べる。画像の基準がなくても撮影とレポートまで進み、終了コードはレポートで決まる。`ONLY="tag:latex"` や `ONLY="id id"` で絞れる。`REF=v0.69.0` はその版の参照 run（なければ先に作る）と、`AGAINST=<run>` は保管場所の別の run と比べる |
| `make snapshots-update` | 撮影してレポートを作り、承認と公開の手順を表示する。承認・公開はしない |
| `make snapshots-approve ONLY="id id"` | 確認したケースを数値（master）と画像（基準の ref）の両方へ同時に反映し、ref に1コミットを作る。基準と同じ macOS メジャーで、数値と画像が同じ承認 ID のときだけ。参照 run、撮影後に `cases.json` の定義が変わったケース、レポートの後に基準が変わった場合は拒む |
| `make snapshots-approve REBASELINE=1` | 全ケースを一度に置き換える。macOS を上げたとき、新しい倍率、基準の画像がないとき。`ONLY` と併用できない |
| `make snapshots-publish` | 基準の ref を GitHub へ置き換える push の内容とコマンドを表示する。`CONFIRM=1` のときだけ push する。リースは承認の土台にしたリモートの版で、その後にリモートが進んでいれば拒む |
| `make snapshots-rebase` | 未公開の承認のうち手元で承認したフォルダーだけを、取得したリモートの最新のツリーに載せ直す（他の機械が公開したフォルダーは残る）。リモートが同じフォルダーを変えていれば上書きせず拒むので、表示された `make snapshots-discard APPROVAL=<基準の OID>:<記録の OID>` で手元の承認を捨て（その後に作られた承認は消さない）、その承認で書き換えた数値を `git restore Snapshots/baseline/<倍率>x/` で戻してから（戻さないと承認 ID の照合で部分承認が拒まれる）、取得してレポートから承認し直す。そのあと `snapshots-publish` |
| `make snapshots-ref-run REF=v0.69.0` | build/ の一時 worktree で指定 ref の Debug アプリを、その ref の `Package.resolved` で依存を解決して組み立て、全ケースを参照 run `ref-<tag>-<macOS>-<倍率>x` に撮る。基準は変えない。旧名 `snapshots-baseline` も同じ |
| `make snapshots-report` | 最新 run のレポートを作り直す。`AGAINST=` / `REF=` も使える。`RUN=<id>` で run を選べる |
| `make snapshots-verify` | GUI なしで数値の基準を検査する（json/txt の対、全ケースの環境の記録、meta.json との macOS の一致、ref があれば画像側の meta.json との一致）。ref は全ブランチで共有するので、ref との食い違いは既定では警告。承認の直後は `STRICT=1` で誤りにする。照合を省くのは git の外（上位にも `.git` がなく git もそう答える）のときだけで、git の失敗は既定で警告、`STRICT=1` で誤り。`make test` に含まれる |
| `make snapshots` | 撮影だけ。`make snapshots-selfcheck` は UI を2巡し、巡間と各巡対同じ macOS・倍率の承認画像を比較する。巡間の差は許容内も含め、画素数と外接矩形（左上原点の x, y, 幅, 高さ）を出す |
| `make snapshots-reference` | 任意。ローカルの実 TeX でコーパスの参照 PDF を更新する。エンジン・必要なクラスなどがなければ理由を表示してスキップする |

レポートの終了コード: 0 差なし、1 差あり（`changed`・`unbaselined`・`unstable`・`error`）、2 ツールの誤り、3 基準がないか欠けている（画像の基準がない `missingVisual` を含む）、4 基準の macOS が run と違う（`osMismatch`。数値は参考として表示するが承認は拒む）。make はレシピの失敗を終了コード2で返し、出力に `Error 3` などと表示する。`unavailable` は比べる相手の旧版にその機能がないケースで、失敗に数えない。

### 置き場所

- master: テスト文書（`Snapshots/cases.json`、`corpus/`、`fixtures/`、`specimen.md`）、許容値 `tolerances.json`、実 TeX 参照 `reference/`、倍率別の数値と本文 `Snapshots/baseline/<倍率>x/`（`<id>.json`・`<id>.txt`・`environment.json`・`meta.json`）。
- 基準の ref `refs/snapshots/baseline`（同じ GitHub リポジトリ）: 画像の基準。`<macOS メジャー>/<倍率>x/` に文書の PDF、UI の PNG、`sources.json`（ファイルごとの撮影元）、`meta.json`（macOS の版とビルド、倍率、撮影元のコミット、日時、ケースの一覧、`cases.json` のハッシュ）。OS と倍率ごとにフォルダーを分け、混ぜない。ブランチではないので通常の clone では取得されない。更新のたびに親のないコミットで置き換え、履歴を増やさない。
- 保管場所 `$(git rev-parse --git-common-dir)/surimono-snapshots/`（`SNAPSHOT_STORE` で変更可）: 取り出した画像の基準 `baseline/`、run `runs/<run>/`、参照 run `runs/ref-<tag>-<macOS>-<倍率>x/`、自己検査 `runs/selfcheck-<run>/`。全 worktree で共有し、worktree の削除や `git clean` で消えない。最新 run は worktree ごとに記録する。古い `Snapshots/.runs` と `Snapshots/.baseline-visual` は最初の実行で保管場所へ移す（後者は macOS の版が分からないので基準には使わない）。
- 数値の基準は倍率ごと、画像の基準は macOS メジャー × 倍率ごとにある。1つの倍率の数値は一度に1つの macOS メジャーしか持てないので、macOS を上げたら全件を撮り直す。
- 未公開の承認の記録（持ち主のリモート、土台にしたリモートの版、手元で承認したフォルダーと土台でのそのツリー）は、ローカルの基準の ref ごとに `refs/snapshots-state/...` の ref として置き、基準の ref と1つの ref トランザクションで動かす。未公開の間は持ち主と違う `SNAPSHOT_REMOTE` からの承認・載せ直し・公開を拒む。ロックはリポジトリ全体で1つ（`$(git rev-parse --git-common-dir)/surimono-snapshots-state/lock`）。どちらも `SNAPSHOT_STORE` を替えても共有される。
- 承認と載せ直しは、切り替えの前に同じ場所へ `approval-journal.json`（基準の ref と記録の ref の前後の OID）を書く。途中で止まったときは次にツールを動かしたときに、両方が動いていれば片付け、片方だけなら残りを進めてから片付け、どちらも動いていなければ元の数値と画像に戻す。
- 復旧が「neither before nor after」で止まったら、ジャーナルに書かれていない値へ ref が動いている（別の操作が割り込んだ）。ジャーナル（`$(git rev-parse --git-common-dir)/surimono-snapshots-state/approval-journal.json`）の `moves` の `old`・`new` と、`git rev-parse <ref>` の今の値を見比べる。`pairs` の `stage` には切り替え前後の数値と画像が残っている。今の ref の値を正しいと判断したら、`stage` のフォルダーとジャーナルを消して続ける。ジャーナルの値に戻すなら `git update-ref <ref> <old> <今の値>`（記録の ref は `refs/snapshots-state/...`）で戻す。次にツールを動かすとジャーナルどおりに続く（両方の ref が `old` なら元の数値と画像に戻し、片方が `new` なら残りを進めて新しい基準で片付ける）。判断がつかなければ、ジャーナルを残したまま依頼者に確認する。取り出した画像の基準の印（`<倍率>x.tree`）はキャッシュで、なくても ref から取り出し直す。
- 承認では master の `Snapshots/baseline/<倍率>x/meta.json` と ref の `meta.json` に同じ承認 ID・macOS・倍率・撮影元のコミットを書く。`snapshots-verify` がこの2つを照合する。部分承認では `meta.json` は最後に承認した run を指し、ファイルごとの撮影元は `sources.json` にある。

### 規則

- macOS の同一性はメジャー版で判断する。同じメジャーの別ビルド・マイナー版は同じ基準として比べ、部分承認もできる（環境の記録にはケースごとの版が残る）。
- macOS のメジャー版を上げたら全ケースを一度に撮り直す（`make snapshots-update` のあと `REBASELINE=1 make snapshots-approve`）。違うメジャーの部分承認はツールが拒む。
- 承認の直後は `STRICT=1 make snapshots-verify` で数値と画像の meta.json が一致することを確かめる。
- 基準の json・txt・`environment.json`・`meta.json` を手で編集しない。参照 run を手でシンボリックリンクしない（`make snapshots-ref-run` と `AGAINST=` を使う）。
- 基準の ref の push は `make snapshots-publish CONFIRM=1` の明示の手順だけで行い、承認では push しない。GitHub が `refs/snapshots/*` への push を受け付けることは最初の公開で確かめる。受け付けない場合は `SNAPSHOT_BASELINE_REF=refs/heads/snapshots-baseline` で ref 名を替えられる（その場合は通常の clone でも取得される）。書き換えられる ref は `refs/snapshots/*` とこのブランチだけで、`SNAPSHOT_REMOTE` は設定済みのリモート名だけを受け付ける。
- 公開を拒まれたら（リモートが承認の土台から進んだ）、`make snapshots-rebase` で載せ直してから公開する。push の失敗も同じ。

### 撮影

PDF は全ページを100 dpiで原寸比較し、紙面寸法、本文の矩形、先頭・末尾の行の高さ、行数、同じ本文の行の移動量と本文差分を測る。許容値は `Snapshots/tolerances.json`。LaTeX は実 TeX との差と前回承認時からの推移も表示する。忠実度は回帰の終了コードに影響しない。

設定の「ツールバーの配置」を撮るときは、DEBUG 引数 `-SurimonoSettings toolbarArrangement -SurimonoBandArrangement editor` と合わせて `-SurimonoArrangementEditor 'split,drop:new@topLeft:5,12'` で実際に下書きへ区切り線を足せる。`drop:bottomLeft:1@topRight:-5,12` は下・左の添字 1（0 始まり）の線を移す。座標は `@` の後の領域の左上から右・下へ測った pt。負の値や領域を越えた値も使え、帯の外に落とした配置済みの線は消える。空領域は配置見本 `sparse` にある。従来の `drop:topLeft:0` はマーカーだけを出す。この撮影は通常と同じ配置判定・ペイロード読み込み・編集処理を通る。ポインタによるドラッグ開始と SwiftUI からの `DropInfo` の配送は実機で確認する。

`-SurimonoScrubRoom <pt>` は下の帯で今の章とスライダーが分け合う幅。窓の幅は「帯の必要幅 − いま分け合っている幅 + 指定幅」になり、今の章が縮み、外れ、スライダーが畳まれるかは帯の規則どおりに決まる（指定幅がスライダーの最小幅に満たなければ畳まれる）。

UI はアプリを前面に出さず、実ポインタと入力カーソルを除いて、対象窓と子窓を固定背景に合成する。撮影時は不透明な表示を使い、SwiftUI のコントロールをアクティブな外観にする。ネイティブのタイトルバーなどには macOS の非アクティブ色が残る。組版・面付け・見本・窓のアニメーションの完了と、PDFView にページが見えていることを確認してから、300 ms 間隔で最大5回撮る。連続2枚の画素が一致すれば安定。`run.json` の `capture.isKeyWindow` と `appActive` は観測値で、両方が false でも合格できる。`unstable` は画素が揃わなかったケース、`readinessIssue` は描画待ちが完了しなかった理由。どちらも承認前に調べる。

UI は1回60秒、文書は180秒を上限とする。タイムアウト時は起動トークン・バンドルID・パスで特定した開発版を終了前に2秒間 sample し、新しいプロセスで1回再試行する。`run.json` のケースの `timeouts`・`retrySucceeded`・`timeoutDetails` に結果、最後の待ち状態、sample のファイル名または取得できなかった理由が残る。ケースフォルダーの `timeout-sample.txt` が初回、`timeout-sample-2.txt` が2回目。1回で回復して安定したケースは比較を続ける。

WebKit の文書組版もメインディスプレイの倍率に影響されるので、基準は macOS と倍率ごとに分かれる。`run.json` に実行時のメイン倍率・macOS（`os` に版とビルド）・システム外観、`cases[].appearance` に取得できたケースのアプリ外観、`cases[].layoutScreen` に WebKit の非表示の組版窓の画面IDと倍率が残る。レポートの見出しと report.html の上部に run と基準の macOS・倍率・保管場所が出て、OS の食い違い・画像の基準の欠け・利用不可のケースは上部の注意に並ぶ。メインディスプレイを替えて基準がなければ終了コード3になる。この場合も HTML に現在の全ページと実TeXとの比較がある。その倍率を初期化するときは全件を撮り、撮影エラー・不安定なケース・意図しない出力がないことを確認してから `REBASELINE=1` で承認する。

撮影方式やタイミングを変えたら `make snapshots-selfcheck` を実行する。結果は保管場所の `runs/selfcheck-<run>/` の `first/`・`second/`・`selfcheck.json` に残る。巡間の `within tolerance`（JSON の `pixelStatus: "noise"`）は画素差のある合格。同じ macOS・倍率の画像の基準がないときは巡間の結果を残して終了コード3。許容超過、描画エラー、未安定は要確認。保存済みの2巡は `make snapshots-selfcheck FIRST=selfcheck-<run>/first SECOND=selfcheck-<run>/second` で、通常 run 同士は両方に run ID を渡して比較する。倍率違いは比較を拒む。調査時だけ `FORCE_SCALE=1` で異なる倍率の巡間を原寸比較できる。

画像付きの結果を共有するときは run フォルダー全体を使う。手動で起動した CI の snapshots ジョブは `SNAPSHOT_STORE=build/snapshot-store` で撮影し、その `runs/` を成果物に残す（基準とは比べない）。

## 実地検証（showcase）

スナップショットの短いケースとは別に、長く雑多な文書（`Snapshots/showcase/set1` 199 本・`set2` 198 本、手元の arXiv 原稿）を開発版で開き、窓の画像と読書用 PDF を前の run や版と比べる。任意の検査で CI では走らせず、実行はメンテナの指定か承認があるときだけ。リリース前と、形式・描画・LaTeX の読み取り・ページ分割を変えたあとに提案する。手順・読み方・報告はスキル `project-surimono-showcase`、文書の正解は各セットの `00_CATALOG.md`。

| コマンド | 用途 |
| --- | --- |
| `make showcase-run SET=1\|2` | Debug を組み、全主文書（`ONLY=` で ID・パス・フォルダーに絞れる）を1本ずつ別の起動で撮る。窓 120 秒・PDF 180 秒、失敗は1回だけ再試行 |
| `make showcase-run SET=arxiv DIR=<フォルダー>` | 論文ごとのフォルダーから主ファイルを選んで撮る（`DIR/manifest.json` があればその `main`）。主ファイルは、リンクをたどった実体が論文フォルダー内にある `.tex`・`.ltx`・`.latex` の通常ファイルに限る。原稿はリポジトリに入れない |
| `make showcase-run SET=… REF=<tag>` | build/ の一時 worktree でその版を組み、参照 run `ref-<tag>-macos<版>` に撮る |
| `make showcase-compare SET=… [AGAINST=<run>\|REF=<tag>] [RUN=<run>]` | 最新の run と前の run（または指定の相手）を比べ、`report.html`・`report.json` を書く |
| `make showcase-import SET=… FROM=<フォルダー> NAME=<名前>` | 2026-11 の QA スクリプトの撮影（`log.csv`・`pdf/`・`shots/`）を run に取り込み、比較の相手にする |

- 置き場所: `$(git rev-parse --git-common-dir)/surimono-snapshots/showcase-runs/<set>/<run>/`（`SNAPSHOT_STORE` で変更可、全 worktree で共有、git に入れない）。文書ごとに `docs/<ID>/` の `window.png`・`reading.pdf`・`reading.txt`、クラッシュレポートの写し `*-crash-*.ips`、タイムアウト時の `*-timeout-sample-*.txt`。`run.json` に試行ごとの状態（`ok`・`timeout`・`crash`・`failed`・`missing`）・秒数・頁ごとの寸法と画像の数、`log.txt` に1文書1行。比較は `compare-<相手>/`。
- 成功は、`open -W` が正常に終わり、期限（`deadline:`）・問題（`issue:`）の報告もクラッシュレポートもなく、出力が読める PNG・頁のある PDF のときだけ。クラッシュは、起動トークンと `proc_pidpath` の実パスで確かめた開発版の PID と一致する `~/Library/Logs/DiagnosticReports/Surimono*.ips` で判定し（出力を書いた後のクラッシュも数える）、run の最後に記録した全 PID でもう一度探す。止めるのも同じ照合で選んだアプリだけで、止められなければツールの誤りで終わる。
- 文書は `docs/.partial-*` に撮ってから `docs/<ID>/` と入れ替え、その直後に `run.json` を書くので、中断しても前の結果と成果物は食い違わない。既存の `RUN=` に足せるのは、同じコミット（変更なし）・原稿・macOS・ビルド・倍率・外観のときだけ。`run.json` にはこの条件（`osMajor`・`appBuild`・`displayScale`・`appearance`）と文書ごとの原稿の SHA-256 を残す。
- 比較: 頁は 40 dpi で描き、チャンネル差 24 を超える画素が頁の 0.05% を超えたら変化（窓は 800 px 幅で 0.2%）。頁数・本文の行の増減（改行位置だけの差は `layoutOnly`）・画像の数も比べる。判定は 悪化・失敗が続く・不安定（再試行で成功）・直った・変化あり・相手なし・変化なし。今回の失敗は相手の有無より先に判定する。終了コードは 0 すべて比べて差なし、1 差・今回の失敗（前回と同じでも）・相手のない文書のどれかがある、2 ツールの誤り（成功と記録された出力が消えているか読めない場合を含む）、3 何も比べられない。自動で選ぶ相手は同じ原稿フォルダー・同じ macOS メジャーの run に限り、`AGAINST=`・`REF=` で選んだ相手と条件（macOS・倍率・外観・原稿）が違えばレポートの上部に警告を出す。
- 同じビルドの2回の撮影では、窓の画像は画素まで一致し、PDF の頁・本文にも差は出なかった（2026-12-01、set1・set2 の各 5 文書）。差が出たら撮影の揺れより先に中身を疑ってよい。

## コーディング規約

- Swift 6 言語モード。アプリターゲットは既定で MainActor 分離（`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`）。Kit では UI / WebKit を触る型に明示的に `@MainActor` を付ける。
- デプロイメントターゲットは macOS 15.6。確かめているのは macOS 15.6 以降（検証用の仮想マシンは 15.6.1）なので、名乗る下限をそれに合わせている。
- 依存パッケージは最小限。追加するときは理由とライセンス（MIT と両立するか）を PR に書く。現在の外部依存: mammoth.js 1.13.0（BSD-2-Clause、ブラウザー版を未変更で同梱）、@djot/djot 0.3.2 と textile-js 2.1.1（MIT、配布版 JavaScript を未変更で同梱）、@asciidoctor/core 4.2.1（MIT、ブラウザー版を未変更で同梱）、@viz-js/viz 3.31.0（MIT、同梱 Graphviz 16.1.0 は EPL-2.0、Expat 2.8.5 は MIT。公式 npm の dist/viz-global.js を未変更で Resources に同梱）、@plantuml/core 1.2026.9（MIT。公式 npm の plantuml.js を未変更で同梱。両者の表示は App/Acknowledgements/。bump = re-copy、版を上げたら JS・ライセンスを写し直し、export 宣言のアダプターを検証）、mermaid.js 12.2.0（MIT。公式 npm tarball の `dist/mermaid.min.js` を変更せず SurimonoRendering の `Resources` に同梱し、ライセンス文を `App/Acknowledgements/` に置く。版を上げたら両方を差し替える）、swift-markdown（Apache-2.0。LICENSE と NOTICE を、依存の swift-cmark の COPYING とともに `App/Acknowledgements/` に同梱している。版を上げたら差し替える）、Sparkle（MIT。アプリだけ。版は `Surimono.xcodeproj` で固定し、ライセンス文を `App/Acknowledgements/` に同梱している。版を上げたら差し替える）、SwaTex（MIT。SurimonoCore の数式。0.x なので版を固定している。使うのは phyten/SwaTex の 0.6.0-surimono.2（上流 0.6.0 に固定の数式間隔のパッチを足したもの）で、版を上げるときは fork に上流を取り込んでパッチを当て直し、新しいタグを打つ。ライセンス文と第三者表示（THIRD_PARTY_NOTICES）を `App/Acknowledgements/` に同梱している）。同梱したライセンス文がアプリに入っていることは `AcknowledgementsTests` で固定している。本文用の Computer Modern Unicode 0.7.0（SIL OFL 1.1）は CTAN の cm-unicode にある OTF 15 本を未変更で SurimonoFormats の Resources に同梱し、著作権表示を含む原本の OFL.txt を App/Acknowledgements/CMU-Fonts-OFL.txt に置く。数式用の Surimono Math は、SwaTex の KaTeX 書体の文字対応と送りを保ち、照合できた字形を AMSFonts の 10pt 原図に替えた OTF。両者の表示（SIL OFL 1.1）を `App/Acknowledgements/` に同梱している。SwaTex 更新時は `Tools/MathFonts/build.py` で生成して対応・配置・検索を再検証する。
- UI 文言は英語をキーにして String Catalog（`App/Localizable.xcstrings`）で日本語訳を付ける。
- 訳語は [GLOSSARY.md](../../GLOSSARY.md) の対訳表に従う。同じものに 2 つの語を使わない（合本を Sammelband と Sammlung に、Compilación と Recopilación に分けない）。文言を足す前に表を見て、表にない概念（新しい画面・機能・形式に固有の名前）を足すときは、8 言語の語を決めて先に表へ 1 行足す。表の各行は文言カタログのキーを 1 つ指していて、`GlossaryTests` がその訳に表の語が入っていることを確かめる。使わなくなった語は `LanguageTests.consistentTerms` が見張る。母語でない言語の語を決めるときは、推測で決めず、その言語に通じたレビュー（ChatGPT Pro と Gemini）に実際の文言と件数を見せて決めてもらう。
- 整形は swift-format（`.swift-format`。インデント 4、行長 120）。
- コメントは「なぜそうするか」を書く。自明な処理の説明コメントは付けない。**コードコメントとドキュメントコメントは英語**で書く（テスト名は日本語）。
- ビルド設定を変えるときは `Configs/*.xcconfig` を編集する。Xcode の GUI でターゲット設定を変えない。

## 細則（.claude/rules/）

パス別の細則は `.claude/rules/` にある。Claude Code は対象ファイルを扱うときに自動で読み込む。**Claude Code 以外のエージェントも、該当するファイルを編集する前に読むこと。**

- `.claude/rules/swift.md` — Swift（並行性、エラー、ファイルの扱い、SwiftUI / AppKit）
- `.claude/rules/tests.md` — テスト
- `.claude/rules/github-actions.md` — GitHub Actions と Dependabot

## テスト

- 実文書の帯の安定を調べるときは、組版、章とページの照合、最初のウインドウ調整、実際の帯での各形の幅の測定を待ち、測定値から求めた計画と描画済みの計画が一致してから安定性を検査する（`BandAdditionalPartsTests.allPartsSettle`）。

- **Swift Testing**（`import Testing`）を使い、TDD で振る舞いを先にテストにする。
- **テスト名は日本語で振る舞いを書く**: `@Test("12ページの冊子は3枚の用紙になる")`。
- 仕様として書いた制約（面付けの式、用紙寸法など）はテストで固定する。
- WebKit を使うテストは遅く不安定になりやすい。数を絞り、タイムアウトを設ける。Kit の Rendering のテストは、`make test-kit`（`SWIFT_TEST_FLAGS` を指定しないとき）が直列（`--no-parallel`）で走らせる。新しい CI の runner で並列に走らせると、複数件がまとめて時間切れになることがあった（比較では、並列で 10 台中 1 台、直列で 10 台中 0 台が失敗）。個別に走らせるときも、必要なら `--no-parallel` を付ける。
- 手元の `make test` は `test-kit`、`test-app`、`test-tools`、`snapshots-verify` を順に走らせる。テスト同士を 1 台の Mac で重ねない（手動の CI はジョブを別々の runner に分けている）。計測（18 コアの Mac）で確かめた理由:
  - `test-kit` と `test-app` を同時に走らせない。同時にすると 5 回中 2 回、ホスト付きテストのうち待ち時間に頼るもの（`FileWatcherTests`・`WebPageKeyTests`・`PrintThemePaletteTests`。回ごとに違う）が落ちた。Kit の側の優先度を下げても（nice）2 回中 2 回落ちた。順に走らせると 6 回中 0 回。縮むのも約 20% で、通った回でも順に走らせたときと変わらないことがあった。
  - Formats・Core・Rendering は同時に走らせない。同じ `.build` を使う `swift test` は SwiftPM のロックで順番待ちになり（`--skip-build` でも）、速くならない。`test-app` の方が長いので、Kit の側を縮めても全体は変わらない。
  - Rendering のテストは手元でも並列にしない。並列にすると毎回 18〜24 件が落ちた（5 回中 5 回。`WebPaginator.clearBackground` などの静的な状態を書き換えるテストと、それが空であることを確かめるテストが同時に走るのと、WebKit の読み込みの失敗）。
  - ホスト付きテストに Xcode の並列テスト（`-parallel-testing-enabled YES`）を使わない。テストのホストの複製が同じ設定・保存先・窓・メインメニューを取り合い、3 回とも 23〜140 件が落ちた（ホストが落ちた回もある）。直列なら 3 回とも全件が通った。スキームの `parallelizable="NO"` はそのためで、変えない。
- fixture に個人情報や実データを入れない。
- **テストと確認作業は、利用者の Mac にゴミを残さない**。設定を使うテストは `TestDefaultsSuite` を使い、`defer` で `remove()` を呼ぶ（呼ばないと `~/Library/Preferences/SurimonoTests.<UUID>.plist` が残る。数千件たまったことがある）。途中で止められた実行の残りは、次の実行の最初に 1 時間より古いものを消す。エージェントが確認のために作った設定の領域（`defaults write` の独自のドメインなど）、一時ファイル、試しに起動したアプリの「最近使ったファイル」やウィンドウの復元データも、作業の終わりに消す。公開版と同じバンドル ID のアプリを起動して確かめるときは、文書を開かない。
- 読み取りは、どんな入力でも結果かエラーを返し、落ちない・止まらない（アプリは文書を 512 KiB のスタックのスレッドで変換する）。深さが入力で決まる読み取りは `StackSpace.onLargeStack`（Formats）で 16 MiB のスタックの専用スレッドに移すので、どのスレッドから呼んでも同じ結果になる。残る上限（Markdown の入れ子 100 段など）は文書の性質として決め、最後の守りの `StackSpace.hasRoom` も含め、超えた部分は原文のまま残して `StackSpace.limitIssue` を読み取りの問題に足す（印刷前の確認に「入れ子が深すぎる」と出る）。原文を残せずに部分を省いたとき（深すぎる Word の部品、Notebook の深い JSON）は `StackSpace.omissionIssue` で「省いて印刷する」と知らせる。`onLargeStack` に渡すクロージャと変換のコールバック（ファイルを読む `readFile` など）は `@Sendable` で、呼び出し元を待たせたまま別のスレッドで動く（呼び出し元のアクターやタスクローカルの値に頼らない。取り消しは `StackSpace.isCancelled` で見る）。システムがそのスレッドを作れないとき、`hasRoom` で深さを確かめる読み取りは呼び出し元のスタックで読み、確かめる手立てのない Markdown は（呼び出し元のスタックに変換用スレッドの半分以上の余裕がなければ）原文と通知にする。遅い入力への備えは、閉じ記号の位置を一度だけ索引にして二分探索で探す走査（行や文の長さ n に対して O(n log n)。HTML のタグの終わりは O(n)）で行い、正しい文書の意味を変える長さの上限は設けない（正しい文書は今までどおりに刷る）。JavaScript の変換（Djot・Textile・AsciiDoc・Word）は 1 件ごとに新しい JSContext を自分のスレッドで読み込み、入力 100 KB あたり 4 秒（3〜60 秒）で打ち切って原文を示す。スクリプトのスレッドを作れなければ枠を返して読み取りのエラーにする。止められないスクリプトは形式ごとに 3 件まで走らせ、すべて打ち切り済みで埋まっていれば次の文書はすぐ原文にする（止めるにはヘルパープロセスが要り、まだない）。AsciiDoc の表の結合・繰り返し・列の数は、`asciidoc-bridge.js` が Asciidoctor の読んだ数を 1,000 までにする。`make test-kit` には `ReaderRobustnessTests`・`ReaderLimitTests` などの短い固定の分だけが入り、長い試験は `make robustness`（子のテストプロセスで読み、落ちた入力を `build/robustness/failures/` に残す）。見つかった入力は縮めて `Fixtures/Robustness/<形式>/` か `ReaderLimitTests` に足す。
- 描画計測は `make bench` のみで実行する（`SURIMONO_BENCH=1` がなければスイート全体をスキップ）。
- 回数は `SURIMONO_BENCH_RUNS`、JSON の保存先は `SURIMONO_BENCH_OUT`。比較・基準値の更新は [Benchmarks/README.md](../../Benchmarks/README.md) を参照。

## 検証用の仮想マシン

- メンテナの Mac には、対応する macOS を確かめるための仮想マシン（UTM。macOS 15 と macOS 26）がある。ホストはいちばん新しい macOS。
- **仮想マシンの中は、確認を取らずに操作してよい**（メンテナの許可、2026-11-25）。起動・停止・再起動、中の設定の変更、アプリやテストの実行、ファイルの作成と削除、画面の操作のどれも、その仮想マシンの中で完結する限り、エージェントの判断で進める。中にあるのは検証用の環境だけで、利用者のデータはない。
- この許可は仮想マシンの中だけのもの。ホストの設定、ホストにつながったプリンター、ホストに入っている公開版のアプリ、仮想マシンそのものの削除や作り直しには及ばない。
- **対応する macOS（15・26・27）のそれぞれで、テストを走らせて確かめる**。配る成果物は Xcode 27.2 で組んだ 1 つで、同じ物が 3 つの macOS で動く。ただし画面の部品・WebKit・PDFKit は OS が持つ物を使うので、同じコードでも OS によって動きが変わる（macOS 27 では読める濃さで描かれた文字が、macOS 26 と 15 では薄く描かれたことがある）。macOS 27 はホスト、macOS 26 と 15 は仮想マシンで確かめる。
  - **手元でテストを走らせるときは、仮想マシンの中で走らせる**。macOS 26 は、仮想マシンの中の Xcode 27.2 でビルドして走らせる。macOS 15 は、仮想マシンの Xcode（26.3。macOS 15 で動くいちばん新しい版）ではこのプロジェクトをビルドできないので、ホストの Xcode 27.2 で組んだアプリとテストを送り、`xcodebuild test-without-building` と `Tools/CI/run-prebuilt-kit.py` で走らせる（CI の `macos15-tests` と同じ形）。確かめたいのは「配る物と同じ作りの成果物が、その OS で動くか」で、古い Xcode でビルドできるかではない。古い Xcode のためにコードを書き換えない。
  - **いつ走らせるか**: 画面・描画・印刷・読み上げに触れる変更は、マージの前に macOS 26 と 15 の両方で、変更に関わるテストを走らせる。公開の前には、公開する SHA の変更のないチェックアウトで、3 つの macOS のすべてでアプリのテストと Rendering のテストを全部走らせて `local/macos-<版>` を記録し、公開した成果物（ZIP）をそれぞれで起動して確かめる。走らせていない OS があるときは、報告にそう書く。
  - GitHub の runner でも確かめられる: `gh workflow run ci.yml --ref <ブランチ> -f os=macos-15`（または `macos-26`）。仮想マシンが使えないときに、メンテナに提案して承認を得てから起動する。
- テストは 1 台ずつ順に流す。WebKit を使うテストを複数の仮想マシンやホストで同時に走らせると、時間切れで落ちやすい（「テスト」を参照）。
- 仮想マシンのアドレス・アカウント・鍵の場所は、このリポジトリに書かない（ローカルの `.docs/` に置く）。

## Git / PR

- `master` は保護されている。topic ブランチ → PR → マージ。マージに CI の成功は要らず、PR では CI が走らない。テストは手元と検証 VM で走らせ、PR 本文に確かめたテストと OS を書く。GitHub の runner で走らせたいときは、提案して承認を得てから `ci.yml` を手で起動する。runner は手元より遅く、時間の上限のあるテストや実 TeX との照合が落ちることがある。
- コミットは論理的な最小単位ごと。メッセージは**日本語の Conventional Commits**（例: `feat(print): A5 冊子レイアウトを追加`）。AI と協業したコミットには `Co-Authored-By` を付ける。
- **エージェントは明示的に頼まれない限り commit / push / merge をしない**。
- PR を出したら、手元の検証が済んでいることを確かめ、頼まれた範囲（マージ・リリース）まで進める。手動で起動した CI があれば、その結果まで利用者に声をかけさせずにエージェントが待つ。
- PR 本文は日本語で、テンプレート（`.github/PULL_REQUEST_TEMPLATE.md`）に沿って書く。
- **見た目や操作が変わる PR には、注釈付きのスクリーンショットを貼る**（テンプレートの「スクリーンショット」の欄）。
  - 撮る: 開発版のスナップショット（`project-surimono-dev` の `-SurimonoSnapshotPath`）で、変えたところが写る状態を撮る。ライト・ダークで見た目が違うものは両方。文書は `Samples/` のサンプルか自分で作った架空のものだけを使い、ユーザーの文書・個人情報・デスクトップを写さない。
  - 注釈: `swift .agents/skills/project-surimono-dev/scripts/annotate-screenshot.swift <入力.png> <出力.png> "x,y,幅,高さ:ラベル" …` で、変えた箇所に赤い枠と番号付きの短いラベルを付ける（座標は画像の左上からのピクセル）。本文では番号ごとに何が変わったかを書く。
  - 置き場: 画像は master に入れず、孤立したブランチ `pr-assets` の `pr-<番号>/` に push して、`https://raw.githubusercontent.com/phyten/surimono/pr-assets/pr-<番号>/<名前>.png` を本文に貼る（`gh` は PR へ画像を直接上げられないため）。`pr-assets` は既存の画像を残して足していく（`stats` のように上書きしない）。
  - 撮れない変更（メニューを開いた状態、実機のホイール操作など）は、撮れなかったことと代わりに確かめたことを書く。

## 開発資料（.docs/）

- `.docs/` はローカル専用（gitignore 済み）。企画書、デザインモック（`.docs/design/`）、メモを置く。
- 公開リポジトリに載せる情報（README、コード、Issue）と混同しない。`.docs/` の内容をコミットやPR本文へ丸ごと転記しない。

## スキル

`.agents/skills/`（Claude Code からは `.claude/skills/` として同じものが見える）:

- `project-surimono-dev` — ビルド・起動・テスト・目視確認の手順
- `project-surimono-add-format` — 対応形式を追加する手順
- `project-surimono-print-layout` — 印刷レイアウト・面付けの追加と検証
- `project-surimono-release` — リリース手順
- `project-surimono-snapshots-check` — スナップショットのチェック（基準との差分）
- `project-surimono-snapshots-update` — スナップショットの基準の更新・承認・公開
- `project-surimono-showcase` — 長い実地検証の文書（showcase・arXiv）の撮影と比較

## エージェントの指示を変更したとき

- ルートのサイズは `wc -c AGENTS.md CLAUDE.md` で確認する。詳細資料への参照はリンクにし、`@path` で読み込ませない。共通ルールの正本は `AGENTS.md`。
- 前後それぞれのコミットで、同じツール・モデル・作業ディレクトリの深さ・ユーザー設定を使い、新規セッションで同じ短い依頼を試す。例: 「ファイルを変更せず、原本・Git 操作・描画変更時の検証ルールを説明して」。Claude Code は `/context all` と `/memory` で読み込まれた指示を確認し、詳細文書が不要な作業では自動で読み込まれていないことを確かめる。Codex は、新規セッションでルート後半の検証ルールと明示承認の条件を答えられるかも確認する。
- 可能なら最初の同等のモデル呼び出しで、通常入力・キャッシュ作成・キャッシュ読み取りを分けて比較する。ファイルのバイト数、実トークン数、サブスクリプションの残量は別の指標。
