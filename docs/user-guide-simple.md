# 利用マニュアル（簡易運用: ワークスペース VHDX を使わない構成）

Written for: vivarium の WSL ディストリビューションを、ワークスペース VHDX を作らずに導入し、DevContainer で開発する利用者。

> 状態: 簡易運用の手順は、実機で確認していない。確認が必要な箇所には「（要実機確認）」と付けている。通常運用の手順は [user-guide.md](user-guide.md) を参照する。

この文書は、Windows 上の WSL ディストリビューション `vivarium` を、`/workspaces`（ステート用ディレクトリ `/workspaces/.devcontainer-state` を含む）をディストリビューション内の通常のディレクトリとして使う構成（簡易運用）で導入、利用、更新、保守する手順を扱います。ワークスペース VHDX の作成、フォーマット、接続は行いません。

## 0. 前提と注意

- この文書は、既定の名前 `vivarium` を前提に書いています。別の名前を使う場合は、コマンドの `vivarium` を読み替えてください。
- コマンドは、特に指定がない限り Windows の PowerShell（`wsl` の操作）と、WSL 内のシェル（`sudo` などの操作）で実行します。
- 既定ユーザー `vivarium` は、次の権限を持ちます。どちらも root 相当の権限です。
  - `docker` グループに所属する。
  - `sudo` をパスワードなし（NOPASSWD）で実行できる。
- **`/workspaces` は、ディストリビューションの仮想ディスク（例: `C:\vivarium\distro\ext4.vhdx`）の中に置かれます。** 別のボリュームではありません。
- **`wsl --unregister vivarium` を実行すると、`/workspaces`（ステート用ディレクトリを含む）もすべて消えます。** 更新の前には、必ず 4 章のバックアップを取ってください。
- コンテナ、イメージ、Docker のボリューム（`/var/lib/docker`）も、unregister で失われます。
- ステート用ディレクトリ `/workspaces/.devcontainer-state`（DevContainer の中では `/devcontainer-state`）には、AWS CLI の SSO キャッシュや Claude Code の認証情報が保存されることがあります。これらはバックアップファイルにも含まれます。`gh auth login` の結果は保存されません。
- 環境変数のファイル `/workspaces/.vivarium/env`（3.4、任意）に書いたトークンは、暗号化されずに保存され、バックアップファイルにも含まれます。

## 1. 用語

| 用語 | 意味 |
|---|---|
| rootfs | 配布される `vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz`。OS と Docker 一式を含む。ワークスペースは含まない |
| ディストリビューション | `wsl --import` で作られた `vivarium`。rootfs から作られる |
| 専用フォルダ | ディストリビューションのファイル（`ext4.vhdx`）を置くフォルダ（例: `C:\vivarium\distro`） |
| バックアップフォルダ | `/workspaces` の tar を置く Windows 側のフォルダ（例: `C:\vivarium\backup`）。専用フォルダの外に置く |

### 1.1 通常運用（ワークスペース VHDX）との違い

| 項目 | 通常運用 | 簡易運用 |
|---|---|---|
| ワークスペース VHDX の作成とフォーマット | 行う | 行わない |
| `/etc/fstab` の `LABEL=vivarium-volume` の行（rootfs に入っている） | そのまま使う | コメントにする（任意、2.5） |
| `/workspaces` | rootfs のマウントポイントに、起動時に VHDX がマウントされる | rootfs の `/workspaces` をそのまま使う |
| ステート用ディレクトリ `/workspaces/.devcontainer-state` | VHDX の上にある | rootfs の上にある |
| 起動のたびの `wsl --mount` | 行う | 行わない |
| 更新時の `/workspaces` | VHDX に残る | 消える。バックアップと復元が必要 |
## 2. 初回の導入

### 2.1 rootfs の取得と検証

