# 決定記録

Written for: このリポジトリの開発者と、作業するコーディングエージェント。

決定を変更する場合は、既存の行を消さずに、新しい行を追加して理由を書きます。

| 日付 | 決定 | 理由 |
|---|---|---|
| 2026-12-05 | `main` にブランチ保護（ruleset）を設けない。`main` は常に正とする | 個人開発のため |
| 2026-12-05 | エージェントは `main` へ直接 push せず、作業ブランチとPRを経る | レビューを必ず通すため。ruleset がないため、ルールで守る |
| 2026-12-05 | エージェントの GitHub 認証は fine-grained PAT を使い、リポジトリごとに1つ発行する | 権限を分離し、他のリポジトリへの影響を防ぐため |
| 2026-12-05 | PAT の権限は `contents`、`pull requests`、`issues` の書き込みと `metadata` の読み取りに限定する | Issue の作成と参照、ブランチとPRの操作に必要な範囲のため |
| 2026-12-05 | PAT の有効期限は90日とする | 漏えい時の影響を抑え、更新の手間を小さくするため |
| 2026-12-05 | PAT はホスト側の環境変数に置き、名前は `GH_TOKEN_<リポジトリ名>` とする。`remoteEnv` で `GH_TOKEN` にマップする | プロジェクトごとにトークンを分離するため。汎用名はホスト側に置かない |
| 2026-12-05 | `gh auth login` の結果は永続化しない | トークンをディスクに残さないため |
| 2026-12-05 | `gh` CLI は feature `ghcr.io/devcontainers/features/github-cli:1` で導入する | 公式 feature で保守負荷を下げるため |
| 2026-12-05 | git のユーザー情報は VSCode が注入するグローバル設定を使う | 設定をリポジトリや DevContainer に持たないため |
| 2026-12-05 | エージェントは Issue の削除、クローズ、担当者・ラベルの変更を行わない。新規登録と本文・コメントの変更は許可する | 人が管理する情報を守るため。GitHub 側では強制できないため `AGENTS.md` で定める |
| 2026-12-05 | 開発は1 Issue = 1 PR を基本とし、マージは squash merge とする | 小規模開発で履歴を簡素に保つため |
| 2026-12-05 | リリースは Draft Release の作成 → 手動受入 → Publish の順とする | 受入を正式公開の前に通すため |
| 2026-12-05 | 一時ディレクトリ `.tmp/` の内容は参照しない | 作業の根拠として扱わないため |
| 2026-12-05 | リリースタグは `X.Y.Z` の形式とする（`v` を付けない） | 利用者にとって分かりやすい表記にするため |
| 2026-12-05 | `docs/user-guide.md` と `docs/release.md` は、初回リリースできる状態になってから作成する | 手順が確定していない段階で書くと、内容が無効になるため |
| 2026-12-05 | 開発プロセス（`docs/development-process.md`）を決定とする | 小規模開発の方針について、人の合意が取れたため |
| 2026-12-05 | 既定ユーザーは `vivarium`（UID/GID 1000）とする | 利用者が識別しやすい名前にし、手順を単純にするため |
| 2026-12-05 | ディストリビューション名は `vivarium` とする（`wsl --import` で指定する名前） | 利用者が識別しやすく、マニュアルの手順を単純にするため |
| 2026-12-05 | 利用マニュアルは既定名 `vivarium` を前提に書く。別名を使う利用者は読み替える旨を記載する | 手順を単純に保ちつつ、別名の利用を妨げないため |
| 2026-12-05 | UID/GID 1000 の重複への対応は実装時に決める | ベースイメージの状態を確認してから方針を決めるため（未決） |
| 2026-12-05 | 圧縮後サイズの目標は300MB以下とする（NFR-05） | 配布と利用者側のダウンロード、仮想ディスクの容量を抑えるため |
| 2026-12-05 | UID/GID 1000 が既存ユーザーに割り当てられている場合は、その既存ユーザーを置き換える。実装方式（改名か、削除と追加か）は実装時に検討する | `vivarium` を既定ユーザーとして確実に作成するため。行28の未決事項を解決する |
| 2026-12-05 | サイズの計測は、可能な限りこの DevContainer 上で行う。計測結果は本ファイルに記録する | 開発環境と同じ条件で再現性のある計測をするため |
| 2026-12-05 | サイズの計測と配布物（成果物）の圧縮レベルは gzip の既定値（6）とする | 計測と配布で条件を揃え、設定を増やさないため |
| 2026-12-05 | 基本ツールは FR-05 の一覧とし、SSH クライアントとテキストエディタは含めない | 編集は VSCode、ネットワーク操作は指定のコマンドで足りるため |
| 2026-12-05 | `vivarium` ユーザーは `sudo` を NOPASSWD で実行できる | 開発作業の手間を減らすため。`docker` グループと同様に強い権限を持つことを利用者に伝える |
| 2026-12-05 | 初期 rootfs は、公式 Ubuntu Base OCI イメージ（`library/ubuntu:26.04`）を digest で固定して展開する（計測の候補 B を採用） | 完成状態が 202.1MB で目標 300MB 以内であり、Ubuntu 公式 WSL rootfs（416.4MB）は目標を超えるため。計測結果は本ファイルの「計測結果」節を参照 |
| 2026-12-05 | ワークスペース VHDX は可変サイズとし、最大サイズは利用者が決める。マニュアルの既定値は 10GB | 利用者の用途に合わせつつ、既定値で迷わず始められるようにするため |
| 2026-12-05 | 容量削減は任意の保守作業とし、手順は `fstrim` と `diskpart`（`compact vdisk`）を基準に記載する。`Optimize-VHD` は記載しない | Windows 11 Home では Optimize-VHD が使えず、実機で確認できないため |
| 2026-12-05 | ワークスペース VHDX のファイルシステムは ext4 とする | Linux の権限、シンボリックリンク、大文字小文字の区別を保つため。NTFS は開発の挙動が変わるため除外 |
| 2026-12-05 | VHDX の保守作業（ディストリビューションの停止、アンマウント、最大サイズの拡張）をマニュアルに含める。最大サイズの縮小は対象外とする | 拡張は利用者の必要に応じて行う作業であり、縮小は手順が複雑で要件に含めないため |
| 2026-12-05 | ワークスペース VHDX のマウントは手動とし、起動時の自動化は最初のリリースでは行わない。`/etc/fstab` はラベル指定と `nofail` を使う | 手順が単純で失敗の原因を追いやすく、自動化は実機確認後に検討するため |
| 2026-12-05 | コンテナ、イメージ、ボリュームは永続化の対象外とする（`/var/lib/docker` は rootfs 内に置き、更新時に失われる）。永続化が必要なデータは `/workspaces` 配下へのバインドマウントで扱う | 更新手順を単純にし、永続化の対象をワークスペースに限定するため。WSL2 内ではバインドマウントの性能に問題がない見込み（実機で要確認） |
| 2026-12-05 | Windows 側の補助スクリプトは、初回リリースでは提供しない | 手動手順（FR-06）で運用でき、初回リリースの範囲を小さく保つため |
| 2026-12-05 | SBOM は Syft で SPDX（JSON）形式のみを出力する。CycloneDX は出力しない | 目的であるパッケージの追跡とライセンスの確認に合い、成果物を増やさないため |
| 2026-12-05 | GitHub Release は最新3世代を保持し、それより古いものは人が削除する | 保管の容量と管理の手間を抑えつつ、直前の版への巻き戻しを確保するため |
| 2026-12-05 | 古い GitHub Release を削除しても、対応する Git タグは残す | タグは版の履歴として残し、削除された配布物との対応を追跡できるようにするため |
| 2026-12-05 | 要件定義（`docs/requirements.md`）を確定する。未決事項はなし | 最終確認で指摘事項を反映し、人の合意が取れたため |
| 2026-12-05 | 社内プロキシの設定と社内 CA 証明書は、イメージに含めない | 配布物に組織固有の設定や証明書を含めないため |
| 2026-12-05 | 配布物のバイト単位の再現性は求めない。`gzip -n` で圧縮し、内容の追跡は SBOM とビルドのメタデータで行う | 小規模開発の方針に合わせ、tar の固定などの手間を避けるため。必要になった時点で見直す |
| 2026-12-05 | 対象の Ubuntu は作成時点の最新 LTS とする（決定時点: 26.04 LTS） | 将来的なサポート期間を確保するため。LTS が切り替わる場合は新しい行を追加して記録する |
| 2026-12-06 | Syft は 1.57.2 に固定する。導入は GitHub Release のアーカイブから行い、固定した SHA-256 で検証する | 取得元の改ざんを検出するため。Release 側のチェックサムだけでは同じ取得元を信じることになるため |
| 2026-12-06 | DevContainer はこのリポジトリ専用とする。他のプロジェクトがそのまま使うことは想定しない | 権限を追加しても、利用範囲をこのリポジトリに限定するため |
| 2026-12-06 | ローカルで rootfs を構築し、CI 前に実機で検証できるようにする。その目的で `CAP_SYS_ADMIN` を feature の `capAdd` で付与する | 構築に必要なマウントを行うため。NOPASSWD の sudo により、コンテナ内では既に root で動けるため、増える権限はカーネル操作の範囲に限られる。リスクを承知したうえでの判断 |
| 2026-12-06 | AppArmor の無効化（`apparmor=unconfined`）は、必要になった場合にのみ feature の `securityOpt` で追加する | 不要な権限を与えないため。必要性は実機で確認する |
| 2026-12-06 | テスト用と構築用のツールは、`.devcontainer/features/build-tools` に集約する（当初の `test-tools` から変更） | ツールの導入処理を1か所にまとめ、CI と DevContainer で同じスクリプトを使うため |
| 2026-12-06 | Docker CLI は現時点では導入しない。必要になった時点で導入する | 現状で使う予定がないため |
| 2026-12-06 | 設定の変更は、すべて PR を通して行う。権限の追加を含むため、人がレビューする | 安全に関わる変更を、人の確認なしに取り込まないため |
| 2026-12-06 | bats-core は v1.14.0 のタグが指すコミット（`eb7f42f8d608ac693d7a4b67474f6714ea68cfc5`）で取得し、コミットを検証してから導入する | Release にアセットもチェックサムも無いため。コミット SHA は内容の改ざんを検出できる |
| 2026-12-06 | PR の CI は、静的検査（bash -n、ShellCheck、actionlint）と単体テスト（bats）のみ行う。構築は含めない | 時間とコストを抑え、構築は手動のリリース用ワークフローで検証するため |
| 2026-12-06 | PR の CI で使う `actions/checkout` は、v7.0.1 の commit SHA（`3d3c42e5aac5ba805825da76410c181273ba90b1`）で固定する。ワークフローの権限は `contents: read` とする | サプライチェーンの攻撃を防ぎ、権限を最小限にするため |
| 2026-12-06 | `claudecode` は、現行方式（`https://claude.ai/install.sh` を取得して実行する）を維持する。スクリプトのチェックサムや署名の検証は行わない | 公式ドキュメントの署名検証の手順を組み込む方式は採らないと判断したため。取得元からの改ざんのリスクは承知のうえで受け入れる |
| 2026-12-07 | rootfs の取得は curl と Registry API で行う（skopeo と umoci は使わない）。対象は amd64 のみで、固定するのは manifest の digest（`sha256:59ece4bf…`）とする。各レイヤーの digest とサイズを検証してから展開する | DevContainer で動き、追加の取得物を増やさないため。manifest の digest は、実際の取得の結果と一致している（#9） |
| 2026-12-07 | ビルド識別子は `<バージョン>-<UTC の日時>`（例: `0.1.0-20261207T120000Z`）とし、構築物は `.work/artifacts/<ビルド識別子>/` に置く。初回リリースのバージョンは 0.1.0 | 同じバージョンのビルドを区別するため。`.work/` は `.gitignore` の対象 |
| 2026-12-07 | rootfs の構成は chroot で行い、`/proc`、`/sys`、`/dev`、`/dev/pts` を一時的にマウントする。systemd の postinst は無効化しない | CAP_SYS_ADMIN により、通常どおりに導入できるため（計測時の回避は使わない）。マウントと一時ファイルは終了時に必ず解除する |
| 2026-12-07 | `dig` の提供パッケージは `bind9-dnsutils` とする（Ubuntu 26.04 では `dnsutils` は実体のパッケージではない） | 実際に導入できるパッケージ名を指定するため。要件の表記もこれに合わせる |
| 2026-12-07 | UID/GID 1000 の既存ユーザー（基本イメージでは `ubuntu`）は、ホームを含めて削除してから `vivarium` を作成する。改名はしない | 改名では所属グループなどの属性が残るため。削除と作成の方が、結果が明確で検証しやすいため |
| 2026-12-07 | `vivarium` の所属は `docker` のみとし、sudo は `/etc/sudoers.d/vivarium`（NOPASSWD、0440）で許可する。パスワードはロックする | 権限を必要最小限にし、sudo の許可を明示的な設定に限定するため |
| 2026-12-07 | Docker CE は Docker 公式 APT リポジトリ（resolute、amd64）から導入し、リポジトリの鍵は指紋 `9DC858229FC7DD38854AE2D88D81803C0EBFCD88` を確認してから配置する。パッケージのバージョンは固定しない | 署名付きの公式パッケージを使うため。バージョンの追跡はビルドのメタデータで行い、再現性は求めない（NFR-02） |
| 2026-12-07 | docker と containerd の unit は、`WantedBy` に基づくシンボリックリンクで有効化する（起動はしない） | 構築時にサービスを起動せず、初回起動時に有効になるようにするため。リポジトリの設定（`docker.sources`、鍵）は、更新のためイメージに残す |
| 2026-12-07 | SBOM の検査は、dpkg のインストール済みパッケージと SBOM の deb パッケージの一致で行う。Go バイナリから検出された golang のパッケージは対象外とする | Docker などの Go 製バイナリの中身も Syft が検出するため、総数では dpkg と一致しない。一致の判定は OS パッケージで行うのが妥当なため |
| 2026-12-07 | イメージ内の `/etc/vivarium-release` に、バージョン、ビルド識別子、commit、基本イメージの digest、構築日時を記録する | 利用者が、導入したイメージを確認できるようにするため（FR-08） |
| 2026-12-07 | 構成で `--no-install-recommends` を維持し、systemd のユーザーセッションに必要な `libpam-systemd` と `dbus-user-session` を明示的に導入する | 推奨パッケージを入れない方針は維持して最小限にするため。推奨が入らない結果、ユーザーセッションが起動しなかったため（修正は #25） |
| 2026-12-07 | rootfs のルートディレクトリは 0755 とする。基本イメージのレイヤーの `./` の権限（0700）を上書きする | 0700 のままだと、WSL に import したときに `/` が一般ユーザーから読めず、systemd のユーザーセッションと dbus が起動しないため（修正は #25） |
| 2026-12-07 | 秘密情報の検査は gitleaks 8.30.1 で行う。build-tools に固定し、Release のチェックサムで検証する | 単体のバイナリで、ディレクトリを直接スキャンできる。CI と DevContainer で同じ手順にできるため |
| 2026-12-07 | gitleaks の誤検出（Ubuntu の Perl の API ドキュメント `CORE/cop.h` の1行、`generic-api-key`）は、パスと行の内容の両方が一致するときに限り許可する（`config/gitleaks.toml`） | 基本イメージ由来の誤検出のため。許可の範囲を最小にし、他の検出を隠さないため。許可の動作は、別の行と仮の秘密情報で確認済み |
| 2026-12-07 | 段階 3 の検証（`scripts/verify-rootfs.sh`）は、要件 §7 のうち自動化できる項目を確認する。構築物は変更せず、一時ディレクトリで行う | 成果物の受入を、手動の前に自動で確認するため |
| 2026-12-07 | リリースは手動の GitHub Actions（`workflow_dispatch`）で行い、入力はタグ（`X.Y.Z`）と `dry_run`（既定 true）とする。`dry_run` が false のときだけ Draft Release を作成する。公開はしない | 誤って公開しないため。公開は、WSL の受入の後に人が行うため（#15） |
| 2026-12-07 | タグは `main` 上のコミットを指すものだけを受け付ける（`scripts/validate-release-tag.sh`） | 未レビューの変更からリリースを作らないため。`v` 付きのタグは受け付けない |
| 2026-12-07 | 成果物のバージョンは、タグ（ビルド識別子の先頭）から取る | 版ごとに成果物名を揃えるため。固定値の 0.1.0 は、ローカルの既定値としてのみ使う |
| 2026-12-07 | リリースの Action は commit SHA で固定する（`actions/checkout` v7.0.1、`actions/upload-artifact` v7.0.2、`actions/download-artifact` v7.0.0）。権限は必要なジョブのみ `contents: write` | サプライチェーンの攻撃を防ぎ、権限を最小限にするため |
| 2026-12-07 | リリースの手順（タグ、dry run、Draft、WSL 受入、公開、ロールバック、保持）は `docs/release.md` に定める。受入の結果は Release の本文か関連 Issue に記録する。未実施の項目がある場合は公開しない | 受入の証跡を残し、未確認のまま公開しないため（#17） |
| 2026-12-07 | `jq` 1.8.2 を build-tools に追加する（単体バイナリの取得。SHA-256 は Release の `sha256sum.txt` と一致を確認して固定） | rootfs の取得でマニフェストを解析するため。Debian の apt には jq を使わない（固定版で検証するため） |
| 2026-12-12 | DevContainer のツールの設定とキャッシュは、ステート用ディレクトリ `/devcontainer-state` で保持する。rootfs は空のディレクトリ（`vivarium`、0700）を作成する（FR-14） | コンテナのリビルドで設定とキャッシュが失われるため。従来の `/workspaces/<名前>` への保存は、DevContainer では `/workspaces` がリポジトリだけのマウントとなり、VHDX に届かないため |
| 2026-12-12 | `/devcontainer-state` の実体はワークスペース VHDX 上の `/workspaces/.devcontainer-state` とし、`/etc/fstab` のバインドマウント（`nofail`）で手動マウントする | VHDX を増やさず、作成と保守の手順を1つに保つため。更新後も内容が残る。ワークスペースのマウントを手動とした方針（FR-06）に合わせる |
| 2026-12-12 | `devcontainer.json` はマウント元とマウントの種類を `${localEnv:DEVCONTAINER_STATE_SOURCE:devcontainer-state}` と `${localEnv:DEVCONTAINER_STATE_TYPE:volume}` で参照する。vivarium はログインシェルの環境変数で `/devcontainer-state` と `bind` を設定する（`/etc/profile.d/`） | vivarium ではバインドマウントで永続化し、それ以外の Docker ホストでも同じ `devcontainer.json` が名前付きボリュームで動くようにするため。VSCode が環境変数を読むかは実機で要確認 |
| 2026-12-12 | ステート用ディレクトリの中の構成と、DevContainer 内のシンボリックリンクの作成は、devcontainer-images 側で扱う | DevContainer 自体の設定は本リポジトリの対象外（§3）のため |
| 2026-12-12 | ステート用ディレクトリに、AWS CLI の SSO キャッシュと Claude Code の認証情報が保存されることを許容する。`gh auth login` の結果は従来どおり保存しない | 毎回の再認証の手間を避けるため。保存先は利用者の VHDX に限られ、イメージやリポジトリには含まれない（NFR-01）。マニュアルで利用者に伝える |
| 2026-12-12 | WSL の git の credential helper に、Windows 側の GCM（Git for Windows に同梱）を使う。rootfs には GCM を導入しない（FR-15） | 開発者個人の認証をホストの GCM に一本化し、認証情報を WSL 側に保存しないため |
| 2026-12-12 | GCM の呼び出しは、パスを探すラッパー `/usr/local/bin/git-credential-wingcm` で行い、`/etc/gitconfig` に `credential.helper = wingcm` を設定する（検討した C 案） | Git for Windows 2.56.0 で GCM のパスが `mingw64` から `ucrt64` に変わったため、パスを固定すると版の違いで壊れる。`~/.gitconfig` は更新時に失われるため、手順による設定（B 案）は採らない |
| 2026-12-12 | ラッパーが GCM を見つけられない場合は、警告を出して何も返さずに終わる（終了コード 0） | git の通常の入力に戻し、GCM の無い環境でも git の操作を止めないため |
| 2026-12-12 | ステート用ディレクトリの作成（`/devcontainer-state`、fstab の bind 行、`/etc/profile.d/` の環境変数）は `scripts/configure-state.sh` に分けて行う。検証は `verify-rootfs.sh` で行う（FR-14、#33） | `configure-user.sh` は UID 1000 のファイルが `/home/vivarium` の外に無いことを検査しており、`/devcontainer-state` の所有者 1000 と衝突するため |
| 2026-12-12 | GCM のラッパーと `/etc/gitconfig` の設定は `scripts/configure-git-credential.sh` で行う。ラッパーは同スクリプトの heredoc で書き出す。探索の接頭辞は環境変数 `VIVARIUM_WIN_ROOT`（既定 `/mnt/c`）で差し替えられる（FR-15、#34） | ラッパーを別ファイルにすると `.sh` 以外の拡張子になり、ShellCheck の対象から外れるため。接頭辞の差し替えは、探索順をテストで確認するために必要なため。利用者が通常は設定しない |
| 2026-12-12 | 利用マニュアル（`docs/user-guide.md`）の VHDX の接続は `wsl --mount <VHDX> --vhd --bare` とする。要件 FR-06 と `release.md` の `--bare` のみの記載より優先する | 実機の受入で、`--vhd` を付けないと `E_INVALIDARG` で失敗したため（Issue #16 のコメント）。要件 FR-06 の本文も同じ内容に更新した（人の指示による） |
| 2026-12-12 | ワークスペース VHDX のファイルシステムのラベルは `vivarium-workspace` とし、`/etc/fstab` は `LABEL=vivarium-workspace /workspaces ext4 defaults,nofail 0 2` とする | FR-06 はラベル指定と nofail を求めるが、ラベル名は未定だったため。マニュアルの手順で具体的な値を定めた |
| 2026-12-12 | 初回の利用で `/workspaces` の作成（`mkdir`）と所有者の変更（`chown vivarium:vivarium`）を、マニュアルの手動手順とする。rootfs への組み込みは、今回の範囲外とする | 受入で、マウントポイントが無いことと、マウント後の所有者が root で clone できないことを確認したため。rootfs への組み込みは別 Issue で扱う（Issue #16 のコメント） |
| 2026-12-12 | `claudecode-store.sh` の ShellCheck 指摘 SC2088（`"~/.claude"` のチルダが展開されない）は、`"${HOME}/.claude"` に直して解消する。SC2046 は `"$(id -u):$(id -g)"` に直す | チルダは引用符の中では展開されず、`-L` の判定と `ln -s` の先が意図と違っていたため。指摘の対応は人が行った |
| 2026-12-12 | ワークスペース VHDX のラベルを `vivarium-volume` に変更する（前の行の `vivarium-workspace` は廃止）。`/etc/fstab` は `LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2` とする | ext4 のボリュームラベルは16バイトまでで、`vivarium-workspace`（18文字）は `mkfs.ext4` で切り詰められるか拒否されるため。実機での指摘による |
| 2026-12-12 | VHDX は専用フォルダ（`C:\vivarium\distro`）の外（例: `C:\vivarium\workspace.vhdx`）に置く | `wsl --unregister` で専用フォルダの中のファイルが削除されるため。VHDX を残すため |
| 2026-12-12 | `docs/release.md` の受入チェックリストに、要件 §7 の項目のうち表に無かったもの（FR-05 のコマンド、ロケールとタイムゾーン、`sudo` なしの docker、`/workspaces` の所有者、GCM、`/devcontainer-state`）を 13〜22 として追加する。既存の 1〜12 の番号は変えない | 0.1.0 の受入で、要件 §7 の手動確認の項目を漏れなく記録するため。段階 3 で設定ファイルを自動検証していても、実際の動作は実機でしか確かめられないため |
| 2026-12-12 | `/devcontainer-state` の fstab の bind 行に `noauto` を付ける（#33） | 0.1.0 の受入で、起動時に systemd がこの行を `/workspaces` より先にマウントし、rootfs 上に `/workspaces/.devcontainer-state`（root、0755）を作っていたため。マウントは手動とする方針（FR-14）に合わせる |
| 2026-12-20 | `/workspaces` と `/devcontainer-state` の Linux 側のマウントは、`sudo mount` ではなく `sudo systemctl start /workspaces` と `sudo systemctl start /devcontainer-state` で行う。要件 FR-06、FR-14、§7 の本文を変更する（人の指示による、#45） | 利用者のシェルは PID 1（systemd）と別の mount namespace にあり、シェルの `mount` は Docker から見えなかったため。`systemctl start` は PID 1 の側でマウントするため、Docker からも見える。`/workspaces` も同じ問題を抱えうるため、両方を同じ手順にする |
| 2026-12-20 | `/etc/fstab` の行（`/workspaces` と、`noauto` の bind 行）は変えず、systemd が fstab から作る mount unit を使う。手順では unit 名（`devcontainer\x2dstate.mount`）ではなくパスを `systemctl` に渡す（#45） | fstab の行と、それを検査する `configure-state.sh`、`verify-rootfs.sh` を変えずに直せるため。unit 名のハイフンはエスケープが必要で、利用者が打ち間違えやすいため |
| 2026-12-20 | rootfs にマウントポイント `/workspaces`（所有者 `vivarium`、0755）を作成する。2026-12-12 の決定（`mkdir` と `chown` を手動の手順とし、rootfs への組み込みは範囲外）を改める。作成は `scripts/configure-state.sh` で行い、`verify-rootfs.sh` で検証する。要件 FR-06 と §7 を変更する（人の指示による、#45。#37 の論点 1） | 初回の手動手順を減らすため。`/devcontainer-state` と同じく `vivarium` の所有とし、マウントしていない状態（#44 の簡易運用）でもそのまま使えるようにする。`configure-user.sh` は UID 1000 のファイルが `/home/vivarium` の外に無いことを検査するため、`configure-state.sh` で作る |
| 2026-12-20 | マニュアルの VHDX のフォーマットは `mkfs.ext4 -L vivarium-volume -E root_owner=1000:1000` とし、マウント後の `chown` の手順を無くす。`root_owner` なしでフォーマット済みの VHDX は、一度だけ `chown` する（#45） | マウント中はマウントポイントではなく VHDX のルートの所有者が見えるため、rootfs の `/workspaces` だけでは clone できる状態にならない。所有者は VHDX に保存されるため、フォーマット時に決めれば以後の手順が要らない |
| 2026-12-20 | ワークスペース VHDX を使わない「簡易運用」を利用者の選択肢として認め、手順を `docs/user-guide-simple.md` に定める。`/workspaces` と `/devcontainer-state` は rootfs に作成済みのディレクトリをそのまま使う。通常運用の要件（FR-06、FR-14）と rootfs、スクリプトは変えない（#44） | 試用や小規模な利用では、VHDX の作成、フォーマット、起動のたびの `wsl --mount` と `systemctl start` が負担になるため。rootfs に `/workspaces`（#45）と `/devcontainer-state` があるため、追加の構成なしで成り立つ。`wsl --unregister` でデータが消えるため、マニュアルでバックアップと復元を必須の手順とする |
| 2026-12-20 | PR の CI で、PR のコミット（base から head まで）を gitleaks で検査する（`scripts/scan-repo-secrets.sh`）。検出があればジョブを失敗させる。履歴全体は検査しない（#30） | リポジトリへの秘密情報の混入を、マージ前に検出するため（NFR-01）。範囲を PR のコミットに限るのは、受入条件に合わせ、過去の履歴の検出で関係のない PR を止めないため。導入時に全履歴（27 コミット）を検査し、検出はテスト用の仮のキー 1 件だけだった |
| 2026-12-20 | リポジトリの検査には、新しい設定 `config/gitleaks-repo.toml`（gitleaks の既定のルール、許可なし）を使う。rootfs 用の `config/gitleaks.toml` は流用しない（#30） | rootfs 用の許可は Ubuntu の Perl のファイルに限ったもので、リポジトリには関係しない。設定を分けると、片方に許可を足したときにもう片方の検査が緩まない。`--config` で明示し、リポジトリ直下の `.gitleaks.toml` の自動読み込みに頼らない |
| 2026-12-20 | リポジトリの検査では、行末の `gitleaks:allow` を無視し（`--ignore-gitleaks-allow`）、`.gitleaksignore` がリポジトリにあれば失敗させる（#30） | どちらも PR の中で追加でき、検出を隠せるため。gitleaks は `--gitleaks-ignore-path` の指定に関わらず検査対象のリポジトリの `.gitleaksignore` を読むため（bats のテストで確認）、読み込みを止める代わりに存在を拒否する。誤検出は `config/gitleaks-repo.toml` に最小の許可を足して扱い、決定記録に書く |
| 2026-12-20 | テストで使う仮の秘密情報は、文字列を分割して実行時に組み立て、ファイルに完全な形で書かない。`tests/verify-rootfs.bats` の仮の AWS キーも書き換える（#30） | 許可の仕組み（`gitleaks:allow` など）を使わずに、リポジトリの検査で検出されないようにするため。導入時の全履歴の検査で、#27 のこの行が検出された |
| 2026-12-20 | 「仮の秘密情報を含むコミットでジョブが失敗する」ことは、bats で一時リポジトリを作って確認する（`tests/scan-repo-secrets.bats`）。仮の秘密情報を含む PR は作らない（#30） | PR の参照（`refs/pull/N/head`）はブランチを消しても GitHub に残り、消せないため。bats なら CI で毎回確認でき、検出を隠す書き方（`gitleaks:allow`、`.gitleaksignore`）が拒否されることも確かめられる |
| 2026-12-20 | GitHub Actions の更新は Dependabot（`.github/dependabot.yml`）で提案する。週1回（月曜 9:00 JST）、すべての更新を1つの PR にまとめ、公開から 7 日たった版だけを対象とする（`cooldown`）。自動マージはしない（#30） | SHA で固定した Actions が古いまま気づかれないのを防ぐため。まとめると PR の数が減り、レビューしやすい。7 日待つのは、乗っ取られた版が公開直後に取り込まれるのを避けるため。build-tools で固定したツールは Dependabot で追えないため対象外 |
| 2026-12-20 | `/workspaces` のマウントは、WSL がディストリビューションの起動時に行う `/etc/fstab` の処理に任せる。VHDX を接続してから起動する。起動した後に Linux 側でマウントする手順（`mount`、`systemctl start`）は提供しない。2026-12-20 の `systemctl start` の決定（#45）を改める。要件 FR-06、FR-14、§7 を変更する（人の判断、#51） | 実機で、rootfs に udev が無いため systemd がディスクを認識できず、`systemctl start /workspaces` が必ず失敗したため。WSL の起動時の処理は systemd より前に行われ、シェルと Docker の両方から見える。起動した後に PID 1 の側でマウントしたものは、シェルから見えなかった |
| 2026-12-20 | rootfs の `/etc/fstab` に `/workspaces` の行（`LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2`）を入れ、利用者が追加する手順を無くす（#51） | 初回の手順を減らすため。起動時の自動マウント（#37 の論点 4）が、VHDX を接続してから起動するだけで成り立つ。簡易運用では、行をコメントにする手順（任意）をマニュアルに置く |
| 2026-12-20 | `/devcontainer-state` のホスト側のバインドマウントをやめる。DevContainer は `/workspaces/.devcontainer-state` を直接マウントする（`DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state`）。rootfs に `/devcontainer-state` と fstab の bind の行を置かない。2026-12-12 の決定（`/devcontainer-state` と bind 行、#33）と、`noauto` の決定（#33）を改める（人の判断: B 案、#51） | 実機で、WSL の起動時の処理は `x-systemd.*` を読まず、VHDX が無いと rootfs 上のディレクトリへ bind された。systemd は bind のマウント元を root の所有で作った。bind をやめれば、VHDX が無いときは Docker がマウント元の無いことをエラーにし、rootfs にステートが書かれない。各リポジトリの `devcontainer.json` は `${localEnv:...}` で参照しているため変更不要。通常運用のデータは以前から `/workspaces/.devcontainer-state` にあり、移行が要らない |
| 2026-12-20 | rootfs に udev を入れない（#51） | 起動時の WSL の fstab 処理で足り、systemd によるマウントは不要になったため。導入すると、WSL での udev の挙動の確認と、rootfs のサイズの増加が必要になる |
| 2026-12-20 | #37 の論点 2（Windows 側の `wsl --mount` の自動化）、論点 3（mkfs の自動化）、論点 5（`.devcontainer-state` の作成の自動化）は行わず、手動のままとする（#37、#51） | 論点 2 は管理者権限での実行や PowerShell の検査の仕組みが必要になり、権限の範囲が広がるため。論点 3 は VHDX ごとに 1 回で、誤るとデータを失うため。論点 5 は VHDX ごとに 1 回で、マウントを確かめてから作る手順（マウントしていないときに作ると rootfs に作られる）で足りるため |

