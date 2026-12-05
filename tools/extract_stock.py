#!/usr/bin/env python3
"""純正 boot.img / recovery.img を解析して prebuilt/ を作り直すためのツール。

`cpio` / `unpack_bootimg` が無い環境でも動くように、boot image (header v2) の
パース・gzip 展開・newc cpio の展開をすべて Python だけで行う。

使い方:
    # 純正イメージを展開して中身を確認
    python3 tools/extract_stock.py boot.img     --out extracted/boot
    python3 tools/extract_stock.py recovery.img --out extracted/recovery --ramdisk

    # prebuilt/ を作り直す (kernel / dtb / recovery_dtbo をコピー)
    python3 tools/extract_stock.py recovery.img --out extracted/recovery --prebuilt prebuilt

出力:
    <out>/kernel            : カーネル (Image)
    <out>/ramdisk           : gzip 圧縮 ramdisk (そのまま)
    <out>/recovery_dtbo     : dtbo (dt_table 形式; recovery のみ)
    <out>/dtb               : dtb  (dt_table 形式)
    <out>/ramdisk_root/...  : ramdisk を展開したもの (--ramdisk)
"""

import argparse
import gzip
import io
import json
import os
import shutil
import struct
import sys

DT_TABLE_MAGIC = b"\xd7\xb7\xab\x1e"


def align(n, page):
    return (n + page - 1) // page * page


def parse_boot_image(path):
    with open(path, "rb") as f:
        data = f.read()

    if data[:8] != b"ANDROID!":
        raise SystemExit("%s: 'ANDROID!' マジックがありません" % path)

    (kernel_size, kernel_addr, ramdisk_size, ramdisk_addr, second_size, second_addr,
     tags_addr, page_size, header_version, os_version) = struct.unpack_from("<10I", data, 8)

    info = {
        "file": path,
        "file_size": len(data),
        "kernel_size": kernel_size,
        "kernel_addr": hex(kernel_addr),
        "ramdisk_size": ramdisk_size,
        "ramdisk_addr": hex(ramdisk_addr),
        "second_size": second_size,
        "tags_addr": hex(tags_addr),
        "page_size": page_size,
        "header_version": header_version,
        "os_version": "%d.%d.%d" % ((os_version >> 25) & 0x7F, (os_version >> 18) & 0x7F,
                                    (os_version >> 11) & 0x7F),
        "os_patch_level": "%d-%02d" % (2000 + ((os_version >> 4) & 0x7F), os_version & 0xF),
        "name": data[48:64].rstrip(b"\x00").decode("latin1"),
        "cmdline": data[64:576].rstrip(b"\x00").decode("latin1"),
    }

    sections = {}
    off = page_size
    sections["kernel"] = data[off:off + kernel_size]
    off = align(off + kernel_size, page_size)
    sections["ramdisk"] = data[off:off + ramdisk_size]
    off = align(off + ramdisk_size, page_size)
    if second_size:
        sections["second"] = data[off:off + second_size]
        off = align(off + second_size, page_size)

    if header_version >= 1:
        rdtbo_size, rdtbo_offset = struct.unpack_from("<I Q", data, 1632)
        info["recovery_dtbo_size"] = rdtbo_size
        info["recovery_dtbo_offset"] = rdtbo_offset
        if rdtbo_size:
            start = rdtbo_offset or off
            sections["recovery_dtbo"] = data[start:start + rdtbo_size]
            off = align(start + rdtbo_size, page_size)
    if header_version >= 2:
        dtb_size, = struct.unpack_from("<I", data, 1648)
        dtb_addr, = struct.unpack_from("<Q", data, 1652)
        info["dtb_size"] = dtb_size
        info["dtb_addr"] = hex(dtb_addr)
        if dtb_size:
            sections["dtb"] = data[off:off + dtb_size]

    info["sections"] = {k: len(v) for k, v in sections.items()}
    return info, sections


def gunzip_any(raw):
    out = b""
    bio = io.BytesIO(raw)
    while True:
        try:
            with gzip.GzipFile(fileobj=bio) as g:
                out += g.read()
        except Exception:
            break
        pos = bio.tell()
        if bio.read(2) != b"\x1f\x8b":
            break
        bio.seek(pos)
    return out


