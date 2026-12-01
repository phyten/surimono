# 構造とふるまいを読む図のアトラス

[TOC]


この資料は、図を資料の中で読むための長文アトラスです。架空の地域資料館と冊子制作を共通の題材にし、図ごとに何を読み取るかを説明します。数値、日程、組織、履歴はすべて検証用の設定です。実際の業務実績やSurimonoの性能測定結果を示すものではありません。

図は一つにつき一つの関係を中心に描いています。すべてを大きな図へまとめると縮小され、紙で文字を読めなくなるためです。詳細な条件は本文へ置き、図の中には短い名前を使います。色だけで意味を分けず、形、線種、ラベルを組み合わせています。原稿を開いて図として読めること、PDFへ出しても線と文字が保たれること、冊子へ配置しても説明を追えることを順に確認してください。

ここで使う構文は添付されたSurimonoの同梱Mermaid 12.2.0を基準にしています。最新のウェブ上の例がそのまま同梱版へ適用できるとは限りません。ベータの図はキーワードに `-beta` が残っています。クリック動作、外部画像、追加のアイコンパックは使いません。図を描くためにネットワーク上のサービスへ原稿を送る必要はありません。


## 1 公開前の確認と差戻し

開始から配布までの順序に、出典確認と校正の二つの差戻しを含めた。差戻しは失敗ではなく、確認が完了していない状態である。矢印のラベルで分岐条件を明示し、担当が戻る場所を曖昧にしない。紙に出したときは条件の文字と矢印が重ならないかを確認する。

```mermaid
flowchart TD
  A["原稿を受け取る"] --> B["資料番号を確認"]
  B --> C{"出典と権利を確認できるか"}
  C -->|はい| D["本文と図表を校正"]
  C -->|いいえ| E["確認事項と担当を記録"]
  E --> B
  D --> F{"修正が必要か"}
  F -->|必要| G["修正版を作成"]
  G --> D
  F -->|不要| H["読むPDFを作成"]
  H --> I["原寸で紙面を確認"]
  I --> J["版を確定して配布"]
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 2 要求と保存済み版の受渡し

時間は上から下へ進む。目録の検索と実際のファイル取得を分け、どの版を読んだかが途中で変わらない設計を表した。失敗時にも利用者が指定した資料番号を失わない。戻りの矢印、分岐の枠、登場人物の名前が紙面で識別できるかを見る。

```mermaid
sequenceDiagram
  autonumber
  actor Reader as 読者
  participant Viewer as ビューア
  participant Index as 目録
  participant Store as 保存領域
  Reader->>Viewer: 資料番号を指定
  Viewer->>Index: 公開版を問い合わせ
  Index-->>Viewer: 版と利用条件
  Viewer->>Store: 指定した版を読む
  alt ファイルを読める
    Store-->>Viewer: 本文と画像
    Viewer->>Viewer: 図表とページを準備
    Viewer-->>Reader: 紙面を表示
  else 読めない
    Store-->>Viewer: 読取エラー
    Viewer-->>Reader: 対象を残して理由を表示
  end
  Reader->>Viewer: 読むPDFを書き出す
  Viewer-->>Reader: 同じ版のPDF
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 3 資料と版と派生ファイル

一つの資料は複数の版を持ち、各版に画像やPDFなどのファイルが付く。利用条件をファイル名へ埋め込まず、版に関係付けた情報として持つ例である。多重度の記号を読むことで、一つだけ持つ関係と複数持つ関係を区別できる。表のようなクラスの枠と関連線を確認する。

```mermaid
classDiagram
  class ArchiveRecord {
    +String recordId
    +String title
    +currentVersion()
  }
  class RecordVersion {
    +Integer number
    +Date approvedAt
    +String checksum
  }
  class Asset {
    +String role
    +String mediaType
    +Integer bytes
  }
  class Rights {
    +String accessLevel
    +Date reviewOn
  }
  class Observation {
    +String author
    +String evidence
  }
  ArchiveRecord "1" *-- "1..*" RecordVersion : versions
  RecordVersion "1" *-- "1..*" Asset : files
  RecordVersion "1" --> "1" Rights : governedBy
  ArchiveRecord "1" o-- "0..*" Observation : evidence
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 4 校正の状態遷移

状態は画面上の表示名だけではなく、次に許される操作の条件を表す。公開後に条件が変わった場合は、単純に下書きへ戻すのではなく、公開制限の状態を通る。複合状態の枠と内部の開始・終了が読めるかを確認する。状態名は短く保ち、日本語の遷移理由で動作を補った。

```mermaid
stateDiagram-v2
  [*] --> Received
  Received --> Draft : 受入確認
  Draft --> InReview : 校正を依頼
  InReview --> Draft : 修正が必要
  InReview --> Approved : 校正完了
  Approved --> Published : 公開を開始
  Published --> Superseded : 次版を公開
  Published --> Restricted : 公開条件が変化
  Restricted --> InReview : 再確認
  Superseded --> [*]
  state InReview {
    [*] --> Content
    Content --> Figures
    Figures --> Paper
    Paper --> [*]
  }
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 5 貸出記録のデータ構造

