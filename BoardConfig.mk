DEVICE_PATH := device/samsung/a10eu

# ---------------------------------------------------------------------------
# 機種
#   Samsung Galaxy A21 (NTT docomo SC-42A) / codename a10eu / a10eudcm
#   Exynos 7884B (universal7884B), arm64 + arm, Android 11 (SDK 30)
# ---------------------------------------------------------------------------
TARGET_OTA_ASSERT_DEVICE := a10eu,a10eudcm,SC-42A
TARGET_DEVICE_MODEL := SC-42A

# ---------------------------------------------------------------------------
# CPU / ABI
# ---------------------------------------------------------------------------
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := generic
TARGET_CPU_VARIANT_RUNTIME := cortex-a53
TARGET_CPU_SMP := true

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := generic
TARGET_2ND_CPU_VARIANT_RUNTIME := cortex-a53

TARGET_USES_64_BIT_BINDER := true

# TWRP の minimal manifest では device tree 側の依存が欠けていても通す
ALLOW_MISSING_DEPENDENCIES := true

# ---------------------------------------------------------------------------
# ブートローダー / プラットフォーム
# ---------------------------------------------------------------------------
BOARD_VENDOR := samsung
TARGET_SOC := exynos7884B
TARGET_BOOTLOADER_BOARD_NAME := exynos7884B
TARGET_BOARD_PLATFORM := universal7884B
TARGET_BOARD_PLATFORM_GPU := mali-g71
TARGET_NO_BOOTLOADER := true
TARGET_NO_RADIOIMAGE := true

# ---------------------------------------------------------------------------
# カーネル (純正 SC42AOMU1BVH1 のリカバリーカーネルをそのまま使用)
#
#   純正 recovery.img のヘッダー実測値 (header v2 / page 2048):
#     kernel      21225484 bytes @ 0x10008000   -> base + 0x00008000
#     ramdisk     14865297 bytes @ 0x11000000   -> base + 0x01000000
#     tags                      @ 0x10000100   -> base + 0x00000100
#     dtb            100992 bytes @ 0x10000000  -> base + 0x00000000
#     recovery_dtbo  167900 bytes
#     board name  "SRPTF08B001RU" / os_version 11.0.0 / patch 2022-09
#
# TWRP のリカバリー起動時にタッチを有効にするため、ビルド前に
#   tools/patch_kernel_bootmode.py prebuilt/Image
# を実行しておくこと (build.sh / GitHub Actions は自動で実行する)。
# ---------------------------------------------------------------------------
TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilt/Image
BOARD_KERNEL_IMAGE_NAME := Image
BOARD_KERNEL_BASE := 0x10000000
BOARD_KERNEL_PAGESIZE := 2048
BOARD_KERNEL_OFFSET := 0x00008000
BOARD_RAMDISK_OFFSET := 0x01000000
BOARD_KERNEL_TAGS_OFFSET := 0x00000100
BOARD_DTB_OFFSET := 0x00000000
BOARD_KERNEL_CMDLINE := androidboot.hardware=exynos7884B androidboot.selinux=permissive

# boot image header v2 (dtb + recovery_dtbo を内包する)
BOARD_BOOT_HEADER_VERSION := 2
BOARD_INCLUDE_RECOVERY_DTBO := true
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilt/dtbo.img

# mkbootimg へ渡す実引数。
#   --dtb は BOARD_MKBOOTIMG_ARGS で明示的に渡す (BOARD_INCLUDE_DTB_IN_BOOTIMG は
#   BOARD_PREBUILT_DTBIMAGE_DIR の *.dtb を連結する実装なので、dt_table 形式の
#   純正 dtb.img をそのまま使うにはこちらが確実)。
BOARD_MKBOOTIMG_ARGS := --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_MKBOOTIMG_ARGS += --pagesize $(BOARD_KERNEL_PAGESIZE)
BOARD_MKBOOTIMG_ARGS += --kernel_offset $(BOARD_KERNEL_OFFSET)
BOARD_MKBOOTIMG_ARGS += --ramdisk_offset $(BOARD_RAMDISK_OFFSET)
BOARD_MKBOOTIMG_ARGS += --tags_offset $(BOARD_KERNEL_TAGS_OFFSET)
BOARD_MKBOOTIMG_ARGS += --dtb_offset $(BOARD_DTB_OFFSET)
BOARD_MKBOOTIMG_ARGS += --dtb $(DEVICE_PATH)/prebuilt/dtb.img
BOARD_MKBOOTIMG_ARGS += --board "SRPTF08B001RU"

