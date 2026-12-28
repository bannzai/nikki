---
paths:
  - "**/test/**"
  - "**/tests/**"
  - "**/spec/**"
  - "**/__tests__/**"
  - "**/*_test.*"
  - "**/*.test.*"
  - "**/*-test.*"
  - "**/*_spec.*"
  - "**/*.spec.*"
  - "**/*-spec.*"
  - "**/*Test.swift"
  - "**/*Tests.swift"
---
# 許可・拒否リストの各項目には「該当して止まる入力」と「似ているが通る入力」の両側のテストを置く

すべてのプログラミング言語に共通するルール。許可リスト・拒否リスト・パターン照合 (コマンド名・ファイル名・拡張子・正規表現) で振る舞いを分ける実装を追加・変更する時に適用する。

## ルール

- リスト (許可・拒否・パターン) に項目を追加・変更する時は、その項目ごとに 2 種類のケースをテストに置く。「項目に該当して止まる (拒否される・弾かれる) 入力」と「項目と似ているが該当せず通る入力」の両側
- 「通る側」は、項目と無関係な入力ではなく、同じコマンド名・同じ拡張子・同じ形の文字列など、項目に近い入力にする。無関係な入力が通ることは項目の境界を検証しない
- 片側しか書けない項目は、その項目の境界が決まっていないとみなし、実装前に境界を確認する (その名前のコマンドのどの呼び出し方がその振る舞いをするかを man・公式ドキュメントで読む)。境界を確認してから両側のケースを書き、それから実装する

## 理由

片側のケースだけでは、項目の境界が広すぎても狭すぎてもテストが通る。両側のケースを項目ごとに書くと、書く時点で境界を決めざるを得ず、実装した時点で境界の誤りに気づける。

実例: bannzai/SecChain の Claude Code PreToolUse hook ( https://github.com/bannzai/SecChain/pull/50 )。hook は `set` / `export` / `declare` / `typeset` を「環境を印字するコマンド」の拒否リストに入れ、引数の有無を見ずに拒否していた。そのため `sh -c 'set -euo pipefail; npm ci && npm test'` や `export NODE_ENV=production; npm start` のように何も印字しない使い方まで拒否されていた。初版のテスト (commit 45dc384) は 39 件あったが、これらの builtin について「通すべき側」のケースが 1 つも無く、境界の誤りは実装後の監査まで見つからなかった。修正 (commit 126ccfc) は builtin ごとに「引数なし・属性オプションだけ (`export -p`・`declare -x`) は印字するので拒否」と「設定するオプション・名前・代入がある (`set -euo pipefail`・`export NODE_ENV=production`・`declare -r LIMIT=1`) は印字しないので通す」の両側を置いた (起票元: https://github.com/bannzai/castle/issues/1200 )。

## 悪い例

拒否リストに `export` / `declare` / `typeset` を足したのに、テストには止まる側しか無い (通る側が無いので、引数付きの呼び出しまで拒否されていても気づけない)。

```sh
denied Bash command "secchain run -- sh -c 'export'"
denied Bash command "secchain run -- sh -c 'declare -p'"
denied Bash command "secchain run -- sh -c 'typeset -x'"
```

## 良い例

項目ごとに、止まる側と、同じコマンド名で通る側を並べる。境界は「引数なし」「属性オプションだけ」「名前あり」「代入あり」の形ごとに分けて置き、どの形が境界のどちら側かをケースから読めるようにする。

```sh
# 1. No arguments: the builtin prints the whole environment.
denied Bash command "secchain run -- sh -c 'export'"
# 2. Attribute option only (no name): `export -p`, `declare -x` and `typeset -x` list every
#    exported variable with its value, so an option alone is not a reason to pass.
denied Bash command "secchain run -- sh -c 'export -p'"
denied Bash command "secchain run -- sh -c 'declare -x'"
denied Bash command "secchain run -- sh -c 'typeset -x'"

# 3. A name to act on (with or without an option): nothing is printed.
allowed Bash command "secchain run -- sh -c 'export -n NAME; ./run.sh'"
# 4. An assignment: nothing is printed.
allowed Bash command "secchain run -- sh -c 'export NODE_ENV=production; npm start'"
allowed Bash command "secchain run -- sh -c 'declare -r LIMIT=1; ./run.sh'"
```

## 既存ルールとの関係

- `bannzai-skill-rules.md` (同ディレクトリ) の「意味のあるテスト」(正常系と異常系の両方をテストする) は skill のスクリプト全般に対する要件。本ルールはそれをリスト・パターン照合の項目単位に具体化したもので、対象は skill に限らない
- 機械検査: 片側だけのテストを差分から判別する検査は置いていない (経緯: commit c741b9dc6)。判定はレビューと本ルールの読みで行う
- 機械検査 (castle の Bash の guard の hook だけ): git のグローバル hook (`~/.claude/hooks/git/castle-git-hook` の pre-push) が、guard を変えた push で `~/.claude/scripts/check-guard-regressions` を実行し、過去に差し戻された入力とその型から作った変種のうち、変更の前の guard が通し後の guard が止めるものを標準エラーに出して記録する。push は止めない (記録だけの期間と、止める段階へ進める条件: ADR 0149 `~/.claude/documents/adr/0149-record-guard-regressions-against-past-inputs-on-push.md`)。対象の guard と検出の条件はスクリプトのヘッダーが SSOT。検出が出た時は、意図しない止めすぎなら直して通る側のテストを足し、意図した止め方なら PR 本文にその旨と件数を書く (起票元: https://github.com/bannzai/castle/issues/3659 )
