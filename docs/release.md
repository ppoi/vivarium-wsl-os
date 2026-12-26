# リリース手順

Written for: 初回リリースを含め、リリースを行う担当者（人）。

> 状態: 初回リリース（0.1.0）に向けて記載。手順は、実際のリリースで確認しながら更新する。

> 自動リリースは、まだ動いていません（2026-12-26 時点）。この文書の自動リリースの記載は、実装する予定の内容です（#53）。動き始めるまでは、すべてのリリースを手動で行います。

この文書は、タグの作成から、Draft Release の作成、WSL での受入、公開、ロールバックまでを扱います。要件の詳細は [requirements.md](requirements.md) を参照してください。

## 1. 原則

リリースには、人が行う「手動リリース」と、定期実行の workflow が行う「自動リリース」があります。

- 手動リリースの作成と公開は、人が行う。
- 自動リリースの作成と公開は、レビュー済みの workflow だけが行う。
- エージェントは、どちらのリリースも、タグの作成も行わない（[AGENTS.md](../AGENTS.md)）。
- 手動リリースと、自動リリースがドラフトで止めた版の公開（Publish）は、WSL の実機受入が合格した後に人が行う。受入の結果は記録する。
- 自動の正式リリースでは、自動検証の合格で実機受入に代える。Release の本文に「実機受入は未実施」と書く。
- タグは `X.Y.Z` の形式（`v` を付けない）。`main` 上のコミットにだけ付ける。
- 公開した Release とタグは、原則として変更しない。修正は新しいバージョンで行う。

## 2. リリースの流れ

| 項目 | 手動リリース | 自動リリース |
|---|---|---|
| 契機 | 人が必要と判断したとき | 月次と週次の定期実行 |
| 用途 | 機能の追加や設定の変更を含む版 | パッケージの更新だけの版（最新の正式リリースと同じコミットから作る。提案で、#56 で確定） |
| バージョン | 人が決める | リビジョン（`X.Y.Z` の `Z`）を +1 する |
| タグの作成 | 人 | workflow（検証の合格後。ドラフトで止めた版は公開時。時期は提案で、#56 で確定） |
| 公開の条件 | 実機受入の合格 | 自動検証の合格（ドラフトで止めた版は、実機受入の合格） |
| 公開する人 | 人 | workflow（ドラフトで止めた版は人） |
| 通知 | なし | リポジトリの所有者に届く |

手動リリースは、次の表と 2.1〜2.3 の手順で行います。自動リリースは 2.4 と 2.5 を参照してください。

| 段階 | 担当 | 内容 |
|---|---|---|
| 1. タグの作成 | 人 | `main` 上のコミットに `X.Y.Z` のタグを付けて push する |
| 2. dry run | 人 | `Release (manual)` を、`tag=X.Y.Z`、`dry_run=true` で実行する。構築と段階 3 の検証だけを行う |
| 3. Draft Release | 人 | 同じタグで、`dry_run=false` で実行する。Draft Release が作られ、成果物が添付される |
| 4. 受入 | 人（Windows/WSL） | 下の「受入チェックリスト」を実機で確認し、結果を記録する |
| 5. 公開 | 人 | 受入が合格したら、Draft を Publish する |

### 2.1 タグの作成

```bash
git checkout main && git pull --ff-only origin main
git tag X.Y.Z
git push origin X.Y.Z
```

タグを作る前に、対象のコミットが `main` 上にあることを確認します。ワークフローは、`origin/main` に含まれないタグを拒否します。

### 2.2 dry run

GitHub の Actions で `Release (manual)` を選び、`tag` に `X.Y.Z`、`dry_run` に `true` を指定して実行します。

- build ジョブが成功し、段階 3 の検証（`all checks passed`）が出ていること。
- release ジョブはスキップされること。

### 2.3 Draft Release の作成

同じタグで、`dry_run` を `false` にして実行します。