# ---------------------------------------------------------------------------
# パーティション
#   boot     /dev/block/platform/13500000.dwmmc0/by-name/boot      (61865984 B)
#   recovery /dev/block/platform/13500000.dwmmc0/by-name/recovery  (71303168 B)
#   dtbo, vbmeta, vbmeta_samsung, super, userdata ... は fstab / twrp.flags 参照
# ---------------------------------------------------------------------------
BOARD_FLASH_BLOCK_SIZE := 131072
BOARD_BOOTIMAGE_PARTITION_SIZE := 61865984
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 71303168
BOARD_HAS_LARGE_FILESYSTEM := true
BOARD_SUPPRESS_SECURE_ERASE := true
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true

# 通常の boot/recovery 分離構成 (A/B ではない)
BOARD_USES_RECOVERY_AS_BOOT := false

# Android Verified Boot
#   純正 vbmeta / vbmeta_samsung は Samsung 署名のまま残す。TWRP 側では署名しない。
#   ブートローダーアンロック (verifiedbootstate=orange) なら未署名 recovery を起動できる。
BOARD_AVB_ENABLE := false

# ---------------------------------------------------------------------------
# ダイナミックパーティション (super)
#   ※ リカバリーイメージのビルドでは参照されない (実行時に liblp が端末の
#     super からメタデータを読む)。値は純正 super の LP メタデータ由来。
# ---------------------------------------------------------------------------
BOARD_SUPER_PARTITION_SIZE := 6224347136
BOARD_SUPER_PARTITION_GROUPS := group_basic
BOARD_GROUP_BASIC_SIZE := 6220152832
BOARD_GROUP_BASIC_PARTITION_LIST := system vendor product odm

# ---------------------------------------------------------------------------
# リカバリー
# ---------------------------------------------------------------------------
TARGET_RECOVERY_PIXEL_FORMAT := "ABGR_8888"
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/recovery/root/system/etc/recovery.fstab
BOARD_HAS_NO_SELECT_BUTTON := true

# 純正 SC42AOMU1BVH1 の値 (ヘッダーの os_version / patch_level と一致させる)
#   → boot image header の os_version=11.0.0 / patch_level=2022-09
PLATFORM_VERSION := 11.0.0
PLATFORM_VERSION_LAST_STABLE := 11
PLATFORM_SECURITY_PATCH := 2022-09-01
VENDOR_SECURITY_PATCH := 2022-09-01

# ---------------------------------------------------------------------------
# TWRP
# ---------------------------------------------------------------------------
TW_THEME := portrait_hdpi
TW_DEVICE_VERSION := SC-42A
TW_EXTRA_LANGUAGES := true
TW_DEFAULT_LANGUAGE := ja

# 画面 (720x1560 / ABGR_8888)。上部 60px はステータス領域として扱う
TW_FRAMERATE := 60
TW_Y_OFFSET := 60
TW_H_OFFSET := -60
TW_BRIGHTNESS_PATH := "/sys/class/backlight/panel/brightness"
TW_MAX_BRIGHTNESS := 255
TW_DEFAULT_BRIGHTNESS := 150

# ストレージ
RECOVERY_SDCARD_ON_DATA := true
TW_INTERNAL_STORAGE_PATH := "/data/media/0"
TW_INTERNAL_STORAGE_MOUNT_POINT := "data"
TW_EXTERNAL_STORAGE_PATH := "/external_sd"
TW_EXTERNAL_STORAGE_MOUNT_POINT := "external_sd"
TW_INCLUDE_NTFS_3G := true
TW_EXCLUDE_TWRPAPP := true

# 暗号化
#   純正 userdata は f2fs + fileencryption=ice (メタデータ暗号化 + FBE)。
#   Samsung の Keymaster/Gatekeeper (Knox) は TWRP から利用できないため
#   /data の復号は非対応。Format Data すれば以後は平文で使える。
TW_INCLUDE_CRYPTO := false

# USB (configfs ガジェットは recovery/root/init.recovery.usb.rc で自前設定)
TW_EXCLUDE_DEFAULT_USB_INIT := true
TW_USE_NEW_MINADBD := true

# ツール
TW_USE_TOOLBOX := true
TW_INCLUDE_RESETPROP := true
TW_INCLUDE_LIBRESETPROP := true
TW_INCLUDE_REPACKTOOLS := true
TW_INCLUDE_FASTBOOTD := true
TW_HAS_DOWNLOAD_MODE := true
TW_NO_REBOOT_BOOTLOADER := true
TW_NO_LEGACY_PROPS := true