## 計測結果（2026-12-05）

計測条件: 圧縮は `gzip -n -6`、tar は `--numeric-owner`、計測はこの DevContainer で実施。目標は圧縮後 300MB 以下（NFR-05）。

| 候補 | 内容 | 圧縮後 | 判定 |
|---|---|---|---|
| A: Ubuntu 公式 WSL rootfs（resolute, daily-live/current の 20261205 ビルド） | ベースのみ（追加なし） | 416.4 MB（`.wsl` の実ファイルサイズ） | 追加前に目標超過 |
| B: OCI ベースイメージ（`library/ubuntu:26.04`、amd64 の manifest は `sha256:59ece4bf…`） | ベースのみ（apt キャッシュとリストを除去、S0） | 39.6 MB | — |
| B | 追加込みの完成状態（systemd、sudo、locales、tzdata、git、ca-certificates、curl、less、iproute2、dnsutils、iputils-ping、openssl、docker-ce 5:29.10.1、containerd.io 2.4.2、docker-buildx-plugin 0.39.1、docker-compose-plugin 5.8.1） | 202.1 MB（展開後 602.4 MB） | 目標以内（余裕約 98 MB） |

候補 B の内訳（展開後の概算）: Docker 関連パッケージの合計が約 335 MB を占め、最大は docker-ce（約 113 MB）、containerd.io（約 87 MB）、docker-buildx-plugin（約 73 MB）です。apt リストは約 45 MB あり、配布前に除去すべきものです。

計測上の制約（最終ビルドでは解消される）:
- この環境では `/proc`、`/dev`、`/sys` をマウントできないため、systemd の postinst は計測用に無効化しました。サービスの有効化は行っていません。インストールされるファイルは同じです。
- `/etc/machine-id` は空にしました（初回起動時に生成される前提）。
- 計測用の一時ファイル（ホストの CA バンドル、`policy-rc.d`、resolv.conf）と apt リストは、アーカイブから除外して計測しました。ファイルは削除していません。実際の除去は別途行う必要があります。
- `vivarium` ユーザーの作成、NOPASSWD の sudo 設定は未適用です（数 KB の影響で、結果への影響は小さいと見ています）。
- 候補 A は、ベースのみで目標を超えたため、追加の計測は行っていません。
