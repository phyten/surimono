# 計画と仕事の流れを読む図のアトラス

[TOC]


この資料は、図を資料の中で読むための長文アトラスです。架空の地域資料館と冊子制作を共通の題材にし、図ごとに何を読み取るかを説明します。数値、日程、組織、履歴はすべて検証用の設定です。実際の業務実績やSurimonoの性能測定結果を示すものではありません。

図は一つにつき一つの関係を中心に描いています。すべてを大きな図へまとめると縮小され、紙で文字を読めなくなるためです。詳細な条件は本文へ置き、図の中には短い名前を使います。色だけで意味を分けず、形、線種、ラベルを組み合わせています。原稿を開いて図として読めること、PDFへ出しても線と文字が保たれること、冊子へ配置しても説明を追えることを順に確認してください。

ここで使う構文は添付されたSurimonoの同梱Mermaid 12.2.0を基準にしています。最新のウェブ上の例がそのまま同梱版へ適用できるとは限りません。ベータの図はキーワードに `-beta` が残っています。クリック動作、外部画像、追加のアイコンパックは使いません。図を描くためにネットワーク上のサービスへ原稿を送る必要はありません。


## 1 展示冊子の制作日程

日程は検証用の仮定である。並行して進められる図の準備と、出典確認を待つ組版を区別した。日付の線が見えればよいのではなく、開始日と前後関係が読めることが重要である。用紙を横向きにした場合と縦向きに縮小した場合を比較する。

```mermaid
gantt
  title Exhibition booklet schedule
  dateFormat YYYY-MM-DD
  axisFormat %m/%d
  section Content
  Select records :a1, 2027-01-04, 5d
  Draft chapters :a2, after a1, 8d
  Check sources :a3, after a2, 4d
  section Production
  Prepare figures :b1, 2027-01-11, 6d
  Typeset pages :b2, after a3, 5d
  Proof on paper :crit, b3, after b2, 3d
  section Release
  Approve edition :milestone, m1, after b3, 0d
  Prepare copies :c1, after m1, 3d
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 2 資料が公開されるまでの経緯

一つの期間に複数の出来事を並べることで、主な経緯を見渡せる。工程の所要時間を厳密に表す用途には使わない。公開した後の訂正と保存確認も含め、公開が作業の終点ではないことを示した。期間の区分と説明の対応を確認する。

```mermaid
timeline
  title Archive pilot history
  section Preparation
    January : Collection policy drafted : Intake identifiers defined
    February : Pilot records selected : Permissions checked
  section Trial
    March : Images prepared : Transcripts reviewed
    April : Reading copies tested : Corrections recorded
  section Publication
    May : First edition released : Feedback desk opened
    June : Catalogue revised : Preservation copy verified
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 3 初めて冊子を印刷する人の体験

点数は満足度の実測値ではなく、確認する場面を説明するための仮定である。体験の中で迷いやすい箇所を見つけ、案内の改善へつなげる。点の高さだけを比べず、どの作業で誰の支援が必要かを見る。複数の担当者が付く行を含めた。

```mermaid
journey
  title First booklet journey
  section Prepare
    Find the file: 4: Reader
    Open the document: 5: Reader
    Check the title: 5: Reader
  section Review
    Inspect figures: 4: Reader
    Choose paper size: 3: Reader
    Check sheet order: 3: Reader, Editor
  section Use
    Print a trial copy: 4: Reader
    Fold and read: 5: Reader
    Record corrections: 4: Reader, Editor
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 4 冊子編集で考える観点

中心から枝へ話題を整理する図である。枝の近さは因果関係を意味しない。内容、紙面、読者、確認という観点を分け、具体的な検討項目を下位に置いた。全体を一枚で見渡した後、詳しい決定理由は本文を読む構成にする。

```mermaid
mindmap
  root((Booklet))
    Reader
      Purpose
      Reading place
      Prior knowledge
    Content
      Chapters
      Evidence
      Figures
      Glossary
    Paper
      Final size
      Margins
      Binding
      Notes
    Quality
      Proofreading
      Figure labels
      Page order
      Edition control
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 5 編集作業の進み具合

