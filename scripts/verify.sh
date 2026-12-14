#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${VERIFY_MODE:-sysupgrade}"
OUT="$ROOT/openwrt/bin/targets/ramips/mt7621"

case "$MODE" in
  sysupgrade)
    # fix10: two images are produced.
    #   breed.bin      : raw [uImage kernel 4M][UBI] - uImage magic 27051956
    #   sysupgrade.bin : standard sysupgrade-tar + metadata (tar, gzip or plain)
    ;;
  rescue)
    PAT1='*tplink_wtc181*initramfs-kernel.bin'
    PAT2='*tplink_wtc181*initramfs*.bin'
    MIN_SIZE=1000000
    IMG=$(find "$OUT" -type f \( -name "$PAT1" -o -name "$PAT2" \) -print -quit)
    [ -n "$IMG" ] || { echo "ERROR: no $MODE image found"; exit 1; }
    MAGIC=$(xxd -p -l 4 "$IMG")
    [ "$MAGIC" = "27051956" ] || { echo "ERROR: magic=$MAGIC"; exit 1; }
    SZ=$(stat -c %s "$IMG")
    [ "$SZ" -ge "$MIN_SIZE" ] || { echo "ERROR: image suspiciously small ($SZ bytes)"; exit 1; }
    echo "mode:  $MODE"
    echo "image: $IMG"
    echo "size:  $SZ bytes"
    echo "md5:   $(md5sum "$IMG" | cut -d' ' -f1)"
    echo "uImage header OK (rescue)"
    exit 0
    ;;
  *)
    echo "ERROR: VERIFY_MODE must be sysupgrade or rescue (got: $MODE)"
    exit 1
    ;;
esac

# ---- FIX21: verify compiled rootfs actually contains our custom files ----
# Refuse to accept a stale image that "built OK" but has none of the features.
ROOTFS_LOCAL=$(find "$ROOT/openwrt/build_dir/target-mipsel_24kc_musl" -maxdepth 1 -type d -name 'root-*' -print -quit)
[ -n "$ROOTFS_LOCAL" ] || { echo "ERROR: cannot locate compiled rootfs dir"; exit 1; }
for f in \
  usr/bin/wtc181-smartwifi \
  www/cgi-bin/wtc181-smartwifi \
  etc/config/wtc181-smartwifi \
  www/cgi-bin/wtc181-snapshot \
  usr/bin/wtc181-snapshot \
  www/luci-static/resources/view/network/wireless.js \
  etc/init.d/wtc181-version \
  etc/wtc181-version; do
  [ -f "$ROOTFS_LOCAL/$f" ] || { echo "ERROR: $f missing from compiled rootfs"; exit 1; }
done
grep -q 'tplink,wtc181' "$ROOTFS_LOCAL/lib/upgrade/platform.sh" \
  || { echo "ERROR: platform.sh in compiled rootfs lacks wtc181 upgrade branch"; exit 1; }
grep -q '__wtcSmartRender' "$ROOTFS_LOCAL/www/luci-static/resources/view/network/wireless.js" \
  || { echo "ERROR: wireless.js in compiled rootfs lacks smartwifi button"; exit 1; }
grep -q "compat_version='1.1'" "$ROOTFS_LOCAL/etc/uci-defaults/98-wtc181-defaults" \
  || { echo "ERROR: running-system compat_version not 1.1 - upgrade may be blocked"; exit 1; }
FWVER=$(cat "$ROOTFS_LOCAL/etc/wtc181-version" 2>/dev/null | tr -d ' \r\n')
echo "$FWVER" | grep -qE '^[0-9]+\.[0-9]+$' \
  || { echo "ERROR: /etc/wtc181-version invalid (got '$FWVER'), expected like 1.0"; exit 1; }
echo "Firmware display version: WTC181 v$FWVER"
SYSJS_BUILT=$(find "$ROOTFS_LOCAL/www/luci-static/resources/view/status/include" -name '10_system.js' -print -quit)
[ -n "$SYSJS_BUILT" ] || { echo "ERROR: overview JS 10_system.js missing from rootfs"; exit 1; }
grep -q "WTC181 v${FWVER}" "$SYSJS_BUILT" \
  || { echo "ERROR: overview JS does not show WTC181 v${FWVER}"; exit 1; }
echo "OK: overview will display WTC181 v${FWVER}"
echo "Custom files verified in compiled rootfs"

# ---- sysupgrade mode: verify BOTH images ----
BREED=$(find "$OUT" -type f -name '*tplink_wtc181*breed.bin' -print -quit)
[ -n "$BREED" ] || { echo "ERROR: breed image not found"; exit 1; }
BMAGIC=$(xxd -p -l 4 "$BREED")
[ "$BMAGIC" = "27051956" ] || { echo "ERROR: breed not a uImage (magic=$BMAGIC)"; exit 1; }
BSZ=$(stat -c %s "$BREED")
[ "$BSZ" -ge 4000000 ] || { echo "ERROR: breed image suspiciously small ($BSZ)"; exit 1; }

SYSU=$(find "$OUT" -type f -name '*tplink_wtc181*sysupgrade.bin' -print -quit)
[ -n "$SYSU" ] || { echo "ERROR: sysupgrade (tar) image not found"; exit 1; }
if tar tzf "$SYSU" 2>/dev/null | grep -q 'CONTROL'; then
  TAROK=1
elif tar tf "$SYSU" 2>/dev/null | grep -q 'CONTROL'; then
  TAROK=1
else
  TAROK=0
fi
[ "$TAROK" = 1 ] || { echo "ERROR: sysupgrade tar has no CONTROL entry"; exit 1; }
SSZ=$(stat -c %s "$SYSU")
[ "$SSZ" -ge 1000000 ] || { echo "ERROR: sysupgrade image suspiciously small ($SSZ)"; exit 1; }

echo "mode:       $MODE"
echo "breed:      $BREED ($BSZ bytes, md5 $(md5sum "$BREED" | cut -d' ' -f1))"
echo "sysupgrade: $SYSU ($SSZ bytes, md5 $(md5sum "$SYSU" | cut -d' ' -f1))"
echo "uImage header OK (breed) + sysupgrade-tar CONTROL entry OK"
