# 利用マニュアル

Written for: vivarium の WSL ディストリビューションを導入し、DevContainer で開発する利用者。

> 状態: 手順は、受入時の実機確認（Issue #16 のコメント）を反映して記載。項目ごとの確認結果は [release.md](release.md) の受入記録に残す。

この文書は、Windows 上の WSL ディストリビューション `vivarium` の導入、利用、更新、保守を扱います。要件は [requirements.md](requirements.md) を参照してください。

## 0. 前提と注意

- この文書は、既定の名前 `vivarium` を前提に書いています。別の名前を使う場合は、コマンドの `vivarium` を読み替えてください。
- コマンドは、特に指定がない限り Windows の PowerShell（`wsl` の操作）と、WSL 内のシェル（`sudo` などの操作）で実行します。
- 既定ユーザー `vivarium` は、次の権限を持ちます。どちらも root 相当の権限です。
  - `docker` グループに所属する。
  - `sudo` をパスワードなし（NOPASSWD）で実行できる。
- コンテナ、イメージ、ボリュームは、ディストリビューションの更新（unregister）で失われます。残すデータは `/workspaces`（VHDX）に置いてください。
- ステート用ディレクトリ `/workspaces/.devcontainer-state`（DevContainer の中では `/devcontainer-state`）には、AWS CLI の SSO キャッシュや Claude Code の認証情報が保存されることがあります。保存先は利用者の VHDX に限られ、イメージやリポジトリには含まれません。`gh auth login` の結果は保存されません。
- 環境変数のファイル `/workspaces/.vivarium/env`（3.3、任意）に書いたトークンは、VHDX の中に暗号化されずに保存されます。

## 1. 用語

| 用語 | 意味 |
|---|---|
| rootfs | 配布される `vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz`。OS と Docker 一式を含む。ワークスペースは含まない |
| ディストリビューション | `wsl --import` で作られた `vivarium`。rootfs から作られる |
| ワークスペース VHDX | 利用者のリポジトリとステート用ディレクトリ（`/workspaces/.devcontainer-state`）を保存する仮想ディスク。rootfs とは別のファイル |
| 専用フォルダ | ディストリビューションのファイルを置くフォルダ（例: `C:\vivarium\distro`） |

VHDX は、専用フォルダの外に置いてください（例: `C:\vivarium\workspace.vhdx`）。ディストリビューションを unregister すると、専用フォルダの中のファイルは削除されます。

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
whoami          # vivarium と表示されること
sudo -n true && echo ok   # パスワードを求められずに ok と表示されること
```

### 2.3 ワークスペース VHDX の作成

VHDX は、Windows の `diskpart` で作ります。サイズ（`maximum`）の単位は MB です。既定値は 10GB（`maximum=10240`）です。

```powershell
diskpart
```

`diskpart` の対話画面で次を入力します。

```text
create vdisk file="C:\vivarium\workspace.vhdx" type=expandable maximum=10240
exit
```

VHDX は可変サイズ（`expandable`）で作られ、最初は実際の容量をほとんど使いません。最大サイズは、利用者が用途に合わせて決めてください。

### 2.4 VHDX の接続と初回のフォーマット

VHDX を WSL に接続します。`--vhd` を付けてください。付けないと `E_INVALIDARG` で失敗します。

```powershell
wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
```

WSL 内で、接続されたディスクのデバイス名を確認します。サイズが約 10GB（最大サイズ）のディスクを選びます。

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL
```

新しい VHDX は未フォーマットです。初回だけ、ext4 でフォーマットします。ラベルは `vivarium-volume` とします（`/etc/fstab` でラベル指定するため）。

> 注意: `mkfs.ext4` は、対象のディスクのデータをすべて消去します。デバイス名を必ず確認してから実行してください。フォーマット済みの VHDX に対して実行しないでください。

```bash
sudo mkfs.ext4 -L vivarium-volume -E root_owner=1000:1000 /dev/sdX   # /dev/sdX は lsblk で確認した名前に置き換える
```

