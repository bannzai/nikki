<!-- ai-review-config begin -->
<!--
このブロックは自動生成です。直接編集せず、テンプレートを更新してから再生成してください。
内容は AI コードレビュー時の挙動指示であり、コードベース自体への規約ではありません。
-->

## レビュー時の応答スタイル

- 応答は日本語で行う

## レビュー範囲外

以下は自動レビューで指摘しない (別の検出経路があるため):

- コンパイルエラー・型エラー (ローカル/CI のビルドで検出される)
- Lint/フォーマット違反 (リンター・フォーマッターで検出される)
<!-- ai-review-config end -->

## プラットフォーム別の動作確認

Nikki は同一コードで iOS と macOS の両方をビルドする。プラットフォームで挙動が違うことが予想される変更
(コンテキストメニュー・ジェスチャ・キーボードショートカット・ウィンドウ/シートの出し方・`#if os(...)` を含む変更など) は、
ビルドが通っただけで完了とせず、iOS と macOS の両方で実際に動作確認し、それぞれのスクリーンショットを撮って PR に添付する。
片方のプラットフォームで検証できなかった場合は、未検証であることと理由を PR に明記する
(実例: コンテキストメニューが iOS の長押しでは動き、macOS の右クリックでは開けなかった https://github.com/bannzai/nikki/pull/43 )。

## 動作確認の実行場所

ビルド・テスト・Simulator・macOS アプリをどのマシンで動かすかは、このリポジトリでは決めず、ユーザー設定 (`~/.claude/CLAUDE.md` と、verify skill `~/.claude/skills/verify/SKILL.md` の「実行場所の判定」、ios-simulator skill `~/.claude/skills/ios-simulator/SKILL.md` の Phase 1) に従う。下は、このリポジトリに固有の入口だけを書く。

- simtunnel (GitHub Actions macOS Runner 上のリモート iOS Simulator) を使う時: caller workflow は `.github/workflows/simulator-session.yml`。起動・操作・終了の手順と制約は `docs/simtunnel.md`
- ローカルの iOS Simulator を使う時: ユニットテストは `make test` (sim-boot で worktree 固有の Simulator を起動する)、Simulator 向けビルドは `make ios`

<!-- qa-config begin -->
## QA

本リポジトリの手動 QA の項目と実行記録は QA データベース (tansu。 https://github.com/bannzai/tansu ) で管理し、CLI (`tansu`) か MCP サーバー (`tansu mcp`) で読み書きする (整備: setup-qa skill、実施・記録: run-qa skill)。project はこのリポジトリの `owner/repo`、feature はユーザー操作で到達できる機能の単位、item がチェック項目、run が確認結果 1 回分。

- 機能実装・UI 変更を含む PR は、作成前に該当 feature の QA を実施し、結果を HEAD の commit で QA データベースに記録する (`tansu qa record`)。確認できなかった項目は skip / later と理由を記録する (検証したことにしない)
- PR body には `tansu qa export --repo <owner/repo> --format pr-summary --since "$(git merge-base origin/<base> HEAD)"` の出力を貼り、何をどう確認したかをレビューできるようにする
- 再テストが要る feature は `tansu qa verified --repo <owner/repo> --commit "$(git rev-parse HEAD)" --json` で確かめる
- QA の起動方法・ログイン方法・動作確認手段・実行ナレッジ・QA 対象外の feature は project の行の本文を参照する (`tansu query project --json --where repo=<owner/repo>`)
- 何をどこに書くかは setup-qa skill の `references/qa-db-content.md` を SSOT とする。新規 feature の追加時は setup-qa skill の `register_qa.sh` で feature と item を登録する
<!-- qa-config end -->
