#!/usr/bin/env bash
#
# SC-42A (a10eu) 用 TWRP recovery.img をビルドして、書き込み可能な形に固める。
#
#   ./build.sh                     # device tree 内から実行
#   ./device/samsung/a10eu/build.sh # AOSP (TWRP minimal manifest) のルートから実行
#   DIST=dist ./build.sh           # 出力先を指定
#
# 前提: このディレクトリが device/samsung/a10eu にあり、AOSP ルートに
#       build/envsetup.sh がある (ルートは自動判定する)。
# 処理:
#   1. 純正カーネルの bootmode パラメータ名を書き換え (タッチ有効化)
#   2. lunch twrp_a10eu-eng / mka recoveryimage
#   3. Samsung ブートローダー用 "SEANDROIDENFORCE" マーカーを追記
#   4. 構造チェック (tools/verify_boot_image.py)
#   5. recovery.img / Odin 用 .tar / .tar.md5 / zip を作る
#
set -euo pipefail

DEVICE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVICE="${DEVICE:-a10eu}"
TWRP_LUNCH="${TWRP_LUNCH:-twrp_${DEVICE}-eng}"
JOBS="${JOBS:-$(nproc --all)}"
DIST="${DIST:-$PWD/dist}"

# AOSP (TWRP minimal manifest) のルートを決める。
#   呼ばれ方は大きく 2 通りある:
#     - AOSP ルートから ./device/samsung/a10eu/build.sh（CI はこちら）
#     - device tree 内から ./build.sh
#   どちらでもルートへ戻れるように、カレントディレクトリを先に見て、
#   無ければ device tree の親（device/samsung/a10eu -> 3 階層上）を探す。
find_aosp_root() {
    local cand
    for cand in "$PWD" "$DEVICE_DIR/../../.." "$DEVICE_DIR/../.." "$DEVICE_DIR/.."; do
        if [ -f "$cand/build/envsetup.sh" ]; then
            ( cd "$cand" && pwd )
            return 0
        fi
    done
    return 1
}

if ! AOSP_ROOT="$(find_aosp_root)"; then
    echo "エラー: build/envsetup.sh が見つかりません。" >&2
    echo "  探した場所:" >&2
    echo "    $PWD" >&2
    echo "    $DEVICE_DIR/../../.." >&2
    echo "TWRP minimal manifest のルート (または device/samsung/a10eu) で実行してください。" >&2
    exit 1
fi
cd "$AOSP_ROOT"
echo "== AOSP ルート: $(pwd)"

echo "== 1/5 純正カーネルをパッチ (Himax HX03102 タッチをリカバリーでも有効化)"
python3 "$DEVICE_DIR/tools/patch_kernel_bootmode.py" "$DEVICE_DIR/prebuilt/Image"

# ccache を安全に使う。
#   Android 12 の Soong はコンパイルを nsjail サンドボックス内で実行し
#   (build/soong/ui/build/sandbox_linux.go)、ソースツリーと out/ 以外は
#   読み取り専用になる。そのため CI ランナーの $HOME/.ccache はコンパイル時に
#   "ccache: error: Failed to create directory ...: Read-only file system" で書けない。
#   さらに CI ではキャッシュを前回から復元できない (run が毎回失敗して保存されない)。
#   → CI ($CI) では ccache を無効化し、CCACHE_DIR も out/ 内に逃がす。
#   ローカルでは従来どおり $HOME/.ccache を使い、書けない場合だけ無効化する。
setup_ccache() {
    local dir
    if [ -n "${CI:-}" ]; then
        echo "ccache: CI では無効化 (Soong のサンドボックスが \$HOME に書けないため)"
        export USE_CCACHE=0
        export CCACHE_DISABLE=1
        export CCACHE_DIR="$AOSP_ROOT/out/ccache"
        unset CCACHE_EXEC
        return 0
    fi
    if [ "${USE_CCACHE:-1}" = "0" ]; then
        echo "ccache: 無効 (USE_CCACHE=0)"
        return 0
    fi
    for dir in "${CCACHE_DIR:-$HOME/.ccache}" "$AOSP_ROOT/out/ccache"; do
        if mkdir -p "$dir" 2>/dev/null && ( : > "$dir/.write-test.$$" ) 2>/dev/null; then
            rm -f "$dir/.write-test.$$"
            export CCACHE_DIR="$dir"
            echo "ccache: $dir を使用"
            return 0
        fi
        echo "ccache: $dir に書き込めないため別の場所を試します"
    done
    echo "注意: ccache 用の書き込み可能なディレクトリがないため ccache を無効化します"
    export USE_CCACHE=0
    export CCACHE_DISABLE=1
    unset CCACHE_EXEC
    return 0
}

