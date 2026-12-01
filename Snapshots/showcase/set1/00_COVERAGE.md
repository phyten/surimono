# 対応範囲と作例

対象は添付された2026年11月28日16時34分版のソースです。ここでの網羅は入力を用意した範囲を指します。表示の完成度や実機での動作確認結果は別に扱います。

## 入力形式

ソースの `DocumentFormat` にある20分類を対象としています。拡張子の別名をすべて列挙する方針ではなく、各分類を読み取れる実体のある資料を用意しています。

| 分類 | 作例の場所 |
| --- | --- |
| Markdown | `01_Markdown` |
| Org | `02_Org` |
| LaTeX | `03_LaTeX` |
| AsciiDoc・Quarto・R Markdown・Djot・Textile・reStructuredText・MediaWiki | `04_Other_Markup` |
| Graphviz・PlantUML | `05_Diagrams` |
| Notebook | `06_Notebooks` |
| Word・PDF | `07_Word_PDF` |
| プレーンテキスト・CSV | `08_Data_Text_Code` |
| HTML・画像・画像ZIP | `09_HTML_Images` |

## LaTeXのクラス

`LaTeXClassID` の明示登録 54クラスをすべて含めています。標準クラス、和文クラス、書籍用クラスも含む数であり、54学会という意味ではありません。

