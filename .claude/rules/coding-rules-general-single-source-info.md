- ドキュメント・コード上のコメント・データ構造・状態管理においてSingle State of Truthの考え方を適用する。同じ情報は2度書かないし、同じ物・同じ状態は2つ存在しないようにする

- 一覧・対応表・定数値など、コードを見ればわかる情報をコメントで繰り返さない
- 設定ファイル (`settings.json`・`config.toml` 等) のキーの値・有無を、別のファイルのコメント・手順書・skill に書き写さない。キー名で指し、値は設定ファイルを正とする。書き写した値は設定を変えた時に古いまま残り、差分の外にあるため観点レビューでも拾えない (起票元: https://github.com/bannzai/castle/issues/4046 。実例: https://github.com/bannzai/castle/pull/4045 で `autoCompactWindow` を変えた時、hook のコメントに書き写した値が古いまま残った)。値を選んだ根拠は、コメントを書ける形式では値のすぐ隣に書き (`coding-rules-general-default-value-rationale.md`（同ディレクトリ）)、書けない形式 (JSON) では ADR に書き (ADR を作らないプロジェクトでは値を変えた commit のメッセージに書き)、キー名から辿れるようにする。決めた時点の値を書く ADR は対象外で、変える時の扱いは write-adr skill に従う
- ロジックについて、コメントには「何をしているか」は書かない (定義の document コメントは省かず、書く中身は `coding-rules-general-document-definitions.md` に従う)
- 構造の定義について、「これは何を表現しているものか」を書く
- ロジックの中の、自分たちのコードの制約を述べるコメント (「消さない」「〜の後に呼ぶ」「変える時は〜も直す」) は書かず、型・実行時の検査・テストで表す。コメントに残すのは、検査で表せない外部の事情 (外部の API・OS・ツールの仕様) だけにする。定義の document コメントが書く契約 (`coding-rules-general-document-definitions.md`) は対象外で、今までどおり書く (起票元: https://github.com/bannzai/castle/issues/4166 )
- データの置き場を足す時に、名前が既にある名前と重なった時の扱いは `no-alias-names.md`（同ディレクトリ）の「足そうとした名前が既にある名前とぶつかった時」に従う
- 中間表現の構造は作らない。ルール・理由・例は `coding-rules-general-no-intermediate-representations.md`（同ディレクトリ）を参照

## 例と経緯の参照

`pre-commit` の `check-duplicated-code` による機械検査の扱いと出典は `~/.claude/documents/rules/coding-rules-general-single-source-info-examples-and-background.md` にある (規約を配ったリポジトリでは `.claude/documents/rules/` の同名のファイル)。重複の検出が出た時とレビューの時に読む。

