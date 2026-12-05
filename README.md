# TWRP デバイスツリー / Samsung Galaxy A21 SC-42A (a10eu)

NTT docomo **Galaxy A21 SC-42A**（コードネーム `a10eu` / `a10eudcm`、Exynos 7884B）用の
非公式 TWRP デバイスツリーと、GitHub Actions によるビルド構成です。

リポジトリ: **https://github.com/hikaproj/galaxy-a21-sc-42a-twrp**

純正ファームウェア **SC42AOMU1BVH1**（Android 11 / 2022-09-01）の `boot.img` と
`recovery.img` を実際に解析して、ヘッダー・オフセット・パーティション・
タッチパネル（Himax HX83102）の扱いを合わせています。

---

## 1. 対応状況

| 項目 | 状態 | 備考 |
|---|---|---|
| 画面表示 | ○ | 720x1560 / `ABGR_8888` / 輝度 `/sys/class/backlight/panel/brightness` |
| タッチ | ○（カーネルパッチ必須） | Himax HX83102。純正カーネルは `bootmode=2` で probe を止めるため、ビルド時に 2 バイト書き換え（後述） |
| ADB（root） | ○ | `service.adb.root=1` / configfs ガジェット |
| MTP | ○（条件付き） | `/data` が暗号化されたままだと内部ストレージは見えない（microSD は見える）。Format Data 後は内部ストレージも見える |
| 内部ストレージ | ○（Format Data 後） | 純正 userdata は f2fs + `fileencryption=ice`（FBE）。Samsung の Keymaster は TWRP から使えないため復号は不可 |
| microSD / USB OTG | ○ | `/external_sd` `/usb_otg` |
| ダイナミックパーティション | ○ | `super`（group `group_basic`: system / vendor / product / odm）を dm-linear でマップ |
| バックアップ / リストア | ○ | boot / recovery / dtbo / vbmeta / EFS / super / 論理パーティションの image |
| ZIP（.zip）インストール | ○ | TWRP 標準 |
| fastbootd | ○ | `fastboot flash system` で GSI を入れられる（純正リカバリーは token 無しで不可） |
| `/data` の復号（FBE） | ✕ | 仕様上不可。Format Data で平文運用にする |
| A/B | − | 本機は非 A/B（single slot） |

> **注意**: ブートローダーをアンロックすると **Knox ワランティビットが 0x1** になり、
> Samsung Pay / おサイフケータイ系の一部、Secure Folder などは使えなくなります。
> 自己責任でどうぞ。

---

## 2. 純正イメージから分かったこと（実測値）

`tools/extract_stock.py` で何度でも再確認できます。

```
$ python3 tools/extract_stock.py recovery.img
```

| 項目 | boot.img | recovery.img |
|---|---|---|
| ファイルサイズ | 61,865,984 (59 MB) | 71,303,168 (68 MB) |
| マジック / ヘッダー | `ANDROID!` / **v2** | `ANDROID!` / **v2** |
| page_size | 2048 | 2048 |
| kernel | 21,225,484 B @ `0x10008000` | 同左（同一カーネル） |
| ramdisk | 779,720 B @ `0x11000000` | 14,865,297 B @ `0x11000000` |
| tags_addr | `0x10000100` | `0x10000100` |
| dtb | 100,992 B @ `0x10000000`（dt_table, 1 entry） | 同左 |
| recovery_dtbo | − | 167,900 B（dt_table, 2 entries / board rev 00, 01） |
| board name | `SRPTF08B001KU` | `SRPTF08B001RU` |
| os_version / patch | 11.0.0 / 2022-09 | 11.0.0 / 2022-09 |
| cmdline | 空 | 空 |
| 終端 | `SEANDROIDENFORCE` + SignerVer02 + vbmeta + AVBf | 同左 |

カーネル:

```
Linux version 4.14.113-24971531 (dpi@SWDK3807)
  clang 9.0.3 (Android 5484270 / r353983c)
  #1 SMP PREEMPT Tue Aug 23 17:31:33 KST 2022
```