資料の分類、貸出、点検を別の記録にする。貸出がない資料も存在する一方、資料群には少なくとも一つの資料が属するという例である。主キーと外部キーの表示、属性の列、関係の端にある記号を確認する。個人の実データは含めていない。

```mermaid
erDiagram
  READER ||--o{ LOAN : makes
  ITEM ||--o{ LOAN : appears_in
  COLLECTION ||--|{ ITEM : contains
  ITEM ||--o{ INSPECTION : receives
  STAFF ||--o{ INSPECTION : performs
  READER {
    string reader_id PK
    string display_name
  }
  ITEM {
    string item_id PK
    string collection_id FK
    string title
  }
  LOAN {
    string loan_id PK
    string reader_id FK
    string item_id FK
    date returned_on
  }
  INSPECTION {
    string inspection_id PK
    string item_id FK
    string staff_id FK
  }
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 6 出力要件と確認手段

要件とその確認方法を対応付ける。確認方法が存在することと、実際に確認を終えたことは異なる。この図は計画を表すもので、試験結果ではない。枠内の識別子と説明、関係の方向を読み、表と併用したときに要件を追えるか確認する。

```mermaid
requirementDiagram
  requirement readable {
    id: R01
    text: Paper text remains readable
    risk: medium
    verifymethod: test
  }
  requirement complete {
    id: R02
    text: Every source section is present
    risk: high
    verifymethod: inspection
  }
  requirement offline {
    id: R03
    text: Local resources open offline
    risk: medium
    verifymethod: demonstration
  }
  element paper_trial {
    type: "test"
  }
  element content_check {
    type: "inspection"
  }
  paper_trial - verifies -> readable
  paper_trial - verifies -> offline
  content_check - verifies -> complete
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 7 文書公開の利用者と外部関係

システムの内部実装より先に、誰が何のために関わるかを示した。保存領域と印刷の作業は役割が異なる。図を見た読み手が、公開の責任と原本保存の責任を取り違えないことが目的である。枠の題名と説明が小さくなりすぎないかを見る。

```mermaid
C4Context
  title Local archive context
  Person(reader, "Reader", "Reads and prints public records")
  Person(editor, "Editor", "Maintains descriptions and evidence")
  System(archive, "Archive", "Catalogue and published reading files")
  System_Ext(storage, "Preservation storage", "Maintains fixed source versions")
  System_Ext(print, "Print workflow", "Produces reading copies")
  Rel(reader, archive, "Finds records")
  Rel(editor, archive, "Approves descriptions")
  Rel(archive, storage, "Reads approved versions")
  Rel(reader, print, "Prints downloaded files")
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 8 読み取りパイプラインの構成

標準で組み込まれたアイコンだけを使った構成図である。原稿、読み取り、組版、成果物という責務を区別する。図の矢印はファイルを勝手に更新する意味ではなく、読み取った内容が次の処理へ渡ることを示す。外部のアイコンパックや画像を必要としない。

```mermaid
architecture-beta
  group local(cloud)[Local workspace]
  service source(disk)[Source] in local
  service reader(server)[Reader] in local
  service layout(server)[Layout] in local
  service pdf(disk)[Reading PDF] in local
  source:R --> L:reader
  reader:R --> L:layout
  layout:R --> L:pdf
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 9 ページを作る部品の配置

この図は処理の流れではなく、紙面を構成する情報の位置関係を示す。列をまたぐ部品と一列だけを使う部品を混在させた。情報量に応じて枠が過度に細くならないか、矢印が隣のラベルを隠さないかを確認する。実際の用紙レイアウトを固定する指示ではない。

```mermaid
block-beta
  columns 3
  title["Title and metadata"]:3
  toc["Contents"] body["Body text"] notes["Notes"]
  figure["Vector figure"]:2 caption["Caption"]
  table["Table and units"]:3
  refs["References"]:3
  title --> body
  body --> figure
  figure --> table
  table --> refs
```

**読み取りの確認**：図の主な関係を本文を見ずに一文で説明し、その説明が図の前の段落と一致するか確認します。線が途中で切れていないか、文字が枠に隠れていないか、拡大と縮小で意味が変わらないかを見ます。

## 10 閲覧者と管理担当の操作

利用者の目的を中心にした図で、画面数や内部メソッド数を表していない。閲覧する人と公開判断を行う人を区別し、それぞれの操作を境界の中へ配置した。人物、楕円、境界の組合せと日本語の説明が続けて読めるかを確認する。

```mermaid
usecase-beta
  direction TB
  actor Reader("Reader")
  actor Editor("Editor")
  systemBoundary "Archive service"
    Search("Find a record")
    Read("Read a version")
    Print("Print a copy")
    Describe("Describe a record")
    Approve("Approve publication")
  end
  Reader --> Search
  Reader --> Read
  Reader --> Print
  Editor --> Describe
  Editor --> Approve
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
