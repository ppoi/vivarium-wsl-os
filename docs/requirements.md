# 要件定義（ドラフト）

Written for: このプロジェクトの要件を読む開発者とコーディングエージェント。

> 状態: ドラフト。未決事項（第8章）は未確定。Ubuntu 26.04 LTS などの前提も確定していない。

## 1. 目的

Windows上でVSCode + Dev Containersによる開発を行うため、Docker CE導入済みのWSLディストリビューションを提供する。
ディストリビューションを更新しても、ワークスペースのデータを失わずに差し替えられるようにする。

## 2. 利用の流れ（想定）

1. 利用者がWindowsでWSLディストリビューションをimportする
2. ワークスペース用VHDXを作成し、ディストリビューション内の `/workspaces` にマウントする
3. VSCodeからWSLへ接続し、`/workspaces` 配下にリポジトリをクローンする
4. Reopen in Container でDevContainerを起動して作業する
5. 更新時は、ディストリビューションをunregisterし、新しいrootfsをimportして、VHDXを再マウントする

## 3. スコープ

### 対象

- Ubuntu 26.04 LTS amd64 rootfsの生成
- Docker CE一式、systemd、一般ユーザー、ワークスペース用マウント設定
- 利用マニュアル
- SBOM・チェックサム付きの成果物（GitHub Release）
- GitHub Actionsによる手動リリース

### 対象外

- DevContainer自体の設定（リポジトリ側で管理する）
- 個別プロジェクトの言語SDK・ミドルウェア
- ワークスペースの内容（業務データ、認証情報）の同梱
- Windows端末への自動配布

## 4. 機能要件

- FR-01: Ubuntu 26.04 LTS、amd64のrootfs（tar.gz）を生成できる。
- FR-02: Docker公式APTリポジトリからDocker CE、CLI、containerd、Buildx、Compose pluginを導入し、Dockerサービスを自動起動する。
- FR-03: `/etc/wsl.conf` でsystemdを有効化する。
- FR-04: 一般ユーザーを既定ユーザーとし、`docker` グループに所属させる。
- FR-05: 開発に必要な基本ツール（git、curl など）を導入する。一覧は未決事項で確定する。
- FR-06: rootfsにはワークスペースを含めない。ワークスペース用VHDXを `/workspaces` にマウントするための設定と手順を提供する。
- FR-07: 更新手順として、既存ディストリビューションのunregister、新rootfsのimport、VHDXの再マウントを行い、作業を継続できる手順を提供する。
- FR-08: イメージ内に、バージョン、ビルド日時、ソースcommitを記録する。
- FR-09: SBOMをSyftで生成する。
- FR-10: 成果物のSHA-256チェックサムを生成する。
- FR-11: GitHub Actionsを手動実行（`workflow_dispatch`）でき、入力したタグのcommitからビルドして、GitHub Releaseの下書きに成果物を添付する。
- FR-12: 利用マニュアルを提供する。

## 5. 非機能要件

- NFR-01 Security: APTの署名検証とTLS検証を無効化しない。秘密情報をイメージやリポジトリに含めない。ワークフローのトークン権限は必要最小限にする。
- NFR-02 Traceability: ベースイメージはdigestで固定する。成果物からcommit、ワークフロー実行、入力条件を追跡できる。
- NFR-03 Recovery: 直前の版を再importできる。ワークスペースはrootfsから分離する。
- NFR-04 Simplicity: 小規模チームが手動運用で回せる構成にする。定期ビルドは行わない。
- NFR-05 Size: 圧縮後サイズの目標は未決事項で定める。
- NFR-06 Verification: PRではShellCheckなどの静的検査を自動実行する。WSL実機での受入試験は手動で行い、リリース前に記録する。

## 6. 成果物

- 命名: `vivarium-wsl-<version>-ubuntu-26.04-amd64.tar.gz`
- 付随ファイル（同じ名前の接頭辞）: `.sha256`、`.spdx.json`（SBOM）

## 7. 受入条件（リリース前、Windows/WSLで手動実施）

- `wsl --import` が成功する。
- systemdが起動する。
- `docker info` と `docker run --rm hello-world` が成功する。
- `docker buildx version`、`docker compose version` が成功する。
- git cloneの後、Reopen in ContainerでDevContainerが起動する。
- `wsl --shutdown` の後に再起動して、上記が再現する。
- ワークスペースのデータが、VHDXの再マウント後も残っている。
- unregister → import → VHDX再マウントの後も、ワークスペースのデータが残っている。
- SHA-256が一致する。SBOMが生成されている。

## 8. 未決事項

- Ubuntuのバージョン（26.04 LTS を採用するかを含む）
- ディストリビューション名、既定ユーザー名、UID/GID
- ベースイメージの取得方法（公式Ubuntu Base OCIイメージのdigest固定、またはUbuntu公式のWSL用rootfs）
- 基本ツールの一覧
- ワークスペースVHDXの仕様（容量、ファイルシステム、マウント方法、起動時の自動化の有無）
- `/var/lib/docker`（イメージやボリューム）の保存先。rootfs内に置くと更新時に消える
- 利用者向けのWindows側補助スクリプト（PowerShell）を提供するか
- SBOMの形式（SPDX JSON か CycloneDX）
- Releaseの保持世代数
- 社内プロキシや社内CA証明書をイメージに含める必要があるか
