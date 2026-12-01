# 文書カタログ

主文書 198 本。形式別の原稿、特徴、具体的な確認項目を記載する。作成日：2026-11-28。

**ページ数の読み方**：PDFのページ数は実測。DOCXはLibreOfficeでの参考組版。画像束は1画像1ページとした枚数。その他はA4相当の目安であり、Surimonoで測定したページ数ではない。クラスやHTMLが指定した用紙、書体、余白、段組み、表示モードにより変わる。

「正しい状態」は原稿の内容・参照順・件数・終端を中心に記述する。特定ページへの配置は、元PDFまたは明示した参考組版以外では保証しない。既知の未対応入力は、図や本文が黙って消えず、原文・注記・代替が残ることを確認する。

[はじめに](00_START_HERE.md) · [対応範囲](00_COVERAGE.md) · [機械照合用CSV](00_manifest.csv) · [実施した検証](00_VALIDATION.md)

---

## 01_Markdown（18本）

### MD01 小箱回収日の引継ぎメモ

- ファイル：[01_one_page_handover.md](01_Markdown/01_one_page_handover.md)
- 形式：Markdown
- ページ：**1**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：short、task、callout、emoji、one-page
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 見出しは題名と「最初の三つの作業」の2つ。チェック欄は3個で、先頭だけチェック済み。
2. 注記とヒントの囲みが各1個あり、:seedling: は🌱として表示される。
3. 末尾の終了条件が欠けず、通常のA4設定でおおむね1ページに収まる。

### MD02 薄明水路の見学経路会議

- ファイル：[02_canal_minutes.md](01_Markdown/02_canal_minutes.md)
- 形式：Markdown
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：minutes、task、nested-list、table、footnote、blockquote
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 表は3列・データ4行。作業のチェック欄は親子合わせて7個でチェック済みは2個。
2. 引用が本文と区別され、脚注は初出順に2件、文末へ集約される。
3. 「未決定の点」の見出しだけがページ末尾に孤立しないことを確認する。

### MD03 灯藻湿原 浮き棚の配置調査報告

- ファイル：[03_floating_shelves_report.md](01_Markdown/03_floating_shelves_report.md)
- 形式：Markdown
- ページ：**13〜17**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：long-report、toc、explicit-pagebreak、headings、tables、pagination
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 表題と導入の後に12節があり、各節の直前に改ページ指定がある。
2. 記録票 L01〜L12 が順番どおり。各小表は4行で、合計48区画のデータが欠けない。
3. [TOC] が節へのリンクを持つ目次になり、節見出しと小見出しを区別する。
4. 最終節の結論「今回の条件では」が欠けず、空の最終ページが増えない。

### MD04 霧灯の札番号と保管規約

- ファイル：[04_bibliography_same_folder.md](01_Markdown/04_bibliography_same_folder.md)
- 形式：Markdown
- ページ：**3〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：front-matter、toc、number-sections、bibliography、bib-sibling、citations、nocite
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. front matter が本文の罫線やコードにならず、表題・指定した目次名・番号付き見出しが出る。
2. 最初の引用 mist-ledger が[1]、次の reed-flow が[2]。silent-bell を含む文献が計3件。
3. 文献欄は「付記」より前に1回だけ出る。ファイル同階層の same_refs.bib を読む。

参照先：`01_Markdown/same_refs.bib`。

### MD05 花弁索引の改訂理由

- ファイル：[05_bibliography_child_folder.md](01_Markdown/05_bibliography_child_folder.md)
- 形式：Markdown
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：bibliography、bib-child、front-matter、citation-in-heading、footnote、reference-link
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 子フォルダー assets/child_refs.bib の2件を読み、番号式引用と文献が出る。
2. 目次の「呼び名を残す理由」には解決済みの引用番号が付くが、リンクが不正に入れ子にならない。
3. number-sections:false のため節番号は付かず、脚注は文末に1件。

参照先：`01_Markdown/assets/child_refs.bib`。

### MD06 親フォルダーの帳票を参照する保管票

- ファイル：[06_bibliography_parent_folder.md](01_Markdown/parent_case/06_bibliography_parent_folder.md)
- 形式：Markdown
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：bibliography、bib-parent、permission-boundary、front-matter
- 対応の区分：参照権限の比較

**確認する状態**

1. 実在する ../parent_refs.bib を指定する。最初に原稿フォルダーだけが許可されていれば @parent-ledger? の未解決表示・読めない旨が出る。
2. 親フォルダーを明示的に許可した経路で開き直すと、parent-ledger の番号式引用と文献を解決できることを比較する。
3. どちらの状態でも保管条件の表3行と本文3節が残る。

参照先：`01_Markdown/parent_refs.bib`。

補足：親参照の結果は sandbox とフォルダー許可に依存。単独開きで必ず成功する例とは扱わない。

### MD07 欠けた資料を含む調査引継ぎ

- ファイル：[07_missing_companions.md](01_Markdown/07_missing_companions.md)
- 形式：Markdown
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：missing-bibliography、missing-image、citation-error、fallback
- 対応の区分：意図した欠落・拒否を含む

**確認する状態**

1. 不存在の文献キー absent-layout は @absent-layout? など未解決と分かる形で残る。
2. 不存在の画像は欠落が分かる表示になり、後続の「次の担当への説明」が失われない。
3. 欠落ファイルは意図的にZIPへ入れない。保管表のデータ3行は正常に表示される。

意図して同梱しない参照先：`01_Markdown/assets/intentionally_absent.bib`、`01_Markdown/assets/intentionally_absent.png`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

### MD08 月綴り港 三部構成の引継ぎ冊子

- ファイル：[08_parent_reading_bundle.md](01_Markdown/08_parent_reading_bundle.md)
- 形式：Markdown
- ページ：**4〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：include、child-files、binder、mixed-include-syntax
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 3種類のinclude記法を認識し、到着→点検→払い出しの順に3子原稿を読む導線になる。
2. 親テキストを前置きとし、子原稿A/B/Cの末尾の印が各1回。箱数は到着18・払出6・残数12。
3. include は通常の行内置換ではなく冊子の子ファイル構成として扱われる実装を確認する。

参照先：`01_Markdown/assets/chapters/arrival.md`、`01_Markdown/assets/chapters/inspection.md`、`01_Markdown/assets/chapters/release.md`。

補足：子原稿3本は支援ファイルであり本数へ重複計上しない。

### MD09 参照範囲を越える目録の扱い

- ファイル：[09_refused_and_missing_include.md](01_Markdown/09_refused_and_missing_include.md)
- 形式：Markdown
- ページ：**1〜2**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：include、refused-parent、missing-include、literal-code
- 対応の区分：意図した欠落・拒否を含む

**確認する状態**

1. ../assets/forbidden_appendix.md は実在するが親へ出る参照として拒否され、本文が勝手に展開されない。
2. 同階層配下の absent_chapter は欠落として扱い、両方の理由を混同しない。
3. コードブロック内の2参照は原文のまま。REFUSED-INCLUDE-END が残る。

参照先：`assets/forbidden_appendix.md`。

意図して同梱しない参照先：`01_Markdown/assets/intentionally_absent_chapter.md`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

### MD10 硝子庭の読み札と校正記録

- ファイル：[10_glossary_proof_marks.md](01_Markdown/10_glossary_proof_marks.md)
- 形式：Markdown
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：ruby、highlight、superscript、subscript、definition-list、criticmarkup、emoji、escape
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ルビ3語は本文と表の両方で基底文字と読みが別の位置に出る。
2. 挿入・削除・置換・ハイライト・コメントの5種のCriticMarkupを含み、コード中の記法は変換されない。
3. cm² と H₂Q、定義リスト3語、絵文字3種。校正の表示設定を切り替え、変更前後の残る語を比較する。

### MD11 夜明け標本帳の目次と見出し

- ファイル：[11_outline_rich_headings.md](01_Markdown/11_outline_rich_headings.md)
- 形式：Markdown
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：toc、number-sections、rich-heading、math、footnote、internal-link、heading-id
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 目次は[TOC]の位置に1回。front matterのtoc:falseは冒頭の自動目次を作らない。
2. 同名の小見出し2個が別の場所へ飛び、「最初」「二番目」の本文を区別できる。
3. 数式・コード・リンク・脚注を含む見出しの内容が欠けず、目次で注釈を二重登録しない。
4. 保存場所の直前で明示改ページ。付録のAやローマ数字は手入力の文字として残る。

### MD12 折り札の照合手順

- ファイル：[12_pagebreak_spellings.md](01_Markdown/12_pagebreak_spellings.md)
- 形式：Markdown
- ページ：**5〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：explicit-pagebreak、comment-break、kramdown、newpage、code-literal
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 本文の4種類の記法が各1回改ページになり、BREAK-1〜4 が各ページの先頭側に出る。
2. 説明用コード中の同じ4記法は文字として残り、追加改ページを起こさない。
3. 各小表は2行。末尾のBREAK-ENDが表示される。

### MD13 縦の巻き取り図と受渡記録

- ファイル：[13_tall_figure_table_boundary.md](01_Markdown/13_tall_figure_table_boundary.md)
- 形式：Markdown
- ページ：**5〜8**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：tall-image、boundary、spacer、long-table、heading-orphan
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図には01〜24がすべて入り、途中を切らず縮小して表示する。TALL-AFTERが図の後。
2. 120mmの空白の後の見出しがページ末に孤立しないかを確認する。
3. 受渡表はR001〜R056の56行。境界に重複行・欠落行・半分の文字が出ない。

参照先：`01_Markdown/assets/tall.png`。

### MD14 薄片標本の注釈付き保管記録

- ファイル：[14_dense_footnotes.md](01_Markdown/14_dense_footnotes.md)
- 形式：Markdown
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：dense-footnotes、repeated-footnote、criticmarkup、pagination
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 注釈は12件。n1とn7は再参照しても新しい番号を作らず、参照記号は合計14個。
2. 注釈7は「観察窓」。脚注は各頁下ではなく文末の注釈一覧へ集約する実装。
3. 一覧の最後の注釈12と校正対象「保管済み→確認待ち」が欠けない。

### MD15 文字の向きと読み順の架空標本集

- ファイル：[15_multiscript_bom.md](01_Markdown/15_multiscript_bom.md)
- 形式：Markdown
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8 BOM
- 含む機能：multilingual、rtl、cjk、cyrillic、greek、devanagari、thai、emoji、utf8-bom、long-url
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 日本語、英語、簡体、繁体、韓国語、アラビア語、ヘブライ語、キリル、ギリシャ、デーヴァナーガリー、タイの11区分。
2. RTL段落2つの数字123とA-07が反転せず、文字の結合が崩れない。
3. BOMが可視文字として題名の前に出ず、結合文字・絵文字・長いURL/パスで右端が欠けない。

補足：字体の有無はMacの搭載フォントに依存。中国語フォントを日本語本文へ固定していない。

### MD16 紙筒の受渡手順と状態

- ファイル：[16_three_diagram_engines.md](01_Markdown/16_three_diagram_engines.md)
- 形式：Markdown
- ページ：**4〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：mermaid、graphviz、plantuml、math、mixed-diagrams
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. Mermaidは5節点5辺、Graphvizは4節点4辺、PlantUMLは3参加者5メッセージ。
2. 図がコードのままにならず、各図の直後に説明が残る。長い日本語ラベルが枠へ収まる。
3. 最終数式はR=A−D=12の内容。3種類とも外部サーバーなしで描画する。

### MD17 Ribbon observations and long words

- ファイル：[17_english_word_boundaries.md](01_Markdown/17_english_word_boundaries.md)
- 形式：Markdown
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：english、hyphenation、soft-hyphen、nonbreaking-hyphen、pagination、blockquote
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. intercompartmentalization の通常表記とソフトハイフン入り表記がある。末尾の文字が欠落・重複しない。
2. ribbon-by-ribbon の通常ハイフンと ribbon‑holder の改行禁止ハイフンを区別する。
3. 見出し直後の文章が別ページへ孤立せず、END-OF-RIBBONまで読める。

### MD18 藍砂の札を分類する判定台帳

- ファイル：[18_wide_long_cells.md](01_Markdown/18_wide_long_cells.md)
- 形式：Markdown
- ページ：**6〜10**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：wide-table、long-cells、many-rows、pagination
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 9列・72データ行。番号T001〜T072が各1回で順番を保つ。
2. 長い理由のセルが折り返され、罫線・隣列・次行に重ならない。
3. 最後のT072の後に「台帳を閉じる条件」があり、表の途中で本文が混ざらない。

---

## 02_Org（14本）

### ORG01 霜花標本室の移設計画

- ファイル：[01_custom_workflow.org](02_Org/01_custom_workflow.org)
- 形式：Org
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：custom-todo、priority、tags、scheduled、deadline、properties、options
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 独自TODO語5種を状態として認識し、見出しの先頭語を通常タイトルと混同しない。
2. 優先度A/B/C、タグ、予定、締切、完了日時が指定どおり表示される。
3. prop:tでOWNER等のプロパティを表示。CUSTOM_IDに対する内部の識別が壊れない。

### ORG02 空色回廊の展示順会議

- ファイル：[02_two_page_minutes.org](02_Org/02_two_page_minutes.org)
- 形式：Org
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：minutes、options、no-numbering、no-toc、table、quote、footnote
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 見出しに自動番号が付かず、冒頭の目次も出ない。
2. 3列3データ行の表、引用ブロック、脚注1件がある。
3. 「次の試行」の見出しと直後の文章が別ページへ孤立しない。

### ORG03 種袋分類の階層索引

- ファイル：[03_outline_depth.org](02_Org/03_outline_depth.org)
- 形式：Org
- ページ：**3〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：options-num、options-toc、options-H、deep-headings、custom-id、local-toc
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 自動目次と番号は深さ2まで、H:2より深い情報は本文のリストとして残る。
2. DEEP-FIVEとOUTLINE-ENDが表示され、深い階層を丸ごと捨てない。
3. 収納の局所目次には「平らな箱」「吊るす棚」が入り、包装の節を含めない。

### ORG04 水膜の架空計算ノート

- ファイル：[04_scripts_and_math.org](02_Org/04_scripts_and_math.org)
- 形式：Org
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：options-scripts-all、math、align、cases、matrix、table
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ^:tにより本文のV_0/A_1/L^2は波括弧なしでも上下付き。コード=V_0=は原文。
2. alignは2行、casesは2枝、pmatrixは2行3列、ldotsとneが正しく組まれる。
3. 数式の直後にある説明が欠落せず、式の高さを無視して重ならない。

### ORG05 棚番号を文字どおり読む手順

- ファイル：[05_literal_identifiers.org](02_Org/05_literal_identifiers.org)
- 形式：Org
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：options-scripts-off、literal-identifiers、fullwidth-halfwidth、code、definitions
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ^:nilによって本文中shelf_a/batch^2/x_1の記号が残る。
2. 明示した数式のx_1+x_2は下付きで組まれ、本文の文字列と区別できる。
3. 定義リスト3項目と比較表4行。全角・半角の違いが失われない。

### ORG06 梢の風見札 点検台帳