| クラス | 作例 |
| --- | --- |
| `article` | [article_evidence_packet.tex](03_LaTeX/Books_and_Reports/article_evidence_packet.tex)<br>[NeurIPS_submission.tex](03_LaTeX/Conferences/NeurIPS_submission.tex)<br>[NeurIPS_final.tex](03_LaTeX/Conferences/NeurIPS_final.tex)<br>[NeurIPS_preprint.tex](03_LaTeX/Conferences/NeurIPS_preprint.tex)<br>[ICLR_submission.tex](03_LaTeX/Conferences/ICLR_submission.tex)<br>[ICLR_final.tex](03_LaTeX/Conferences/ICLR_final.tex)<br>[ICML_submission.tex](03_LaTeX/Conferences/ICML_submission.tex)<br>[ICML_final.tex](03_LaTeX/Conferences/ICML_final.tex)<br>[ICML_preprint.tex](03_LaTeX/Conferences/ICML_preprint.tex)<br>[CVPR_submission.tex](03_LaTeX/Conferences/CVPR_submission.tex)<br>[CVPR_final.tex](03_LaTeX/Conferences/CVPR_final.tex)<br>[CVPR_rebuttal.tex](03_LaTeX/Conferences/CVPR_rebuttal.tex)<br>[ACL_submission.tex](03_LaTeX/Conferences/ACL_submission.tex)<br>[ACL_final.tex](03_LaTeX/Conferences/ACL_final.tex)<br>[ACL_preprint.tex](03_LaTeX/Conferences/ACL_preprint.tex)<br>[AAAI_submission.tex](03_LaTeX/Conferences/AAAI_submission.tex)<br>[AAAI_final.tex](03_LaTeX/Conferences/AAAI_final.tex)<br>[AAAI_draft.tex](03_LaTeX/Conferences/AAAI_draft.tex)<br>[AAAI_preprint.tex](03_LaTeX/Conferences/AAAI_preprint.tex)<br>[TikZ_geometry_workbook.tex](03_LaTeX/Diagrams/TikZ_geometry_workbook.tex)<br>[PGFPlots_scientific_workbook.tex](03_LaTeX/Diagrams/PGFPlots_scientific_workbook.tex) |
| `report` | [report_cooling_model.tex](03_LaTeX/Books_and_Reports/report_cooling_model.tex) |
| `book` | [book_evidence_handbook.tex](03_LaTeX/Books_and_Reports/book_evidence_handbook.tex) |
| `letter` | [letter_technical_decision.tex](03_LaTeX/Teaching/letter_technical_decision.tex) |
| `amsart` | [AMS_amsart_revision_bounds.tex](03_LaTeX/Academic/AMS_amsart_revision_bounds.tex) |
| `amsbook` | [AMS_amsbook_revision_bounds.tex](03_LaTeX/Academic/AMS_amsbook_revision_bounds.tex) |
| `amsproc` | [AMS_amsproc_revision_bounds.tex](03_LaTeX/Academic/AMS_amsproc_revision_bounds.tex) |
| `IEEEtran` | [IEEEtran_journal.tex](03_LaTeX/Academic/IEEEtran_journal.tex)<br>[IEEEtran_conference.tex](03_LaTeX/Academic/IEEEtran_conference.tex) |
| `llncs` | [Springer_LNCS_runningheads.tex](03_LaTeX/Academic/Springer_LNCS_runningheads.tex) |
| `acmart` | [ACM_acmart_manuscript.tex](03_LaTeX/Academic/ACM_acmart_manuscript.tex)<br>[ACM_acmart_sigconf.tex](03_LaTeX/Academic/ACM_acmart_sigconf.tex) |
| `elsarticle` | [Elsevier_elsarticle_preprint.tex](03_LaTeX/Academic/Elsevier_elsarticle_preprint.tex)<br>[Elsevier_elsarticle_1p.tex](03_LaTeX/Academic/Elsevier_elsarticle_1p.tex)<br>[Elsevier_elsarticle_3p.tex](03_LaTeX/Academic/Elsevier_elsarticle_3p.tex)<br>[Elsevier_elsarticle_5p.tex](03_LaTeX/Academic/Elsevier_elsarticle_5p.tex) |
| `ipsj` | [IPSJ_Japanese_submit.tex](03_LaTeX/Academic/IPSJ_Japanese_submit.tex)<br>[IPSJ_English_JIP.tex](03_LaTeX/Academic/IPSJ_English_JIP.tex) |
| `ieicej` | [IEICE_Japanese_paper.tex](03_LaTeX/Academic/IEICE_Japanese_paper.tex)<br>[IEICE_Japanese_camera_ready.tex](03_LaTeX/Academic/IEICE_Japanese_camera_ready.tex) |
| `ieice` | [IEICE_English_paper.tex](03_LaTeX/Academic/IEICE_English_paper.tex)<br>[IEICE_English_referee.tex](03_LaTeX/Academic/IEICE_English_referee.tex) |
| `revtex4-2` | [REVTeX_APS_reprint.tex](03_LaTeX/Academic/REVTeX_APS_reprint.tex)<br>[REVTeX_APS_preprint.tex](03_LaTeX/Academic/REVTeX_APS_preprint.tex)<br>[REVTeX_AIP_reprint.tex](03_LaTeX/Academic/REVTeX_AIP_reprint.tex)<br>[REVTeX_AAPM_reprint.tex](03_LaTeX/Academic/REVTeX_AAPM_reprint.tex)<br>[REVTeX_SOR_reprint.tex](03_LaTeX/Academic/REVTeX_SOR_reprint.tex) |
| `scrartcl` | [KOMA_scrartcl_packet.tex](03_LaTeX/Books_and_Reports/KOMA_scrartcl_packet.tex) |
| `scrreprt` | [KOMA_scrreprt_cooling.tex](03_LaTeX/Books_and_Reports/KOMA_scrreprt_cooling.tex) |
| `scrbook` | [KOMA_scrbook_archive.tex](03_LaTeX/Books_and_Reports/KOMA_scrbook_archive.tex) |
| `memoir` | [memoir_archive_handbook.tex](03_LaTeX/Books_and_Reports/memoir_archive_handbook.tex) |
| `exam` | [exam_questions.tex](03_LaTeX/Teaching/exam_questions.tex)<br>[exam_solutions.tex](03_LaTeX/Teaching/exam_solutions.tex) |
| `moderncv` | [moderncv_research_profile.tex](03_LaTeX/Teaching/moderncv_research_profile.tex) |
| `beamer` | [beamer_presentation_169.tex](03_LaTeX/Slides/beamer_presentation_169.tex)<br>[beamer_handout_169.tex](03_LaTeX/Slides/beamer_handout_169.tex)<br>[beamer_presentation_43_serif.tex](03_LaTeX/Slides/beamer_presentation_43_serif.tex) |
| `jsarticle` | [jsarticle_archive_comparison.tex](03_LaTeX/Japanese/jsarticle_archive_comparison.tex) |
| `jsreport` | [jsreport_archive_comparison.tex](03_LaTeX/Japanese/jsreport_archive_comparison.tex) |
| `jsbook` | [jsbook_archive_comparison.tex](03_LaTeX/Japanese/jsbook_archive_comparison.tex) |
| `ltjsarticle` | [ltjsarticle_archive_comparison.tex](03_LaTeX/Japanese/ltjsarticle_archive_comparison.tex) |
| `ltjsreport` | [ltjsreport_archive_comparison.tex](03_LaTeX/Japanese/ltjsreport_archive_comparison.tex) |
| `ltjsbook` | [ltjsbook_archive_comparison.tex](03_LaTeX/Japanese/ltjsbook_archive_comparison.tex) |
| `bxjsarticle` | [bxjsarticle_archive_comparison.tex](03_LaTeX/Japanese/bxjsarticle_archive_comparison.tex) |
| `bxjsreport` | [bxjsreport_archive_comparison.tex](03_LaTeX/Japanese/bxjsreport_archive_comparison.tex) |
| `bxjsbook` | [bxjsbook_archive_comparison.tex](03_LaTeX/Japanese/bxjsbook_archive_comparison.tex) |
| `jlreq` | [jlreq_horizontal_archive.tex](03_LaTeX/Japanese/jlreq_horizontal_archive.tex)<br>[jlreq_book_archive.tex](03_LaTeX/Japanese/jlreq_book_archive.tex)<br>[jlreq_vertical_archive.tex](03_LaTeX/Japanese/jlreq_vertical_archive.tex) |
| `jarticle` | [jarticle_archive_comparison.tex](03_LaTeX/Japanese/jarticle_archive_comparison.tex) |
| `jreport` | [jreport_archive_comparison.tex](03_LaTeX/Japanese/jreport_archive_comparison.tex) |
| `jbook` | [jbook_archive_comparison.tex](03_LaTeX/Japanese/jbook_archive_comparison.tex) |
| `ltjarticle` | [ltjarticle_archive_comparison.tex](03_LaTeX/Japanese/ltjarticle_archive_comparison.tex) |
| `ltjreport` | [ltjreport_archive_comparison.tex](03_LaTeX/Japanese/ltjreport_archive_comparison.tex) |
| `ltjbook` | [ltjbook_archive_comparison.tex](03_LaTeX/Japanese/ltjbook_archive_comparison.tex) |
| `ujarticle` | [ujarticle_archive_comparison.tex](03_LaTeX/Japanese/ujarticle_archive_comparison.tex) |
| `ujreport` | [ujreport_archive_comparison.tex](03_LaTeX/Japanese/ujreport_archive_comparison.tex) |
| `ujbook` | [ujbook_archive_comparison.tex](03_LaTeX/Japanese/ujbook_archive_comparison.tex) |
| `utarticle` | [utarticle_vertical_archive.tex](03_LaTeX/Japanese/utarticle_vertical_archive.tex) |
| `utreport` | [utreport_vertical_archive.tex](03_LaTeX/Japanese/utreport_vertical_archive.tex) |
| `utbook` | [utbook_vertical_archive.tex](03_LaTeX/Japanese/utbook_vertical_archive.tex) |
| `tarticle` | [tarticle_vertical_archive.tex](03_LaTeX/Japanese/tarticle_vertical_archive.tex) |
| `treport` | [treport_vertical_archive.tex](03_LaTeX/Japanese/treport_vertical_archive.tex) |
| `tbook` | [tbook_vertical_archive.tex](03_LaTeX/Japanese/tbook_vertical_archive.tex) |
| `ctexart` | [ctexart_english_body.tex](03_LaTeX/Multilingual/ctexart_english_body.tex) |
| `ctexrep` | [ctexrep_english_body.tex](03_LaTeX/Multilingual/ctexrep_english_body.tex) |
| `ctexbook` | [ctexbook_english_body.tex](03_LaTeX/Multilingual/ctexbook_english_body.tex) |
| `oblivoir` | [oblivoir_english_body.tex](03_LaTeX/Multilingual/oblivoir_english_body.tex) |
| `ltjtarticle` | [ltjtarticle_vertical_archive.tex](03_LaTeX/Japanese/ltjtarticle_vertical_archive.tex) |
| `ltjtreport` | [ltjtreport_vertical_archive.tex](03_LaTeX/Japanese/ltjtreport_vertical_archive.tex) |
| `ltjtbook` | [ltjtbook_vertical_archive.tex](03_LaTeX/Japanese/ltjtbook_vertical_archive.tex) |