- Draft Release `X.Y.Z` が作られ、次の4つが添付されていること。
  - `vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz`
  - `vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz.sha256`
  - `vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.spdx.json`（SBOM）
  - `build-metadata.json`

添付された `tar.gz` と `.sha256` を、同じフォルダにダウンロードし、次のいずれかの方法で照合します（`X.Y.Z` は実際のバージョンに置き換える）。

**PowerShell（Windows）**

```powershell
$name = "vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz"
$expected = (Get-Content ".\$name.sha256").Split(" ")[0]
$actual = (Get-FileHash ".\$name" -Algorithm SHA256).Hash
if ($expected -ieq $actual) { "OK: $actual" } else { "MISMATCH: expected $expected, got $actual" }
```

**コマンドプロンプト（cmd.exe）**

```bat
certutil -hashfile vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz SHA256
type vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz.sha256
```

`certutil` が表示したハッシュ（2行目）と、`.sha256` の先頭の値が一致することを、目視で確認する。大文字と小文字は区別しない。

**Linux / macOS / DevContainer（bash）**

```bash
sha256sum -c vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz.sha256
```

### 2.4 自動リリースの流れ

まだ動いていません。実装は #56（リリース）、#57（月次）、#58（週次）で行います。定期実行は、全パッケージを更新する変更（#55）を含む版を、人が一度正式リリースしてから有効にします。

**月次（毎月 25 日）**

1. 現時点のパッケージで rootfs を構築し、自動検証を行う。
2. 最新の正式リリースの SBOM と、パッケージの版を比べる。差が無ければ終了する。
3. 差があれば、2.5 の表に従ってリリースし、所有者に通知する。

**週次（毎週日曜 9:00 JST）**

1. Zero Wire のフィードと、最新の正式リリースに入っているパッケージの照会の2段構えで、Ubuntu と Docker の脆弱性を調べる。
2. 緊急の脆弱性が無ければ終了する。「緊急」は、修正版があり、CVSS 9.0 以上、または Ubuntu の priority が critical か high のものとする。
3. 緊急の脆弱性があれば、構築と自動検証を行い、2.5 の表に従ってリリースし、所有者に通知する。

### 2.5 正式リリースとドラフトの使い分け（自動リリース）

Docker のメジャーは、`docker-ce` のバージョンだけで判定します。

| 契機 | 状況 | リリース | 通知 |
|---|---|---|---|
| 月次 | 更新なし | しない | なし |
| 月次 | 更新あり、Docker のメジャーは同じ | **正式**（自動で公開） | あり |
| 月次 | 更新あり、Docker のメジャーが上がった | **ドラフト**（人が受入後に公開） | あり（受入の依頼） |
| 週次 | 緊急の脆弱性なし | しない | なし |
| 週次 | 緊急の脆弱性あり、Docker の現行のメジャーで直る | **正式**（自動で公開。`docker-ce` は現行のメジャーに留める） | あり |
| 週次 | 緊急の脆弱性あり、修正が Docker の新しいメジャーにしか無い | **ドラフト**（人が受入後に公開） | あり（受入の依頼） |
| 週次 | 深刻度は緊急の基準に当たるが、修正版なし（提案。#58 で確定） | しない | あり |
| 共通 | 情報の取得、構築、検証のどれかが失敗（提案。#57、#58 で確定） | しない | あり（失敗の内容） |

## 3. 受入チェックリスト

対象は、手動リリースと、自動リリースがドラフトで止めた版です。自動の正式リリースでは、公開の条件にしません。

Windows の WSL で、Draft の `tar.gz` を使って確認します。ここに書かれた項目は、すべて人が実機で確認します（自動の検証は、段階 3 で行われています）。

受入の記録は、Release の本文か、関連する Issue のコメントに残します。確認できなかった項目は「未実施」と書きます。