- ファイル：[06_captioned_objects.org](02_Org/06_captioned_objects.org)
- 形式：Org
- ページ：**5〜8**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：caption-table、caption-image、caption-code-observation、long-table、code、scripts-braces
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. 図1の画像は01〜12の検査位置。表1はK01〜K48の48行で題名が表より前。
2. ^:{}によりA_1は文字どおり、A_{1}は下付き。
3. SRCコード8行が表示される。コード1のCAPTIONは現実装では非表示（既知の実装差）として記録する。
4. CAPTION-ENDが最終段落に残る。

参照先：`02_Org/assets/wide.jpg`。

### ORG07 小さな鈴の観察記録

- ファイル：[07_many_footnotes.org](02_Org/07_many_footnotes.org)
- 形式：Org
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：dense-footnotes、anonymous-footnote、repeated-footnote、pagination
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 定義付き注釈12件と匿名注釈1件の計13件が文末へ並ぶ。
2. s1とs7を再参照しても同じ番号。本文の注釈参照は計15回。
3. 注釈7は「聞く場所」。ページ下へ配置されるとは仮定せず、文末一覧の分割と欠落を確認する。

### ORG08 薄灯工房の手順と注意

- ファイル：[08_special_blocks.org](02_Org/08_special_blocks.org)
- 形式：Org
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：special-block、note、warning、center、verse、example、comment、export
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. NOTE/WARNINGの囲み、引用、中央揃え、3行の詩、3行の原文ブロックがある。
2. EXAMPLEの * と #+OPTIONS は文字であり本当の見出し・設定にならない。
3. HIDDEN-COMMENT-MARKERとHIDDEN-EXPORT-MARKERは表示されず、SPECIAL-ENDは表示される。

### ORG09 架空収蔵庫の巡回案内

- ファイル：[09_local_contents.org](02_Org/09_local_contents.org)
- 形式：Org
- ページ：**3〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：local-toc、explicit-toc、unnumbered、notoc、heading-numbering、custom-id
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 全体目次1つと局所目次2つ。北側局所は受取札・返却札、南側局所は破れた札・仮の札。
2. 入り口は番号なしだが目次に載る。「内部向けの補足」は本文にだけ存在。
3. BODY-ONLY-NOTEが出て、内部リンクで入り口へ移動できる。

### ORG10 灯籠札の三つの記録図

- ファイル：[10_diagram_workbook.org](02_Org/10_diagram_workbook.org)
- 形式：Org
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：mermaid、graphviz、plantuml、caption-observation、source-block
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. Mermaidは四状態と開始終了、Graphvizは4節点4辺で右→出口だけ破線。
2. PlantUMLは3参加者4メッセージ。日本語がすべて読め、図の上下が切れない。
3. SRC直前のCAPTIONは現実装では失われる既知差分。図本体と後続説明は表示される。

### ORG11 九つの架空観察地点を巡る記録

- ファイル：[11_nine_station_report.org](02_Org/11_nine_station_report.org)
- 形式：Org
- ページ：**10〜15**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：long-report、many-headings、caption-table、pagination、toc
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 九地点が順に並び、地点ごとに「観察の条件」「比較した記録」「判断と保留」がある。
2. 各表10行・計90行。STATION-01-END〜STATION-09-ENDが各1回。
3. 目次の番号と各地点の見出しが対応し、境界で表行や次の見出しだけが孤立しない。

### ORG12 外部設定を持つ綴りの扱い

- ファイル：[12_external_directives.org](02_Org/12_external_directives.org)
- 形式：Org
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：include-not-read、setupfile-not-read、options-source、missing-resource
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. 外部ファイルが実在してもEXTERNAL-ORG-ONLYは本文に展開されない。
2. 原稿自身のnum:t/toc:2を使用し、外部設定のnum:nil/toc:nilに変わらない。
3. 外部設定やinclude未読の情報を確認し、EXTERNAL-DIRECTIVE-ENDまで残る。

参照先：`02_Org/assets/not_loaded.org`。

意図して同梱しない参照先：`02_Org/assets/intentionally_absent.org`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

### ORG13 番号のある章とない章の記録

- ファイル：[13_rich_outline.org](02_Org/13_rich_outline.org)
- 形式：Org
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：rich-heading、math-heading、code-heading、footnote-heading、internal-link、unnumbered、outline
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 序文と付記は番号なし、本文の番号は1から連続する。
2. 数式a/b、コードrecord_id、注記、内部リンクを含む見出しが目次と本文で対応。
3. 注記本文は文末1件だけ。RICH-OUTLINE-ENDがあり、序文へ戻るリンクが機能する。

### ORG14 朝露棚の閉鎖点検

- ファイル：[14_checklist_drawers.org](02_Org/14_checklist_drawers.org)
- 形式：Org
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：checkbox、progress-cookie、drawers、timestamps、archive、noexport、property-filter
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. チェック欄7個でチェック済み3個、途中状態1個。見出しの進捗[2/4]とリスト[1/3]が残る。
2. OWNER/COUNTとNOTES-VISIBLEは表示し、PRIVATE_MARK/LOGBOOK-HIDDENは出さない。
3. arch:nilのARCHIVE節とnoexport節は出さず、CHECKLIST-ENDは残る。
4. 予定とCLOCKの20分の記録を区別して表示する。

---

## 03_LaTeX（61本）

### L01 浮遊貯水槽の水位読み取り実験

- ファイル：[L01_article.tex](03_LaTeX/01_Books_Reports/L01_article.tex)
- 形式：LaTeX ／ クラス・スタイル：`article`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：AMS 数式 align・cases・行列・省略点・不等号、脚注 8 件と本文の対応、長いセルを含む表、見出し・引用・箇条書き・数式のページ境界
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual1a・manual1b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger1 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum1 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 本文の脚注呼出し8個に NOTE-01-01〜08 が対応する。脚注7の文は「表面に波がない条件では白い浮子の輪郭を安定して追えた」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 本文末の END-L01 が一度だけ表示される。
6. 明示改ページのPAGE-BORDER-L01後、見出しとBOUNDARY-FIRST-L01が離れ過ぎない。QUOTE-END-L01、3項目の箇条書き、式55が順番に欠けずに残る。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L02 乾燥室の棚位置と収容順序の記録

- ファイル：[L02_report.tex](03_LaTeX/01_Books_Reports/L02_report.tex)
- 形式：LaTeX ／ クラス・スタイル：`report`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：72 行の longtable と継続ヘッダー、input/include による章分割、番号方式の参考文献、境界近くの見出し・数式・コード
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis2・trial2・audit2 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. 明示改ページ後の BOUNDARY-START、背の高い空き、境界の見出し、BOUNDARY-BODY、数式55が順番に残る。見出しだけが前頁末に孤立しないか確認する。
4. 前置きと6章を読み込み、L02-SPLIT が現れる。include の第2・第4章の直前には改ページを入れ、input の章は連続する。
5. 本文末の END-L02 が一度だけ表示される。

参照先：`03_LaTeX/01_Books_Reports/assets/refs-02.bib`、`03_LaTeX/01_Books_Reports/assets/defs-2.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-2-1.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-2-2.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-2-3.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-2-4.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-2-5.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-2-6.tex`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L03 潮紋文庫の収蔵と貸出の手引き

- ファイル：[L03_book.tex](03_LaTeX/01_Books_Reports/L03_book.tex)
- 形式：LaTeX ／ クラス・スタイル：`book`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、7 節点の TikZ 木、著者年方式の文献データ、数式・コード・注・リンクを含む見出し、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis3・trial3・audit3 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. TikZ の木は節点7個（入口・左・右・甲・乙・丙・丁）、辺6本、末端4個。
4. 見出し内に x1≠x2、record-3、HEAD-NOTE-3 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 付録 app:3 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L03 が一度だけ表示される。

参照先：`03_LaTeX/01_Books_Reports/assets/refs-03.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L04 砂灯観測所への展示模型の返却連絡

- ファイル：[L04_letter.tex](03_LaTeX/06_Special/L04_letter.tex)
- 形式：LaTeX ／ クラス・スタイル：`letter`
- ページ：**1**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：letter 固有の宛名・結語、短文
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 宛名・差出人・日付・結語・署名・同封物・追記が出る。
2. 同封物は模型1台、緩衝材2枚、受領票1枚で、本文と同封物欄が一致する。
3. A4標準設定で1ページを狙う短文。署名だけが2ページ目へ送られないか確認する。

補足：Surimonoでの実描画は未実施。固定ページ番号は入力PDFのような実測値ではない。

### L05 A parity bound for colored loop tiles

- ファイル：[L05_amsart.tex](03_LaTeX/02_Societies/L05_amsart.tex)
- 形式：LaTeX ／ クラス・スタイル：`amsart`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：定理・補題・証明、AMS 数式 align・cases・行列・省略点・不等号、番号方式の参考文献、数式・コード・注・リンクを含む見出し、文書と同じフォルダーに置く .bib
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis5・trial5・audit5 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 式 eq:sum5 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
3. 定理 thm:conservation5 と補題 lem:duplicate5 に番号が付き、各証明の終端記号が本文と重ならない。
4. 見出し内に x1≠x2、record-5、HEAD-NOTE-5 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 本文末の END-L05 が一度だけ表示される。
6. refs-05.bib は主原稿と同じフォルダーにあり、下位/親フォルダー版とは異なる基準位置で解決する。

参照先：`03_LaTeX/02_Societies/refs-05.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L06 Invariant ledgers for finite branching paths

