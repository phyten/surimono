# 量と判断の関係を読む図のアトラス

[TOC]


この資料は、図を資料の中で読むための長文アトラスです。架空の地域資料館と冊子制作を共通の題材にし、図ごとに何を読み取るかを説明します。数値、日程、組織、履歴はすべて検証用の設定です。実際の業務実績やSurimonoの性能測定結果を示すものではありません。

図は一つにつき一つの関係を中心に描いています。すべてを大きな図へまとめると縮小され、紙で文字を読めなくなるためです。詳細な条件は本文へ置き、図の中には短い名前を使います。色だけで意味を分けず、形、線種、ラベルを組み合わせています。原稿を開いて図として読めること、PDFへ出しても線と文字が保たれること、冊子へ配置しても説明を追えることを順に確認してください。

ここで使う構文は添付されたSurimonoの同梱Mermaid 12.2.0を基準にしています。最新のウェブ上の例がそのまま同梱版へ適用できるとは限りません。ベータの図はキーワードに `-beta` が残っています。クリック動作、外部画像、追加のアイコンパックは使いません。図を描くためにネットワーク上のサービスへ原稿を送る必要はありません。


## 1 公開資料の内訳

構成比を一目で見せるための図である。値は架空の六百点を五分類へ分けたもの。比率の比較に小さな差が重要な場合は、円グラフだけでなく表を併用する。ここでは凡例と数値が切れないこと、白黒でも区分の位置をたどれることを確認する。

```mermaid
pie showData
  title Synthetic collection composition
  "Photographs" : 240
  "Booklets" : 120
  "Oral records" : 80
  "Maps" : 60
  "Letters" : 100
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 2 改善案を検討するための仮置き

位置は担当者の議論を始めるための仮定で、測定結果ではない。軸の意味が分からない四象限図は判断に使えないため、作業量と価値を明記した。近くの点のラベルが重ならないかを確認し、順位を断定する用途には使わない。

```mermaid
quadrantChart
  title Editorial improvement candidates
  x-axis Low effort --> High effort
  y-axis Low value --> High value
  quadrant-1 Plan carefully
  quadrant-2 Try soon
  quadrant-3 Reconsider
  quadrant-4 Limit scope
  Caption rules: [0.2, 0.8]
  Full redesign: [0.85, 0.7]
  Extra decoration: [0.4, 0.2]
  New workflow: [0.75, 0.45]
  Stable identifiers: [0.3, 0.9]
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 3 資料の公開区分へ分かれる量

量が保存される流れを示した。六百点が公開、館内、確認待ちへ分かれ、その後の利用形態へ進む。左側と右側の合計が対応することを確認する。太い線が重要度を示すのではなく件数を表すことを本文に明記し、構成比と工程を混同しない。

```mermaid
sankey-beta
Intake,Reviewed,600
Reviewed,Public,360
Reviewed,Onsite,140
Reviewed,Pending,100
Public,ReadingPDF,240
Public,ImageOnly,120
Onsite,ReadingRoom,140
Pending,Clarification,100
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 4 月別の校正完了件数

棒は架空の完了件数、線は計画値を表す。比較する二系列が同じ単位であることを確認する。平均や割合を同じ軸へ混ぜると意味が変わるため、この例では件数にそろえた。縦軸の範囲、横軸の順序、棒と線の重なりを見る。

```mermaid
xychart-beta
  title "Synthetic proof completion"
  x-axis [Jan, Feb, Mar, Apr, May, Jun]
  y-axis "Records" 0 --> 80
  bar [24, 32, 41, 48, 61, 68]
  line [30, 35, 40, 50, 60, 70]
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 5 校正観点の確認状況

観点ごとの状況を比較する例である。点数は架空の段階尺度であり、面積を実測された品質とみなさない。異なる単位の値をそのまま混ぜず、各軸が同じ範囲を使う。系列名、軸名、外周の文字が読めるかを確認する。

```mermaid
radar-beta
  title Editorial check profile
  axis content["Content"], figures["Figures"], sources["Sources"]
  axis labels["Labels"], paper["Paper"], edition["Edition"]
  curve first["First pass"]{4,3,4,2,3,4}
  curve second["Second pass"]{5,4,5,4,4,5}
  max 5
  min 0
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 6 資料種別と保存領域の仮内訳

親分類と子分類を長方形の面積で示した。値は説明用の同一単位であり、実際のファイル容量を示していない。階層の見出しと末端の値を読み、細い区画で文字が欠けないかを見る。小さな項目の比較が必要な場合は表を併用する。

```mermaid
treemap-beta
  "Images"
    "Masters": 240
    "Reading copies": 120
  "Texts"
    "Transcripts": 80
    "Booklets": 100
  "Metadata"
    "Catalogue": 35
    "Rights": 25
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 7 説明に必要な三種類の確認

集合の重なりを概念として示す。円の面積や重なりの大きさは件数の比率ではない。内容、根拠、紙面のそれぞれがそろって初めてレビューへ渡せるという関係を表した。重なりの中央にあるラベルが欠けたり小さくなりすぎたりしないかを確認する。

