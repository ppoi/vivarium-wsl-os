# 要件定義

Written for: このプロジェクトの要件を読む開発者とコーディングエージェント。

> 状態: 確定（2026-12-05、2026-12-12 に FR-14 と FR-15 を追加、同日に FR-06 を更新。2026-12-26 に FR-01、FR-02 を更新し、FR-11、NFR-04、NFR-06、§3、§7 を自動リリースに合わせて更新。2026-12-31 に FR-16 を追加し、§3、§7 を更新）。未決事項（第8章）はなし。変更する場合は、[決定記録](decisions.md)に行を追加したうえで本文を更新する。

## 1. 目的

Windows上でVSCode + Dev Containersによる開発を行うため、Docker CE導入済みのWSLディストリビューションを提供する。
ディストリビューションを更新しても、ワークスペースのデータを失わずに差し替えられるようにする。

## 2. 利用の流れ（想定）

1. 利用者がWindowsで `vivarium` という名前のWSLディストリビューションをimportする
2. ワークスペース用VHDXを作成し、ディストリビューション内の `/workspaces` にマウントする
3. VSCodeからWSLへ接続し、`/workspaces` 配下にリポジトリをクローンする
4. 初回のみ、ワークスペース VHDX 上にステート用ディレクトリ（`/workspaces/.devcontainer-state`）を作成する（FR-14）
5. Reopen in Container でDevContainerを起動して作業する
6. 更新時は、ディストリビューションをunregisterし、新しいrootfsをimportして、VHDXを接続してから起動する

## 3. スコープ

### 対象

- Ubuntu 最新LTS（決定時点: 26.04 LTS）amd64 rootfsの生成。対象のUbuntuは、作成時点の最新LTSとする
- Docker CE一式、systemd、一般ユーザー、ワークスペース用マウント設定
- DevContainer のステート用ディレクトリ（ワークスペース VHDX 上の `/workspaces/.devcontainer-state`）を DevContainer に渡すための環境変数（FR-14）
- Windows 側の Git Credential Manager（GCM）を WSL の git から使うための設定（FR-15）
- 利用者が `/workspaces` のファイルに書いた環境変数（トークンなど）の読み込み（FR-16）
- 利用マニュアル
- SBOM・チェックサム付きの成果物（GitHub Release）
- GitHub Actionsによる手動リリースと、定期実行による自動リリース（FR-11）

### 対象外

- DevContainer自体の設定（リポジトリ側で管理する）。ステート用ディレクトリの中の構成と、DevContainer 内でのシンボリックリンクの作成も含む（devcontainer-images 側で扱う）
- 個別プロジェクトの言語SDK・ミドルウェア
- ワークスペースの内容（業務データ、認証情報）の同梱
- Windows端末への自動配布
- コンテナ、イメージ、ボリュームの永続化（対象外。更新時に失われる）
- Windows 側の補助スクリプト（初回リリースでは提供しない）
- 社内プロキシの設定と社内CA証明書（イメージに含めない）

## 4. 機能要件

- FR-01: Ubuntu 最新LTS（決定時点: 26.04 LTS）、amd64のrootfs（tar.gz）を生成できる。初期rootfsは、公式 Ubuntu Base OCI イメージ（`library/ubuntu`）を digest で固定して展開する。
  - 構築時に、基本イメージに元から入っているパッケージも含めて、すべてのパッケージを最新にする。Ubuntu が段階的に配信している途中の更新は、配信が完了するまで入れない（セキュリティ更新は対象外で、すぐに入れる）。更新が残っていないことを、構築の中で自動で検証する。
- FR-02: Docker公式APTリポジトリからDocker CE、CLI、containerd、Buildx、Compose pluginを導入し、Dockerサービスを自動起動する。
  - 既定では最新版を導入する。構築時に `docker-ce` のメジャーバージョンを指定した場合は、そのメジャーの中の最新版を導入し、`docker-ce-cli` も同じ版に揃える。指定は構築時だけに効き、rootfs には版を固定する設定を残さない。
