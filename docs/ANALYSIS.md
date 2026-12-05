# 解析メモ — Samsung Galaxy A21 SC-42A (a10eu) の純正 boot / recovery

対象: `SC42AOMU1BVH1`（Android 11, 2022-09-01）。
`python3 tools/extract_stock.py <image> --ramdisk` で同じ内容を再確認できます。

---

## 1. boot image ヘッダー（両方とも header v2 / page 2048）

### boot.img（61,865,984 bytes = 59 MB）

```
magic           ANDROID!
kernel_size     21,225,484      kernel_addr  0x10008000  (+0x00008000 from base)
ramdisk_size    779,720         ramdisk_addr 0x11000000  (+0x01000000)
second_size     0               second_addr  0x00000000
tags_addr       0x10000100      (+0x00000100)
page_size       2048            header_version 2
os_version      11.0.0          patch_level  2022-09
name            "SRPTF08B001KU"
cmdline         （空）          extra_cmdline （空）
recovery_dtbo   −               dtb 100,992 @ 0x10000000（board名 K = kernel）
```

ramdisk は最小構成（Android 11 の「boot に init だけ」型）:

```
/init (1,739,768 B)  /fstab.exynos7884B (2,316 B)  /dpolicy (7,257 B)
/debug_ramdisk /dev /mnt /proc /sys
```

`fstab.exynos7884B` の要点:

```
system/vendor/product/odm : logical, first_stage_mount, avb
by-name パスは /dev/block/platform/13500000.dwmmc0/by-name/...
userdata : f2fs, fileencryption=ice, quota, reservedsize=128M, checkpoint=fs
metadata : ext4 formattable ／ cache : ext4
VOLD     : 13550000.dwmmc2 (microSD) / 13600000.dwc3 (USB)
```

→ **FBE（`fileencryption=ice` = メタデータ暗号化 + ファイル単位暗号化）**、非 A/B、
`super` による論理パーティション。TWRP 側で復号はできない（Samsung Keymaster 依存）。

### recovery.img（71,303,168 bytes = 68 MB）

```
kernel          21,225,484  @ 0x10008000   ← boot と同一
ramdisk         14,865,297  @ 0x11000000
recovery_dtbo   167,900     @ 36,096,000   (dt_table, 2 entries)
dtb             100,992     @ 36,263,936   (dt_table, 1 entry)
name            "SRPTF08B001RU"
```

`dtb` 以降の実体は `SEANDROIDENFORCE` + `SignerVer02` + 証明書 + `AVB0` vbmeta で、
パーティションサイズ（68 MB）までゼロ詰め、末尾に `AVBf` フッター。

> 参考: 純正イメージは `dtb` の後ろに Samsung の署名ブロックと vbmeta を持ちますが、
> TWRP のビルドでは vbmeta を持たず、末尾に 16 バイトの `SEANDROIDENFORCE` を
> 追記するだけにしています（アンロック済み＝orange なら これで起動できます）。
> 純正 `vbmeta` パーティションは Samsung 署名のまま残すのが安全です。

---

## 2. カーネル

```
Linux version 4.14.113-24971531 (dpi@SWDK3807)
(Android (5484270 based on r353983c) clang version 9.0.3 …)
#1 SMP PREEMPT Tue Aug 23 17:31:33 KST 2022
```

* arm64 Image（オフセット `0x38` に `ARM\x64` マジック）
* 組み込みドライバーに Himax TDDI（`HX83102A/B/D`, `Dhx83102`）
  * 文字列: `%s : Do not load driver due to : device entered recovery mode %d`
  * `bootmode` パラメーター名の実体: `0x1081286`（`bootmode=\0`）と `0x1083930`（`bootmode\0`）
* configfs ガジェット（`configfs-gadget`, `functionfs`）と旧 `android_usb` の両方が文字列として存在
  → リカバリー側は configfs + functionfs を使う（TWRP の MTP は `/dev/usb-ffs/mtp`）

---

## 3. recovery ramdisk（Android 11 純正リカバリー）

430 エントリ。主なもの:

