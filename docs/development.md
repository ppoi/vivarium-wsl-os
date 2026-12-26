# 開発ガイド

Written for: このリポジトリで開発するエンジニアと、作業するコーディングエージェント。

> 状態: ローカル検査を記載済み。テストツールは追加の都度、このファイルを更新します。

開発を始めるまでの手順は [getting-started.md](getting-started.md) を参照してください。開発の流れは [development-process.md](development-process.md) を参照してください。

## 1. DevContainer の構成

`.devcontainer/devcontainer.json` で次を設定しています。

- ベースイメージ: `ghcr.io/ppoi/devcontainer-images/base:latest`
- feature
  - `ghcr.io/devcontainers/features/github-cli:1`（`gh` CLI）
  - `./features/claudecode`（Claude Code、uv、Python のエージェント用環境）
  - `./features/configure`
  - `./features/build-tools`（Syft 1.57.2、ShellCheck 0.12.0、actionlint 1.7.12、jq 1.8.2、bats 1.14.0、gitleaks 8.30.1。固定バージョンと検証値で導入）
- `capAdd`: `SYS_ADMIN`（`build-tools` で付与。ローカルで rootfs を構築するため。リポジトリ専用の DevContainer であることが前提）
- `remoteEnv`: 環境変数 `GH_TOKEN` を、ホスト側の `GH_TOKEN_VIVARIUM_WSL_OS` から受け取る
- VSCode 拡張: Claude Code、YAML、ShellCheck、GitHub Actions、GitHub Pull Requests and Issues
- 改行コード: 既定は CRLF。シェルスクリプトと YAML は、`.vscode/settings.json` で LF を指定する

## 2. ツールの追加

ローカルのテストに必要なツールは、次の手順で DevContainer に組み込みます。

1. 公式 feature があればそれを使う。なければ `.devcontainer/features/` にローカル feature を作る。
2. `devcontainer.json` の `features` に追加する。
3. このファイルの「1. DevContainer の構成」に追記する。
4. 必要に応じて、決定事項を `decisions.md` に記録する。

## 3. ローカル検査

PR を作成する前に、次のコマンドをすべて成功させます。PR の CI（`.github/workflows/pr-check.yml`）と同じ検査です。

前提: DevContainer で、`build-tools` が導入済みであること（`shellcheck`、`actionlint`、`bats` が PATH にある）。

```bash
git ls-files -z '*.sh' | xargs -0 -r -n1 bash -n
git ls-files -z '*.sh' | xargs -0 -r shellcheck --external-sources
actionlint
bats tests/
git fetch origin main && bash scripts/scan-repo-secrets.sh origin/main HEAD
```

- 検査対象は git の管理下にあるファイルです。新規ファイルは `git add` してから検査します。
- `actionlint` は、`.github/workflows/` 以下のワークフローを検査します。
- `bats tests/` は、ネットワークを使わないテストです。
- `scan-repo-secrets.sh` は、`<base>..<head>` のコミット（`git log` の範囲）を gitleaks で検査します。コミットしていない変更は対象外なので、コミットしてから実行します。CI では、PR の base と head のコミットを渡します。
  - 設定は `config/gitleaks-repo.toml`（gitleaks の既定のルール、許可なし）です。rootfs 用の `config/gitleaks.toml` は使いません。
  - 行末の `gitleaks:allow` は無視します。リポジトリに `.gitleaksignore` があると失敗します。どちらも、PR の中で検出を隠せてしまうためです。
  - テストで仮の秘密情報が必要な場合は、文字列を分割して実行時に組み立て、ファイルに完全な形で書かないでください（`tests/scan-repo-secrets.bats` の `fake_secret_line`）。

| ローカルのコマンド | CI の step |
|---|---|
| `scan-repo-secrets.sh` | Secret scan of the pull request commits (gitleaks) |
| `bash -n`（`*.sh`） | Syntax check shell scripts |
| `shellcheck --external-sources`（`*.sh`） | ShellCheck |
| `actionlint` | actionlint |
| `bats tests/` | Unit tests (bats) |

GitHub Actions の更新は、Dependabot（`.github/dependabot.yml`）が週に1回、まとめて1つの PR で提案します。公開から 7 日たった版だけが対象です。Dependabot の PR は自動でマージせず、人がレビューしてから、エージェントにマージを依頼します。build-tools の `install.sh` で固定したツールは、Dependabot の対象外です。

ローカル検査は、rootfs の構築と成果物の検証を含みません。成果物の検証（段階 3）は、次のコマンドで行います（root が必要。DevContainer で実行できる）。