def parse_newc(data, outdir=None):
    if data[:6] not in (b"070701", b"070702"):
        raise SystemExit("newc cpio ではありません: %r" % data[:6])
    off = 0
    entries = []
    while off + 110 <= len(data):
        if data[off:off + 6] not in (b"070701", b"070702"):
            nxt = data.find(b"0707", off)
            if nxt < 0:
                break
            off = nxt
            continue
        hdr = data[off:off + 110]
        fields = [int(hdr[6 + i * 8:6 + (i + 1) * 8], 16) for i in range(13)]
        mode, filesize, namesize = fields[1], fields[6], fields[11]
        name = data[off + 110:off + 110 + namesize - 1].decode("utf-8", "replace")
        body = off + ((110 + namesize + 3) & ~3)
        content = data[body:body + filesize]
        off = (body + filesize + 3) & ~3
        if name == "TRAILER!!!":
            break
        entries.append((name, mode, filesize))
        if outdir:
            dest = os.path.join(outdir, name.lstrip("/"))
            ftype = mode & 0o170000
            if ftype == 0o040000:
                os.makedirs(dest, exist_ok=True)
            elif ftype == 0o120000:
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                if os.path.lexists(dest):
                    os.unlink(dest)
                os.symlink(content.decode(), dest)
            else:
                os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
                with open(dest, "wb") as fh:
                    fh.write(content)
                os.chmod(dest, mode & 0o7777)
    return entries


def dt_table_entries(blob):
    magic, total, hdr, ent_size, count, ent_off, page, ver = struct.unpack_from(">8I", blob, 0)
    out = []
    if magic != 0xD7B7AB1E:
        return out
    for i in range(count):
        size, offset, board_id, rev = struct.unpack_from(">4I", blob, ent_off + i * ent_size)
        out.append({"size": size, "offset": offset, "id": board_id, "revision": rev,
                    "magic": blob[offset:offset + 4].hex()})
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("image")
    ap.add_argument("--out", help="セクションの出力先")
    ap.add_argument("--ramdisk", action="store_true", help="ramdisk を展開する")
    ap.add_argument("--prebuilt", help="kernel/dtb/recovery_dtbo をこのディレクトリへ配置")
    args = ap.parse_args()

    info, sections = parse_boot_image(args.image)
    print(json.dumps(info, indent=2, ensure_ascii=False))

    if args.out:
        os.makedirs(args.out, exist_ok=True)
        for name in ("kernel", "ramdisk", "recovery_dtbo", "dtb"):
            if name in sections:
                with open(os.path.join(args.out, name), "wb") as f:
                    f.write(sections[name])
                print("wrote %s (%d bytes)" % (os.path.join(args.out, name), len(sections[name])))

    if "recovery_dtbo" in sections:
        print("recovery_dtbo entries:", json.dumps(dt_table_entries(sections["recovery_dtbo"]), indent=2))
    if "dtb" in sections:
        print("dtb entries:", json.dumps(dt_table_entries(sections["dtb"]), indent=2))

    if args.ramdisk and "ramdisk" in sections:
        root = os.path.join(args.out or ".", "ramdisk_root")
        entries = parse_newc(gunzip_any(sections["ramdisk"]), root)
        print("ramdisk entries: %d -> %s" % (len(entries), root))

        for rel in ("prop.default", "system/etc/recovery.fstab", "fstab.exynos7884B"):
            p = os.path.join(root, rel)
            if os.path.exists(p):
                print("\n===== %s =====" % rel)
                with open(p, "r", errors="replace") as f:
                    print(f.read().strip())

    if args.prebuilt:
        os.makedirs(args.prebuilt, exist_ok=True)
        mapping = {"kernel": "Image", "dtb": "dtb.img", "recovery_dtbo": "dtbo.img"}
        for src, dst in mapping.items():
            if src in sections:
                with open(os.path.join(args.prebuilt, dst), "wb") as f:
                    f.write(sections[src])
                print("prebuilt: %s (%d bytes)" % (dst, len(sections[src])))

    return 0


if __name__ == "__main__":
    sys.exit(main())
