export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
ccache -M 15G >/dev/null 2>&1 || true