1. GitHub Release から `vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz` と、`.sha256` を同じフォルダにダウンロードします。
2. PowerShell で SHA-256 を照合します（`<バージョン>` は実際の版に置き換えます）。

   ```powershell
   $name = "vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz"
   $expected = (Get-Content ".\$name.sha256").Split(" ")[0]
   $actual = (Get-FileHash ".\$name" -Algorithm SHA256).Hash
   if ($expected -ieq $actual) { "OK: $actual" } else { "MISMATCH: expected $expected, got $actual" }
   ```

   `MISMATCH` が表示された場合は、インポートしないでください。ダウンロードし直します。

### 2.2 ディストリビューションのインポート

```powershell
wsl --import vivarium C:\vivarium\distro .\vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz
wsl -d vivarium
```

WSL 内で、既定ユーザーとして起動することを確認します。

```bash
whoami                    # vivarium と表示されること
sudo -n true && echo ok   # パスワードを求められずに ok と表示されること
```

### 2.3 `/workspaces` の確認

`/workspaces` は rootfs に作成済みです（所有者 `vivarium`（UID/GID 1000）、権限 0755）。作り直す必要はありません。確認だけ行います。

```bash
stat -c '%U:%G %a' /workspaces   # vivarium:vivarium 755 であること
```

`/workspaces` が無い場合（`/workspaces` を含まない古い版の rootfs）や、所有者か権限が違う場合は、次で作成して直します。

```bash
sudo mkdir -p /workspaces
sudo chown vivarium:vivarium /workspaces
sudo chmod 0755 /workspaces
```

### 2.4 ステート用ディレクトリの作成

DevContainer のツールの設定とキャッシュは、`/workspaces/.devcontainer-state` に保存します。DevContainer は、このディレクトリをコンテナ内の `/devcontainer-state` にマウントします（3.3）。初回だけ作成します。

```bash
mkdir -m 0700 /workspaces/.devcontainer-state
stat -c '%U:%G %a' /workspaces/.devcontainer-state   # vivarium:vivarium 700 であること
```

### 2.5 `/etc/fstab` の `/workspaces` の行を無効にする（任意）

rootfs の `/etc/fstab` には、通常運用のための次の行が入っています。

```text
LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2
```

`nofail` が付いているため、VHDX が無くても起動は止まらず、そのままでも動きます。ただし、次の理由から、行をコメントにしておくことを勧めます。

- ラベル `vivarium-volume` のディスクを誤って接続したまま起動すると、そのディスクが `/workspaces` にマウントされ、簡易運用のデータが見えなくなる。
- 起動のたびに systemd がこの行のディスクを待ち、約 90 秒後に失敗した unit として記録する（要実機確認）。

```bash
sudo sed -i 's|^LABEL=vivarium-volume /workspaces |# &|' /etc/fstab
grep ' /workspaces ' /etc/fstab   # 行頭に # が付いていること
```

### 2.6 Docker の確認

```bash
docker run --rm hello-world   # sudo なしで実行できること
```

動かない場合は `sudo systemctl start docker` を実行します。

## 3. 日常の利用

### 3.1 起動

```powershell
wsl -d vivarium
```

`wsl --mount`（通常運用の VHDX の接続）は不要です。
### 3.2 リポジトリの clone と DevContainer の起動

1. WSL 内の `/workspaces` 配下にリポジトリを clone します。

   ```bash
   cd /workspaces
   git clone https://github.com/<owner>/<repo>.git
   ```

2. VSCode で WSL に接続し、clone したフォルダを開きます。
3. コマンドパレットで「Dev Containers: Reopen in Container」を実行します。

### 3.3 `devcontainer.json` のステート用マウント

リポジトリで管理する `devcontainer.json` には、ステート用ディレクトリのマウントを次のように書きます。通常運用と同じ書き方で、簡易運用のための変更は要りません。

```jsonc
"mounts": [
  "source=${localEnv:DEVCONTAINER_STATE_SOURCE:devcontainer-state},target=/devcontainer-state,type=${localEnv:DEVCONTAINER_STATE_TYPE:volume}"
]
```

