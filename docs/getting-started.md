# 開発スタートアップガイド

Written for: このリポジトリを初めてクローンして開発を始める開発者。

> 状態: ドラフト。「要検証」と書いた項目は、実機で未確認です。

## 1. 前提

ホストPC（Windows）に次が導入されていること。

- Podman for Windows または Docker Desktop
- Git for Windows（Git Credential Manager を含む）
- VSCode と拡張機能 Dev Containers

確認方法:

```powershell
git --version
git config --global credential.helper   # manager などが表示されること
docker info                              # Docker Desktop の場合
podman info                              # Podman の場合（Podman machine が起動していること）
```

Podman を使う場合は、VSCode のユーザー設定（ホスト側。リポジトリには書かない）で、Dev Containers が使うコマンドを `podman` にします。

```jsonc
"dev.containers.dockerPath": "podman"
```

## 2. 開発者個人の認証（Git）

- Git Credential Manager が GitHub の認証を担当します。初回の `git clone` や `git push` でブラウザ認証が開きます。
- この認証は開発者本人のものです。エージェント用のトークンとは別物です。

## 3. エージェント用トークンの設定（ホスト側）

エージェントが GitHub を操作するためのトークンを、ホストの環境変数に設定します。このリポジトリの変数名は `GH_TOKEN_VIVARIUM_WSL_OS` です。

1. fine-grained PAT を発行します。発行条件は [development-process.md](development-process.md) 第3章に従います。

   GitHub での発行手順:

   1. GitHub にログインし、右上のアイコンから **Settings** を開きます。
   2. 左メニューの最下部にある **Developer settings** → **Personal access tokens** → **Fine-grained tokens** を開き、**Generate new token** を選びます。
   3. 次の項目を設定します。
      - **Token name**: 用途が分かる名前（例: `vivarium-wsl-os-agent`）
      - **Expiration**: **Custom** を選び、発行日から90日後の日付を指定します（「無期限」は選ばない）
      - **Resource owner**: このリポジトリの所有者
      - **Repository access**: **Only select repositories** を選び、`vivarium-wsl-os` のみを指定します
      - **Repository permissions**:
        - **Contents**: **Read and write**
        - **Issues**: **Read and write**
        - **Pull requests**: **Read and write**
        - **Metadata**: **Read-only**（自動で選ばれる）
      - それ以外の権限は付与しません
   4. **Generate token** を押し、表示されたトークンを控えます。トークンは画面を閉じると再表示できません。
   5. 有効期限の日付を [decisions.md](decisions.md) に記録します（`docs/decisions.md` は作成後に参照できます）。

   注意点:
   - Resource owner が組織の場合、組織の設定によっては管理者の承認が必要です。承認待ちの間は、トークンが使えません。
   - トークンの値を、チャットやIssue、リポジトリ内のファイルに貼らないでください。
2. Windows の「ユーザー環境変数の編集」で、`GH_TOKEN_VIVARIUM_WSL_OS` をユーザー環境変数として登録します。
   - PowerShell の履歴にトークンが残るため、コマンドラインに直接書かないでください。
3. VSCode を完全に終了してから起動し直します。環境変数は起動中のプロセスには反映されません。

トークンの値は、リポジトリ内のファイルや `devcontainer.json` に書かないでください。

## 4. リポジトリのクローン

```powershell
git clone https://github.com/<owner>/vivarium-wsl-os.git
cd vivarium-wsl-os
```

`<owner>` は、リポジトリの所有者に置き換えてください。

## 5. DevContainer の起動

1. VSCode でクローンしたフォルダを開きます。
2. コマンドパレットで「Dev Containers: Reopen in Container」を実行します。
3. ビルドが完了するまで待ちます。初回はベースイメージと feature を取得するため時間がかかります。

## 6. 起動後の確認（コンテナ内のターミナル）

```bash
gh --version                 # gh CLI が導入されていること
gh auth status               # GH_TOKEN 経由で認証されていること
git config --get user.name   # VSCode が注入したユーザー名が表示されること
git config --get user.email  # 同じくメールアドレスが表示されること
```

`gh auth status` で認証に失敗する場合は、次を確認してください。

- ホスト側の環境変数 `GH_TOKEN_VIVARIUM_WSL_OS` が設定されているか
- 設定後に VSCode を再起動したか
- トークンの有効期限が切れていないか

トークンの値を画面に表示しないでください。

## 7. エージェント用のClaude Code設定（任意）

Claude Code を Amazon Bedrock 経由で使う場合は、リポジトリのルートで次を実行します。

```bash
./setup-claude-bedrock.sh
```

このスクリプトは `aws login` を使い、`.claude/settings.local.json` を作成します。このファイルは `.gitignore` の対象です。

## 8. 作業の進め方

- `main` へ直接 push しないでください。作業ブランチを作成し、PR を通してレビューを受けます。
- 作業の流れと役割は [development-process.md](development-process.md) を参照してください。
- Issue は `.github/ISSUE_TEMPLATE/task.md` の形式で登録します。

## 9. トラブルシューティング

| 症状 | 確認すること |
|---|---|
| Reopen in Container が失敗する | Docker Desktop または Podman machine が起動しているか。Podman の場合は `dev.containers.dockerPath` が設定されているか |
| `gh auth status` が未認証になる | 環境変数が設定されているか。設定後に VSCode を再起動したか |
| `git push` で認証を求められる | Git Credential Manager が有効か（`git config --global credential.helper` の結果） |
| ベースイメージの取得に失敗する | ネットワークと、ghcr.io への接続（社内プロキシの設定を含む） |

## 10. 要検証の項目

- `${localEnv:...}` が Windows 側の環境変数を読むこと（VSCode の実行形態による違いを含む）。
- 環境変数が未設定のときの `GH_TOKEN` の挙動。
- Podman を使う場合の Dev Containers の動作（rootless 設定を含む）。
- リポジトリの clone 先（Windows 側か WSL 側か）による動作と性能の差。