`-E root_owner=1000:1000` は、ファイルシステムのルートの所有者を `vivarium`（UID/GID 1000）にします。マウントした後、そのまま `vivarium` がリポジトリを clone できます。

### 2.5 `/workspaces` のマウント

マウントポイント `/workspaces`（所有者 `vivarium`、権限 0755）と、`/etc/fstab` のマウント行（`LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2`）は、rootfs に入っています。`/etc/fstab` を編集する必要はありません。

WSL は、ディストリビューションの起動時に `/etc/fstab` を処理します。VHDX を接続した状態で起動すると、`/workspaces` が自動でマウントされます（`nofail` のため、VHDX が無くても起動は止まりません）。フォーマットした直後は、まだマウントされていないので、ディストリビューションを起動し直します。

```powershell
wsl --terminate vivarium
wsl -d vivarium
```

```bash
findmnt /workspaces    # SOURCE が VHDX のデバイス（例: /dev/sdd）であること
ls -ld /workspaces     # 所有者が vivarium であること
```

> 注意: 起動した後に、WSL 内で `sudo mount /workspaces` や `sudo systemctl start /workspaces` でマウントしないでください。シェルの `mount` は Docker（DevContainer）から見えません。`systemctl start` は、rootfs に udev が無いため、ディスクを待って失敗します。マウントされていないときは、ディストリビューションを停止し、VHDX を接続してから起動し直してください（7 章を参照）。

> 補足: `-E root_owner` を付けずにフォーマットした VHDX では、ルートが root の所有になります。その場合は、マウントした状態で一度だけ `sudo chown vivarium:vivarium /workspaces` を実行してください。所有者は VHDX に保存されるため、次回以降は不要です。

### 2.6 ステート用ディレクトリの作成

DevContainer のツールの設定とキャッシュは、VHDX の中の `/workspaces/.devcontainer-state` に保存します。DevContainer は、このディレクトリをコンテナ内の `/devcontainer-state` にマウントします（3.2）。VHDX ごとに、初回だけ作成します。

**必ず、`/workspaces` がマウントされていることを確かめてから作成してください。** マウントされていないときに作成すると、VHDX ではなく rootfs の上に作られます。

```bash
findmnt /workspaces                              # 何か表示されること（何も出なければ 2.5 に戻る）
mkdir -m 0700 /workspaces/.devcontainer-state
stat -c '%U %a' /workspaces/.devcontainer-state  # vivarium 700 であること
```

## 3. 日常の利用

### 3.1 起動するたびに行うこと

WSL を再起動（`wsl --shutdown` や Windows の再起動）すると、VHDX の接続は外れます。作業を始めるたびに、**VHDX を接続してから**ディストリビューションを起動します。

```powershell
wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
wsl -d vivarium
```

`/workspaces` は自動でマウントされます。WSL 内でマウントの操作は要りません。

> 注意: VSCode の WSL の画面や、ターミナルのプロファイルを開くと、ディストリビューションが起動します。VHDX を接続する前に起動してしまった場合は、7 章の「`/workspaces` が空」の手順で起動し直してください。

### 3.2 リポジトリの clone と DevContainer の起動

1. WSL 内の `/workspaces` 配下にリポジトリを clone します。

   ```bash
   cd /workspaces
   git clone https://github.com/<owner>/<repo>.git
   ```

2. VSCode で WSL に接続し、clone したフォルダを開きます。
3. コマンドパレットで「Dev Containers: Reopen in Container」を実行します。

リポジトリで管理する `devcontainer.json` には、ステート用ディレクトリのマウントを次のように書きます。環境変数が無い Docker ホストでは、名前付きボリューム `devcontainer-state` が使われます。

```jsonc
"mounts": [
  "source=${localEnv:DEVCONTAINER_STATE_SOURCE:devcontainer-state},target=/devcontainer-state,type=${localEnv:DEVCONTAINER_STATE_TYPE:volume}"
]
```

