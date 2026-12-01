# 紙筒の受渡手順と状態

架空の紙筒を回収して再利用する工程を、三つの視点で記録します。手順図は作業の順番、構成図は置き場所、やり取り図は受取の合図を示します。同じ形の矢印でも意味が異なるため、図ごとに説明を添えます。

## 手順の分岐

```mermaid
flowchart TD
  A[紙筒を受け取る] --> B{表面は乾いているか}
  B -->|はい| C[番号を照合する]
  B -->|いいえ| D[乾燥棚へ置く]
  D --> C
  C --> E[回収記録を閉じる]
```

節点は5個、矢印は5本です。乾燥棚から番号照合へ戻る線があり、乾燥しただけでは記録を閉じません。

## 置き場所の構成

```dot
digraph Shelf {
  graph [rankdir=LR];
  node [shape=box, fontname="Noto Sans JP"];
  reception [label="受取台"];
  dry [label="乾燥棚\n長い紙筒の仮置き"];
  check [label="照合台"];
  complete [label="完了棚"];
  reception -> dry [label="湿りあり"];
  reception -> check [label="乾燥済み"];
  dry -> check;
  check -> complete;
}
```

節点は4個です。長いラベルが枠の外へはみ出さず、日本語の二行ラベルが図全体の高さへ反映されることを確認します。

## 受取の合図

```plantuml
@startuml
participant "運び手" as Courier
participant "記録係" as Clerk
participant "保管係" as Keeper
Courier -> Clerk : 紙筒と札を渡す
Clerk -> Clerk : 番号を照合
Clerk -> Keeper : 保管位置を確認
Keeper --> Clerk : 棚番号を返す
Clerk --> Courier : 受取印を渡す
@enduml
```

参加者は3人、メッセージは自己メッセージを含め5本です。最後の返答が欠けると運び手が手続きを終えられません。

## 数量の確認

$$
R = A - D,\qquad A=18,\ D=6,\ R=12
$$

架空の数量は到着18本、払い出し6本、残数12本です。図の意味を数量式へ混ぜず、別の確認として記録します。
