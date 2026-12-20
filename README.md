# WSL rootfs for Vivarium

Windows 上で VSCode と Dev Containers による開発を行うため、Docker CE を導入済みの WSL ディストリビューション（rootfs）を提供するリポジトリです。

> 状態: 開発中です。要件はドラフトです。

## ドキュメント

- [利用マニュアル](docs/user-guide.md): WSL ディストリビューションの導入、利用、更新、保守
- [利用マニュアル（簡易運用）](docs/user-guide-simple.md): ワークスペース VHDX を使わずに、`/workspaces` と `/devcontainer-state` をディストリビューション内のディレクトリとして使う構成
- [要件定義](docs/requirements.md)
- [開発プロセス](docs/development-process.md)
- [開発スタートアップガイド](docs/getting-started.md): リポジトリのクローンから DevContainer の起動まで
- [開発ガイド](docs/development.md)
- [リリース手順](docs/release.md)
- [決定記録](docs/decisions.md)
- [エージェントの作業ルール](AGENTS.md)

## ライセンス

[LICENSE](LICENSE) を参照してください。