`prop.default` から（純正 recovery の ramdisk）:

| プロパティ | 値 |
|---|---|
| `ro.hardware`（init.recovery.*.rc の import 名から） | `exynos7884B` |
| `ro.build.fingerprint` | `samsung/SC-42A/SC-42A:11/RP1A.200720.012/SC42AOMU1BVH1:user/release-keys` |
| `ro.product.device` / `ro.product.name` | `SC-42A` / `SC-42A` |
| `ro.product.system.name`（＝ビルドフレーバー） | `a10eudcm` |
| `ro.product.system.device` / `ro.product.vendor.device` | `a10eu` |
| `ro.board.platform` / `ro.hardware.chipname` | `universal7884B` / `exynos7884B` |
| `ro.build.version.sdk` / `release` | 30 / 11 |
| `ro.boot.dynamic_partitions` | `true` |
| `ro.product.first_api_level` | 29 |
| `ro.config.knox` / `ro.config.tima` | `v30` / `1` |
| `ro.sf.lcd_density` | 320 |

`dtbo`（recovery_dtbo）のオーバーレイ:

* `samsung,A10EU JPN DCM 00` / `samsung,A10EU JPN DCM 01`（基板リビジョン違いの 2 つ）
* `samsung,EXYNOS7884B`
* `decon_board_hx83102d` — **LCD パネル／タッチは Himax HX83102D（TDDI）**
* バックライト IC `lm36274`、PMIC/充電 `s2mu106`、モデム `ws327ap`

純正 `recovery.fstab` の主な内容（`/dev/block/by-name/...`）:

