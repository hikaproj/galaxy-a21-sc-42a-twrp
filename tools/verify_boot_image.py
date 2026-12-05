#!/usr/bin/env python3
"""TWRP の recovery.img が SC-42A 用の正しい構造かを検証する。

チェック内容:
  * 'ANDROID!' マジック / header_version == 2 / page_size == 2048
  * kernel / ramdisk のサイズが 0 でない
  * dtb (100992 bytes 前後) が含まれ、先頭が dt_table マジック 0xd7b7ab1e
  * recovery_dtbo (167900 bytes 前後) が含まれ、先頭が dt_table マジック
  * board name が SRPTF08B001RU
  * 末尾に Samsung の "SEANDROIDENFORCE" マーカーがある
  * リカバリーパーティション (71303168 bytes) に収まっている

使い方:
    python3 tools/verify_boot_image.py out/target/product/a10eu/recovery.img
"""

import argparse
import os
import struct
import sys

DT_TABLE_MAGIC = b"\xd7\xb7\xab\x1e"
RECOVERY_PARTITION_SIZE = 71303168
EXPECTED_DTB_SIZE = 100992
EXPECTED_DTBO_SIZE = 167900
EXPECTED_BOARD = b"SRPTF08B001RU"


def align(n, page):
    return (n + page - 1) // page * page


def parse(path):
    with open(path, "rb") as f:
        data = f.read()

    if data[:8] != b"ANDROID!":
        raise SystemExit("ERROR: 'ANDROID!' マジックがありません: %r" % data[:8])

    (kernel_size, kernel_addr, ramdisk_size, ramdisk_addr, second_size, second_addr,
     tags_addr, page_size, header_version, os_version) = struct.unpack_from("<10I", data, 8)
    name = data[48:64].rstrip(b"\x00")
    cmdline = data[64:576].rstrip(b"\x00")
    rdtbo_size, rdtbo_offset = struct.unpack_from("<I Q", data, 1632)
    hdr_size, dtb_size = struct.unpack_from("<I I", data, 1644)
    dtb_addr, = struct.unpack_from("<Q", data, 1652)

    off = page_size
    sections = {}
    sections["kernel"] = (off, kernel_size)
    off = align(off + kernel_size, page_size)
    sections["ramdisk"] = (off, ramdisk_size)
    off = align(off + ramdisk_size, page_size)

    info = {
        "file_size": len(data),
        "page_size": page_size,
        "header_version": header_version,
        "kernel_size": kernel_size,
        "kernel_addr": kernel_addr,
        "ramdisk_size": ramdisk_size,
        "ramdisk_addr": ramdisk_addr,
        "dtb_size": dtb_size,
        "dtb_addr": dtb_addr,
        "recovery_dtbo_size": rdtbo_size,
        "recovery_dtbo_offset": rdtbo_offset,
        "header_size": hdr_size,
        "board": name,
        "cmdline": cmdline,
        "os_version": ".".join(str((os_version >> s) & 0x7F) for s in (25, 18, 11)),
        "os_patch_level": "%d-%02d" % (2000 + ((os_version >> 4) & 0x7F), os_version & 0xF),
        "data": data,
    }

    if rdtbo_size:
        start = rdtbo_offset if rdtbo_offset else off
        info["dtbo_offset"] = start
        info["dtbo_head"] = data[start:start + 4]
        off = align(start + rdtbo_size, page_size)
    if dtb_size:
        info["dtb_offset"] = off
        info["dtb_head"] = data[off:off + 4]

    return info


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("image")
    ap.add_argument("--allow-missing-dtbo", action="store_true")
    args = ap.parse_args()

    if not os.path.exists(args.image):
        raise SystemExit("ERROR: ファイルがありません: %s" % args.image)

    i = parse(args.image)
    errors = []

    print("image        : %s (%d bytes)" % (args.image, i["file_size"]))
    print("header       : v%d / page %d / hdr_size %d" %
          (i["header_version"], i["page_size"], i["header_size"]))
    print("kernel       : %d bytes @ 0x%08x" % (i["kernel_size"], i["kernel_addr"]))
    print("ramdisk      : %d bytes @ 0x%08x" % (i["ramdisk_size"], i["ramdisk_addr"]))
    print("dtb          : %d bytes @ 0x%08x (offset %s)" %
          (i["dtb_size"], i["dtb_addr"], i.get("dtb_offset")))
    print("recovery_dtbo: %d bytes (offset %s)" % (i["recovery_dtbo_size"], i.get("dtbo_offset")))
    print("board        : %r" % i["board"])
    print("cmdline      : %r" % i["cmdline"])
    print("os_version   : %s / patch %s" % (i["os_version"], i["os_patch_level"]))
    marker = i["data"].find(b"SEANDROIDENFORCE")
    print("SEANDROIDENFORCE: %s" %
          ("あり (末尾から %d バイト)" % (i["file_size"] - marker) if marker >= 0 else "なし"))

    if i["header_version"] != 2:
        errors.append("header_version が 2 ではありません")
    if i["page_size"] != 2048:
        errors.append("page_size が 2048 ではありません")
    if i["kernel_size"] == 0:
        errors.append("kernel が空です")
    if i["ramdisk_size"] == 0:
        errors.append("ramdisk が空です")
    if i["board"] != EXPECTED_BOARD:
        errors.append("board name が %r ではありません" % EXPECTED_BOARD)
    if i["dtb_size"] == 0:
        errors.append("dtb が含まれていません (--dtb / --dtb_offset を確認)")
    elif i.get("dtb_head") != DT_TABLE_MAGIC:
        errors.append("dtb が dt_table 形式ではありません: %r" % i.get("dtb_head"))
    elif abs(i["dtb_size"] - EXPECTED_DTB_SIZE) > 4096:
        errors.append("dtb サイズが想定と違います: %d (期待 %d)" % (i["dtb_size"], EXPECTED_DTB_SIZE))
    if i["dtb_addr"] != 0x10000000:
        errors.append("dtb_addr が 0x10000000 ではありません: 0x%x" % i["dtb_addr"])

    if args.allow_missing_dtbo and i["recovery_dtbo_size"] == 0:
        pass
    elif i["recovery_dtbo_size"] == 0:
        errors.append("recovery_dtbo が含まれていません (BOARD_INCLUDE_RECOVERY_DTBO)")
    elif i.get("dtbo_head") != DT_TABLE_MAGIC:
        errors.append("recovery_dtbo が dt_table 形式ではありません: %r" % i.get("dtbo_head"))
    elif abs(i["recovery_dtbo_size"] - EXPECTED_DTBO_SIZE) > 4096:
        errors.append("recovery_dtbo サイズが想定と違います: %d" % i["recovery_dtbo_size"])

    if i["file_size"] > RECOVERY_PARTITION_SIZE:
        errors.append("recovery パーティション (%d bytes) に収まりません: %d bytes" %
                      (RECOVERY_PARTITION_SIZE, i["file_size"]))
    if marker < 0:
        errors.append("SEANDROIDENFORCE がありません (Samsung ブートローダー用マーカー)")
    elif i["file_size"] - marker > 1024 * 1024:
        print("注意: SEANDROIDENFORCE が末尾から %d バイト (純正では dtb 直後にある)。"
              "ビルド後の追記漏れか、純正イメージそのものの可能性。" % (i["file_size"] - marker))

    print("")
    if errors:
        for e in errors:
            print("NG: %s" % e)
        return 1
    print("OK: SC-42A (a10eu) 用 recovery.img として期待どおりの構造です")
    return 0


if __name__ == "__main__":
    sys.exit(main())