vivarium のログインシェルは、`/etc/profile.d/devcontainer-state.sh` で次の環境変数を設定します。簡易運用でも `/workspaces/.devcontainer-state` は存在するので、このディレクトリがそのままコンテナにバインドされます。

```bash
export DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state
export DEVCONTAINER_STATE_TYPE=bind
```

VSCode がこの環境変数を読むかは、要実機確認です。読まない場合は、名前付きボリューム `devcontainer-state` が使われます。その場合、データは `/var/lib/docker` に置かれ、4 章のバックアップには含まれず、更新で消えます。

### 3.4 環境変数の設定（トークンなど）

GitHub のトークンなど、自分で決めた環境変数を `/workspaces/.vivarium/env` に書いておくと、ログインシェルの起動時に読み込まれます。ファイルは `/workspaces` と一緒に、4 章のバックアップと 5 章の復元の対象になります。ファイルが無ければ、何も起きません。

> 注意: トークンは暗号化されずに保存されます。権限と有効期限を必要最小限にしたトークンを使ってください。ステート用ディレクトリ（`/workspaces/.devcontainer-state`）やリポジトリの中には置かないでください。ステート用ディレクトリは、マウントしたすべての DevContainer から読めます。

1. 初回だけ、ファイルを作成します。

   ```bash
   mkdir -m 0700 /workspaces/.vivarium && install -m 0600 /dev/null /workspaces/.vivarium/env
   stat -c '%U %a %n' /workspaces/.vivarium /workspaces/.vivarium/env   # vivarium 700 と vivarium 600 であること
   ```

2. VSCode で開いて編集します。シェルの履歴に残るため、`echo` などのコマンドにトークンを直接書かないでください。

   ```bash
   code /workspaces/.vivarium/env
   ```

   ```text
   # 1 行に 1 つ、名前=値 の形で書く
   GH_TOKEN_MY_REPO=<トークン>
   ```

3. 反映します。VSCode の WSL と DevContainer の画面をすべて閉じ、ディストリビューションを起動し直します。

   ```powershell
   wsl --terminate vivarium
   wsl -d vivarium
   ```

4. 値を表示せずに、設定されたことを確認します。

   ```bash
   [ -n "$GH_TOKEN_MY_REPO" ] && echo ok   # ok と表示されること
   ```

**書き方**

- `#` で始まる行と空行は無視されます。値の後ろに書いた `#` は、コメントにならず値に含まれます。
- 名前に使えるのは、英数字と `_` です（先頭に数字は使えません）。行頭の `export ` は、あっても構いません。
- 値は書いたとおりに設定されます。`$HOME` や `$(...)` は展開されません。そのため、`PATH=$PATH:...` のような追記には使えません（コマンドが見つからなくなります）。
- 行の前後の空白は取り除かれます。値を `"` または `'` で囲むと、その引用符だけが外れます。
- 同じ名前の環境変数がすでにある場合は、このファイルの値で上書きします。
- 形式が正しくない行は読み飛ばし、行番号だけを警告に表示します。

**DevContainer で使う**

読み込んだ環境変数は、DevContainer には自動では渡りません。渡すものを、リポジトリの `devcontainer.json` に書きます。

```jsonc
"remoteEnv": {
  "GH_TOKEN": "${localEnv:GH_TOKEN_MY_REPO}"
}
```

- トークンは、リポジトリごとに名前を分けることを勧めます。`GH_TOKEN` という名前のままファイルに書くと、WSL 内の `gh` など、その名前を読むすべてのツールに使われます。
- `containerEnv` ではなく `remoteEnv` を使ってください。`containerEnv` の値はコンテナの設定に保存され、`docker inspect` で見えます。

> 補足: `wsl -d vivarium -- <コマンド>` や systemd のサービスは、ログインシェルを通らないため、このファイルを読みません。コマンドを直接実行する場合は、`wsl -d vivarium -- bash -lc '<コマンド>'` とします。

