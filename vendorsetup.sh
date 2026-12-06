# ccache (あれば使う。無い環境では素の clang でビルドする)
if command -v ccache >/dev/null 2>&1; then
    export CCACHE_EXEC="$(command -v ccache)"
    export USE_CCACHE="${USE_CCACHE:-1}"
    ccache -M 15G >/dev/null 2>&1 || true
fi
