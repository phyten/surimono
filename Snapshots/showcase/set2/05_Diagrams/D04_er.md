# 収蔵品と箱の関係

この資料は架空の霧灯記録室で使う設計資料であり、登場する組織、工程、数量はすべて作例です。

箱の順番は収蔵群の中でだけ意味を持つ。点検結果から箱の位置を逆算しない設計とし、位置変更と点検を別々に記録する。

## 図 1 収蔵記録の関連

点検を受けていない資料も保持できる。箱は必ず一つ以上の資料を含む。

```mermaid
erDiagram
COLLECTION ||--o{ BOX : "箱を持つ"
BOX ||--|{ ITEM : "資料を含む"
ITEM ||--o{ INSPECTION : "点検される"
COLLECTION {
 string code PK
 string title
}
BOX {
 string code PK
 string collection_code FK
 int position
}
ITEM {
 string code PK
 string box_code FK
 string condition
}
INSPECTION {
 int sequence PK
 string item_code FK
 string result
}
```

**読取りの基準 D04-1**。図の入口から出口までを追い、分岐、ラベル、凡例の関係を確認する。小さい画面では一部の文字が読めても、紙面の右端や下端が欠けていることがある。全体図と末尾のラベルを同時に確認する。

## 判断記録

箱の順番は収蔵群の中でだけ意味を持つ。点検結果から箱の位置を逆算しない設計とし、位置変更と点検を別々に記録する。

図は本文の説明と一緒に保持する。図を次のページへ送ったときに、その図の見出しだけが前のページに取り残されないことを確認する。独立した図の保存では背景、端点、凡例を含める。

- 4実体、3関連があり、COLLECTION/BOX/ITEM/INSPECTIONの見出しが読める。
- 1箱に1件以上の資料、1資料に0件以上の点検が対応する。PK/FKと属性行が欠落しない。

末尾識別子: D04-END
