# 必要な値の代わりに自分たちで作った中間の値を保存しない — 例と経緯

`~/.claude/rules/coding-rules-general-store-required-values-directly.md` (決まりの文) から分けた、悪い例・良い例・既存ルールとの関係・出典。決まりの文はあちらが正で、ここには書かない。判断に迷う時とレビューの時に読む。ファイル名だけで書いた rule は `~/.claude/rules/` のものを指す。

## 悪い例

課金で買える項目ごとに、自分たちで作ったランクを保存し、ランク → 商品 ID の対応表をサーバーとアプリの 2 か所に持っている。項目 → ランク → 商品 ID の 2 段の引き直しになる。

```typescript
// マスターデータ: 項目 → ランク
const rankByItemId: Record<string, number> = { fireball: 1, thunder: 2 };

// サーバーの webhook とアプリの両方に、ランク → 商品 ID の対応表がある
const productIdByRank: Record<number, string> = {
  1: "myapp_itemcard1_100yen",
  2: "myapp_itemcard2_300yen",
};

const productId = productIdByRank[rankByItemId[itemId]];
```

## 良い例

項目ごとに、その項目を買える商品 ID をそのまま保存する。サーバーもアプリも同じマスターデータを読む。

```typescript
// マスターデータ: 項目 → 商品 ID
const productIdByItemId: Record<string, string> = {
  fireball: "myapp_itemcard1_100yen",
  thunder: "myapp_itemcard2_300yen",
};

const productId = productIdByItemId[itemId];
```

## 既存ルールとの関係

- `coding-rules-general-no-intermediate-representations.md` は、SSOT を詰め替えた型・class・struct を作らないルール。本ルールは型ではなく保存する値を扱い、SSOT の値の代わりに自分たちで作った値を保存しないことを定める
- `coding-rules-general-single-source-info.md` は同じ情報を 2 度書かない一般原則。中間の値を置いてよい場合の対応表を 1 か所にすることは、同ルールの適用として書いている
- `no-alias-names.md` は、同じものに 2 つ目の名前を作らないルール。本ルールの中間の値は、名前ではなく保存する値の層で、本当の値の代わりに別の値を置くことを扱う
- `~/.claude/documents/rules/iap-product-identifier-naming.md` は、商品 ID に価格を含め、価格を改定する時は新しい商品 ID を作ると定めている。価格が変わった時は、保存している商品 ID を新しいものに書き換えるのが想定どおりの経路で、商品 ID の価格の部分に依存しないための中間の値を挟む理由にならない

## 出典

- 起票元: https://github.com/bannzai/castle/issues/2752
- 発生元: bannzai/snapmon の Action Card (技を買う課金)。技 → ランク → 商品 ID の 2 段の引き直しから、確かめたランクと違うカードを使う不具合 (https://github.com/bannzai/snapmon/issues/277 ) と作り直し (https://github.com/bannzai/snapmon/issues/290 ) が出た