| パス | 内容 |
|---|---|
| `/prop.default` | 12,322 B。下記のプロパティ |
| `/init.recovery.exynos7884B.rc` | → `ro.hardware=exynos7884B` の根拠 |
| `/init.recovery.samsung.rc` | `/efs` を消して `/efs`, `/sec_efs` を作る |
| `/system/etc/init/hw/init.rc` | `import /init.recovery.${ro.hardware}.rc` と `init.recovery.samsung.rc` |
| `/system/etc/recovery.fstab` | 下記 |
| `/system/etc/ueventd.rc` | firmware dirs, `/dev/mtp_usb`, `/dev/input/*` など |
| `/system/bin/{init,recovery,adbd,fastbootd,minadbd,...}` | AOSP 11 のリカバリー |
| `/sepolicy`（1,055,943 B）, `/dpolicy` | SELinux / DEFEX |
| `/system/lib64/hw/android.hardware.fastboot@1.0-impl-mock.exynos7884B.so` | fastbootd 用 HAL |
| `/res/images/*` | 純正リカバリーの UI 画像（`res_info` = `xhdpi`） |

`init.rc` の USB 部分（純正）:

```
on fs && property:sys.usb.configfs=1
    mount configfs none /config
    mkdir /config/usb_gadget/g1 …
    write idVendor 0x18D1
    mkdir …/functions/ffs.adb  …/functions/ffs.fastboot
    mkdir …/configs/b.1 …
on fs
    mkdir /dev/usb-ffs/adb … mount functionfs adb …
    mkdir /dev/usb-ffs/fastboot … mount functionfs fastboot …
```

`init.recovery.exynos7884B.rc`（純正）:

```
on init     write /proc/sys/kernel/hung_task_timeout_secs 0
on late-init
    setprop ro.debuggable 1
    setprop service.adb.root 1
    setprop sys.usb.configfs 1
    setprop sys.usb.config adb
```

→ 本ツリーでは `sys.usb.controller 13600000.dwc3` の設定と
`/dev/block/by-name` の symlink 作成、MTP 用 configfs ルールを追加。

### 純正 `system/etc/recovery.fstab`

```
system   /system   ext4  ro,barrier=1,discard  avb=vbmeta,logical,first_stage_mount
vendor   /vendor   ext4  …                     avb,logical,first_stage_mount
product  /product  ext4  …                     avb,logical,first_stage_mount
odm      /odm      ext4  …                     avb,logical,first_stage_mount
/dev/block/by-name/boot      /boot      emmc  recoveryonly
/dev/block/by-name/recovery  /recovery  emmc  recoveryonly
/dev/block/by-name/metadata  /metadata  ext4  wait,first_stage_mount
/dev/block/by-name/userdata  /data      f2fs  … length=-20480   recoveryonly
/dev/block/by-name/cache     /cache     ext4  recoveryonly
/dev/block/mmcblk0p1         /sdcard    sdfat recoveryonly
/dev/block/by-name/sec_efs   /efs,/sec_efs ext4 recoveryonly
/dev/block/by-name/carrier   /carrier   ext4  recoveryonly
/dev/block/by-name/hidden    /preload   ext4  recoveryonly
/dev/block/by-name/radio     /modem     emmc  recoveryonly
/dev/block/by-name/misc      /misc      emmc  recoveryonly   (GOTA 用)
/dev/block/by-name/keydata   /keydata   ext4  recoveryonly   (Samsung ODE)
/dev/block/by-name/keyrefuge /keyrefuge ext4  recoveryonly
/dev/block/by-name/dtbo      /dtbo      emmc  recoveryonly
/dev/block/by-name/prism     /prism     ext4  recoveryonly
/dev/block/by-name/optics    /optics    ext4  recoveryonly
/dev/block/by-name/vbmeta_system  /vbmeta_system emmc recoveryonly
/dev/block/by-name/vendor_boot    /vendor_boot   emmc recoveryonly
/dev/block/by-name/vbmeta_samsung /vbmeta_samsung emmc recoveryonly
```

---

## 4. 主要プロパティ（純正 `prop.default` 抜粋）

```
ro.build.fingerprint   samsung/SC-42A/SC-42A:11/RP1A.200720.012/SC42AOMU1BVH1:user/release-keys
ro.build.version.sdk   30        ro.build.version.release  11
ro.build.version.security_patch  2022-09-01
ro.build.PDA           SC42AOMU1BVH1
ro.build.flavor        a10eudcm-user
ro.product.device      SC-42A    ro.product.name  SC-42A
ro.product.system.device a10eu    ro.product.system.name a10eudcm
ro.product.system.model  SC-42A
ro.board.platform      universal7884B
ro.hardware.chipname   exynos7884B
ro.sf.lcd_density      320
ro.boot.dynamic_partitions true
ro.product.first_api_level 29
ro.config.knox         v30
ro.config.tima         1
ro.hardware.keystore   mdfpp
persist.sys.usb.config mtp
ro.locale              ja-JP
```

