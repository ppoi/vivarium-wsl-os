# 開発プロセス

Written for: このプロジェクトの開発者（人）とコーディングエージェント。

> 状態: 決定。小規模開発を前提に、手順をできるだけ簡素にしている。

## 1. 流れ

| 段階 | 担当 | 内容 |
|---|---|---|
| 要件 | 人 | `docs/requirements.md` をPRで更新する |
| Issue化 | エージェントが草案、人が承認 | 要件を小さなIssueに分解する。1 Issue = 1 PR を目安にする |
| 実装 | エージェント | `issue-<番号>-<概要>` ブランチで実装し、ローカル検査を実行する。PRを作成する（本文に `Closes #番号` と検査結果を書く） |
| CI | GitHub Actions | PRでShellCheck・actionlint・PRのコミットの秘密情報の検査（gitleaks）などの軽い検査のみ実行する。イメージのフルビルドはPRでは行わない。Actions の更新は Dependabot が PR で提案し、人がレビューし、エージェントにマージを依頼する |
| レビュー・統合 | 人がレビュー、エージェントがマージ | 人がレビューし、エージェントにマージを依頼する。エージェントは rebase and merge でマージし、作業ブランチ（リモートとローカル）を削除して、ローカルの `main` を最新化する。依頼が無い PR はマージしない |
| リリース（手動） | 人 + Actions | 人が `main` 上にタグ `X.Y.Z` を作成する → Actionsを手動実行する（入力: タグ） → rootfs・SBOM・チェックサムを生成し、Draft の GitHub Release に添付する |
| 受入 | 人（Windows/WSL） | 受入チェックリスト（`requirements.md` 第7章）を手動で実施する。合格後に Release を Publish する。対象は、手動リリースと、自動リリースがドラフトで止めた版とする |
| リリース（自動） | Actions（定期実行） | 月次のパッケージ更新と、週次の緊急の脆弱性対応を行う。自動検証に合格したら、タグの作成から公開までを workflow が行い、所有者に通知する。Docker のメジャー更新を含む場合はドラフトで止める。月次は動いている。週次はまだ動いていない（[release.md](release.md) の「2.4 自動リリースの流れ」） |

## 2. 簡素化の方針

- ブランチは `main` と作業ブランチのみとする。開発用の release ブランチは作らない。例外は `released` で、自動リリースのために最新の正式リリースのコミットを指すだけに使う（[release.md](release.md) の「4. 公開」）。
- `main` は常に正とする。個人開発のため、ブランチ保護（ruleset）は導入しない。
- エージェントは `main` へ直接pushしない。必ず作業ブランチを作成し、PRを通したレビューを経る。この禁止事項は `AGENTS.md` に明記する。ruleset がないため、GitHub 側では強制されない点に注意する。
- ADRフォルダは作らず、`docs/decisions.md` に決定を1行ずつ追記する。
- 進捗管理は GitHub Issues に一本化する。バックログ文書は作らない。
- 手動リリースと、自動リリースがドラフトで止めた版の受入ゲートは、「Draft Release → 手動受入 → Publish」の一段に留める。自動の正式リリースでは、自動検証の合格で実機受入に代える。
- 自動リリースを行うのは、レビュー済みの workflow だけとする。エージェントは、リリースとタグの作成を行わない（`AGENTS.md`）。

## 3. GitHub認証（エージェント用）

- トークンは fine-grained PAT を使う。リポジトリごとに1つ発行し、他のリポジトリには使わない。
- 権限は `contents`、`pull requests`、`issues` の書き込み、`metadata` の読み取りに限定する。`issues` の書き込みは、エージェントがIssueを草案として作成するために必要である。Issue の参照にも同じ権限が必要である。
- エージェントの Issue 操作は次のとおりとする。
  - 許可: 新しいIssueの登録、本文の変更、コメントの追加
  - 禁止: Issueの削除、Issueのクローズ、担当者（assignees）の変更、ラベルの変更