- ファイル：[L06_amsbook.tex](03_LaTeX/02_Societies/L06_amsbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`amsbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、定理・補題・証明、7 節点の TikZ 木、AMS 数式 align・cases・行列・省略点・不等号、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual6a・manual6b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 式 eq:sum6 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. TikZ の木は節点7個（入口・左・右・甲・乙・丙・丁）、辺6本、末端4個。
5. 定理 thm:conservation6 と補題 lem:duplicate6 に番号が付き、各証明の終端記号が本文と重ならない。
6. 付録 app:6 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
7. 本文末の END-L06 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L07 Balanced service in a three-lane cyclic queue

- ファイル：[L07_amsproc.tex](03_LaTeX/02_Societies/L07_amsproc.tex)
- 形式：LaTeX ／ クラス・スタイル：`amsproc`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：定理・補題・証明、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表、脚注 8 件と本文の対応、AMS proceedings の左側数式番号
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual7a・manual7b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger7 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum7 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 本文の脚注呼出し8個に NOTE-07-01〜08 が対応する。脚注7の文は「An empty lane releases its slot rather than storing credit」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 定理 thm:conservation7 と補題 lem:duplicate7 に番号が付き、各証明の終端記号が本文と重ならない。
6. 本文末の END-L07 が一度だけ表示される。
7. amsproc に leqno を指定しており、align の式番号が左側へ置かれる。ltjarticle の和文例とは異なる位置を確認する。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L08 Clockless alarms across a fictional reed-sensor mesh

- ファイル：[L08_IEEEtran.tex](03_LaTeX/02_Societies/L08_IEEEtran.tex)
- 形式：LaTeX ／ クラス・スタイル：`IEEEtran`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：二段をまたぐ図表、listings の行番号と長いコード、PGFPlots 折れ線、番号方式の参考文献、欧文の長語とハイフネーション
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis8・trial8・audit8 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 折れ線は2系列×8点、青い丸と赤い破線の四角。凡例は観測系列・比較系列。
3. listings の行番号が1から連続し、38件の Record と最後の END-CODE が残る。コードが複数ページ/段に分かれる場合も行の欠落・重複がない。
4. figure* の経路は受付・比較・確定の3節点。table* は条件＋A〜Fの7列で、二段本文と重ならない。
5. electro-communication と counter-reconstruction の任意ハイフンを含む。段末/ページ末で分割された際に語の両側の文字が欠けず、PDF検索の語形も比較できる。
6. 本文末の END-L08 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-08.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L09 Auditable transitions for a fictional parcel automaton

- ファイル：[L09_llncs.tex](03_LaTeX/02_Societies/L09_llncs.tex)
- 形式：LaTeX ／ クラス・スタイル：`llncs`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：minted の行番号とコード、定理・補題・証明、TikZ 3×3 行列、著者年方式の文献データ
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis9・trial9・audit9 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
3. minted の先頭行番号は42。16件の Record と最後の END-CODE が表示され、外部コマンド実行を必要としない。
4. 定理 thm:conservation9 と補題 lem:duplicate9 に番号が付き、各証明の終端記号が本文と重ならない。
5. 本文末の END-L09 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-09.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L10 When shelf labels conceal a repair history

- ファイル：[L10_acmart.tex](03_LaTeX/02_Societies/L10_acmart.tex)
- 形式：LaTeX ／ クラス・スタイル：`acmart`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：二段をまたぐ図表、脚注 8 件と本文の対応、長いセルを含む表、数式・コード・注・リンクを含む見出し、著者年方式の文献データ
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis10・trial10・audit10 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 表 tab:ledger10 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 本文の脚注呼出し8個に NOTE-10-01〜08 が対応する。脚注7の文は「Participants are simulated roles rather than real people」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 見出し内に x1≠x2、record-10、HEAD-NOTE-10 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. figure* の経路は受付・比較・確定の3節点。table* は条件＋A〜Fの7列で、二段本文と重ならない。
6. 本文末の END-L10 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-10.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L11 Reversible color drift in invented porous beads

- ファイル：[L11_elsarticle.tex](03_LaTeX/02_Societies/L11_elsarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`elsarticle`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：frontmatter と抄録、PGFPlots 散布図、72 行の longtable と継続ヘッダー、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis11・trial11・audit11 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. 散布図は青い菱形8点。凡例「八観測」が図外右上に置かれる。
4. 本文末の END-L11 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-11.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L12 架空文庫における版別の所在記録

- ファイル：[L12_ipsj.tex](03_LaTeX/02_Societies/L12_ipsj.tex)
- 形式：LaTeX ／ クラス・スタイル：`ipsj`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：和英のタイトル・抄録、listings の行番号と長いコード、長いセルを含む表、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis12・trial12・audit12 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 表 tab:ledger12 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. listings の行番号が1から連続し、38件の Record と最後の END-CODE が残る。コードが複数ページ/段に分かれる場合も行の欠落・重複がない。
4. 本文末の END-L12 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-12.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L13 断続する光符号の区切り推定

- ファイル：[L13_ieicej.tex](03_LaTeX/02_Societies/L13_ieicej.tex)
- 形式：LaTeX ／ クラス・スタイル：`ieicej`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：和英のタイトル・抄録、AMS 数式 align・cases・行列・省略点・不等号、PGFPlots 群別棒、脚注 8 件と本文の対応
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual13a・manual13b の2件で、引用が未解決記号にならない。
2. 式 eq:sum13 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
3. 本文の脚注呼出し8個に NOTE-13-01〜08 が対応する。脚注7の文は「先頭の明滅だけでは語の開始を確定しない」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 群別棒は5条件×2系列＝10本。初回は8,11,9,14,10、再検は10,12,7,11,13。
5. 本文末の END-L13 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L14 A finite code for a fictional mechanical message drum

- ファイル：[L14_ieice.tex](03_LaTeX/02_Societies/L14_ieice.tex)
- 形式：LaTeX ／ クラス・スタイル：`ieice`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：TikZ 3×3 行列、listings の行番号と長いコード、AMS 数式 align・cases・行列・省略点・不等号、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis14・trial14・audit14 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 式 eq:sum14 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
3. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
4. listings の行番号が1から連続し、38件の Record と最後の END-CODE が残る。コードが複数ページ/段に分かれる場合も行の欠落・重複がない。
5. 本文末の END-L14 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-14.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L15 Coupled phase markers in a fictional ring bench

- ファイル：[L15_revtex4_2.tex](03_LaTeX/02_Societies/L15_revtex4_2.tex)
- 形式：LaTeX ／ クラス・スタイル：`revtex4-2`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：AMS 数式 align・cases・行列・省略点・不等号、PGFPlots 対数軸、二段をまたぐ図表、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis15・trial15・audit15 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 式 eq:sum15 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
3. 対数軸の点は(1,1),(2,.5),(4,.25),(8,.125),(16,.0625)の5点で、ゼロや負値を含まない。
4. figure* の経路は受付・比較・確定の3節点。table* は条件＋A〜Fの7列で、二段本文と重ならない。
5. 本文末の END-L15 が一度だけ表示される。

参照先：`03_LaTeX/02_Societies/assets/refs-15.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L16 夜灯温室における遮光幕の開閉順

- ファイル：[L16_scrartcl.tex](03_LaTeX/01_Books_Reports/L16_scrartcl.tex)
- 形式：LaTeX ／ クラス・スタイル：`scrartcl`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：PGFPlots 折れ線、長いセルを含む表、脚注 8 件と本文の対応、数式・コード・注・リンクを含む見出し
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual16a・manual16b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger16 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 本文の脚注呼出し8個に NOTE-16-01〜08 が対応する。脚注7の文は「最初に開く区画の反射板だけ温度が低かった」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 折れ線は2系列×8点、青い丸と赤い破線の四角。凡例は観測系列・比較系列。
5. 見出し内に x1≠x2、record-16、HEAD-NOTE-16 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
6. 本文末の END-L16 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L17 霧庭貯水池の点検記録の接続

- ファイル：[L17_scrreprt.tex](03_LaTeX/01_Books_Reports/L17_scrreprt.tex)
- 形式：LaTeX ／ クラス・スタイル：`scrreprt`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：input/include による章分割、意図的に欠落した章の参照、長いセルを含む表、著者年方式の文献データ
- 対応の区分：意図した欠落・拒否を含む

**確認する状態**

1. 引用キー basis17・trial17・audit17 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 表 tab:ledger17 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 意図的欠落章 INTENTIONALLY-MISSING-CHAPTER.tex の読み取り問題が示され、その後の MISSING-INPUT-AFTER が消えない。
4. 前置きと6章を読み込み、L17-SPLIT が現れる。include の第2・第4章の直前には改ページを入れ、input の章は連続する。
5. 本文末の END-L17 が一度だけ表示される。

参照先：`03_LaTeX/01_Books_Reports/assets/refs-17.bib`、`03_LaTeX/01_Books_Reports/assets/defs-17.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-17-1.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-17-2.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-17-3.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-17-4.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-17-5.tex`、`03_LaTeX/01_Books_Reports/assets/chapter-17-6.tex`。

意図して同梱しない参照先：`03_LaTeX/01_Books_Reports/assets/INTENTIONALLY-MISSING-CHAPTER.tex`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 欠落先は故意に同梱しない診断ケース。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L18 浮丘街の道しるべ設置手順

- ファイル：[L18_scrbook.tex](03_LaTeX/01_Books_Reports/L18_scrbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`scrbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、TikZ 3×3 行列、数式・コード・注・リンクを含む見出し、付録への相互参照、片面指定
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual18a・manual18b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
4. 見出し内に x1≠x2、record-18、HEAD-NOTE-18 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 付録 app:18 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L18 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L19 折り雲工房の小冊子制作帳

- ファイル：[L19_memoir.tex](03_LaTeX/01_Books_Reports/L19_memoir.tex)
- 形式：LaTeX ／ クラス・スタイル：`memoir`
- ページ：**7〜11**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、TikZ 矢印・塗り・曲線、72 行の longtable と継続ヘッダー、脚注 8 件と本文の対応、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual19a・manual19b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
4. 本文の脚注呼出し8個に NOTE-19-01〜08 が対応する。脚注7の文は「折り筋を強く付ける前に紙の方向を確かめる」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 配置図の格子は6×4、青い塗り矩形・緑の円・赤い曲線矢印・破線が区別される。
6. 付録 app:19 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
7. 本文末の END-L19 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L20 架空の倉庫配列を考える確認問題

- ファイル：[L20_exam_answers.tex](03_LaTeX/06_Special/L20_exam_answers.tex)
- 形式：LaTeX ／ クラス・スタイル：`exam`
- ページ：**3〜5**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：exam 設問・配点表、解答つきと枠、AMS 数式 align・cases・行列・省略点・不等号、境界近くの見出し・数式・コード
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 問題は4問、配点は8+10+10+12=40点で、冒頭と末尾の表の合計が一致する。
2. 解答が表示され、問題1の正解24箱、問題2の35、問題3の受付→完了が強調される。
3. 問題4の長い枠付き解答は SOLUTION-END-L20 まで残る。境界で枠と文章が切れたり重複しない。
4. 第4問の前は明示改ページ。継続ページの柱とページ番号が出る。

補足：Surimonoでの実描画は未実施。固定ページ番号は入力PDFのような実測値ではない。

### L21 架空候補者の資料保存職応募資料

- ファイル：[L21_moderncv.tex](03_LaTeX/06_Special/L21_moderncv.tex)
- 形式：LaTeX ／ クラス・スタイル：`moderncv`
- ページ：**1〜3**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：moderncv 固有の職務欄、短文
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 氏名「紙野 架空」、役割名、経歴3件、学習記録1件が出る。
2. 年の欄と説明の欄が対応し、長い職務説明が年月の欄へ重ならない。
3. cvitemwithcomment の3行は右側コメントを保ち、END-L21 が末尾に残る。

補足：Surimonoでの実描画は未実施。固定ページ番号は入力PDFのような実測値ではない。

### L22 星砂工房の工程を見直す対話用スライド

- ファイル：[L22_beamer_overlays.tex](03_LaTeX/06_Special/L22_beamer_overlays.tex)
- 形式：LaTeX ／ クラス・スタイル：`beamer`
- ページ：**8〜12**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：beamer フレーム、段階表示、二段配置、block・alertblock・exampleblock
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ソースのフレームは8個。表題・目次・段階表示・二段比較・経路・式・手順・判断の順。
2. 二段比較は左がblock案甲、右がexampleblock案乙。経路図は3節点2矢印。
3. 段階表示フレームには3段階のitemとonly<2>、uncover<3->があり、次の経路フレームにはpauseがある。
4. 投影用の段階展開枚数とonly/uncoverの扱いを確認する。PRESENTATION-ONLYが出てHANDOUT-ONLYが出ない。
5. END-BEAMER-8が最後のフレームに残り、印刷の3スライド＋メモでも読める。

補足：L22/L61のみ意図的に同じ原稿で投影/配布のモードを比較する。主60原稿のクラス着せ替えではない。Surimonoでの実描画は未実施。

### L23 架空の紙面で読む注の位置と読み順

- ファイル：[L23_jsarticle.tex](03_LaTeX/03_Japanese/L23_jsarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`jsarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：脚注 8 件と本文の対応、ルビ・圏点、数式・コード・注・リンクを含む見出し、AMS 数式 align・cases・行列・省略点・不等号
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual23a・manual23b の2件で、引用が未解決記号にならない。
2. 風葉／かざは、青空／あおぞらのルビと、読み順・確認の圏点が本文へ紛れ込まない。
3. 式 eq:sum23 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 本文の脚注呼出し8個に NOTE-23-01〜08 が対応する。脚注7の文は「前提となる定義は本文に置いた」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 見出し内に x1≠x2、record-23、HEAD-NOTE-23 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
6. 本文末の END-L23 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L24 雪窓地区の備蓄箱の更新記録

- ファイル：[L24_jsreport.tex](03_LaTeX/03_Japanese/L24_jsreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`jsreport`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：72 行の longtable と継続ヘッダー、AMS 数式 align・cases・行列・省略点・不等号、付録への相互参照、脚注 8 件と本文の対応
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual24a・manual24b の2件で、引用が未解決記号にならない。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. 式 eq:sum24 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 本文の脚注呼出し8個に NOTE-24-01〜08 が対応する。脚注7の文は「封印を切る前に箱番号を読み上げる」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 付録 app:24 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L24 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L25 霜輪分室の利用案内と引継ぎ帳

- ファイル：[L25_jsbook.tex](03_LaTeX/03_Japanese/L25_jsbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`jsbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、7 節点の TikZ 木、脚注 8 件と本文の対応、付録への相互参照、両面指定
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual25a・manual25b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 本文の脚注呼出し8個に NOTE-25-01〜08 が対応する。脚注7の文は「返却口の資料は配架前の状態として扱う」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. TikZ の木は節点7個（入口・左・右・甲・乙・丙・丁）、辺6本、末端4個。
5. 付録 app:25 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L25 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L26 七つの節点で表す雨滴分配器

- ファイル：[L26_ltjsarticle.tex](03_LaTeX/03_Japanese/L26_ltjsarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjsarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：7 節点の TikZ 木、TikZ calc 内分・加算、TikZ 3×3 行列、TikZ 矢印・塗り・曲線、AMS 数式 align・cases・行列・省略点・不等号
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual26a・manual26b の2件で、引用が未解決記号にならない。
2. 式 eq:sum26 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
3. TikZ の木は節点7個（入口・左・右・甲・乙・丙・丁）、辺6本、末端4個。
4. TikZ calc 図で A=(0,0)、B=(6,0)、M=(3,0)、T=(3,2)。Mは中点、Tはその真上で、三角形は橙色。
5. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
6. 配置図の格子は6×4、青い塗り矩形・緑の円・赤い曲線矢印・破線が区別される。
7. 本文末の END-L26 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L27 薄明照度の架空測定を図にする

- ファイル：[L27_ltjsreport.tex](03_LaTeX/03_Japanese/L27_ltjsreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjsreport`
- ページ：**9〜14**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：PGFPlots 折れ線、PGFPlots 散布図、PGFPlots 群別棒、PGFPlots 対数軸、PGFPlots 関数曲線、本文内tableからのPGFPlots、CSV存在・欠落・親参照と代替図の比較
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. 手書き文献は manual27a・manual27b の2件で、引用が未解決記号にならない。
2. 折れ線は2系列×8点、青い丸と赤い破線の四角。凡例は観測系列・比較系列。
3. 散布図は青い菱形8点。凡例「八観測」が図外右上に置かれる。
4. 群別棒は5条件×2系列＝10本。初回は8,11,9,14,10、再検は10,12,7,11,13。
5. 対数軸の点は(1,1),(2,.5),(4,.25),(8,.125),(16,.0625)の5点で、ゼロや負値を含まない。
6. 関数曲線は青のsinと赤い破線のhalf cos。0〜360度、各37標本、中央軸と凡例が出る。
7. 本文末の END-L27 が一度だけ表示される。
8. 本文内tableの図は6点で、値は4,7,5,11,9,14。外部CSV版は同じ6点の同梱SVGへ代替する。
9. 未対応の外部CSVを読めたかのように部分描画しない。代替なしの2図は図名と診断を残す。EXTERNAL-AFTER-L27が最後まで読める。

参照先：`03_LaTeX/03_Japanese/assets/plot-L27.csv`、`03_LaTeX/03_Japanese/assets/external-L27.svg`、`03_LaTeX/plot-parent-L27.csv`。

意図して同梱しない参照先：`03_LaTeX/03_Japanese/assets/INTENTIONALLY-MISSING-L27.csv`、`03_LaTeX/03_Japanese/assets/missing-L27.svg`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 PGFPlotsInput/Seriesは外部ファイルtableとcol sepを実装しないため、後半の外部CSVは意図した代替診断。前半5種＋本文内tableは正常系。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L28 硝子港の標識語彙と参照帳

- ファイル：[L28_ltjsbook.tex](03_LaTeX/03_Japanese/L28_ltjsbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjsbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、数式・コード・注・リンクを含む見出し、著者年方式の文献データ、TikZ 3×3 行列、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis28・trial28・audit28 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
4. 見出し内に x1≠x2、record-28、HEAD-NOTE-28 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 付録 app:28 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L28 が一度だけ表示される。

参照先：`03_LaTeX/03_Japanese/assets/refs-28.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L29 陶灯の色見本を読み比べる注記

- ファイル：[L29_bxjsarticle.tex](03_LaTeX/03_Japanese/L29_bxjsarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`bxjsarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：脚注 8 件と本文の対応、長いセルを含む表、PGFPlots 散布図、ルビ・圏点
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual29a・manual29b の2件で、引用が未解決記号にならない。
2. 風葉／かざは、青空／あおぞらのルビと、読み順・確認の圏点が本文へ紛れ込まない。
3. 表 tab:ledger29 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
4. 本文の脚注呼出し8個に NOTE-29-01〜08 が対応する。脚注7の文は「白い背景と濃い背景を同時に提示しない」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 散布図は青い菱形8点。凡例「八観測」が図外右上に置かれる。
6. 本文末の END-L29 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L30 朔棚展示室の環境資料を照合する

- ファイル：[L30_bxjsreport.tex](03_LaTeX/03_Japanese/L30_bxjsreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`bxjsreport`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：親フォルダーの文献データ、意図的に欠落した章の参照、意図的に欠落した画像の参照、同梱画像の参照、番号方式の参考文献
- 対応の区分：参照権限の比較

**確認する状態**

1. 引用キー basis30・trial30・audit30 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 縦長図版はA・B・Cの3区画と最下端 END OF FIGURE を持つ。図の下端とキャプションが欠けない。
3. 未着画像の参照は意図的。空白だけで完了扱いせず、欠落の扱いを記録し、その後の MISSING-IMAGE-AFTER が読める。
4. 意図的欠落章 INTENTIONALLY-MISSING-CHAPTER.tex の読み取り問題が示され、その後の MISSING-INPUT-AFTER が消えない。
5. 本文末の END-L30 が一度だけ表示される。

参照先：`03_LaTeX/refs-30.bib`、`03_LaTeX/03_Japanese/assets/plate-30.svg`。

意図して同梱しない参照先：`03_LaTeX/03_Japanese/assets/INTENTIONALLY-MISSING-PLATE.png`、`03_LaTeX/03_Japanese/assets/INTENTIONALLY-MISSING-CHAPTER.tex`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 欠落先は故意に同梱しない診断ケース。 親フォルダーの参照は許可範囲に依存する。読める場合は3文献、拒否される場合は不足を黙って隠さないか確認する。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L31 羽根葉標本の閲覧目録

- ファイル：[L31_bxjsbook.tex](03_LaTeX/03_Japanese/L31_bxjsbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`bxjsbook`
- ページ：**7〜11**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、72 行の longtable と継続ヘッダー、同梱画像の参照、数式・コード・注・リンクを含む見出し、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual31a・manual31b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
4. 見出し内に x1≠x2、record-31、HEAD-NOTE-31 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 縦長図版はA・B・Cの3区画と最下端 END OF FIGURE を持つ。図の下端とキャプションが欠けない。
6. 付録 app:31 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
7. 本文末の END-L31 が一度だけ表示される。

参照先：`03_LaTeX/03_Japanese/assets/plate-31.svg`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L32 霧灯町の夜話と注釈

- ファイル：[L32_jlreq.tex](03_LaTeX/04_Vertical/L32_jlreq.tex)
- 形式：LaTeX ／ クラス・スタイル：`jlreq`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、ルビ・圏点、AMS 数式 align・cases・行列・省略点・不等号、脚注 8 件と本文の対応、長いセルを含む表
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual32a・manual32b の2件で、引用が未解決記号にならない。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 表 tab:ledger32 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
4. 式 eq:sum32 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
5. 本文の脚注呼出し8個に NOTE-32-01〜08 が対応する。脚注7の文は「鐘の回数は話者によって二回と三回に分かれる」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
6. 本文末の END-L32 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L33 月麦食堂の配膳順序を考える

- ファイル：[L33_jarticle.tex](03_LaTeX/03_Japanese/L33_jarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`jarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：長いセルを含む表、listings の行番号と長いコード、AMS 数式 align・cases・行列・省略点・不等号、数式・コード・注・リンクを含む見出し
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual33a・manual33b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger33 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum33 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. listings の行番号が1から連続し、38件の Record と最後の END-CODE が残る。コードが複数ページ/段に分かれる場合も行の欠落・重複がない。
5. 見出し内に x1≠x2、record-33、HEAD-NOTE-33 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
6. 本文末の END-L33 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L34 土珠教室の試作記録

- ファイル：[L34_jreport.tex](03_LaTeX/03_Japanese/L34_jreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`jreport`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：72 行の longtable と継続ヘッダー、PGFPlots 散布図、脚注 8 件と本文の対応、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual34a・manual34b の2件で、引用が未解決記号にならない。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. 本文の脚注呼出し8個に NOTE-34-01〜08 が対応する。脚注7の文は「成形直後と乾燥後の質量を一対にする」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 散布図は青い菱形8点。凡例「八観測」が図外右上に置かれる。
5. 付録 app:34 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L34 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L35 空庭楽団の演奏会進行帳

- ファイル：[L35_jbook.tex](03_LaTeX/03_Japanese/L35_jbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`jbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、TikZ 3×3 行列、長いセルを含む表、脚注 8 件と本文の対応、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual35a・manual35b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 表 tab:ledger35 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
4. 本文の脚注呼出し8個に NOTE-35-01〜08 が対応する。脚注7の文は「曲名の略記は欄外の対応表に集める」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
6. 付録 app:35 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
7. 本文末の END-L35 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L36 雲梯競技の採点規則の試案

- ファイル：[L36_ltjarticle.tex](03_LaTeX/03_Japanese/L36_ltjarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：AMS 数式 align・cases・行列・省略点・不等号、定理・補題・証明、長いセルを含む表、脚注 8 件と本文の対応
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual36a・manual36b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger36 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum36 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 本文の脚注呼出し8個に NOTE-36-01〜08 が対応する。脚注7の文は「同じ区間を二度完了しても得点は一度とする」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 定理 thm:conservation36 と補題 lem:duplicate36 に番号が付き、各証明の終端記号が本文と重ならない。
6. 本文末の END-L36 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L37 羽車回収機の状態遷移の記録

- ファイル：[L37_ltjreport.tex](03_LaTeX/03_Japanese/L37_ltjreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjreport`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：minted の行番号とコード、TikZ 3×3 行列、72 行の longtable と継続ヘッダー、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis37・trial37・audit37 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
4. minted の先頭行番号は42。16件の Record と最後の END-CODE が表示され、外部コマンド実行を必要としない。
5. 本文末の END-L37 が一度だけ表示される。

参照先：`03_LaTeX/03_Japanese/assets/refs-37.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L38 遠鐘見張台の聞き書き

- ファイル：[L38_ltjbook.tex](03_LaTeX/03_Japanese/L38_ltjbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、ルビ・圏点、脚注 8 件と本文の対応、著者年方式の文献データ、数式・コード・注・リンクを含む見出し
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis38・trial38・audit38 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 風葉／かざは、青空／あおぞらのルビと、読み順・確認の圏点が本文へ紛れ込まない。
4. 本文の脚注呼出し8個に NOTE-38-01〜08 が対応する。脚注7の文は「交代の合図は季節によって異なる」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 見出し内に x1≠x2、record-38、HEAD-NOTE-38 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
6. 本文末の END-L38 が一度だけ表示される。

参照先：`03_LaTeX/03_Japanese/assets/refs-38.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L39 紺畝庭園の分水順序

- ファイル：[L39_ujarticle.tex](03_LaTeX/03_Japanese/L39_ujarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`ujarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：PGFPlots 群別棒、TikZ calc 内分・加算、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual39a・manual39b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger39 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum39 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. TikZ calc 図で A=(0,0)、B=(6,0)、M=(3,0)、T=(3,2)。Mは中点、Tはその真上で、三角形は橙色。
5. 群別棒は5条件×2系列＝10本。初回は8,11,9,14,10、再検は10,12,7,11,13。
6. 本文末の END-L39 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L40 星架棚の展示入替え報告

- ファイル：[L40_ujreport.tex](03_LaTeX/03_Japanese/L40_ujreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`ujreport`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：input/include による章分割、同梱画像の参照、72 行の longtable と継続ヘッダー、数式・コード・注・リンクを含む見出し、本文高1.15倍を指定した縦長PNG
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual40a・manual40b の2件で、引用が未解決記号にならない。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. 見出し内に x1≠x2、record-40、HEAD-NOTE-40 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
4. 縦長図版はA・B・Cの3区画と最下端 END OF FIGURE を持つ。図の下端とキャプションが欠けない。
5. 前置きと6章を読み込み、L40-SPLIT が現れる。include の第2・第4章の直前には改ページを入れ、input の章は連続する。
6. 本文末の END-L40 が一度だけ表示される。
7. 縦長PNGは区間01〜24の24区画。TALL-BEFORE-L40とTALL-AFTER-L40の間で上端01・下端24が欠けず、図とキャプションが本文に重ならない。

参照先：`03_LaTeX/03_Japanese/assets/plate-40.svg`、`03_LaTeX/03_Japanese/assets/defs-40.tex`、`03_LaTeX/03_Japanese/assets/chapter-40-1.tex`、`03_LaTeX/03_Japanese/assets/chapter-40-2.tex`、`03_LaTeX/03_Japanese/assets/chapter-40-3.tex`、`03_LaTeX/03_Japanese/assets/chapter-40-4.tex`、`03_LaTeX/03_Japanese/assets/chapter-40-5.tex`、`03_LaTeX/03_Japanese/assets/chapter-40-6.tex`、`03_LaTeX/03_Japanese/assets/tall-L40.png`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L41 蒼窪探査隊の架空野帳

- ファイル：[L41_ujbook.tex](03_LaTeX/03_Japanese/L41_ujbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`ujbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：前付け・本文・後付け、TikZ 矢印・塗り・曲線、番号方式の参考文献、脚注 8 件と本文の対応、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis41・trial41・audit41 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 本文の脚注呼出し8個に NOTE-41-01〜08 が対応する。脚注7の文は「区画名には位置を直接埋め込まない」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 配置図の格子は6×4、青い塗り矩形・緑の円・赤い曲線矢印・破線が区別される。
5. 付録 app:41 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L41 が一度だけ表示される。

参照先：`03_LaTeX/03_Japanese/assets/refs-41.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L42 縦組みで読む白帆路の歩行記録

- ファイル：[L42_utarticle.tex](03_LaTeX/04_Vertical/L42_utarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`utarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、ルビ・圏点、脚注 8 件と本文の対応、数式・コード・注・リンクを含む見出し
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual42a・manual42b の2件で、引用が未解決記号にならない。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 本文の脚注呼出し8個に NOTE-42-01〜08 が対応する。脚注7の文は「橋の手前で歩幅を変えた」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 見出し内に x1≠x2、record-42、HEAD-NOTE-42 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 本文末の END-L42 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L43 縦組みの雫原水路調整録

- ファイル：[L43_utreport.tex](03_LaTeX/04_Vertical/L43_utreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`utreport`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、72 行の longtable と継続ヘッダー、AMS 数式 align・cases・行列・省略点・不等号、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual43a・manual43b の2件で、引用が未解決記号にならない。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
4. 式 eq:sum43 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
5. 付録 app:43 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L43 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L44 縦組みの磁葉細工師の物語

- ファイル：[L44_utbook.tex](03_LaTeX/04_Vertical/L44_utbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`utbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、前付け・本文・後付け、ルビ・圏点、著者年方式の文献データ、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis44・trial44・audit44 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
4. 付録 app:44 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
5. 本文末の END-L44 が一度だけ表示される。

参照先：`03_LaTeX/04_Vertical/assets/refs-44.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L45 縦組みの括弧と短い標記の読み合わせ

- ファイル：[L45_tarticle.tex](03_LaTeX/04_Vertical/L45_tarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`tarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、長いセルを含む表、AMS 数式 align・cases・行列・省略点・不等号、ルビ・圏点
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual45a・manual45b の2件で、引用が未解決記号にならない。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 表 tab:ledger45 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
4. 式 eq:sum45 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
5. 本文末の END-L45 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L46 縦組みの橙庭集会の発言録

- ファイル：[L46_treport.tex](03_LaTeX/04_Vertical/L46_treport.tex)
- 形式：LaTeX ／ クラス・スタイル：`treport`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、脚注 8 件と本文の対応、数式・コード・注・リンクを含む見出し、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis46・trial46・audit46 の3件が対応する文献へ結び付く。番号方式では引用順の1・2・3が表示される。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 本文の脚注呼出し8個に NOTE-46-01〜08 が対応する。脚注7の文は「訂正は元の発言を消さずに追記する」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
4. 見出し内に x1≠x2、record-46、HEAD-NOTE-46 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 本文末の END-L46 が一度だけ表示される。

参照先：`03_LaTeX/04_Vertical/assets/refs-46.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L47 縦組みの雲汀四季譚

- ファイル：[L47_tbook.tex](03_LaTeX/04_Vertical/L47_tbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`tbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、前付け・本文・後付け、脚注 8 件と本文の対応、ルビ・圏点、数式・コード・注・リンクを含む見出し、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual47a・manual47b の2件で、引用が未解決記号にならない。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
4. 本文の脚注呼出し8個に NOTE-47-01〜08 が対応する。脚注7の文は「春の章では消えた橋の場所を尋ねる」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 見出し内に x1≠x2、record-47、HEAD-NOTE-47 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
6. 付録 app:47 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
7. 本文末の END-L47 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L48 纸桥观察站的合成记录

- ファイル：[L48_ctexart.tex](03_LaTeX/05_Multilingual/L48_ctexart.tex)
- 形式：LaTeX ／ クラス・スタイル：`ctexart`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：中国語または韓国語本文、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表、PGFPlots 折れ線
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual48a・manual48b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger48 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum48 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 折れ線は2系列×8点、青い丸と赤い破線の四角。凡例は観測系列・比較系列。
5. 本文末の END-L48 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L49 霧灣資料室的移轉報告

- ファイル：[L49_ctexrep.tex](03_LaTeX/05_Multilingual/L49_ctexrep.tex)
- 形式：LaTeX ／ クラス・スタイル：`ctexrep`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：中国語または韓国語本文、72 行の longtable と継続ヘッダー、TikZ 3×3 行列、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual49a・manual49b の2件で、引用が未解決記号にならない。
2. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
3. TikZ 行列は3行×3列の9節点で、受付→確認→実施→検査→完了の矢印4本。
4. 付録 app:49 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
5. 本文末の END-L49 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L50 雲葉書坊的目錄與借閱手冊

- ファイル：[L50_ctexbook.tex](03_LaTeX/05_Multilingual/L50_ctexbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`ctexbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：中国語または韓国語本文、前付け・本文・後付け、著者年方式の文献データ、長いセルを含む表、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis50・trial50・audit50 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 表 tab:ledger50 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
4. 付録 app:50 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
5. 本文末の END-L50 が一度だけ表示される。

参照先：`03_LaTeX/05_Multilingual/assets/refs-50.bib`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L51 구름서고의 자료 이동 기록

- ファイル：[L51_oblivoir.tex](03_LaTeX/05_Multilingual/L51_oblivoir.tex)
- 形式：LaTeX ／ クラス・スタイル：`oblivoir`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：中国語または韓国語本文、脚注 8 件と本文の対応、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual51a・manual51b の2件で、引用が未解決記号にならない。
2. 表 tab:ledger51 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
3. 式 eq:sum51 の参照が番号へ解決し、align の3行、cases の3条件、3×3行列、省略点 ldots と不等号 ne が組まれる。
4. 本文の脚注呼出し8個に NOTE-51-01〜08 が対応する。脚注7の文は「상자 번호는 위치를 포함하지 않는다」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. 付録 app:51 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L51 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L52 縦組みの静読机の配置検討

- ファイル：[L52_ltjtarticle.tex](03_LaTeX/04_Vertical/L52_ltjtarticle.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjtarticle`
- ページ：**2〜5**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、TikZ calc 内分・加算、脚注 8 件と本文の対応、長いセルを含む表
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual52a・manual52b の2件で、引用が未解決記号にならない。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 表 tab:ledger52 は見出し1行＋本文12行。01から12までが一度ずつ現れ、長い説明セルが欠けない。
4. 本文の脚注呼出し8個に NOTE-52-01〜08 が対応する。脚注7の文は「窓際の机は午後だけ反射が増える」で、呼出しと注記の対応を保つ。位置は実測前のため固定ページ番号を指定しない。
5. TikZ calc 図で A=(0,0)、B=(6,0)、M=(3,0)、T=(3,2)。Mは中点、Tはその真上で、三角形は橙色。
6. 本文末の END-L52 が一度だけ表示される。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L53 縦組みの遠灯祭準備記録

- ファイル：[L53_ltjtreport.tex](03_LaTeX/04_Vertical/L53_ltjtreport.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjtreport`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、input/include による章分割、72 行の longtable と継続ヘッダー、数式・コード・注・リンクを含む見出し
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 手書き文献は manual53a・manual53b の2件で、引用が未解決記号にならない。
2. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
3. 長表は01〜72の72行。改ページ時に「番号・初回・再検・記録内容」の列見出しと「継続表」が再掲され、最後に「最終行 72 END-LEDGER」が出る。実際の分割ページ位置は設定依存。
4. 見出し内に x1≠x2、record-53、HEAD-NOTE-53 の注、内部リンクがある。目次・しおり・今の章でタグの原文が混入しない。
5. 前置きと6章を読み込み、L53-SPLIT が現れる。include の第2・第4章の直前には改ページを入れ、input の章は連続する。
6. 本文末の END-L53 が一度だけ表示される。

参照先：`03_LaTeX/04_Vertical/assets/defs-53.tex`、`03_LaTeX/04_Vertical/assets/chapter-53-1.tex`、`03_LaTeX/04_Vertical/assets/chapter-53-2.tex`、`03_LaTeX/04_Vertical/assets/chapter-53-3.tex`、`03_LaTeX/04_Vertical/assets/chapter-53-4.tex`、`03_LaTeX/04_Vertical/assets/chapter-53-5.tex`、`03_LaTeX/04_Vertical/assets/chapter-53-6.tex`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L54 縦組みの青砂図録の編集帳

- ファイル：[L54_ltjtbook.tex](03_LaTeX/04_Vertical/L54_ltjtbook.tex)
- 形式：LaTeX ／ クラス・スタイル：`ltjtbook`
- ページ：**5〜9**。A4 estimate; native class geometry may take precedence
- 文字コード：UTF-8
- 含む機能：縦組みの数字・括弧・ノンブル、前付け・本文・後付け、同梱画像の参照、著者年方式の文献データ、付録への相互参照
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 引用キー basis54・trial54・audit54 の3件が対応する文献へ結び付く。著者名と2041/2042/2043年を読む。
2. 前付けではローマ数字、本文では算用数字へ切り替わる。目次・図目次・表目次から各対象へ進める。
3. 本文が縦組みで、12 と AB の縦中横、１２と12、（甲）・「乙」の向きを比較できる。ルビ2例と圏点2例が親文字に対応する。柱とノンブルが紙外へ欠けない。
4. 縦長図版はA・B・Cの3区画と最下端 END OF FIGURE を持つ。図の下端とキャプションが欠けない。
5. 付録 app:54 の見出しは A 系列に切り替わり、参照と目次が同じ番号を示す。
6. 本文末の END-L54 が一度だけ表示される。

参照先：`03_LaTeX/04_Vertical/assets/refs-54.bib`、`03_LaTeX/04_Vertical/assets/plate-54.svg`。

補足：ページ数はA4相当の目安。Surimonoでの実描画は未実施。クラス固有用紙指定が優先される場合がある。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L55 A synthetic entropy budget for lantern scheduling

- ファイル：[L55_neurips.tex](03_LaTeX/07_Conferences/L55_neurips.tex)
- 形式：LaTeX ／ クラス・スタイル：`article+neurips_2026`
- ページ：**3〜6**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：AMS 数式 align・cases・行列・省略点・不等号、PGFPlots 群別棒、定理・補題・証明
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 会議スタイル neurips_2026 の preprint モードを認識する。架空著者名が出て、査読用の行番号が付かないことを確認する。
2. AMS alignの3行、casesの3条件、行列が式番号とともに出る。
3. 群別棒は2系列×5条件の10本。凡例が両系列に対応する。
4. 定理と証明が一組表示され、証明終端が残る。
5. 参考文献3件は全て架空で、本文の引用キーと一致する。
6. 本文末 END-L55 が残る。

参照先：`03_LaTeX/07_Conferences/assets/refs-55.bib`。

補足：会議スタイル自身が挿入する実在学会名・定型通知は技術的なテンプレート表記。原稿の著者、所属、内容、文献、データは全て架空。Surimono描画未実施。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L56 Grammar-constrained routes in a fictional map language

- ファイル：[L56_iclr.tex](03_LaTeX/07_Conferences/L56_iclr.tex)
- 形式：LaTeX ／ クラス・スタイル：`article+iclr2027_conference`
- ページ：**3〜6**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：minted の行番号とコード、TikZ 3×3 行列、著者年方式の文献データ
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 会議スタイル iclr2027_conference の final モードを認識する。架空著者名が出て、査読用の行番号が付かないことを確認する。
2. 状態行列は3×3の9節点と矢印4本。
3. mintedの行番号は42から始まり、16件のレコードとEND-CODEを読む。
4. 参考文献3件は全て架空で、本文の引用キーと一致する。
5. 本文末 END-L56 が残る。

参照先：`03_LaTeX/07_Conferences/assets/refs-56.bib`。

補足：会議スタイル自身が挿入する実在学会名・定型通知は技術的なテンプレート表記。原稿の著者、所属、内容、文献、データは全て架空。Surimono描画未実施。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L57 Uncertainty labels for a fictional tide notebook

- ファイル：[L57_icml.tex](03_LaTeX/07_Conferences/L57_icml.tex)
- 形式：LaTeX ／ クラス・スタイル：`article+icml2026`
- ページ：**3〜6**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：PGFPlots 散布図、AMS 数式 align・cases・行列・省略点・不等号、脚注 8 件と本文の対応
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 会議スタイル icml2026 の final モードを認識する。架空著者名が出て、査読用の行番号が付かないことを確認する。
2. AMS alignの3行、casesの3条件、行列が式番号とともに出る。
3. 散布図は8点で、凡例「八観測」が図の外側にある。
4. 脚注8件の番号とConference note 1〜8が対応する。
5. 参考文献3件は全て架空で、本文の引用キーと一致する。
6. 本文末 END-L57 が残る。

参照先：`03_LaTeX/07_Conferences/assets/refs-57.bib`。

補足：会議スタイル自身が挿入する実在学会名・定型通知は技術的なテンプレート表記。原稿の著者、所属、内容、文献、データは全て架空。Surimono描画未実施。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L58 Occlusion patterns in invented paper-window scenes

- ファイル：[L58_cvpr.tex](03_LaTeX/07_Conferences/L58_cvpr.tex)
- 形式：LaTeX ／ クラス・スタイル：`article+cvpr`
- ページ：**3〜6**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：TikZ 矢印・塗り・曲線、二段をまたぐ図表、長いセルを含む表
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 会議スタイル cvpr の review モードを認識する。匿名著者表記と査読用の行番号を確認する。
2. 格子、塗り矩形、円、曲線矢印が重なりを保って描かれる。
3. 表は15行、01〜15が各1回。
4. 二段幅図の中央4〜6の領域が灰色で遮蔽され、キャプションが本文段と重ならない。
5. 参考文献3件は全て架空で、本文の引用キーと一致する。
6. 本文末 END-L58 が残る。

参照先：`03_LaTeX/07_Conferences/assets/refs-58.bib`。

補足：会議スタイル自身が挿入する実在学会名・定型通知は技術的なテンプレート表記。原稿の著者、所属、内容、文献、データは全て架空。Surimono描画未実施。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L59 Reference resolution in an invented bell language

- ファイル：[L59_acl.tex](03_LaTeX/07_Conferences/L59_acl.tex)
- 形式：LaTeX ／ クラス・スタイル：`article+acl`
- ページ：**3〜6**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：listings の行番号と長いコード、脚注 8 件と本文の対応、著者年方式の文献データ
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 会議スタイル acl の review モードを認識する。匿名著者表記と査読用の行番号を確認する。
2. listingsの行番号1から末尾END-CODEまでが連続する。
3. 脚注8件の番号とConference note 1〜8が対応する。
4. 参考文献3件は全て架空で、本文の引用キーと一致する。
5. 本文末 END-L59 が残る。

参照先：`03_LaTeX/07_Conferences/assets/refs-59.bib`。

補足：会議スタイル自身が挿入する実在学会名・定型通知は技術的なテンプレート表記。原稿の著者、所属、内容、文献、データは全て架空。Surimono描画未実施。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L60 Reversible plans for a fictional greenhouse cart

- ファイル：[L60_aaai.tex](03_LaTeX/07_Conferences/L60_aaai.tex)
- 形式：LaTeX ／ クラス・スタイル：`article+aaai2027`
- ページ：**3〜6**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：7 節点の TikZ 木、AMS 数式 align・cases・行列・省略点・不等号、番号方式の参考文献
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 会議スタイル aaai2027 の submission モードを認識し、Anonymous submission が出る。現行実装はこのモードに査読行番号を付けないため、行番号がないことを欠落と扱わない。
2. AMS alignの3行、casesの3条件、行列が式番号とともに出る。
3. 木は7節点・6辺・4末端。
4. 参考文献3件は全て架空で、本文の引用キーと一致する。
5. 本文末 END-L60 が残る。

参照先：`03_LaTeX/07_Conferences/assets/refs-60.bib`。

補足：会議スタイル自身が挿入する実在学会名・定型通知は技術的なテンプレート表記。原稿の著者、所属、内容、文献、データは全て架空。Surimono描画未実施。 本文の主要6節は題材ごとに個別執筆。ページ見積もりは余白・級数・図表配置に依存する。

### L61 星砂工房の工程 配布用対照版

- ファイル：[L61_beamer_handout.tex](03_LaTeX/06_Special/L61_beamer_handout.tex)
- 形式：LaTeX ／ クラス・スタイル：`beamer`
- ページ：**8**。A4 estimate / native format where applicable
- 文字コード：UTF-8
- 含む機能：beamer フレーム、段階表示、二段配置、block・alertblock・exampleblock
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ソースのフレームは8個。表題・目次・段階表示・二段比較・経路・式・手順・判断の順。
2. 二段比較は左がblock案甲、右がexampleblock案乙。経路図は3節点2矢印。
3. 段階表示フレームには3段階のitemとonly<2>、uncover<3->があり、次の経路フレームにはpauseがある。
4. 配布用として1フレーム1ページを基本に8フレームが読め、HANDOUT-ONLYが出る。PRESENTATION-ONLYが出ない。
5. L22と同一内容の対照版であることを明示した例外。投影用との段階表示の扱いを比較する。

補足：L22/L61のみ意図的に同じ原稿で投影/配布のモードを比較する。主60原稿のクラス着せ替えではない。Surimonoでの実描画は未実施。

---

## 04_Other_Markup（14本）

### ADOC01 折り棚の組立と点検規約

- ファイル：[01_folding_station.adoc](04_Other_Markup/01_folding_station.adoc)
- 形式：AsciiDoc
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：attributes、sectnums、xref、admonition、table-span、table-footer、callouts、stem、pagebreak
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 属性shelf-countが6へ展開され、見出し番号・目次・準備への相互参照が出る。
2. 部品表は3列、3列結合の注記行と末尾合計54の脚行を持つ。
3. Pythonコード2行に2つのコールアウト。<<<で点検の節を改ページ。数式2行と脚注1件がある。

### ADOC02 風鈴葉の観察手帳

- ファイル：[02_wind_leaf_journal.adoc](04_Other_Markup/02_wind_leaf_journal.adoc)
- 形式：AsciiDoc
- ページ：**4〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：sidebar、example-block、verse、horizontal-definition、image-caption、long-table、include-not-read
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. 24枚L01〜L24の表と6形状の図があり、図題が残る。
2. 横並び用語説明、サイドバー、例ブロック、3行の詩、IMPORTANT囲みがそれぞれ区別される。
3. 実在するinclude先のADOC-EXTERNAL-ONLYは展開せず、参照を示す囲みが出る。WIND-LEAF-ENDまで残る。

参照先：`04_Other_Markup/assets/geometry.svg`、`04_Other_Markup/assets/adoc_not_expanded.adoc`。

### DJOT01 葉片の索引と同名語

- ファイル：[03_leaf_index.djot](04_Other_Markup/03_leaf_index.djot)
- 形式：Djot
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：djot-attributes、definition-list、footnotes、table-caption、auto-reference、task、callout
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 定義リスト3項目、3行の表と表題「架空の葉片26枚の分類」、チェック欄3個。
2. [保留]と[形の説明]の自動参照が対応する見出しへ移動。
3. 同名見出し2つが異なるIDでFIRST/SECONDを区別し、脚注1件が文末へ出る。

### DJOT02 淡光板の比率計算

- ファイル：[04_light_ratio_notes.dj](04_Other_Markup/04_light_ratio_notes.dj)
- 形式：Djot
- ページ：**2〜3**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：djot-math、raw-html、superscript、subscript、div、table-align、emoji、blockquote
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. Djot固有の$`...`と$$`...`から数式が出る。表3行の面積12/18/20が一致。
2. cm²とQ₂、表題、note囲み、静的HTML補足、✨が表示される。
3. 原文コード内は数式記法と:seedling:のまま。DJOT-RATIO-ENDが残る。

### QMD01 灯りの配置比較ノート

- ファイル：[07_lantern_comparison.qmd](04_Other_Markup/07_lantern_comparison.qmd)
- 形式：Quarto
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：front-matter、format-options、crossrefs、fig-label、table-label、equation-label、callout、eval-false、static-output
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図1・表1・式1の相互参照が解決し、sec-purposeへのリンクが出る。
2. 表は3データ行で7/5/4、式は3/7。横長画像の端01と12が残る。
3. eval:falseのコードを実行せず、保存済み説明用テキスト「3」をそのまま表示する。

参照先：`04_Other_Markup/assets/wide.jpg`。

### QMD02 未実行の計算を含む封筒計画

- ファイル：[08_unexecuted_report.qmd](04_Other_Markup/08_unexecuted_report.qmd)
- 形式：Quarto
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：execution-options、include-false、echo-false、inline-expression、bibliography-unresolved、shortcode、hidden-div、crossrefs
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. 表示用コードは残すが、未実行の計算結果として54を生成しない。echo:falseはコードを隠し、結果未作成の注記を読む。
2. include:falseのHIDDEN-CODE-MARKERと.hiddenのHIDDEN-DIV-MARKERは表示しない。
3. bibliographyは「参考文献は解決されません」の注記。include shortcodeも展開せず参照を示し、末尾まで残る。

参照先：`04_Other_Markup/assets/quarto_refs.bib`、`04_Other_Markup/assets/quarto_child.qmd`。

### RMD01 封筒の配分を比べる計算原稿

- ファイル：[13_envelope_balance.Rmd](04_Other_Markup/13_envelope_balance.Rmd)
- 形式：R Markdown
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：yaml-output、chunk-options、eval-false、static-results、bookdown-reference、inline-expression
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. setupコードはinclude=FALSEで隠れ、allocationコード4行は表示する。読取時にコードを実行しない。
2. 固定表4行の合計は54/18/36。本文のインラインR式を実行結果へ置換しない。
3. bookdown形式の図参照はdistributionラベルへ対応し、ローカル横長画像と末尾が残る。

参照先：`04_Other_Markup/assets/wide.jpg`。

### RMD02 未確定の集計を残す原稿

- ファイル：[14_uncertain_tallies.rmd](04_Other_Markup/14_uncertain_tallies.rmd)
- 形式：R Markdown
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：echo-false、results-hide、include-false、bibliography-unresolved、math、callout、raw-html
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. echo=FALSEのコードは隠すが未実行の注記を表示し、結果24を捏造しない。
2. results=hideの2行はコードとして残り、HIDDEN-RMD-MARKERは隠れる。
3. 文献未解決の通知、整合式、静的HTMLの「照合待ち」、最後のRMD-UNCERTAIN-ENDがある。

参照先：`04_Other_Markup/assets/quarto_refs.bib`。

### RST01 包みを開く前の照合手順

- ファイル：[09_wrap_manual.rst](04_Other_Markup/09_wrap_manual.rst)
- 形式：reStructuredText
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：contents、sectnum、include-local、substitution、admonition、list-table、field-list、code-caption、math、footnote
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ローカルincludeのRST-LOCAL-INCLUDEが1回だけ本文へ入り、子ファイルの節も目次対象になる。
2. list-tableは3列3データ行。置換|keyrule|が太字の日本語へ展開される。
3. コードは1〜4の行番号と3行目の強調・題名。数式と脚注が欠けない。

参照先：`04_Other_Markup/assets/rst_intro.inc`。

### RST02 外部表の読み取り比較記録

- ファイル：[10_external_tables.rst](04_Other_Markup/10_external_tables.rst)
- 形式：reStructuredText
- ページ：**4〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：csv-table、csv-multiline、include-literal、missing-csv、parent-rejected、figure、local-resource
- 対応の区分：意図した欠落・拒否を含む

**確認する状態**

1. ローカルCSVは18データ行・3列。F09の改行とF13のカンマを同じセルへ保持。
2. literal includeは4行。不存在CSVの後に図1と終端が残る。
3. 親の実在CSVは境界外として読み込まずPARENT-ONLYは本文に出ない。

参照先：`04_Other_Markup/assets/rst_measurements.csv`、`04_Other_Markup/assets/rst_literal.inc`、`assets/rst_parent.csv`、`04_Other_Markup/assets/geometry.svg`。

意図して同梱しない参照先：`04_Other_Markup/assets/intentionally_absent.csv`。これは作成漏れではなく、未解決時の表示を確認するための入力である。

### TEXTILE01 白羽札の編集指針

- ファイル：[11_label_editorial.textile](04_Other_Markup/11_label_editorial.textile)
- 形式：Textile
- ページ：**2〜4**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：textile-attributes、single-linebreak、footnotes、span-table、definition-list、notextile、abbreviation
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 冒頭段落の単一改行が残り、定義リストは3語。
2. 表は3列、最後の注意行は3列結合。採用列が右揃え。
3. notextileと==...==内の星印は原文。略語PIMに展開語、脚注1件、内部リンクがある。

### TEXTILE02 枝灯箱の受け渡し記録

- ファイル：[12_branch_lantern_handover.textile](04_Other_Markup/12_branch_lantern_handover.textile)
- 形式：Textile
- ページ：**4〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：nested-list、task、long-table、transparent-image、footnote、pagination
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 4列36データ行E01〜E36。番号が各1回で順番を保つ。
2. 順序付きリストの中に2項目の下位リスト。チェック欄3個で先頭2個チェック済み。
3. 透明画像は三つの円、脚注は原稿の[2]でも初出順の1件として表示される。

参照先：`04_Other_Markup/assets/transparent.png`。

### WIKI01 霧紐資料室の架空百科

- ファイル：[05_mist_library.wiki](04_Other_Markup/05_mist_library.wiki)
- 形式：MediaWiki
- ページ：**3〜5**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：wiki-toc、wikitable、rowspan、colspan、named-reference、reference-group、gallery、template、category
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 北の区画セルは2行結合、合計行は2列結合、総数44。
2. 同じroom参照は2回だが注記は1件。補足グループのdirection注記は別の一覧。
3. gallery画像2枚がローカルから読め、nowiki内の角括弧はそのまま。

参照先：`04_Other_Markup/assets/geometry.svg`、`04_Other_Markup/assets/transparent.png`。

### WIKI02 青灯回廊の巡回記録

- ファイル：[06_blue_lantern_patrol.mediawiki](04_Other_Markup/06_blue_lantern_patrol.mediawiki)
- 形式：MediaWiki
- ページ：**4〜6**。A4・標準スタイルの概算。Surimono での実ページ数は未測定
- 文字コード：UTF-8
- 含む機能：wiki-toc、many-rows、syntaxhighlight、nested-list、lang-template、reflist
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 巡回表40行・4列で01〜40が一度ずつ出る。
2. コード4行が色分けされ、実行結果を捏造して挿入しない。注釈は1件。
3. lang/smallテンプレートは表示用の文字へ変換し、WIKI-PATROL-ENDまで残る。

---

## 05_Diagrams（24本）

### D01 霧灯記録室の受入経路

- ファイル：[D01_flowchart.md](05_Diagrams/D01_flowchart.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：flowchart、long-label、tall、page-boundary
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図1は4節点、4本の矢印。再確認から封印確認へ戻る。
2. 図2は12節点と11本の矢印。最下段「出口：仮受領の完了」が切れない。
3. 末尾 D01-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D02 返却期限の照会と取消

- ファイル：[D02_sequence.md](05_Diagrams/D02_sequence.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：sequence、autonumber、activation、alt、loop
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図1に3参加者、altの2分岐、1本の活性区間、全文の注釈が出る。
2. 図2は2参加者、loopとoptの囲み、受付への自己メッセージを含む。
3. 末尾 D02-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D03 貸出札の型と状態

- ファイル：[D03_class_state.md](05_Diagrams/D03_class_state.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：class、state、multiplicity
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図1は4クラス、3関連。LoanCardからAuditEntryの合成の菱形が残る。
2. 図2は下書き・発行済・貸出中・照合中・返却済の5状態と開始/終了記号。
3. 末尾 D03-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D04 収蔵品と箱の関係

- ファイル：[D04_er.md](05_Diagrams/D04_er.md)
- 形式：Markdown / Mermaid
- ページ：**1〜3**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：er、table、long-label
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 4実体、3関連があり、COLLECTION/BOX/ITEM/INSPECTIONの見出しが読める。
2. 1箱に1件以上の資料、1資料に0件以上の点検が対応する。PK/FKと属性行が欠落しない。
3. 末尾 D04-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D05 架空展示の準備期間と閲覧体験

- ファイル：[D05_gantt_journey.md](05_Diagrams/D05_gantt_journey.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：gantt、journey、dates、milestone
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ganttは原稿2作業、会場2作業、節目1件。4月10日の節目が出る。
2. journeyは3区間・5作業。評価は順に4/3/4/5/3。
3. 末尾 D05-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D06 箱の内訳と改善候補

- ファイル：[D06_pie_quadrant.md](05_Diagrams/D06_pie_quadrant.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：pie、quadrant、legend
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. pieの値は30/15/9/6、合計60。4項目の凡例が出る。
2. quadrantの4点は各象限に1点ずつ。「札の色分け」は左上。
3. 末尾 D06-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D07 文庫の案内体系と沿革

- ファイル：[D07_mindmap_timeline.md](05_Diagrams/D07_mindmap_timeline.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：mindmap、timeline、long-label
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. mindmapは根1・枝3・葉6の計10節点。
2. timelineは4年、2090年と2093年に各2項目、ほかは1項目。
3. 末尾 D07-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D08 目録原稿の改訂履歴

- ファイル：[D08_gitgraph.md](05_Diagrams/D08_gitgraph.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：gitGraph、branch、tag
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図1はmain/correctionの2枝、6コミット、最終コミットのタグ「版一」。
2. 図2はmain/trialの2枝、3コミット。
3. 末尾 D08-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D09 目録照会の役割と構成

- ファイル：[D09_c4.md](05_Diagrams/D09_c4.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：C4Context、C4Container、boundary
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 図1は人物1・システム2・関係2。
2. 図2は境界内に閲覧面・照合処理・目録表の3要素、外に閲覧担当1。関係は入力・照会・参照の3本。
3. 末尾 D09-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D10 仕分け量と待ち時間

- ファイル：[D10_sankey_xy.md](05_Diagrams/D10_sankey_xy.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：sankey、xychart、bar、line、intentional-unsupported-unicode
- 対応の区分：未対応・代替表示の比較を含む

**確認する状態**

1. 図1のsankeyは6節点・5流。Inlet50、Check40、Hold10の関係を保つ。
2. 図2のxychartは6本の棒と6点の線。最後の棒17、最後の線12。
3. 図3は意図した未対応入力。日本語のSankey原文が残り、図1・図2と末尾D10-ENDは消えない。
4. 末尾 D10-END が本文の後に残る。

補足：Sankeyの日本語ラベルは同梱lexerのASCII範囲外。図1は正常系、図3は未対応時の原文保持を確認する対照。

### D11 閲覧室の席配置

- ファイル：[D11_block.md](05_Diagrams/D11_block.md)
- 形式：Markdown / Mermaid
- ページ：**1〜3**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：block、grid、long-label
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 8ブロック、3本の矢印。入口と通路はそれぞれ3列分を占める。
2. 長い「通路：資料箱を置かない」が枠に重ならない。
3. 末尾 D11-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D12 引継ぎ札の条件と信号

- ファイル：[D12_requirement_packet.md](05_Diagrams/D12_requirement_packet.md)
- 形式：Markdown / Mermaid
- ページ：**2〜4**。A4標準スタイルでの推定。図の縮尺により変動。
- 文字コード：UTF-8
- 含む機能：requirement、packet、table
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. requirementはR01/R02の2要件とcard1要素、satisfies2関係。
2. packetは8/8/16/32ビットの4欄、最終位置63。
3. 末尾 D12-END が本文の後に残る。

補足：同梱Mermaidによる構文検査のみ実施（ラベルのサニタイザーを代替）。SVGの外観・文字寸法・SurimonoのmacOSページ割りは未検証。

### D13 架空の作業区画 dot 配置

- ファイル：[D13_dot.dot](05_Diagrams/D13_dot.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：dotレイアウト、日本語、循環と交差
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 節点12個と有向辺14本が出る。01 入口と12 引継ぎ完了が読める。
2. graph属性のlayout=dotが選択される。節点の正確な座標は固定しない。
3. 図全体が一枚の用紙内に収まり、最外周の矢印先端が欠けない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D14 架空の作業区画 neato 配置

- ファイル：[D14_neato.dot](05_Diagrams/D14_neato.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：neatoレイアウト、日本語、循環と交差
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 節点12個と有向辺14本が出る。01 入口と12 引継ぎ完了が読める。
2. graph属性のlayout=neatoが選択される。節点の正確な座標は固定しない。
3. 図全体が一枚の用紙内に収まり、最外周の矢印先端が欠けない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D15 架空の作業区画 fdp 配置

- ファイル：[D15_fdp.dot](05_Diagrams/D15_fdp.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：fdpレイアウト、日本語、循環と交差
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 節点12個と有向辺14本が出る。01 入口と12 引継ぎ完了が読める。
2. graph属性のlayout=fdpが選択される。節点の正確な座標は固定しない。
3. 図全体が一枚の用紙内に収まり、最外周の矢印先端が欠けない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D16 架空の作業区画 sfdp 配置

- ファイル：[D16_sfdp.dot](05_Diagrams/D16_sfdp.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：sfdpレイアウト、日本語、循環と交差
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 節点12個と有向辺14本が出る。01 入口と12 引継ぎ完了が読める。
2. graph属性のlayout=sfdpが選択される。節点の正確な座標は固定しない。
3. 図全体が一枚の用紙内に収まり、最外周の矢印先端が欠けない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D17 架空の作業区画 circo 配置

- ファイル：[D17_circo.dot](05_Diagrams/D17_circo.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：circoレイアウト、日本語、循環と交差
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 節点12個と有向辺14本が出る。01 入口と12 引継ぎ完了が読める。
2. graph属性のlayout=circoが選択される。節点の正確な座標は固定しない。
3. 図全体が一枚の用紙内に収まり、最外周の矢印先端が欠けない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D18 架空の作業区画 twopi 配置

- ファイル：[D18_twopi.dot](05_Diagrams/D18_twopi.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：twopiレイアウト、日本語、循環と交差
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 節点12個と有向辺14本が出る。01 入口と12 引継ぎ完了が読める。
2. graph属性のlayout=twopiが選択される。節点の正確な座標は固定しない。
3. 図全体が一枚の用紙内に収まり、最外周の矢印先端が欠けない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D19 架空の作業区画 osage 配置

- ファイル：[D19_osage.dot](05_Diagrams/D19_osage.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：osageレイアウト、日本語、クラスター
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 受入・保存・返却の3クラスター名が表示され、各3項目・計9節点・辺0本がある。
2. 紙棚・布棚・模型棚を含む9節点の日本語ラベルが全て見える。座標や矩形の面積比は固定しない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D20 架空の作業区画 patchwork 配置

- ファイル：[D20_patchwork.dot](05_Diagrams/D20_patchwork.dot)
- 形式：Graphviz
- ページ：**1**。独立した図1件。用紙内縮小を想定。
- 文字コード：UTF-8
- 含む機能：patchworkレイアウト、日本語、クラスター
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 9節点を3領域へ分けた矩形図。辺は0本。受入・保存・返却のクラスター名は同梱エンジンの出力では表示されない。
2. 紙棚・布棚・模型棚のラベルが見え、面積は8:4:6の重みに対応する。面積はデータの重みであって実寸ではない。

補足：Graphvizの座標・回転はエンジン版や文字寸法で変わる。

### D21 引継ぎの会話と活動

- ファイル：[D21_handoff.puml](05_Diagrams/D21_handoff.puml)
- 形式：PlantUML
- ページ：**3**。独立ファイル内のstart/endブロック3件。実装は各図を別ページに配置。
- 文字コード：UTF-8
- 含む機能：sequence、activity、usecase
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 独立した3図が別ページに置かれる。図順は会話→活動→ユースケース。
2. 会話に閲覧者・受付・貸出札の3主体とalt2分岐。活動に分岐後の合流がある。
3. ユースケースは3個、人物は2人。

補足：外部include/スプライト/theme指定なし。各図の日本語ラベルはアプリのフォント環境に依存。

### D22 架空目録の型と配置

- ファイル：[D22_structure.puml](05_Diagrams/D22_structure.puml)
- 形式：PlantUML
- ページ：**3**。独立ファイル内のstart/endブロック3件。実装は各図を別ページに配置。
- 文字コード：UTF-8
- 含む機能：class、object、component、deployment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 3図が別ページ。型は箱・資料・点検の3個、オブジェクトはK-07/N-12/C-04。
2. 配置図は閲覧室・保管室の2ノード、目録のデータベース形状を含む。

補足：外部include/スプライト/theme指定なし。各図の日本語ラベルはアプリのフォント環境に依存。

### D23 保管状態と展示の分解

- ファイル：[D23_state_tree.puml](05_Diagrams/D23_state_tree.puml)
- 形式：PlantUML
- ページ：**3**。独立ファイル内のstart/endブロック3件。実装は各図を別ページに配置。
- 文字コード：UTF-8
- 含む機能：state、mindmap、wbs
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 3図が別ページ。状態図は4状態と再点検の戻り矢印。
2. mindmapは10節点、WBSは7節点。末端「試し刷り」が欠けない。

補足：外部include/スプライト/theme指定なし。各図の日本語ラベルはアプリのフォント環境に依存。

### D24 架空の展示予定と記録構造

- ファイル：[D24_data_schedule.puml](05_Diagrams/D24_data_schedule.puml)
- 形式：PlantUML
- ページ：**3**。独立ファイル内のstart/endブロック3件。実装は各図を別ページに配置。
- 文字コード：UTF-8
- 含む機能：gantt、json、salt
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 3図が別ページ。工程は原稿4日・図の照合3日・試し刷り2日。
2. JSON図にF-01の12件とF-02の8件、公開済false。saltに未選択チェックと2ボタン。

補足：外部include/スプライト/theme指定なし。各図の日本語ラベルはアプリのフォント環境に依存。

---

## 06_Notebooks（4本）

### N01 六区画の帳票回収ノート

- ファイル：[N01_saved_mime_outputs.ipynb](06_Notebooks/N01_saved_mime_outputs.ipynb)
- 形式：ipynb
- ページ：**4〜6**。A4概算。Surimonoでの実表示は未検証。
- 文字コード：UTF-8 (JSON)
- 含む機能：notebook、saved-output、html-table、png、svg、latex、toc
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. stdoutに「合計: 120」「平均: 20.0」がある。
2. 表1は見出し3列、本文6区画、合計120・留保3。
3. PNGの棒は6本で区画6の30が最大。SVGは3箱、2本の矢印、留保3の注記。
4. 式は120−3＝117と表示され、コードを実行せずに読める。

補足： nbformat 4.5。セルと保存済み出力の構造を検証。画像を含む出力・添付は、画像データまたはSVG XMLの読取りも確認。Surimonoでのレンダリングは未実施。

### N02 浮標の配置と保存された計算

- ファイル：[N02_matrix_raw_markdown.ipynb](06_Notebooks/N02_matrix_raw_markdown.ipynb)
- 形式：ipynb
- ページ：**3〜5**。A4概算。Surimonoでの実表示は未検証。
- 文字コード：UTF-8 (JSON)
- 含む機能：notebook、matrix、raw-cell、saved-output、markdown-output、math
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 列合計は[6, 6, 6, 6]、色別合計は[6, 8, 10]、総数24。
2. 3行4列の行列の右上は0、右下は4。
3. Markdown出力に「判定結果」と比較表2行がある。
4. rawセルのRAW 保管メモとA[0][3] = 0が等幅文字で残る。

補足： nbformat 4.5。セルと保存済み出力の構造を検証。画像を含む出力・添付は、画像データまたはSVG XMLの読取りも確認。Surimonoでのレンダリングは未実施。

### N03 紙に残す運転記録

- ファイル：[N03_errors_visibility_terminal.ipynb](06_Notebooks/N03_errors_visibility_terminal.ipynb)
- 形式：ipynb
- ページ：**4〜6**。A4概算。Surimonoでの実表示は未検証。
- 文字コード：UTF-8 (JSON)
- 含む機能：notebook、stderr、ansi、error-output、hide-input、hide-output、remove-cell、widget-fallback
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ZeroDivisionErrorとdivision by zeroが出力として表示される。次のセルの平均は22.0。
2. HIDE_INPUT_OKとJUPYTER_SOURCE_HIDDEN_OKは結果側に残る。
3. HIDE_OUTPUT_SENTINELはコード内には存在するが出力欄にはない。REMOVE_CELL_SENTINELはコードも出力もない。
4. 警告文にANSI制御文字が残らない。対話型出力の案内と「校正点は3個」の代替説明が出る。

補足： nbformat 4.5。セルと保存済み出力の構造を検証。画像を含む出力・添付は、画像データまたはSVG XMLの読取りも確認。Surimonoでのレンダリングは未実施。

### N04 雲織工房の多言語記録

- ファイル：[N04_attachments_languages_footnotes.ipynb](06_Notebooks/N04_attachments_languages_footnotes.ipynb)
- 形式：ipynb
- ページ：**4〜7**。A4概算。Surimonoでの実表示は未検証。
- 文字コード：UTF-8 (JSON)
- 含む機能：notebook、attachment、multilingual、rtl、emoji、footnote、duplicate-headings、long-path
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 添付PNGに6本の棒があり、試作合計は135、最大28、最小17。
2. 10言語の見出しと文章が順にある。アラビア語・ヘブライ語には125とA-03が混在する。
3. 独立した2セルの脚注1がそれぞれ注記A・注記Bに対応し、参照先が混ざらない。
4. 長いパスの末尾specimen-summary-final.txtまで欠けず、全角ＬＯＴと半角LOTを区別できる。

補足： nbformat 4.5。セルと保存済み出力の構造を検証。画像を含む出力・添付は、画像データまたはSVG XMLの読取りも確認。Surimonoでのレンダリングは未実施。

---

## 07_Word_PDF（8本）

### P01 霧舟の観測記録

- ファイル：[P01_bookmarks_internal_links.pdf](07_Word_PDF/P01_bookmarks_internal_links.pdf)
- 形式：pdf
- ページ：**8**。PDFの実ページ数。原寸混在は別記。
- 文字コード：binary
- 含む機能：pdf、bookmarks、internal-links、roman-headings、appendix、eight-pages
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 実体は8ページ、すべてA4縦。しおりは10項目で本文と付録を含む2階層。
2. 1ページ目の7個の目次リンクは2〜8ページへ移動する。各本文ページの戻るリンクは1ページ目へ戻る。
3. 8ページ目の下部にFINAL-BOOKMARK-PDF-ENDがある。
4. リンク注釈は計14個で、外部URLを持つ注釈はない。

### P02 六種類の用紙を混ぜた記録

- ファイル：[P02_mixed_paper_sizes.pdf](07_Word_PDF/P02_mixed_paper_sizes.pdf)
- 形式：pdf
- ページ：**6**。PDFの実ページ数。原寸混在は別記。
- 文字コード：binary
- 含む機能：pdf、mixed-size、mixed-orientation、A3、A4、A5、bookmarks
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ページ順はA4縦→A4横→A5縦→A5横→A3縦→A3横の6ページ。
2. 各ページの円は縦横同じ直径で、楕円に伸びない。
3. 青枠の四辺とNW・NE・SW・SEがすべて見える。
4. ページ寸法はそれぞれ約595×842、842×595、420×595、595×420、842×1191、1191×842 pt。

補足：A4換算枚数ではなく物理6ページ。混在寸法を保ったままの閲覧・面付け確認用。

### P03 横向き十列表の記録

- ファイル：[P03_landscape_ten_columns.pdf](07_Word_PDF/P03_landscape_ten_columns.pdf)
- 形式：pdf
- ページ：**4**。PDFの実ページ数。原寸混在は別記。
- 文字コード：binary
- 含む機能：pdf、landscape、wide-table、bookmarks
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 4ページともA4横で回転属性による縦原稿の代用ではない。
2. 各ページは10列×10行の表で、右端見出しは条件10。
3. 本文9行の最後のセルは1-9-10、2-9-10、3-9-10、4-9-10。
4. 各ページ下部にLANDSCAPE-1-END〜LANDSCAPE-4-ENDがある。

### P04 境界と切り取りの確認

- ファイル：[P04_crop_boundaries_footer.pdf](07_Word_PDF/P04_crop_boundaries_footer.pdf)
- 形式：pdf
- ページ：**5**。PDFの実ページ数。原寸混在は別記。
- 文字コード：binary
- 含む機能：pdf、cropbox、boundary、footer、export-regression
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 5ページ中、3ページ目だけCropBoxがMediaBoxから各辺20pt内側。赤い外枠が見えないのは原本の意図した切り取り。
2. すべてのページで青い内枠、四隅のラベル、PAGE-n-BOTTOM-SENTINELが残る。
3. 5ページ目にFINAL-PDF-FOOTER-ENDがある。
4. Surimonoの表示用切り取りを変更後、「読むためのPDF」等の出力と原本を比較する。原本のCropBoxとアプリの表示用切り取りは別条件として記録する。

補足：3ページの外枠非表示だけが意図した差。本文が欠けることは期待しない。

### W01 灯窓工房への試料返却のお願い

- ファイル：[W01_return_letter.docx](07_Word_PDF/W01_return_letter.docx)
- 形式：docx
- ページ：**1**。A4、LibreOffice参考組版 1ページ。Surimono再組版のページ数は未検証。
- 文字コード：binary
- 含む機能：docx、letter、one-page、table
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 表はTK-01・TK-02・TK-03の3行で、数量12冊・8枚・15袋。
2. 本文の返却期限は水月20日。宛先と署名が省略されない。
3. 原稿はA4 1ページ。Surimonoでは本文と表の保持を優先して確認する。

### W02 雨音文庫の移架検討会議

- ファイル：[W02_minutes_three_pages.docx](07_Word_PDF/W02_minutes_three_pages.docx)
- 形式：docx
- ページ：**3**。A4、LibreOffice参考組版 3ページ。Surimono再組版のページ数は未検証。
- 文字コード：binary
- 含む機能：docx、minutes、page-break、numbered-list、bullet-list、headings、tables
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 見出し1から7が順番にあり、番号付き手順は4項目、停止条件は3項目。
2. 状態表は未着手・照合待ち・照合済み・保留の4行。
3. 原稿の明示改ページで第3節と第5節が新しいページから始まる。
4. 最後に移動前24箱と移動後の合計を照合する文章がある。

### W03 雲織工房の試作記録改善報告

- ファイル：[W03_ten_section_report.docx](07_Word_PDF/W03_ten_section_report.docx)
- 形式：docx
- ページ：**11**。A4、LibreOffice参考組版 11ページ。Surimono再組版のページ数は未検証。
- 文字コード：binary
- 含む機能：docx、long-report、page-break、headings、image、caption、table、appendix
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 第1節から第10節まで原稿が異なり、節末にREPORT-01-ENDからREPORT-10-ENDが一度ずつある。
2. 第8節の図1は6本の棒、値19・23・17・28・22・26、合計135。
3. 各節の見出しと「判断の理由」が章ナビゲーションに残る。
4. 第10節は付録の点検表。節番号や改ページの前後で本文が落ちない。

### W04 蒼砂倉の容器点検台帳

- ファイル：[W04_long_table_footnote.docx](07_Word_PDF/W04_long_table_footnote.docx)
- 形式：docx
- ページ：**5**。A4、LibreOffice参考組版 5ページ。Surimono再組版のページ数は未検証。
- 文字コード：binary
- 含む機能：docx、long-table、repeated-header、row-split、footnote、caption
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 本文行はS-001からS-072まで72行で、要再確認が8件・確認済みが64件。
2. S-014・S-036・S-054の長い備考の末尾がROW-LONG-ENDで終わる。
3. Wordの表先頭行には繰り返し設定があり、参考レンダリングで次ページにも見出しが出る。Surimonoでの見出し再配置も確認対象。
4. 真のfootnoteReferenceとfootnotes.xmlがあり、注1に「9の倍数の番号8件」が表示される。Surimonoでは注の配置をアプリ側仕様と比較する。
5. 参考のLibreOffice組版ではS-014の備考が1→2ページに連続し、脚注1は1ページ下部、表見出しは全5ページに反復する。Surimonoのページ位置は未確定。

---

## 08_Data_Text_Code（43本）

### T01 16列の架空収蔵箱台帳

- ファイル：[T01_wide_inventory.csv](08_Data_Text_Code/T01_wide_inventory.csv)
- 形式：CSV
- ページ：**3〜6**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：csv、wide-table、16-columns、crlf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. ヘッダー16列とデータ36行。左端は区画、右端は備考。
2. K-001〜K-036が各1回。横幅の収まり方を変更しても列がずれない。

### T02 144行の点検記録

- ファイル：[T02_many_rows.csv](08_Data_Text_Code/T02_many_rows.csv)
- 形式：CSV
- ページ：**7〜12**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：csv、long-table、144-rows、page-boundary
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. データはP-001〜P-144の144行。
2. P-011は保留、P-144は良好。改ページ前後で行番号が飛んだり重複したりしない。
3. 見出しの反復の有無を記録し、行の途中にある文字が消えない。

### T03 引用符とセル内改行の台帳

- ファイル：[T03_quotes_newlines.csv](08_Data_Text_Code/T03_quotes_newlines.csv)
- 形式：CSV
- ページ：**4〜8**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：csv、quoted-newline、escaped-quote、empty-cell、long-cell
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. データ32行・5列。Q-01のコメントは3行でも1セルであり、次行の札番号に混入しない。
2. 題名の二重引用符とコメント中のカンマが残る。最終列は全行空欄。

### T04 カンマの多いタブ区切り台帳

- ファイル：[T04_tabs_and_commas.tsv](08_Data_Text_Code/T04_tabs_and_commas.tsv)
- 形式：TSV
- ページ：**5〜9**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：tsv、commas-in-cell、long-path
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. データ64行・4列。1,200は1セルで、カンマ区切りとして分割されない。
2. 末尾の架空区画64と76800相当の表記76,800、長いパスが表示される。

### T05 入れ子のある目録データ

- ファイル：[T05_catalog.json](08_Data_Text_Code/T05_catalog.json)
- 形式：JSON
- ページ：**5〜8**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：json、nested、unicode、null、boolean
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. boxesは18項目。J-001からJ-018までがある。
2. 文字列の`\n`・`\"`はソースとして表示され、構造が勝手に展開/実行されない。最後の値はJSON-END。

### T06 一行一件の架空履歴

- ファイル：[T06_events.jsonl](08_Data_Text_Code/T06_events.jsonl)
- 形式：JSON Lines
- ページ：**4〜8**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：jsonl、72-records、long-line
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 物理行72本、各行が独立したJSONオブジェクト。seqは1〜72。
2. seq13のokはfalse。途中の折返しを行の追加と混同しない。

### T07 アンカーと複数行文字列の展示計画

- ファイル：[T07_plan.yaml](08_Data_Text_Code/T07_plan.yaml)
- 形式：YAML
- ページ：**3〜5**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：yaml、anchor、alias、folded、literal
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. アンカー&defaultsと別名*defaults、>-/|-のブロックが原文で残る。
2. sections16件、最終行はlast: YAML-END。

### T08 配列テーブルを持つ紙面設定

- ファイル：[T08_layout.toml](08_Data_Text_Code/T08_layout.toml)
- 形式：TOML
- ページ：**3〜5**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：toml、array-table、inline-table、multiline-string
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. `[[sections]]`が16個、idはSC-01〜SC-16。
2. 小数18.5・false・インラインテーブルと複数行文字列を欠落なく表示。

### T09 名前空間とCDATAの目録

- ファイル：[T09_archive.xml](08_Data_Text_Code/T09_archive.xml)
- 形式：XML
- ページ：**3〜5**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：xml、namespace、cdata、entity
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. boxが18要素。`&amp;`とCDATAは原文の記法として表示。
2. 外部DTDなし。最後のXML-ENDと閉じタグがある。

### T10 日本語とインデントを含む作業ログ

- ファイル：[T10_process.log](08_Data_Text_Code/T10_process.log)
- 形式：Log
- ページ：**4〜8**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：log、timestamps、indent、long-path
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. seq001〜120に欠番なし。追加のdetail行を1レコードと誤認しない。
2. seq017はWARN。最終END seq=120が残る。

### T11 優先度付きの架空貸出待ち行列

- ファイル：[queue.py](08_Data_Text_Code/code/queue.py)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、python、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はpythonとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T11-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T12 凍結した貸出札の訂正履歴

- ファイル：[register.rb](08_Data_Text_Code/code/register.rb)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、ruby、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はrubyとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T12-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T13 用紙の向きと余白の計算

- ファイル：[Packing.swift](08_Data_Text_Code/code/Packing.swift)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、swift、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はswiftとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T13-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T14 区間が重ならない閲覧予約

- ファイル：[reservation.js](08_Data_Text_Code/code/reservation.js)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、javascript、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はjavascriptとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T14-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T15 判別可能な状態で読む引継ぎ

- ファイル：[workflow.ts](08_Data_Text_Code/code/workflow.ts)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、typescript、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はtypescriptとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T15-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T16 架空書庫の最短経路

- ファイル：[paths.go](08_Data_Text_Code/code/paths.go)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、go、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はgoとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T16-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T17 枚数の不足を型で表す台帳

- ファイル：[inventory.rs](08_Data_Text_Code/code/inventory.rs)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、rust、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はrustとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T17-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T18 接頭辞で探す札の索引

- ファイル：[LabelIndex.java](08_Data_Text_Code/code/LabelIndex.java)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、java、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はjavaとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T18-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T19 連続する受入時刻のまとめ

- ファイル：[Windows.kt](08_Data_Text_Code/code/Windows.kt)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、kotlin、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はkotlinとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T19-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T20 札番号の小さな検査値

- ファイル：[checksum.c](08_Data_Text_Code/code/checksum.c)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、c、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はcとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T20-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T21 棚の重さを分ける小さな配置法

- ファイル：[shelves.cpp](08_Data_Text_Code/code/shelves.cpp)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、cpp、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はcppとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T21-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T22 版を前提にした架空目録の更新

- ファイル：[Revision.cs](08_Data_Text_Code/code/Revision.cs)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、csharp、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はcsharpとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T22-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T23 資料数をまとめる小さな収蔵表

- ファイル：[Archive.m](08_Data_Text_Code/code/Archive.m)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、objectivec、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はobjectivecとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T23-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T24 重複しない受領札の並べ替え

- ファイル：[receipts.php](08_Data_Text_Code/code/receipts.php)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、php、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はphpとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T24-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T25 架空の札を標準出力に並べる

- ファイル：[labels.sh](08_Data_Text_Code/code/labels.sh)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、shell、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はshellとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T25-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T26 仮受領札の順番を戻す

- ファイル：[stack.lua](08_Data_Text_Code/code/stack.lua)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、lua、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はluaとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T26-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T27 架空点検値の分位点

- ファイル：[summary.r](08_Data_Text_Code/code/summary.r)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、r、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はrとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T27-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T28 区画間の架空の移動量

- ファイル：[balances.jl](08_Data_Text_Code/code/balances.jl)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、julia、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はjuliaとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T28-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T29 架空札の二分探索木

- ファイル：[ReceiptTree.hs](08_Data_Text_Code/code/ReceiptTree.hs)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、haskell、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はhaskellとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T29-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T30 保管室ごとの集計問い合わせ

- ファイル：[inventory.sql](08_Data_Text_Code/code/inventory.sql)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、sql、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はsqlとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T30-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T31 架空閲覧札の印刷規則

- ファイル：[paper.css](08_Data_Text_Code/code/paper.css)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、css、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 言語はcssとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T31-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T32 架空貸出札の絞込み画面

- ファイル：[ReceiptList.vue](08_Data_Text_Code/code/ReceiptList.vue)
- 形式：Source code
- ページ：**2〜4**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：source-code、vue、syntax-highlight、long-line、unicode-comment
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. VueはHTML系の色分けとして読み分ける。
2. 日本語コメントと文字列が残り、末尾識別子 T32-END がある。
3. 行番号をONにした場合、折返し行を新たなソース行と混同しない。

補足：表示用のコード例。全言語のコンパイル/実行は未実施。閲覧に実行は不要。

### T33 拡張子なしの組立規則

- ファイル：[Makefile](08_Data_Text_Code/named/Makefile)
- 形式：Makefile
- ページ：**1〜2**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：extensionless、makefile、tabs、variables
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. Makefileと認識し、レシピ先頭のタブが残る。
2. $(PAPER)・$@・define/endefをソースとして表示。END-MAKEFILEが末尾。

### T34 拡張子なしのファイル配置例

- ファイル：[Dockerfile](08_Data_Text_Code/named/Dockerfile)
- 形式：Dockerfile
- ページ：**1〜2**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：extensionless、dockerfile、multistage
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. FROMが2回、COPY --from=packageが1回。
2. Dockerfile用の色分け。末尾END-DOCKERFILE。

補足：表示だけを対象とする。COPY元は架空の構文例でビルド用途ではない。

### T35 拡張子なしの架空利用案内

- ファイル：[LICENSE](08_Data_Text_Code/named/LICENSE)
- 形式：Plain text
- ページ：**1〜2**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：extensionless、prose、headings
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 5節の見出しと段落が原文どおり。
2. LICENSEは散文として扱い、末尾LICENSE-FICTION-ENDが読める。

### T36 例示専用の環境設定

- ファイル：[.env.example](08_Data_Text_Code/named/.env.example)
- 形式：INI
- ページ：**1〜2**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：dotfile、env、quoted-values、empty-value
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. .env.exampleはINI系として認識される。OPTIONAL_NOTEは空のまま。
2. 文字列の引用符と全角記号、末尾END-ENV-EXAMPLEを保つ。

### T37 朝の紙札

- ファイル：[T37_utf8.txt](08_Data_Text_Code/encoding/T37_utf8.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8
- 含む機能：encoding、utf8、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「朝の紙札」が文字化けせず、8節が順に表示される。
2. BOMなしの原稿を読み、最後のUTF8-ENDが読める。
3. 引用符、括弧、全角と半角を欠落なく読む。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

### T38 夕方の返却札

- ファイル：[T38_utf8_bom.txt](08_Data_Text_Code/encoding/T38_utf8_bom.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-8 BOM
- 含む機能：encoding、utf8_bom、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「夕方の返却札」が文字化けせず、8節が順に表示される。
2. 冒頭BOMが可視文字にならず、最後のBOM8-ENDが読める。
3. 引用符、括弧、全角と半角を欠落なく読む。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

### T39 雨の日の閲覧室

- ファイル：[T39_utf16le.txt](08_Data_Text_Code/encoding/T39_utf16le.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-16 LE BOM
- 含む機能：encoding、utf16le、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「雨の日の閲覧室」が文字化けせず、8節が順に表示される。
2. 冒頭BOMが可視文字にならず、最後のLE16-ENDが読める。
3. UTF-16をバイナリとして拒否せず、引用符・括弧・全角と半角を保つ。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

### T40 月初めの仮台帳

- ファイル：[T40_utf16be.txt](08_Data_Text_Code/encoding/T40_utf16be.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：UTF-16 BE BOM
- 含む機能：encoding、utf16be、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「月初めの仮台帳」が文字化けせず、8節が順に表示される。
2. 冒頭BOMが可視文字にならず、最後のBE16-ENDが読める。
3. UTF-16をバイナリとして拒否せず、引用符・括弧・全角と半角を保つ。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

### T41 布見本の仕分け

- ファイル：[T41_shift_jis.txt](08_Data_Text_Code/encoding/T41_shift_jis.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：Shift_JIS
- 含む機能：encoding、shift_jis、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「布見本の仕分け」が文字化けせず、8節が順に表示される。
2. BOMなしの原稿を読み、最後のSJIS-ENDが読める。
3. Shift_JIS/EUC-JPの仮名と全角文字を文字化けさせない。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

### T42 木箱の巡回点検

- ファイル：[T42_euc_jp.txt](08_Data_Text_Code/encoding/T42_euc_jp.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：EUC-JP
- 含む機能：encoding、euc_jp、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「木箱の巡回点検」が文字化けせず、8節が順に表示される。
2. BOMなしの原稿を読み、最後のEUCJP-ENDが読める。
3. Shift_JIS/EUC-JPの仮名と全角文字を文字化けさせない。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

### T43 週末の引継ぎ便

- ファイル：[T43_iso2022jp.txt](08_Data_Text_Code/encoding/T43_iso2022jp.txt)
- 形式：Plain text
- ページ：**2〜3**。A4標準スタイルの推定。折返し・コードの行番号・文字サイズで変動。
- 文字コード：ISO-2022-JP
- 含む機能：encoding、iso2022jp、japanese、fullhalf
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 題名「週末の引継ぎ便」が文字化けせず、8節が順に表示される。
2. BOMなしの原稿を読み、最後のISO2022-ENDが読める。
3. ISO-2022-JPのエスケープ列を文字として見せず、仮名を保つ。

補足：符号化の正当性と往復一致を作成時に確認。実機の自動判定は検証対象。

---

## 09_HTML_Images（12本）

### H01 箱を開けずに内容を伝える札の設計

- ファイル：[H01_print_css_report.html](09_HTML_Images/H01_print_css_report.html)
- 形式：HTML
- ページ：**11〜14**。A4想定の設計値。Surimonoでの印刷CSS適用・余白・本文幅により変動。
- 文字コード：UTF-8
- 含む機能：print-css、ten-chapters、page-break、tables、svg、alpha
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 表紙の後に10章。各章を改ページするCSSがあり、章末H01-C01〜C10が各1回ある。
2. 図1は6形状、図2は3円。表は3個で各3データ行。
3. 画面用の「最後の章へ」は印刷CSS適用時に非表示。

参照先：`09_HTML_Images/assets/transparent.png`、`09_HTML_Images/assets/geometry.svg`。

補足：外部script/link/画像取得なし。ブラウザー/Surimonoでの実ページ数は未実測。

### H02 返却札の照合方法を決める議事録

- ファイル：[H02_unstyled_minutes.html](09_HTML_Images/H02_unstyled_minutes.html)
- 形式：HTML
- ページ：**2〜4**。A4想定の設計値。Surimonoでの印刷CSS適用・余白・本文幅により変動。
- 文字コード：UTF-8
- 含む機能：no-css、semantic-html、internal-link、blockquote
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. style属性、style要素、外部CSSを持たないHTML。
2. 本文8節と担当3件。内部リンク「決定事項へ」の移動先は第7節。
3. H02-ENDまで残り、引用と本文の区別が分かる。

補足：外部script/link/画像取得なし。ブラウザー/Surimonoでの実ページ数は未実測。

### H03 箱の向きをそろえた日

- ファイル：[H03_article_noise.html](09_HTML_Images/H03_article_noise.html)
- 形式：HTML
- ページ：**3〜6**。A4想定の設計値。Surimonoでの印刷CSS適用・余白・本文幅により変動。
- 文字コード：UTF-8
- 含む機能：article、noise、cookie-mock、ad-mock、cleanup
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 除去なしでAD-TOP・AD-MID・COOKIE-NOISE・FOOTER-NOISEと本文6節が存在する。
2. 広告/Cookie/関連欄を対象にノイズ除去したとき、本文A01〜A06とARTICLE-END-063が残る。
3. ボタンは見本で、JavaScript・Cookie処理・ネットワーク取得を持たない。

補足：外部script/link/画像取得なし。ブラウザー/Surimonoでの実ページ数は未実測。

### H04 架空の展示箱の点検表

- ファイル：[H04_tables.html](09_HTML_Images/H04_tables.html)
- 形式：HTML
- ページ：**7〜12**。A4想定の設計値。Surimonoでの印刷CSS適用・余白・本文幅により変動。
- 文字コード：UTF-8
- 含む機能：wide-table、long-table、tall-row、repeat-header、page-boundary
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 表1は12列×12データ行。表2はR-001〜R-072。
2. 表3のHIGH-ROWセルは16段落。分割されても16段落とAFTER-HIGHが欠けたり重複したりしない。
3. 表2の見出し行が継続ページでも読める。長い行を1ページへ収められない場合の分割を観察する。

補足：外部script/link/画像取得なし。ブラウザー/Surimonoでの実ページ数は未実測。

### H05 見出しと余白を確かめる架空の記入票

- ファイル：[H05_heading_boundaries.html](09_HTML_Images/H05_heading_boundaries.html)
- 形式：HTML
- ページ：**4〜6**。A4想定の設計値。Surimonoでの印刷CSS適用・余白・本文幅により変動。
- 文字コード：UTF-8
- 含む機能：heading-boundary、ruby-free、rtl、math-in-heading、code-in-heading、link-in-heading、tall-image、appendix
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 180mmの記入欄の次に見出しと説明段落があり、見出しだけを孤立させない。
2. 縦長図は区間01〜24。アラビア語A-12とヘブライ語B-24の数字順を確認。
3. 見出し内のcode・上付き2・リンク・注記を含めた目次/現在章の表示を観察する。
4. コード欄はif、note代入、閉じ括弧、H05-CODE-ENDの4行。付録のH05-ENDが最後にある。
5. 長いURLは表示用文字列で、自動取得しない。

参照先：`09_HTML_Images/assets/tall.png`。

補足：外部script/link/画像取得なし。ブラウザー/Surimonoでの実ページ数は未実測。

### H06 縦長の二十四区間

- ファイル：[H06_tall.png](09_HTML_Images/H06_tall.png)
- 形式：PNG
- ページ：**1**。単独画像1枚。用紙に合わせた配置。
- 文字コード：binary
- 含む機能：tall、600x2400
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 600×2400 px。区間01〜24、外周の赤枠4辺が残る。

補足：画素数とファイル実体を検証。形状・文字は検査用に新規作図。

### H07 横長の十二検査列

- ファイル：[H07_wide.jpg](09_HTML_Images/H07_wide.jpg)
- 形式：JPEG
- ページ：**1**。単独画像1枚。用紙に合わせた配置。
- 文字コード：binary
- 含む機能：wide、2400x600
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 2400×600 px。検査01〜12、右端Lを含む見出しと12列が残る。

補足：画素数とファイル実体を検証。形状・文字は検査用に新規作図。

### H08 小さな市松見本

- ファイル：[H08_small.webp](09_HTML_Images/H08_small.webp)
- 形式：WebP
- ページ：**1**。単独画像1枚。用紙に合わせた配置。
- 文字コード：binary
- 含む機能：small、96x64、lossless
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 96×64 px、12列×8行の市松。赤い1px外枠がある。

補足：画素数とファイル実体を検証。形状・文字は検査用に新規作図。

### H09 透明な三円

- ファイル：[H09_transparent.png](09_HTML_Images/H09_transparent.png)
- 形式：PNG
- ページ：**1**。単独画像1枚。用紙に合わせた配置。
- 文字コード：binary
- 含む機能：alpha、800x800
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 800×800 px RGBA。四隅のalpha=0、3円と説明文字がある。
2. 白い紙に置いたとき黒い矩形や市松背景を描かない。

補足：画素数とファイル実体を検証。形状・文字は検査用に新規作図。

### H10 六つのベクター形状

- ファイル：[H10_geometry.svg](09_HTML_Images/H10_geometry.svg)
- 形式：SVG
- ページ：**1**。単独画像1枚。用紙に合わせた配置。
- 文字コード：UTF-8
- 含む機能：vector、gradient、curve、evenodd
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 760×440のviewBox。6形状と端点A/Z。
2. 右下の窓形は中央が抜け、曲線・グラデーション・日本語を保持。

補足：画素数とファイル実体を検証。形状・文字は検査用に新規作図。

### H11 五枚の画像をまとめた画像束

- ファイル：[H11_image_bundle.zip](09_HTML_Images/H11_image_bundle.zip)
- 形式：Image ZIP
- ページ：**5**。画像の束を1画像1ページで開いたときの枚数。
- 文字コード：binary
- 含む機能：PNG/JPEG/WebP/SVG、複数画像、日本語ファイル名
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 画像5枚を読み、README.txtを画像として数えない。
2. 並びは01→02→03→04→05。
3. 並べ替え後のPDF書き出しと印刷の順序が画面と一致する。

補足：ZIPのCRC/重複/パスを検証。展開せず画像束として開く。

### H12 階層と自然順を確認する画像束

- ファイル：[H12_image_bundle.zip](09_HTML_Images/H12_image_bundle.zip)
- 形式：Image ZIP
- ページ：**6**。画像の束を1画像1ページで開いたときの枚数。
- 文字コード：binary
- 含む機能：PNG/JPEG/WebP/SVG、複数画像、日本語ファイル名
- 対応の区分：対応実装あり・実機での表示は未測定

**確認する状態**

1. 画像6枚を読み、README.txtを画像として数えない。
2. chapter-aの1/2/10、chapter-bの01/02/03を全て読み、順序とフォルダー名の扱いを確認。
3. 並べ替え後のPDF書き出しと印刷の順序が画面と一致する。

補足：ZIPのCRC/重複/パスを検証。展開せず画像束として開く。