- FR-03: systemdパッケージを導入し、`/etc/wsl.conf` でsystemdを有効化する。
- FR-04: 一般ユーザー `vivarium`（UID/GID 1000）を既定ユーザーとし、`docker` グループに所属させる。`vivarium` は `sudo` をパスワードなし（NOPASSWD）で実行できる。UID/GID 1000 が既存ユーザーに割り当てられている場合は、その既存ユーザーとホームディレクトリを削除してから作成し直す。
- FR-05: 次の基本ツールを導入する。
  - 通信と操作: `git`、`curl`、`ca-certificates`（HTTPS の証明書検証に必要）
  - ネットワーク診断: `ip`（iproute2）、`ss`（iproute2）、`dig`（bind9-dnsutils）、`ping`（iputils-ping）、`openssl`
  - 閲覧と権限: `less`、`sudo`
  - ロケールとタイムゾーン: ロケール `C.UTF-8` と `ja_JP.UTF-8`、タイムゾーン `Asia/Tokyo`（`locales`、`tzdata`）
  - SSH クライアント、テキストエディタは導入しない（SSH は不要、編集は VSCode を使うため）
- FR-06: rootfsにはワークスペースを含めない。ワークスペース用VHDXを `/workspaces` にマウントするための設定と手順を提供する。rootfs に空のマウントポイント `/workspaces` を作成する。所有者は `vivarium`（UID/GID 1000）、権限は 0755 とする。マニュアルのフォーマット手順では、ファイルシステムのルートの所有者を `vivarium` にする（`mkfs.ext4 -E root_owner=1000:1000`）。VHDXは可変サイズとし、最大サイズは利用者が決める。マニュアルの既定値は10GBとする。ファイルシステムは ext4 とする。VHDX の接続は Windows 側の手動の手順とする（`wsl --mount <VHDX> --vhd --bare`）。Linux 側のマウントは、WSL がディストリビューションの起動時に行う `/etc/fstab` の処理に任せる。VHDX を接続してから起動すれば、`/workspaces` は systemd より前にマウントされ、利用者のシェルと Docker の両方から見える。起動した後に Linux 側でマウントする手順（`mount`、`systemctl start`）は提供しない。シェルの `mount` は Docker から見えず、rootfs に udev が無いため systemd はディスクを認識できない（#51）。接続を忘れて起動した場合は、ディストリビューションを停止し、接続してから起動し直す。rootfs の `/etc/fstab` に、ラベル指定と `nofail` の行を入れる。ラベル名は `vivarium-volume` とする（`LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2`）。ext4 のラベルは16バイト以内とする。
- FR-07: 更新手順として、既存ディストリビューションのunregister、新rootfsのimport、VHDXの再マウントを行い、作業を継続できる手順を提供する。
- FR-08: イメージ内に、バージョン、ビルド日時、ソースcommitを記録する。
- FR-09: SBOMをSyftで SPDX（JSON）形式で生成する。CycloneDX 形式は出力しない。
- FR-10: 成果物のSHA-256チェックサムを生成する。
- FR-11: GitHub Actions で、手動リリースと自動リリースを行える。
  - 手動リリース: 手動実行（`workflow_dispatch`）でき、入力したタグのcommitからビルドして、GitHub Releaseの下書き（ドラフト）に成果物を添付する。公開は、実機受入の後に人が行う。
  - 自動リリース: 定期実行で更新の要否を調べ、必要な場合は、バージョンのリビジョン（`X.Y.Z` の `Z`）を +1 した版をビルドし、成果物を添付して公開する。結果はリポジトリの所有者に通知する。
    - 月次（毎月 25 日）: rootfs のパッケージに更新があるかを調べる。`docker-ce` のメジャーバージョンが上がった場合は、公開せずにドラフトで止める。
    - 週次（毎週日曜 8:23 JST）: Ubuntu と Docker の脆弱性情報を調べる。緊急の脆弱性がある場合は、`docker-ce` を現行のメジャーに留めてリリースする。修正が `docker-ce` の新しいメジャーにしか無い場合は、公開せずにドラフトで止める。「緊急」は、修正版があり、CVSS 9.0 以上、または Ubuntu の priority が critical か high のものとする。深刻度がこの基準に当たるが修正版が無い場合は、リリースせずに通知だけを行う。同じ脆弱性は、修正版が出るまで再び通知しない。影響が無いと人が確認し、PR のレビューを経て登録した脆弱性は、確認した版に限り、リリースと通知の対象から除く。
    - ドラフトで止めた版は、人が実機受入を行ってから公開する。
  - 保持: 公開した GitHub Release は、すべて残す。未公開の古いドラフトは、自動リリースが新しいリリースかドラフトを作るときに削除する。Git タグは削除しない。
