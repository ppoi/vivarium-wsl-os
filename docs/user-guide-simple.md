# 利用マニュアル（簡易運用: ワークスペース VHDX を使わない構成）

Written for: vivarium の WSL ディストリビューションを、ワークスペース VHDX を作らずに導入し、DevContainer で開発する利用者。

> 状態: 簡易運用の手順は、実機で確認していない。確認が必要な箇所には「（要実機確認）」と付けている。通常運用の手順は [user-guide.md](user-guide.md) を参照する。

この文書は、Windows 上の WSL ディストリビューション `vivarium` を、`/workspaces` と `/devcontainer-state` をディストリビューション内の通常のディレクトリとして使う構成（簡易運用）で導入、利用、更新、保守する手順を扱います。ワークスペース VHDX の作成、フォーマット、マウントは行いません。

## 0. 前提と注意

- この文書は、既定の名前 `vivarium` を前提に書いています。別の名前を使う場合は、コマンドの `vivarium` を読み替えてください。
- コマンドは、特に指定がない限り Windows の PowerShell（`wsl` の操作）と、WSL 内のシェル（`sudo` などの操作）で実行します。
- 既定ユーザー `vivarium` は、次の権限を持ちます。どちらも root 相当の権限です。
  - `docker` グループに所属する。
  - `sudo` をパスワードなし（NOPASSWD）で実行できる。
- **`/workspaces` と `/devcontainer-state` は、ディストリビューションの仮想ディスク（例: `C:\vivarium\distro\ext4.vhdx`）の中に置かれます。** 別のボリュームではありません。
- **`wsl --unregister vivarium` を実行すると、`/workspaces` と `/devcontainer-state` もすべて消えます。** 更新の前には、必ず 4 章のバックアップを取ってください。
- コンテナ、イメージ、Docker のボリューム（`/var/lib/docker`）も、unregister で失われます。
- `/devcontainer-state` には、AWS CLI の SSO キャッシュや Claude Code の認証情報が保存されることがあります。これらはバックアップファイルにも含まれます。`gh auth login` の結果は保存されません。

## 1. 用語

| 用語 | 意味 |
|---|---|
| rootfs | 配布される `vivarium-wsl-<バージョン>-ubuntu-26.04-amd64.tar.gz`。OS と Docker 一式を含む。ワークスペースは含まない |
| ディストリビューション | `wsl --import` で作られた `vivarium`。rootfs から作られる |
| 専用フォルダ | ディストリビューションのファイル（`ext4.vhdx`）を置くフォルダ（例: `C:\vivarium\distro`） |
| バックアップフォルダ | `/workspaces` と `/devcontainer-state` の tar を置く Windows 側のフォルダ（例: `C:\vivarium\backup`）。専用フォルダの外に置く |

### 1.1 通常運用（ワークスペース VHDX）との違い

| 項目 | 通常運用 | 簡易運用 |
|---|---|---|
| ワークスペース VHDX の作成とフォーマット | 行う | 行わない |
| `/etc/fstab` の `LABEL=vivarium-volume` の行 | 追加する | 追加しない |
| `/workspaces` | rootfs に作成済みのマウントポイントに VHDX をマウントする | rootfs に作成済みの `/workspaces` をそのまま使う |
| `/devcontainer-state` の実体 | VHDX 上の `/workspaces/.devcontainer-state` をバインドマウント | rootfs に作成済みの `/devcontainer-state` をそのまま使う |
| 起動のたびの `wsl --mount` と `sudo systemctl start` | 行う | 行わない |
| 更新時の `/workspaces` と `/devcontainer-state` | VHDX に残る | 消える。バックアップと復元が必要 |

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

### 2.4 `/devcontainer-state` の確認

`/devcontainer-state` は rootfs に作成済みです（所有者 `vivarium`（UID/GID 1000）、権限 0700）。作り直す必要はありません。確認だけ行います。

```bash
stat -c '%U:%G %a' /devcontainer-state   # vivarium:vivarium 700 であること
```

違う場合は、次で直します。

```bash
sudo chown vivarium:vivarium /devcontainer-state
sudo chmod 0700 /devcontainer-state
```

### 2.5 `/etc/fstab` のバインド行を無効にする

rootfs の `/etc/fstab` には、通常運用のための次の行が入っています。

```text
/workspaces/.devcontainer-state /devcontainer-state none bind,nofail,noauto 0 0
```

`noauto` が付いているため、起動時には何もしません。そのままでも動きます。ただし、誤って `sudo systemctl start /devcontainer-state`（通常運用のマウント手順）や `sudo mount /devcontainer-state` を実行すると、`/devcontainer-state` の中身が隠れることがあります。簡易運用では使わないので、行をコメントにしておくことを勧めます。

```bash
sudo sed -i 's|^/workspaces/\.devcontainer-state /devcontainer-state |# &|' /etc/fstab
grep devcontainer-state /etc/fstab   # 行頭に # が付いていること
sudo systemctl daemon-reload
```

> 補足: vivarium の rootfs には、ワークスペースのマウントに関する systemd のユニットは、この fstab の行から作られるもの（`devcontainer\x2dstate.mount`）しかありません。`/workspaces` の行は fstab に追加しないので、起動時に失敗するマウントはありません。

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

`wsl --mount` と `sudo systemctl start`（通常運用のマウント手順）は不要です。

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

vivarium のログインシェルは、`/etc/profile.d/devcontainer-state.sh` で次の環境変数を設定します。簡易運用でも `/devcontainer-state` は存在するので、このディレクトリがそのままコンテナにバインドされます。

```bash
export DEVCONTAINER_STATE_SOURCE=/devcontainer-state
export DEVCONTAINER_STATE_TYPE=bind
```

