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
  - "**/*.dart"
  - "**/*.sh"
  - "**/*.bash"
---
# 中間変数を使わない

すべてのプログラミング言語に共通するルール。

## ルール

- 値を一度しか参照しない中間変数を定義しない
- 式をそのまま引数や返り値として使う

## 悪い例

```go
body := response.Body
defer body.Close()
```

```typescript
const body = response.body;
return body;
```

## 良い例

```go
defer response.Body.Close()
```

```typescript
return response.body;
```

## 機械検査

git のグローバル hook (`~/.claude/hooks/git/castle-git-hook` の pre-commit) が、信頼したリポジトリの commit で `~/.claude/scripts/check-single-use-variables --staged` を実行し、差分で足した 1 度しか参照しない中間変数を検出すると commit を止める。検出する言語・形と、畳むと挙動が変わるため検出しない形はスクリプトのヘッダーが SSOT。止められた時は式に畳んでやり直し、畳むと挙動が変わる時だけ、出力された `CASTLE_SINGLE_USE_VARIABLE_ACK` の値で通して理由を PR body に書く。検査が通っても、検査の対象外の形 (jq 等の埋め込み言語・型を前に書く宣言) は観点レビュー (codex-code-review skill の coding-style) が見る (起票元: https://github.com/bannzai/castle/issues/2868 )