## 会議用のスタイル

NeurIPS、ICLR、ICML、CVPR、ACL、AAAIを収録しています。会議名が `documentclass` ではなく `usepackage` で指定される原稿も含みます。

### NeurIPS

- [NeurIPS_submission.tex](03_LaTeX/Conferences/NeurIPS_submission.tex)
- [NeurIPS_final.tex](03_LaTeX/Conferences/NeurIPS_final.tex)
- [NeurIPS_preprint.tex](03_LaTeX/Conferences/NeurIPS_preprint.tex)

### ICLR

- [ICLR_submission.tex](03_LaTeX/Conferences/ICLR_submission.tex)
- [ICLR_final.tex](03_LaTeX/Conferences/ICLR_final.tex)

### ICML

- [ICML_submission.tex](03_LaTeX/Conferences/ICML_submission.tex)
- [ICML_final.tex](03_LaTeX/Conferences/ICML_final.tex)
- [ICML_preprint.tex](03_LaTeX/Conferences/ICML_preprint.tex)

### CVPR

- [CVPR_submission.tex](03_LaTeX/Conferences/CVPR_submission.tex)
- [CVPR_final.tex](03_LaTeX/Conferences/CVPR_final.tex)
- [CVPR_rebuttal.tex](03_LaTeX/Conferences/CVPR_rebuttal.tex)