- FR-12: 利用マニュアルを提供する。手順は既定名 `vivarium` を前提に書く。利用者が別の名前を使う場合は、利用者が読み替える旨を記載する。
- FR-13: ワークスペース VHDX の保守作業をマニュアルに記載する。保守作業には、ディストリビューションの停止、ディスクのアンマウント、最大サイズの拡張（Windows 側は `diskpart` の `expand vdisk`、Linux 側は `resize2fs`）を含む。空き領域の回収は任意の保守作業とし、Linux 側の `fstrim` と、Windows 側の `diskpart`（`compact vdisk`）を基準とする。`Optimize-VHD` の手順は、実機で確認できないため記載しない。最大サイズの縮小は対象外とする。
- FR-14: DevContainer のツールの設定とキャッシュ（AWS CLI、Claude Code、Maven、pnpm など）を、コンテナのリビルドとディストリビューションの更新をまたいで保持するため、ステート用ディレクトリを提供する。
  - ステート用ディレクトリは、ワークスペース VHDX 上の `/workspaces/.devcontainer-state` とする。所有者は `vivarium`（UID/GID 1000）、権限は 0700 とする。作成は、VHDX ごとに初回のみの手動手順とする。
  - DevContainer は、このディレクトリを直接バインドマウントする。ホスト（WSL）側にはバインドマウントを設けず、rootfs に `/devcontainer-state` は作らない（#51）。VHDX が接続されていない場合、マウント元が無いため DevContainer の起動はエラーで止まり、rootfs にステートが書かれることはない。
  - ログインシェルで次の環境変数を設定する（`/etc/profile.d/` に置く）。DevContainer の `devcontainer.json` は、これを `${localEnv:...}` で参照する。
    - `DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state`
    - `DEVCONTAINER_STATE_TYPE=bind`
  - `devcontainer.json` の推奨の書き方をマニュアルに記載する。環境変数が無い環境（vivarium 以外の Docker ホスト）では、名前付きボリューム `devcontainer-state` を既定値とする。
    ```jsonc
    "mounts": [
      "source=${localEnv:DEVCONTAINER_STATE_SOURCE:devcontainer-state},target=/devcontainer-state,type=${localEnv:DEVCONTAINER_STATE_TYPE:volume}"
    ]
    ```
  - ステート用ディレクトリには、トークンを含む認証情報（AWS CLI の SSO キャッシュ、Claude Code の認証情報）が保存され得る。`gh auth login` の結果は保存しない。この扱いをマニュアルで利用者に伝える。
