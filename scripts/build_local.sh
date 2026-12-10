#!/usr/bin/env bash
# Local reproduction of the GitHub Actions build.
# Run from any directory on Ubuntu 22.04/24.04 or WSL2.
#
# Usage:
#   ./scripts/build_local.sh [branch] [wifi_mac_2g] [wifi_mac_5g]
#   MODE=rescue ./scripts/build_local.sh [branch] [wifi_mac_2g] [wifi_mac_5g]
#
# MODE defaults to sysupgrade (the production firmware). Set MODE=rescue
# only when you intentionally want the minimal initramfs recovery image.
set -euo pipefail

MODE="${MODE:-sysupgrade}"
BRANCH="${1:-master}"
MAC2G="${2:-00:0C:43:26:46:78}"
MAC5G="${3:-00:0C:43:26:59:97}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

case "$MODE" in
  sysupgrade) CFG=diffconfig.sysupgrade ;;
  rescue)     CFG=diffconfig.initramfs ;;
  *) echo "ERROR: MODE must be sysupgrade or rescue"; exit 1 ;;
esac

cd "$ROOT"
rm -rf openwrt
git clone --depth 1 -b "$BRANCH" https://github.com/immortalwrt/immortalwrt.git openwrt
cd openwrt
./scripts/feeds update -a
./scripts/feeds install -a

cp "$ROOT/patches/mt7621_tplink_wtc181.dts" \
   target/linux/ramips/dts/mt7621_tplink_wtc181.dts
# master mt7621 FEATURES has no "ubifs" -> USES_UBIFS unset -> defconfig
# drops CONFIG_TARGET_ROOTFS_UBIFS. Add it so the UBIFS sysupgrade builds.
if ! grep -q 'ubifs' target/linux/ramips/mt7621/target.mk; then
  sed -i 's/^FEATURES+=nand /FEATURES+=nand ubifs /' \
         target/linux/ramips/mt7621/target.mk
fi
if ! grep -q 'define Device/tplink_wtc181' target/linux/ramips/image/mt7621.mk; then
  cat "$ROOT/patches/wtc181-device.mk" >> target/linux/ramips/image/mt7621.mk
fi
# FIX12: strip upstream $(Device/dsa-migration) from the wtc181 block. It
# stamps compat_version=1.1 into metadata and makes in-system upgrades that
# keep config fail (running system reads 1.0). This board is DSA-only, so the
# swconfig->DSA marker is wrong. Without it, compat_version falls back to 1.0
# on both sides and "keep config" sysupgrade works directly.
awk '
  /^define Device\/tplink_wtc181$/ { inblk=1 }
  inblk { gsub(/\$\(Device\/dsa-migration\)/, "") }
  inblk && /^endef$/ { inblk=0 }
  { print }
' target/linux/ramips/image/mt7621.mk \
  > target/linux/ramips/image/mt7621.mk.new
mv target/linux/ramips/image/mt7621.mk.new target/linux/ramips/image/mt7621.mk
awk '/^define Device\/tplink_wtc181$/,/^endef$/' \
  target/linux/ramips/image/mt7621.mk \
  | grep -q 'dsa-migration' \
  && { echo "ERROR: dsa-migration still present on wtc181"; exit 1; }
# wtc181 must go through nand_do_upgrade so the sysupgrade-tar image works
# from inside the running system. CI_* defaults (kernel/ubi/rootfs) match DTS.
cp "$ROOT/patches/platform.sh" \
   package/base-files/files/lib/upgrade/platform.sh
grep -q 'tplink,wtc181' package/base-files/files/lib/upgrade/platform.sh \
  || { echo "ERROR: platform.sh patch missing wtc181"; exit 1; }
cp -r "$ROOT/files/." files/
chmod +x files/etc/hotplug.d/firmware/11-mt76-caldata
chmod +x files/etc/uci-defaults/99-vpn-default-off 2>/dev/null || true
chmod +x files/etc/uci-defaults/98-wtc181-defaults 2>/dev/null || true
chmod +x files/etc/init.d/wtc181-netled 2>/dev/null || true
chmod +x files/usr/bin/wtc181-netled 2>/dev/null || true
sed -i "s/__WIFI_MAC_2G__/$MAC2G/" files/etc/config/wireless
sed -i "s/__WIFI_MAC_5G__/$MAC5G/" files/etc/config/wireless
# WiFi 6 guard (BUILD-TIME ONLY): refuse to build if defaults are not HE.
# Runtime config is never touched, so user-chosen modes are preserved.
grep -q "option htmode 'HE20'" files/etc/config/wireless || { echo "ERROR: 2.4G default must be HE20 (WiFi 6)"; exit 1; }
grep -q "option htmode 'HE80'" files/etc/config/wireless || { echo "ERROR: 5G default must be HE80 (WiFi 6)"; exit 1; }
# China localisation guard (fix11): country CN, WPA2 password, POSIX TZ,
# China-reachable NTP. Fail early if any of them silently reverts.
[ "$(grep -c "option country 'CN'" files/etc/config/wireless)" -eq 2 ] \
  || { echo "ERROR: both radios must set country CN"; exit 1; }
[ "$(grep -c "option key '25001923'" files/etc/config/wireless)" -eq 2 ] \
  || { echo "ERROR: both WiFi APs must use the WPA2 password"; exit 1; }
grep -q "option encryption 'psk2'" files/etc/config/wireless \
  || { echo "ERROR: WiFi APs must not be open (encryption none)"; exit 1; }
grep -q "option timezone 'CST-8'" files/etc/config/system \
  || { echo "ERROR: system timezone must be POSIX CST-8 (UTC+8)"; exit 1; }
grep -q "cn.ntp.org.cn" files/etc/config/system \
  || { echo "ERROR: NTP must use a China-reachable server"; exit 1; }
# MT76 reads MAC from inline EEPROM, ignoring wifi-device macaddr; patch it too
MAC2G_HEX=$(echo "$MAC2G" | tr ':' ' ' | tr 'A-Z' 'a-z')
MAC5G_HEX=$(echo "$MAC5G" | tr ':' ' ' | tr 'A-Z' 'a-z')
DTS=target/linux/ramips/dts/mt7621_tplink_wtc181.dts
sed -i "s/00 0c 43 26 46 78 00 0c 43 26 59 97/$MAC2G_HEX $MAC5G_HEX/" "$DTS"
grep -q "$MAC2G_HEX" "$DTS" || { echo "ERROR: eeprom MAC patch failed"; exit 1; }
cp "$ROOT/config/$CFG" .config

make defconfig
if ! grep -q '^CONFIG_TARGET_ramips_mt7621_DEVICE_tplink_wtc181=y$' .config; then
  echo "ERROR: WTC181 device was not selected after make defconfig"
  echo "Check config/$CFG"
  exit 1
fi
if [ "$MODE" = sysupgrade ]; then
  for sym in CONFIG_PACKAGE_luci=y CONFIG_PACKAGE_luci-proto-ppp=y \
             CONFIG_PACKAGE_luci-theme-argon=y; do
    grep -q "^$sym$" .config || { echo "ERROR: missing $sym after make defconfig"; exit 1; }
  done
fi
make -j"$(nproc)"
VERIFY_MODE="$MODE" bash "$ROOT/scripts/verify.sh"
