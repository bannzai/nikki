# Single State of Truth — 例と経緯

`~/.claude/rules/coding-rules-general-single-source-info.md` (決まりの文) から分けた、機械検査の扱いと出典。決まりの文はあちらが正で、ここには書かない。重複の検出が出た時とレビューの時に読む。

## 機械検査

git のグローバル hook (`~/.claude/hooks/git/castle-git-hook` の pre-commit) が、信頼したリポジトリの commit で `~/.claude/scripts/check-duplicated-code --staged` を実行し、差分で足した行の並び・文字列と同じものがリポジトリの別の場所にもあると、検出の行を標準エラーに出して記録する。commit は止めない (記録だけの期間と、止める段階へ進める条件: ADR 0136 `~/.claude/documents/adr/0136-record-duplicated-code-on-commit-without-blocking.md`)。検出する形と検出しない形はスクリプトのヘッダーが SSOT。検出が出た時は、2 つが同じものを指していれば 1 か所 (関数・定数・共通のファイル) に置いて両方から使う形に直す。検査が拾うのは字面が同じ写しだけで、形が違う同じ値 (既にある定数を使わずに書いた数)・短い値・文書に書き写した一覧と説明・テストの中の写しは観点レビュー (codex-code-review skill の coding-style) が見る。

## 出典

- 機械検査の導入: https://github.com/bannzai/castle/issues/3374 (決定: ADR 0136 `~/.claude/documents/adr/0136-record-duplicated-code-on-commit-without-blocking.md`)