### ACL

- [ACL_submission.tex](03_LaTeX/Conferences/ACL_submission.tex)
- [ACL_final.tex](03_LaTeX/Conferences/ACL_final.tex)
- [ACL_preprint.tex](03_LaTeX/Conferences/ACL_preprint.tex)

### AAAI

- [AAAI_submission.tex](03_LaTeX/Conferences/AAAI_submission.tex)
- [AAAI_final.tex](03_LaTeX/Conferences/AAAI_final.tex)
- [AAAI_draft.tex](03_LaTeX/Conferences/AAAI_draft.tex)
- [AAAI_preprint.tex](03_LaTeX/Conferences/AAAI_preprint.tex)

年を含むスタイル名は代表的な指定で用意しています。任意の年名を受け付ける選択規則について、年ごとの同内容ファイルは作成していません。

REVTeXのAIP・AAPM・SORオプションは、その入力を受け付ける経路の確認用です。ソースではAPS専用の体裁を適用する経路と異なるため、各団体の体裁が完全に再現されるという説明には用いません。

中国語・韓国語のクラスはクラス選択を確認する英語本文です。文字種の総合確認には、多言語のMarkdownとCSVも併用してください。

## 図の種類

図の一覧とエンジン別の確認結果は、同梱の [図の対応データ](00_diagram_coverage.json) に記録しています。Mermaidの36種類を4冊のアトラスに分け、GraphvizとPlantUMLは独立したファイルとしても開けるようにしました。TikZとpgfplotsはLaTeXの本文と専用の図集にあります。