```
system/vendor/product/odm  ext4  logical,avb,first_stage_mount     ← super 内の論理パーティション
userdata  /data     f2fs  … userquota,reserve_root=32768,length=-20480
metadata  ext4      cache ext4      sec_efs ext4     carrier ext4
boot emmc   recovery emmc   dtbo emmc   vbmeta_samsung emmc
keydata ext4   keyrefuge ext4   prism ext4   optics ext4
vbmeta_system emmc   vendor_boot emmc
```
```

> `super` は約 6.2 GB（`BOARD_SUPER_PARTITION_SIZE` = 6,224,347,136、group `group_basic`
> = 6,220,152,832）。これは端末の LP メタデータ由来の値で、**リカバリーのビルド自体では
> 使われません**（実行時に TWRP が `/dev/block/by-name/super` から読みます）。

---

## 3. タッチが効くようにするためのカーネルパッチ（重要）

純正カーネルには Himax HX83102 の TDDI ドライバーが入っていますが、
起動パラメーター `bootmode` を見て次のように **リカバリーモードでは probe を中止** します。

```
himax: Do not load driver due to : device entered recovery mode 2
```

Samsung のブートローダーはリカバリー起動時に `bootmode=2` をカーネルへ渡し、
boot image ヘッダーの `cmdline` はその値で上書きされます。TWRP 側からは消せないため、
**純正カーネル内のパラメーター名の文字列だけ**を書き換えて、カーネルが
`bootmode` を解釈しないようにします（`bootmode` → `bootmodX`、計 2 バイト）。

```
0x1081286: "bootmode=\0"  →  "bootmodX=\0"
0x1083930: "bootmode\0"   →  "bootmodX\0"
```

* 実行するスクリプト: `tools/patch_kernel_bootmode.py`
* `build.sh` と GitHub Actions はビルド前に自動実行します（冪等）。
* 位置は **SC42AOMU1BVH1 の純正リカバリーカーネル専用**です。別ビルドのカーネルでは
  `--search` で文字列から探しますが、必ず `--dry-run` で確認してください。
* コードやデータは触らないので、通常起動側（boot パーティション）には影響しません。
  純正 boot.img はそのまま残しておけば、いつでも戻せます。

---

## 4. ファイル構成

```
android_device_samsung_a10eu/
├── Android.mk / AndroidProducts.mk / twrp_a10eu.mk / device.mk
├── BoardConfig.mk                  # オフセット・パーティション・TWRP フラグ
├── system.prop
├── vendorsetup.sh                  # ccache
├── build.sh                        # ローカル / CI 用ビルド＆パッケージ
├── prebuilt/
│   ├── Image                       # 純正 recovery.img のカーネル (21,225,484 B)
│   ├── dtb.img                     # 純正 dtb (dt_table, 100,992 B)
│   └── dtbo.img                    # 純正 recovery_dtbo (dt_table, 167,900 B)
├── recovery/root/
│   ├── init.recovery.exynos7884B.rc    # UDC 名 / by-name リンク / adb
│   ├── init.recovery.usb.rc            # configfs ガジェット (MTP+ADB)
│   ├── init.recovery.samsung.rc        # /efs, /sec_efs
│   └── system/etc/
│       ├── recovery.fstab              # パーティション定義
│       └── twrp.flags                  # 表示名 / logical / バックアップ対象
├── tools/
│   ├── patch_kernel_bootmode.py        # タッチ有効化パッチ
│   ├── extract_stock.py                # 純正イメージ解析・prebuilt 再生成
│   └── verify_boot_image.py            # 生成物の構造チェック
├── .github/workflows/build-twrp.yml    # GitHub Actions（リポジトリには未追加: 5.1 参照）
└── docs/ANALYSIS.md                    # 解析メモ（詳細）
```

`prebuilt/Image` の sha256:
`306e47010e030484315c0a2f349e595633ea08f9789adffc620378ff94b31eb7`

---

## 5. GitHub Actions でビルドする

### 5.1 リポジトリとワークフローの追加

このツリーは **https://github.com/hikaproj/galaxy-a21-sc-42a-twrp** に置いてあります
（リポジトリのルート = このディレクトリ）。

```bash
# リポジトリを clone する場合
git clone https://github.com/hikaproj/galaxy-a21-sc-42a-twrp.git
```

ローカルで変更して push する場合は、そのままこのディレクトリで git を操作します。

```bash
git add -A
git commit -m "..."
git push origin main
```

#### ワークフローファイル（初回だけ手動）

このリポジトリには **`.github/workflows/build-twrp.yml` がまだ入っていません**。
GitHub App に `workflows` 権限が無いため、`.github/workflows/` を含む push が
`refusing to allow a GitHub App to create or update workflow` で拒否されるためです。
次のどちらかで追加してください。

**A. GitHub の Web UI から追加（権限不要・おすすめ）**

1. リポジトリで **Add file → Create new file**
2. ファイル名に `.github/workflows/build-twrp.yml` を入力
3. 同梱の `build-twrp.yml`（配布 zip 内の `.github/workflows/build-twrp.yml`）
   の中身をそのまま貼り付けて **Commit changes**

**B. 権限を付与して push**

1. https://github.com/apps/pickle/installations/new で対象リポジトリに
   `Workflows` 権限を付ける（または Personal Access Token を使う）
2. `mkdir -p .github/workflows && cp /path/to/build-twrp.yml .github/workflows/`
3. `git add .github && git commit -m "add build workflow" && git push`

ワークフローが入ると、以降は push / 手動実行 / `v*` タグでビルドが動きます。

### 5.2 実行

* **自動**: `main` へ push / PR
* **手動**: Actions → `build-twrp` → Run workflow（`twrp_branch` は `twrp-12.1` か `twrp-11`）
* **リリース**: `git tag v1.0 && git push origin v1.0` で Release に img / tar / zip が付きます

ビルド内容:

1. `ubuntu-22.04` ランナーで不要ファイルを消してディスク確保・スワップ 8GB 追加
2. `minimal-manifest-twrp/platform_manifest_twrp_aosp` の指定ブランチを `repo init --depth=1` / `repo sync -c`
3. このリポジトリを `device/samsung/a10eu` に配置
4. `tools/patch_kernel_bootmode.py` でカーネルをパッチ
5. `lunch twrp_a10eu-eng && mka recoveryimage -j$(nproc)`
6. `recovery.img` に `SEANDROIDENFORCE` を追記し、`tools/verify_boot_image.py` で検証
7. `recovery.img` / `twrp-<ver>-a10eu-<date>-odin.tar` / `.tar.md5` / `.zip` を
   Artifact（30 日保存）へ。`v*` タグなら Release にも添付

所要時間の目安: 初回 60〜90 分（フル sync）、ccache が効けば 30〜40 分。
`repo sync` が遅い場合は ccache キャッシュだけでは短縮できないので、
必要なら `.repo` をキャッシュする step を足してください。

> **ブランチについて**: `twrp-12.1`（AOSP 12.1）を既定にしています。純正カーネルは
> prebuilt のまま使うので、AOSP のバージョンは端末の Android 11 と一致している必要は
> ありません。`twrp-11` も選べます（TWRP 11 系の見た目・挙動が好みならこちら）。
> `ubuntu-20.04` ランナーは廃止済みなので 22.04 を使っています。

### 5.3 ローカルでビルドする

```bash
mkdir twrp && cd twrp
repo init --depth=1 -u https://github.com/minimal-manifest-twrp/platform_manifest_twrp_aosp.git -b twrp-12.1
repo sync -c -j$(nproc --all) --force-sync --no-clone-bundle --no-tags

