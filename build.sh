#!/usr/bin/env bash
# Build CLX S20P firmware: Linux 5.4 + MTK closed-source mt_wifi 7.6.7.2 (SAEnguine patched) + LuCI 18.06 (Lua UI)
#
# This repo contains only the modifications on top of:
#   https://github.com/SmartRouterZone/CLX-S20P  (branch: 21.02-mtk-k5.4)
#   https://github.com/immortalwrt/luci           (branch: openwrt-18.06-k5.4)
#   plus SAEnguine defensive patches from:
#   https://github.com/TW641/MediaTek-MTK-SAEnguine-mt_wifi-Backport-Patches
#     (release v7.6.7.2-hanwckf-k5.4.284-07a9d298, 27 patches, SHA256SUMS verified)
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

echo "==> 1/9 Fetch upstream S20P 5.4 closed-source WiFi tree"
if [ ! -d "$SRC/.git" ]; then
    git clone --depth=1 -b 21.02-mtk-k5.4 https://github.com/SmartRouterZone/CLX-S20P.git "$SRC"
fi
cd "$SRC"

echo "==> 2/9 Prepare .config (mt7986-ax6000 template + S20P/1806 overrides)"
cp -f defconfig/mt7986-ax6000.config .config
sed -i '/^CONFIG_TARGET_DEVICE_mediatek_mt7986_DEVICE_/s/^/# /' .config
sed -i '/^CONFIG_TARGET_DEVICE_PACKAGES_mediatek_mt7986_DEVICE_/s/^/# /' .config
cat "$ROOT/config/s20p-1806-override.config" >> .config

echo "==> 3/9 Switch LuCI feed to 18.06"
cp -f "$ROOT/feeds.conf.default" feeds.conf.default

echo "==> 4/9 Update feeds"
./scripts/feeds update -a
./scripts/feeds install -a

echo "==> 5/9 Apply 18.06 compatibility patches"
(cd feeds/luci && patch -N -p1 < "$ROOT/patches/001-luci-1806-disable-mac80211-wireless.patch") || echo "  (patch 001 already applied)"
patch -N -p1 < "$ROOT/patches/002-luci-app-mtk-1806-depends.patch" || echo "  (patch 002 already applied)"
# 18.06 LuCI has no standalone luci-lib-base; default-settings must depend on luci-base
patch -N -p1 < "$ROOT/patches/004-default-settings-luci-1806-depends.patch" || echo "  (patch 004 already applied)"

echo "==> 6/9 Harden mt_wifi against SAEnguine (7.6.7.2 source + 27 verified patches)"
# Patch 003 switches the 7673 Kconfig shell to mt79xx_20231229-4012a0.tar.xz
# (7.6.7.2) and warp_20231229-5f71ec.tar.xz, avoiding 7.6.7.3 regressions.
# Patches under patches/saenguine-7672/ are CI-verified 0-fuzz/0-offset against
# that tarball on Linux 5.4.284 (TW641 backport bundle, defensive diffs only).
patch -N -p1 < "$ROOT/patches/003-saenguine-7672-mt_wifi.patch" || echo "  (patch 003 already applied)"
rm -rf package/mtk/drivers/mt_wifi/patches-7673
cp -r "$ROOT/patches/saenguine-7672" package/mtk/drivers/mt_wifi/patches-7673
rm -f package/mtk/drivers/mt_wifi/patches-7673/SHA256SUMS
(cd package/mtk/drivers/mt_wifi/patches-7673 && sha256sum -c "$ROOT/patches/saenguine-7672/SHA256SUMS" >/dev/null)
# Upstream tree ships dl/ without warp_20231229-5f71ec.tar.xz; fetch if missing.
DL_BASE="https://raw.githubusercontent.com/BGzEroll/immortalwrt-mt798x-source/openwrt-21.02/dl"
for tarball in mt79xx_20231229-4012a0.tar.xz warp_20231229-5f71ec.tar.xz; do
    if [ ! -s "dl/$tarball" ]; then
        echo "  fetching dl/$tarball"
        curl -fsSL -o "dl/$tarball" "${DL_BASE}/${tarball}"
    fi
done

echo "==> 7/9 Adapt MTK LuCI i18n directory (18.06 luci.mk expects po/zh-cn)"
for d in package/mtk/applications/luci-app-*; do
    if [ -d "$d/po/zh_Hans" ] && [ ! -e "$d/po/zh-cn" ]; then
        cp -r "$d/po/zh_Hans" "$d/po/zh-cn"
    fi
done

echo "==> 8/9 Resolve .config and download sources"
make defconfig
make download -j8

echo "==> 9/9 Build"
make -j"$(nproc)" V=s

echo "==> Done. Images in: $SRC/bin/targets/mediatek/mt7986/"
ls -lh "$SRC/bin/targets/mediatek/mt7986/" | grep -i s20p || true