この表は、要件 [§7 受入条件](requirements.md#7-受入条件リリース前windowswslで手動実施) の項目をすべて含みます。§7 を変えた場合は、この表も同じ PR で更新します。

| # | 確認内容 | コマンド（例） | 結果 |
|---|---|---|---|
| 1 | 成果物の SHA-256 が一致する | `Get-FileHash <tar.gz> -Algorithm SHA256` | |
| 2 | `wsl --import` が成功する | `wsl --import vivarium <専用フォルダ> <tar.gz>` | |
| 3 | 既定ユーザーで起動する（パスワードを求められない） | `wsl -d vivarium` | |
| 4 | `whoami` が `vivarium`、`sudo -n true` が成功する | `whoami`、`sudo -n true && echo ok` | |
| 5 | systemd が起動している（`degraded` は、`systemd-modules-load` のみなら既知の制限として可） | `systemctl is-system-running`、`systemctl --failed` | |
| 6 | Docker が動作する（サービスは有効化され、起動すると動く） | `sudo systemctl start docker && docker info`、`docker run --rm hello-world` | |
| 7 | buildx と compose が動作する | `docker buildx version`、`docker compose version` | |
| 8 | VSCode で DevContainer を開ける（git clone の後、Reopen in Container） | VSCode の「Reopen in Container」 | |
| 9 | `wsl --shutdown` の後に再起動して、3〜7 が再現する | `wsl --shutdown` の後に `wsl -d vivarium` | |
| 10 | VHDX を接続してから起動すると、ワークスペース用 VHDX が `/workspaces` に自動でマウントされ、データが残っている | `wsl --mount <VHDX> --vhd --bare` の後に `wsl -d vivarium`、`findmnt /workspaces` | |
| 11 | unregister → import → VHDX の再マウントの後も、データが残っている | `wsl --unregister vivarium` の後に、import と再マウント | |
| 12 | SBOM（SPDX JSON）が生成されている | 添付の `.spdx.json` を開いて確認 | |
| 13 | FR-05 のコマンドが実行でき、ロケールとタイムゾーンが正しい | `ip -V`、`ss -V`、`dig -v`、`ping -V`、`curl --version`、`openssl version`、`git --version`、`less --version`、`sudo -V`、`locale -a`（`C.utf8` と `ja_JP.utf8`）、`date`（JST） | |
| 14 | `vivarium` が `docker` グループに所属し、`sudo` なしで `docker` を実行できる | `id -nG`、`docker run --rm hello-world`（`sudo` を付けない） | |
| 15 | VHDX を接続せずに起動したとき、`/workspaces` の所有者が `vivarium`、権限が 0755 である。ワークスペース用 VHDX（ext4、ラベル `vivarium-volume`）を接続してから起動すると `/workspaces` にマウントされ、所有者が `vivarium` である。シェルと Docker の両方から同じ内容が見える | 接続せずに起動して `findmnt /workspaces`（何も出ない）と `stat -c '%U %a' /workspaces`（`vivarium 755`）。接続してから起動して `findmnt -no SOURCE,FSTYPE /workspaces`、`ls -ld /workspaces`、`ls -A /workspaces` と `docker run --rm -v /workspaces:/w debian:trixie ls -A /w`（同じ内容） | |
| 16 | `credential.helper` が `wingcm` である | `git config --system credential.helper` | |
| 17 | WSL から、認証が必要なリポジトリの HTTPS の `git clone` と `git push` で、GCM の認証が使われる（Git for Windows を導入したホスト） | `git clone https://...`、`git push` | |
| 18 | rootfs に `/devcontainer-state` が無く、`/etc/fstab` に `/devcontainer-state` の行が無い。VHDX を接続せずに起動しても、起動が止まらず、rootfs 上に何も作られない（`systemctl --failed` と起動にかかる時間も記録する） | `ls -ld /devcontainer-state`（無い）、`grep devcontainer-state /etc/fstab`（何も出ない）。接続せずに起動して `ls -A /workspaces`（空）、`systemctl --failed`、2 分後に `systemd-analyze` | |
| 19 | ログインシェルで `DEVCONTAINER_STATE_SOURCE` と `DEVCONTAINER_STATE_TYPE` が設定されている | `bash -lc 'echo $DEVCONTAINER_STATE_SOURCE $DEVCONTAINER_STATE_TYPE'`（`/workspaces/.devcontainer-state bind`） | |
| 20 | FR-14 の `mounts` を書いた DevContainer で、コンテナ内の `/devcontainer-state` に `/workspaces/.devcontainer-state` の内容が見え、書き込める。VHDX を接続せずに起動した場合、DevContainer の起動がマウント元が無いというエラーで止まる | DevContainer の中で `findmnt /devcontainer-state` と `ls -A /devcontainer-state`（WSL のシェルの `ls -A /workspaces/.devcontainer-state` と同じ内容）、`touch /devcontainer-state/x && rm /devcontainer-state/x`。VHDX を接続せずに起動して「Reopen in Container」 | |
| 21 | DevContainer の中の `git push` で、GCM の認証が使われる | DevContainer の中で `git push` | |
| 22 | unregister → import → VHDX の接続の後も、`/workspaces/.devcontainer-state` の内容が残っている | 11 と同じ手順の後に、`ls -A /workspaces/.devcontainer-state` で内容を確認 | |

### 記録の例

```text
受入日: 2026-12-XX
担当: （名前）
対象: vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz（SHA-256: ...）
結果: 1〜22 すべて合格 / 未実施: 8（理由）
```

## 4. 公開

**手動リリースと、自動リリースがドラフトで止めた版**

- 受入の全項目が合格した場合にだけ、Draft を Publish する。
- 「未実施」が残る場合は、公開しない。未実施の理由を記録し、人が判断する。

**自動の正式リリース**

- 構築と自動検証（`scripts/verify-rootfs.sh`）がすべて成功した場合にだけ、workflow が公開する。人の確認は経ない。
- 自動検証で見つからない不具合は、そのまま利用者に届く。問題が見つかった場合は、[ロールバック](#5-ロールバック)で前の版に戻し、修正は新しいバージョンで行う。

**共通**

- 公開後は、Release の添付ファイルを差し替えない。修正は新しいバージョンで行う。

## 5. ロールバック

直前の版へ戻す場合は、保持している Release の `tar.gz` を使います（[保持](#6-保持)を参照）。

```powershell
wsl --unregister vivarium
wsl --import vivarium <専用フォルダ> <前の版の tar.gz>
wsl --mount <VHDX> --vhd --bare
```

VHDX を接続してから `wsl -d vivarium` で起動すると、`/workspaces` が自動でマウントされます。戻す先の版が、ステート用ディレクトリを `/devcontainer-state` にバインドマウントしていた版（0.1.0 など）の場合は、その版の利用マニュアルの手順に従ってください（`/workspaces/.devcontainer-state` のデータはそのまま使えます）。

注意点は次のとおりです。

- `/var/lib/docker` のイメージやボリュームは、unregister で失われる。必要なデータは `/workspaces` に置いておく。
- ワークスペースの VHDX は、rootfs とは別のファイルなので、残る。

## 6. 保持

- 公開した GitHub Release は、手動と自動のどちらも、すべて残す。
- Git タグは削除しない。
- 残した Release は、ロールバックに使えること。
- 未公開の古いドラフトは、自動リリースが新しいリリースかドラフトを作るときに削除する（まだ動いていない）。自動で作ったドラフトだけを対象とし、人が作ったものは残す（提案。#56 で確定）。

## 7. 既知の制限

- `systemd-modules-load.service` は、WSL のカーネルでは `libkmod` が使えないため失敗する。この失敗だけなら、`systemctl is-system-running` が `degraded` になるが、受入は可とする（既知の無害な制限）。

## 8. 関連

- 要件: [requirements.md](requirements.md)
- 利用マニュアル: [user-guide.md](user-guide.md)
- 開発の流れ: [development-process.md](development-process.md)
- 決定記録: [decisions.md](decisions.md)
