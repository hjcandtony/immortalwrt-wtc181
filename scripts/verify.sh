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