echo "== 2/5 ビルド (lunch ${TWRP_LUNCH} / mka recoveryimage -j${JOBS})"
export ALLOW_MISSING_DEPENDENCIES=true
# AOSP の build/envsetup.sh・lunch・mka は nounset (set -u) 非対応。
# (`TOP: unbound variable` などで即死するため、この区間だけ set +u にする)
set +u
# shellcheck disable=SC1091
source build/envsetup.sh
lunch "$TWRP_LUNCH"
# vendorsetup.sh が CCACHE_EXEC / USE_CCACHE を上書きするので、ここで最終判断する
setup_ccache
df -h "${CCACHE_DIR:-$HOME}" . 2>/dev/null || true
if ! mka recoveryimage -j"$JOBS"; then
    # Android 12 + TWRP の既知の問題 (platform_manifest_twrp_aosp #82):
    # AOSP はリカバリー用 vintf フラグメントを out/.../recovery/root/vendor/ に置くが、
    # out/.../root/vendor は /system/vendor へのシンボリックリンクなので、
    # TWRP の ramdisk 作成 rsync が "could not make way for new symlink: root/vendor"
    # で落ちる。リンクを消して再実行すると通る (ramdisk の /vendor は実ディレクトリに
    # なる。実行時は vendor パーティションをマウントするので実害なし)。
    ROOT_VENDOR="out/target/product/${DEVICE}/root/vendor"
    if [ -L "$ROOT_VENDOR" ]; then
        echo "検出: $ROOT_VENDOR が /system/vendor へのシンボリックリンク (rsync 衝突)"
        echo "      リンクを削除してリカバリー ramdisk を再作成します"
        rm -f "$ROOT_VENDOR"
        mka recoveryimage -j"$JOBS"
    else
        exit 1
    fi
fi
set -u

OUT_IMG="out/target/product/${DEVICE}/recovery.img"
[ -f "$OUT_IMG" ] || { echo "エラー: $OUT_IMG がありません" >&2; exit 1; }

echo "== 3/5 SEANDROIDENFORCE マーカーを追記"
if [ "$(tail -c 16 "$OUT_IMG")" != "SEANDROIDENFORCE" ]; then
    printf 'SEANDROIDENFORCE' >> "$OUT_IMG"
    echo "追記しました"
else
    echo "すでに付いています"
fi

echo "== 4/5 構造チェック"
python3 "$DEVICE_DIR/tools/verify_boot_image.py" "$OUT_IMG"

echo "== 5/5 パッケージ作成 -> $DIST"
mkdir -p "$DIST"
VERSION="$(grep -m1 '^ro.twrp.version=' "out/target/product/${DEVICE}/recovery/root/prop.default" 2>/dev/null | cut -d= -f2 \
           || true)"
VERSION="${VERSION:-unknown}"
STAMP="$(date +%Y%m%d)"
BASE="twrp-${VERSION}-${DEVICE}-${STAMP}"

cp "$OUT_IMG" "$DIST/twrp-${DEVICE}-${STAMP}.img"
cp "$OUT_IMG" "$DIST/recovery.img"

# Odin (AP スロット) 用 tar
tar -H ustar -cf "$DIST/${BASE}-odin.tar" -C "$(dirname "$OUT_IMG")" recovery.img
# Odin の tar.md5 (tar の末尾に md5 を ASCII で追記したもの)
MD5="$(md5sum "$DIST/${BASE}-odin.tar" | cut -d' ' -f1)"
cp "$DIST/${BASE}-odin.tar" "$DIST/${BASE}-odin.tar.md5"
printf '%s' "$MD5" >> "$DIST/${BASE}-odin.tar.md5"

# 固定名のエイリアス (README / CI から参照しやすいように)
cp "$DIST/${BASE}-odin.tar"     "$DIST/twrp-sc42a-a10eu.tar"
cp "$DIST/${BASE}-odin.tar.md5" "$DIST/twrp-sc42a-a10eu.tar.md5"
cp "$OUT_IMG"                   "$DIST/twrp-sc42a-a10eu.img"

# まとめ zip
if command -v zip >/dev/null 2>&1; then
    ( cd "$DIST" && zip -q -9 "${BASE}.zip" "recovery.img" "${BASE}-odin.tar" "${BASE}-odin.tar.md5" )
else
    ( cd "$DIST" && python3 -m zipfile -c "${BASE}.zip" "recovery.img" "${BASE}-odin.tar" "${BASE}-odin.tar.md5" )
fi

{
    echo "device: SC-42A (a10eu)"
    echo "twrp: ${VERSION}"
    echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "lunch: ${TWRP_LUNCH}"
    echo "image: $(stat -c%s "$OUT_IMG") bytes"
    echo "sha256: $(sha256sum "$OUT_IMG" | cut -d' ' -f1)"
} > "$DIST/build-info.txt"

ls -l "$DIST"
echo
echo "完了:"
echo "  書き込み用イメージ : $DIST/recovery.img (= twrp-sc42a-a10eu.img)"
echo "  Odin (AP)         : $DIST/${BASE}-odin.tar"
echo "  まとめ            : $DIST/${BASE}.zip"
