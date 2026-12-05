# 開発ガイド

Written for: このリポジトリで開発するエンジニアと、作業するコーディングエージェント。

> 状態: ドラフト。ローカル検査とテストツールは、実装が始まった時点で追記します。

開発を始めるまでの手順は [getting-started.md](getting-started.md) を参照してください。開発の流れは [development-process.md](development-process.md) を参照してください。

## 1. DevContainer の構成

`.devcontainer/devcontainer.json` で次を設定しています。

- ベースイメージ: `ghcr.io/ppoi/devcontainer-images/base:latest`
- feature
  - `ghcr.io/devcontainers/features/github-cli:1`（`gh` CLI）
  - `./features/claudecode`（Claude Code、uv、Python のエージェント用環境）
  - `./features/configure`
- `remoteEnv`: 環境変数 `GH_TOKEN` を、ホスト側の `GH_TOKEN_VIVARIUM_WSL_OS` から受け取る
- VSCode 拡張: Claude Code、YAML

## 2. ツールの追加

ローカルのテストに必要なツールは、次の手順で DevContainer に組み込みます。

1. 公式 feature があればそれを使う。なければ `.devcontainer/features/` にローカル feature を作る。
2. `devcontainer.json` の `features` に追加する。
3. このファイルの「1. DevContainer の構成」に追記する。
4. 必要に応じて、決定事項を `decisions.md` に記録する。

## 3. ローカル検査

未決です。実装が始まったら、次を追記します。

- 実行するコマンド（静的検査、テスト）
- 各コマンドの前提となるツール
- CI との対応関係

## 4. 未決事項

- ローカル検査のコマンドと、必要なテストツール
- Windows/WSL で行う手動の受入試験の手順（`release.md` で扱う予定）
