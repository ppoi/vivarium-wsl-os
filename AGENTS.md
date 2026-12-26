# エージェント作業ルール

Written for: このリポジトリで作業するコーディングエージェント。

## 1. 最初に読むもの

- [docs/requirements.md](docs/requirements.md): 要件。実装の判断基準になる。
- [docs/development-process.md](docs/development-process.md): 開発の流れ、権限、禁止事項。

要件と食い違う指示を受けた場合は、実装を始めずに人へ確認する。

## 2. 作業の流れ

1. Issue を読み、受入条件を確認する。
2. `issue-<番号>-<概要>` の作業ブランチを作成する。
3. 実装し、ローカルで確認できる検査を実行する。
4. PR を作成する。本文に `Closes #<番号>` と検査結果を書く。手動でしか確認できない項目は「未実施」と明記する。
5. PR のレビューは人が行う。人からマージを依頼されるまで待つ。
6. 依頼されたら、CI の成功を確認し、rebase and merge でマージする。
7. マージした後、作業ブランチをリモートとローカルの両方から削除し、ローカルの `main` を最新化する。

```bash
gh pr checks <PR番号>
gh pr merge <PR番号> --rebase --delete-branch
git switch main && git pull --ff-only origin main
```

## 3. 禁止事項

- `main` へ直接 push しない。
- 人から依頼されていない PR をマージしない。依頼は PR ごとに受ける。
- squash merge と merge commit を使わない。
- Issue を削除しない。
- Issue をクローズしない。
- Issue の担当者（assignees）とラベルを変更しない。
- Release を作成、公開、削除しない。
- タグを作成、変更、削除しない。

## 4. 許可される操作（GitHub）

- 新しい Issue を登録する。
- Issue の本文を変更する。
- Issue やPRにコメントを追加する。
- 人がレビューし、マージを依頼した PR を rebase and merge でマージし、その作業ブランチを削除する。`Closes #<番号>` による Issue の自動クローズは、Issue のクローズの禁止に当たらない。

## 5. 認証情報の扱い

- GitHub トークンは環境変数 `GH_TOKEN` から読む。
- トークンの値を、ログ、コミット、PR、Issue、チャット、ファイルに書かない。
- トークンの値を表示するコマンドを実行しない。
- 認証に失敗した場合は、トークンを作り直したり、別の認証方法に切り替えたりせず、人へ報告する。

## 6. 変更時の規則

- 認証の検証（APT の署名検証、TLS 検証）を無効化しない。
- 秘密情報（トークン、鍵、パスワード）をリポジトリに含めない。
- 要件や権限に影響する変更は、Issue の受入条件と照らし合わせる。受入条件に書かれていない範囲を広げない。
- 手動でしか確認できない項目（Windows/WSL の実機確認）を、完了したと書かない。

## 7. 文書の更新

- 実装によって仕様や手順が変わった場合は、同じPRで関連する文書を更新する。
- 決定事項は、`docs/decisions.md` に日付と理由を記録する（同ファイルは作成後に参照する）。

## 8. 検査コマンド

PR を作成する前に、次をすべて成功させる。PR の CI と同じ検査である（詳細は [docs/development.md](docs/development.md) の「3. ローカル検査」）。

```bash
git ls-files -z '*.sh' | xargs -0 -r -n1 bash -n
git ls-files -z '*.sh' | xargs -0 -r shellcheck --external-sources
actionlint
bats tests/
git fetch origin main && bash scripts/scan-repo-secrets.sh origin/main HEAD
```

- 検査対象は git の管理下にあるファイル。新規ファイルは `git add` してから検査する。
- 最後の秘密情報の検査（gitleaks）は、`origin/main` から `HEAD` までのコミットが対象。コミットしてから実行する。
- いずれかが失敗した場合は、原因を直してから再実行する。検査を無効化したり、対象から外したりしない。
