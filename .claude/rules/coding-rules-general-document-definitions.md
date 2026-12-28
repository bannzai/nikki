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
# 定義にはdocumentコメントを書く

すべてのプログラミング言語に共通するルール。

## ルール

- 構造の定義（class, struct, enum, property）をした場合はdocumentコメントを書く
- 関数の定義をした場合はdocumentコメントを書く
- documentコメントに書くのは、その定義が何を表しているか (構造) と、何を受け取り何を返すか・副作用・前提 (関数) の契約。処理の手順 (本体を読めばわかる「何をしているか」) は書かない。`coding-rules-general-single-source-info.md` の「ロジックについて何をしているかは書かない」は本体のコメントと document コメントの中身に効き、document コメントを書くこと自体はこちらに従う
- 定義の本体を変えた時と、documentコメント・ヘッダー・テストのコメントを書いた時は、コメントが書く契約 (返すものとその順序・副作用・前提・キーや変数の名前・値の向きと単位) を、その時点の本体と 1 つずつ突き合わせる。本体だけを変えて契約が変わった時はコメントも同じ変更で直し、この変更で消した・変えた仕組みを説明したままのコメント (呼び出し元・テストのコメントを含む) を残さない。コメントの文と本体の食い違いは型・lint・テストで落とせないため、書いた人が突き合わせる (起票元: https://github.com/bannzai/castle/issues/3980 。lint で落とせるかの実測: https://github.com/bannzai/castle/pull/3984 の本文)
- documentコメントの言語は `~/.claude/CLAUDE.md`「基本ルール」に従う（OSS として作成するプロジェクトは英語、それ以外は日本語。下の例は日本語の場合）

## 悪い例

```go
type User struct {
	ID   int
	Name string
}

func CreateUser(name string) *User {
	return &User{Name: name}
}
```

```typescript
interface User {
  id: number;
  name: string;
}

function createUser(name: string): User {
  return { id: 0, name };
}
```

## 良い例

```go
// User はアプリケーションのユーザーを表す。
type User struct {
	// ID はユーザーの一意な識別子。
	ID int
	// Name はユーザーの表示名。
	Name string
}

// CreateUser は指定された名前で新しいUserを作成する。
func CreateUser(name string) *User {
	return &User{Name: name}
}
```

```typescript
/** アプリケーションのユーザーを表す。 */
interface User {
  /** ユーザーの一意な識別子。 */
  id: number;
  /** ユーザーの表示名。 */
  name: string;
}

/** 指定された名前で新しいUserを作成する。 */
function createUser(name: string): User {
  return { id: 0, name };
}
```

## 機械検査

git のグローバル hook (`~/.claude/hooks/git/castle-git-hook` の pre-commit) が、信頼したリポジトリの commit で `~/.claude/scripts/check-missing-document-comments --staged` を実行し、差分で足した document コメントの無い定義を検出すると commit を止める。検出する言語・形と検出しない形はスクリプトのヘッダーが SSOT。止められた時は定義のすぐ上にコメントを書いてやり直し、定義でない行・コメントのある定義を検出した誤検知の時だけ、出力された `CASTLE_MISSING_DOCUMENT_COMMENT_ACK` の値で通して誤検知の行を PR body に書く。検査が見るのはコメントの有無だけで、検査の対象外の形と、コメントの中身 (処理の手順の言い換えになっていないか) は観点レビュー (codex-code-review skill の coding-style) が見る (起票元: https://github.com/bannzai/castle/issues/2977 )
