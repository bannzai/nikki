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
# デフォルト値には選定根拠を書く

すべてのプログラミング言語に共通するルール。

## ルール

- Optionalのフォールバック、関数引数のデフォルト値、定数として定義する既定値など、既定の挙動を決める固定値には、その値を選んだ根拠をコメントで書く
- 根拠には、出典、制約、実測結果、仕様上の意図など、後から値の妥当性を検証できる情報を書く
- 値そのものやコードを読めば分かる挙動はコメントで繰り返さない。書くのは「何をしているか」ではなく「なぜその値なのか」とする（`coding-rules-general-single-source-info.md` を参照）

## 悪い例

```typescript
const timeoutMs = config.timeoutMs ?? 30000;
```

```go
retries := cfg.Retries
if retries == 0 {
	retries = 3
}
```

## 良い例

```typescript
// 外部APIの実測レスポンスタイム（p99）に余裕を持たせるため。
const timeoutMs = config.timeoutMs ?? 30000;
```

```go
// サービスのSLAで許容されている最大リトライ回数に合わせるため。
retries := cfg.Retries
if retries == 0 {
	retries = 3
}
```

## 機械検査

git のグローバル hook (`~/.claude/hooks/git/castle-git-hook` の pre-commit) が、信頼したリポジトリの commit で `~/.claude/scripts/check-missing-value-rationale --staged` を実行し、差分で足した選定根拠のコメントの無い固定値・既定値を検出すると commit を止める。検出する言語・形と検出しない形はスクリプトのヘッダーが SSOT。止められた時は値のすぐ上か同じ行の後ろに根拠を書いてやり直し、選んだ値でない行・根拠のコメントのある値を検出した誤検知の時だけ、出力された `CASTLE_MISSING_VALUE_RATIONALE_ACK` の値で通して誤検知の行を PR body に書く。検査が見るのはコメントの有無だけで、検査の対象外の形 (式の中に直接書いた数・文字列の定数・`if x == 0 { x = 3 }` の形のフォールバック等) と、コメントの中身 (値の言い換えになっていないか) は観点レビュー (codex-code-review skill の coding-style) が見る (起票元: https://github.com/bannzai/castle/issues/3349 。最初から止める根拠の実測: ADR 0132 `~/.claude/documents/adr/0132-block-commit-on-missing-value-rationale-from-first-day-with-past-commit-trial.md`)

## 既存ルールとの関係

- `coding-rules-general-no-default-for-external-source-of-truth.md` は、ストア・サーバー・外部 API が正を持つ値にクライアント側のデフォルト値を置かないルール。本ルールが求める選定根拠のコメントは、クライアントが正を持つ値にだけ適用する
- `coding-rules-general-verify-value-ownership.md` は、複数の主体で共有されうる保存先から読んだ値を、帰属を示す識別子と照合せずに表示・流用しないルール。識別子が一致しない値を既定値の代わりに使うことは、根拠をコメントで書いても認められない
