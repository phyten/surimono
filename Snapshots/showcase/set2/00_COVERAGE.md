# 対応範囲とソース根拠

基準：[master 995f1bbd971d](https://github.com/phyten/surimono/tree/995f1bbd971dc411aa8a3d2a87294ae5afecb078)。主文書198本。ソースが定義する20形式区分をすべて含む。

| フォルダー | 主文書数 | 主な内容 |
| --- | ---: | --- |
| `01_Markdown` | 18 | 脚注・囲み・文献・子文書・ページ境界・多言語 |
| `02_Org` | 14 | OPTIONS・タスク・属性・CAPTION・局所目次・特殊ブロック |
| `03_LaTeX` | 61 | 54登録クラス＋6会議スタイル＋beamer配布対照 |
| `04_Other_Markup` | 14 | AsciiDoc・Djot・MediaWiki・Quarto・RST・Textile・R Markdown 各2本 |
| `05_Diagrams` | 24 | Mermaid 12文書、Graphviz 8、PlantUML 4 |
| `06_Notebooks` | 4 | 保存済み出力・添付画像・表示制御・多言語 |
| `07_Word_PDF` | 8 | DOCX 4本、PDF 4本 |
| `08_Data_Text_Code` | 43 | データ10、ソース22、拡張子なし等4、文字コード7 |
| `09_HTML_Images` | 12 | HTML 5、画像5、画像ZIP 2 |

## 形式の対応

| ソースの形式区分 | 主文書数 |
| --- | ---: |
| `asciidoc` | 2 |
| `csv` | 4 |
| `djot` | 2 |
| `docx` | 4 |
| `graphviz` | 8 |
| `html` | 5 |
| `image` | 5 |
| `latex` | 61 |
| `markdown` | 30 |
| `mediawiki` | 2 |
| `notebook` | 4 |
| `org` | 14 |
| `pdf` | 4 |
| `plainText` | 39 |
| `plantuml` | 4 |
| `quarto` | 2 |
| `rmarkdown` | 2 |
| `rst` | 2 |
| `textile` | 2 |
| `zipArchive` | 2 |

Mermaidは独立した形式区分ではなくMarkdownの図ブロックとして開く。プログラム・設定ファイルはplainText区分で開き、拡張子・ファイル名・先頭行から言語を判定する。

## LaTeX 登録クラス54件

各クラスの主原稿を一つずつ置いた。題名と本文の論点を個別に作成し、機能の組合せも分けた。54種類は登録表の `unknown` を除く列挙値と照合した。

| クラス | 主原稿 | 主な機能 |
| --- | --- | --- |
| `article` | [L01 浮遊貯水槽の水位読み取り実験](03_LaTeX/01_Books_Reports/L01_article.tex) | AMS 数式 align・cases・行列・省略点・不等号、脚注 8 件と本文の対応、長いセルを含む表、見出し・引用・箇条書き・数式のページ境界 |
| `report` | [L02 乾燥室の棚位置と収容順序の記録](03_LaTeX/01_Books_Reports/L02_report.tex) | 72 行の longtable と継続ヘッダー、input/include による章分割、番号方式の参考文献、境界近くの見出し・数式・コード |
| `book` | [L03 潮紋文庫の収蔵と貸出の手引き](03_LaTeX/01_Books_Reports/L03_book.tex) | 前付け・本文・後付け、7 節点の TikZ 木、著者年方式の文献データ、数式・コード・注・リンクを含む見出し、付録への相互参照 |
| `letter` | [L04 砂灯観測所への展示模型の返却連絡](03_LaTeX/06_Special/L04_letter.tex) | letter 固有の宛名・結語、短文 |
| `amsart` | [L05 A parity bound for colored loop tiles](03_LaTeX/02_Societies/L05_amsart.tex) | 定理・補題・証明、AMS 数式 align・cases・行列・省略点・不等号、番号方式の参考文献、数式・コード・注・リンクを含む見出し、文書と同じフォルダーに置く .bib |
| `amsbook` | [L06 Invariant ledgers for finite branching paths](03_LaTeX/02_Societies/L06_amsbook.tex) | 前付け・本文・後付け、定理・補題・証明、7 節点の TikZ 木、AMS 数式 align・cases・行列・省略点・不等号、付録への相互参照 |
| `amsproc` | [L07 Balanced service in a three-lane cyclic queue](03_LaTeX/02_Societies/L07_amsproc.tex) | 定理・補題・証明、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表、脚注 8 件と本文の対応、AMS proceedings の左側数式番号 |
| `IEEEtran` | [L08 Clockless alarms across a fictional reed-sensor mesh](03_LaTeX/02_Societies/L08_IEEEtran.tex) | 二段をまたぐ図表、listings の行番号と長いコード、PGFPlots 折れ線、番号方式の参考文献、欧文の長語とハイフネーション |
| `llncs` | [L09 Auditable transitions for a fictional parcel automaton](03_LaTeX/02_Societies/L09_llncs.tex) | minted の行番号とコード、定理・補題・証明、TikZ 3×3 行列、著者年方式の文献データ |
| `acmart` | [L10 When shelf labels conceal a repair history](03_LaTeX/02_Societies/L10_acmart.tex) | 二段をまたぐ図表、脚注 8 件と本文の対応、長いセルを含む表、数式・コード・注・リンクを含む見出し、著者年方式の文献データ |
| `elsarticle` | [L11 Reversible color drift in invented porous beads](03_LaTeX/02_Societies/L11_elsarticle.tex) | frontmatter と抄録、PGFPlots 散布図、72 行の longtable と継続ヘッダー、番号方式の参考文献 |
| `ipsj` | [L12 架空文庫における版別の所在記録](03_LaTeX/02_Societies/L12_ipsj.tex) | 和英のタイトル・抄録、listings の行番号と長いコード、長いセルを含む表、番号方式の参考文献 |
| `ieicej` | [L13 断続する光符号の区切り推定](03_LaTeX/02_Societies/L13_ieicej.tex) | 和英のタイトル・抄録、AMS 数式 align・cases・行列・省略点・不等号、PGFPlots 群別棒、脚注 8 件と本文の対応 |
| `ieice` | [L14 A finite code for a fictional mechanical message drum](03_LaTeX/02_Societies/L14_ieice.tex) | TikZ 3×3 行列、listings の行番号と長いコード、AMS 数式 align・cases・行列・省略点・不等号、番号方式の参考文献 |
| `revtex4-2` | [L15 Coupled phase markers in a fictional ring bench](03_LaTeX/02_Societies/L15_revtex4_2.tex) | AMS 数式 align・cases・行列・省略点・不等号、PGFPlots 対数軸、二段をまたぐ図表、番号方式の参考文献 |
| `scrartcl` | [L16 夜灯温室における遮光幕の開閉順](03_LaTeX/01_Books_Reports/L16_scrartcl.tex) | PGFPlots 折れ線、長いセルを含む表、脚注 8 件と本文の対応、数式・コード・注・リンクを含む見出し |
| `scrreprt` | [L17 霧庭貯水池の点検記録の接続](03_LaTeX/01_Books_Reports/L17_scrreprt.tex) | input/include による章分割、意図的に欠落した章の参照、長いセルを含む表、著者年方式の文献データ |
| `scrbook` | [L18 浮丘街の道しるべ設置手順](03_LaTeX/01_Books_Reports/L18_scrbook.tex) | 前付け・本文・後付け、TikZ 3×3 行列、数式・コード・注・リンクを含む見出し、付録への相互参照、片面指定 |
| `memoir` | [L19 折り雲工房の小冊子制作帳](03_LaTeX/01_Books_Reports/L19_memoir.tex) | 前付け・本文・後付け、TikZ 矢印・塗り・曲線、72 行の longtable と継続ヘッダー、脚注 8 件と本文の対応、付録への相互参照 |
| `exam` | [L20 架空の倉庫配列を考える確認問題](03_LaTeX/06_Special/L20_exam_answers.tex) | exam 設問・配点表、解答つきと枠、AMS 数式 align・cases・行列・省略点・不等号、境界近くの見出し・数式・コード |
| `moderncv` | [L21 架空候補者の資料保存職応募資料](03_LaTeX/06_Special/L21_moderncv.tex) | moderncv 固有の職務欄、短文 |
| `beamer` | [L22 星砂工房の工程を見直す対話用スライド](03_LaTeX/06_Special/L22_beamer_overlays.tex) | beamer フレーム、段階表示、二段配置、block・alertblock・exampleblock |
| `jsarticle` | [L23 架空の紙面で読む注の位置と読み順](03_LaTeX/03_Japanese/L23_jsarticle.tex) | 脚注 8 件と本文の対応、ルビ・圏点、数式・コード・注・リンクを含む見出し、AMS 数式 align・cases・行列・省略点・不等号 |
| `jsreport` | [L24 雪窓地区の備蓄箱の更新記録](03_LaTeX/03_Japanese/L24_jsreport.tex) | 72 行の longtable と継続ヘッダー、AMS 数式 align・cases・行列・省略点・不等号、付録への相互参照、脚注 8 件と本文の対応 |
| `jsbook` | [L25 霜輪分室の利用案内と引継ぎ帳](03_LaTeX/03_Japanese/L25_jsbook.tex) | 前付け・本文・後付け、7 節点の TikZ 木、脚注 8 件と本文の対応、付録への相互参照、両面指定 |
| `ltjsarticle` | [L26 七つの節点で表す雨滴分配器](03_LaTeX/03_Japanese/L26_ltjsarticle.tex) | 7 節点の TikZ 木、TikZ calc 内分・加算、TikZ 3×3 行列、TikZ 矢印・塗り・曲線、AMS 数式 align・cases・行列・省略点・不等号 |
| `ltjsreport` | [L27 薄明照度の架空測定を図にする](03_LaTeX/03_Japanese/L27_ltjsreport.tex) | PGFPlots 折れ線、PGFPlots 散布図、PGFPlots 群別棒、PGFPlots 対数軸、PGFPlots 関数曲線 |
| `ltjsbook` | [L28 硝子港の標識語彙と参照帳](03_LaTeX/03_Japanese/L28_ltjsbook.tex) | 前付け・本文・後付け、数式・コード・注・リンクを含む見出し、著者年方式の文献データ、TikZ 3×3 行列、付録への相互参照 |
| `bxjsarticle` | [L29 陶灯の色見本を読み比べる注記](03_LaTeX/03_Japanese/L29_bxjsarticle.tex) | 脚注 8 件と本文の対応、長いセルを含む表、PGFPlots 散布図、ルビ・圏点 |
| `bxjsreport` | [L30 朔棚展示室の環境資料を照合する](03_LaTeX/03_Japanese/L30_bxjsreport.tex) | 親フォルダーの文献データ、意図的に欠落した章の参照、意図的に欠落した画像の参照、同梱画像の参照、番号方式の参考文献 |
| `bxjsbook` | [L31 羽根葉標本の閲覧目録](03_LaTeX/03_Japanese/L31_bxjsbook.tex) | 前付け・本文・後付け、72 行の longtable と継続ヘッダー、同梱画像の参照、数式・コード・注・リンクを含む見出し、付録への相互参照 |
| `jlreq` | [L32 霧灯町の夜話と注釈](03_LaTeX/04_Vertical/L32_jlreq.tex) | 縦組みの数字・括弧・ノンブル、ルビ・圏点、AMS 数式 align・cases・行列・省略点・不等号、脚注 8 件と本文の対応、長いセルを含む表 |
| `jarticle` | [L33 月麦食堂の配膳順序を考える](03_LaTeX/03_Japanese/L33_jarticle.tex) | 長いセルを含む表、listings の行番号と長いコード、AMS 数式 align・cases・行列・省略点・不等号、数式・コード・注・リンクを含む見出し |
| `jreport` | [L34 土珠教室の試作記録](03_LaTeX/03_Japanese/L34_jreport.tex) | 72 行の longtable と継続ヘッダー、PGFPlots 散布図、脚注 8 件と本文の対応、付録への相互参照 |
| `jbook` | [L35 空庭楽団の演奏会進行帳](03_LaTeX/03_Japanese/L35_jbook.tex) | 前付け・本文・後付け、TikZ 3×3 行列、長いセルを含む表、脚注 8 件と本文の対応、付録への相互参照 |
| `ltjarticle` | [L36 雲梯競技の採点規則の試案](03_LaTeX/03_Japanese/L36_ltjarticle.tex) | AMS 数式 align・cases・行列・省略点・不等号、定理・補題・証明、長いセルを含む表、脚注 8 件と本文の対応 |
| `ltjreport` | [L37 羽車回収機の状態遷移の記録](03_LaTeX/03_Japanese/L37_ltjreport.tex) | minted の行番号とコード、TikZ 3×3 行列、72 行の longtable と継続ヘッダー、番号方式の参考文献 |
| `ltjbook` | [L38 遠鐘見張台の聞き書き](03_LaTeX/03_Japanese/L38_ltjbook.tex) | 前付け・本文・後付け、ルビ・圏点、脚注 8 件と本文の対応、著者年方式の文献データ、数式・コード・注・リンクを含む見出し |
| `ujarticle` | [L39 紺畝庭園の分水順序](03_LaTeX/03_Japanese/L39_ujarticle.tex) | PGFPlots 群別棒、TikZ calc 内分・加算、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表 |
| `ujreport` | [L40 星架棚の展示入替え報告](03_LaTeX/03_Japanese/L40_ujreport.tex) | input/include による章分割、同梱画像の参照、72 行の longtable と継続ヘッダー、数式・コード・注・リンクを含む見出し、本文高1.15倍を指定した縦長PNG |
| `ujbook` | [L41 蒼窪探査隊の架空野帳](03_LaTeX/03_Japanese/L41_ujbook.tex) | 前付け・本文・後付け、TikZ 矢印・塗り・曲線、番号方式の参考文献、脚注 8 件と本文の対応、付録への相互参照 |
| `utarticle` | [L42 縦組みで読む白帆路の歩行記録](03_LaTeX/04_Vertical/L42_utarticle.tex) | 縦組みの数字・括弧・ノンブル、ルビ・圏点、脚注 8 件と本文の対応、数式・コード・注・リンクを含む見出し |
| `utreport` | [L43 縦組みの雫原水路調整録](03_LaTeX/04_Vertical/L43_utreport.tex) | 縦組みの数字・括弧・ノンブル、72 行の longtable と継続ヘッダー、AMS 数式 align・cases・行列・省略点・不等号、付録への相互参照 |
| `utbook` | [L44 縦組みの磁葉細工師の物語](03_LaTeX/04_Vertical/L44_utbook.tex) | 縦組みの数字・括弧・ノンブル、前付け・本文・後付け、ルビ・圏点、著者年方式の文献データ、付録への相互参照 |
| `tarticle` | [L45 縦組みの括弧と短い標記の読み合わせ](03_LaTeX/04_Vertical/L45_tarticle.tex) | 縦組みの数字・括弧・ノンブル、長いセルを含む表、AMS 数式 align・cases・行列・省略点・不等号、ルビ・圏点 |
| `treport` | [L46 縦組みの橙庭集会の発言録](03_LaTeX/04_Vertical/L46_treport.tex) | 縦組みの数字・括弧・ノンブル、脚注 8 件と本文の対応、数式・コード・注・リンクを含む見出し、番号方式の参考文献 |
| `tbook` | [L47 縦組みの雲汀四季譚](03_LaTeX/04_Vertical/L47_tbook.tex) | 縦組みの数字・括弧・ノンブル、前付け・本文・後付け、脚注 8 件と本文の対応、ルビ・圏点、数式・コード・注・リンクを含む見出し |
| `ctexart` | [L48 纸桥观察站的合成记录](03_LaTeX/05_Multilingual/L48_ctexart.tex) | 中国語または韓国語本文、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表、PGFPlots 折れ線 |
| `ctexrep` | [L49 霧灣資料室的移轉報告](03_LaTeX/05_Multilingual/L49_ctexrep.tex) | 中国語または韓国語本文、72 行の longtable と継続ヘッダー、TikZ 3×3 行列、付録への相互参照 |
| `ctexbook` | [L50 雲葉書坊的目錄與借閱手冊](03_LaTeX/05_Multilingual/L50_ctexbook.tex) | 中国語または韓国語本文、前付け・本文・後付け、著者年方式の文献データ、長いセルを含む表、付録への相互参照 |
| `oblivoir` | [L51 구름서고의 자료 이동 기록](03_LaTeX/05_Multilingual/L51_oblivoir.tex) | 中国語または韓国語本文、脚注 8 件と本文の対応、AMS 数式 align・cases・行列・省略点・不等号、長いセルを含む表、付録への相互参照 |
| `ltjtarticle` | [L52 縦組みの静読机の配置検討](03_LaTeX/04_Vertical/L52_ltjtarticle.tex) | 縦組みの数字・括弧・ノンブル、TikZ calc 内分・加算、脚注 8 件と本文の対応、長いセルを含む表 |
| `ltjtreport` | [L53 縦組みの遠灯祭準備記録](03_LaTeX/04_Vertical/L53_ltjtreport.tex) | 縦組みの数字・括弧・ノンブル、input/include による章分割、72 行の longtable と継続ヘッダー、数式・コード・注・リンクを含む見出し |
| `ltjtbook` | [L54 縦組みの青砂図録の編集帳](03_LaTeX/04_Vertical/L54_ltjtbook.tex) | 縦組みの数字・括弧・ノンブル、前付け・本文・後付け、同梱画像の参照、著者年方式の文献データ、付録への相互参照 |

## 会議スタイル6系統とbeamer対照

| 系統 | 主原稿 |
| --- | --- |
| `neurips` | [L55 A synthetic entropy budget for lantern scheduling](03_LaTeX/07_Conferences/L55_neurips.tex) |
| `iclr` | [L56 Grammar-constrained routes in a fictional map language](03_LaTeX/07_Conferences/L56_iclr.tex) |
| `icml` | [L57 Uncertainty labels for a fictional tide notebook](03_LaTeX/07_Conferences/L57_icml.tex) |
| `cvpr` | [L58 Occlusion patterns in invented paper-window scenes](03_LaTeX/07_Conferences/L58_cvpr.tex) |
| `acl` | [L59 Reference resolution in an invented bell language](03_LaTeX/07_Conferences/L59_acl.tex) |
| `aaai` | [L60 Reversible plans for a fictional greenhouse cart](03_LaTeX/07_Conferences/L60_aaai.tex) |

通常版 [L22 星砂工房の工程を見直す対話用スライド](03_LaTeX/06_Special/L22_beamer_overlays.tex) と配布版 [L61 星砂工房の工程 配布用対照版](03_LaTeX/06_Special/L61_beamer_handout.tex) は同内容の対照。段階表示、ブロック、二段、配布時に残る内容を比較する。

## 図の対応

| 図エンジン | 含めた種類 | 主文書 |
| --- | --- | --- |
| Mermaid | flowchart・sequence・class・state・ER・gantt・journey・pie・quadrant・mindmap・timeline・gitGraph・C4 Context/Container・sankey・xychart・block・requirement・packet | D01〜D12 |
| Graphviz | dot・neato・fdp・sfdp・circo・twopi・osage・patchwork | D13〜D20 |
| PlantUML | sequence・activity・usecase・class・object・component/deployment・state・mindmap・WBS・gantt・JSON・salt | D21〜D24 |
| TikZ / PGFPlots | calc・木・行列・矢印・塗り・折れ線・散布・群別棒・対数軸・凡例・外部CSV代替 | LaTeXの各原稿。下記タグ対応表を参照 |

D10の日本語Sankeyは意図した未対応入力である。Graphviz/PlantUMLは日本語のラベル、大小の図、長いラベルを含む。座標そのものを版や書体を越えて固定する検査ではない。

## 重点条件の引き当て

| 確認する条件 | 該当する代表原稿 |
| --- | --- | --- |
| ページ・段境界 | [MD12](01_Markdown/12_pagebreak_spellings.md)、[MD13](01_Markdown/13_tall_figure_table_boundary.md)、[MD18](01_Markdown/18_wide_long_cells.md)、[L02](03_LaTeX/01_Books_Reports/L02_report.tex)、[L08](03_LaTeX/02_Societies/L08_IEEEtran.tex)、[L20](03_LaTeX/06_Special/L20_exam_answers.tex)、[W04](07_Word_PDF/W04_long_table_footnote.docx)、[H04](09_HTML_Images/H04_tables.html)、[H05](09_HTML_Images/H05_heading_boundaries.html)、[P04](07_Word_PDF/P04_crop_boundaries_footer.pdf)、[MD03](01_Markdown/03_floating_shelves_report.md)、[MD14](01_Markdown/14_dense_footnotes.md) ほか27本（manifestでタグ検索） |
| 見出し・目次・付録 | [MD03](01_Markdown/03_floating_shelves_report.md)、[MD04](01_Markdown/04_bibliography_same_folder.md)、[MD05](01_Markdown/05_bibliography_child_folder.md)、[MD06](01_Markdown/parent_case/06_bibliography_parent_folder.md)、[MD11](01_Markdown/11_outline_rich_headings.md)、[MD13](01_Markdown/13_tall_figure_table_boundary.md)、[ORG02](02_Org/02_two_page_minutes.org)、[ORG03](02_Org/03_outline_depth.org)、[ORG09](02_Org/09_local_contents.org)、[ORG11](02_Org/11_nine_station_report.org)、[ORG13](02_Org/13_rich_outline.org)、[L01](03_LaTeX/01_Books_Reports/L01_article.tex) ほか38本（manifestでタグ検索） |
| 文献と相互参照 | [MD04](01_Markdown/04_bibliography_same_folder.md)、[MD05](01_Markdown/05_bibliography_child_folder.md)、[MD06](01_Markdown/parent_case/06_bibliography_parent_folder.md)、[MD07](01_Markdown/07_missing_companions.md)、[L02](03_LaTeX/01_Books_Reports/L02_report.tex)、[L03](03_LaTeX/01_Books_Reports/L03_book.tex)、[L05](03_LaTeX/02_Societies/L05_amsart.tex)、[L08](03_LaTeX/02_Societies/L08_IEEEtran.tex)、[L09](03_LaTeX/02_Societies/L09_llncs.tex)、[L10](03_LaTeX/02_Societies/L10_acmart.tex)、[L11](03_LaTeX/02_Societies/L11_elsarticle.tex)、[L12](03_LaTeX/02_Societies/L12_ipsj.tex) ほか18本（manifestでタグ検索） |
| 外部ファイル・親参照・欠落 | [MD06](01_Markdown/parent_case/06_bibliography_parent_folder.md)、[MD07](01_Markdown/07_missing_companions.md)、[MD08](01_Markdown/08_parent_reading_bundle.md)、[MD09](01_Markdown/09_refused_and_missing_include.md)、[ORG12](02_Org/12_external_directives.org)、[L02](03_LaTeX/01_Books_Reports/L02_report.tex)、[L17](03_LaTeX/01_Books_Reports/L17_scrreprt.tex)、[L27](03_LaTeX/03_Japanese/L27_ltjsreport.tex)、[L30](03_LaTeX/03_Japanese/L30_bxjsreport.tex)、[L31](03_LaTeX/03_Japanese/L31_bxjsbook.tex)、[L40](03_LaTeX/03_Japanese/L40_ujreport.tex)、[L53](03_LaTeX/04_Vertical/L53_ltjtreport.tex) ほか9本（manifestでタグ検索） |
| 縦組み・ルビ・圏点 | [MD10](01_Markdown/10_glossary_proof_marks.md)、[L23](03_LaTeX/03_Japanese/L23_jsarticle.tex)、[L29](03_LaTeX/03_Japanese/L29_bxjsarticle.tex)、[L32](03_LaTeX/04_Vertical/L32_jlreq.tex)、[L38](03_LaTeX/03_Japanese/L38_ltjbook.tex)、[L42](03_LaTeX/04_Vertical/L42_utarticle.tex)、[L43](03_LaTeX/04_Vertical/L43_utreport.tex)、[L44](03_LaTeX/04_Vertical/L44_utbook.tex)、[L45](03_LaTeX/04_Vertical/L45_tarticle.tex)、[L46](03_LaTeX/04_Vertical/L46_treport.tex)、[L47](03_LaTeX/04_Vertical/L47_tbook.tex)、[L52](03_LaTeX/04_Vertical/L52_ltjtarticle.tex) ほか3本（manifestでタグ検索） |
| 数式（AMS環境を含む） | [MD11](01_Markdown/11_outline_rich_headings.md)、[MD16](01_Markdown/16_three_diagram_engines.md)、[ORG04](02_Org/04_scripts_and_math.org)、[ORG13](02_Org/13_rich_outline.org)、[L01](03_LaTeX/01_Books_Reports/L01_article.tex)、[L05](03_LaTeX/02_Societies/L05_amsart.tex)、[L06](03_LaTeX/02_Societies/L06_amsbook.tex)、[L07](03_LaTeX/02_Societies/L07_amsproc.tex)、[L09](03_LaTeX/02_Societies/L09_llncs.tex)、[L13](03_LaTeX/02_Societies/L13_ieicej.tex)、[L14](03_LaTeX/02_Societies/L14_ieice.tex)、[L15](03_LaTeX/02_Societies/L15_revtex4_2.tex) ほか26本（manifestでタグ検索） |
| TikZ / PGFPlots | [L03](03_LaTeX/01_Books_Reports/L03_book.tex)、[L06](03_LaTeX/02_Societies/L06_amsbook.tex)、[L08](03_LaTeX/02_Societies/L08_IEEEtran.tex)、[L09](03_LaTeX/02_Societies/L09_llncs.tex)、[L11](03_LaTeX/02_Societies/L11_elsarticle.tex)、[L13](03_LaTeX/02_Societies/L13_ieicej.tex)、[L14](03_LaTeX/02_Societies/L14_ieice.tex)、[L15](03_LaTeX/02_Societies/L15_revtex4_2.tex)、[L16](03_LaTeX/01_Books_Reports/L16_scrartcl.tex)、[L18](03_LaTeX/01_Books_Reports/L18_scrbook.tex)、[L25](03_LaTeX/03_Japanese/L25_jsbook.tex)、[L26](03_LaTeX/03_Japanese/L26_ltjsarticle.tex) ほか14本（manifestでタグ検索） |
| letter・moderncv・exam・beamer | [L04](03_LaTeX/06_Special/L04_letter.tex)、[L20](03_LaTeX/06_Special/L20_exam_answers.tex)、[L21](03_LaTeX/06_Special/L21_moderncv.tex)、[L22](03_LaTeX/06_Special/L22_beamer_overlays.tex)、[L61](03_LaTeX/06_Special/L61_beamer_handout.tex) |
| Markdown固有記法 | [MD01](01_Markdown/01_one_page_handover.md)、[MD02](01_Markdown/02_canal_minutes.md)、[MD10](01_Markdown/10_glossary_proof_marks.md)、[MD14](01_Markdown/14_dense_footnotes.md) |
| Org固有記法 | [ORG01](02_Org/01_custom_workflow.org)、[ORG03](02_Org/03_outline_depth.org)、[ORG06](02_Org/06_captioned_objects.org)、[ORG08](02_Org/08_special_blocks.org)、[ORG09](02_Org/09_local_contents.org)、[ORG10](02_Org/10_diagram_workbook.org)、[ORG11](02_Org/11_nine_station_report.org)、[ORG14](02_Org/14_checklist_drawers.org) |
| 言語・文字体系 | [MD15](01_Markdown/15_multiscript_bom.md)、[N04](06_Notebooks/N04_attachments_languages_footnotes.ipynb)、[H05](09_HTML_Images/H05_heading_boundaries.html)、[L12](03_LaTeX/02_Societies/L12_ipsj.tex)、[L13](03_LaTeX/02_Societies/L13_ieicej.tex)、[L48](03_LaTeX/05_Multilingual/L48_ctexart.tex)、[L49](03_LaTeX/05_Multilingual/L49_ctexrep.tex)、[L50](03_LaTeX/05_Multilingual/L50_ctexbook.tex)、[L51](03_LaTeX/05_Multilingual/L51_oblivoir.tex) |
| 文字コード | [MD15](01_Markdown/15_multiscript_bom.md)、[T37](08_Data_Text_Code/encoding/T37_utf8.txt)、[T38](08_Data_Text_Code/encoding/T38_utf8_bom.txt)、[T39](08_Data_Text_Code/encoding/T39_utf16le.txt)、[T40](08_Data_Text_Code/encoding/T40_utf16be.txt)、[T41](08_Data_Text_Code/encoding/T41_shift_jis.txt)、[T42](08_Data_Text_Code/encoding/T42_euc_jp.txt)、[T43](08_Data_Text_Code/encoding/T43_iso2022jp.txt) |
| HTMLのノイズと印刷CSS | [H01](09_HTML_Images/H01_print_css_report.html)、[H02](09_HTML_Images/H02_unstyled_minutes.html)、[H03](09_HTML_Images/H03_article_noise.html) |
| PDF寸法・しおり・切取り | [P01](07_Word_PDF/P01_bookmarks_internal_links.pdf)、[P02](07_Word_PDF/P02_mixed_paper_sizes.pdf)、[P03](07_Word_PDF/P03_landscape_ten_columns.pdf)、[P04](07_Word_PDF/P04_crop_boundaries_footer.pdf) |

## ソースで確認した実装差

- 通常Markdownのfront matterも現在はtoc/number-sections/toc-depth/toc-title/bibliographyを読む。以前の仕様を前提にしない。
- Markdown引用は番号式。CSL指定は未対応の通知を出す。文中@keyは著者名と番号になる。
- Markdown/Org/AsciiDoc/Djot/Textileの注釈は文末一覧。ページ下の脚注位置を保証しない。
- Markdownの親フォルダー文献は初期の原稿フォルダー境界では読めない。sandboxの親フォルダー許可経路で結果が変わる。
- Markdown includeは親テキストを前置きとする子文書構成。親へ出るパスを拒否し、コード内の記法は無視する。
- Orgの#+CAPTIONは表と単独画像へ付く。SRC等のブロック開始時には消されるためコード題名は現状非表示。
- Orgの#+INCLUDE/#+SETUPFILEは展開せず、外部設定の未読情報を残す。
- Quarto/R Markdownは計算しない。bibliographyは未解決通知を出し、include shortcodeを展開しない。
- RST include/CSV/imageは原稿フォルダー境界へ制限される。親への許可を追加してもRSTの境界は広がらない。
- AsciiDoc外部includeは展開せず囲みで表示する。
- PGFPlotsの外部データtableは代替表示を試す。許可されたCSVファイルが存在することと、直接プロットできることは別である。
- Notebookはnbformat 4の保存済みセルと出力を読み、計算を実行しない。PNG/SVG等の画像出力、HTML出力の整形、非表示タグとwidgetの代替表示をそれぞれ処理する。
- DOCXはMammothとdocx-bridgeでHTMLへ変換する。LibreOffice参考組版のページ位置は、Surimonoでの再組版の確定位置ではない。
- 画像ZIPはDocumentFormatの画像拡張子に該当するファイルを選び、各パス成分を自然順に並べる。README等の非画像は画像ページに含めない。
- Mermaid SankeyのlexerはラベルにASCII範囲を使い、日本語ラベルは構文エラーになる。D10ではASCII正常系と日本語の診断系を比較する。

## 調べたソース

リンクは調査根拠。原稿を開くためにアクセスする必要はない。

- [NaturalOrder.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoCore/NaturalOrder.swift) — `Packages/SurimonoKit/Sources/SurimonoCore/NaturalOrder.swift`
- [ZipImageSelection.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoCore/ZipImageSelection.swift) — `Packages/SurimonoKit/Sources/SurimonoCore/ZipImageSelection.swift`
- [ComputationalMarkdown.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/ComputationalMarkdown.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/ComputationalMarkdown.swift`
- [DocumentFormat.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/DocumentFormat.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/DocumentFormat.swift`
- [DocxConverter.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/DocxConverter.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/DocxConverter.swift`
- [LaTeXClassRegistry.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXClassRegistry.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXClassRegistry.swift`
- [LaTeXFiles.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXFiles.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXFiles.swift`
- [LaTeXStylePackageRegistry.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXStylePackageRegistry.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXStylePackageRegistry.swift`
- [MarkdownCitations.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownCitations.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownCitations.swift`
- [MarkdownConverter.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownConverter.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownConverter.swift`
- [MarkdownIncludes.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownIncludes.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownIncludes.swift`
- [MarkdownMetadata.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownMetadata.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/MarkdownMetadata.swift`
- [NotebookConverter.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/NotebookConverter.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/NotebookConverter.swift`
- [NotebookHTML.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/NotebookHTML.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/NotebookHTML.swift`
- [NotebookImage.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/NotebookImage.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/NotebookImage.swift`
- [OrgConverter.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/OrgConverter.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/OrgConverter.swift`
- [OrgOptions.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/OrgOptions.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/OrgOptions.swift`
- [PGFPlotsInput.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/PGFPlotsInput.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/PGFPlotsInput.swift`
- [RSTDirectiveTables.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/RSTDirectiveTables.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/RSTDirectiveTables.swift`
- [RSTResources.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/RSTResources.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/RSTResources.swift`
- [docx-bridge.js](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/Resources/docx-bridge.js) — `Packages/SurimonoKit/Sources/SurimonoFormats/Resources/docx-bridge.js`
- [SourceLanguage.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/SourceLanguage.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/SourceLanguage.swift`
- [TextDecoding.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/TextDecoding.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/TextDecoding.swift`
- [TikZParser.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoFormats/TikZParser.swift) — `Packages/SurimonoKit/Sources/SurimonoFormats/TikZParser.swift`
- [DiagramScript.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/DiagramScript.swift) — `Packages/SurimonoKit/Sources/SurimonoRendering/DiagramScript.swift`
- [LaTeXResources.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/LaTeXResources.swift) — `Packages/SurimonoKit/Sources/SurimonoRendering/LaTeXResources.swift`
- [MermaidScript.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/MermaidScript.swift) — `Packages/SurimonoKit/Sources/SurimonoRendering/MermaidScript.swift`
- [diagrams.js](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/Resources/diagrams.js) — `Packages/SurimonoKit/Sources/SurimonoRendering/Resources/diagrams.js`
- [mermaid.min.js](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/Resources/mermaid.min.js) — `Packages/SurimonoKit/Sources/SurimonoRendering/Resources/mermaid.min.js`
- [plantuml.js](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/Resources/plantuml.js) — `Packages/SurimonoKit/Sources/SurimonoRendering/Resources/plantuml.js`
- [viz-global.js](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Sources/SurimonoRendering/Resources/viz-global.js) — `Packages/SurimonoKit/Sources/SurimonoRendering/Resources/viz-global.js`
- [AsciiDocTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/AsciiDocTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/AsciiDocTests.swift`
- [DjotTextileTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/DjotTextileTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/DjotTextileTests.swift`
- [LaTeXBeamerTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXBeamerTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXBeamerTests.swift`
- [LaTeXExamTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXExamTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXExamTests.swift`
- [LaTeXFileTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXFileTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXFileTests.swift`
- [LaTeXVerticalTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXVerticalTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/LaTeXVerticalTests.swift`
- [MediaWikiTests.swift](https://github.com/phyten/surimono/blob/995f1bbd971dc411aa8a3d2a87294ae5afecb078/Packages/SurimonoKit/Tests/SurimonoFormatsTests/MediaWikiTests.swift) — `Packages/SurimonoKit/Tests/SurimonoFormatsTests/MediaWikiTests.swift`