列は担当者ではなく作業の状態である。一つの作業が複数列に重複して存在しないことを確認する。表示例のカードは架空の作業であり、実際の開発状況を示していない。タイトルが長いカードでも、枠と本文が欠けずに読めるかを見る。

```mermaid
kanban
  intake[Received]
    a[Check collection list]
    b[Review image permissions]
  writing[In progress]
    c[Draft object captions]
    d[Draw process figures]
  review[Review]
    e[Check units in tables]
    f[Read paper proof]
  done[Completed]
    g[Assign stable record IDs]
    h[Approve chapter outline]
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 6 改訂版を分けて管理する

配布済みの版の訂正と、次の版の内容追加を分けた履歴を示す。実際のGitリポジトリから取得した履歴ではない。枝の位置、合流点、短い識別子を読み、一本の時間軸だけでは説明しにくい並行作業を理解できるかを見る。

```mermaid
gitGraph
  commit id: "edition-1"
  branch correction
  checkout correction
  commit id: "fix-units"
  commit id: "check-proof"
  checkout main
  merge correction id: "edition-1.1"
  branch next-edition
  checkout next-edition
  commit id: "new-chapter"
  commit id: "new-figures"
  checkout main
  commit id: "archive-copy"
  merge next-edition id: "edition-2"
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 7 受入担当と編集担当の引継ぎ

工程だけでなく責任の移る場所を示す。受入、編集、公開の境界をまたぐ矢印を中心に読む。差戻し先が担当の境界を越える場合にも、その理由を本文で説明する。ベータ構文のため、添付版の同梱エンジンに合わせてキーワードを固定している。

```mermaid
swimlane-beta TB
  subgraph Intake
    A[Receive records]
    B[Assign identifiers]
    C[Check permissions]
  end
  subgraph Editorial
    D[Write descriptions]
    E[Review evidence]
    F[Prepare reading copy]
  end
  subgraph Publication
    G[Check page proof]
    H[Approve edition]
    I[Publish catalogue]
  end
  A --> B --> C --> D --> E --> F --> G --> H --> I
  E --> C
  G --> F
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 8 原稿確認を支援する作業の流れ

作業、参照資料、道具、判断、書き出しを違う形で示した。図はエージェントを実行する指示ではなく、レビュー支援の設計を読むための例である。参照する点線と処理が進む矢印を区別し、外部サービスのアイコンや追加の取得に依存しない。

```mermaid
agentflow-beta TB
  input["Manuscript"]@{ shape: input }
  scope["Read the brief"]@{ shape: task }
  inspect["Inspect references"]@{ shape: task }
  guide["Editorial policy"]@{ shape: refdoc }
  check["Check tables"]@{ shape: tool }
  decision["Issues resolved"]@{ shape: decision }
  revise["Prepare corrections"]@{ shape: task }
  output["Write review report"]@{ shape: action }
  input --> scope --> inspect --> check --> decision
  inspect -.- guide
  decision --> output
  decision --x revise
  revise --> inspect
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 9 貸出の情報が変わる順序

画面からの要求と、その結果として記録された出来事を分ける。たとえば貸出を要求した時点で、貸出が承認されたことにはならない。読み取り用の一覧は出来事から状態を見せる。横に長くなりやすい図なので、ラベルの短さと紙面への収まりを確認する。

```mermaid
eventmodeling
  tf 01 ui Catalogue
  tf 02 cmd RequestLoan
  tf 03 evt LoanRequested
  tf 04 rmo PendingLoans
  tf 05 ui StaffDesk
  tf 06 cmd ApproveLoan
  tf 07 evt LoanApproved
  tf 08 rmo ActiveLoans
  tf 09 cmd RecordReturn
  tf 10 evt ItemReturned
  tf 11 rmo AvailableItems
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
