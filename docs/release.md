# リリース手順

Written for: 初回リリースを含め、リリースを行う担当者（人）。

> 状態: 初回リリース（0.1.0）に向けて記載。手順は、実際のリリースで確認しながら更新する。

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
| 用途 | 機能の追加や設定の変更を含む版 | パッケージの更新だけの版（最新の正式リリースと同じコミットから作る） |
| バージョン | 人が決める | 既存のタグの最大値の `Z` を +1 する |
| タグの作成 | 人 | GitHub（公開したときに作られる。ドラフトの間はタグが無い） |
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
| 6. `released` の更新 | 人 | ブランチ `released` を、公開した版のコミットに進める（[4. 公開](#4-公開)） |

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

月次は `Monthly package update`（`.github/workflows/monthly-update.yml`）で、週次は `Weekly vulnerability check`（`.github/workflows/weekly-vulnerability-check.yml`）で動きます。リリースを作る部分は、次のとおり動きます。

- 最新の正式リリースと同じコミットから構築する。`main` にある、まだ正式リリースしていない変更は含まれない。
- 最新の正式リリースのコミットを、ブランチ `released` が指している必要がある。指していない場合は、構築の前に失敗する（理由は [4. 公開](#4-公開)）。
- 先に Draft を作って成果物を添付し、最後に公開する。途中で失敗した場合は Draft を削除するため、タグも Release も残らない。
- 手動リリースと同時には実行されない。構築の間に人が新しいタグを push した場合は、番号が変わるため失敗する。もう一度実行する。
- 本文には、契機、更新されたパッケージの新旧の版、対象の CVE と USN（ある場合）、実機受入が未実施であることを書く。

人が作ったタグの版を受入中（未公開）の間も、自動リリースは止まりません。この場合、自動リリースのほうが大きい番号になり、受入中の版の変更を含みません（例: 0.3.0 が受入中で、最新の正式リリースが 0.2.1 の場合、0.2.1 をもとに 0.3.1 が作られる）。受入中の版は、早めに公開するか、番号を付け直してください。

**月次（毎月 25 日 9:00 JST）**

1. 現時点のパッケージで rootfs を構築し、自動検証を行う。
2. 最新の正式リリースの SBOM と、パッケージの版を比べる。差が無ければ終了する。
3. 差があれば、2.5 の表に従ってリリースし、所有者に通知する。

開始は、GitHub の混雑により遅れることがあります。手動でも起動できます。`dry_run` が `true` の場合は、構築と比較だけを行い、リリースも通知もしません。結果と通知の文面は、実行結果の画面（Summary）に表示されます。

**週次（毎週日曜 8:23 JST）**

「緊急」は、修正版があり、CVSS 9.0 以上、または Ubuntu の priority が critical か high のものとします。CVSS は、情報源のうち最も高い値を使います。

1. 第 1 段: Zero Wire のフィード（critical と high の直近 100 件ずつ）から、Docker や Ubuntu に関係するものを拾う。早期検知のための記録で、リリースの可否には使わない。
2. 第 2 段: 最新の正式リリースの SBOM にあるパッケージを、次の情報源で調べる。第 1 段の結果にかかわらず、毎回行う。
   - Ubuntu のパッケージ: USN（Canonical の OVAL）、OSV.dev、Trivy
   - Docker のパッケージ: Docker Engine の GitHub の告知とリリースノート、OSV.dev（組み込まれている Go モジュール）
3. Docker のパッケージに該当がある場合は、いま配布されている版をダウンロードして中の Go モジュールを調べ、現行のメジャーで直るか、新しいメジャーでしか直らないかを確かめる。
4. 緊急の脆弱性に修正版があれば、構築と自動検証を行う。続けて、構築した成果物をもう一度調べ、対象の脆弱性が残っていないことを確かめる。残っている場合は公開せず、失敗として通知する。
5. 2.5 の表に従ってリリースし、所有者に通知する。

判定の内訳（深刻度が分からないもの、第 1 段で拾ったものを含む）は、実行結果の画面（Summary）に表示されます。手動でも起動できます。`dry_run` が `true` の場合は、調査、構築、修正の確認だけを行い、リリースも通知もしません。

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
| 週次 | 上の2つが同時に見つかった | **正式**（現行のメジャーで直る分） | あり（残りも書く。残りは次の週次でドラフトになる） |
| 週次 | 深刻度は緊急の基準に当たるが、修正版なし | しない | あり（同じ脆弱性は1回だけ） |
| 週次 | 第 1 段（Zero Wire）だけが失敗 | 第 2 段の結果に従う | あり |
| 共通 | 情報の取得、比較、構築、検証、リリースのどれかが失敗 | しない | あり（失敗の内容） |

### 2.6 自動リリースの手動起動

定期実行を待たずに、最新の正式リリースのパッケージを更新したドラフトを作れます。動作の確認にも使います。この方法では公開されません。

1. GitHub の Actions で `Auto release (draft only)` を選び、`main` ブランチで実行する。
   - `docker_major`: 通常は空のままにする（最新版が入る）。`docker-ce` を特定のメジャーに留める場合だけ、番号（例: `29`）を入れる。リリースのバージョンやタグは入れない。番号は自動で決まり、タグを先に作る必要もない。
   - `dry_run`: `true` なら、構築、検証、本文の生成だけを行う。本文は、実行結果の画面（Summary）に表示される。
2. `dry_run` が `false` の場合は、Draft Release ができる。前に自動で作られたドラフトは削除される。
3. 公開する場合は、[受入チェックリスト](#3-受入チェックリスト)を実施する。合格したら、本文の「実機受入は未実施です」の行を受入の記録に書き換え、Publish する。

本文の末尾にあるコメント（`<!-- vivarium-auto-release ... -->`）は、自動で作ったドラフトの目印です。残したいドラフトからは、このコメントを消してください。消すと、自動で削除されなくなります。

### 2.7 通知を受けたときの対応

通知は、このリポジトリの Issue として届きます。本文で所有者にメンションします。対応が終わったら、Issue をクローズしてください。

| Issue の題名 | 状態 | 対応 |
|---|---|---|
| `X.Y.Z を公開しました` | 正式リリースを公開済み。実機受入は未実施 | 必須の対応はない。不具合が見つかった場合は、[ロールバック](#5-ロールバック)で前の版に戻し、修正は新しいバージョンで行う |
| `X.Y.Z の受入をお願いします` | ドラフトで停止。未公開 | ドラフトの成果物で[受入チェックリスト](#3-受入チェックリスト)を実施する。合格したら、本文の「実機受入は未実施です」の行を受入の記録に書き換え、Publish する。公開しない場合は、そのままでよい（次の自動リリースのときに削除される） |
| `修正版の無い緊急の脆弱性があります` | リリースしていない。最新の正式リリースが影響を受ける | 下の「修正版の無い緊急の脆弱性」の手順 |
| `…の一部が失敗しました` | 第 1 段（Zero Wire）だけが失敗。脆弱性の確認は終わっている | 1 回だけなら対応はない。次の週も続く場合は、フィードの URL や形式が変わっていないかを調べ、直す Issue を登録する |
| `…が失敗しました` | 更新の有無を確認できていない可能性がある | 下の「失敗」の手順 |

**緊急リリース（週次）**

週次の通知には、対象の CVE と USN、影響するパッケージ、修正された版の表が付きます。

- 公開済みの場合は、利用者に更新を案内する。更新の手順は[利用マニュアル](user-guide.md)を参照する。
- 「直っていない緊急の脆弱性」の表がある場合は、その脆弱性はリリースした版にも残っている。修正された版が「`docker-ce` の新しいメジャー」のものは、次の週次でドラフトが作られ、受入の依頼が届く。「なし」のものは、下の「修正版の無い緊急の脆弱性」の手順に従う。
- 受入の依頼の Issue は、受入が終わるまで開いたままにする。開いている間は、同じ脆弱性のドラフトを作り直さない。公開せずにクローズすると、次の週次でドラフトがもう一度作られる。

**修正版の無い緊急の脆弱性**

1. Issue の表のリンクから内容を読み、この rootfs の使い方で影響があるかを判断する。Docker のパッケージは、組み込まれている Go モジュールの版で判定しているため、問題の処理を使っていないこともある。
2. 影響がある場合は、回避策（設定の変更、該当する機能を使わないことなど）を利用者に知らせる。
3. 影響が無いと確認できた場合は、下の「影響の無い脆弱性の除外」の手順で除外する。
4. 確認したら Issue をクローズする。修正版が出ると、週次が自動でリリースする。同じ脆弱性は、修正版が出るまで通知されない。

通知済みかどうかは、Issue の本文の末尾にあるコメント（`<!-- vivarium-vulnerabilities ... -->`）で判断しています。消すと、もう一度通知されます。

**影響の無い脆弱性の除外**

影響が無いと確認した脆弱性は、`config/vulnerability-exceptions.json` に書くと、緊急リリースの理由にならず、通知もされなくなります。月次のパッケージ更新には影響しません。

除外してよいのは、次のどちらかを、ソースか公式の告知で確かめた場合だけです。深刻度が低そうに見える、修正版が出ない、といった理由では除外しません。

- 問題の処理が、パッケージに組み込まれていない。
- 問題の処理が動く条件（OS、機能、設定）が、この rootfs では成り立たず、利用者の通常の操作でも成り立つことがない。

手順は次のとおりです。

1. 次の 5 項目を書いた PR を作る。どれかが欠けているか、形式が正しくない場合は、検査が失敗する。

   | 項目 | 内容 |
   |---|---|
   | `id` | 通知に書かれた識別子（例: `CVE-2026-39821`） |
   | `package` | 通知に書かれたパッケージ（例: `containerd.io`）。同じ CVE でも、別のパッケージは除外されない |
   | `version` | 確認した版。通知の「影響する版」をそのまま書く |
   | `confirmed` | 確認した日（`YYYY-MM-DD`） |
   | `reason` | 影響が無いと判断した根拠 |

2. 人が根拠を確かめてから、マージする。
3. パッケージの版が変わると、除外は効かなくなる。新しい版にも影響する場合は、もう一度通知される（修正版があればリリースされる）。新しい版で確認し直し、影響が無ければ `version`、`confirmed`、`reason` を更新する。
4. 修正された版に更新されたら、項目を削除する。

除外した脆弱性と理由は、週次の実行結果の画面（Summary）に毎回表示されます。

**失敗**

1. Issue に「原因」とコマンドが書かれている場合は、それを実行し、手順 3 に進む。
   書かれていない場合は、Issue のリンクから実行ログを開き、失敗したジョブを確認する。
2. [Releases](https://github.com/ppoi/vivarium-wsl-os/releases) を見て、リリースが作られていないことを確認する。公開の直後に失敗した場合は、リリースが残っていることがある。
3. 一時的な失敗（ネットワークなど）や、実行中にタグが push されたことによる失敗の場合は、失敗した workflow（`Monthly package update` か `Weekly vulnerability check`）を `dry_run=false` で実行し直す。
4. 週次で「修正が入っていませんでした」と書かれている場合は、配布元のミラーへの反映の遅れが考えられる。翌日に実行し直す。
5. 繰り返し失敗する場合は、原因を直す Issue を登録する。直るまでの間は、必要に応じて手動でリリースする。

Issue を登録できなかった場合は、通知が届きません。この場合は、workflow の実行自体が失敗になります。

### 2.8 定期実行が止まっていないことの確認

公開リポジトリでは、60 日間活動が無いと、GitHub が定期実行を[自動で無効にします](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule)。対策は次の2つです。

- 定期実行のたびに、workflow を API で有効にし直す（`scripts/keep-schedule-enabled.sh`）。これで期限が延びると報告されているが、GitHub の公式の説明には無いため、確実とは言えない。
- 更新や緊急の脆弱性が無いときは通知が届かないため、止まっていても通知では気づけない。所有者は、3 か月に1回、Actions の履歴に、`Monthly package update` は毎月 25 日、`Weekly vulnerability check` は毎週日曜の実行があることを確認する。無効になっている場合は、画面の「Enable workflow」で有効に戻し、`dry_run=false` で実行する。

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
| 23 | `/workspaces/.vivarium/env` に書いた環境変数が、ログインシェルと、`remoteEnv` で渡した DevContainer の中で設定される。11 の後も同様である | 利用マニュアル 3.3 の手順で `VIVARIUM_TEST=ok` を書き、起動し直して `bash -lc 'echo $VIVARIUM_TEST'`（`ok`）。`"remoteEnv": {"VIVARIUM_TEST": "${localEnv:VIVARIUM_TEST}"}` を書いた DevContainer の中で `echo $VIVARIUM_TEST`（`ok`） | |

### 記録の例

```text
受入日: 2026-12-XX
担当: （名前）
対象: vivarium-wsl-X.Y.Z-ubuntu-26.04-amd64.tar.gz（SHA-256: ...）
結果: 1〜23 すべて合格 / 未実施: 8（理由）
```

## 4. 公開

**手動リリースと、自動リリースがドラフトで止めた版**

- 受入の全項目が合格した場合にだけ、Draft を Publish する。
- 「未実施」が残る場合は、公開しない。未実施の理由を記録し、人が判断する。

手動リリースを公開したら、続けてブランチ `released` を、その版のコミットに進めます（`X.Y.Z` は公開したバージョン）。

```bash
git fetch origin --tags
git push origin "X.Y.Z^{commit}:refs/heads/released"
```

- `released` は、自動リリースのために、最新の正式リリースのコミットを指すブランチである。GitHub は、workflow ファイルの内容がどのブランチとも違うコミットに、`GITHUB_TOKEN` でリリースを作ることを認めない。`main` の workflow を変えるとこの状態になるため、ブランチで残しておく（タグだけでは足りない）。
- 進め忘れると、次の自動リリースが構築の前に失敗し、必要なコマンドが通知される。
- 自動リリースを公開したとき（ドラフトを人が公開したときを含む）は、同じコミットから作られているため、更新は要らない。
- `released` は削除しない。開発や修正のコミットを積まない。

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
- 未公開の古いドラフトは、自動リリースが新しいリリースかドラフトの作成に成功した後に削除する。自動で作ったドラフトだけを対象とし、人が作ったものと、手動リリース（`Release (manual)`）のものは残す。

## 7. 既知の制限

- `systemd-modules-load.service` は、WSL のカーネルでは `libkmod` が使えないため失敗する。この失敗だけなら、`systemctl is-system-running` が `degraded` になるが、受入は可とする（既知の無害な制限）。

## 8. 関連

- 要件: [requirements.md](requirements.md)
- 利用マニュアル: [user-guide.md](user-guide.md)
- 開発の流れ: [development-process.md](development-process.md)
- 決定記録: [decisions.md](decisions.md)