git clone https://github.com/hikaproj/galaxy-a21-sc-42a-twrp.git device/samsung/a10eu

export ALLOW_MISSING_DEPENDENCIES=true
source build/envsetup.sh
lunch twrp_a10eu-eng
mka recoveryimage -j$(nproc --all)

# パッチ → マーカー追記 → 検証 → tar/zip まで一括
./device/samsung/a10eu/build.sh
#  => dist/recovery.img, dist/twrp-*-odin.tar, dist/twrp-*-odin.tar.md5, dist/*.zip
```

`build.sh` はカレントが AOSP ルート（`build/envsetup.sh` がある場所）であることを前提に、
自分が `device/samsung/a10eu` にあると判断して動きます。

---

## 6. 書き込み（フラッシュ）

### 6.1 前提

* ブートローダーアンロック済み（`ro.boot.verifiedbootstate=orange`）
* **純正 `vbmeta` / `vbmeta_samsung` は書き換えない**。Samsung 署名が無い vbmeta は
  ブートローダーに拒否されます（`HASH_MISMATCH` / `No sign info`）。
* 初回は必ず **boot / recovery / dtbo / efs / super のバックアップ** を取ってから。

### 6.2 Odin（Download モード）

1. 端末を電源オフ → **Vol Down + Vol Up を押しながら USB 接続**で Download モード
2. Odin の **AP** に `twrp-<ver>-a10eu-<date>-odin.tar`（または `.tar.md5`）をセット
3. **Options の「Auto Reboot」を外す**（F.Reset Time のみ残す）
4. Start → `RECOVERY` へ書き込み
5. 終わったらケーブルを抜き、**Vol Up + Power を押したまま**リカバリー起動

> 書き込み直後に普通に起動すると、初回起動処理でリカバリーが上書きされる可能性があります。
> 必ず TWRP を一度起動してください（起動できれば以後も残ります）。

### 6.3 fastboot（使える場合）

```bash
fastboot devices                     # 端末が見えること
fastboot flash recovery recovery.img
fastboot reboot recovery             # または Vol Up + Power
```

`fastboot getvar is-userspace` が `no` を返す環境（ブートローダーの fastboot）なら
この方法が使えます。TWRP 起動後は TWRP 内蔵の fastbootd が使えるので、
GSI などを入れる場合はそちらを使います。

```bash
# TWRP のメニュー: Reboot → Fastboot
fastboot devices
fastboot flash system system.img     # super 内の system を書き換え
fastboot -w                          # 必要なら data 初期化
```

### 6.4 既に root 化済み / TWRP がある場合

```bash
adb push recovery.img /sdcard/
adb shell su -c 'dd if=/sdcard/recovery.img of=/dev/block/by-name/recovery bs=4096'
```

### 6.5 元に戻す

純正の `recovery.img`（AP に含まれるもの）を同じ手順で書き戻すか、
TWRP の Restore からバックアップを戻します。boot は触っていないので、
純正 boot.img があれば Odin で戻せます。

---

## 7. 初回起動後にやること

1. **Format Data**（暗号化を解除して内部ストレージを使えるようにする）
   * Wipe → Format Data → `yes`
   * これで `/data` は平文 f2fs になり、MTP でも内部ストレージが見えます
2. 必要なら **Wipe → Advanced Wipe** で cache / metadata を初期化
3. バックアップ（Boot / Recovery / EFS / Super）を microSD か USB OTG へ

---

## 8. トラブルシューティング

| 症状 | 確認すること |
|---|---|
| 画面は出るがタッチが効かない | ビルドログに `bootmode パラメーター: 2 箇所` が出ているか。`prebuilt/Image` が SC42AOMU1BVH1 のものか（sha256 照合）。別ファームなら `--search` で再検出 |
| 画面が下にずれる / 上下に黒帯 | `BoardConfig.mk` の `TW_Y_OFFSET` / `TW_H_OFFSET` を調整（既定 60 / -60） |
| 明るさがおかしい | `TW_MAX_BRIGHTNESS`（既定 255）を実機の `/sys/class/backlight/panel/max_brightness` に合わせる |
| `adb devices` に出ない | TWRP で `getprop sys.usb.controller` が `13600000.dwc3` か、`ls /config/usb_gadget/g1` に `functions/ffs.adb` があるか |
| MTP で内部ストレージが出ない | `/data` が暗号化されたまま。Format Data する（microSD は暗号化と無関係に出る） |
| super / system が見えない | `ls -l /dev/block/by-name/super` が存在するか（`init.recovery.exynos7884B.rc` の symlink）。`dmesg | grep -i dm` も確認 |
| ビルドが `Missing dependencies` で止まる | `export ALLOW_MISSING_DEPENDENCIES=true`（build.sh では設定済み） |
| ビルドがメモリ不足で落ちる | `JOBS=4 ./build.sh` のように並列度を下げる。CI はスワップ 8GB 追加済み |

---

## 9. 中身の根拠と制限

* オフセット・ヘッダー・パーティションは **純正 SC42AOMU1BVH1 の boot/recovery.img から実測**。
  再現: `python3 tools/extract_stock.py recovery.img --out extracted/recovery --ramdisk`
* TWRP のビルドフラグは TeamWin の `android_device_samsung_a10` / a20e (Exynos 7884)
  の構成を参照し、本機の実測値に合わせています。
* `BOARD_SUPER_PARTITION_*` の数値は純正 LP メタデータ由来（未検証の参考値）。
  リカバリーのビルド・起動には使いません。
* `/data` の復号（FBE / metadata encryption）は **非対応**です。Samsung の
  Keymaster/Gatekeeper を TWRP から叩く必要があり、現状の TWRP では実現できません。
* 純正カーネル（GPL-2.0）は Samsung Open Source で公開されています。
  `prebuilt/` の 3 ファイルは純正ファームウェアからの抽出物そのままです。

---

## 10. クレジット

* [TeamWin](https://github.com/TeamWin) — TWRP
* [minimal-manifest-twrp](https://github.com/minimal-manifest-twrp) — ビルド用マニフェスト
* `android_device_samsung_a10` / `a20e`（Exynos 7884 系）の各メンテナ — 参考値
* [topjohnwu/Magisk](https://github.com/topjohnwu/Magisk) — `magiskboot`（比較用）