（`ro.hardware` 自体は `prop.default` に無く、`init.rc` が
`/init.recovery.${ro.hardware}.rc` を import し、実ファイルが
`init.recovery.exynos7884B.rc` であることから `exynos7884B` と確定）

---

## 5. dtb / recovery_dtbo（dt_table 形式、ビッグエンディアン）

```
dtbo.img  : magic d7b7ab1e, total 167,900, entries 2
  [0] size 83,888  offset 96     FDT d00dfeed
  [1] size 83,916  offset 83,984 FDT d00dfeed
dtb.img   : magic d7b7ab1e, total 100,992, entries 1
  [0] size 100,928 offset 64     FDT d00dfeed
```

オーバーレイ先頭の文字列:

```
samsung,A10EU JPN DCM 00
samsung,A10EU JPN DCM 01
samsung,EXYNOS7884B
decon_board_hx83102d
```

* パネル／タッチ: **Himax HX83102D（TDDI）**
* バックライト: `lm36274`（`gpio_lcd_3p0` / `gpio_blic_on` / `gpio_lcd_rst` を制御）
* PMIC/充電/残量: `s2mu106`（`s2mu106mfd`, `s2mu106-charger`, `s2mu106-fuelgauge`）
* モデム: `ws327ap`（`shmem@F6E00000`）

メイン dtb は `samsung,exynos7885` 系のプラットフォーム記述（7884B は 7885 系の派生）。

---

## 6. パーティション（ユーザー情報 + 純正 fstab）

| パーティション | デバイス | 備考 |
|---|---|---|
| boot | `mmcblk0p12` / by-name/boot | 59 MB |
| recovery | `mmcblk0p13` / by-name/recovery | 68 MB |
| dtbo | `mmcblk0p14` | |
| vbmeta | `mmcblk0p21` | Samsung 署名（触らない） |
| vbmeta_samsung | `mmcblk0p22` | |
| super | `mmcblk0p25` | 約 6.2 GB / group_basic: system, vendor, product, odm |
| userdata | `mmcblk0p31` | f2fs + FBE |

`super` の数値（LP メタデータ由来・未検証）:

```
BOARD_SUPER_PARTITION_SIZE      = 6,224,347,136
BOARD_GROUP_BASIC_SIZE          = 6,220,152,832
```

---

## 7. 本ツリーで足した値・判断

| 項目 | 値 / 判断 | 根拠 |
|---|---|---|
| `BOARD_BOOT_HEADER_VERSION` | 2 | 純正ヘッダー |
| `BOARD_KERNEL_BASE` | 0x10000000 | `kernel_addr - kernel_offset` |
| `BOARD_KERNEL_OFFSET` | 0x00008000 | `kernel_addr` |
| `BOARD_RAMDISK_OFFSET` | 0x01000000 | `ramdisk_addr` |
| `BOARD_KERNEL_TAGS_OFFSET` | 0x00000100 | `tags_addr` |
| `BOARD_DTB_OFFSET` | 0x00000000 | `dtb_addr == base` |
| `--board` | SRPTF08B001RU | 純正 name フィールド |
| `BOARD_BOOTIMAGE_PARTITION_SIZE` | 61,865,984 | 純正 boot.img のサイズ |
| `BOARD_RECOVERYIMAGE_PARTITION_SIZE` | 71,303,168 | 純正 recovery.img のサイズ |
| `TARGET_RECOVERY_PIXEL_FORMAT` | ABGR_8888 | Exynos 7884 系 TWRP の一般値 |
| `TW_THEME` | portrait_hdpi | 720 幅。`DEVICE_RESOLUTION` 自動判定でも `portrait_mdpi` になるため明示 |
| `TW_Y_OFFSET` / `TW_H_OFFSET` | 60 / -60 | 同系機（720x1520/1560）の実績値。ずれる場合は調整 |
| `TW_INCLUDE_CRYPTO` | false | FBE 復号不可のため |
| `TW_EXCLUDE_DEFAULT_USB_INIT` | true | configfs 用の自前 `init.recovery.usb.rc` を使うため |
| `PLATFORM_VERSION` / patch | 11.0.0 / 2022-09-01 | ヘッダーの os_version / patch_level を純正に合わせる |

### 未検証・要実機確認

* `TW_MAX_BRIGHTNESS`（255）— 実機の `max_brightness` に合わせる
* `TW_Y_OFFSET` / `TW_H_OFFSET` の最適値
* MTP の実機動作（functionfs の bind タイミングはカーネル依存）
* `BOARD_SUPER_PARTITION_*` の数値（ビルドには未使用）