```mermaid
venn-beta
  title "Publication checks"
  set Content["Content"]
  set Evidence["Evidence"]
  set Paper["Paper"]
  union Content,Evidence["Supported statements"]
  union Evidence,Paper["Readable sources"]
  union Content,Paper["Clear reading"]
  union Content,Evidence,Paper["Ready to review"]
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 8 紙面で読みにくくなる原因の候補

原因候補を観点ごとに整理した図である。ここに並んだ項目が実際の原因だと確定したわけではない。確認によって残す候補と除く候補を決める。枝の階層が読めること、原因の文が途中で切れないこと、本文での検証方針と対応することを確かめる。

```mermaid
ishikawa
  Unreadable paper proof
  Content
    Undefined terms
    Missing context
  Figures
    Small labels
    Similar line styles
  Layout
    Narrow columns
    Split captions
  Process
    No full-size trial
    Outdated edition
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 9 読める資料を届ける価値のつながり

利用者に見える価値と、それを支える部品の関係を考えるための仮の地図である。座標は評価者の判断で、性能測定ではない。本文にある前提と合わせて読み、矢印を開発順序と誤認しない。進化を示す線と依存関係の線の違いを確認する。

```mermaid
wardley-beta
  title Reading archive value chain
  anchor Reader [0.95, 0.7]
  component ReadingCopy [0.82, 0.5]
  component Description [0.64, 0.35]
  component SourceImage [0.50, 0.65]
  component Storage [0.15, 0.9]
  Reader -> ReadingCopy
  ReadingCopy -> Description
  ReadingCopy -> SourceImage
  SourceImage -> Storage
  evolve ReadingCopy 0.7
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 10 問題の性質に応じて対応を考える

同じ対応をすべての問題へ当てはめないための例である。領域への配置は説明用であり、組織や人の能力を格付けするものではない。状況が分かるにつれて判断を見直すことを矢印で示した。各領域の短いラベルと中央の項目が読み取れるかを見る。

```mermaid
cynefin-beta
  title Publication decision examples
  complex
    "Unfamiliar reader needs"
  complicated
    "Recover damaged records"
  clear
    "Correct a known typo"
  chaotic
    "Restore urgent access"
  confusion
    "Unclassified complaint"
  complex --> complicated : "Pattern found"
  chaotic --> complex : "Access stabilised"
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。


## 印刷で確かめること

図が表示されたことだけで確認を終えず、図の題名、枠の文字、矢印のラベル、凡例、単位を読んでください。図全体を縮小した結果、細かい注記だけが読めなくなる場合があります。拡大すると読めることと、完成寸法で読めることを分けて判断します。白黒にした場合にも、主要な違いを説明できることが望ましい状態です。

本文と図の関係も確認します。図だけでは省いた条件を本文が補っているか、図の中の識別子と本文の名前が一致するか、図の説明が次のページへ遠く離れていないかを見ます。複数の図を載せるときは、前の図の説明と次の図の題名が混ざらない構成にします。原稿から出力したPDFでは、最初の図だけでなく末尾の図まで含まれることを確かめてください。

図の種類によって、同じ値でも受け取られ方は変わります。円や面積は構成をつかむのに向き、表は正確な値を読むのに向きます。因果関係を描いていない図へ矢印の意味を持ち込まないよう、何を表していないかも本文で明確にします。確認中に気付いた点は、図の種類、ファイル名、ページ、期待した見え方と一緒に記録すると、再現と比較がしやすくなります。

## 原稿の改訂と比較

図を修正したら、原文の変更箇所だけでなく、描画後の配置を見直します。短い名前を長い名前へ変えるだけでも、枠の幅や矢印の経路が変わる場合があります。見やすさを理由に一部の関係を省いたときは、その範囲を本文に残してください。以前の版と現在の版を並べ、意味が変わった箇所と配置だけが変わった箇所を分けて確認します。

図を他の文書へ移すときは、画像だけをコピーして原文を失わないようにします。原文が残っていれば、名前の変更や訂正が必要になったときに内容を確かめられます。完成したPDFと編集用原稿は役割が違うため、同じファイル名を使わず区別してください。図のSVGやPNGを書き出した場合も、どの版から出したかを残すと後の改訂が容易になります。

## 構文の参照

通常の構文は [Mermaid公式構文一覧](https://mermaid.js.org/intro/) を参照できます。新しい図の記法は [Agentflow](https://mermaid.js.org/syntax/agentflow)、[Swimlanes](https://mermaid.js.org/syntax/swimlanes)、[Event Modeling](https://mermaid.js.org/syntax/eventmodeling)、[TreeView](https://mermaid.js.org/syntax/treeView)、[Railroad](https://mermaid.js.org/syntax/railroad.html)、[Venn](https://mermaid.js.org/syntax/venn)、[Wardley](https://mermaid.js.org/syntax/wardley)、[Cynefin](https://mermaid.js.org/syntax/cynefin.html)、[Use case](https://mermaid.js.org/syntax/usecase.html) の公式説明を確認しました。これらのリンクを開かなくても、この原稿の図は完結しています。
