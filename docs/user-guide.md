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
- コンテナ、イメージ、ボリュームは、ディストリビューションの更新（unregister）で失われます。残すデータは `/workspaces` か `/devcontainer-state` に置いてください。
- `/devcontainer-state` には、AWS CLI の SSO キャッシュや Claude Code の認証情報が保存されることがあります。保存先は利用者の VHDX に限られ、イメージやリポジトリには含まれません。`gh auth login` の結果は保存されません。

## 1. 用語

| 用語 | 意味 |
|---|---|
| rootfs | 配布される `vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz`。OS と Docker 一式を含む。ワークスペースは含まない |
| ディストリビューション | `wsl --import` で作られた `vivarium`。rootfs から作られる |
| ワークスペース VHDX | 利用者のリポジトリと `/devcontainer-state` の実体を保存する仮想ディスク。rootfs とは別のファイル |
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

### 2.5 `/workspaces` のマウント設定

マウントポイント `/workspaces`（所有者 `vivarium`、権限 0755）は、rootfs に作成済みです。

`/etc/fstab` に、ラベル指定と `nofail` のマウント行を追加します（`nofail` は、VHDX が接続されていなくても起動を止めないためのものです）。

```bash
echo 'LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2' | sudo tee -a /etc/fstab
sudo systemctl daemon-reload     # 追加した行を systemd に読み込ませる
sudo systemctl start /workspaces
```

> 注意: マウントには `sudo mount` ではなく `sudo systemctl start` を使ってください。シェルで実行した `mount` は、そのシェルの mount namespace にだけマウントされ、Docker（systemd と同じ namespace で動く）からは見えません。DevContainer にワークスペースやステート用ディレクトリが渡らなくなります。`systemctl start` は systemd（PID 1）の側でマウントするため、シェルと Docker の両方から見えます。

マウントした後の所有者を確認します。

```bash
ls -ld /workspaces     # 所有者が vivarium であること
```

> 補足: `-E root_owner` を付けずにフォーマットした VHDX では、ルートが root の所有になります。その場合は、マウントした状態で一度だけ `sudo chown vivarium:vivarium /workspaces` を実行してください。所有者は VHDX に保存されるため、次回以降は不要です。

`/etc/fstab` には、ステート用ディレクトリの行（`/workspaces/.devcontainer-state` を `/devcontainer-state` にバインドする行）が既に含まれています。この行は `noauto` 付きで、起動時には自動でマウントされません。この行は変更しないでください。systemd はこの行から mount unit（`devcontainer\x2dstate.mount`）を作るため、`sudo systemctl start /devcontainer-state` でマウントできます。

### 2.6 ステート用ディレクトリの作成

`/devcontainer-state` の実体は、VHDX の中の `/workspaces/.devcontainer-state` です。初回だけ作成します。

```bash
mkdir -m 0700 /workspaces/.devcontainer-state
sudo systemctl start /devcontainer-state
stat -c '%U %a' /devcontainer-state   # vivarium 700 であること
sudo nsenter -t 1 -m findmnt /devcontainer-state   # Docker の側（PID 1）でもマウントされていること
```

## 3. 日常の利用

### 3.1 起動するたびに行うこと

WSL を再起動（`wsl --shutdown` や Windows の再起動）すると、VHDX の接続は外れます。作業を始めるたびに、次の順に行います。

```powershell
wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
wsl -d vivarium
```

```bash
sudo systemctl start /workspaces
sudo systemctl start /devcontainer-state
```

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

`DEVCONTAINER_STATE_SOURCE` と `DEVCONTAINER_STATE_TYPE` は、vivarium のログインシェルで設定されます。VSCode がこの値を読むかは、実機で確認が必要です。

## 4. 更新

新しい版の rootfs に更新するときは、ディストリビューションを作り直します。`/workspaces`（VHDX）と `/devcontainer-state` は残ります。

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

4. VHDX を接続し、WSL 内でマウントします（3.1 と同じ）。

   ```powershell
   wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
   wsl -d vivarium
   ```

   ```bash
   sudo systemctl start /workspaces
   sudo systemctl start /devcontainer-state
   ```

5. `/workspaces` のリポジトリと、`/devcontainer-state` の内容が残っていることを確認します。

## 5. 保守

### 5.1 停止とアンマウント

WSL 内の作業を終えたら、マウントを解除してから WSL を停止します。

```bash
sudo systemctl stop /devcontainer-state
sudo systemctl stop /workspaces
```

```powershell
wsl --shutdown
```

`wsl --shutdown` で、すべてのディストリビューションが停止し、VHDX の接続も外れます。VHDX を拡張する、または縮小しない空き領域を回収する場合は、この状態で行います。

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

接続し直して、WSL 内でファイルシステムを拡張します。

```powershell
wsl --mount C:\vivarium\workspace.vhdx --vhd --bare
```

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL     # vivarium-volume のデバイス名を確認する
sudo systemctl start /workspaces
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
- `/devcontainer-state` には認証情報が保存されることがあります（2 の冒頭を参照）。

## 7. トラブルシュート

| 症状 | 原因と対処 |
|---|---|
| `systemctl start /workspaces` で unit が見つからない（`not found`）と表示される | 2.5 の `/etc/fstab` への追加か、`sudo systemctl daemon-reload` を実行していない |
| `wsl --mount` が `E_INVALIDARG` で失敗する | `--vhd` を付けていない。`wsl --mount <VHDX> --vhd --bare` で実行する |
| `lsblk` に VHDX のディスクが表示されない | VHDX が接続されていない。3.1 の `wsl --mount` を実行する |
| `systemctl start /workspaces` がしばらく待った後に失敗する | ラベル `vivarium-volume` のディスクが見つからない。初回フォーマット（2.4）をしていない。または、ディスクを接続していない。`lsblk -o NAME,LABEL` で確認する |
| リポジトリを `/workspaces` に clone できない（権限エラー） | VHDX を `-E root_owner=1000:1000` なしでフォーマットしたため、ルートが root の所有になっている。マウントした状態で `sudo chown vivarium:vivarium /workspaces` を一度だけ実行する |
| `/devcontainer-state` が空、または内容が見えない | `sudo systemctl start /devcontainer-state` を実行していない。`/workspaces` が先にマウントされている必要がある |
| シェルでは見えるのに、Docker や DevContainer では `/workspaces` や `/devcontainer-state` が空に見える | `sudo mount` でマウントした（シェルの mount namespace にだけマウントされる）。`sudo umount /devcontainer-state` と `sudo umount /workspaces` で外してから、`sudo systemctl start /workspaces` と `sudo systemctl start /devcontainer-state` でマウントし直す。`sudo nsenter -t 1 -m findmnt /devcontainer-state` で、Docker の側でもマウントされていることを確認する |
| マウントしていないのに、Docker から `/devcontainer-state` に `claude` などのファイルが見える | マウントされていない間に、DevContainer が rootfs 上のマウントポイントに書き込んだ。マウントを外した状態で `sudo nsenter -t 1 -m ls -A /devcontainer-state` で確認し、不要なら削除する。ディストリビューションを作り直した場合は消える |
| 起動後に `docker` が動かない | `sudo systemctl start docker` を実行する |

## 8. 関連

- 要件: [requirements.md](requirements.md)
- リリースと受入: [release.md](release.md)
- 開発の流れ: [development-process.md](development-process.md)
- 決定記録: [decisions.md](decisions.md)