- 禁止事項は GitHub 側で強制できない（`issues` の書き込み権限は全操作を許すため）。`AGENTS.md` に明記し、ルールとして守る。
- トークンはホスト側の環境変数に置く。変数名はプロジェクトごとに分ける。
- 変数名は `GH_TOKEN_<リポジトリ名>` とする。リポジトリ名は大文字にし、ハイフンをアンダースコアに置き換える。例: `vivarium-wsl-os` → `GH_TOKEN_VIVARIUM_WSL_OS`
- 変数名は大文字の英数字とアンダースコアのみを使う。
- ホスト側に汎用名の `GH_TOKEN` や `GITHUB_TOKEN` を置かない。すべてのコンテナに同じトークンが渡るのを防ぐためである。
- トークンの値を `devcontainer.json` やリポジトリ内のファイルに書かない。
- 各プロジェクトの `devcontainer.json` で `remoteEnv` を使い、自分の変数を `GH_TOKEN` にマップする。リビルドなしで値を変更できる。本リポジトリでは `GH_TOKEN` に `GH_TOKEN_VIVARIUM_WSL_OS` をマップ済みである。
  ```jsonc
  "remoteEnv": {
    "GH_TOKEN": "${localEnv:GH_TOKEN_VIVARIUM_WSL_OS}"
  }
  ```
- リポジトリ名を変更した場合は、変数名と `remoteEnv` を合わせて更新する。
- 有効期限は90日とする。発行時に必ず期限を設定し、「無期限」は選ばない。
- 期限は `docs/decisions.md` に日付で記録し、期限切れ前に更新する。
- 更新は次の順序で行う。
  1. 新しいトークンを発行する
  2. ホスト側の環境変数を新しい値に差し替える
  3. 古いトークンを失効させる
- 漏えいが疑われる場合は、期限を待たずに直ちに失効させる。
- `gh` CLI は DevContainer の feature `ghcr.io/devcontainers/features/github-cli:1` で導入する。`.devcontainer/devcontainer.json` に設定済みである。
- git のユーザー情報（`user.name`、`user.email`）は、VSCode が注入するグローバル設定をそのまま使う。リポジトリや DevContainer には設定を書かない。
- `gh auth login` の結果は永続化しない。トークンをディスクに残さないためである。
- `contents` の書き込み権限では `main` への push が技術的には可能である。PRの書き込み権限では、依頼されていない PR のマージも可能である。どちらも禁止はルールで守る。

## 4. 必要ドキュメント

| パス | 目的 | 作成タイミング |
|---|---|---|
| `README.md` | 概要と各文書へのリンク | 既存を更新 |
| `docs/requirements.md` | 要件（TO BE） | 最初（ドラフト済み） |
| `docs/development-process.md` | 本書。開発・リリースの流れ | 最初（ドラフト済み） |
| `docs/getting-started.md` | 開発スタートアップガイド（ホストPCからDevContainer起動まで） | 最初（ドラフト済み） |
| `docs/decisions.md` | 決定記録（日付・決定・理由の表） | 最初 |
| `AGENTS.md` | エージェントの作業ルール（要件の読み方、検査コマンド、禁止事項） | 最初 |
| `.github/pull_request_template.md` | 受入条件・検査結果・未実施の手動テストの記載欄 | 最初 |
| `.github/ISSUE_TEMPLATE/task.md` | Issueの目的・受入条件・セキュリティ影響の記載欄 | 最初（作成済み） |
| `docs/user-guide.md` | 利用マニュアル（導入、DevContainer利用、更新、復旧、トラブルシュート） | 初回リリースできる状態になってから作成 |
| `docs/development.md` | 開発環境、ローカル検査、DevContainerに入れるツール一覧 | 開発開始時 |
| `docs/release.md` | リリース手順、受入チェックリスト、ロールバック | 作成済み（初回リリース前に実機で手順を確認する） |

## 5. 未決事項

- なし
