#!/usr/bin/env bash
# Build CLX S20P firmware: Linux 5.4 + MTK closed-source mt_wifi 7.6.6.1 + LuCI 18.06 (Lua UI)
#
# This repo contains only the modifications on top of:
#   https://github.com/SmartRouterZone/CLX-S20P  (branch: 21.02-mtk-k5.4)
#   https://github.com/immortalwrt/luci           (branch: openwrt-18.06-k5.4)
#
# Usage (Ubuntu 20.04/22.04, non-root, path without spaces or non-ASCII):
#   bash build.sh [source-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="${1:-$ROOT/s20p-base}"

if [ "$(id -u)" = "0" ]; then
    echo "ERROR: do not build as root" >&2
    exit 1
fi
if printf '%s' "$ROOT" | LC_ALL=C grep -q '[^ -~]'; then
    echo "ERROR: path contains spaces or non-ASCII characters: $ROOT" >&2
    exit 1
fi

echo "==> 1/8 Fetch upstream S20P 5.4 closed-source WiFi tree"
if [ ! -d "$SRC/.git" ]; then
    git clone --depth=1 -b 21.02-mtk-k5.4 https://github.com/SmartRouterZone/CLX-S20P.git "$SRC"
fi
cd "$SRC"

echo "==> 2/8 Prepare .config (mt7986-ax6000 template + S20P/1806 overrides)"
cp -f defconfig/mt7986-ax6000.config .config
sed -i '/^CONFIG_TARGET_DEVICE_mediatek_mt7986_DEVICE_/s/^/# /' .config
sed -i '/^CONFIG_TARGET_DEVICE_PACKAGES_mediatek_mt7986_DEVICE_/s/^/# /' .config
cat "$ROOT/config/s20p-1806-override.config" >> .config

echo "==> 3/8 Switch LuCI feed to 18.06"
cp -f "$ROOT/feeds.conf.default" feeds.conf.default

echo "==> 4/8 Update feeds"
./scripts/feeds update -a
./scripts/feeds install -a

echo "==> 5/8 Apply 18.06 compatibility patches"
(cd feeds/luci && patch -N -p1 < "$ROOT/patches/001-luci-1806-disable-mac80211-wireless.patch") || echo "  (patch 001 already applied)"
patch -N -p1 < "$ROOT/patches/002-luci-app-mtk-1806-depends.patch" || echo "  (patch 002 already applied)"

echo "==> 6/8 Adapt MTK LuCI i18n directory (18.06 luci.mk expects po/zh-cn)"
for d in package/mtk/applications/luci-app-*; do
    if [ -d "$d/po/zh_Hans" ] && [ ! -e "$d/po/zh-cn" ]; then
        cp -r "$d/po/zh_Hans" "$d/po/zh-cn"
    fi
done

echo "==> 7/8 Resolve .config and download sources"
make defconfig
make download -j8

echo "==> 8/8 Build"
make -j"$(nproc)" V=s

echo "==> Done. Images in: $SRC/bin/targets/mediatek/mt7986/"
ls -lh "$SRC/bin/targets/mediatek/mt7986/" | grep -i s20p || true
