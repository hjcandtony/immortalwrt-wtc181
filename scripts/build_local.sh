#!/usr/bin/env bash
# Local reproduction of the GitHub Actions build.
# Run from the repository root on Ubuntu 22.04/24.04 or WSL2.
set -euo pipefail

BRANCH="${1:-master}"
MAC2G="${2:-00:0C:43:26:46:78}"
MAC5G="${3:-00:0C:43:26:59:97}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

cd "$ROOT"
rm -rf openwrt
git clone --depth 1 -b "$BRANCH" https://github.com/immortalwrt/immortalwrt.git openwrt
cd openwrt
export CCACHE_DIR="$ROOT/openwrt/.ccache"
ccache -M 5G
ccache -z || true
./scripts/feeds update -a
./scripts/feeds install -a

cp "$ROOT/patches/mt7621_tplink_wtc181.dts" \
   target/linux/ramips/dts/mt7621_tplink_wtc181.dts
if ! grep -q 'define Device/tplink_wtc181' target/linux/ramips/image/mt7621.mk; then
  cat "$ROOT/patches/wtc181-device.mk" >> target/linux/ramips/image/mt7621.mk
fi
cp -r "$ROOT/files/." files/
chmod +x files/etc/hotplug.d/firmware/11-mt76-caldata
sed -i "s/__WIFI_MAC_2G__/$MAC2G/" files/etc/config/wireless
sed -i "s/__WIFI_MAC_5G__/$MAC5G/" files/etc/config/wireless
cp "$ROOT/config/diffconfig.initramfs" .config

make defconfig
if ! grep -q '^CONFIG_TARGET_ramips_mt7621_DEVICE_tplink_wtc181=y$' .config; then
  echo "ERROR: WTC181 device was not selected after make defconfig"
  echo "Check config/diffconfig.initramfs"
  exit 1
fi
make -j"$(nproc)"
ccache -s || true
bash "$ROOT/scripts/verify.sh"
