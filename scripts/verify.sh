#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${VERIFY_MODE:-sysupgrade}"

case "$MODE" in
  sysupgrade)
    # fix9: UBI/UBIFS root. The name is usually *ubifs-sysupgrade.bin;
    # PAT2 is the generic fallback. Image starts with a uImage (kernel
    # is prepended before the UBI image by append-kernel).
    PAT1='*tplink_wtc181*ubifs-sysupgrade.bin'
    PAT2='*tplink_wtc181*sysupgrade.bin'
    MIN_SIZE=4000000
    ;;
  rescue)
    PAT1='*tplink_wtc181*initramfs-kernel.bin'
    PAT2='*tplink_wtc181*initramfs*.bin'
    MIN_SIZE=1000000
    ;;
  *)
    echo "ERROR: VERIFY_MODE must be sysupgrade or rescue (got: $MODE)"
    exit 1
    ;;
esac

IMG=$(find "$ROOT/openwrt/bin/targets/ramips/mt7621" -type f \
      \( -name "$PAT1" -o -name "$PAT2" \) -print -quit)

[ -n "$IMG" ] || { echo "ERROR: no $MODE image found"; exit 1; }
MAGIC=$(xxd -p -l 4 "$IMG")
[ "$MAGIC" = "27051956" ] || { echo "ERROR: magic=$MAGIC"; exit 1; }
SZ=$(stat -c %s "$IMG")
[ "$SZ" -ge "$MIN_SIZE" ] || { echo "ERROR: image suspiciously small ($SZ bytes)"; exit 1; }

echo "mode:  $MODE"
echo "image: $IMG"
echo "size:  $SZ bytes"
echo "md5:   $(md5sum "$IMG" | cut -d' ' -f1)"
echo "uImage header OK"
