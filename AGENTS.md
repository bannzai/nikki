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

本リポジトリは QA.md 体系で手動 QA を管理する (整備: setup-qa skill、実施・記録: run-qa skill)。ルートの `QA.md` が起点で、feature ごとの QA.md がテスト項目と最終実行記録を持つ。

- 機能実装・UI 変更を含む PR は、作成前に該当 feature の QA を実施し、結果 (チェック・エビデンス・`last_verified_commit` / `last_verified_at`) を QA.md に記録する。未検証の項目は未検証である旨を QA.md に明記する (検証したことにしない)
- QA 対象 feature・対象外 feature・横断確認項目はルート `QA.md` を参照する
- QA.md のフォーマットは setup-qa skill の `references/qa-md-format.md` を SSOT とする (skill が無い環境では本リポジトリの既存 QA.md の形式に合わせる)
- 新規 feature の追加時は setup-qa skill の雛形で対応する QA.md を新設する
<!-- qa-config end -->
