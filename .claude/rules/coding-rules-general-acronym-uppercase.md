---
paths:
  - "**/*.go"
  - "**/*.ts"
  - "**/*.tsx"
  - "**/*.js"
  - "**/*.jsx"
  - "**/*.py"
  - "**/*.swift"
  - "**/*.kt"
  - "**/*.rb"
  - "**/*.rs"
  - "**/*.java"
  - "**/*.c"
  - "**/*.cpp"
  - "**/*.h"
  - "**/*.m"
  - "**/*.mm"
  - "**/*.dart"
---
# 識別子の中のよく知られた略語は大文字のまま書く

すべてのプログラミング言語に共通するルール (決定: owner の指示。起票元: https://github.com/bannzai/castle/issues/2748 、 https://github.com/bannzai/castle/issues/2750 )。

## 適用するリポジトリ

owner が bannzai のリポジトリ (`gh repo view --json owner` の `owner.login` が `bannzai`) にだけ適用する。他の owner のリポジトリ (業務委託先・Sukidayo-app 等) では、そのリポジトリの既存の書き方に従う。

## ルール

- 普段の文章で全部大文字で書く略語 (ID・URL・API・HTTP・HTTPS・JSON・HTML・UUID・SDK・UI 等) は、camelCase・PascalCase の識別子 (変数・引数・フィールド・型・関数の名前) の途中や末尾でも大文字のまま書く (`userID`・`moveIDs`・`imageURL`・`DocumentID`・`fetchUserByID`・`parseJSON`)
- 識別子の先頭に来る時は、その識別子の大文字小文字の規則に従う (camelCase なら `id`・`idToken`・`url`・`urlString`、PascalCase なら `IDToken`・`URLSession`)。snake_case の言語では `user_id`・`image_url` のままにする
- 外部が決めた名前はそのまま使う。SDK・フレームワークの API 名、外部 API の JSON のキー、既にデータが入っている DB のフィールド名・カラム名が当たる。改名すると動かなくなるか、保存済みデータの移行が要るため
- 新しく書く名前に適用する。既存の名前の改名は依頼された時だけ行う (リポジトリごとに、保存済みデータのフィールド名の移行が要るかで判断が変わるため)

## 悪い例

```typescript
const redeemedMoveId = card.moveId;
function fetchUserById(userId: string) {}
const avatarImageUrl = new URL(profile.photoURL);
```

## 良い例

```typescript
const redeemedMoveID = card.moveId; // moveId は保存済みの Firestore のフィールド名
function fetchUserByID(userID: string) {}
const avatarImageURL = new URL(profile.photoURL);
```