### 3.5 終了

```powershell
wsl --shutdown
```

アンマウントの操作は不要です。

## 4. バックアップ

`/workspaces`（ステート用ディレクトリを含む）を、Windows 側のバックアップフォルダに tar で保存します。保存先は専用フォルダ（`C:\vivarium\distro`）の外にしてください。

```bash
mkdir -p /mnt/c/vivarium/backup
sudo tar -C / --numeric-owner -czpf /mnt/c/vivarium/backup/vivarium-data-$(date +%Y%m%d).tar.gz workspaces
ls -lh /mnt/c/vivarium/backup/
```

- `--numeric-owner` と `-p` で、所有者（1000:1000）と権限（`/workspaces/.devcontainer-state` の 0700）を保ちます。
- このファイルには、ステート用ディレクトリの認証情報と、`/workspaces/.vivarium/env` のトークンが含まれます。共有フォルダやクラウド同期のフォルダには置かないでください。
- リポジトリの変更は、こまめに push しておくのが最も確実です。

## 5. 更新

新しい版の rootfs に更新するときは、ディストリビューションを作り直します。**`/workspaces` も消えるため、必ず先にバックアップを取ります。**

1. 未 push の変更が無いことを確認し、4 章の手順でバックアップを取ります。
2. 新しい版の tar.gz を用意し、2.1 の手順で SHA-256 を照合します。
3. Windows で、既存のディストリビューションを削除し、新しい rootfs をインポートします。

   ```powershell
   wsl --unregister vivarium
   wsl --import vivarium C:\vivarium\distro .\vivarium-wsl-<新しいバージョン>-ubuntu-26.04-amd64.tar.gz
   wsl -d vivarium
   ```

4. 2.5（fstab の行を無効にする）を行った場合は、もう一度行います。新しい rootfs では、fstab の行が元に戻っているためです。
5. バックアップを復元します（`<日付>` は手順 1 のファイル名に合わせます）。

   ```bash
   sudo tar -C / --numeric-owner -xzpf /mnt/c/vivarium/backup/vivarium-data-<日付>.tar.gz workspaces
   stat -c '%U:%G %a' /workspaces/.devcontainer-state   # vivarium:vivarium 700 であること
   ```

6. `/workspaces` のリポジトリと、`/workspaces/.devcontainer-state` の内容が戻っていることを確認します。

### 5.1 ステート用ディレクトリが `/devcontainer-state` だった版のバックアップを復元する場合

以前の版（0.1.0 など）の簡易運用では、ステート用ディレクトリは rootfs の `/devcontainer-state` でした。そのころのバックアップには、`workspaces` と並んで `devcontainer-state` が入っています。手順 5 の後に、次で `/workspaces/.devcontainer-state` へ移します（`/workspaces/.devcontainer-state` がまだ無い場合）。

```bash
mkdir -p /tmp/restore
sudo tar -C /tmp/restore --numeric-owner -xzpf /mnt/c/vivarium/backup/vivarium-data-<日付>.tar.gz devcontainer-state
sudo mv /tmp/restore/devcontainer-state /workspaces/.devcontainer-state
stat -c '%U:%G %a' /workspaces/.devcontainer-state   # vivarium:vivarium 700 であること
```

更新の後、VSCode を再起動してから DevContainer をリビルドしてください（VSCode が新しい環境変数を読むため）。

## 6. 保守と注意

- `docker` グループと NOPASSWD の `sudo` は、どちらも root 相当の権限です。信頼できない人にディストリビューションを使わせないでください。
- 容量は、ディストリビューションの仮想ディスク（`ext4.vhdx`）を Docker のイメージやボリュームと共有します。削除したファイルの領域は、自動では Windows に返りません。回収の方法は WSL の版によって異なるため、この文書では扱いません（要実機確認）。
- `/workspaces` は別ボリュームではありません。ディストリビューションの破損や、誤った `wsl --unregister` で一緒に失われます。定期的に 4 章のバックアップを取ってください。
- ワークスペースの内容（業務データ、認証情報）は rootfs に含まれません。バックアップファイルの保管と、その持ち出しに注意してください。