```bash
sudo scripts/verify-rootfs.sh .work/artifacts/<ビルド識別子>
```

構築に使うコマンドと順序は、`.github/workflows/build-rootfs.yml` の「Build the rootfs」と「Package and verify」を参照してください。リリースに関わる workflow は次のとおりです。

| workflow | 起動 | 役割 |
|---|---|---|
| `release.yml` | 手動 | 手動リリース。人が作ったタグから Draft を作る |
| `auto-release.yml` | 手動 | 自動リリースの流れを手動で起動する。Draft までで、公開はしない |
| `monthly-update.yml` | 毎月 25 日 9:00（JST）、手動 | 月次のパッケージ更新の確認、自動リリース、通知 |
| `weekly-vulnerability-check.yml` | 毎週日曜 9:00（JST）、手動 | 週次の脆弱性の確認、緊急リリース、通知 |
| `build-rootfs.yml` | 他の workflow から | 構築、検証、成果物の保存 |
| `publish-auto-release.yml` | 他の workflow から | リリースの本文の生成、正式リリースかドラフトの作成、古い自動ドラフトの削除 |

`build-rootfs.yml` と `publish-auto-release.yml` を呼び出す workflow は、同時実行を防ぐため、`concurrency` の `group` を `release` にしてください。

週次の脆弱性の確認は、次のスクリプトで行います。データの取得と判定を分けていて、判定は固定のデータでテストできます。

| スクリプト | 役割 |
|---|---|
| `scan-zero-wire.sh` | 第 1 段。Zero Wire のフィードの取得と、記録 |
| `check-vulnerabilities.sh` | 第 2 段の全体。下のスクリプト（`verify-fixes.sh` を除く）を順に呼び出す |
| `list-sbom-packages.sh` | SBOM から、調べる対象（deb パッケージと、Docker のパッケージの Go モジュール）を取り出す |
| `fetch-vulnerability-data.sh` | 情報源からの取得。1 つでも失敗すれば失敗とする |
| `assess-vulnerabilities.sh` | 影響と緊急度の判定 |
| `apply-vulnerability-exceptions.sh` | 影響が無いと確認した脆弱性（`config/vulnerability-exceptions.json`）の除外 |
| `list-docker-candidate.sh` | いま配布されている Docker のパッケージの中身を調べる |
| `decide-vulnerability-response.sh` | 正式リリース、ドラフト、通知のどれにするかの決定 |
| `verify-fixes.sh` | 構築した成果物に修正が入ったことの確認 |

第 2 段は、手元でも実行できます（約 1 分。`GH_TOKEN` と、`curl`、`bzip2`、`trivy` が必要。リリースも通知もしない）。Trivy は DevContainer に入れていません。必要なときに、`sudo BUILD_TOOLS_TRIVY=1 bash .devcontainer/features/build-tools/install.sh` で導入します。

```bash
GH_REPO=ppoi/vivarium-wsl-os scripts/check-vulnerabilities.sh <SBOM（.spdx.json）> <空のディレクトリ>
```

パッケージの更新については、次のとおりです。


- `configure-rootfs.sh` と `install-docker.sh` は、すべてのパッケージを更新します。リポジトリの取得に 1 つでも失敗すると、構築は失敗します。
- `docker-ce` のメジャーを留めて構築する場合は、`install-docker.sh` の 2 番目の引数に指定します。省略すると最新版が入ります。そのメジャーがリポジトリに無い場合は失敗します。

  ```bash
  sudo scripts/install-docker.sh .work/artifacts/<ビルド識別子>/rootfs 29
  ```

- `install-docker.sh` は、最後に、更新できるのに残っているパッケージを調べてログに出します。

  | ログの表示 | 意味 | 構築 |
  |---|---|---|
  | `held (docker-ce major N)` | メジャーの指定により留めた | 続ける |
  | `deferred (Ubuntu phased update)` | Ubuntu が段階的に配信している途中 | 続ける |
  | `NOT UPDATED` | 理由が無いのに残っている（依存関係の問題など） | 失敗 |

検証は、アーカイブを一時ディレクトリに展開して行い、構築物は変更しません。秘密情報の検査（gitleaks）は `config/gitleaks.toml` の許可設定を使います。許可は、誤検出と確認された1件（Perl の API ドキュメントの行）に限ります。

## 4. 未決事項

- Windows/WSL で行う手動の受入試験の手順（`release.md` で扱う予定）