- FR-15: WSL の git から、Windows 側の Git Credential Manager（GCM）を credential helper として使えるようにする。GCM はホストの Git for Windows に含まれるもの（`docs/getting-started.md` の前提）を使い、rootfs には導入しない。
  - rootfs にラッパースクリプト `/usr/local/bin/git-credential-wingcm` を置く。ラッパーは、次の順に `git-credential-manager.exe` を探し、最初に見つかったものへ引数と標準入出力をそのまま渡して実行する。
    1. 環境変数 `VIVARIUM_GCM_PATH` で指定されたパス（利用者が別の場所に導入した場合）
    2. `/mnt/c/Program Files/Git/ucrt64/bin/git-credential-manager.exe`（Git for Windows 2.56.0 以降）
    3. `/mnt/c/Program Files/Git/mingw64/bin/git-credential-manager.exe`（Git for Windows 2.55.x 以前）
    4. `/mnt/c/Program Files/Git Credential Manager/git-credential-manager.exe`（GCM の単体版）
  - 見つからない場合は、探したパスを標準エラーに出力し、何も返さずに終了コード 0 で終わる。git は通常の入力（ユーザー名とパスワードの問い合わせ）に戻る。
  - rootfs の `/etc/gitconfig` に `credential.helper = wingcm` を設定する。利用者のホーム（`~/.gitconfig`）は更新時に失われるため使わない。
  - GCM は WSL の interop（Windows の実行ファイルの呼び出し）を使う。`/etc/wsl.conf` で interop を無効にしない。
  - DevContainer 内の git は、VSCode の credential helper の転送を通して WSL 側の設定を使う見込みとする（実機で要確認）。
  - Azure DevOps 向けの設定（`credential.https://dev.azure.com.useHttpPath`）は含めない。必要な利用者が `~/.gitconfig` に設定する。
- FR-16: 利用者が決めた環境変数（GitHub のトークンなど）を、ディストリビューションの更新をまたいで保持するため、`/workspaces/.vivarium/env` から読み込む。
  - ログインシェルの起動時に、`/etc/profile.d/` のスクリプトで読み込み、export する。ファイルが無い場合は何もしない。
  - 形式は 1 行に 1 つの `名前=値` とする。空行と `#` で始まる行は無視する。シェルのコードとしては実行せず、値の中の `$` なども展開しない。形式が正しくない行は読み飛ばし、行番号だけを標準エラーに出力する（行の内容は、秘密情報を含み得るため出力しない）。
  - ファイルの作成は利用者の手動の手順とする。ディレクトリの権限は 0700、ファイルの権限は 0600 とする。rootfs には含めない。
  - 置き場所は、DevContainer にマウントされるステート用ディレクトリ（FR-14）の外とする。DevContainer へは、`devcontainer.json` の `remoteEnv` で、必要な変数だけを渡す。
  - トークンが平文で保存されることを、マニュアルで利用者に伝える。

## 5. 非機能要件

- NFR-01 Security: APTの署名検証とTLS検証を無効化しない。秘密情報をイメージやリポジトリに含めない。ワークフローのトークン権限は必要最小限にする。`docker` グループへの所属と、`vivarium` の NOPASSWD の `sudo` は、どちらも root 相当の権限となる。マニュアルで利用者に伝える。
- NFR-02 Traceability: ベースイメージはdigestで固定する。成果物からcommit、ワークフロー実行、入力条件を追跡できる。配布物のバイト単位の再現性は求めない。代わりに、導入したパッケージの一覧（SBOM・ビルドのメタデータ）で内容を追跡できるようにする。
- NFR-03 Recovery: 直前の版を再importできる。ワークスペースはrootfsから分離する。コンテナ、イメージ、ボリュームはrootfs内（`/var/lib/docker`）に置かれ、更新時に失われる。永続化が必要なデータは `/workspaces` 配下にバインドマウントして保持する。DevContainer のツールの設定とキャッシュは、`/workspaces/.devcontainer-state`（コンテナ内では `/devcontainer-state`）で保持する（FR-14）。
- NFR-04 Simplicity: 小規模チームが少ない手間で運用できる構成にする。定期実行は、パッケージの更新を調べる月次と、脆弱性を調べる週次の2つを認める（FR-11）。それ以外の定期ビルドは行わない。
- NFR-05 Size: 圧縮後サイズの目標は300MB以下とする。
- NFR-06 Verification: PRではShellCheckなどの静的検査を自動実行する。手動リリースと、自動リリースがドラフトで止めた版では、WSL実機での受入試験（第7章）を手動で行い、公開前に記録する。自動の正式リリースでは、ビルド時の自動検証（`scripts/verify-rootfs.sh`）の合格をもって実機受入に代える。その場合は、実機受入が未実施であることを Release の本文に書く。