### 6.1 通常運用（ワークスペース VHDX）へ移る場合

1. 4 章の手順でバックアップを取ります。
2. 通常運用の手順（[user-guide.md](user-guide.md) の 2.3〜2.4）で VHDX を作成し、フォーマットします（`mkfs.ext4 -L vivarium-volume -E root_owner=1000:1000`）。
3. 2.5 でコメントにした fstab の行を元に戻します。

   ```bash
   sudo sed -i 's|^# \(LABEL=vivarium-volume /workspaces \)|\1|' /etc/fstab
   ```

4. 停止し、VHDX を接続してから起動します。`/workspaces` に VHDX がマウントされます。

   ```powershell
   wsl --terminate vivarium
   wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
   wsl -d vivarium
   ```

5. `findmnt /workspaces` で VHDX がマウントされていることを確かめてから、バックアップを VHDX 上に展開します。ステート用ディレクトリも一緒に移ります。

   ```bash
   findmnt /workspaces
   sudo tar -C / --numeric-owner -xzpf /mnt/c/vivarium/backup/vivarium-data-<日付>.tar.gz workspaces
   ```

6. VHDX をマウントしている間、rootfs 上の `/workspaces` の元の内容は隠れて残り、ディストリビューションの仮想ディスクの容量を使い続けます。VHDX 上の内容を確認した後、容量を空けたい場合は、停止して VHDX を外してから起動し、rootfs 上の中身を削除します（マウントポイントの `/workspaces` 自体は残します）。

   ```powershell
   wsl --terminate vivarium
   wsl --unmount C:\vivarium\workspace.vhdx
   wsl -d vivarium
   ```

   ```bash
   findmnt /workspaces || sudo find /workspaces -mindepth 1 -delete   # マウントされていないときだけ削除する
   ```

   その後、通常運用の 3.1 の手順（VHDX を接続してから起動）で使います。

この移行手順は要実機確認です。

## 7. トラブルシュート

| 症状 | 原因と対処 |
|---|---|
| `/workspaces` が無い | `/workspaces` を含まない古い版の rootfs を使っている。2.3 の手順で作成する |
| `/workspaces` に clone できない（権限エラー） | 所有者か権限が違う。2.3 の手順で `vivarium` の 0755 に直す |
| `/workspaces` の中身が見えなくなった | ラベル `vivarium-volume` のディスクを接続したまま起動し、そのディスクが `/workspaces` にマウントされた。`wsl --terminate vivarium` で停止し、`wsl --unmount <VHDX>` で外してから起動し直す。再発を防ぐには 2.5 を行う |
| DevContainer の起動が、マウント元が無い（`bind source path does not exist` など）というエラーで失敗する | ステート用ディレクトリを作っていない。2.4 の手順で作成する |
| コンテナで `/devcontainer-state` に書けない | ホスト側の `/workspaces/.devcontainer-state` の所有者か権限が違う。2.4 で確認し、`sudo chown vivarium:vivarium` と `chmod 0700` で直す |
| 更新後にリポジトリや設定が無い | unregister でデータが消えた。5 章の手順 5 で復元する |
| 環境変数のファイルに書いた値が設定されない | ログイン時に `/workspaces/.vivarium/env: line N is not NAME=value; skipped` と表示される場合は、N 行目を `名前=値` の形に直す（3.4）。表示されない場合は、ファイルの場所と名前を確認し、3.4 の手順 3 で起動し直す |
| 起動後に `docker` が動かない | `sudo systemctl start docker` を実行する |
## 8. 関連

- 通常運用（ワークスペース VHDX）の利用マニュアル: [user-guide.md](user-guide.md)
- 要件: [requirements.md](requirements.md)
- 決定記録: [decisions.md](decisions.md)