`DEVCONTAINER_STATE_SOURCE`（`/workspaces/.devcontainer-state`）と `DEVCONTAINER_STATE_TYPE`（`bind`）は、vivarium のログインシェルで設定されます。VSCode がこの値を読むかは、実機で確認が必要です。VHDX がマウントされていない、またはステート用ディレクトリが無い場合、マウント元が無いため DevContainer の起動はエラーで止まります（7 章を参照）。

### 3.3 環境変数の設定（トークンなど）

GitHub のトークンなど、自分で決めた環境変数を `/workspaces/.vivarium/env` に書いておくと、ログインシェルの起動時に読み込まれます。ファイルは VHDX の中にあるため、ディストリビューションを更新しても残ります。ファイルが無ければ、何も起きません。

> 注意: トークンは暗号化されずに保存されます。権限と有効期限を必要最小限にしたトークンを使ってください。ステート用ディレクトリ（`/workspaces/.devcontainer-state`）やリポジトリの中には置かないでください。ステート用ディレクトリは、マウントしたすべての DevContainer から読めます。

1. 初回だけ、ファイルを作成します。2.6 と同じく、`/workspaces` がマウントされていることを確かめてから行います。

   ```bash
   findmnt /workspaces                      # 何か表示されること（何も出なければ 2.5 に戻る）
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

## 4. 更新

新しい版の rootfs に更新するときは、ディストリビューションを作り直します。`/workspaces`（VHDX）と、その中の `/workspaces/.devcontainer-state` と `/workspaces/.vivarium/env` は残ります。

> 注意: `/var/lib/docker` のイメージとボリュームは、unregister で失われます。必要なデータは `/workspaces` に置いてください。

1. 新しい版の tar.gz を用意し、2.1 の手順で SHA-256 を照合します。
2. Windows で、既存のディストリビューションを削除します。

   ```powershell
   wsl --unregister vivarium
   ```

3. 新しい rootfs をインポートします。

   ```powershell
   wsl --import vivarium C:\vivarium\distro .\vivarium-wsl-<新しいバージョン>-ubuntu-26.04-amd64.tar.gz
   ```

4. VHDX を接続してから起動します（3.1 と同じ）。

   ```powershell
   wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
   wsl -d vivarium
   ```

5. `/workspaces` のリポジトリと、`/workspaces/.devcontainer-state` の内容が残っていることを確認します。

### 4.1 ステート用ディレクトリを `/devcontainer-state` にマウントしていた版からの更新

以前の版（0.1.0 など）では、`/workspaces/.devcontainer-state` を WSL 内の `/devcontainer-state` にバインドマウントしていました。今の版では、DevContainer が `/workspaces/.devcontainer-state` を直接マウントします。

- データは以前から `/workspaces/.devcontainer-state`（VHDX）にあるため、移す必要はありません。
- 新しい rootfs では、環境変数 `DEVCONTAINER_STATE_SOURCE` が `/workspaces/.devcontainer-state` になります。`devcontainer.json` は変更不要です。
- 以前の版で `/etc/fstab` に追加した `/workspaces` の行は、新しい rootfs に最初から入っています。追加し直す必要はありません。
- 更新の後、VSCode を再起動してから DevContainer をリビルドしてください（VSCode が新しい環境変数を読むため）。

## 5. 保守

### 5.1 停止とアンマウント

WSL 内の作業を終えたら、ディストリビューションを停止してから、VHDX の接続を外します。

```powershell
wsl --terminate vivarium
wsl --unmount C:\vivarium\workspace.vhdx
```

`wsl --shutdown` でも、すべてのディストリビューションが停止し、VHDX の接続が外れます。VHDX を拡張する、または空き領域を回収する場合は、この状態で行います。

### 5.2 最大サイズの拡張

Windows 側で VHDX の最大サイズを拡張します（`maximum` は MB 単位です。例は 20GB）。

```powershell
diskpart
```

```text
select vdisk file="C:\vivarium\workspace.vhdx"
expand vdisk maximum=20480
exit
```

接続してから起動し、WSL 内でファイルシステムを拡張します（ext4 は、マウントしたまま拡張できます）。

```powershell
wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
wsl -d vivarium
```

```bash
findmnt -no SOURCE /workspaces      # VHDX のデバイス名（例: /dev/sdd）を確認する
sudo resize2fs /dev/sdX             # /dev/sdX は確認した名前に置き換える
df -h /workspaces                   # サイズが増えていること
```

> 注意: 最大サイズの縮小は、この手順の対象外です。

### 5.3 空き領域の回収（任意）

VHDX は、削除したファイルの領域を自動では返しません。必要なときだけ、次の手順で回収します。

1. WSL 内で、未使用の領域を解放します。

   ```bash
   sudo fstrim -v /workspaces
   ```

2. 5.1 の手順で、マウントを解除して WSL を停止します。
3. Windows で VHDX を圧縮します。

   ```powershell
   diskpart
   ```

   ```text
   select vdisk file="C:\vivarium\workspace.vhdx"
   compact vdisk
   exit
   ```

## 6. 注意

- `docker` グループと NOPASSWD の `sudo` は、どちらも root 相当の権限です。信頼できない人にディストリビューションを使わせないでください。
- ワークスペースの内容（業務データ、認証情報）は、rootfs に含まれません。VHDX の保管と、その持ち出しに注意してください。
- `/workspaces/.devcontainer-state` には認証情報が保存されることがあります（0 章を参照）。`/workspaces/.vivarium/env` に書いたトークンも同じです。VHDX を人に渡す前に削除してください。

## 7. トラブルシュート

| 症状 | 原因と対処 |
|---|---|
| `/workspaces` が空、または `findmnt /workspaces` で何も表示されない | VHDX を接続する前にディストリビューションを起動した。`wsl --terminate vivarium` で停止し、`wsl --mount C:\vivarium\workspace.vhdx --vhd --bare` で接続してから、`wsl -d vivarium` で起動し直す |
| `wsl --mount` が `E_INVALIDARG` で失敗する | `--vhd` を付けていない。`wsl --mount <VHDX> --vhd --bare` で実行する |
| `lsblk` に VHDX のディスクが表示されない | VHDX が接続されていない。3.1 の `wsl --mount` を実行する |
| VHDX を接続して起動し直しても `/workspaces` がマウントされない | ラベル `vivarium-volume` のディスクが無い。初回フォーマット（2.4）をしていないか、ラベルが違う。`sudo e2label /dev/sdX` で確認する（`lsblk` の LABEL 列は、udev が無いため空になる） |
| リポジトリを `/workspaces` に clone できない（権限エラー） | VHDX を `-E root_owner=1000:1000` なしでフォーマットしたため、ルートが root の所有になっている。マウントした状態で `sudo chown vivarium:vivarium /workspaces` を一度だけ実行する |
| DevContainer の起動が、マウント元が無い（`bind source path does not exist` など）というエラーで失敗する | `/workspaces` がマウントされていない（1 行目の対処）。または、ステート用ディレクトリを作っていない（2.6） |
| マウントしていない状態で `ls -A /workspaces` に `.devcontainer-state` などが見える | マウントしていないときに作成したため、rootfs の上にできた。マウントしていないことを `findmnt /workspaces` で確かめてから、`rmdir /workspaces/.devcontainer-state` などで削除する（中身があれば、VHDX をマウントしてから VHDX 側へ移す） |
| 環境変数のファイルに書いた値が設定されない | `findmnt /workspaces` で何も表示されない場合は、VHDX が接続されていない（1 行目の対処）。ログイン時に `/workspaces/.vivarium/env: line N is not NAME=value; skipped` と表示される場合は、N 行目を `名前=値` の形に直す（3.3）。表示されない場合は、ファイルの場所と名前を確認し、3.3 の手順 3 で起動し直す |
| 起動後に `docker` が動かない | `sudo systemctl start docker` を実行する |

## 8. 関連

- 要件: [requirements.md](requirements.md)
- リリースと受入: [release.md](release.md)
- 開発の流れ: [development-process.md](development-process.md)
- 決定記録: [decisions.md](decisions.md)
