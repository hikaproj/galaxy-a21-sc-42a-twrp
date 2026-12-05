#!/usr/bin/env python3
"""SC-42A (a10eu) 用: 純正カーネルの "bootmode" パラメーター名を書き換える。

なぜ必要か
----------
SC-42A の純正カーネルには Himax HX83102 (TDDI) のタッチドライバーが組み込まれて
いますが、このドライバーは起動時カーネルパラメーター "bootmode" を見て

    "%s : Do not load driver due to : device entered recovery mode %d"

を出して **リカバリー起動時 (bootmode=2) には probe をスキップ** します。
Samsung のブートローダーはリカバリー起動時に bootmode=2 をカーネルへ渡し、
イメージヘッダーの cmdline はそれで上書きされるため、TWRP 側からは無効化できません。

そこで純正カーネル内の **パラメーター名の文字列だけ** を 1 バイト x2 書き換え、
カーネルがブートローダーの bootmode を解釈しないようにします
("bootmode" -> "bootmodX")。コードや他のデータには触れません。

書き換え位置 (SC42AOMU1BVH1 の純正リカバリーカーネルで確認済み)
--------------------------------------------------------------
  0x1081286 : "bootmode=\\0"   (7 バイト目 'e' -> 'X')
  0x1083930 : "bootmode\\0"    (7 バイト目 'e' -> 'X')

別ファームウェアのカーネルでは位置が変わります。--search を付けると
文字列から自動検出します。

使い方
------
    python3 tools/patch_kernel_bootmode.py prebuilt/Image            # その場で書き換え
    python3 tools/patch_kernel_bootmode.py prebuilt/Image -o k.patched
    python3 tools/patch_kernel_bootmode.py --dry-run prebuilt/Image

2 回以上実行しても安全です (書き換え済みなら何もしません)。
"""

import argparse
import hashlib
import sys

NAME = b"bootmode"

# (オフセット, 期待するバイト列) — SC42AOMU1BVH1 の純正リカバリー kernel で実測
KNOWN_OFFSETS = (
    (0x1081286, b"bootmode=\x00"),
    (0x1083930, b"bootmode\x00"),
)


def detect_offsets(data):
    """既知オフセットを優先し、一致しなければ文字列から探す。"""
    hits = []
    for off, expect in KNOWN_OFFSETS:
        cur = bytes(data[off:off + 8])
        if cur == b"bootmodX":
            hits.append(off)                    # すでに書き換え済み
        elif cur == NAME:
            hits.append(off)
    if len(hits) == len(KNOWN_OFFSETS):
        return hits, "known offsets"

    hits = []
    pos = 0
    while True:
        i = data.find(NAME, pos)
        if i < 0:
            break
        pos = i + 1
        nxt = bytes(data[i + 8:i + 10])
        before = bytes(data[max(0, i - 16):i])
        # "bootmode=" / "bootmode\0" の形で、パラメーター名テーブルにあるもの
        if nxt in (b"=\x00", b"\x00\x00", b"\x00r"):
            if before.endswith((b"warranty_bit=\x00", b"\x00\x00")) or b"reserve-fimc=" in bytes(data[i:i + 32]):
                hits.append(i)
    if len(hits) != len(KNOWN_OFFSETS):
        raise SystemExit(
            "bootmode パラメーターを %d 個検出できませんでした (検出: %d)。\n"
            "別ファームウェアのカーネルの可能性があります。"
            % (len(KNOWN_OFFSETS), len(hits))
        )
    return hits[:len(KNOWN_OFFSETS)], "string search"


def main():
    ap = argparse.ArgumentParser(
        description="純正カーネルの bootmode パラメーター名を書き換えて、リカバリーでもタッチを使えるようにする",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__)
    ap.add_argument("kernel", help="純正カーネル (prebuilt/Image)")
    ap.add_argument("-o", "--output", help="出力先 (省略時はその場で書き換え)")
    ap.add_argument("--dry-run", action="store_true", help="書き換えずに結果だけ表示")
    args = ap.parse_args()

    with open(args.kernel, "rb") as f:
        data = bytearray(f.read())

    offsets, how = detect_offsets(data)
    print("bootmode パラメーター: %d 箇所 (%s)" % (len(offsets), how))

    changed = 0
    for off in offsets:
        cur = bytes(data[off:off + 8])
        if cur == b"bootmodX":
            print("  0x%08x: すでに書き換え済み" % off)
            continue
        if cur != NAME:
            raise SystemExit("0x%08x の内容が想定外です: %r" % (off, cur))
        data[off + 7] = ord("X")
        changed += 1
        print("  0x%08x: bootmode -> bootmodX" % off)

    print("書き換え %d 箇所 / カーネル %d バイト" % (changed, len(data)))
    if args.dry_run:
        print("(--dry-run のため書き込みません)")
        return

    out = args.output or args.kernel
    with open(out, "wb") as f:
        f.write(data)

    print("sha256(%s) = %s" % (out, hashlib.sha256(data).hexdigest()))


if __name__ == "__main__":
    sys.exit(main())