## 6. 成果物

- 命名: `vivarium-wsl-<version>-ubuntu-26.04-amd64.tar.gz`
- 付随ファイル（同じ名前の接頭辞）: `.sha256`、`.spdx.json`（SBOM）
- 圧縮: `gzip -n`（ファイル名と時刻を書き込まない）を既定レベル（6）で使う。サイズの計測と配布物で同じ設定とする。

## 7. 受入条件（リリース前、Windows/WSLで手動実施）

対象は、手動リリースと、自動リリースがドラフトで止めた版とする。自動の正式リリースでは、自動検証の合格で代え、この章の実機確認を公開の条件としない（NFR-06）。

- `wsl --import` が成功する。
- systemdが起動する。
- `docker info` と `docker run --rm hello-world` が成功する。
- `docker buildx version`、`docker compose version` が成功する。
- git cloneの後、Reopen in ContainerでDevContainerが起動する。
- `wsl --shutdown` の後に再起動して、上記が再現する。
- ワークスペースのデータが、VHDXの再マウント後も残っている。
- unregister → import → VHDX再マウントの後も、ワークスペースのデータが残っている。
- FR-05 の各コマンド（`ip`、`ss`、`dig`、`ping`、`curl`、`openssl`、`git`、`less`、`sudo`）が実行できる。
- ロケール `C.UTF-8` と `ja_JP.UTF-8` が使える。`Asia/Tokyo` のタイムゾーンで時刻が表示される。
- 一般ユーザー `vivarium`（UID/GID 1000）が存在し、`sudo` をパスワードなしで実行できる。`docker` グループに所属し、`sudo` なしで `docker` を実行できる。
- `/workspaces` が存在し、マウントしていない状態で所有者が `vivarium`、権限が 0755 である。ワークスペース用 VHDX（ext4、ラベル指定）を接続してから起動すると `/workspaces` にマウントされ、所有者が `vivarium` である。シェルと Docker の両方から同じ内容が見える。VHDX を接続せずに起動しても、起動が止まらず、rootfs 上に何も作られない。
- 圧縮後サイズが300MB以下である（NFR-05）。
- `git config --system credential.helper` が `wingcm` を返す。Git for Windows を導入したホストで、WSL から HTTPS の `git clone`（認証が必要なリポジトリ）と `git push` をしたときに GCM の認証が使われる。DevContainer 内の `git push` でも同様である。
- rootfs に `/devcontainer-state` が無く、`/etc/fstab` に `/devcontainer-state` の行が無い。
- ログインシェルで `DEVCONTAINER_STATE_SOURCE`（`/workspaces/.devcontainer-state`）と `DEVCONTAINER_STATE_TYPE`（`bind`）が設定されている。FR-14 の `mounts` を書いた DevContainer で、コンテナ内の `/devcontainer-state` に `/workspaces/.devcontainer-state` の内容が見え、書き込める。VHDX が接続されていない場合、DevContainer の起動はエラーで止まる。
- unregister → import → VHDX の接続の後も、`/workspaces/.devcontainer-state` の内容が残っている。
- `/workspaces/.vivarium/env` に書いた環境変数が、ログインシェルで設定される。`remoteEnv` で渡した変数が、DevContainer の中で設定される。unregister → import → VHDX の接続の後も同様である。
- SBOM（SPDX JSON）が生成されている。成果物の SHA-256 が一致する。

## 8. 未決事項

- なし