VSCode がこの環境変数を読むかは、要実機確認です。読まない場合は、名前付きボリューム `devcontainer-state` が使われます。その場合、データは `/var/lib/docker` に置かれ、4 章のバックアップには含まれず、更新で消えます。

### 3.4 終了

```powershell
wsl --shutdown
```

アンマウントの操作は不要です。

## 4. バックアップ

`/workspaces` と `/devcontainer-state` を、Windows 側のバックアップフォルダに tar で保存します。保存先は専用フォルダ（`C:\vivarium\distro`）の外にしてください。

```bash
mkdir -p /mnt/c/vivarium/backup
sudo tar -C / --numeric-owner -czpf /mnt/c/vivarium/backup/vivarium-data-$(date +%Y%m%d).tar.gz workspaces devcontainer-state
ls -lh /mnt/c/vivarium/backup/
```

- `--numeric-owner` と `-p` で、所有者（1000:1000）と権限（`/devcontainer-state` の 0700）を保ちます。
- このファイルには `/devcontainer-state` の認証情報が含まれます。共有フォルダやクラウド同期のフォルダには置かないでください。
- リポジトリの変更は、こまめに push しておくのが最も確実です。

## 5. 更新

新しい版の rootfs に更新するときは、ディストリビューションを作り直します。**`/workspaces` と `/devcontainer-state` も消えるため、必ず先にバックアップを取ります。**

1. 未 push の変更が無いことを確認し、4 章の手順でバックアップを取ります。
2. 新しい版の tar.gz を用意し、2.1 の手順で SHA-256 を照合します。
3. Windows で、既存のディストリビューションを削除し、新しい rootfs をインポートします。

   ```powershell
   wsl --unregister vivarium
   wsl --import vivarium C:\vivarium\distro .\vivarium-wsl-<新しいバージョン>-ubuntu-26.04-amd64.tar.gz
   wsl -d vivarium
   ```

4. 2.5（fstab の行を無効にする）をもう一度行います。新しい rootfs では、fstab の行が元に戻っているためです。`/workspaces` は新しい rootfs にも作成済みなので、作り直す必要はありません（2.3 で確認します）。
5. バックアップを復元します（`<日付>` は手順 1 のファイル名に合わせます）。

   ```bash
   sudo tar -C / --numeric-owner -xzpf /mnt/c/vivarium/backup/vivarium-data-<日付>.tar.gz
   ls -ld /workspaces /devcontainer-state   # どちらも vivarium の所有、/devcontainer-state は 700 であること
   ```

6. `/workspaces` のリポジトリと、`/devcontainer-state` の内容が戻っていることを確認します。

## 6. 保守と注意

- `docker` グループと NOPASSWD の `sudo` は、どちらも root 相当の権限です。信頼できない人にディストリビューションを使わせないでください。
- 容量は、ディストリビューションの仮想ディスク（`ext4.vhdx`）を Docker のイメージやボリュームと共有します。削除したファイルの領域は、自動では Windows に返りません。回収の方法は WSL の版によって異なるため、この文書では扱いません（要実機確認）。
- `/workspaces` と `/devcontainer-state` は別ボリュームではありません。ディストリビューションの破損や、誤った `wsl --unregister` で一緒に失われます。定期的に 4 章のバックアップを取ってください。
- ワークスペースの内容（業務データ、認証情報）は rootfs に含まれません。バックアップファイルの保管と、その持ち出しに注意してください。

### 6.1 通常運用（ワークスペース VHDX）へ移る場合

1. 4 章の手順でバックアップを取ります。
2. 通常運用の手順（[user-guide.md](user-guide.md) の 2.3〜2.6）で VHDX を作成し（`mkfs.ext4 -L vivarium-volume -E root_owner=1000:1000`）、`sudo systemctl start /workspaces` でマウントします。その前に、2.5 でコメントにした fstab の行を元に戻し、`sudo systemctl daemon-reload` を実行します。
3. バックアップから `workspaces` の中身を VHDX 上の `/workspaces` に、`devcontainer-state` の中身を `/workspaces/.devcontainer-state` に展開し、`sudo systemctl start /devcontainer-state` を実行します。
4. マウントの下には、rootfs 上の `/workspaces` と `/devcontainer-state` の元の内容が隠れて残り、ディストリビューションの仮想ディスクの容量を使い続けます。VHDX 上の内容を確認した後、容量を空けたい場合は、`sudo systemctl stop /devcontainer-state` と `sudo systemctl stop /workspaces` でマウントを外してから、rootfs 上の両ディレクトリの中身を削除します（ディレクトリ自体はマウントポイントなので残します）。

この移行手順は要実機確認です。

## 7. トラブルシュート

| 症状 | 原因と対処 |
|---|---|
| `/workspaces` が無い | `/workspaces` を含まない古い版の rootfs を使っている。2.3 の手順で作成する |
| `/workspaces` に clone できない（権限エラー） | 所有者か権限が違う。2.3 の手順で `vivarium` の 0755 に直す |
| `/devcontainer-state` の中身が見えなくなった | `systemctl start /devcontainer-state` か `mount /devcontainer-state` でバインドされた。`sudo systemctl stop /devcontainer-state` で外し（`sudo mount` でマウントした場合は `sudo umount /devcontainer-state`）、2.5 で行を無効にする |
| コンテナで `/devcontainer-state` に書けない | ホスト側の所有者か権限が違う。2.4 で確認する |
| 更新後にリポジトリや設定が無い | unregister でデータが消えた。5 章の手順 5 で復元する |
| 起動後に `docker` が動かない | `sudo systemctl start docker` を実行する |

## 8. 関連

- 通常運用（ワークスペース VHDX）の利用マニュアル: [user-guide.md](user-guide.md)
- 要件: [requirements.md](requirements.md)
- 決定記録: [decisions.md](decisions.md)