- [センサー筐体の一次冷却モデルと検算可能な例](03_LaTeX/Diagrams/PGFPlots_scientific_workbook.tex): 長文のグラフ解説、8種のpgfplots、線形軸、半対数・両対数、群別棒、散布図
- [海辺の観測記録を読み継ぐための文書設計](03_LaTeX/Diagrams/TikZ_geometry_workbook.tex): 長文図解、8種のTikZ図、フロー、座標補間、行列、木
- [構造とふるまいを読む図のアトラス](05_Diagrams/01_1_mermaid_atlas.md): flowchart-v2、sequence、classDiagram、stateDiagram、er、requirement
- [計画と仕事の流れを読む図のアトラス](05_Diagrams/01_2_mermaid_atlas.md): gantt、timeline、journey、mindmap、kanban、gitGraph
- [量と判断の関係を読む図のアトラス](05_Diagrams/01_3_mermaid_atlas.md): pie、quadrantChart、sankey、xychart、radar、treemap
- [構文と階層を読む図のアトラス](05_Diagrams/01_4_mermaid_atlas.md): packet、treeView、railroadEbnf、railroadAbnf、railroadPeg、railroad
- [資料の受入から公開までの40工程](05_Diagrams/02_01_archive_pipeline.dot): dot、clusters、directed、feedback、40 nodes
- [資料管理の12記録とキーの関係](05_Diagrams/02_02_schema_ports.dot): dot、record nodes、ports、12 tables
- [地域の移動関係を表す24地点](05_Diagrams/02_03_community_network.dot): neato、undirected、edge labels、24 nodes
- [放射状に読む資料分類](05_Diagrams/02_04_radial_catalogue.dot): twopi、radial、hierarchy、36 nodes
- [fdpで配置する担当間のつながり](05_Diagrams/02_05_fdp_collaboration.dot): fdp、undirected、groups、25 nodes
- [sfdpで配置する担当間のつながり](05_Diagrams/02_06_sfdp_collaboration.dot): sfdp、undirected、groups、25 nodes
- [circoで配置する担当間のつながり](05_Diagrams/02_07_circo_collaboration.dot): circo、undirected、groups、25 nodes
- [osageで配置する資料群](05_Diagrams/02_08_osage_allocation.dot): osage、nested clusters、25 nodes
- [patchworkで配置する資料群](05_Diagrams/02_09_patchwork_allocation.dot): patchwork、nested clusters、25 nodes
- [要求と応答を読む三つの長いシーケンス](05_Diagrams/03_01_sequence_workflows.puml): sequence、sequence-alt-loop、sequence-notes、複数図を別ページ表示
- [クラスとインスタンスと資料関係](05_Diagrams/03_02_domain_models.puml): class、object、entity、複数図を別ページ表示
- [担当と条件を含む三つの業務フロー](05_Diagrams/03_03_activity_handoffs.puml): activity-partitions、activity-repeat、activity-fork、複数図を別ページ表示
- [資料と処理と予約の状態遷移](05_Diagrams/03_04_state_lifecycles.puml): state-composite、state-notes、state-lifecycle、複数図を別ページ表示
- [構成と配置と利用者の三つの視点](05_Diagrams/03_05_architecture_views.puml): component、deployment、usecase、複数図を別ページ表示
- [マインドマップと作業分解と日程](05_Diagrams/03_06_planning_diagrams.puml): mindmap、wbs、gantt、複数図を別ページ表示
- [JSONとYAMLと画面構造の図](05_Diagrams/03_07_structured_inputs.puml): json、yaml、salt、複数図を別ページ表示
- [通信と文法とネットワークの表記](05_Diagrams/03_08_technical_notations.puml): timing、ebnf、regex、nwdiag、複数図を別ページ表示

## 対応範囲を確認したソース

- `Packages/SurimonoKit/Sources/SurimonoFormats/DocumentFormat.swift`
- `Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXClassRegistry.swift`
- `Packages/SurimonoKit/Sources/SurimonoFormats/LaTeXStylePackageRegistry.swift`
- 各形式のconverter・読み取りテスト・描画テスト
- 同梱Mermaid・Graphviz・PlantUMLの実行用資源

元のソースZIPは本セットへ複製していません。対応表は今回の添付版を基準にしています。
